/// 刷图项的**配置**：存什么、怎么读、跑哪些关、超没超次数。
///
/// 一份配置（写进方案步骤 `params` 的 [`kDungeonItemCfgKey`]）：
/// ```
/// {
///   "mode": "custom" | "clearAll" | "needStone" | "unlockNext",
///   "stopAt": 30020,   // 仅一键通关：通关到哪一关（含）；缺 = 一路通到底
///   "levels": { "30010": {"times": 2, "sweep": true, "hidden": false}, ... },
///   "material": { "5": {"act": "exchange", "to": 3}, ... }   // 阶段 → 动作
/// }
/// ```
/// **执行细节不在这里**：每轮时长 / 抖动 / 生命 / 战绩 / 间隔来自「刷图设置」
/// （默认值模板，见 `dungeonRunParams`），执行时按 `categoryKeyOfLevel + mid` 取。
/// 这样改设置就能对所有方案同时生效，方案里也不再有第二份会漂移的副本。
library;

import '../battle/dungeon_route.dart' show dungeonRouteOf;
import '../core/util.dart';
import '../domain/mechanics/medical_catalog.dart';
import '../domain/mechanics/stove_catalog.dart';
import '../domain/pill_plan.dart';
import 'daily_task.dart';
import 'dungeon_items.dart';
import 'dungeon_material_plan.dart';
import 'dungeon_modes.dart'
    show dungeonDropItemIds, dungeonLevelGateReason, nineTowerNormalIdOf;
import 'dungeon_refine.dart';
import 'time_energy_buy.dart';

/// 配置在方案步骤 `params` 里的键。
const String kDungeonItemCfgKey = 'cfg';

/// 一关的配置。
class DungeonLevelCfg {
  const DungeonLevelCfg({
    this.times = 0,
    this.sweep = false,
    this.hidden = false,
    this.elite = false,
  });

  /// 刷几次；`0` = 这一关不刷（表格里没有复选框，次数就是"选不选"）。
  final int times;

  /// 走扫荡（`Sweep` 表里有这一关且已解锁时才有意义）。
  final bool sweep;

  /// 只走隐藏关 / 支线（这一关流程里有 `extra` 时才有意义）。
  final bool hidden;

  /// 九宫塔专用：这一层打**精英层**（普通层行上的「精英」开关）。
  final bool elite;

  bool get selected => times > 0;

  DungeonLevelCfg copyWith({
    int? times,
    bool? sweep,
    bool? hidden,
    bool? elite,
  }) => DungeonLevelCfg(
    times: times ?? this.times,
    sweep: sweep ?? this.sweep,
    hidden: hidden ?? this.hidden,
    elite: elite ?? this.elite,
  );

  Map<String, Object?> toMap() => <String, Object?>{
    'times': times,
    if (sweep) 'sweep': true,
    if (hidden) 'hidden': true,
    if (elite) 'elite': true,
  };

  factory DungeonLevelCfg.from(Object? raw) {
    if (raw is num) return DungeonLevelCfg(times: raw.toInt());
    if (raw is! Map) return const DungeonLevelCfg();
    return DungeonLevelCfg(
      times: asInt(raw['times']),
      sweep: raw['sweep'] == true,
      hidden: raw['hidden'] == true,
      elite: raw['elite'] == true,
    );
  }
}

/// 一个刷图项的整份配置。
class DungeonItemCfg {
  const DungeonItemCfg({
    this.mode = DungeonItemMode.custom,
    this.stopAt,
    this.levels = const <int, DungeonLevelCfg>{},
    this.material = const MaterialPlan.empty(),
    this.consumptions = const <Object?>[],
    this.keepBestEquipment = false,
    this.sellFullHeartMats = false,
    this.exchangeFull = false,
    this.exchangeTimes = 0,
    this.exchangeMid,
    this.sellDroppedEquipment = false,
    this.keepEquipmentCount = 0,
    this.sellWeakFeathers = false,
  });

  final DungeonItemMode mode;

  /// 一键通关的**终点关**（含）；`null` = 一路通到底。
  /// 主线 clearAll 与九宫塔 unlockNext 共用（用户 2026-11-10）。
  final int? stopAt;
  final Map<int, DungeonLevelCfg> levels;
  final MaterialPlan material;

  /// 道具消耗清单（回元露 / 还魂丹…）：**整条 item 一份**，所有关共用
  /// （旧模型是每关一份；简化后按项配，执行时原样传给每一关）。
  final List<Object?> consumptions;

  /// 每轮后按「部位 + 种类」分组，组内只留最高战力一件，跨组不比较；
  /// 检查面覆盖装备 + 饰品（称号排除）。
  final bool keepBestEquipment;

  /// 养心法模式：十殿阎罗跑完后自动出售**已满品阶**的心法材料
  /// （仍被未满品阶需要的、以及用于冲炉的最高可炼品阶材料不卖）。
  final bool sellFullHeartMats;

  /// 「换满」：免费次数之外一路换到本周额度 / 能量用完，不看填的次数
  /// （用户 2026-11-11；口径 2026-11-13 修正）。
  final bool exchangeFull;

  /// 免费次数用完后，再用**时光能量**多换几次接着跑；`0` = 不换。
  /// 与 [exchangeFull] 任一成立即视为「开了兑换」（用户 2026-11-11）。
  final int exchangeTimes;

  /// 自定义模式：兑换次数给**哪一关**（表格的次数列此时变成选关列）。
  /// 共享次数的模式不用这个字段。
  final int? exchangeMid;

  /// 是否配了时光能量兑换：换满，或换几次 > 0。
  bool get exchangeActive => exchangeFull || exchangeTimes > 0;

  /// 每关跑完后出售**背包里的掉落装备**（含饰品，称号除外）。
  /// 与 [keepBestEquipment] 互斥：只留战力最高的那件时就不该全清。
  final bool sellDroppedEquipment;

  /// 背包里「每种装备（部位 + 种类）」保留几件战力最高的（神兽森林用）。
  /// `0` = 一件不留（全卖）；只调高，不会比 [keepBestEquipment] 更宽松。
  final int keepEquipmentCount;

  /// 每次任务后分解背包里品质 ≤4（紫及以下）的散装羽毛（天树王用）。
  ///
  /// 官方删除羽毛只有羽毛面板的「分解」（`scene.wingHandler.discard`），
  /// 没有卖金币的入口；只动未锁定的散装羽毛，已镶嵌的不在背包桶里。
  final bool sellWeakFeathers;

  factory DungeonItemCfg.fromParams(Map<String, Object?> params) =>
      DungeonItemCfg.fromRaw(params[kDungeonItemCfgKey]);

  factory DungeonItemCfg.fromRaw(Object? raw) {
    if (raw is! Map) return const DungeonItemCfg();
    final levels = <int, DungeonLevelCfg>{};
    final lv = raw['levels'];
    if (lv is Map) {
      for (final e in lv.entries) {
        final mid = asInt(e.key);
        if (mid <= 0) continue;
        final c = DungeonLevelCfg.from(e.value);
        if (c.times > 0 || c.sweep || c.hidden) levels[mid] = c;
      }
    }
    final sa = asInt(raw['stopAt']);
    final exMid = asInt(raw['exchangeMid']);
    return DungeonItemCfg(
      mode: dungeonItemModeOf('${raw['mode'] ?? ''}'),
      stopAt: sa > 0 ? sa : null,
      levels: levels,
      material: MaterialPlan.from(raw['material']),
      consumptions: raw['consumptions'] is List
          ? <Object?>[...(raw['consumptions'] as List)]
          : const <Object?>[],
      keepBestEquipment:
          raw['keepBestEquipment'] == true ||
          raw['keepBestOrnament'] == true, // 旧字段兼容
      sellFullHeartMats: raw['sellFullHeartMats'] == true,
      exchangeFull: raw['exchangeFull'] == true,
      exchangeTimes: asInt(raw['exchangeTimes']).clamp(0, 99),
      exchangeMid: exMid > 0 ? exMid : null,
      sellDroppedEquipment: raw['sellDroppedEquipment'] == true,
      keepEquipmentCount: asInt(raw['keepEquipmentCount']).clamp(0, 999),
      sellWeakFeathers: raw['sellWeakFeathers'] == true,
    );
  }

