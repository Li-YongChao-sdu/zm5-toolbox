import '../../../domain/magic_weapon.dart';
import '../../../domain/wash.dart';
import '../../daily_task.dart';
import 'memo_rule.dart';
import 'wash_common.dart';

/// 「法宝洗练」的完成态 / 剩余免费次数。
///
/// 只读存档镜像 + 用户配置，不发请求。
///
/// **右侧任务库 / 模板**（`ctx.taskCatalog`）：不读方案配置、不读账号有没有法宝 ——
/// 只有免费次数一个判据：有次数 = 可执行，没次数 = 不可执行；
/// VIP 表这一级没有免费额度时提示「VIP N 才有免费次数」。
/// **左侧方案步骤**：按该步骤自己的配置判断：还有没达标的目标、还有免费次数 →
/// 🟢 `剩 N 次免费`；全部达标 → 🔵 `全部达标`；免费次数用完但没全达 →
/// 🔵 `今日次数已用尽`；没配置 / 没有法宝 / 选中都找不到 → 🔴。
///
/// 状态由 [MemoStatusRule] 按「同一个 ctx + 同一个 task」只算一遍：引擎一次判定
/// 会依次问 `isCompleted` / `check` / `inlineDetail`，不该把存档和配置算三遍。
class MagicWeaponWashRule extends MemoStatusRule {
  MagicWeaponWashRule();

  @override
  RuleStatus statusOf(DailyContext ctx, DailyTaskInfo task) {
    // 右侧是任务库 / 模板：只看「今天还有没有免费次数」，不读方案配置。
    if (ctx.taskCatalog) return _catalogStatus(ctx);

    final params =
        ctx.stepParamsByType['magic_weapon_wash'] ??
        (ctx.stepParams.isNotEmpty ? ctx.stepParams : const <String, Object?>{});
    final config = WashConfig.fromJson(params['config']);
    if (config.priority.isEmpty) {
      // 没配置（四态上下文不带参数，用户 2026-11-07 拍板：芯片不读配置）
      // → 按任务库口径只看免费次数；配置对不对由 run 的日志回执。
      return _catalogStatus(ctx);
    }

    final parsed = magicWeaponsOf(ctx.rawInfo);
    if (!parsed.known) {
      return (known: true, completed: false, blocked: '法宝未读取', inline: null);
    }
    if (parsed.weapons.isEmpty) {
      return (known: true, completed: false, blocked: '没有法宝', inline: null);
    }

    final vipTable = ctx.tables?.call('VIP');
    if (vipTable == null) {
      return (known: true, completed: false, blocked: '配置未加载', inline: null);
    }
    final free = _freeOf(ctx, vipTable);
    if (!free.known) {
      return (known: true, completed: false, blocked: '配置未加载', inline: null);
    }

    final byId = <String, OwnedMagicWeapon>{
      for (final w in parsed.weapons) w.entityId: w,
    };
    // 五行品质上限表：没有表就不按上限判。
    final magicTable = ctx.tables?.call('Magicweapon');
    final ements = ctx.tables?.call('MagicweaponEments');
    var present = 0;
    var unmet = 0;
    for (final eid in config.priority) {
      final w = byId[eid];
      if (w == null) continue; // 暂时不在：运行时会跳过
      present++;
      final rule = config.rules[eid];
      if (rule == null || (!rule.checkGrowth && !rule.checkFive)) {
        return (known: true, completed: false, blocked: '未配置洗练目标', inline: null);
      }
      if (rule.checkFive && rule.fiveElements.isEmpty) {
        return (known: true, completed: false, blocked: '未配置洗练目标', inline: null);
      }
      // 超过品质上限的五行永远洗不出来（用户 2026-10-22）。
      if (rule.checkFive) {
        final cap = fiveElementCapOf(magicWeaponRowOf(magicTable, w.id), ements);
        if (cap != null && rule.fiveElements.length > cap) {
          return (
            known: true,
            completed: false,
            blocked: '五行超出品质上限（最多 $cap 个）',
            inline: null,
          );
        }
      }
      if (!magicTargetsMet(w, rule)) unmet++;
    }

    return washProgressStatus(
      present: present,
      noMatchBlocked: '找不到法宝',
      allMet: unmet == 0,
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
  final free = _freeOf(ctx, vipTable);
  return washQuotaStatus(
    free: free,
    vipTable: vipTable,
    totalField: 'amuletResetNum',
  );
}

WashFreeStatus _freeOf(DailyContext ctx, Object? vipTable) => washFreeStatusOf(
  vipLevel: ctx.vipLevel,
  everyDay: ctx.everyDay,
  vipTable: vipTable,
  totalField: 'amuletResetNum',
  usedField: 'amuletResetCnt',
);
