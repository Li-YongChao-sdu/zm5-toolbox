typedef EliteStoneStage = ({int mid, int used, int remaining, String name});

Map _map(Object? value) => value is Map ? value : const {};
int? _int(Object? value) => int.tryParse('$value');

/// 电脑版 elite_stone_tool.select_stage，关卡次数上限从当前配置读取。
EliteStoneStage? selectEliteStoneStage(
  Object? Function(String) tables, {
  required Map<int, int> passed,
  required Map<int, int> daily,
}) {
  final grades = _map(tables('DungeonGrade'));
  final dungeons = _map(tables('Dungeon'));
  final ids =
      grades.keys
          .map((key) => int.tryParse('$key'))
          .whereType<int>()
          .where((mid) => mid >= 30010 && mid <= 30800 && mid % 10 == 0)
          .toList()
        ..sort();
  for (final mid in ids) {
    final grade = _map(grades['$mid']);
    final config = _map(dungeons['$mid']);
    final used = daily[mid] ?? 0;
    final limit = _int(config['dailyCountMax']);
    if ((passed[mid] ?? 0) <= 0 ||
        used < 0 ||
        limit == null ||
        limit <= 0 ||
        limit >= 268435455 ||
        used >= limit) {
      continue;
    }
    final ticket = '${grade['treasurePointTicket'] ?? ''}'.split(';').first;
    final item = '${grade['treasureItemNum'] ?? ''}'.split(';').first;
    if (ticket != '0' || (item != '' && item != '0')) continue;
    return (
      mid: mid,
      used: used,
      remaining: limit - used,
      name: '${config['name'] ?? '精英关卡'}',
    );
  }
  return null;
}
