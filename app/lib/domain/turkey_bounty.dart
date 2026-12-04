import '../core/util.dart';
import 'function_open.dart';

Map<Object?, Object?> _map(Object? value) => value is Map ? value : const {};
Map<Object?, Object?> _row(Object? table, Object id) {
  final rows = _map(table);
  return _map(rows['$id'] ?? rows[id]);
}

int? _integer(Object? value) => int.tryParse('$value');

class TurkeyBountyStage {
  const TurkeyBountyStage({
    required this.mid,
    required this.name,
    required this.monsterId,
    required this.probability,
  });
  final int mid;
  final String name;
  final int monsterId;
  final double probability;
}

class TurkeyBountyState {
  const TurkeyBountyState({
    required this.known,
    this.activityId = 0,
    this.total = 0,
    this.remaining = 0,
    this.reason,
    this.stage,
  });
  final bool known;
  final int activityId;
  final int total;
  final int remaining;
  final String? reason;
  final TurkeyBountyStage? stage;
}

/// Config and current save only: no elite fallback and no paid repeat.
TurkeyBountyState turkeyBountyState({
  required Object? Function(String) tables,
  required Object? info,
  required DateTime now,
}) {
  const unknown = TurkeyBountyState(known: false, reason: '活动资料未就绪');
  final common = _row(tables('Common'), 1),
      actCommon = _row(tables('ActivityCommon'), 1);
  final activityId = _integer(actCommon['catchChickId']);
  final total = _integer(common['dungeonActivityMax']);
  if (activityId == null ||
      activityId <= 0 ||
      total == null ||
      total <= 0 ||
      activityId != _integer(actCommon['xiongShouId'])) {
    return unknown;
  }
  final activity = _row(tables('Activity'), activityId);
  if (activity.isEmpty || !'${activity['name']}'.contains('抓火鸡')) {
    return unknown;
  }
  final entry = ActivityEntry(
    id: activityId,
    name: '${activity['name']}',
    shelfTime: '${activity['shelfTime'] ?? ''}',
    underTime: '${activity['underTime'] ?? ''}',
    showShelfTime: '${activity['showShelfTime'] ?? ''}',
    showUnderTime: '${activity['showUnderTime'] ?? ''}',
    weekDay: '${activity['weekDay'] ?? '0;1;2;3;4;5;6'}',
    posName: '${activity['posName'] ?? ''}',
  );
  if (entry.startAt == null || entry.endAt == null) return unknown;
  if (!entry.isActive(now)) {
    return TurkeyBountyState(
      known: true,
      activityId: activityId,
      total: total,
      reason: entry.endedAt(now) ? '活动已结束' : '活动未开放',
    );
  }
  final save = _map(info);
  final levels = [
    for (final role in ['p1', 'p2']) _integer(_map(save[role])['level']) ?? 0,
  ];
  final level = levels.reduce((a, b) => a > b ? a : b);
  if (level <= 0 ||
      save['dungeon'] is! Map ||
      save['everyDaySetting'] is! Map) {
    return unknown;
  }
  final used = _integer(
    _map(save['everyDaySetting'])['dungeonActivityCnt'] ?? 0,
  );
  if (used == null || used < 0) return unknown;
  final remaining = (total - used).clamp(0, total);
  if (remaining == 0) {
    return TurkeyBountyState(known: true, activityId: activityId, total: total);
  }
  final monsters = '${common['dungeonActivityMonsterIDs'] ?? ''}'
      .split(';')
      .map(int.tryParse)
      .whereType<int>()
      .where((n) => n > 0)
      .toSet();
  final stages = tables('DungeonActivity'), dungeons = tables('Dungeon');
  if (stages is! Map || dungeons is! Map || monsters.isEmpty) return unknown;
  final candidates = <TurkeyBountyStage>[];
  for (final element in stages.entries) {
    final row = _map(element.value), mid = _integer(row['id'] ?? element.key);
    final monster = _integer(row['monsterID']),
        need = _integer(row['rolelevel']);
    if (mid == null ||
        mid <= 0 ||
        monster == null ||
        !monsters.contains(monster) ||
        need == null ||
        level < need ||
        asInt(row['isDungeonActivity']) != 1) {
      continue;
    }
    final dungeon = _row(dungeons, mid), record = _row(save['dungeon'], mid);
    final maximum = _integer(dungeon['dailyCountMax']);
    final used = _integer(record['dailyCount'] ?? 0);
    final chance = double.tryParse('${row['probability']}');
    if (_integer(dungeon['difficult']) != 0 ||
        asInt(record['passNum']) < 1 ||
        maximum == null ||
        maximum < -1 ||
        used == null ||
        used < 0 ||
        maximum >= 0 && used >= maximum ||
        chance == null ||
        !chance.isFinite) {
      continue;
    }
    candidates.add(
      TurkeyBountyStage(
        mid: mid,
        name: '${row['name'] ?? '普通主线'}',
        monsterId: monster,
        probability: chance,
      ),
    );
  }
  candidates.sort((a, b) {
    final byChance = b.probability.compareTo(a.probability);
    return byChance == 0 ? b.mid.compareTo(a.mid) : byChance;
  });
  return TurkeyBountyState(
    known: true,
    activityId: activityId,
    total: total,
    remaining: remaining,
    stage: candidates.firstOrNull,
    reason: candidates.isEmpty ? '没有适用免费主线' : null,
  );
}

bool turkeyDropClaimable(Object? raw, int monsterId) =>
    raw is Map &&
    _integer(raw['monsterId']) == monsterId &&
    raw['type'] != 'exp' &&
    !(raw['type'] == 'coin' &&
        const ['exp', 'petExp', 'petEXP'].contains(raw['subType']));