  /// 写回方案步骤参数的形状。
  Map<String, Object?> toParams() => <String, Object?>{kDungeonItemCfgKey: toMap()};

  Map<String, Object?> toMap() => <String, Object?>{
    'mode': switch (mode) {
      DungeonItemMode.custom => 'custom',
      DungeonItemMode.clearAll => 'clearAll',
      DungeonItemMode.needStone => 'needStone',
      DungeonItemMode.unlockNext => 'unlockNext',
      DungeonItemMode.heartMethod => 'heartMethod',
      DungeonItemMode.branchQuest => 'branchQuest',
      DungeonItemMode.ornament => 'ornament',
    },
    if (levels.isNotEmpty)
      'levels': <String, Object?>{
        for (final e in levels.entries) '${e.key}': e.value.toMap(),
      },
    if (stopAt != null) 'stopAt': stopAt,
    if (!material.isEmpty) 'material': material.toMap(),
    if (consumptions.isNotEmpty) 'consumptions': consumptions,
    if (keepBestEquipment) 'keepBestEquipment': true,
    if (sellFullHeartMats) 'sellFullHeartMats': true,
    if (exchangeFull) 'exchangeFull': true,
    if (exchangeTimes > 0) 'exchangeTimes': exchangeTimes,
    if (exchangeMid != null) 'exchangeMid': exchangeMid,
    if (sellDroppedEquipment) 'sellDroppedEquipment': true,
    if (keepEquipmentCount > 0) 'keepEquipmentCount': keepEquipmentCount,
    if (sellWeakFeathers) 'sellWeakFeathers': true,
  };

  DungeonLevelCfg levelOf(int mid) => levels[mid] ?? const DungeonLevelCfg();

  DungeonItemCfg _copy({
    DungeonItemMode? mode,
    int? stopAt,
    bool clearStopAt = false,
    Map<int, DungeonLevelCfg>? levels,
    MaterialPlan? material,
    List<Object?>? consumptions,
    bool? keepBestEquipment,
    bool? sellFullHeartMats,
    bool? exchangeFull,
    int? exchangeTimes,
    int? exchangeMid,
    bool clearExchangeMid = false,
    bool? sellDroppedEquipment,
    int? keepEquipmentCount,
    bool? sellWeakFeathers,
  }) => DungeonItemCfg(
    mode: mode ?? this.mode,
    stopAt: clearStopAt ? null : (stopAt ?? this.stopAt),
    levels: levels ?? this.levels,
    material: material ?? this.material,
    consumptions: consumptions ?? this.consumptions,
    keepBestEquipment: keepBestEquipment ?? this.keepBestEquipment,
    sellFullHeartMats: sellFullHeartMats ?? this.sellFullHeartMats,
    exchangeFull: exchangeFull ?? this.exchangeFull,
    exchangeTimes: exchangeTimes ?? this.exchangeTimes,
    exchangeMid: clearExchangeMid ? null : (exchangeMid ?? this.exchangeMid),
    sellDroppedEquipment: sellDroppedEquipment ?? this.sellDroppedEquipment,
    keepEquipmentCount: keepEquipmentCount ?? this.keepEquipmentCount,
    sellWeakFeathers: sellWeakFeathers ?? this.sellWeakFeathers,
  );

  DungeonItemCfg withMode(DungeonItemMode m) => _copy(mode: m);

  /// 改一键通关的终点关（`null` = 通到底）。
  DungeonItemCfg withStopAt(int? mid) => _copy(
    stopAt: mid != null && mid > 0 ? mid : null,
    clearStopAt: mid == null || mid <= 0,
  );

  DungeonItemCfg withLevel(int mid, DungeonLevelCfg cfg) {
    final next = <int, DungeonLevelCfg>{...levels};
    if (cfg.times <= 0 && !cfg.sweep && !cfg.hidden && !cfg.elite) {
      next.remove(mid);
    } else {
      next[mid] = cfg;
    }
    return _copy(levels: next);
  }

  DungeonItemCfg withMaterial(MaterialPlan plan) => _copy(material: plan);

  DungeonItemCfg withConsumptions(List<Object?> list) =>
      _copy(consumptions: list);

  DungeonItemCfg withKeepBestEquipment(bool value) =>
      _copy(keepBestEquipment: value);

  DungeonItemCfg withSellFullHeartMats(bool value) =>
      _copy(sellFullHeartMats: value);

  DungeonItemCfg withExchangeFull(bool value) => _copy(exchangeFull: value);

  DungeonItemCfg withExchangeTimes(int value) =>
      _copy(exchangeTimes: value.clamp(0, 99));

  /// 自定义模式的兑换关卡（`null` = 没选）。
  DungeonItemCfg withExchangeMid(int? mid) => _copy(
    exchangeMid: mid != null && mid > 0 ? mid : null,
    clearExchangeMid: mid == null || mid <= 0,
  );

  DungeonItemCfg withSellDroppedEquipment(bool value) =>
      _copy(sellDroppedEquipment: value);

  DungeonItemCfg withKeepEquipmentCount(int value) =>
      _copy(keepEquipmentCount: value.clamp(0, 999));

  DungeonItemCfg withSellWeakFeathers(bool value) =>
      _copy(sellWeakFeathers: value);
}

/// 字符串 → 模式（认不出按自定义）。
DungeonItemMode dungeonItemModeOf(String raw) => switch (raw) {
  'clearAll' => DungeonItemMode.clearAll,
  'needStone' => DungeonItemMode.needStone,
  'unlockNext' => DungeonItemMode.unlockNext,
  'heartMethod' => DungeonItemMode.heartMethod,
  'branchQuest' => DungeonItemMode.branchQuest,
  'ornament' => DungeonItemMode.ornament,
  _ => DungeonItemMode.custom,
};

/// 一个要跑的关卡。
class DungeonTarget {
  const DungeonTarget({required this.mid, required this.times, this.sweep = false, this.hidden = false});

  final int mid;
  final int times;
  final bool sweep;
  final bool hidden;
}

/// 一次解析的结果（`note` 非空 = 这一次一关都不跑，要给用户一句原因）。
class DungeonTargetPlan {
  const DungeonTargetPlan(this.targets, [this.note, this.stoppedAt]);

  final List<DungeonTarget> targets;
  final String? note;

  /// 一键通关**停在哪一关、为什么**（`「邀月廊」需要 5 级`）；
  /// 没被拦 → null。只用于日志 / 结果句，不影响选关。
  final String? stoppedAt;

  bool get isEmpty => targets.isEmpty;
}

