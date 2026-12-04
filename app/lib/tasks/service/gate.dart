/// **四态求值的唯一结果形状**（2026-11-06 架构收口）。
///
/// 收口之前，一个规则要回答 5 个问题（`check` / `isCompleted` / `inlineDetail` /
/// `hasDetail` / `fullDetail`），每个都是**独立求值**、各读各的数据。于是同一条任务
/// 在同一时刻能给出两个答案：芯片说「材料不足」，点开 ⓘ 说「3 件可进阶」
/// （`EquipAdvanceRule` 就是这么写的：`check` 与 `inlineDetail` 各跑一遍循环）。
///
/// 现在只回答**一次**：`gate()` 返回一个 [GateOutcome]，判定、后缀、详情都从
/// 这一份结果里取。结构上不可能再对不上。
library;

import '../../domain/spend_plan.dart' show SpendPlan, SpendShortage;
import '../daily_task.dart' show DetailGroup, DetailRow, TaskDetail;

/// 门槛求值的**五值**结论。
///
/// 比四态多出来的是 [unknown]：老代码用 `return null` 同时表示「没有这条门槛」
/// 和「判不了」，引擎一律当放行 —— 于是清单显示绿色、点下去才发现没材料 / 没进档。
/// 用户 2026-11-06 拍板：**判不了要显示成红色「数据未就绪」**，不许假装能跑。
enum Verdict {
  /// 这条门槛通过了。
  pass,

  /// 今天已经做完了（任务自己给的事实，不是"做不了"）。
  done,

  /// 今天还有没做完的事（活动 / 成长类，暂时领不了奖）。
  pending,

  /// 确实做不了（缺材料 / 未解锁 / 没次数…），[GateOutcome.reason] 是原因。
  block,

  /// **判不了**（没进档 / 缺配置表 / 背包桶认不出）—— 与 [block] 分开表达。
  unknown,
}

/// 一次门槛求值的完整结果。
///
/// 三个字段是**同一次计算**的产物，所以芯片后缀与详情不会各说一套：
/// * [verdict]：五值判定；
/// * [suffix]：芯片上那句后缀（`可执行` / `已完成` 态用；`block` / `unknown`
///   用 [reason]）；
/// * [detailBuilder]：ⓘ 弹层的**惰性**构造器（`null` = 这个任务没有详情）。
class GateOutcome {
  const GateOutcome(
    this.verdict, {
    this.reason,
    this.suffix,
    this.detailBuilder,
  });

  final Verdict verdict;

  /// `block` / `unknown` 的人话原因（`unknown` 会显示成「数据未就绪：…」）。
  final String? reason;

  /// `pass` / `done` 的芯片后缀。
  final String? suffix;

  /// 详情构造器；**只在用户点开 ⓘ 时才调**。
  final TaskDetail Function()? detailBuilder;

  bool get hasDetail => detailBuilder != null;

  /// 通过（可以带一句后缀）。
  static GateOutcome pass({String? suffix}) =>
      GateOutcome(Verdict.pass, suffix: suffix);

  /// 今天做完了（可带后缀，如「今日次数已用完」）。
  static GateOutcome done({String? suffix}) =>
      GateOutcome(Verdict.done, suffix: suffix);

  /// 今天还有没做完的。
  static GateOutcome pending(String suffix) =>
      GateOutcome(Verdict.pending, suffix: suffix);

  /// 确实做不了。
  static GateOutcome block(String reason) =>
      GateOutcome(Verdict.block, reason: reason);

  /// **判不了**：原因会显示成「数据未就绪：{why}」。
  static GateOutcome unknown(String why) =>
      GateOutcome(Verdict.unknown, reason: why);

  /// 补一个详情（链式用：`GateOutcome.pass(suffix: '3 件可进阶').withDetail(...)`）。
  GateOutcome withDetail(TaskDetail Function() build) => GateOutcome(
        verdict,
        reason: reason,
        suffix: suffix,
        detailBuilder: build,
      );

  /// 详情可能算不出来时用：`null` 就不挂 ⓘ（与 [hasDetail] 同一条件）。
  GateOutcome withOptionalDetail(TaskDetail? detail) =>
      detail == null ? this : withDetail(() => detail);

  /// 给 `block` / `unknown` 换一句更具体的文案（保留判定与详情）。
  GateOutcome withReason(String text) => GateOutcome(
        verdict,
        reason: text,
        suffix: suffix,
        detailBuilder: detailBuilder,
      );

  @override
  String toString() => 'GateOutcome(${verdict.name}'
      '${reason == null ? '' : ' · $reason'}'
      '${suffix == null ? '' : ' · $suffix'})';
}

/// 把一份计划的缺口做成 ⓘ 详情（芯片上只放短句，缺哪个 / 差几个放这里）。
///
/// 用户 2026-11-06 的六面口径：**芯片一句话、装不下的进详情**。
/// 计划没有缺口（够 / 判不了且没数出缺多少）→ `null`（不显示 ⓘ）。
TaskDetail? shortageDetailOf(
  SpendPlan plan, {
  String? Function(String itemId)? nameOf,
}) {
  final rows = <DetailRow>[
    for (final SpendShortage s in plan.shortages)
      DetailRow(
        nameOf?.call(s.itemId) ?? s.itemId,
        s.judged ? '需 ${s.need}，现有 ${s.have}' : '数量读不到',
      ),
  ];
  if (rows.isEmpty) return null;
  return TaskDetail(
    <DetailGroup>[DetailGroup('缺口', rows)],
    summary: plan.reason,
  );
}
