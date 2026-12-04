import '../domain/account.dart' show SlotInfo;

/// 会随新手活动结束而失效的六类福利任务。
///
/// 用户 2026-11-13：这六类过期后要**自己从方案里消失**，其余任务不受影响。
/// 是否「已结束」由各自的规则判定（`executability_engine.dart` 的
/// 「活动已结束」），这里只管类型白名单与删除动作。
const Set<String> kNewbieWelfareTaskTypes = <String>{
  'daily_task_gift',
  'growth_challenge',
  'growth_login_reward',
  'new_player_gift',
  'nine_tail_reward',
  'white_dragon',
};

/// 从该存档的**所有方案**里删掉 [endedTypes] 这些已过期的步骤，返回删除条数。
///
/// 纯内存操作，不落盘；调用方（进档流程）决定何时持久化。
int pruneExpiredNewbieWelfare(SlotInfo slot, Set<String> endedTypes) {
  if (endedTypes.isEmpty) return 0;
  var removed = 0;
  for (final plan in slot.plans) {
    final before = plan.steps.length;
    plan.steps.removeWhere((s) => endedTypes.contains(s.taskType));
    removed += before - plan.steps.length;
  }
  return removed;
}
