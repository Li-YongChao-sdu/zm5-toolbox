import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

/// 本地 JSON 存储（**一个文件一类内容**）。
///
/// **为什么不是 drift/sqlite**（DEV.md §4 数据层变更）：
///  * 零原生依赖 → `flutter test` 在 CI 和本机都能稳定跑；
///  * 零 codegen（`build_runner` 在本机环境里是额外的失败点）；
///  * 数据量：几十个账号 + 几个方案 —— 整文件读写完全够。
///
/// **为什么分文件**（DEV.md §24）：`settings` / `accounts` / `jobs` 生命周期与
/// 敏感度不同（账号含凭据）；分文件后改设置不必重写账号，出问题也好定位。
/// 每个文件只承载 [keys] 里的顶层键，其余键（含旧版遗留的 `groups`/`plans`/
/// `snapshots`）**读入即丢**，不再落盘。
///
/// 写入走 `tmp + rename`，避免半截文件。
class JsonStore {
  /// [keys]：本文件只承载这些顶层键；null = 全部（旧单文件 / 测试）。
  /// [tmpDir]：写盘暂存目录（`.tmp` 落这里，写完 rename 回 [path]）；
  /// 缺省 = 目标文件所在目录。`bootstrap` 传 `<data>/tmp`，
  /// 让「用户数据」和「写盘暂存」在目录上分开（DEV.md §24）。
  JsonStore(this.path, {this.keys, String? tmpDir})
      : tmpDir = tmpDir ?? p.dirname(path) {
    data = <String, Object?>{..._defaults};
  }

  /// `…/store/accounts.json`。
  final String path;

  /// 本文件负责的顶层键（null = 全部）。
  final Set<String>? keys;

  /// 写盘暂存目录。与 [path] **必须在同一块硬盘**（rename 才是原子的）。
  final String tmpDir;

  /// `<tmpDir>/<文件名>.tmp`。
  String get _tmpPath => p.join(tmpDir, '${p.basename(path)}.tmp');

  /// 全部已知键的**默认值**（每次新建可变容器，避免实例间共享同一份）。
  static const Set<String> _knownKeys = <String>{
    'version',
    'accounts',
    'settings',
    'jobs',
  };

  /// 允许的顶层键（`version` 恒在）。
  bool _allows(String k) =>
      _knownKeys.contains(k) &&
      (keys == null || k == 'version' || keys!.contains(k));

  /// 默认值（**每次新建可变容器** —— 不共享同一个空 map/list）。
  Map<String, Object?> get _defaults => <String, Object?>{
    'version': 1,
    if (_allows('accounts')) 'accounts': <Object?>[],
    if (_allows('settings')) 'settings': <String, Object?>{},
    if (_allows('jobs')) 'jobs': <Object?>[],
  };

  Map<String, Object?> data = <String, Object?>{};

  bool loaded = false;

  /// 读盘。文件不存在 / 损坏都不抛，损坏时旧文件被改名留证。
  ///
  /// 只保留**已知且本文件负责**的键：旧单文件里的 `snapshots`（运行时缓存，
  /// 官方只会话内保留）等垃圾在此丢弃。
  Future<void> load() async {
    // 上一次写盘中途崩了可能留下半截 `.tmp` —— 无论目标文件在不在都先清掉，
    // 别在暂存目录里堆垃圾。
    try {
      final stale = File(_tmpPath);
      if (stale.existsSync()) stale.deleteSync();
    } on Object {
      /* 删不掉就算了 */
    }
    final f = File(path);
    if (!await f.exists()) {
      _fillDefaults();
      loaded = true;
      return;
    }
    try {
      final decoded = jsonDecode(await f.readAsString());
      if (decoded is! Map) throw const FormatException('根节点不是对象');
      data = <String, Object?>{
        for (final e in decoded.entries)
          if (e.key is String && _allows(e.key as String)) e.key: e.value,
      };
      _fillDefaults();
    } on Object catch (e) {
      // 损坏文件只留**一份**证据（固定名，覆盖上一次），不在 data 里堆 .bad.*
      final bad = File('$path.bad');
      try {
        await f.rename(bad.path);
      } on Object {
        /* 留不下就算了 */
      }
      stderr.writeln('${p.basename(path)} 损坏（$e），已改名 ${p.basename(bad.path)} 保留，使用空数据启动');
      data = <String, Object?>{..._defaults};
    }
    loaded = true;
  }

  void _fillDefaults() {
    _defaults.forEach((k, v) => data.putIfAbsent(k, () => v));
    if (_allows('settings') && data['settings'] is! Map) {
      data['settings'] = <String, Object?>{};
    }
  }

  /// 写盘串行链。并发 `save()`（多账号同时跑，`putAccount` 同时触发）会
  /// 抢写同一个暂存文件 —— Windows 上 `PathAccessException`（errno 32）
  /// 直接把整批执行炸掉；并行落盘还会互相覆盖丢更新（旧数据后落）。
  Future<void> _saveChain = Future<void>.value();

  /// 写盘（原子替换）。**并发调用自动排队**：编码在执行时读最新 [data]，
  /// 先来后到依次落盘，最后写文件的一定是最新的状态。
  Future<void> save() {
    final run = _saveChain.then((_) => _saveNow());
    // 链上吞掉失败（一次磁盘错误不堵死后续保存），错误仍透给本次调用方。
    _saveChain = run.catchError((Object _) {});
    return run;
  }

  Future<void> _saveNow() async {
    final text = jsonEncode(data);
    final f = File(path);
    await f.parent.create(recursive: true);
    final tmp = File(_tmpPath);
    await tmp.parent.create(recursive: true);
    await tmp.writeAsString(text, flush: true);
    try {
      await tmp.rename(path);
    } on Object {
      // Windows 上目标被占用时 rename 会失败 → 退化成直接覆盖写
      await f.writeAsString(text, flush: true);
      try {
        await tmp.delete();
      } on Object {
        /* 无所谓 */
      }
    }
  }

  // ------------------------------------------------------------------
  // 小工具：让 repo 写起来短
  // ------------------------------------------------------------------

  List<Map<String, Object?>> listOf(String key) {
    final v = data[key];
    if (v is! List) return <Map<String, Object?>>[];
    return v.whereType<Map>().map(Map<String, Object?>.from).toList();
  }

  void putList(String key, List<Map<String, Object?>> items) =>
      data[key] = items;

  Map<String, Object?> get settings {
    final v = data['settings'];
    if (v is! Map) data['settings'] = <String, Object?>{};
    return data['settings'] as Map<String, Object?>;
  }
}
