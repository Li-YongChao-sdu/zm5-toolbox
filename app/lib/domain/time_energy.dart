/// 时光能量兑换的纯逻辑（面板与任务共用一份口径）。
///
/// 官方依据（`swf/decompiled/scripts/modules/timeBoat/`）：
/// * 货币 = 存档 `energy`（`coin:energy`，`UserModelManager.as:436`）；
/// * 四条兑换链：`type=0` 关卡次数 / `1` 藏宝洞 / `2` 镇妖塔 / `4` 共享宝箱
///   （`TimeBoatProxy.as:34-65`、`ServerConst.as:444-452`）；
/// * 可见性：`showDungeonId == -1 || 已通关`，且 `等级 >= showLevel`
///   （`TimeEnergyView.as:80-86`）；
/// * 目标「还需不需要兑换」：`TimeEnergyView.Item.updateNum`。
///
/// 本文件只读配置 + 存档，不发包。
library;

import '../core/util.dart';

/// 兑换路由（官方 `ServerConst.as:444-452`）。
const String kCopyBuyCountByEnergyRoute =
    'scene.activityHandler.copyBuyCountByEnergy';
const String kBuyLandformChallengeCntRoute =
    'scene.activityHandler.buyLandformChallengeCnt';
const String kBuyDemonTowerCntRoute = 'scene.activityHandler.buyDemonTowerCnt';
const String kBuyDungeonTreasureCntRoute =
    'scene.activityHandler.buyDungeonTreasureCnt';

/// `type → 路由`（官方 `TimeBoatProxy.buy` 的四个分支）。
const Map<int, String> kTimeEnergyRoutes = <int, String>{
  0: kCopyBuyCountByEnergyRoute,
  1: kBuyLandformChallengeCntRoute,
  2: kBuyDemonTowerCntRoute,
  4: kBuyDungeonTreasureCntRoute,
};

/// 配置表名。
const String kTimeEnergyTable = 'TimeEnergy';
const String kCommonTable = 'Common';
const String kDungeonTreasureShareTable = 'DungeonTreasureShare';

/// `-1` 哨兵（旧解析器会写成 `268435455`；判定用 [isNoLimit]）。
const int kNoDungeonSentinel = 268435455;

/// 一个 `TimeEnergy` 配置行。
class TimeEnergyRow {
  const TimeEnergyRow({
    required this.id,
    required this.name,
    required this.type,
    required this.cost,
    required this.weeklyMax,
    required this.row,
  });

  final int id;
  final String name;
  final int type;

  /// 单次消耗的时光能量（`consume_count`）。
  final int cost;

  /// 周额度上限（`weekChangeNum`）。
  final int weeklyMax;
  final Map<String, Object?> row;
}

/// `TimeEnergy` 全部行，按官方 `order`、次 `id` 排序。
List<TimeEnergyRow> timeEnergyRows(Object? table) {
  if (table is! Map) return const <TimeEnergyRow>[];
  final rows = <TimeEnergyRow>[];
  for (final e in table.entries) {
    final v = e.value;
    if (v is! Map) continue;
    final m = Map<String, Object?>.from(v);
    final id = asInt(m['id'], orElse: asInt(e.key));
    if (id <= 0) continue;
    rows.add(
      TimeEnergyRow(
        id: id,
        name: '${m['name'] ?? '兑换 $id'}',
        type: asInt(m['type']),
        cost: asInt(m['consume_count']),
        weeklyMax: asInt(m['weekChangeNum']),
        row: m,
      ),
    );
  }
  rows.sort((a, b) {
    final o = asInt(a.row['order']).compareTo(asInt(b.row['order']));
    return o != 0 ? o : a.id.compareTo(b.id);
  });
  return rows;
}

/// 官方可见性（`TimeEnergyView.as:80-86`）。
bool timeEnergyVisible(
  TimeEnergyRow row,
  Map<int, int>? passedLevels,
  int level,
) {
  final showDungeonId = asInt(row.row['showDungeonId'], orElse: 0);
  final gateOpen = showDungeonId <= 0 ||
      isNoLimit(showDungeonId) ||
      (passedLevels != null && (passedLevels[showDungeonId] ?? 0) > 0);
  if (!gateOpen) return false;
  return level >= asInt(row.row['showLevel'], orElse: 0);
}

