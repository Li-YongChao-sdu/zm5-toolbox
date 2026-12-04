import '../../../battle/consumption.dart';
import '../../../battle/item_use.dart' show kReviveItemId;
import '../../../core/util.dart';
import '../../../domain/spend_plan.dart';
import '../../../domain/stock.dart' show kBagOnlyScope;
import '../../daily_task.dart';
import '../../dungeon_modes.dart';
import '../../revive.dart';
import '../gate.dart';

/// 刷图（单人副本）的可执行性规则（按领域归位，本目录 `lib/tasks/service/rules/`）。
///
/// 「无每日次数限制」的哨兵：配置导出把 `-1` 写成 `0x0FFFFFFF`（268435455）。
/// 与 `dungeon_index.dart::_dailyText`、`dungeon_modes.dart::dungeonSharedRemain`
/// 同一口径（都按 `0 < dailyCountMax < 哨兵` = 有每日上限）。
const int kNoDailyLimit = 268435455;

/// 刷图（单人副本）**今日次数**的可执行性规则 —— **如实汇报每档还剩几次**
/// （用户 2026-10-15 拍板）。
///
/// 各档位的次数来源与文案（一句话、≤14 字）：
/// * **精英关**（`difficult == 1`，逐关 `Dungeon.dailyCountMax`）→「**本关剩 N 次**」；
/// * **噩梦关**（`difficult == 2`，次数在**共享宝箱池** `DungeonGrade.treasureShareId`）
///   →「**噩梦剩 N 次**」；
/// * **新玩法档**（`DungeonHelper` 整组共享每日次数，如九宫塔 / 四象宝塔 / 万象古树）
///   →「**{档名}剩 N 次**」；
/// * **普通关**（没有每日次数 = 不限次）→ **不表态**（用户拍板：普通刷图没有限制）。
///
/// 剩余 0 → **已完成 ·「今日次数已用完」**。
///
/// **判不了就不表态**（不猜）：没选关卡（`ctx.stepParams['mid']` 空）/ 配置表拿不到该关 /
/// **宝箱池还没读到**（未进档，`ctx.dungeonTreasure == null` —— 那是「判不了」不是「没次数」）。
///
/// 只给数字、**不拦**（`check` 返回 null）：次数以服务端为准，本地判满也不阻止用户跑。
class DungeonDailyRule extends ExecutabilityRule {
  @override
  bool isCompleted(DailyContext ctx, DailyTaskInfo task) =>
      _state(ctx)?.exhausted ?? false;

  @override
  String? check(DailyContext ctx, DailyTaskInfo task) => null;

  @override
  String? inlineDetail(DailyContext ctx, DailyTaskInfo task) {
    final s = _state(ctx);
    if (s == null) return null;
    return s.exhausted ? '今日次数已用完' : '${s.what}剩 ${s.left} 次';
  }

  /// `(剩几次, 前缀文案, 是否用完)`；判不了 → null。
  ({int left, String what, bool exhausted})? _state(DailyContext ctx) {
    final mid = asInt(ctx.stepParams['mid'], orElse: 0);
    if (mid <= 0) return null;
    final row = _rowOf(ctx.tables?.call('Dungeon'), mid) ??
        _rowOf(ctx.tables?.call('DungeonGrade'), mid);
    if (row == null) return null;
    // 服务端已经明确回过「次数已用完」：即使本地 dailyCount 还是旧值，
    // 也不能继续显示可执行（下一次 create 会被按点券收费）。
    // 整组共享额度时，组内**任一关**被拒就是整组用完（官方
    // `getDungeonHelperNumRemain` 本来就是把整组 dailyCount 求和后跟上限比）。
    // 这份结论只活在本次会话，兑换次数 / 进本成功都会清掉（见 SaveState）。
    if (ctx.freeExhaustedMids.contains(mid) || _groupExhausted(ctx, mid)) {
      return (left: 0, what: '免费次数', exhausted: true);
    }

    // 噩梦：次数是**共享宝箱池**（`DungeonGrade.treasureShareId`，27 关共用 `1400200`），
    // 逐关的 `dailyCountMax` 是哨兵、代表不了剩余（与 `dungeon_index::_dailyText` 同判）。
    if (asInt(row['difficult']) == 2) {
      return _fromTreasure(ctx, row, '噩梦');
    }

    // 新玩法档：整组共享每日次数（官方 `getDungeonHelperNumRemain`）。
    final mode = dungeonModeOfLevel(ctx.tables, mid);
    if (mode != null) {
      final remain = dungeonSharedRemain(ctx, mode);
      if (remain != null) {
        return (left: remain, what: mode.name, exhausted: remain <= 0);
      }
      // 这一组不共享每日次数（如万象古树：`shareDailyDungeonId = "-1"`）→ 次数走共享宝箱。
      return _fromTreasure(ctx, row, mode.name);
    }

    // 普通 / 精英：逐关 `Dungeon.dailyCountMax`（哨兵 = 不限次 → 不表态）。
    final max = asInt(row['dailyCountMax']);
    if (max <= 0 || max >= kNoDailyLimit) return null;
    final used = ctx.dungeonDaily?[mid] ?? 0;
    final left = max - used;
    return (
      left: left < 0 ? 0 : left,
      what: '本关',
      exhausted: used >= max,
    );
  }

