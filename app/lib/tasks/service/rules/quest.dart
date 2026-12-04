import '../../../domain/reward_text.dart';
import '../../daily_task.dart';
import '../../quest_claim.dart';

/// 主线 / 支线任务领取的六面判据（合并后的单任务）。
///
/// 只读存档 `info.quest` + 配置 `TaskType[qid].label`，**不接取**、不发包：
/// * 🟢 **可执行** —— 主线或支线还有 `status == 2` 的任务（后缀「可领 N 条」）；
/// * 🔴 **不可执行** —— 一条都没有（后缀「暂无可领任务」）。
///
/// 完成态刻意不设（`done` 文案为空）：主线 / 支线是**长期**的，不能把某天领完
/// 当成整个玩法完成。**不读取任何任务运行状态**，只看存档镜像。
///
/// ⓘ 详情（2026-11-09）：主线 / 支线两组，每行一条（任务名 · 奖励 → 状态）。
/// 「已完成沉底」由详情弹层统一按组内顺序处理，不在规则里排序。
class QuestClaimRule extends ExecutabilityRule {
  QuestClaimRule();

  List<int> _claimable(DailyContext ctx) {
    final questMap = ctx.liveQuestMap?.call() ?? ctx.questMap;
    final taskType = ctx.tables?.call('TaskType');
    return <int>[
      ...claimableQuestIds(questMap, taskType, kMainQuestLabel),
      ...claimableQuestIds(questMap, taskType, kBranchQuestLabel),
    ]..sort();
  }

  List<QuestClaimEntry> _entries(DailyContext ctx, int label) =>
      questClaimEntriesOf(
        ctx.liveQuestMap?.call() ?? ctx.questMap,
        ctx.tables?.call('TaskType'),
        label,
      );

  @override
  String? check(DailyContext ctx, DailyTaskInfo task) =>
      _claimable(ctx).isEmpty ? '暂无可领任务' : null;

  @override
  String? inlineDetail(DailyContext ctx, DailyTaskInfo task) {
    final n = _claimable(ctx).length;
    return n > 0 ? '可领 $n 条' : null;
  }

  @override
  bool hasDetail(DailyContext ctx, DailyTaskInfo task) =>
      _entries(ctx, kMainQuestLabel).isNotEmpty ||
      _entries(ctx, kBranchQuestLabel).isNotEmpty;

  @override
  TaskDetail? fullDetail(DailyContext ctx, DailyTaskInfo task) {
    final main = _entries(ctx, kMainQuestLabel);
    final branch = _entries(ctx, kBranchQuestLabel);
    if (main.isEmpty && branch.isEmpty) return null;
    final rewards = ctx.tables?.call('Reward');

    DetailGroup groupOf(String title, List<QuestClaimEntry> entries) {
      final rows = <DetailRow>[];
      var done = 0;
      for (final e in entries) {
        if (e.status == 3) done++;
        final reward = rewardTextById(
          rewards,
          e.rewardId,
          itemName: ctx.itemName,
          tables: ctx.tables,
        );
        rows.add(
          DetailRow(
            reward == null ? e.name : '${e.name} · $reward',
            switch (e.status) {
              3 => '已领',
              2 => '可领',
              1 => '进行中',
              _ => '未开始',
            },
            switch (e.status) {
              3 => DetailTone.done,
              2 => DetailTone.claimable,
              _ => DetailTone.plain,
            },
          ),
        );
      }
      return DetailGroup('$title（已完成 $done/${entries.length}）', rows);
    }

    final claimable = _claimable(ctx).length;
    final total = main.length + branch.length;
    final done =
        main.where((e) => e.status == 3).length +
        branch.where((e) => e.status == 3).length;
    return TaskDetail(<DetailGroup>[
      if (main.isNotEmpty) groupOf('主线', main),
      if (branch.isNotEmpty) groupOf('支线', branch),
    ], summary: '可领 $claimable 条 · 已完成 $done/$total 条');
  }
}
