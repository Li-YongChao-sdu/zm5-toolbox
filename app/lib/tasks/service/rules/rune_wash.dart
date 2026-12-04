import '../../../domain/rune.dart';
import '../../../domain/wash.dart';
import '../../daily_task.dart';
import 'memo_rule.dart';
import 'wash_common.dart';

/// 「符魂洗练」的完成态 / 剩余免费次数。
///
/// 只读存档镜像 + 用户配置，不发请求。
///
/// **右侧任务库 / 模板**（`ctx.taskCatalog`）：不读方案配置、不读账号有没有
/// 镶嵌灵符 —— 只有免费次数一个判据。VIP 表里 `runeResetNum` 从 0 变正数的
/// 等级就是「VIP N 才有免费次数」那句里的 N（当前配置表是 8，不写死）。
/// **左侧方案步骤**：按该步骤自己的配置判断：有目标没达标、还有免费次数 →
/// 🟢 `剩 N 次免费`；全部已达标 → 🔵 `全部达标`；免费次数用完但没全达 →
/// 🔵 `今日次数已用尽`；没配置 / 没镶嵌灵符 / 找不到灵符 → 🔴。
///
/// 达标条件是**单条**「词条 > N」（用户 2026-10-22 拍板），旧配置的 `keep`
/// 区间在 `runeWashConfigOf` 里迁成单条条件。
///
/// 状态由 [MemoStatusRule] 按「同一个 ctx + 同一个 task」只算一遍：引擎一次判定
/// 会依次问 `isCompleted` / `check` / `inlineDetail`，不该把存档和配置算三遍。
class RuneWashRule extends MemoStatusRule {
  RuneWashRule();

  @override
  RuleStatus statusOf(DailyContext ctx, DailyTaskInfo task) {
    if (ctx.taskCatalog) return _catalogStatus(ctx);
    final parsed = runesOf(ctx.rawInfo);
    if (!parsed.known) {
      return (known: true, completed: false, blocked: '灵符未读取', inline: null);
    }
    final params =
        ctx.stepParamsByType['rune_wash'] ??
        (ctx.stepParams.isNotEmpty ? ctx.stepParams : const <String, Object?>{});
    final config = runeWashConfigOf(params['config']);
    if (config.priority.isEmpty) {
      // 没配置（四态上下文不带参数，用户 2026-11-07 拍板：芯片不读配置）
      // → 按任务库口径只看免费次数；配置对不对由 run 的日志回执。
      return _catalogStatus(ctx);
    }
    if (parsed.runes.isEmpty) {
      return (known: true, completed: false, blocked: '没有镶嵌灵符', inline: null);
    }

    final runeTable = ctx.tables?.call('Rune');
    final vipTable = ctx.tables?.call('VIP');
    if (runeTable == null || vipTable == null) {
      return (known: true, completed: false, blocked: '配置未加载', inline: null);
    }
    final free = washFreeStatusOf(
      vipLevel: ctx.vipLevel,
      everyDay: ctx.everyDay,
      vipTable: vipTable,
      totalField: 'runeResetNum',
      usedField: 'runeResetNum',
    );
    if (!free.known) {
      return (known: true, completed: false, blocked: '配置未加载', inline: null);
    }

    final byId = <String, OwnedRune>{for (final r in parsed.runes) r.entityId: r};
    var present = 0;
    var met = 0;
    for (final eid in config.priority) {
      final r = byId[eid];
      if (r == null) continue; // 暂时不在法宝上：运行时会跳过
      present++;
      final rule = config.rules[eid];
      // 没配目标 / 目标数学上不可能：直接判不可执行，不要落到「剩 N 次免费」
      // （否则用户点运行才发现空洗）。
      if (rule == null || rule.runeAttr.isEmpty) {
        return (
          known: true,
          completed: false,
          blocked: '未配置洗练目标',
          inline: null,
        );
      }
      final problem = runeRuleProblem(
        rule: rule,
        ranges: washRangesOf(runeRowOf(runeTable, r.id)),
      );
      if (problem != null) {
        return (
          known: true,
          completed: false,
          blocked: '保留条件无法达成',
          inline: null,
        );
      }
      if (runeKeepMeets(r.attrs, rule)) met++;
    }

    return washProgressStatus(
      present: present,
      noMatchBlocked: '找不到灵符',
      allMet: met == present,
      free: free,
    );
  }
}

/// 任务库 / 模板行：只看免费次数。
RuleStatus _catalogStatus(DailyContext ctx) {
  final vipTable = ctx.tables?.call('VIP');
  if (vipTable == null) {
    return (known: true, completed: false, blocked: '配置未加载', inline: null);
  }
  final free = washFreeStatusOf(
    vipLevel: ctx.vipLevel,
    everyDay: ctx.everyDay,
    vipTable: vipTable,
    totalField: 'runeResetNum',
    usedField: 'runeResetNum',
  );
  return washQuotaStatus(
    free: free,
    vipTable: vipTable,
    totalField: 'runeResetNum',
    unknownBlocked: '配置未加载',
    noQuotaFallback: '配置未加载',
  );
}
