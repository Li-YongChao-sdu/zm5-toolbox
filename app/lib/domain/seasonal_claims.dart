/// Seasonal free claims: configuration and archive decisions only, without IO.
library;

const _beijingOffset = Duration(hours: 8);

Map<Object?, Object?>? _map(Object? value) => value is Map ? value : null;
int? _int(Object? value) => int.tryParse('$value');

/// A configured activity window, compared to an absolute server timestamp.
class SeasonalClaimActivity {
  const SeasonalClaimActivity({
    required this.id,
    required this.name,
    required this.start,
    required this.end,
    required this.weekdays,
  });
  final int id;
  final String name;
  final DateTime start;
  final DateTime end;
  final Set<int> weekdays;

  String? blockReason(DateTime now) {
    if (now.isBefore(start)) return '活动未开放';
    if (now.isAfter(end)) return '活动已结束';
    final beijing = now.toUtc().add(_beijingOffset);
    if (!weekdays.contains(beijing.weekday % 7)) return '当前不在开放星期';
    return null;
  }
}

DateTime? _beijingTime(Object? raw) {
  final match = RegExp(
    r'^(\d{4})/(\d{1,2})/(\d{1,2})[- ](\d{1,2}):(\d{1,2}):(\d{1,2})$',
  ).firstMatch('$raw');
  if (match == null) return null;
  final parts = [for (var i = 1; i <= 6; i++) int.parse(match[i]!)];
  final value = DateTime.utc(
    parts[0],
    parts[1],
    parts[2],
    parts[3],
    parts[4],
    parts[5],
  );
  if (value.year != parts[0] ||
      value.month != parts[1] ||
      value.day != parts[2] ||
      value.hour != parts[3] ||
      value.minute != parts[4] ||
      value.second != parts[5]) {
    return null;
  }
  return value.subtract(_beijingOffset);
}

/// Resolve the current activity through Common[1], without retaining an old id.
SeasonalClaimActivity? seasonalClaimActivity(
  Object? Function(String)? tables,
  String commonField,
  String expectedName,
) {
  final common = _map(tables?.call('Common'));
  final one = _map(common?['1'] ?? common?[1]);
  final id = _int(one?[commonField]);
  if (id == null || id <= 0) return null;
  final activities = _map(tables?.call('Activity'));
  final row = _map(activities?['$id'] ?? activities?[id]);
  if (row == null || row['name'] != expectedName || _int(row['id']) != id) {
    return null;
  }
  final start = _beijingTime(row['shelfTime']);
  final end = _beijingTime(row['underTime']);
  final weekdays = <int>{};
  for (final part in '${row['weekDay'] ?? '0;1;2;3;4;5;6'}'.split(';')) {
    final day = int.tryParse(part.trim());
    if (day == null || day < 0 || day > 6) return null;
    weekdays.add(day);
  }
  if (start == null || end == null || start.isAfter(end) || weekdays.isEmpty) {
    return null;
  }
  return SeasonalClaimActivity(
    id: id,
    name: expectedName,
    start: start,
    end: end,
    weekdays: weekdays,
  );
}

SeasonalClaimActivity? relicClaimActivity(Object? Function(String)? tables) =>
    seasonalClaimActivity(tables, 'relicTreasureActivityId', '遗迹寻宝');

/// Verify the current FunctionOpen association and its level/dungeon gates.
String? seasonalClaimUnlockProblem(
  Object? Function(String)? tables,
  Object? info,
  String functionName,
  int activityId,
) {
  final table = _map(tables?.call('FunctionOpen'));
  final matches = table?.values
      .whereType<Map>()
      .where((r) => r['name'] == functionName)
      .toList();
  if (matches == null || matches.length != 1) return '数据未就绪：入口配置缺失';
  final row = matches.single;
  if (_int(row['activityId']) != activityId) return '数据未就绪：活动期次不符';
  final minimum = _int(row['level']);
  final archive = _map(info);
  final levels = [
    for (final key in ['p1', 'p2']) _int(_map(archive?[key])?['level']),
  ].whereType<int>().where((n) => n > 0).toList();
  if (minimum == null || minimum < 0 || levels.isEmpty) return '数据未就绪：角色等级缺失';
  if (levels.reduce((a, b) => a > b ? a : b) < minimum) return '需 $minimum 级';
  final dungeonIds = <int>[];
  for (final part in '${row['dungeonId'] ?? ''}'.split(';')) {
    final id = int.tryParse(part.trim());
    if (id == null) return '数据未就绪：前置配置缺失';
    if (id > 0) dungeonIds.add(id);
  }
  final history = _map(archive?['dungeon']);
  if (dungeonIds.isNotEmpty && history == null) return '数据未就绪：通关记录缺失';
  for (final id in dungeonIds) {
    final entry = _map(history?['$id'] ?? history?[id]);
    if ((_int(entry?['passNum']) ?? 0) <= 0) return '前置副本未通关';
  }
  return null;
}

/// Five free day rows, all belonging to the current Thanksgiving activity.
bool thanksgivingClaimRowsValid(Object? table, int activityId) {
  if (table is! Map) return false;
  final rows = table.values
      .whereType<Map>()
      .where((r) => _int(r['activityId']) == activityId)
      .toList();
  final ids = rows.map((r) => _int(r['id'])).toSet();
  return rows.length == 5 &&
      ids.length == 5 &&
      [1, 2, 3, 4, 5].every(ids.contains);
}

bool sameBeijingClaimDay(int milliseconds, DateTime now) {
  const day = Duration.millisecondsPerDay;
  return (milliseconds + _beijingOffset.inMilliseconds) ~/ day ==
      (now.millisecondsSinceEpoch + _beijingOffset.inMilliseconds) ~/ day;
}

/// Current-period task rows only; incomplete or duplicate identities fail closed.
List<Map<String, Object?>>? relicClaimRows(Object? table, int activityId) {
  if (table is! Map) return null;
  final rows = <Map<String, Object?>>[
    for (final row in table.values)
      if (row is Map && _int(row['activityId']) == activityId)
        Map<String, Object?>.from(row),
  ];
  if (rows.length != 4 ||
      rows.any((r) => (_int(r['id']) ?? 0) <= 0 || _int(r['order']) == null)) {
    return null;
  }
  if (rows.map((r) => _int(r['id'])).toSet().length != 4 ||
      rows.map((r) => _int(r['order'])).toSet().length != 4) {
    return null;
  }
  rows.sort((a, b) => _int(a['order'])!.compareTo(_int(b['order'])!));
  return rows;
}
