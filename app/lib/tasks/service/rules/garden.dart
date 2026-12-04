import '../../../domain/garden.dart';
import '../../daily_task.dart';

/// 「联盟药园」的可执行性（用户 2026-10-28 口径）—— **两侧分开判**。
///
/// **右侧任务库 / 积木**（`ctx.taskCatalog`）：只报**地块事实**，
/// **绝不读方案配置**（右侧是方案的积木、只有默认值；方案由积木拼出来，不能倒置）。
/// * 有到点没收的块 → 可执行，`可收取 N 块`；
/// * 到点已收、只剩铲除 → 可执行，`待铲除 N 块`（上一趟铲除失败的残留）；
/// * 没有可收的、有在长的 → 待完成，`还剩 120/95 分钟`；
/// * 全空地、背包里有种子 → 可执行，`待种植 N 块`；
/// * 全空地、一颗种子都没有 → 不可执行，`没有可种的种子`。
///   这一侧**没有「等盟友」**：谁来浇是用户配置的事，积木不替用户预设策略。
///
/// **左侧方案步骤 / 后台队列 / 一键方案**：按这一步自己的配置说话
/// （`params.garden`，读不到 = 没配置 = 默认值「等盟友」）。
/// 两侧唯一的差别就在这里：**只有「勾没勾琼浆浇灌」会改变判定**，
/// 执行流程完全同一份（`runGarden` 读 `ctx.params['garden']`，缺键走默认值）。
/// * 熟地还差 R 次琼浆、勾了浇灌、背包够浇 N 次（N≥1）→ 可执行，`可浇 N 次琼浆`，
///   下一次检查 = 现在（后台立刻回来浇）；
/// * 同上但一次都浇不起 → 待完成，`琼浆不够`（不排定时，等背包变化的信号，不空转）；
/// * 同上但没勾 → 待完成，`等盟友 R 块`，下一次检查 = 现在 + [`kGardenRecheckMinutes`]；
/// * 熟地已浇满 → 可执行（不额外写文案，状态词自己够用）；
/// * 没有可收的、有在长的 → 待完成，`还剩 N 分钟`；
/// * 空地且有种子 → 可执行，`可种 N 块`；一颗都没有 → 不可执行，`没有可种的种子`。
///
/// 「能浇几次」= 从前往后贪心：每块地按自己的 `fertilizePropNum` 消耗背包琼浆，
/// 库存或作物表判不了时**不拦**（宁可交给服务端拒绝，也不凭空判死）。
class GardenRule extends ExecutabilityRule {
  GardenRule();

  List<GardenPlantRow> _plants(DailyContext ctx) =>
      gardenPlants(ctx.tables?.call('GardenPlant'));

  /// 背包里有没有**任何一种**药园种子（按真实道具 id 查；拿不到背包 → true，
  /// 别凭「查不出」判死）。
  bool _hasAnySeed(DailyContext ctx, List<GardenPlantRow> plants) {
    final propTable = ctx.tables?.call('Prop');
    for (final p in plants) {
      final n = ctx.counterOf()(gardenSeedItemIdOf(p, propTable));
      if (n == null || n > 0) return true;
    }
    return false;
  }

  /// 这一步自己的药园配置（`params.garden`）；右侧（积木）**永远返回 null**。
  ///
  /// 取 `stepParamsByType['garden'] ?? stepParams`：日常页看清单时手上是一整个方案，
  /// 引擎跑某一步时 `stepParams` 就是那一步 —— 与洗练类规则同一口径。
  Map<String, Object?>? _configOf(DailyContext ctx) {
    final p = ctx.stepParamsByType['garden'] ??
        (ctx.stepParams.isNotEmpty
            ? ctx.stepParams
            : const <String, Object?>{});
    final cfg = p['garden'];
    return cfg is Map ? Map<String, Object?>.from(cfg) : null;
  }