/// 按配置 + 存档事实解析**这一次要跑哪些关、各几次**。
///
/// * 自定义：表格里填了次数的关（按表格顺序）；
/// * 一键通关：第一个没通的关起，逐个「没通且门槛通过」的关，每关 1 次；
///   可选「通关到哪一关」（`cfg.stopAt`，含；缺 = 一路通到底，七轮）；
/// * 一键通关（九宫塔）：按表内顺序逐个打「没通且现在能进」的下一关，每关 1 次；
///   可选「通关到哪一关」（`cfg.stopAt`，含；用户 2026-11-10）；
///   被表外条件卡住 / 关不够 / 到终点时重复最后一关，把剩余次数用完；
/// * 补强化石：已解锁、且掉落强化石阶段 **不低于** 1p 在穿装备里最低阶段的关，
///   每关用完当日次数。等于最低阶段的关也要刷 —— 那正是最低那件装备下一级要用的石头。
///
/// [forRun] = 真跑（按**今日剩余**再收口一次）；配置弹窗校验用 false（按每日上限）。
/// [checkGate] = 要不要按硬门槛（等级 / 前置 / 进入道具）当场裁掉关：
/// * **真跑**用 true —— 这一关现在进不去就停，别白发一条注定被拒的请求；
/// * **配置 / 校验**一律用 false —— 排方案时「没解锁」只是当下的快照，
///   前面步骤很可能先把地图打通（用户 2026-11-04），先收进来、跑时再判。
DungeonTargetPlan dungeonItemTargets(
  DailyContext ctx,
  DungeonItem item,
  DungeonItemCfg cfg, {
  required bool forRun,
  bool checkGate = true,
}) {
  // 九宫塔旧配置：以前单独勾选的精英层，折叠成普通层的「精英」开关。
  cfg = migrateNineTowerCfg(ctx, item, cfg);
  switch (cfg.mode) {
    case DungeonItemMode.custom:
      final rows = dungeonItemLevels(ctx, item);
      final byId = <int, DungeonItemLevel>{for (final r in rows) r.id: r};
      // 开了时光能量兑换 → 只跑**选中的那一关**：换几次 = 免费跑完后再换几次，
      // 换满 = 免费额度之外一路换到换不动（用户 2026-11-11）。
      final exchange = cfg.exchangeActive &&
          dungeonItemModeAllowsExchange(item, cfg.mode);
      if (exchange) {
        return _customExchangePlan(
          ctx,
          item,
          cfg,
          byId: byId,
          forRun: forRun,
        );
      }
      final targets = <DungeonTarget>[];
      // 真跑时**跳过现在进不去的关**：配方案时允许先加（前面的步骤可能解锁），
      // 但真跑这一趟不能白发注定被拒的进本请求；日志里写清跳过了几关（2026-11-04）。
      final locked = <String>[];
      for (final r in rows) {
        // 九宫塔精英层不再单独配置，只作为普通层「精英」开关的目标。
        if (r.isEliteNineTower) continue;
        final c = cfg.levelOf(r.id);
        if (!c.selected) continue;
        // 「精英」开关打开时，实际打配对的精英层；次数 / 剩余 / 门槛都按它算。
        final target = c.elite && r.eliteId != null ? byId[r.eliteId!] ?? r : r;
        if (forRun && target.gateReason.isNotEmpty) {
          locked.add('${dungeonItemLevelLabel(item, target)}${target.gateReason}');
          continue;
        }
        var times = c.times;
        if (forRun) {
          final left = target.freeRuns;
          if (left != null && times > left) times = left;
        }
        if (times <= 0) continue;
        targets.add(
          DungeonTarget(
            mid: target.id,
            times: times,
            sweep: c.sweep && target.sweepable,
            hidden: c.hidden && target.hasExtra,
          ),
        );
      }
      if (targets.isEmpty) {
        if (locked.isNotEmpty) {
          return DungeonTargetPlan(
            const <DungeonTarget>[],
            '没有能跑的关卡（${locked.first}）',
          );
        }
        // 有配置但真跑时被「今日剩余」收口到 0（次数用完）→ note 留空，
        // 让上层按「已完成 · 今日次数已用完」判，别误报成「还没填次数」。
        final anySelected = cfg.levels.values.any((c) => c.selected);
        return DungeonTargetPlan(
          const <DungeonTarget>[],
          anySelected ? null : '自定义模式还没给任何一关填次数（至少填 1 关）',
        );
      }
      return DungeonTargetPlan(
        targets,
        locked.isEmpty ? null : '跳过 ${locked.length} 关未解锁（${locked.first}）',
      );

    case DungeonItemMode.clearAll:
      // 按表内顺序一路通关：已通的关跳过；**碰到未解锁的关就停**
      // （用户 2026-11-03 四轮：不是跨过它去打后面的关）。
      // 七轮：主线可选「通关到哪一关」（含）——打到所选关就收手；
      // 所选关已通 = 到此为止，后面的更不打。
      // 一键通关就是顺着 `prevId` 链一关关往前打 —— **本项表内的前置关不算门槛**
      // （clearAllGate：否则快照里第 1 关还没通，第 2 关就判「需先通关第 1 关」，
      // 永远只打一关；用户 2026-11-03 七轮实测主线 / 精英都只跑了 1 关）。
      // 表**外**前置（精英 / 噩梦要的主线同名关）、等级、道具仍算门槛。
      final rows = dungeonItemLevels(ctx, item, clearAllGate: true);
      final stopAt = cfg.stopAt;
      // **配置 / 执行前不按门槛拦**（用户 2026-11-03 七轮补丁）：精英 / 噩梦每关
      // 都挂着「需先通关主线同名关」的前置，而方案里前面的步骤很可能就是先打主线 ——
      // 排方案时静态判「没解锁」会让人根本配不进去。所以校验时（checkGate=false）
      // 一律先收进 targets，真跑到这一关时再按**当时的存档**判（checkGate=true）。
      final targets = <DungeonTarget>[];
      String? lockedAt;
      for (final r in rows) {
        if (r.passed) {
          if (stopAt != null && r.id == stopAt) break;
          continue;
        }
        if (checkGate && r.gateReason.isNotEmpty) {
          lockedAt = '${dungeonItemLevelLabel(item, r)}${r.gateReason}';
          break;
        }
        targets.add(DungeonTarget(mid: r.id, times: 1));
        if (stopAt != null && r.id == stopAt) break;
      }
      if (targets.isEmpty) {
        return DungeonTargetPlan(
          const <DungeonTarget>[],
          lockedAt == null
              ? '已经全部通关，没有要打的关'
              : '下一关没解锁：$lockedAt',
          lockedAt,
        );
      }
      return DungeonTargetPlan(targets, null, lockedAt);

    case DungeonItemMode.unlockNext:
      return _unlockNextTargets(
        ctx,
        item,
        stopAt: cfg.stopAt,
        forRun: forRun,
        checkGate: checkGate,
        exchangeFull: cfg.exchangeFull,
        exchangeTimes: cfg.exchangeTimes,
      );

    case DungeonItemMode.needStone:
      final rows = dungeonItemLevels(ctx, item);
      final found = RefineIndex.fromTables(ctx.tables).lowestWornStageEx(ctx.rawInfo);
      if (found.fail != null) {
        final why = switch (found.fail!) {
          RefineStageFail.noTable => '强化表 EquRefine 未加载（配置快照缺表），重启应用重新拉取快照',
          RefineStageFail.noEquip => '存档里没有 1p 在穿装备（没进档），补强化石不能确定要刷哪些关',
          RefineStageFail.unrecognized => '在穿装备认不出强化阶段（装备 id 或强化等级不在配置表里）',
        };
        return DungeonTargetPlan(const <DungeonTarget>[], why);
      }
      final lowest = found.stage!;
      final targets = <DungeonTarget>[
        for (final r in rows)
          if (r.gateReason.isEmpty &&
              r.stoneRank != null &&
              // **不低于**（用户 2026-11-15 报「衣服 111 级不补第 19 阶石头」）：
              // 等于最低阶段的关掉的正是最低那件装备下一级要用的石头；
              // 写成严格大于会把它排除，永远补不到。
              r.stoneRank! >= lowest)
            // 要补的关**用完当日次数**（用户 2026-11-03 四轮：
            // 不是每关只补 1 次）；真跑时按今日剩余收口。
            DungeonTarget(
              mid: r.id,
              times: dungeonItemLevelCap(
                item,
                r,
                forRun: forRun,
              ),
            ),
      ]..removeWhere((t) => t.times <= 0);
      if (targets.isEmpty) {
        return DungeonTargetPlan(
          const <DungeonTarget>[],
          '没有需要补的强化石：已解锁的关卡掉的都低于当前最低阶段'
          '（${stoneNameOf(ctx.tables, lowest)}）',
        );
      }
      return DungeonTargetPlan(targets);

    case DungeonItemMode.heartMethod:
      return _heartMethodTargets(
        ctx,
        item,
        forRun: forRun,
        exchangeFull: cfg.exchangeFull,
        exchangeTimes: cfg.exchangeTimes,
      );

    case DungeonItemMode.branchQuest:
      return _branchQuestTargets(
        ctx,
        item,
        forRun: forRun,
        exchangeFull: cfg.exchangeFull,
        exchangeTimes: cfg.exchangeTimes,
      );

    case DungeonItemMode.ornament:
      // 只认有隐藏图的关、走隐藏支线；单图（UI/validator 已限，这里再兜底取第一个）。
      final rows = dungeonItemLevels(ctx, item);
      final targets = <DungeonTarget>[];
      for (final r in rows) {
        final c = cfg.levelOf(r.id);
        if (!c.selected || !r.hasExtra) continue;
        if (forRun && r.gateReason.isNotEmpty) continue;
        var times = c.times;
        if (forRun && r.freeRuns != null && times > r.freeRuns!) {
          times = r.freeRuns!;
        }
        if (times <= 0) continue;
        targets.add(DungeonTarget(mid: r.id, times: times, hidden: true));
      }
      if (targets.isEmpty) {
        return const DungeonTargetPlan(
          <DungeonTarget>[],
          '没有可刷饰品的隐藏图关卡',
        );
      }
      return DungeonTargetPlan(<DungeonTarget>[targets.first]);
  }
}

