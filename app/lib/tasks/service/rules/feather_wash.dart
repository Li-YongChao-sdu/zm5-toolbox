import '../../../domain/feather.dart';
import '../../../domain/wash.dart';
import '../../daily_task.dart';
import 'memo_rule.dart';
import 'wash_common.dart';

/// 「羽毛洗练」的完成态 / 剩余免费次数。
///
/// 只读存档镜像 + 用户配置，不发请求。
///
/// **右侧任务库 / 模板**（`ctx.taskCatalog`）：不读方案配置、不读账号有没有
/// 镶嵌羽毛 —— 只有免费次数一个判据：有次数 = 可执行，没次数 = 不可执行。
/// **左侧方案步骤**：按该步骤自己的配置判断：有目标没达标、还有免费次数 →
/// 🟢 `剩 N 次免费`；全部词条都锁住 → 🔵 `词条已全部锁定`；免费次数用完但
/// 没锁完 → 🔵 `今日次数已用尽`；没配置 / 没镶嵌羽毛 / 保留条件数学上不可能 → 🔴。
///
/// 状态由 [MemoStatusRule] 按「同一个 ctx + 同一个 task」只算一遍：引擎一次判定
/// 会依次问 `isCompleted` / `check` / `inlineDetail`，不该把存档和配置算三遍。
class FeatherWashRule extends MemoStatusRule {
  FeatherWashRule();

  @override
  RuleStatus statusOf(DailyContext ctx, DailyTaskInfo task) {
    // 右侧是任务库 / 模板：只看「今天还有没有免费次数」，不读方案配置。
    if (ctx.taskCatalog) return _catalogStatus(ctx);
    if (!ctx.feathersKnown) {
      return (known: true, completed: false, blocked: '羽毛未读取', inline: null);
    }
    final params =
        ctx.stepParamsByType['feather_wash'] ??
        (ctx.stepParams.isNotEmpty ? ctx.stepParams : const <String, Object?>{});
    final config = FeatherWashConfig.fromJson(params['config']);
    if (config.priority.isEmpty) {
      // 没配置（四态上下文不带参数，用户 2026-11-07 拍板：芯片不读配置）
      // → 按任务库口径只看免费次数；配置对不对由 run 的日志回执。
      return _catalogStatus(ctx);
    }
    if (ctx.feathers.isEmpty) {
      return (known: true, completed: false, blocked: '没有镶嵌羽毛', inline: null);
    }

    final featherTable = ctx.tables?.call('Feather');
    final vipTable = ctx.tables?.call('VIP');
    if (featherTable == null || vipTable == null) {
      return (known: true, completed: false, blocked: '配置未加载', inline: null);
    }
    final free = featherFreeStatusOf(
      vipLevel: ctx.vipLevel,
      everyDay: ctx.everyDay,
      vipTable: vipTable,
    );
    if (!free.known) {
      return (known: true, completed: false, blocked: '配置未加载', inline: null);
    }

    final byId = <String, OwnedFeather>{
      for (final f in ctx.feathers) f.entityId: f,
    };
    var present = 0;
    var unmet = 0;
    var locked = 0;
    for (final eid in config.priority) {
      final f = byId[eid];
      if (f == null) continue; // 暂时不在翅膀上：运行时会跳过
      present++;
      final rule = config.rules[eid];
      if (rule != null && featherLockedAll(f, rule)) {
        locked++;
        continue;
      }
      if (rule == null || rule.keep.isEmpty) {
        return (known: true, completed: false, blocked: '未配置洗练目标', inline: null);
      }
      if (featherRuleProblem(f, rule, featherTable) != null) {
        return (known: true, completed: false, blocked: '保留条件无法达成', inline: null);
      }
      if (!featherMeets(f, rule)) unmet++;
    }

    // 「词条已全部锁定」压过「全部达标」（用户看到的是「洗好了，全锁住」）。
    // present == 0 时不进这个分支，交给下面的收尾给出「找不到羽毛」。
    if (locked == present && present > 0) {
      return (known: true, completed: true, blocked: null, inline: '词条已全部锁定');
    }
    return washProgressStatus(
      present: present,
      noMatchBlocked: '找不到羽毛',
      allMet: unmet == 0,
      free: _quotaOf(free),
    );
  }
}

/// 任务库 / 模板行：只看免费次数。
///
/// 有免费次数 → 可执行；今日已用尽 → 不可执行「今日免费次数已用尽」；
/// VIP 等级压根没有免费额度 → 不可执行「VIP N 才有免费次数」
/// （与符魂 / 法宝 / 阵法洗练同一口径，用户 2026-10-22 统一）。
/// 不读 `stepParams` / `stepParamsByType` / 羽毛配置，也不看有没有镶嵌羽毛。
RuleStatus _catalogStatus(DailyContext ctx) {
  final vipTable = ctx.tables?.call('VIP');
  if (vipTable == null) {
    return (known: true, completed: false, blocked: '配置未加载', inline: null);
  }
  final free = featherFreeStatusOf(
    vipLevel: ctx.vipLevel,
    everyDay: ctx.everyDay,
    vipTable: vipTable,
  );
  return washQuotaStatus(
    free: _quotaOf(free),
    vipTable: vipTable,
    totalField: 'featherResetNum',
  );
}

/// 羽毛的额度类型（`FeatherFreeStatus`）转成洗练通用的额度类型，
/// 只为复用 [washQuotaStatus] 的同一套文案；数值原样搬运，不改口径。
WashFreeStatus _quotaOf(FeatherFreeStatus free) => WashFreeStatus(
  total: free.total,
  used: free.used,
  left: free.left,
  canKeep: free.canKeep,
  known: free.known,
);