  /// 组内有没有别的关被服务端拒过（整组共享同一份额度）。
  bool _groupExhausted(DailyContext ctx, int mid) {
    final mode = dungeonModeOfLevel(ctx.tables, mid);
    if (mode == null || !mode.sharedDaily) return false;
    return mode.shareIds.any(ctx.freeExhaustedMids.contains);
  }

  /// 共享宝箱池的剩余（噩梦 / 万象古树同族）。池还没读到（未进档）→ null（判不了）。
  ({int left, String what, bool exhausted})? _fromTreasure(
    DailyContext ctx,
    Map<Object?, Object?> row,
    String what,
  ) {
    final share = dungeonTreasureShareId(ctx.tables, row);
    final pool = ctx.dungeonTreasure;
    if (share <= 0 || pool == null) return null;
    final left = pool[share] ?? 0;
    return (left: left < 0 ? 0 : left, what: what, exhausted: left <= 0);
  }
}

/// 按 id 取配置行（容忍 `'1'` / `1` 两种键）。
Map? _rowOf(Object? table, int id) {
  if (table is! Map) return null;
  final v = table['$id'] ?? table[id];
  return v is Map ? v : null;
}

/// **道具消耗够不够** 的可执行性规则（用户 2026-10-18 拍板）。
///
/// 按当前方案算**最坏用量** = `刷图次数 × Σ(每条消耗 count，同道具累加)`，
/// 再跟**背包**比：**不够 → 不可执行**（不然两段式副本"先扣次数再结算"，会白扣）。
///
/// **范围只能是背包**（用户 2026-11-06 拍板）：刷图过程中打不开背包，
/// 仓库里的药取不出来，所以哪怕仓库有一堆也不算数。
///
/// **判不了 ≠ 不够**：拿不到背包时交给 `SpendPlan` 报 `unknown`
/// （红色「数据未就绪」），不再像老实现那样"判不了当通过"。
class DungeonConsumableRule extends ExecutabilityRule {
  @override
  bool get usesGate => true;

  @override
  GateOutcome? gate(DailyContext ctx, DailyTaskInfo task) {
    final needs = consumptionItemNeedsOf(
      consumptionsOf(ctx.stepParams['consumptions']),
      asInt(ctx.stepParams['times'], orElse: 1),
    );
    if (needs.isEmpty) return GateOutcome.pass();

    // 还魂丹的可用量 = 背包丹 + 免费复活剩余（用户 2026-10-19 拍板）。
    final free = freeResurrectRemaining(ctx) ?? 0;
    final plan = planSpend(
      ctx.stock,
      SpendRequest(
        items: needs,
        scope: kBagOnlyScope,
        extra: (id) => id == kReviveItemId ? free : 0,
      ),
      nameOf: ctx.materialLabel,
      shortLabel: '道具不足',
    );
    if (plan.affordable) return GateOutcome.pass();
    final detail = shortageDetailOf(plan, nameOf: ctx.materialLabel);
    if (plan.isUnknown) {
      return GateOutcome.unknown('道具数量读不到').withOptionalDetail(detail);
    }
    return GateOutcome.block('道具不足').withOptionalDetail(detail);
  }
}