  /// 把地块现状一次算齐（引擎一次判定会连问几个钩子，这里只算一遍数据）。
  _GardenView? _view(DailyContext ctx) {
    final st = gardenStateOf(ctx.rawInfo);
    if (st == null) return null; // 还没读到药园 → 不表态，别凭空判死
    final plants = _plants(ctx);
    final nowMs = ctx.serverTime.millisecondsSinceEpoch;

    var ripePickable = 0; // 到点、琼浆已满、还没收 → 收完就能铲
    var waitPulpBlocks = 0; // 到点、琼浆还没浇满
    var needUproot = 0; // 到点、保底已收，只剩铲
    var empty = 0; // 已开垦的空地
    var growing = 0; // 还在长
    final minutes = <int>[];

    // 「现在能自己浇几次」：从前往后贪心，按每块地自己的消耗扣背包琼浆。
    // 库存判不了（null）或作物表没加载 → 视为够浇（不拦，交给服务端拒绝）。
    var pulpBag = ctx.counterOf()(kGardenPulpItemId);
    var canPulp = 0;

    for (var pos = 0; pos < st.opened; pos++) {
      final soil = st.at(pos);
      if (soil == null || !soil.hasPlant) {
        empty++;
        continue;
      }
      if (soil.growing(nowMs)) {
        growing++;
        minutes.add(soil.remainMinutes(nowMs));
        continue;
      }
      if (soil.picked) {
        needUproot++;
        continue;
      }
      final remain = gardenPulpRemain(st, pos, plants);
      if (remain <= 0) {
        ripePickable++;
        continue;
      }
      waitPulpBlocks++;
      final unit = gardenPlantOf(plants, soil.plantId)?.fertilizePropNum ?? 0;
      if (pulpBag == null || unit <= 0) {
        canPulp += remain; // 判不了消耗 → 当作都浇得起
      } else {
        final n = pulpBag ~/ unit;
        final pour = n < remain ? n : remain;
        canPulp += pour;
        pulpBag -= pour * unit;
      }
    }

    return _GardenView(
      opened: st.opened,
      ripePickable: ripePickable,
      waitPulpBlocks: waitPulpBlocks,
      needUproot: needUproot,
      empty: empty,
      growing: growing,
      minutes: minutes,
      canPulp: canPulp,
      hasSeed: _hasAnySeed(ctx, plants),
      // 右侧（积木）不读配置：`pulpOn` 只可能在非 taskCatalog 的场合为 true。
      pulpOn: !ctx.taskCatalog && gardenPulpFirstOf(_configOf(ctx)),
    );
  }

  @override
  String? check(DailyContext ctx, DailyTaskInfo task) {
    final v = _view(ctx);
    if (v == null) return null;
    if (v.opened <= 0) return '药园没有地块';
    if (ctx.taskCatalog) {
      // 右侧积木：只报地块事实（到点 / 在长都算「有事」，不掺任何策略）。
      if (v.ripePickable > 0 ||
          v.waitPulpBlocks > 0 ||
          v.needUproot > 0 ||
          v.growing > 0) {
        return null;
      }
      if (v.empty > 0) return v.hasSeed ? null : _blockedOf(task);
      return _blockedOf(task);
    }
    // 左侧：有能收 / 能铲 / 待浇 / 在长 → 都不判死
    // （待浇的两条由 `pending` 说：勾了但浇不起 = 琼浆不够；没勾 = 等盟友）。
    final nothingToDo = v.ripePickable == 0 &&
        v.waitPulpBlocks == 0 &&
        v.needUproot == 0 &&
        v.growing == 0;
    if (nothingToDo && v.empty > 0 && !v.hasSeed) return _blockedOf(task);
    return null;
  }

  String _blockedOf(DailyTaskInfo task) =>
      task.statusCopy?.blocked.isNotEmpty == true
          ? task.statusCopy!.blocked
          : '没有可种的种子';

  @override
  String? pending(DailyContext ctx, DailyTaskInfo task) {
    final v = _view(ctx);
    if (v == null || v.opened <= 0) return null;
    // 可执行的（收 / 铲）不走「待完成」，否则引擎会把这一步直接跳过。
    if (v.ripePickable > 0 || v.needUproot > 0) return null;
    if (ctx.taskCatalog) {
      // 右侧：到点的地已在 `check` 里算可执行，这里只报在长的。
      if (v.growing > 0) return '还剩 ${v.minutes.join('/')} 分钟';
      return null;
    }
    if (v.waitPulpBlocks > 0) {
      if (!v.pulpOn) return '等盟友 ${v.waitPulpBlocks} 块';
      if (v.canPulp <= 0) return '琼浆不够';
      return null; // 够浇 = 可执行
    }
    if (v.growing > 0) return '还剩 ${v.minutes.join('/')} 分钟';
    return null;
  }

