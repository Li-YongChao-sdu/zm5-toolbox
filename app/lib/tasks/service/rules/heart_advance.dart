import '../../../core/util.dart';
import '../../daily_task.dart';
import '../gate.dart';

/// 初阶心法进阶的四态门槛 —— **只读存档**：
///
/// * `Heart` / `HeartLev` 配置表没加载 → 判不了（红·数据未就绪，不装绿）；
/// * 心法全部满级 → 已完成；
/// * 有心法能升（下一重灵魂够）→ 可执行，后缀「N 种可升」；
/// * 有心法没满但灵魂不够 → 不可执行「灵魂不足」。
///
/// 官方依据（与任务同源，`tasks/heart_advance.dart`）：
/// * 等级存档 `info.p1.heart`（heartId → 当前重数）；
/// * 每级消耗 `HeartLev[<heartId>_<level>].consume_count`（灵魂 `info.spirit`）；
/// * 上限 `Heart.maxLevel`。
class HeartAdvanceGateRule extends ExecutabilityRule {
  @override
  bool get usesGate => true;

  @override
  GateOutcome? gate(DailyContext ctx, DailyTaskInfo task) {
    final tables = ctx.tables;
    final heartTable = tables?.call('Heart');
    final levTable = tables?.call('HeartLev');
    if (heartTable is! Map || levTable is! Map) {
      return GateOutcome.unknown('心法配置表未加载');
    }
    final info = ctx.rawInfo;
    if (info is! Map) return GateOutcome.unknown('未进档，读不到心法');
    if (!ctx.spiritKnown) return GateOutcome.unknown('灵魂数量读不到');

    final p1 = info['p1'];
    final levels = (p1 is Map && p1['heart'] is Map)
        ? p1['heart'] as Map
        : const <String, Object?>{};
    final spirit = ctx.spirit;

    var upgradable = 0;
    var allMaxed = true;
    for (final entry in heartTable.entries) {
      final row = entry.value;
      if (row is! Map) continue;
      final maxLevel = asInt(row['maxLevel'], orElse: 5);
      final level = asInt(levels[entry.key], orElse: 0);
      if (level >= maxLevel) continue;
      allMaxed = false;
      final next = levTable['${entry.key}_${level + 1}'];
      if (next is! Map) continue;
      if (spirit >= asInt(next['consume_count'], orElse: 0)) upgradable++;
    }

    if (allMaxed) return GateOutcome.done(suffix: '心法都已满级');
    if (upgradable > 0) return GateOutcome.pass(suffix: '$upgradable 种可升');
    return GateOutcome.block('灵魂不足');
  }
}