/// 自定义 + 时光能量兑换：只跑选中的那一关。
///
/// 总次数 = **这一关的免费次数 + 换几次**（换满 = 免费额度之外一路换到
/// 本周额度 / 能量用完）；
/// 免费次数判不出来 → 如实提示，不猜。
DungeonTargetPlan _customExchangePlan(
  DailyContext ctx,
  DungeonItem item,
  DungeonItemCfg cfg, {
  required Map<int, DungeonItemLevel> byId,
  required bool forRun,
}) {
  final mid = cfg.exchangeMid;
  if (mid == null) {
    return const DungeonTargetPlan(
      <DungeonTarget>[],
      '请先在表格里选择一个关卡，再兑换次数',
    );
  }
  final row = byId[mid];
  if (row == null || row.isEliteNineTower) {
    return const DungeonTargetPlan(
      <DungeonTarget>[],
      '选中的兑换关卡不在这个玩法的关卡表里',
    );
  }
  final c = cfg.levelOf(mid);
  final target = c.elite && row.eliteId != null ? byId[row.eliteId!] ?? row : row;
  if (forRun && target.gateReason.isNotEmpty) {
    return DungeonTargetPlan(
      const <DungeonTarget>[],
      '${dungeonItemLevelLabel(item, target)}${target.gateReason}',
    );
  }
  final cap = dungeonItemLevelCap(item, target, forRun: false);
  final energyRow = timeEnergyRowForMid(ctx.tables, target.id);
  final weeklyLeft = timeEnergyWeeklyLeft(ctx, energyRow);
  // 兑换买的是免费次数之外的额外次数（见 [_exchangeTargetLeft]）。
  final buyable =
      energyRow == null ? 0 : (weeklyLeft ?? energyRow.weeklyMax);
  int times;
  if (cfg.exchangeFull) {
    // 真跑按今日免费剩余，配置 / 校验按每日免费上限（不受今天状态限制）。
    final free = forRun ? target.freeRuns : cap;
    if (free == null) {
      return DungeonTargetPlan(
        const <DungeonTarget>[],
        '判不了「${target.name}」的免费次数，没法算要换几次',
      );
    }
    times = free + buyable;
  } else {
    final free = target.freeRuns;
    if (free == null) {
      return DungeonTargetPlan(
        const <DungeonTarget>[],
        '判不了「${target.name}」的免费次数，没法算要换几次',
      );
    }
    times = free + cfg.exchangeTimes;
    final most = free + buyable;
    if (times > most) times = most;
  }
  if (times <= 0) {
    return DungeonTargetPlan(
      const <DungeonTarget>[],
      forRun ? '今天「${target.name}」没有次数可跑了' : '「${target.name}」没有可跑的次数',
    );
  }
  return DungeonTargetPlan(<DungeonTarget>[
    DungeonTarget(
      mid: target.id,
      times: times,
      sweep: c.sweep && target.sweepable,
      hidden: c.hidden && target.hasExtra,
    ),
  ]);
}

/// 九宫塔旧配置迁移：以前**单独勾选的精英层**，折叠成对应普通层的「精英」开关。
///
/// 用户 2026-11-09 拍板：精英层不再单独列出。老方案里的精英关卡 id 不会被丢掉，
/// 加载时映射回普通层并置 `elite=true`；普通层本来就有配置时以普通层为准。
DungeonItemCfg migrateNineTowerCfg(
  DailyContext ctx,
  DungeonItem item,
  DungeonItemCfg cfg,
) {
  if (item.type != 'dungeon_nine_tower' || cfg.levels.isEmpty) return cfg;
  final levels = <int, DungeonLevelCfg>{};
  var changed = false;
  for (final e in cfg.levels.entries) {
    final normal = nineTowerNormalIdOf(ctx.tables, e.key);
    if (normal == null) {
      levels[e.key] = e.value;
      continue;
    }
    changed = true;
    if (levels.containsKey(normal) || cfg.levels.containsKey(normal)) continue;
    if (e.value.times <= 0 && !e.value.sweep && !e.value.hidden) continue;
    levels[normal] = e.value.copyWith(elite: true);
  }
  if (!changed) return cfg;
  return DungeonItemCfg(
    mode: cfg.mode,
    stopAt: cfg.stopAt,
    levels: levels,
    material: cfg.material,
    consumptions: cfg.consumptions,
    keepBestEquipment: cfg.keepBestEquipment,
    sellFullHeartMats: cfg.sellFullHeartMats,
    exchangeFull: cfg.exchangeFull,
    exchangeTimes: cfg.exchangeTimes,
    exchangeMid: cfg.exchangeMid,
    sellDroppedEquipment: cfg.sellDroppedEquipment,
    keepEquipmentCount: cfg.keepEquipmentCount,
  );
}

