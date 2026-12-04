/// 完整下载、解析并缓存配置包，生成表由安装包提供。
///
/// 一条链、零启发式：
/// ```
/// zmhj2.htm → v<版本><后缀>.htm → v<版本>.swf(读清单名) → gameresources_*.xml → cg1_*.swf
/// ```
/// 变更检测走**版本号**（平时只 1 个 5KB 请求）；失败 = **不更新**（保持现状）。
library;

import 'dart:async';
import 'dart:convert';
import 'dart:isolate';

import 'package:flutter/foundation.dart';

import '../core/asset_reader.dart';
import '../core/clock.dart';
import '../core/log_events.dart';
import '../core/logger.dart';
import '../domain/gameinfo.dart';
import 'cg1.dart';
import 'snapshot.dart';
import 'source.dart';
import 'table_codec.dart';
import 'version.dart';

/// **后台解析的 isolate 入口**（必须在类外，见下）。
///
/// 闭包若定义在 `GameInfoService` 的实例方法里，会连带捕获 `this`（整个 service，
/// 含 `GameInfoSource` 的 `HttpClient`）。真下载之后 HttpClient 里挂着 keep-alive
/// 空闲连接（内部有 pending 的 `_Future`），`Isolate.run` 拷不过去，直接抛
/// `Illegal argument in isolate message: object is unsendable` —— 配置更新就卡在
/// 解析这一步（线上实测，V47.6）。放类外后闭包只捕获 [bytes] 一个可发送参数。
Future<Map<String, String>> _parseTablesInIsolate(Uint8List bytes) =>
    Isolate.run(() => encodeTables(bytes));

/// 解码 bundle 单文件的 isolate 入口（顶层函数，满足 A4）。
/// 只传一个大 JSON 字符串（拷贝成本低），解码在后台、不卡 UI。
/// 保留每张表的 Map、List、标量和引用关系。
/// bundle 解码（**主 isolate，同步**）。
///
/// 启动阶段在 runApp 之前调用；下载后由 [_decodeBundleInIsolate] 后台解码。
Map<String, Object?> _decodeBundle(String raw) {
  final root = jsonDecode(raw);
  if (root is! Map) return <String, Object?>{};
  final out = <String, Object?>{};
  for (final e in root.entries) {
    if (e.key is String) {
      out[e.key as String] = decodeConfigTable(e.value);
    }
  }
  return out;
}

/// bundle 解码（**子 isolate**）——只用于下载后：此时 UI 已显示「加载中」，
/// 解码不该卡住加载动画。拷贝大 Map 的开销在可接受范围（下载是一次性的）。
Future<Map<String, Object?>> _decodeBundleInIsolate(String raw) =>
    Isolate.run(() => _decodeBundle(raw));

/// 内置 baseline 取表函数（测试可注入）。
typedef TableLoader = Future<Map<String, Object?>> Function(String table);

/// 默认从 `assets/gameinfo/<表>.json` 读（仅测试注入路径用；真实启动走
/// [_readBaselineRaw] 并发读 + isolate 解码，见 init）。
Future<Map<String, Object?>> _rootBundleTable(String table) async {
  try {
    final raw = await readAsset('assets/gameinfo/$table.json');
    final v = jsonDecode(raw);
    return v is Map ? v.cast<String, Object?>() : <String, Object?>{};
  } on Object {
    return <String, Object?>{};
  }
}

class GameInfoService {
  GameInfoService({
    required this.store,
    required this.source,
    required this.log,
    required this.clock,
    TableLoader? baseline,
  }) : _baseline = baseline ?? _rootBundleTable;

  final GameInfoStore store;
  final GameInfoSource source;
  final Logger log;
  final Clock clock;
  final TableLoader _baseline;

  /// 进度（UI 订阅）。
  final ValueNotifier<GameInfoUpdate> update = ValueNotifier<GameInfoUpdate>(
    const GameInfoUpdate(),
  );

  /// 当前线上快照（null = 只吃内置 baseline）。
  final ValueNotifier<GameInfoState?> snapshot = ValueNotifier<GameInfoState?>(
    null,
  );

  /// 是否已有可读取的配置快照。
  /// UI 据此在未就绪时显示「配置加载中」，而不是空任务库。
  final ValueNotifier<bool> hotTablesReady = ValueNotifier<bool>(false);

  void _setReady(bool v) {
    if (hotTablesReady.value != v) hotTablesReady.value = v;
  }

  /// 生效中的热表（baseline + 快照覆盖）。
  final Map<String, Object?> _tables = <String, Object?>{};

  /// 内置 baseline 的版本信息（`assets/gameinfo/_meta.json`）。
  Map<String, Object?> _meta = <String, Object?>{};

