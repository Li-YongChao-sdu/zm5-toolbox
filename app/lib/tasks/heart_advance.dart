import '../core/util.dart';
import 'task.dart';

/// 「初阶心法一键进阶」—— 把用**灵魂**升级的初阶心法，逐个升到不能再升。
///
/// 官方依据（`swf/decompiled/scripts/modules/heartMedical`）：
/// * 升级路由：`HeartMedicalProxy` → `scene.characterHandler.heartUpgrade
///   {heartId, index}`（`index` = 角色 index，主角色 0）；
/// * 等级存档：`info.p1.heart` / `info.p2.heart`（heartId → 当前重数）；
/// * 每级消耗：`HeartLev` 表，键 `<heartId>_<level>`，字段 `consume_count`
///   （消耗的是灵魂 `info.spirit`）；
/// * 上限：`Heart` 表每行的 `maxLevel`。
const String kRouteHeartUpgrade = 'scene.characterHandler.heartUpgrade';
const List<String> heartAdvanceRoutes = <String>[kRouteHeartUpgrade];

class HeartAdvanceTask implements Task {
  const HeartAdvanceTask();

  @override
  TaskInfo get info => const TaskInfo(
    type: 'heart_advance',
    title: '初阶心法进阶',
    description: '把用灵魂升级的初阶心法逐个升到不能再升',
    group: '操作',
    sub: '心法养成',
    hideInAll: true,
    routes: heartAdvanceRoutes,
    bagRewards: BagRewards.none(),
    params: <TaskParam>[],
    statusCopy: TaskStatusCopy(
      ready: '可升级',
      done: '心法都已满级',
      blocked: '灵魂不足',
    ),
  );

  @override
  Future<TaskResult> run(TaskContext ctx) async {
    final info = ctx.saveInfo?.call();
    if (info is! Map) return const TaskResult.fail('读不到存档，无法升级');

    final heartTable = ctx.tables?.call('Heart');
    final levTable = ctx.tables?.call('HeartLev');
    if (heartTable is! Map || levTable is! Map) {
      return const TaskResult.fail('读不到心法配置表');
    }

    final p1 = info['p1'];
    final levels = (p1 is Map && p1['heart'] is Map)
        ? p1['heart'] as Map
        : <String, Object?>{};

    var totalUp = 0;
    var touched = 0;
    for (final entry in heartTable.entries) {
      final heartId = '${entry.key}';
      final row = entry.value;
      if (row is! Map) continue;
      final maxLevel = asInt(row['maxLevel'], orElse: 5);
      var level = asInt(levels[heartId], orElse: 0);
      final startLevel = level;

      while (level < maxLevel) {
        final next = levTable['${heartId}_${level + 1}'];
        if (next is! Map) break;
        final cost = asInt(next['consume_count'], orElse: 0);
        final spirit = asInt(info['spirit'], orElse: 0);
        if (spirit < cost) break; // 灵魂不够，这个心法先停

        final resp = await ctx.request(
          kRouteHeartUpgrade,
          <String, Object?>{'heartId': heartId, 'index': 0},
        );
        if (serverError(resp) != null) break;
        level++;
        totalUp++;
        // 镜像已更新灵魂；同步本地读到的灵魂，避免下一轮用旧值。
        if (info['spirit'] != null) {
          info['spirit'] = spirit - cost;
        }
      }
      if (level > startLevel) touched++;
    }

    if (totalUp <= 0) return const TaskResult.ok('心法都已满级或灵魂不足');
    return TaskResult.ok('$touched 种心法共升级 $totalUp 重');
  }
}