/// 十殿「养心法」选关（用户 2026-11-09）。
///
/// 1. 1p 的 6 种心法按 `Medical.grade` 分品，每种吃满 `numMax` 颗算满；
/// 2. 从一品往上找**第一个没养满**的品阶；
/// 3. 该品丹药能炼（官方开放判定：炉等级够 + 无需秘方 + 要求关已通）→ 刷它对应的殿；
/// 4. 该品还炼不了 → 刷「能炼的最高品阶」对应的殿；全部养满也按这一条。
///
/// 「品阶 → 殿」不写死：用该品配方材料的掉落反查
/// （`Dungeon.dropId → Drop.itemId`），配置表换名字/换顺序都自动跟上。
DungeonTargetPlan _heartMethodTargets(
  DailyContext ctx,
  DungeonItem item, {
  required bool forRun,
  bool exchangeFull = false,
  int exchangeTimes = 0,
}) {
  final tables = ctx.tables;
  if (tables == null) {
    return const DungeonTargetPlan(
      <DungeonTarget>[],
      '配置表未加载，无法判断养心法关卡',
    );
  }
  final stove = StoveCatalog.fromTable(tables('Compose'));
  final medical = MedicalCatalog.fromTable(tables('Medical'));
  final info = ctx.rawInfo;
  if (info is! Map) {
    return const DungeonTargetPlan(<DungeonTarget>[], '没有读到存档');
  }
  final p1 = info['p1'];
  if (p1 is! Map) {
    return const DungeonTargetPlan(<DungeonTarget>[], '没有角色1数据');
  }
  final role = p1.cast<String, Object?>();
  final snap = info.cast<String, Object?>();

  final pills = stove.ofKind(ComposeKind.pill);
  if (pills.isEmpty || medical.all.isEmpty) {
    return const DungeonTargetPlan(
      <DungeonTarget>[],
      '配置表里没有丹药配方 / 服用数据',
    );
  }

  // 品阶 → 该品的丹药配方（一条配方对应一种心法丹药）。
  final recipesOfGrade = <int, List<ComposeRecipe>>{};
  for (final r in pills) {
    final med = medical.byTargetId(r.targetId);
    if (med == null) continue;
    (recipesOfGrade[med.grade] ??= <ComposeRecipe>[]).add(r);
  }
  final grades = <int>{for (final m in medical.all) m.grade}.toList()..sort();
  if (grades.isEmpty) {
    return const DungeonTargetPlan(<DungeonTarget>[], '丹药配置里没有品阶');
  }
  final open = stove.openRecipes(snap).toSet();

  bool fullOf(int grade) {
    var has = false;
    for (final m in medical.all) {
      if (m.grade != grade) continue;
      has = true;
      if (!medical.isFull(role, m)) return false;
    }
    return has;
  }

  bool craftableOf(int grade) {
    final rs = recipesOfGrade[grade];
    if (rs == null || rs.isEmpty) return false;
    for (final r in rs) {
      if (!open.contains(r)) return false;
    }
    return true;
  }

  // 最低没满的品阶能炼 → 就是它；炼不了（或全满）→ 能炼的最高品阶。
  int? targetGrade;
  for (final g in grades) {
    if (fullOf(g)) continue;
    if (craftableOf(g)) targetGrade = g;
    break;
  }
  if (targetGrade == null) {
    for (final g in grades) {
      if (craftableOf(g)) targetGrade = g;
    }
  }
  if (targetGrade == null) {
    return const DungeonTargetPlan(
      <DungeonTarget>[],
      '炼丹炉当前还炼不了任何品阶的丹药',
    );
  }

  // 该品配方用到的材料 → 哪个十殿关卡掉它。
  final materials = <String>{
    for (final r in recipesOfGrade[targetGrade] ?? const <ComposeRecipe>[])
      for (final m in r.materials)
        if (m.type == 'item') m.id,
  };
  int? mid;
  for (final id in dungeonItemLevelIds(ctx, item)) {
    if (dungeonDropItemIds(tables, id).any(materials.contains)) {
      mid = id;
      break;
    }
  }
  if (mid == null) {
    return DungeonTargetPlan(
      const <DungeonTarget>[],
      '$targetGrade 品丹药在十殿阎罗里找不到对应关卡',
    );
  }

  // 目标殿现在进不去 → 如实提示（状态显示不可执行），不白发注定被拒的请求。
  if (forRun) {
    DungeonItemLevel? targetRow;
    for (final r in dungeonItemLevels(ctx, item)) {
      if (r.id == mid) {
        targetRow = r;
        break;
      }
    }
    if (targetRow != null && targetRow.gateReason.isNotEmpty) {
      return DungeonTargetPlan(
        const <DungeonTarget>[],
        '「${targetRow.name}」未解锁：${targetRow.gateReason}',
      );
    }
  }

  // 换满 → 免费剩余 + 本周还能换的次数；填了次数 → 免费剩余 + 换几次；
  // 都没填 → 原来的口径（真跑按今日剩余，配置按每日上限）。
  final left = _exchangeTargetLeft(
    ctx,
    item,
    forRun: forRun,
    full: exchangeFull,
    times: exchangeTimes,
  );
  if (left == null) {
    return const DungeonTargetPlan(
      <DungeonTarget>[],
      '判不了十殿阎罗的次数上限（缺 DungeonHelper / Dungeon 行）',
    );
  }
  if (left <= 0) {
    return DungeonTargetPlan(
      const <DungeonTarget>[],
      forRun ? '今天十殿阎罗次数已用完' : '十殿阎罗每日次数上限为 0',
    );
  }

  return DungeonTargetPlan(
    <DungeonTarget>[DungeonTarget(mid: mid, times: left)],
  );
}

/// 天树王「支线任务」的一次选关结果（[isEmpty] = 这次一关都不打，[note] 给原因）。
class BranchQuestPick {
  const BranchQuestPick({
    required this.mid,
    required this.questId,
    required this.questName,
    required this.times,
    this.note,
    this.stoppedAt,
  });

  const BranchQuestPick.empty(this.note)
    : mid = 0,
      questId = 0,
      questName = '',
      times = 0,
      stoppedAt = null;

  /// 要打的天树王关卡（700101 / 700201 / 700301）。
  final int mid;

  /// 对应的支线任务 id（`TaskType` 表键，如 1307）。
  final int questId;

  /// 支线任务名（日志里写「驱逐青鸾」这类人话）。
  final String questName;

  /// 这次打几次（= 整组今日剩余，最多 2）。
  final int times;

  final String? note;
  final String? stoppedAt;

  bool get isEmpty => mid <= 0;
}

class _BranchQuestDef {
  const _BranchQuestDef(this.questId, this.mid, this.name);

  final int questId;
  final int mid;
  final String name;
}

/// 天树王「支线任务」选关（用户 2026-11-10）。
///
/// 机制：tab0 三关 `700101 / 700201 / 700301` 各对应一条 `TaskType.label==1`
/// 的支线任务（1307 驱逐青鸾 / 1309 驱逐金曜孔雀王 / 1314 驱逐金翅大鹏雕），
/// 进度在存档 `info.quest[qid]` 的 `status`（1 进行中 / 2 可领 / 3 已领）。
///
/// 口径：
/// * 按关卡升序找**第一个 `status < 2`** 的支线；`status` 2 / 3 都算完成
///   （本次不领奖，领奖归主线 / 支线任务）；
/// * 三条都完成后退化到本组最后一关（`700301` 金翅大鹏雕），把剩余次数用完；
/// * 次数 = 整组今日剩余（[remain] 可覆盖，执行时每跑完一关重新规划）；
/// * 配置 / 加入方案时**不按门槛拦**，真跑时这一关进不去才如实说；
/// * 下一条支线的关这会儿进不去（等级 / 前置）→ **回落到本次已经跑通的关**，
///   把整组次数用完（用户 2026-11-10：支线模式不能剩次数）。
///
/// 关卡与任务的对应**从 `TaskType` 现查**（`dungeonId` / `targetId` /
/// `perDungeonId` 命中本项关卡），不写死任务 id。
BranchQuestPick branchQuestPick(
  DailyContext ctx,
  DungeonItem item, {
  required bool forRun,
  int? remain,
  Set<int> clearedThisRun = const <int>{},
  Set<int> ranThisRun = const <int>{},
}) {
  final levelIds = dungeonItemLevelIds(ctx, item);
  if (levelIds.isEmpty) {
    return const BranchQuestPick.empty('配置表里没有这个玩法的关卡');
  }
  final defs = _branchQuestDefsOf(
    ctx.tables?.call('TaskType'),
    levelIds.toSet(),
  );
  if (defs.isEmpty) {
    return const BranchQuestPick.empty('任务配置里找不到天树王的支线任务');
  }
  final questMap = ctx.liveQuestMap?.call() ?? ctx.questMap;
  _BranchQuestDef? pick;
  for (final d in defs) {
    if (_questStatusOf(questMap, d.questId) < 2) {
      pick = d;
      break;
    }
  }
  // status 2 / 3 都算完成；全部完成 → 刷最后一关（700301 金翅大鹏雕）。
  pick ??= defs.last;

  final left = remain ??
      (forRun
          ? dungeonItemSharedRemain(ctx, item)
          : dungeonItemSharedCap(ctx, item));
  if (left == null) {
    return const BranchQuestPick.empty(
      '判不了天树王的次数上限（配置表缺 DungeonHelper / Dungeon 行）',
    );
  }
  if (left <= 0) {
    return BranchQuestPick.empty(
      forRun ? '今天天树王次数已用完' : '天树王每日次数上限为 0',
    );
  }
  if (forRun) {
    // 真跑到这一关才判门槛；**本次已经打过的关不算前置**（存档快照还没刷新，
    // 但服务端已经认了，否则同一轮永远跨不到下一条支线）。
    final gate = _branchRunGate(ctx, pick.mid, clearedThisRun);
    if (gate.isNotEmpty) {
      // 下一条支线这会儿进不去（等级不够 / 前置没通）——但不能把整组次数剩下来：
      // 从高到低回落到**本次已经跑成**的关，继续把次数跑完。
      _BranchQuestDef? fallback;
      for (final d in defs.reversed) {
        if (!ranThisRun.contains(d.mid)) continue;
        if (_branchRunGate(ctx, d.mid, clearedThisRun).isNotEmpty) continue;
        fallback = d;
        break;
      }
      if (fallback == null) {
        return BranchQuestPick.empty(
          '「${_levelNameOf(ctx, pick.mid)}」未解锁：$gate',
        );
      }
      pick = fallback;
    }
  }
  final name = pick.name.isNotEmpty
      ? pick.name
      : _levelNameOf(ctx, pick.mid);
  return BranchQuestPick(
    mid: pick.mid,
    questId: pick.questId,
    questName: name,
    times: left,
  );
}

