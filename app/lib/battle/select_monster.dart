/// 「本轮选中哪只怪」—— 神兽森林（`mapURL` 以 `beast_` 开头）专属。
///
/// 官方判据与发送时机：`LoadBattleAssetCmd.as:171-186`（`isPetForest_Level()` 为真时
/// 先发一次 `scene.copyHandler.getSelectMonster`，回包才 `buildMonsters`）。
///
/// **为什么这包不能只看不发**（2026-10-28 掉线事故）：神兽森林一关有 5~6 只部位怪，
/// 每轮只打**其中一只**，但进本回包 `drops` 是**整关每只怪各一份**；服务端只认
/// 「本轮选中那只」的掉落，领到别人的就回 `500 怪物数据异常` 并**当场踢下线**。
library;

/// 从 `getSelectMonster` 回包里取出**本关本轮选中的怪 id**。
///
/// 回包实测形状（2026-10-28 真服，`app/tool/probe_forest.dart` 打出来的原文）：
/// ```json
/// {
///   "code": 200,
///   "selectMonster": {
///     "300101": {"700103": [100, 1]},
///     "300102": { ... },
///     "time": ...
///   }
/// }
/// ```
/// * 外层键是**关卡 id**（另夹着 `time` 这种非关卡键，不管它）；
/// * 内层是 `{怪id: [出生点 id, 序号]}` —— 那两个数字我们用不上（客户端摆怪用），
///   这里**只取键**；
/// * 每关只有**一个**怪（"只打一只"），所以正常返回单元素集合。
///
/// **认不出 / 没有这一关 / code 非 200 → 返回 `null`**。调用方必须据此
/// **一件掉落都不领**：不知道哪只在场，就必然领到不在场的怪。
Set<int>? selectedMonsterIdsOf(Object? resp, int mid) {
  if (resp is! Map) return null;
  final code = resp['code'];
  if (code != null && _asId(code) != 200) return null;
  final sel = resp['selectMonster'];
  if (sel is! Map) return null;
  final row = sel['$mid'] ?? sel[mid];
  if (row == null) return null;
  final out = <int>{};
  if (row is Map) {
    for (final k in row.keys) {
      final id = _asId(k);
      if (id > 0) out.add(id);
    }
  } else if (row is List) {
    for (final e in row) {
      final id = _asId(e);
      if (id > 0) out.add(id);
    }
  } else {
    final id = _asId(row);
    if (id > 0) out.add(id);
  }
  return out.isEmpty ? null : out;
}

/// 一件掉落属于哪只怪（回包 `drops[i].monsterId`）。认不出 → 0。
int dropMonsterIdOf(Object? raw) {
  if (raw is! Map) return 0;
  return _asId(raw['monsterId']);
}

/// 数字 / 数字字符串 → int；其它 → 0。
int _asId(Object? v) {
  if (v is num) return v.toInt();
  if (v is String) return int.tryParse(v.trim()) ?? 0;
  return 0;
}