  bool _initialized = false;

  /// 旧格式或损坏快照在下一次 [check] 时重新下载。
  bool _needsRefresh = false;

  /// 当前生效版本，如 `V47.5`。
  String get displayVersion =>
      snapshot.value?.display ?? '${_meta['display'] ?? '未知'}';

  /// 数据来自哪里（给设置页显示）。
  String get originLabel => snapshot.value == null ? '内置 baseline' : '线上快照';

  /// 一张热表（没有返回 null）。
  Object? table(String name) => _tables[name];

  /// 表名 → 条目数（诊断）。
  Map<String, int> get tableSizes => {
    for (final e in _tables.entries)
      e.key: e.value is Map
          ? (e.value as Map).length
          : e.value is List
          ? (e.value as List).length
          : -1,
  };

  /// 启动：读快照 + 预载 baseline（**不联网**）。
  Future<void> init() async {
    if (_initialized) return;
    _initialized = true;
    await store.load();
    snapshot.value = store.state;
    try {
      final raw = await readAsset('assets/gameinfo/_meta.json');
      final v = jsonDecode(raw);
      if (v is Map) _meta = v.cast<String, Object?>();
    } on Object {
      _meta = <String, Object?>{};
    }

    // 生成表不在官方配置包内，由安装包加载。
    for (final name in Cg1Bundle.generatedTables) {
      final t = await _baseline(name);
      if (t.isNotEmpty) _tables[name] = t;
    }

    // 完整快照从一个文件恢复，保留每张表的原始数据类型。
    final bundleRaw = await store.readBundleRaw();
    if (bundleRaw != null) {
      Map<String, Object?> decoded;
      try {
        decoded = _decodeBundle(bundleRaw);
      } on Object catch (error) {
        _needsRefresh = true;
        log.warn('gameinfo', '配置缓存读取失败，将重新下载：$error');
        return;
      }
      _tables.addAll(decoded);
      _setReady(decoded.isNotEmpty);
      // 旧版清单式快照没有全量计数，同版本也需要升级缓存。
      if ((store.state?.tableCount ?? 0) == 0 ||
          store.state?.tableCount != decoded.length) {
        _needsRefresh = true;
        log.info('gameinfo', '配置缓存需要升级，将在启动检查时下载完整配置');
      }
    }
  }

  /// 静默检查（版本号没变 → 一个请求就结束）。
  Future<void> check() async {
    final need = _needsRefresh;
    _needsRefresh = false;
    await _run(force: need);
    if (need && update.value.stage == GameInfoStage.failed) {
      _needsRefresh = true;
    }
  }

  /// 全量拉取（忽略版本比对）。
  Future<void> refresh() => _run(force: true);

  Future<void> _run({required bool force}) async {
    if (update.value.busy) return;
    _emit(
      const GameInfoUpdate(
        stage: GameInfoStage.checking,
        fraction: 0.02,
        detail: '检查更新…',
      ),
    );
    try {
      final page = parseGamePage(await source.getText(kGamePageUrl));
      if (page == null) {
        throw const GameInfoException('游戏页里找不到本作入口（特征串 $kResourceDirMarker）');
      }
      final cur = store.state;
      if (!force && cur != null && cur.version == page.version) {
        final update = GameInfoUpdate(
          stage: GameInfoStage.done,
          fraction: 1,
          detail: '已是最新 ${page.display}',
        );
        _emit(update);
        // 版本确认（启动时那一行就是这里出的：用户要看到「配置 V47.x」才算启动完）。
        log.info('gameinfo', configLine(version: page.display));
        return;
      }
      final state = await _download(page);
      _needsRefresh = false;
      snapshot.value = state;
      _emit(
        GameInfoUpdate(
          stage: GameInfoStage.done,
          fraction: 1,
          detail: '当前配置 ${page.display}（资源 ${state.resourceDate}）',
        ),
      );
      log.info(
        'gameinfo',
        configLine(version: page.display, from: cur?.display),
      );
    } on Object catch (e) {
      _emit(
        GameInfoUpdate(
          stage: GameInfoStage.failed,
          detail: '更新失败（保持现状）',
          error: '$e',
        ),
      );
      log.warn(
        'gameinfo',
        '${configLine(version: displayVersion, failed: true)}：$e',
      );
    }
  }