/// 支线这一关这会儿能不能进（空串 = 能）；配置行缺失 → 当能进（真跑时如实报错）。
String _branchRunGate(DailyContext ctx, int mid, Set<int> ignorePrev) {
  final row = _dungeonRowById(ctx, mid);
  return row == null
      ? ''
      : dungeonLevelGateReason(ctx, row, ignorePrev: ignorePrev);
}

DungeonTargetPlan _branchQuestTargets(
  DailyContext ctx,
  DungeonItem item, {
  required bool forRun,
  int? remain,
  bool exchangeFull = false,
  int exchangeTimes = 0,
}) {
  final left = remain ??
      _exchangeTargetLeft(
        ctx,
        item,
        forRun: forRun,
        full: exchangeFull,
        times: exchangeTimes,
      );
  final pick = branchQuestPick(ctx, item, forRun: forRun, remain: left);
  if (pick.isEmpty) {
    return DungeonTargetPlan(const <DungeonTarget>[], pick.note, pick.stoppedAt);
  }
  return DungeonTargetPlan(
    <DungeonTarget>[DungeonTarget(mid: pick.mid, times: pick.times)],
  );
}

/// `TaskType` 里 `label == 1` 且命中本项关卡的支线（按关卡升序，同关按任务 id）。
List<_BranchQuestDef> _branchQuestDefsOf(Object? table, Set<int> levelIds) {
  if (table is! Map) return const <_BranchQuestDef>[];
  final out = <_BranchQuestDef>[];
  for (final v in table.values) {
    if (v is! Map) continue;
    if (asInt(v['label'], orElse: -1) != 1) continue;
    final qid = asInt(v['id'], orElse: -1);
    if (qid <= 0) continue;
    final mid = _questLevelIdOf(v, levelIds);
    if (mid == null) continue;
    final rawName = '${v['name'] ?? ''}'.trim();
    out.add(
      _BranchQuestDef(qid, mid, rawName == 'null' ? '' : rawName),
    );
  }
  out.sort((a, b) {
    final byLevel = a.mid.compareTo(b.mid);
    return byLevel != 0 ? byLevel : a.questId.compareTo(b.questId);
  });
  return out;
}

/// 支线任务挂在哪一关：`dungeonId` / `targetId` / `perDungeonId` 任一命中本项关卡。
///
/// 三种字段在不同任务族里各用各的（精英日常用 `perDungeonId`，天树王支线用
/// `dungeonId`），所以逐个试；值可能是单个数字，也可能是 `;` / `,` 分隔的一列。
int? _questLevelIdOf(Map<Object?, Object?> row, Set<int> levelIds) {
  for (final key in const <String>['dungeonId', 'targetId', 'perDungeonId']) {
    for (final part in '${row[key] ?? ''}'.split(RegExp('[;,]'))) {
      final id = int.tryParse(part.trim());
      if (id != null && levelIds.contains(id)) return id;
    }
  }
  return null;
}

int _questStatusOf(Map<int, dynamic> questMap, int qid) {
  final q = questMap[qid];
  return q is Map ? asInt(q['status']) : 0;
}

String _levelNameOf(DailyContext ctx, int mid) {
  final name = '${_dungeonRowById(ctx, mid)?['name'] ?? ''}'.trim();
  return name.isEmpty || name == 'null' ? '关卡 $mid' : name;
}

/// 十殿阎罗「养心法」跑完后，**可以自动出售**的已满品阶心法材料。
///
/// 三条不卖（用户 2026-11-10）：
/// * 还被**别的没满品阶**需要（[materialStillNeeded]）；
/// * 下一品炉等级还没解锁（[nextLockedGrade]），且该品是当前能炼的**最高品阶**
///   （[highestCraftableGrade]）—— 留着继续合成冲炉；
/// * 该品本身还没吃满（只处理 [PillGradePlan.allFull] 的品阶）。
///
/// 读不到配方 / 存档 → 空表（一件都不卖，不猜）。
List<String> fullHeartMatsToSell(
  Map<String, Object?> info,
  Object? Function(String)? tables,
) {
  final stove = StoveCatalog.fromTable(tables?.call('Compose'));
  final medical = MedicalCatalog.fromTable(tables?.call('Medical'));
  final grades = pillGradePlans(stove, medical);
  if (grades.isEmpty) return const <String>[];
  final p1 = info['p1'];
  if (p1 is! Map) return const <String>[];
  final role = p1.cast<String, Object?>();

  final level = StoveCatalog.stoveLevel(info);
  final nextLocked = nextLockedGrade(grades, level);
  final highest = highestCraftableGrade(grades, level);
  final out = <String>{};
  for (final g in grades) {
    if (!g.allFull(role, medical)) continue;
    final keepForStove = nextLocked != null &&
        highest != null &&
        g.grade == highest.grade;
    if (keepForStove) continue;
    for (final id in g.materialIds) {
      if (materialStillNeeded(id, grades, role, medical)) continue;
      out.add(id);
    }
  }
  return out.toList()..sort();
}

/// 选定「这次要跑几次」：换满 → 免费剩余 + 本周还能换的次数；
/// 填了换几次 → 免费剩余 + 换的次数（不超过本周额度）；都没填 → 原口径。
///
/// 只给**共享次数**的模式用（养心法 / 九宫塔一键通关 / 天树王支线）。
///
/// **兑换是在每日免费次数之外额外买次数**：`Dungeon.dailyCountMax`（九宫塔 3 次）
/// 只是免费额度，不能拿它当兑换后的总数 —— 否则「换满」跑完免费那几次就停，
/// 明明周额度 / 能量都还有（用户 2026-11-13 报的九宫塔 bug）。
int? _exchangeTargetLeft(
  DailyContext ctx,
  DungeonItem item, {
  required bool forRun,
  required bool full,
  required int times,
}) {
  final cap = dungeonItemSharedCap(ctx, item);
  final free = forRun ? dungeonItemSharedRemain(ctx, item) : cap;
  final row = timeEnergyRowForMids(ctx.tables, dungeonItemLevelIds(ctx, item));
  final weeklyLeft = timeEnergyWeeklyLeft(ctx, row);
  // 缺存档镜像时按「整周还没用」估，执行层仍会按实时周额度 / 能量拦下。
  final buyable = row == null ? 0 : (weeklyLeft ?? row.weeklyMax);
  if (full) {
    if (free == null) return null;
    return free + buyable;
  }
  if (times > 0) {
    if (free == null) return null;
    final want = free + times;
    final most = free + buyable;
    return want > most ? most : want;
  }
  return free;
}