  @override
  String? inlineDetail(DailyContext ctx, DailyTaskInfo task) {
    final v = _view(ctx);
    if (v == null || v.opened <= 0) return null;
    if (ctx.taskCatalog) {
      // 右侧积木：`可收取` / `待铲除` / `待种植`，全是地块事实。
      if (v.ripePickable > 0 || v.waitPulpBlocks > 0) {
        return '可收取 ${v.ripePickable + v.waitPulpBlocks} 块';
      }
      if (v.needUproot > 0) return '待铲除 ${v.needUproot} 块';
      if (v.empty > 0 && v.hasSeed) return '待种植 ${v.empty} 块';
      return null;
    }
    if (v.ripePickable > 0) return '可收 ${v.ripePickable} 块';
    if (v.needUproot > 0) return '待铲除 ${v.needUproot} 块';
    if (v.waitPulpBlocks > 0 && v.pulpOn && v.canPulp > 0) {
      return '可浇 ${v.canPulp} 次琼浆';
    }
    if (v.empty > 0 && v.hasSeed) return '可种 ${v.empty} 块';
    return null;
  }

  /// 循环型：不设「今天做完了」（同灵宠采集）。
  @override
  bool isCompleted(DailyContext ctx, DailyTaskInfo task) => false;

  /// 下一次值得看的时间：
  /// * 有能收 / 能铲 / 够浇 / 能种 → 现在；
  /// * 有在长的 → 现在 + [`kGardenRecheckMinutes`] 分钟（盟友可能浇仙露提前成熟，
  ///   不能按当前 `finishTime` 一觉睡到点，否则会空出被提前的那几个小时）；
  /// * 等盟友浇琼浆 → 现在 + [`kGardenRecheckMinutes`] 分钟；
  /// * 勾了浇灌但琼浆不够、且没有在长的地 → 不排定时（等背包变化的信号，别空跑）。
  @override
  DateTime? nextCheckAt(DailyContext ctx, DailyTaskInfo task) {
    final v = _view(ctx);
    if (v == null || v.opened <= 0) return null;
    final now = ctx.serverTime;
    if (v.ripePickable > 0 || v.needUproot > 0) return now;
    if (v.empty > 0 && v.hasSeed) return now;
    if (!ctx.taskCatalog && v.waitPulpBlocks > 0 && v.pulpOn && v.canPulp > 0) {
      return now;
    }
    // 成长中：盟友浇仙露会把成熟时间提前（每人每天 5 次、每次 −2 小时，可连浇，
    // 极端情况刚种下就熟）→ 每 10 分钟回来看一次。
    if (v.growing > 0) {
      return now.add(const Duration(minutes: kGardenRecheckMinutes));
    }
    // 到点了、琼浆还没浇满（没在长的地）。
    if (!ctx.taskCatalog && v.waitPulpBlocks > 0) {
      if (v.pulpOn && v.canPulp <= 0) return null; // 琼浆不够：等背包变化的信号
      return now.add(const Duration(minutes: kGardenRecheckMinutes)); // 等盟友
    }
    return null;
  }
}

/// 一次判定用到的地块现状（[GardenRule._view] 算一遍，各钩子共用）。
class _GardenView {
  const _GardenView({
    required this.opened,
    required this.ripePickable,
    required this.waitPulpBlocks,
    required this.needUproot,
    required this.empty,
    required this.growing,
    required this.minutes,
    required this.canPulp,
    required this.hasSeed,
    required this.pulpOn,
  });

  final int opened;

  /// 到点、琼浆已满、还没收（收完就能铲）。
  final int ripePickable;

  /// 到点、琼浆还没浇满的块数。
  final int waitPulpBlocks;

  /// 到点、保底已收，只剩铲除。
  final int needUproot;

  /// 已开垦的空地数。
  final int empty;

  /// 在长的块数。
  final int growing;

  /// 每块在长地的剩余分钟（按地块号顺序）。
  final List<int> minutes;

  /// 现在就够浇几次琼浆（按背包库存贪心算）。
  final int canPulp;

  /// 背包里有没有药园种子。
  final bool hasSeed;

  /// 这一步勾了「琼浆浇灌」吗（右侧积木恒 false）。
  final bool pulpOn;
}
