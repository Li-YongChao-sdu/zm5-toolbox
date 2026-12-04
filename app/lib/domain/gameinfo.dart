/// 配置表更新的**进度 / 状态值对象** —— 纯数据（无 IO，DEV.md §3.1）。
///
/// 原在 `gameinfo/`（`service.dart` / `snapshot.dart`），那里含 IO 与后台 isolate 解析，
/// 故类型下沉 `domain/`：UI 只读这几个类型、不 import `gameinfo/`（A7）。
/// 实例仍由 `bootstrap.dart` 的 `runtimeProvider.gameInfo` 提供。
library;

/// 更新阶段。
enum GameInfoStage { idle, checking, downloading, parsing, done, failed }

/// 更新进度（UI 订阅）。
class GameInfoUpdate {
  const GameInfoUpdate({
    this.stage = GameInfoStage.idle,
    this.fraction = 0,
    this.detail = '',
    this.error,
  });

  final GameInfoStage stage;

  /// 0~1（按字节加权：③ 主 SWF 46% / ⑤ cg1 52%）。
  final double fraction;
  final String detail;
  final String? error;

  bool get busy =>
      stage == GameInfoStage.checking ||
      stage == GameInfoStage.downloading ||
      stage == GameInfoStage.parsing;

  bool get failed => stage == GameInfoStage.failed;
}

/// 当前生效的线上快照信息。
class GameInfoState {
  const GameInfoState({
    required this.version,
    required this.display,
    required this.resourceDate,
    required this.swfName,
    required this.fetchedAt,
    this.tableCount = 0,
  });

  final String version;
  final String display;
  final String resourceDate;
  final String swfName;
  final DateTime fetchedAt;

  /// 大于零表示此快照已按完整配置包保存，旧的清单式缓存为零。
  final int tableCount;

  Map<String, Object?> toJson() => {
    'version': version,
    'display': display,
    'resourceDate': resourceDate,
    'swfName': swfName,
    'fetchedAt': fetchedAt.toIso8601String(),
    'tableCount': tableCount,
  };

  static GameInfoState? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final version = raw['version'];
    if (version is! String || version.isEmpty) return null;
    return GameInfoState(
      version: version,
      tableCount: raw['tableCount'] is int && (raw['tableCount'] as int) > 0
          ? raw['tableCount'] as int
          : 0,
      display: raw['display'] is String
          ? raw['display'] as String
          : 'v$version',
      resourceDate: raw['resourceDate'] is String
          ? raw['resourceDate'] as String
          : '',
      swfName: raw['swfName'] is String ? raw['swfName'] as String : '',
      fetchedAt:
          DateTime.tryParse('${raw['fetchedAt']}') ??
          DateTime.fromMillisecondsSinceEpoch(0),
    );
  }
}