/// 九宫塔「一键通关」的选关（用户 2026-11-03 八轮；2026-11-10 加「通关到」）。
///
/// 九宫塔各层的解锁看 `Dungeon.prevId`：`100021.prevId='100014;9'`
/// （九宫一层房间 + 普通主线「玉英宫」）、`100031.prevId='100021;15'`；
/// 客户端 `NineTower1View.checkPrevId`（:273-331）逐条判断。
///
/// 口径：
/// * 表内顺序找「还没通、现在能进」的下一关，逐个各 1 次；
/// * 可选「通关到哪一关」（[stopAt]，含）：推进到这一关就停，不再往后解锁；
///   所选关已通 = 不再推进，剩余次数重复打这一关（用户 2026-11-10 拍板）；
/// * **本项自己的关不算门槛** —— 包括本项各关的流程关 / 随机房间
///   （`100014` 是 `100011` 的结算层，不在 `DungeonHelper` 名单里，
///   光靠 `clearAllGate` 只忽略入口关会把它误判成「表外前置」）；
/// * 表外前置（普通主线、等级、进入道具、法宝等级）照样算门槛；
/// * 被表外条件卡住 / 关不够 / 到终点 → 回头重复打「当前能打的最后一关」到次数用完；
/// * 第一关就进不去 → 不给 target，note 写清哪一关、什么原因。
///
/// 次数：真跑用 [dungeonItemSharedRemain]（今日剩余），配置校验用
/// [dungeonItemSharedCap]（每日上限）；九宫塔四组共享同一份名单（3 次/天）。
DungeonTargetPlan _unlockNextTargets(
  DailyContext ctx,
  DungeonItem item, {
  int? stopAt,
  required bool forRun,
  required bool checkGate,
  bool exchangeFull = false,
  int exchangeTimes = 0,
}) {
  final rows = dungeonItemLevels(ctx, item, clearAllGate: true);
  if (rows.isEmpty) {
    return const DungeonTargetPlan(
      <DungeonTarget>[],
      '配置表里没有这个玩法的关卡',
    );
  }
  // 换满 → 免费剩余 + 本周还能换的次数；填了换几次 → 免费剩余 + 换几次；都没填 → 原来的口径。
  final left = _exchangeTargetLeft(
    ctx,
    item,
    forRun: forRun,
    full: exchangeFull,
    times: exchangeTimes,
  );
  if (left == null) {
    return const DungeonTargetPlan(
      <DungeonTarget>[],
      '判不了九宫玄塔的次数上限（配置表缺 DungeonHelper / Dungeon 行）',
    );
  }
  if (left <= 0) {
    return DungeonTargetPlan(
      const <DungeonTarget>[],
      forRun ? '今天已经没次数了' : '每天的次数上限是 0',
    );
  }

  // 本项自己会跑到的关卡（入口关 + 流程关 + 随机房间池）—— 这些前置
  // 本次就会顺次打通，不能拿任务开始那一刻的存档去判「没解锁」。
  final ownIds = checkGate ? _ownRunLevelIds(ctx, item) : const <int>{};
  final chain = <int>[];
  int? lastPlayable;
  String? stoppedAt;
  for (final r in rows) {
    // 精英层只通过普通层的「精英」开关进入，一键通关不自动推进它。
    if (r.isEliteNineTower) continue;
    if (r.passed) {
      lastPlayable = r.id;
      if (stopAt != null && r.id == stopAt) break;
      continue;
    }
    var gate = '';
    if (checkGate) {
      final row = _dungeonRowById(ctx, r.id);
      // 行取不到就退回关卡行自带的门槛；能取到则用「忽略本项自己流程关」再判一次。
      gate = row == null
          ? r.gateReason
          : dungeonLevelGateReason(ctx, row, ignorePrev: ownIds);
    }
    if (gate.isNotEmpty) {
      stoppedAt = '${dungeonItemLevelLabel(item, r)}$gate';
      break;
    }
    chain.add(r.id);
    lastPlayable = r.id;
    if (stopAt != null && r.id == stopAt) break;
    if (chain.length >= left) break;
  }

  // 第一关就进不去（前面没有任何可打的关）：不给 target，说清哪一关、什么原因。
  if (chain.isEmpty && lastPlayable == null) {
    return DungeonTargetPlan(
      const <DungeonTarget>[],
      stoppedAt == null ? '没有可以解锁的下一关' : '第一关就进不去：$stoppedAt',
      stoppedAt,
    );
  }

  final targets = <DungeonTarget>[
    for (final mid in chain) DungeonTarget(mid: mid, times: 1),
  ];
  // 关不够（全部通关 / 下一关被卡住）→ 重复最后一关，把剩余次数用完。
  final repeat = lastPlayable!;
  while (targets.length < left) {
    targets.add(DungeonTarget(mid: repeat, times: 1));
  }
  return DungeonTargetPlan(targets, null, stoppedAt);
}

/// 本项自己会跑到的关卡 id：入口关 + 该关流程的必经 / 支线 / 随机房间池。
///
/// 九宫塔 `Dungeon.prevId` 会指向上一层的**结算层**（`100021.prevId='100014;9'`，
/// `100014` 是 `100011` 的 `DungeonRoute.main`），而 `DungeonHelper` 名单里只有入口关
/// （`100011..100091`）—— 所以「本项自己的关」要把流程关也算进来。
Set<int> _ownRunLevelIds(DailyContext ctx, DungeonItem item) {
  final out = <int>{};
  for (final id in dungeonItemLevelIds(ctx, item)) {
    out.add(id);
    final route = dungeonRouteOf(ctx.tables, id);
    out
      ..addAll(route.main)
      ..addAll(route.extra)
      ..addAll(route.roomPool);
  }
  return out;
}

/// `Dungeon` 表里 `id == mid` 的那一行（表可能是 Map 或 List）；没有 → null。
Map<Object?, Object?>? _dungeonRowById(DailyContext ctx, int mid) {
  final table = ctx.tables?.call('Dungeon');
  final src = switch (table) {
    Map() => table.values,
    List() => table,
    _ => const <Object?>[],
  };
  for (final v in src) {
    if (v is! Map) continue;
    final row = v.cast<Object?, Object?>();
    if (asInt(row['id']) == mid) return row;
  }
  return null;
}

/// 关卡在提示里的叫法：精英 / 噩梦**同名于主线**（同一个大地图同一关），
/// 不带档位前缀就分不清「邀月廊（主线）」和「邀月廊（精英）」
/// （用户 2026-11-03 七轮：提示里必须说清是哪一档）。
String dungeonItemLevelLabel(DungeonItem item, DungeonItemLevel r) =>
    switch (item.flavor) {
      DungeonItemFlavor.elite => '精英「${r.name}」',
      DungeonItemFlavor.nightmare => '噩梦「${r.name}」',
      _ => '「${r.name}」',
    };

