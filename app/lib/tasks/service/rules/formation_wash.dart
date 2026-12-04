import '../../../domain/formation_flag.dart';
import '../../../domain/wash.dart';
import '../../daily_task.dart';
import 'memo_rule.dart';

/// 「阵法洗练」的完成态 / 两池剩余免费次数。
///
/// 只读存档镜像 + 用户配置，不发请求。
///
/// **右侧任务库 / 模板**（`ctx.taskCatalog`）：不读方案配置、不读有没有装备阵旗 ——
/// 只看两池免费次数。有任一次数 = 可执行；VIP 不够 = 不可执行（`VIP7 才有免费次数`）。
/// **左侧方案步骤**：按该步骤自己的配置判断：有目标没达标、对应池还有次数 → 🟢 剩余次数；
/// 全部达标 / 词条都锁住 → 🔵 `全部达标`；对应池用完但没洗好 → 🔵 `今日次数已用尽`；
/// 没配置 / 没可洗精魄 / 保留条件数学上不可能 → 🔴。
///
/// 状态由 [MemoStatusRule] 按「同一个 ctx + 同一个 task」只算一遍：引擎一次判定
/// 会依次问 `isCompleted` / `check` / `inlineDetail`，不该把存档和配置算三遍。
class FormationWashRule extends MemoStatusRule {
  FormationWashRule();

  @override
  RuleStatus statusOf(DailyContext ctx, DailyTaskInfo task) {
    // 右侧是任务库 / 模板：只看「今天还有没有免费次数」，不读方案配置。
    if (ctx.taskCatalog) return _catalogStatus(ctx);

    final params =
        ctx.stepParamsByType['formation_wash'] ??
        (ctx.stepParams.isNotEmpty ? ctx.stepParams : const <String, Object?>{});
    final config = WashConfig.fromJson(params['config']);
    if (config.priority.isEmpty) {
      // 没配置（四态上下文不带参数，用户 2026-11-07 拍板：芯片不读配置）
      // → 按任务库口径只看免费次数；配置对不对由 run 的日志回执。
      return _catalogStatus(ctx);
    }

    final state = formationFlagsOf(
      ctx.rawInfo,
      table: ctx.tables?.call('FormationFlag'),
    );
    if (!state.known) {
      return (known: true, completed: false, blocked: '阵法旗未读取', inline: null);
    }

    final flagTable = ctx.tables?.call('FormationFlag');
    final vipTable = ctx.tables?.call('VIP');
    if (flagTable == null || vipTable == null) {
      return (known: true, completed: false, blocked: '配置未加载', inline: null);
    }

    final byId = <String, OwnedFormationFlag>{
      for (final f in state.flags) f.entityId: f,
    };
    var washable = 0;
    var present = 0;
    var satisfied = 0;
    var unmet = 0;
    final unmetPools = <bool>{};
    for (final eid in config.priority) {
      final f = byId[eid];
      if (f == null) continue; // 暂时没装备：运行时会跳过
      final row = formationFlagRowOf(flagTable, f.id);
      if (!formationCanWash(row)) continue;
      washable++;
      present++;
      final rule = config.rules[eid];
      if (rule != null && washLockedAll(f.attrs, rule)) {
        satisfied++;
        continue;
      }
      if (rule == null || rule.keep.isEmpty) {
        return (known: true, completed: false, blocked: '未配置洗练目标', inline: null);
      }
      if (washRuleProblem(
            attrs: f.attrs,
            rule: rule,
            ranges: washRangesOf(row, vip: true),
            allowLock: true,
          ) !=
          null) {
        return (known: true, completed: false, blocked: '保留条件无法达成', inline: null);
      }
      if (washMeets(f.attrs, rule)) {
        satisfied++;
        continue;
      }
      unmet++;
      unmetPools.add(formationIsYan(f, row));
    }

    if (washable == 0) {
      return (known: true, completed: false, blocked: '没有可洗精魄', inline: null);
    }
    if (present == satisfied || unmet == 0) {
      return (known: true, completed: true, blocked: null, inline: '全部达标');
    }

    final free = formationFreeStatusOf(
      vipLevel: ctx.vipLevel,
      everyDay: ctx.everyDay,
      vipTable: vipTable,
    );
    final allPoolsEmpty = unmetPools.every(
      (isYan) => (isYan ? free.yan.left : free.normal.left) <= 0,
    );
    if (allPoolsEmpty) {
      return (known: true, completed: true, blocked: null, inline: '今日次数已用尽');
    }
    return (
      known: true,
      completed: false,
      blocked: null,
      inline: _countsText(free.normal.left, free.yan.left),
    );
  }
}

/// 任务库 / 模板行：只看两池免费次数。
RuleStatus _catalogStatus(DailyContext ctx) {
  final vipTable = ctx.tables?.call('VIP');
  if (vipTable == null) {
    return (known: true, completed: false, blocked: '配置未加载', inline: null);
  }
  final free = formationFreeStatusOf(
    vipLevel: ctx.vipLevel,
    everyDay: ctx.everyDay,
    vipTable: vipTable,
  );
  if (!free.normal.known && !free.yan.known) {
    return (known: true, completed: false, blocked: '配置未加载', inline: null);
  }
  // 两池上限都是 0 = 这个 VIP 等级还没有免费次数，提示几级起有。
  if (free.normal.total <= 0 && free.yan.total <= 0) {
    final level =
        washMinVipLevelFor(vipTable, kFormationResetField) ??
        washMinVipLevelFor(vipTable, kFormationYanResetField);
    if (level != null) {
      return (
        known: true,
        completed: false,
        blocked: 'VIP$level 才有免费次数',
        inline: null,
      );
    }
  }
  if (free.normal.left <= 0 && free.yan.left <= 0) {
    return (known: true, completed: false, blocked: '今日免费次数已用尽', inline: null);
  }
  return (
    known: true,
    completed: false,
    blocked: null,
    inline: _countsText(free.normal.left, free.yan.left),
  );
}

/// 芯片后缀：`普通 N 次·阵眼 M 次`（只写还可用的池；每句 ≤14 字）。
String _countsText(int normalLeft, int yanLeft) {
  final parts = <String>[
    if (normalLeft > 0) '普通 $normalLeft 次',
    if (yanLeft > 0) '阵眼 $yanLeft 次',
  ];
  return parts.join('·');
}
