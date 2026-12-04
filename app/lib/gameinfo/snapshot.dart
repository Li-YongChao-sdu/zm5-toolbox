/// `data/gameinfo/` 快照存储。
///
/// 结构（bundle 单文件，替代旧的逐表目录）：
/// ```
/// data/gameinfo/
/// ├─ state.json            {version, display, resourceDate, swfName, fetchedAt}
/// ├─ v<版本>.bundle.json    一版热表打包成一个 JSON：{表名: 表内容}
/// data/tmp/
/// ├─ gameinfo_bundle.tmp   写盘暂存（崩溃残留启动自清）
/// ├─ state.json.tmp
/// ```
/// **只留最新一版**；原始包（SWF / 清单 / cg1）**不落盘**。
/// 旧的逐表目录 `v<版本>/` 在 load 时被清掉，触发重新下载。
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../domain/gameinfo.dart';

class GameInfoStore {
  GameInfoStore(this.dir, {String? tmpDir}) : tmpDir = tmpDir ?? dir;

  final String dir;

  /// 写盘暂存目录。与 [dir] **必须在同一块硬盘**（rename 才是原子的）。
  final String tmpDir;

  File get _stagingBundle => File(p.join(tmpDir, 'gameinfo_bundle.tmp'));

  /// 某版本的 bundle 文件。
  File _bundleFile(String version) =>
      File(p.join(dir, 'v$version.bundle.json'));

  GameInfoState? _state;

  /// 当前快照元信息（null = 没有可用快照）。
  GameInfoState? get state => _state;

  /// 读 `state.json`；清暂存残留与旧的逐表目录；bundle 缺失则当无快照。
  Future<void> load() async {
    await _cleanTmp();
    _cleanLegacyVersionDirs();
    final f = File(p.join(dir, 'state.json'));
    if (!await f.exists()) {
      _state = null;
      return;
    }
    try {
      _state = GameInfoState.fromJson(jsonDecode(await f.readAsString()));
    } on Object {
      _state = null;
    }
    // state 指向的 bundle 不存在（坏档）：当无快照，触发重新下载。
    final s = _state;
    if (s != null && !await _bundleFile(s.version).exists()) {
      _state = null;
    }
  }

  /// 读当前版本 bundle 的原始 JSON 文本（没有快照返回 null）。
  /// 解码交给调用方在 isolate 里做。
  Future<String?> readBundleRaw() async {
    final s = _state;
    if (s == null) return null;
    final f = _bundleFile(s.version);
    if (!await f.exists()) return null;
    try {
      return await f.readAsString();
    } on Object {
      return null;
    }
  }

  /// 原子落盘一版：bundle 暂存 → rename 成 `v<版本>.bundle.json` → 写 `state.json`
  /// → 删旧 bundle / 旧逐表目录。
  ///
  /// [tables] 的 value 若已是 JSON 文本（在线解析 isolate 产出），直接内嵌，
  /// 避免 decode 再 encode 一遍。
  /// 返回写入的 bundle 文本（调用方可直接在 isolate 解码后应用到内存，
  /// 不必再读一次盘）。
  Future<String> writeLatest({
    required GameInfoState state,
    required Map<String, Object?> tables,
  }) async {
    final bundleText = _joinBundle(tables);

    final staging = _stagingBundle;
    staging.parent.createSync(recursive: true);
    staging.writeAsStringSync(bundleText, flush: true);

    Directory(dir).createSync(recursive: true);
    final target = _bundleFile(state.version);
    // 同盘替换失败时保留旧文件，禁止先删除或直接覆盖旧缓存。
    staging.renameSync(target.path);

    // **先写 state（指向新版本），再删旧 bundle**，崩溃时不会指向已删内容。
    final stateFile = File(p.join(dir, 'state.json'));
    final tmpState = File(p.join(tmpDir, 'state.json.tmp'));
    tmpState.parent.createSync(recursive: true);
    tmpState.writeAsStringSync(jsonEncode(state.toJson()), flush: true);
    tmpState.renameSync(stateFile.path);
    _state = state;

    // 只留最新一版：删旧 bundle 与旧逐表目录。
    _cleanLegacyVersionDirs();
    if (Directory(dir).existsSync()) {
      await for (final e in Directory(dir).list()) {
        if (e is File &&
            RegExp(r'^v\d+\.bundle\.json$').hasMatch(p.basename(e.path)) &&
            e.path != target.path) {
          try {
            e.deleteSync();
          } on Object {
            /* 删不掉就算了 */
          }
        }
      }
    }
    return bundleText;
  }

  /// 把 `{表名: 表内容}` 拼成一个 bundle JSON 文本。
  /// value 已是合法 JSON 字符串就直接内嵌；否则 jsonEncode。
  static String _joinBundle(Map<String, Object?> tables) {
    final buf = StringBuffer('{');
    var first = true;
    for (final e in tables.entries) {
      if (!first) buf.write(',');
      first = false;
      final content = e.value is String
          ? e.value as String
          : jsonEncode(e.value);
      buf.write('${jsonEncode(e.key)}:$content');
    }
    buf.write('}');
    return buf.toString();
  }

  /// 删旧的逐表格式目录 `v<版本>/`（新格式不兼容，清掉以便重新下载）。
  void _cleanLegacyVersionDirs() {
    final d = Directory(dir);
    if (!d.existsSync()) return;
    for (final e in d.listSync()) {
      if (e is Directory && RegExp(r'^v\d+$').hasMatch(p.basename(e.path))) {
        try {
          e.deleteSync(recursive: true);
        } on Object {
          /* 删不掉就算了 */
        }
      }
    }
  }

  Future<void> _cleanTmp() async {
    try {
      final b = _stagingBundle;
      if (b.existsSync()) b.deleteSync();
      final s = File(p.join(tmpDir, 'state.json.tmp'));
      if (s.existsSync()) s.deleteSync();
    } on Object {
      /* 清不掉就算了 */
    }
  }
}