/// 校验一份配置（点「确定 / 加入 / 运行」时用）；返回非空 = 不允许提交。
///
/// 两种口径（用户 2026-11-03）：
/// * **加入方案**（[forRun] = false）→ 总和按**每日免费上限**算；
/// * **本次运行**（[forRun] = true）→ 总和按**今日剩余**算。
///
/// 主线不设总和限制、每关上限 999999；精英按每关每日上限（2）单独限。
///
/// 一键通关 / 补强化石走 [dungeonItemTargets] 选关；**配置 / 加入方案时不按硬门槛拦**
/// （`checkGate: forRun`，用户 2026-11-04）—— 排方案时前面步骤可能先把地图打通，
/// 能不能进等真跑到那一关再判。
String? validateDungeonItemCfg(
  DailyContext ctx,
  DungeonItem item,
  DungeonItemCfg cfg, {
  required bool forRun,
}) {
  cfg = migrateNineTowerCfg(ctx, item, cfg);
  // 一键通关**保存时不校验**（用户 2026-11-11）：全是已通关 / 这会儿没解锁
  // 都允许先存进方案，真跑到那一步再按当时存档判。
  if (cfg.mode == DungeonItemMode.clearAll) return null;
  if (cfg.mode != DungeonItemMode.custom) {
    if (cfg.mode == DungeonItemMode.ornament) {
      final rows = dungeonItemLevels(ctx, item);
      final byId = <int, DungeonItemLevel>{for (final r in rows) r.id: r};
      final picked = cfg.levels.entries
          .where((e) => e.value.selected)
          .toList(growable: false);
      if (picked.length > 1) return '刷饰品只允许在一个图上设置次数';
      for (final e in picked) {
        final r = byId[e.key];
        if (r == null || !r.hasExtra) return '刷饰品只能选有隐藏图的关卡';
      }
    }
    final plan = dungeonItemTargets(
      ctx,
      item,
      cfg,
      forRun: forRun,
      checkGate: forRun,
    );
    return plan.isEmpty ? plan.note : null;
  }
  final rows = dungeonItemLevels(ctx, item);
  if (rows.isEmpty) return '配置表里没有这个玩法的关卡';
  final byId = <int, DungeonItemLevel>{for (final r in rows) r.id: r};
  // 配了时光能量兑换 → 选关 / 次数都由兑换口径算（免费 + 换几次 / 换满），
  // 直接走一遍计划，空计划的原因就是校验提示（用户 2026-11-11）。
  final exchange = cfg.exchangeActive &&
      dungeonItemModeAllowsExchange(item, cfg.mode);
  if (exchange) {
    final plan = dungeonItemTargets(
      ctx,
      item,
      cfg,
      forRun: forRun,
      checkGate: forRun,
    );
    return plan.isEmpty ? plan.note : null;
  }
  final capRun = !forRun;

  var sum = 0;
  for (final e in cfg.levels.entries) {
    final r = byId[e.key];
    if (r == null) continue;
    final times = e.value.times;
    if (times <= 0) continue;
    sum += times;
    // 「精英」开关打开时，按实际要打的精英层算上限。
    final target = e.value.elite && r.eliteId != null
        ? byId[r.eliteId!] ?? r
        : r;
    // `dungeonItemLevelCap` 的 `forRun` 是「按今日剩余」；开了兑换就像排方案一样
    // 按每日上限，否则今天刷完后会被剩余 0 拦死。
    final cap = dungeonItemLevelCap(
      item,
      target,
      forRun: forRun && !exchange,
    );
    if (times > cap) {
      return capRun
          ? '「${target.name}」每天最多 $cap 次，填了 $times 次'
          : '「${target.name}」今日只剩 $cap 次，填了 $times 次';
    }
  }
  if (sum <= 0) return '自定义模式还没给任何一关填次数（至少填 1 关）';

  // 主线：不设总和限制（用户 2026-11-03：主线不烧次数、可以随便刷）。
  if (item.freeTimes) return null;

  // 整组共享（噩梦 / 十殿 / 神兽森林 / 九宫塔族 / 天树王 / 万象古树）：
  // 总和按**组剩余 / 组上限**算，而不是逐关累加。
  //
  // 加入 / 编辑方案（[forRun] = false）只看**每日上限**：今天这组刷完了也照样能排
  // 方案，能不能真跑由执行时再判（用户 2026-11-07：「加入按钮不该有任何限制，
  // 只在运行中判断」）。上限判不出来（宝箱池）→ 落到下面的逐关上限校验。
  final shared = capRun
      ? dungeonItemSharedCap(ctx, item)
      : dungeonItemSharedRemain(ctx, item);
  if (shared != null) {
    if (sum > shared) {
      return capRun
          ? '这组每天限 $shared 次，填了 $sum 次'
          : '这组今天只剩 $shared 次，填了 $sum 次';
    }
    return null;
  }
  var total = 0;
  for (final r in rows) {
    total += dungeonItemLevelCap(
      item,
      r,
      forRun: forRun && !exchange,
    );
  }
  if (total > 0 && sum > total) {
    return capRun ? '每天限 $total 次，填了 $sum 次' : '今天只剩 $total 次，填了 $sum 次';
  }
  return null;
}

/// 表格里这一关**能填的最大值**（输入框上限）。
///
/// * **本次运行**（[forRun] = true）→ 不超过整组今日剩余（填多了本来也跑不动）；
/// * **加入 / 编辑方案**（[forRun] = false）→ 只按每日上限，**不看今日剩余**。
///   否则今天打完之后上限变成 0，输入框 `clamp(0, 0)` 会把人锁死在 0 上
///   —— 用户 2026-11-07 报的「已完成的推图任务加入时次数一直是 0」。
///   能不能真跑由执行时判，排方案不该被今天的状态限制。
int dungeonItemLevelInputMax(
  DailyContext ctx,
  DungeonItem item,
  DungeonItemCfg cfg,
  DungeonItemLevel level, {
  required bool forRun,
}) {
  final base = dungeonItemLevelMaxTimes(item, level);
  // 开了兑换 → 输入上限按每日上限（免费 + 兑换），否则今天刷完了框会被锁成 0。
  final capRun = !forRun ||
      (cfg.exchangeActive && dungeonItemModeAllowsExchange(item, cfg.mode));
  final shared = capRun
      ? dungeonItemSharedCap(ctx, item)
      : dungeonItemSharedRemain(ctx, item);
  if (shared == null) return base;
  // 共享组：单关也不能超过整组上限（否则输入框能填出必然超限的数）。
  return shared < base ? shared : base;
}

/// 方案步骤那一行的摘要 chip（**只看配置**，不读存档）。
String dungeonItemSummary(DungeonItem item, Map<String, Object?> params) {
  final cfg = DungeonItemCfg.fromParams(params);
  switch (cfg.mode) {
    case DungeonItemMode.clearAll:
      return '一键通关';
    case DungeonItemMode.needStone:
      return '补强化石';
    case DungeonItemMode.unlockNext:
      return '一键通关';
    case DungeonItemMode.heartMethod:
      return '养心法';
    case DungeonItemMode.branchQuest:
      return '支线任务';
    case DungeonItemMode.ornament:
      final picked = cfg.levels.values.where((c) => c.selected).toList();
      if (picked.isEmpty) return '未配置关卡';
      return '刷饰品 $picked.first.times 次';
    case DungeonItemMode.custom:
      if (cfg.exchangeActive) {
        if (cfg.exchangeMid == null) return '未选兑换关卡';
        return cfg.exchangeFull ? '换满' : '免费后换 ${cfg.exchangeTimes} 次';
      }
      var count = 0;
      var sum = 0;
      for (final c in cfg.levels.values) {
        if (!c.selected) continue;
        count++;
        sum += c.times;
      }
      if (count == 0) return '未配置关卡';
      final sweep = cfg.levels.values.where((c) => c.sweep).length;
      final hidden = cfg.levels.values.where((c) => c.hidden).length;
      return <String>[
        '$count 关 · $sum 次',
        if (sweep > 0) '扫荡 $sweep 关',
        if (hidden > 0) '隐藏关 $hidden 关',
      ].join(' · ');
  }
}