/// 目标状态（还需不需要兑换 / 展示文案 / `type=0` 要发的 mid）。
({bool needed, String label, int? mid}) timeEnergyTargetOf(
  TimeEnergyRow row,
  Map<String, Object?>? info,
  Object? Function(String table) tables,
) {
  switch (row.type) {
    case 0:
      final dungeon = info == null ? null : _sub(info, 'dungeon');
      for (final part in '${row.row['dungeonId'] ?? ''}'.split(';')) {
        final mid = int.tryParse(part.trim());
        if (mid == null) continue;
        final rec = _bucketById(dungeon, mid);
        final used = rec is Map ? asInt(rec['dailyCount']) : 0;
        if (used > 0) {
          return (needed: true, label: '关卡 $mid 今日已用 $used 次', mid: mid);
        }
      }
      return (needed: false, label: '该组关卡今日尚无已用次数', mid: null);
    case 1:
      final max = _commonInt(tables, 'cardChallengeMaxNum');
      final used =
          asInt(_sub(info, 'everyDaySetting')?['landformChallengeCnt']);
      final remain = (max - used) > 0 ? (max - used) : 0;
      return (needed: remain < max, label: '剩余 $remain/$max 次', mid: null);
    case 2:
      final max = _commonInt(tables, 'demonTowerChallengeNumMax');
      final count = asInt(_sub(info, 'demonTower')?['count']);
      return (needed: count < max, label: '剩余 $count/$max 次', mid: null);
    case 4:
      final shareId = asInt(row.row['dungeonTreasureShareId']);
      final bucket = _bucketById(info?['dungeonTreasure'], shareId);
      final remain = asInt(
        bucket is Map ? bucket['remainCnt'] : (bucket is num ? bucket : null),
      );
      final maxRow = _bucketById(tables(kDungeonTreasureShareTable), shareId);
      final max = maxRow is Map ? asInt(maxRow['challengeNumMax']) : 0;
      if (max <= 0) {
        return (needed: false, label: '剩余 $remain 次（缺上限配置）', mid: null);
      }
      return (needed: remain < max, label: '剩余 $remain/$max 次', mid: null);
  }
  return (needed: false, label: '—', mid: null);
}

/// 周已用（`info.everyWeekSetting.timeEnergy[id]`）。
int timeEnergyWeeklyUsed(Map<String, Object?>? info, int id) {
  final ew = info == null ? null : _sub(info, 'everyWeekSetting');
  final te = ew == null ? null : ew['timeEnergy'];
  if (te is! Map) return 0;
  return asInt(te['$id'] ?? te[id]);
}

/// 当前能量（`info.energy`）。
int timeEnergyBalance(Map<String, Object?>? info) =>
    asInt(info?['energy']);

/// 兑换不可用的原因（null = 可兑换）。数据判据优先于登录态。
String? timeEnergyBlockReason({
  required bool online,
  required int energy,
  required int cost,
  required int weeklyUsed,
  required int weeklyMax,
  required bool needed,
}) {
  if (energy < cost) return '能量不足';
  if (weeklyUsed >= weeklyMax) return '周额度用尽';
  if (!needed) return '当前无需兑换';
  if (!online) return '未登录';
  return null;
}

/// 兑换请求体（`type=0` 带 `dungeonId`，其余只带 `energyId`）。
///
/// 官方 `TimeBoatProxy.buy` 的请求体是**固定两个键**、`dungeonId` 初值 0：
/// 名单里没有"今天用过次"的关卡时就发 `0`（`TimeBoatProxy.as:29-58`）。
Map<String, Object?> timeEnergyBody(
  TimeEnergyRow row, {
  int? mid,
}) {
  final body = <String, Object?>{'energyId': row.id};
  if (row.type == 0) body['dungeonId'] = mid ?? 0;
  return body;
}

/// 回包里第一个「非时光能量」的消耗项（null = 全是 `coin/energy`）。
String? nonEnergyConsumeOf(Object? resp) {
  if (resp is! Map) return null;
  final consume = resp['consume'];
  if (consume is! List) return null;
  for (final e in consume) {
    if (e is! Map) continue;
    if ('${e['type']}' != 'coin' || '${e['subType']}' != 'energy') {
      return '$e';
    }
  }
  return null;
}
Map<String, Object?>? _sub(Map<String, Object?>? info, String key) {
  final v = info?[key];
  return v is Map ? v.cast<String, Object?>() : null;
}

Object? _bucketById(Object? container, int id) {
  if (container is Map) {
    if (container.containsKey(id)) return container[id];
    return container['$id'];
  }
  if (container is List) {
    for (final e in container) {
      if (e is Map && asInt(e['id'], orElse: -1) == id) return e;
    }
  }
  return null;
}

int _commonInt(Object? Function(String table) tables, String key) {
  final row = tables(kCommonTable);
  if (row is! Map) return 0;
  final r = row['1'] ?? row[1];
  return r is Map ? asInt(r[key]) : 0;
}