  Future<GameInfoState> _download(GamePage page) async {
    // ② 入口页 → 主 SWF 名
    final entry = await source.getText(page.entryUrl);
    final swfName = parseSwfName(entry) ?? 'v${page.version}.swf';

    // ③ 主 SWF → 清单名（0.02 → 0.46）
    final swfUrl = page.baseDir + swfName;
    final swf = await source.get(
      swfUrl,
      onProgress: (r, t) => _progress(0.02, 0.44, r, t, '下载客户端信息'),
    );
    GameInfoSource.expectSwf(swf, swfUrl);
    final manifestName = manifestNameOf(swf);
    if (manifestName == null) {
      throw GameInfoException('主 SWF 里找不到清单名（$swfName）');
    }

    // ④ 清单 → 配置包路径（0.47）
    _emit(
      const GameInfoUpdate(
        stage: GameInfoStage.downloading,
        fraction: 0.47,
        detail: '读取资源清单…',
      ),
    );
    final manifestXml = await source.getText(
      '${page.baseDir}assets/data/$manifestName',
    );
    final configPath = configPathOf(manifestXml);
    if (configPath == null) {
      throw GameInfoException('资源清单里找不到 config（$manifestName）');
    }

    // ⑤ cg1 → 热表（0.48 → 0.99）
    final cg1 = await source.get(
      page.baseDir + configPath,
      onProgress: (r, t) => _progress(0.48, 0.51, r, t, '下载配置包'),
    );
    _emit(
      const GameInfoUpdate(
        stage: GameInfoStage.parsing,
        fraction: 0.99,
        detail: '解析配置表…',
      ),
    );

    // 后台完整解析。任何表失败都在写盘前中止，保留之前的配置。
    //
    // 注意：isolate 入口必须是**类外的顶层函数** [_parseTablesInIsolate]，
    // 不能把闭包写在这个实例方法里 —— 那样会连带捕获 `this`（整个 service，
    // 含 `HttpClient`/`Logger`，真下载后挂着 keep-alive 连接与打开的文件句柄），
    // `Isolate.run` 拷不过去 → `Illegal argument in isolate message: object is unsendable`，
    // 配置更新就卡在"解析"这一步、回落空表（2026-10-12 安卓实测；桌面端同样会中）。
    final sw = Stopwatch()..start();
    log.debug('gameinfo', '后台解析完整配置包…');
    final encoded = await _parseTablesInIsolate(cg1);
    sw.stop();
    if (encoded.isEmpty) throw const GameInfoException('配置包解析为空');
    log.debug(
      'gameinfo',
      '后台解析完成：${encoded.length} 张，用时 ${sw.elapsedMilliseconds}ms',
    );

    final state = GameInfoState(
      version: page.version,
      display: page.display,
      resourceDate:
          RegExp(r'cg1_(\d{8})_\d+\.swf').firstMatch(configPath)?.group(1) ??
          '',
      swfName: swfName,
      fetchedAt: clock.now(),
      tableCount: encoded.length,
    );
    final bundleText = await store.writeLatest(state: state, tables: encoded);
    // 应用到内存：bundle 文本一次 isolate 解码（不卡 UI，只传一个大字符串）。
    final decoded = await _decodeBundleInIsolate(bundleText);
    _tables.removeWhere((k, _) => !Cg1Bundle.generatedTables.contains(k));
    _tables.addAll(decoded);
    _setReady(decoded.isNotEmpty);
    return state;
  }

  /// 按字节推进进度（[from] 起点 / [span] 本段占比）。
  void _progress(
    double from,
    double span,
    int received,
    int total,
    String label,
  ) {
    final ratio = total > 0 ? (received / total).clamp(0.0, 1.0) : 0.5;
    _emit(
      GameInfoUpdate(
        stage: GameInfoStage.downloading,
        fraction: (from + span * ratio).clamp(0.0, 1.0),
        detail:
            '$label ${(received / 1048576).toStringAsFixed(1)}MB'
            '${total > 0 ? '/${(total / 1048576).toStringAsFixed(1)}MB' : ''}',
      ),
    );
  }

  void _emit(GameInfoUpdate v) => update.value = v;

  void dispose() {
    source.close();
    update.dispose();
    snapshot.dispose();
    hotTablesReady.dispose();
  }
}

/// 在 isolate 中解析并编码全部配置表。
///
/// **为什么必须是顶层函数**：`Isolate.run` 的闭包若写在 [GameInfoService] 的
/// 实例方法里，Dart 会把 `this` 一起捕获进闭包 context，于是
/// `GameInfoService → Logger → _raf`（打开的文件句柄）被当作 isolate 消息
/// 的一部分去序列化，而 `RandomAccessFile` **不可发送** → 每次真实更新配置
/// 必然抛 `Illegal argument in isolate message` 并回落空表。
/// 所以解析走顶层的 `encodeTables`（闭包只捕获 `Uint8List`）。
