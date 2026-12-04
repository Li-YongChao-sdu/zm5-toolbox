import '../domain/snapshot.dart';

/// 资产快照：记录每个「账号:槽」最新 / 上一次两份，供资产面板显示变化量。
///
/// **只存内存、不落盘** —— 与存档/背包同源：会话内有效，退出/重启即清
/// （官方客户端亦不本地缓存资产历史）。
class SnapshotService {
  final Map<String, ({Snapshot? prev, Snapshot? latest})> _rows = {};

  Snapshot? latest(String key) => _rows[key]?.latest;

  Snapshot? previous(String key) => _rows[key]?.prev;

  /// 记一次快照（旧的 latest 滚成 prev）。
  Future<void> record(String key, Snapshot snap) async {
    final old = _rows[key];
    _rows[key] = (prev: old?.latest, latest: snap);
  }

  /// 相对上一次快照的变化量（`latest - prev`）。
  Map<String, int> delta(String key) {
    final r = _rows[key];
    final prev = r?.prev;
    final latest = r?.latest;
    if (prev == null || latest == null) return const <String, int>{};
    return prev.diffTo(latest);
  }
}
