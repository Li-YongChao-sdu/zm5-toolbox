/// **养成族任务（一步一条，2026-11-07 二次拆分）的四态规则**。
///
/// **总口径（用户 2026-11-07 拍板）：四态只读存档，不读任务配置。**
/// 四态本来就是「还没配置任务」时看到的显示 —— 配置根本不存在，从何读起？
/// 规则的入参里没有任务参数（架构守卫：`arch_test` 禁止 `service/**` 出现
/// `stepParams`），配置只决定 run 做什么，run 的日志是配置的回执。
///
/// 每条任务一条规则，按**默认口径**（任务自带的判定范围，非用户配置）判存档：
/// 装备 → 在穿装备；法宝 / 翅膀 → 未满阶系列 / 当前翅膀；丹药 → 全部。
/// **炼丹炉合成没有四态规则**（2026-11-11 用户拍板：永远是「可执行」，
/// 材料够不够看编辑器里的每行标签）。`arch_test` 守着：配置怎么改，四态不变。
library;

import '../../../domain/advance_batch.dart'
    show AdvanceCandidate, BatchCandidate, planAdvanceBatch, planBatch;
import '../../../domain/bag.dart' show bagEntriesOfBucket;
import '../../../domain/equ_reset.dart';
import '../../../domain/equipment.dart';
import '../../../domain/exchange_index.dart' show PropExchangeIndex;
import '../../../domain/feather.dart'
    show nextGlobalFeatherInlayStep, ownedFeathersOf;
import '../../../domain/magic_weapon_ops.dart';
import '../../../domain/mechanics/medical_catalog.dart';
import '../../../domain/mechanics/power.dart' show PowerCalculator;
import '../../../domain/spend_decl.dart';
import '../../../domain/spend_plan.dart';
import '../../../domain/wing.dart'
    show wingHoleOf, wingLevelOf, wingMaxLevelOf, wingNameOf, wingPreTaskBlock;
import '../../daily_task.dart';
import '../../equip_ops.dart' show betterBagEquipmentsOf;
import '../../grow/magic_weapon_grow.dart';
import '../../grow/wing_grow.dart';
import '../equip_detail.dart'
    show
        equipAdvanceDetailOf,
        equipStrengthenDetailOf,
        equipWashDetailOf,
        pillUseDetailOf;
import '../gate.dart';
import 'memo_rule.dart';

// ---------------------------------------------------------------------------
// 装备（在穿装备 = 默认口径）
// ---------------------------------------------------------------------------

/// 装备穿戴：背包里有没有比在穿**战力更高**的同部位候选。
///
/// 这条任务之前**没挂任何规则**，「可穿戴」是无条件静态文案，执行时才发现
/// 已是最强（2026-11-07 用户报）。现在与 run 用同一个判定函数
/// （`betterBagEquipmentsOf`，只读存档）。
///
/// **槽空不是「不可执行」**（用户 2026-11-09）：穿戴的本意是「没穿就穿上，
/// 穿了才比战力」，所以别的三条养成任务不认背包，只有这条认。
class EquipWearRule extends ExecutabilityRule {
  @override
  bool get usesGate => true;

  @override
  GateOutcome? gate(DailyContext ctx, DailyTaskInfo task) {
    final info = ctx.rawInfo;
    if (info is! Map) return GateOutcome.unknown('未进档，读不到装备');
    final tables = ctx.tables;
    if (tables == null) return GateOutcome.unknown('配置表未加载');
    if (tables('Equipment') == null) {
      return GateOutcome.unknown('装备配置表未加载');
    }
    if (info['bag'] is! Map) return GateOutcome.unknown('背包读不到');
    final worn = wornEquipmentsOf(info, tables, role: 1);
    final n = betterBagEquipmentsOf(info, tables, role: 1).length;
    if (n > 0) {
      // 一件都没穿时说「可穿」，身上有装备时才说「可换」。
      return GateOutcome.pass(suffix: worn.isEmpty ? '$n 件可穿' : '$n 件可换');
    }
    if (worn.isEmpty) {
      // 身上空、背包里也没有能穿的 —— 这才是真的没得做。
      return GateOutcome.block('背包里没有可穿装备');
    }
    return GateOutcome.done(suffix: '已是最强');
  }
}

/// 装备强化：没穿戴 → 不可执行；有下一级配方且**强化石 + 灵魂真够**的件数
/// 就是「N 件可强化」；一件都不够 → 不可执行「强化材料不足」。
///
/// 之前只判「有没有下一级配方」不判材料，材料不足时仍亮绿灯
/// （2026-11-07 用户报）。材料检查与 run 的 `planFor` 同源（`planSpend`）。
class EquipStrengthenRule extends ExecutabilityRule {
  @override
  bool get usesGate => true;

  @override
  GateOutcome? gate(DailyContext ctx, DailyTaskInfo task) {
    // ⓘ 详情只读存档 + 配置表；无数据由 withOptionalDetail 决定不挂按钮。
    final detail = equipStrengthenDetailOf(ctx, task);
    final info = ctx.rawInfo;
    if (info is! Map) {
      return GateOutcome.unknown('未进档，读不到装备').withOptionalDetail(detail);
    }
    final tables = ctx.tables;
    if (tables == null) {
      return GateOutcome.unknown('配置表未加载').withOptionalDetail(detail);
    }
    // **只认身上真正在穿的**（用户 2026-11-09）：不再拿背包里最强的"假装穿上"，
    // 也不再在槽空时自动先穿 —— 想换上身请先跑「装备穿戴」。
    final worn = wornEquipmentsOf(info, tables, role: 1);
    if (worn.isEmpty) {
      return GateOutcome.block('没有在穿装备').withOptionalDetail(detail);
    }

    var hasRecipe = false;
    var affordable = 0;
    var anyUnknown = false;
    SpendPlan? firstFailure;
    for (final equip in worn) {
      final recipe = refineRecipeOf(tables, equip);
      if (recipe == null) continue;
      hasRecipe = true;
      final plan = planSpend(
        ctx.stock,
        SpendRequest(
          items: <ItemNeed>[
            (alternatives: recipe.stoneAlternatives, count: recipe.stoneCount),
          ],
          coins: <String, int>{'spirit': recipe.spiritCost},
          scope: task.spendScope,
        ),
        nameOf: ctx.materialLabel,
        shortLabel: '强化材料不足',
      );
      if (plan.isUnknown) {
        anyUnknown = true;
        continue;
      }
      if (plan.affordable) {
        affordable++;
      } else {
        firstFailure ??= plan;
      }
    }

    if (affordable > 0) {
      return GateOutcome.pass(suffix: '$affordable 件可强化')
          .withOptionalDetail(detail);
    }
    if (!hasRecipe) return GateOutcome.done().withOptionalDetail(detail);
    if (anyUnknown) {
      return GateOutcome.unknown('强化材料读不到').withOptionalDetail(detail);
    }
    return GateOutcome.block('强化材料不足').withOptionalDetail(
      detail ??
          (firstFailure == null
              ? null
              : shortageDetailOf(firstFailure, nameOf: ctx.materialLabel)),
    );
  }
}

/// 装备进阶：没穿戴 → 不可执行；全部满阶 → 已完成。
///
/// **四态与 run 共用同一份整单预演**（2026-11-08）：`planAdvanceBatch` 在一份
/// 虚拟库存上按序模拟「兑换 → 复核 → 扣料」，所以「N 件可进阶 · M 件可高换低」
/// 里的 N/M 就是真跑能动的最大件数 —— 不再出现「芯片说 3 件、实际只够 1 件」。
///
/// 四态不读任务配置（A31），这里按「高换低开关打开」的默认口径预演：
/// 开关关着时 run 只做直接材料够的那几件，日志会把原因说清楚。
class EquipAdvanceRule extends ExecutabilityRule {
  @override
  bool get usesGate => true;

  @override
  GateOutcome? gate(DailyContext ctx, DailyTaskInfo task) {
    final detail = equipAdvanceDetailOf(ctx, task);
    final info = ctx.rawInfo;
    if (info is! Map) {
      return GateOutcome.unknown('未进档，读不到装备').withOptionalDetail(detail);
    }
    final tables = ctx.tables;
    if (tables == null) {
      return GateOutcome.unknown('配置表未加载').withOptionalDetail(detail);
    }
    // **只认身上真正在穿的**（用户 2026-11-09）：口径同上（强化）。
    final worn = wornEquipmentsOf(info, tables, role: 1);
    if (worn.isEmpty) {
      return GateOutcome.block('没有在穿装备').withOptionalDetail(detail);
    }

    final candidates = <AdvanceCandidate>[];
    for (final equip in worn) {
      final recipe = advanceRecipeOf(tables, equip.id);
      if (recipe == null) continue;
      candidates.add((
        key: equip.entityId,
        label: equip.name,
        needs: recipe.needs,
      ));
    }
    if (candidates.isEmpty) {
      return GateOutcome.done().withOptionalDetail(detail);
    }

    final batch = planAdvanceBatch(
      candidates: candidates,
      stock: ctx.stock,
      index: PropExchangeIndex.fromTables(tables),
      scope: task.spendScope,
      exchangeDown: true,
    );
    if (batch.ready > 0) {
      return GateOutcome.pass(
        suffix: <String>[
          if (batch.direct > 0) '${batch.direct} 件可进阶',
          if (batch.byExchange > 0) '${batch.byExchange} 件可高换低',
        ].join(' · '),
      ).withOptionalDetail(detail);
    }
    if (batch.unknown) {
      return GateOutcome.unknown('进阶材料读不到').withOptionalDetail(detail);
    }
    final failure = batch.firstFailure;
    return GateOutcome.block('进阶材料不足').withOptionalDetail(
      detail ??
          (failure == null
              ? null
              : shortageDetailOf(failure, nameOf: ctx.materialLabel)),
    );
  }
}

/// 装备洗练：没穿戴 / 没有可洗装备 → 不可执行。
///
/// **四态与 run 共用同一份整单预演**（2026-11-08）：以前每件装备各自
/// `planExchange`，同一批高阶材料被多件重复计入，芯片写「4 件可高换低」实际
/// 只够 1 件。现在与进阶、与 `_wash` 都调 [planBatch]，一份虚拟库存按序
/// 「兑换 → 复核 → 扣料」，清单外的件一笔兑换都不发（TASK-FACES §12）。
/// 两段后缀：直接材料够 N 件 =「N 件可洗」；高换低补齐 M 件 =「M 件可高换低」。
class EquipWashRule extends ExecutabilityRule {
  @override
  bool get usesGate => true;

  @override
  GateOutcome? gate(DailyContext ctx, DailyTaskInfo task) {
    final detail = equipWashDetailOf(ctx, task);
    final info = ctx.rawInfo;
    if (info is! Map) {
      return GateOutcome.unknown('未进档，读不到装备').withOptionalDetail(detail);
    }
    final tables = ctx.tables;
    if (tables == null) {
      return GateOutcome.unknown('配置表未加载').withOptionalDetail(detail);
    }
    // **只认身上真正在穿的**（用户 2026-11-09）：洗练与强化 / 进阶同一口径。
    final worn = wornEquipmentsOf(info, tables, role: 1);
    if (worn.isEmpty) {
      return GateOutcome.block('没有在穿装备').withOptionalDetail(detail);
    }

    final resetTable = tables('EquReset');
    final washable = worn
        .where((equip) => equResetWashable(resetTable, equip.id))
        .toList();
    if (washable.isEmpty) {
      return GateOutcome.block('没有可洗练装备').withOptionalDetail(detail);
    }

    final candidates = <BatchCandidate>[
      for (final equip in washable)
        (
          key: equip.entityId,
          label: equip.name,
          needs: <ItemNeed>[
            for (final n in equResetNeedsOf(resetTable, equip.id))
              (alternatives: <String>[n.id], count: n.count),
          ],
        ),
    ];
    final batch = planBatch(
      candidates: candidates,
      stock: ctx.stock,
      index: PropExchangeIndex.fromTables(tables),
      scope: task.spendScope,
      exchangeDown: true,
    );
    if (batch.ready > 0) {
      return GateOutcome.pass(
        suffix: <String>[
          if (batch.direct > 0) '${batch.direct} 件可洗',
          if (batch.byExchange > 0) '${batch.byExchange} 件可高换低',
        ].join(' · '),
      ).withOptionalDetail(detail);
    }
    if (batch.unknown) {
      return GateOutcome.unknown('洗练材料读不到').withOptionalDetail(detail);
    }
    final failure = batch.firstFailure;
    return GateOutcome.block('洗练材料不足').withOptionalDetail(
      detail ??
          (failure == null
              ? null
              : shortageDetailOf(failure, nameOf: ctx.materialLabel)),
    );
  }
}

// ---------------------------------------------------------------------------
// 法宝（未满阶系列 = 默认口径；insufficient 按 actionLabel 归属到对应步骤）
// ---------------------------------------------------------------------------

/// 法宝单步规则的共用状态机：对某组步骤，存档现在答「可执行 / 已完成 / 不可执行」。
///
/// [kinds] = 这次判哪些步骤（单步规则传一个，升级+进阶合并任务传两个）。
/// [withExchange] = 这个步骤的 run 支持「高换低」开关（目前只有合成）：
/// 直接材料不够的系列里，**高换低预演能补齐**的单独算一段
/// 「M 个可高换低」（预演与 run 的 `_affordPlan` 同源，只读存档 + 配置表）。
/// [prereqOf] = 出现这些前置状态时不可执行；[doneLabel] = 这组步骤没得做时的完成语。
RuleStatus _magicStepStatus(
  DailyContext ctx,
  Set<MagicWeaponSeriesKind> kinds, {
  bool withExchange = false,
  Map<MagicWeaponSeriesKind, String> prereqOf = const {},
  String? doneLabel,
}) {
  final tables = ctx.tables;
  if (tables?.call('Magicweapon') == null ||
      tables?.call('MagicweaponLev') == null ||
      tables?.call('MagicweaponAdvance') == null) {
    return (known: false, completed: false, blocked: null, inline: null);
  }
  final all = magicGrowSeriesStates(ctx);
  if (all.isEmpty) {
    return (known: true, completed: true, blocked: null, inline: '没有法宝');
  }
  final target = all
      .where((s) => s.kind != MagicWeaponSeriesKind.maxed)
      .toList(growable: false);
  if (target.isEmpty) {
    return (known: true, completed: true, blocked: null, inline: doneLabel);
  }

  // `insufficient`（有配方但材料不够）按 actionLabel 归属到所属步骤 ——
  // 它说明「哪一步被材料卡住」，而不是这一步本身的状态。
  final effective = <(MagicWeaponSeriesState, MagicWeaponSeriesKind)>[
    for (final s in target)
      (
        s,
        s.kind == MagicWeaponSeriesKind.insufficient ? _kindOfLabel(s) : s.kind,
      ),
  ];

  final n = effective
      .where(
        (e) =>
            kinds.contains(e.$2) &&
            e.$1.kind != MagicWeaponSeriesKind.insufficient,
      )
      .length;
  // 高换低段：直接不够的系列里，开高换低就能操作的算「可高换低」。
  var byExchange = 0;
  if (withExchange) {
    final index = magicGrowExchangeIndex(ctx);
    if (index != null) {
      final allEx = magicGrowSeriesStates(
        ctx,
        exchangeDown: true,
        exchangeIndex: index,
      );
      final exBySeries = <int, MagicWeaponSeriesState>{
        for (final s in allEx) s.series: s,
      };
      for (final (s, effKind) in effective) {
        if (!kinds.contains(effKind) ||
            s.kind != MagicWeaponSeriesKind.insufficient) {
          continue;
        }
        final ex = exBySeries[s.series];
        if (ex != null && kinds.contains(ex.kind) && ex.operable) byExchange++;
      }
    }
  }
  if (n > 0 || byExchange > 0) {
    return (
      known: true,
      completed: false,
      blocked: null,
      inline: <String>[
        if (n > 0) '$n 个可${_verbOf(kinds)}',
        if (byExchange > 0) '$byExchange 个可高换低',
      ].join(' · '),
    );
  }
  // 这组步骤被材料卡住 → 不可执行「材料不足」。
  if (effective.any(
    (e) =>
        e.$1.kind == MagicWeaponSeriesKind.insufficient && kinds.contains(e.$2),
  )) {
    return (known: true, completed: false, blocked: '材料不足', inline: null);
  }
  // 没有这组步骤的状态：要么别步的前置没好（不可执行），要么没得做（已完成）。
  for (final (_, effKind) in effective) {
    final why = prereqOf[effKind];
    if (why != null) {
      return (known: true, completed: false, blocked: why, inline: null);
    }
  }
  return (known: true, completed: true, blocked: null, inline: doneLabel);
}

String _verbOf(Set<MagicWeaponSeriesKind> kinds) {
  if (kinds.length == 1) {
    return switch (kinds.first) {
      MagicWeaponSeriesKind.locked => '合成',
      MagicWeaponSeriesKind.wearReady => '穿戴',
      MagicWeaponSeriesKind.leveling => '升级',
      MagicWeaponSeriesKind.advanceReady => '进阶',
      _ => '操作',
    };
  }
  // 升级 + 进阶合并任务（magic_levelup）。
  return '升级/进阶';
}

/// `insufficient` 状态的下一步归属（`actionLabel` = 官方步骤名）。
MagicWeaponSeriesKind _kindOfLabel(MagicWeaponSeriesState s) =>
    switch (s.actionLabel) {
      '合成' => MagicWeaponSeriesKind.locked,
      '穿戴' => MagicWeaponSeriesKind.wearReady,
      '升级' => MagicWeaponSeriesKind.leveling,
      '进阶' => MagicWeaponSeriesKind.advanceReady,
      _ => MagicWeaponSeriesKind.maxed,
    };

class MagicComposeRule extends MemoStatusRule {
  @override
  RuleStatus statusOf(DailyContext ctx, DailyTaskInfo task) =>
      // 合成的 run 带「高换低」开关 → 四态也算「可高换低」段（2026-11-07 拍板）。
      _magicStepStatus(ctx, const <MagicWeaponSeriesKind>{
        MagicWeaponSeriesKind.locked,
      }, withExchange: true);
}

class MagicWearRule extends MemoStatusRule {
  @override
  RuleStatus statusOf(DailyContext ctx, DailyTaskInfo task) {
    if (ctx.tables?.call('Magicweapon') == null) {
      return (known: false, completed: false, blocked: null, inline: null);
    }
    final owned = magicGrowSeriesStates(ctx).where((s) => s.owned).toList();
    if (owned.isEmpty) {
      return (known: true, completed: false, blocked: '没有法宝', inline: null);
    }
    final worn = wornAmuletOfInfo(ctx.rawInfo)['entityId'];
    final count = owned.where((s) => s.entityId != worn).length;
    return (
      known: true,
      completed: count == 0,
      blocked: null,
      inline: count == 0 ? '已穿戴' : '$count 个可穿戴',
    );
  }
}

/// 法宝升级进阶（2026-11-07 合并）：升级或进阶任一能做的都算可执行。
class MagicLevelupRule extends MemoStatusRule {
  @override
  RuleStatus statusOf(DailyContext ctx, DailyTaskInfo task) => _magicStepStatus(
    ctx,
    const <MagicWeaponSeriesKind>{
      MagicWeaponSeriesKind.leveling,
      MagicWeaponSeriesKind.advanceReady,
    },
    prereqOf: const <MagicWeaponSeriesKind, String>{
      MagicWeaponSeriesKind.locked: '法宝还没合成',
      MagicWeaponSeriesKind.wearReady: '法宝还没穿戴',
    },
    doneLabel: '都已升满',
  );
}

/// 法宝符魂：只服务**当前穿戴的法宝**（用户 2026-11-10，不再选法宝）。
/// 没穿法宝 → 「法宝还没穿戴」；连法宝都没有 → 不可执行。
class MagicRuneRule extends MemoStatusRule {
  @override
  RuleStatus statusOf(DailyContext ctx, DailyTaskInfo task) {
    if (ctx.tables?.call('Magicweapon') == null) {
      return (known: false, completed: false, blocked: null, inline: null);
    }
    final info = ctx.rawInfo;
    if (info is! Map) {
      return (known: false, completed: false, blocked: null, inline: null);
    }
    if (wornAmuletOfInfo(info).isNotEmpty) {
      return (known: true, completed: false, blocked: null, inline: '可镶嵌');
    }
    final bag = info['bag'];
    final bucket = bag is Map ? bag['magicWeapon'] : null;
    final hasBag = bucket is Map && bucket.isNotEmpty;
    return (
      known: true,
      completed: false,
      blocked: hasBag ? '法宝还没穿戴' : '没有法宝',
      inline: null,
    );
  }
}

// ---------------------------------------------------------------------------
// 翅膀（当前翅膀 / 顺序解锁 = 默认口径）
// ---------------------------------------------------------------------------

/// 翅膀解锁：按 `WingId` 表顺序，还有没拥有的 → 可解锁；都拥有 → 已完成。
///
/// **材料也要判**（2026-11-08）：以前只数"还有几只没解锁"，材料在仓库
/// （或根本不够）照样亮绿灯，点了才发现服务端回「道具数量不足」。
/// 材料来自消耗声明表（`spend.json` 的 `scene.wingHandler.upgrade`），
/// 与 run 的取料**同源同口径**（`planSpend`）。
///
/// **判「任意一只解锁得了」，不是「第一只解锁得了」**（2026-11-08 修）：
/// 四态不读方案配置（A31），规则看不到用户选的是哪只；按 `locked.first` 一只
/// 算，就会拿「金鹏之翼」的激活道具去否决「燕之翼」的步骤 —— 用户明明仓库里有
/// 燕之翼，芯片却写「激活材料不足」。芯片要回答的是「这个任务现在有没有得做」，
/// 所以**有一只够就算可执行**；一只都不够才拦，并把拦的是哪只写进理由。
class WingUnlockRule extends ExecutabilityRule {
  @override
  bool get usesGate => true;

  @override
  GateOutcome? gate(DailyContext ctx, DailyTaskInfo task) {
    final tables = ctx.tables;
    // 表没进档 = 判不了（不许 `null` 交差：`usesGate` 的规则必须表态）。
    if (tables == null || tables('Wing') == null) {
      return GateOutcome.unknown('翅膀配置未就绪');
    }
    final info = ctx.rawInfo;
    final locked = wingGrowOptions(ctx)
        .where((o) => !wingOwnedOf(info, o.id))
        .toList(growable: false);
    if (locked.isEmpty) return const GateOutcome(Verdict.done);
    // 只有「消耗声明没加载」时才会用到这句：没有材料口径，就只能报"还剩几只"。
    final suffix = '${locked.length} 只未解锁';

    final rule = activeSpendCatalog.ruleOf(kWingGrowUpgradeRoute);
    if (rule == null) return GateOutcome.pass(suffix: suffix);

    // 逐只试：任意一只「材料够」就算这个任务有得做。
    // 同时记下**哪些够** —— 芯片写「燕之翼 可解锁」，而不是「12 只可解锁」
    // （用户 2026-11-08：那 12 只是"还没解锁的只数"，和这一步能干什么无关）。
    final ready = <String>[]; // 材料齐了的（按表序）
    String? shortName; // 第一只确实不够的（理由里指名，便于用户对账）
    String? preName; // 第一只前置任务没完成的
    var anyUnknown = false;
    for (final target in locked) {
      // 前置任务（Wing 表 _1 行 taskId）没完成 → 这只连解锁请求都不该发。
      final preBlock = wingPreTaskBlock(
        wingTable: tables('Wing'),
        taskTypeTable: tables('TaskType'),
        questMap: ctx.questMap.cast<int, Object?>(),
        wingId: target.id,
        level: 0,
      );
      if (preBlock != null) {
        preName ??= '${target.label}（$preBlock）';
        continue;
      }
      final res = resolveSpendRule(
        rule: rule,
        tables: tables,
        args: <String, Object?>{
          'cfg': <String, Object?>{
            'series': int.tryParse(target.id) ?? target.id,
          },
        },
        itemVars: <String, Object?>{
          'level': wingLevelOf(info, target.id),
          'name': wingNameOf(tables('Wing'), target.id),
        },
        info: info,
      );
      // 这一只的消耗行读不出来（新翅膀还没进消耗声明 / id 换算有歧义）→
      // 跳过它，不影响别的翅膀被判成"够"。
      if (res.reason != null) {
        anyUnknown = true;
        continue;
      }
      if (res.needs.isEmpty) {
        ready.add(target.label);
        continue;
      }

      final plan = planSpend(
        ctx.stock,
        SpendRequest(items: res.needs, scope: task.spendScope),
        nameOf: ctx.materialLabel,
        shortLabel: '激活材料不足',
      );
      if (plan.affordable) {
        ready.add(target.label);
        continue;
      }
      if (plan.isUnknown) {
        anyUnknown = true;
        continue;
      }
      shortName ??= target.label;
    }

    if (ready.isNotEmpty) {
      return GateOutcome.pass(suffix: _wingSuffixOf(ready, '可解锁'));
    }
    if (preName != null) {
      return GateOutcome.block(
        locked.length == 1 ? preName : '前置任务未完成（如 $preName）',
      );
    }
    if (shortName != null) {
      return GateOutcome.block(
        locked.length == 1 ? '激活材料不足（$shortName）' : '激活材料不足（如 $shortName）',
      );
    }
    if (anyUnknown) return GateOutcome.unknown('激活材料读不到');
    return GateOutcome.pass(suffix: suffix);
  }
}

/// 翅膀进阶：**逐只算下一级材料**，有一只够 → 可进阶；都不够 → 不可执行。
///
/// 2026-11-08 用户报的第三例：芯片写「可进阶」，跑起来第一句就是
/// `取料失败：材料不足：羽枝 需 40，现有 30`。老规则只数「有没有已拥有的翅膀」，
/// 完全不看材料 —— 那是把「有这个玩法」当成了「现在能干」。
///
/// 口径与 `wing_advance` 的 run **同源**：
/// * 材料 = `spend.json` 的 `scene.wingHandler.upgrade` 那一行
///   （`Wing` 表 `id_(当前等级+1)`），与 `_advance` 的 `_nextLevelNeeds` 同一份；
/// * 够不够 = `planSpend`（同 scope、同备选语义、同「判不了不当成不足」）；
/// * 满阶（当前等级 = `Wing` 表最高行）= 这只不用再算。
///
/// **逐只试**：四态读不到方案配置（A31），所以「任意一只有得升」就算可执行，
/// 后缀点名是哪只（同一口径见 [WingUnlockRule]）。
class WingAdvanceRule extends ExecutabilityRule {
  @override
  bool get usesGate => true;

  @override
  GateOutcome? gate(DailyContext ctx, DailyTaskInfo task) {
    final tables = ctx.tables;
    // 表没进档 = 判不了（`usesGate` 的规则必须表态）。
    if (tables == null || tables('Wing') == null) {
      return GateOutcome.unknown('翅膀配置未就绪');
    }
    final info = ctx.rawInfo;
    if (info is! Map) return GateOutcome.unknown('未进档，读不到翅膀');
    final owned = wingGrowOptions(ctx)
        .where((o) => wingOwnedOf(info, o.id))
        .toList(growable: false);
    if (owned.isEmpty) return GateOutcome.block('没有翅膀');

    final rule = activeSpendCatalog.ruleOf(kWingGrowUpgradeRoute);
    final ready = <String>[]; // 材料齐了（按表序）
    final maxed = <String>[]; // 已满阶
    String? shortLine; // 「进阶材料不足：羽枝 需 40，现有 30」
    String? shortWing; // 这条缺口是哪只的
    String? preLine; // 前置任务没完成（含翅膀名）
    var anyUnknown = false;

    for (final w in owned) {
      final level = wingLevelOf(info, w.id);
      final top = wingMaxLevelOf(tables('Wing'), w.id);
      if (top > 0 && level >= top) {
        maxed.add(w.label);
        continue;
      }
      // 前置任务（Wing 表下一级行 taskId）没完成 → 不发包，直接拦。
      final preBlock = wingPreTaskBlock(
        wingTable: tables('Wing'),
        taskTypeTable: tables('TaskType'),
        questMap: ctx.questMap.cast<int, Object?>(),
        wingId: w.id,
        level: level,
      );
      if (preBlock != null) {
        preLine ??= '$preBlock（$w.label）';
        continue;
      }
      // 消耗声明没加载 = 没有材料口径，只能承认「有这个玩法」（老口径，不误报不足）。
      if (rule == null) {
        ready.add(w.label);
        continue;
      }
      final res = resolveSpendRule(
        rule: rule,
        tables: tables,
        args: <String, Object?>{
          'cfg': <String, Object?>{'series': int.tryParse(w.id) ?? w.id},
        },
        itemVars: <String, Object?>{
          'level': level,
          'name': wingNameOf(tables('Wing'), w.id),
        },
        info: info,
      );
      // 这只的消耗行读不出来（新翅膀没进声明 / 8-9 位换算有歧义）→ 跳过它。
      if (res.reason != null) {
        anyUnknown = true;
        continue;
      }
      if (res.needs.isEmpty) {
        ready.add(w.label);
        continue;
      }
      final plan = planSpend(
        ctx.stock,
        SpendRequest(items: res.needs, scope: task.spendScope),
        nameOf: ctx.materialLabel,
        shortLabel: '进阶材料不足',
      );
      if (plan.affordable) {
        ready.add(w.label);
        continue;
      }
      if (plan.isUnknown) {
        anyUnknown = true;
        continue;
      }
      if (shortLine == null) {
        shortLine = plan.reason;
        shortWing = w.label;
      }
    }

    if (ready.isNotEmpty) {
      return GateOutcome.pass(suffix: _wingSuffixOf(ready, '可进阶'));
    }
    // 前置任务没完成：红色不可执行，点名任务和翅膀。
    if (preLine != null) return GateOutcome.block(preLine);
    // 缺料优先于「满阶」：混着报「已满阶」会让用户以为没别的翅膀可升。
    if (shortLine != null) {
      return GateOutcome.block('$shortLine（$shortWing）');
    }
    if (maxed.isNotEmpty) return GateOutcome.done(suffix: '已满阶');
    if (anyUnknown) return GateOutcome.unknown('进阶材料读不到');
    return GateOutcome.block('没有可进阶的翅膀');
  }
}

/// 羽毛镶嵌：**目标固定为角色1当前穿戴的翅膀**，真的还有得镶才亮绿灯。
///
/// 判定与 run 用同一个函数（`nextGlobalFeatherInlayStep`）：候选来自所有翅膀上
/// 已镶嵌的羽毛 + 背包散装羽毛；任意一个孔还能换更强 → 可执行。
/// 没有角色1翅膀 / 没有羽毛孔 / 一个候选都没有 → 不可执行并说明；
/// 候选都在位（每个孔已经是最强）→ 已完成「已是最优羽毛」。
class WingInlayRule extends ExecutabilityRule {
  @override
  bool get usesGate => true;

  @override
  GateOutcome? gate(DailyContext ctx, DailyTaskInfo task) {
    final tables = ctx.tables;
    if (tables == null || tables('Wing') == null) {
      return GateOutcome.unknown('翅膀配置未就绪');
    }
    final info = ctx.rawInfo;
    if (info is! Map) return GateOutcome.unknown('未进档，读不到翅膀');
    final wing = wornWingOfInfo(info);
    if (wing.isEmpty) return GateOutcome.block('没有翅膀');
    final hole = wingHoleOf(tables('Wing'), wing);
    if (hole <= 0) return GateOutcome.unknown('翅膀配置没有羽毛孔');

    final calc = PowerCalculator(powerAttrTable: tables('PowerAttribute'));
    final step = nextGlobalFeatherInlayStep(
      info: info,
      hole: hole,
      powerOf: calc.powerOfItem,
      featherTable: tables('Feather'),
    );
    if (step != null) {
      final label = wingNameOf(tables('Wing'), '${wing['id'] ?? ''}');
      final name = label.isEmpty ? '当前翅膀' : label;
      return GateOutcome.pass(suffix: '$name 可镶嵌');
    }
    // 没有可做的：区分「一根羽毛都没有」和「每个孔都已是最强」。
    final owned = ownedFeathersOf(info);
    final bag = bagEntriesOfBucket(
      info['bag'] is Map ? (info['bag']! as Map)['feather'] : null,
    );
    if (bag == null) return GateOutcome.unknown('背包羽毛读不出');
    if (owned.feathers.isEmpty && bag.isEmpty) {
      return GateOutcome.block('没有可镶嵌的羽毛');
    }
    return GateOutcome.done(suffix: '已是最优羽毛');
  }
}

/// 翅膀族芯片的后缀：**点名是哪只**，不报「还有几只」。
///
/// 「12 只可解锁」答的是"表里还剩 12 只没拥有"，而这一步跑起来只会动**一只**
/// （用户 2026-11-08 指出这是误导）。能做的按表序点名；多只时给第一只 + 只数，
/// 免得一行排十几只翅膀。
String _wingSuffixOf(List<String> ready, String verb) => ready.length == 1
    ? '${ready.first} $verb'
    : '${ready.first} 等 ${ready.length} 只$verb';

/// 翅膀穿戴：已穿着 → 已完成；槽空 + 背包里有 → 可穿戴；没有翅膀 → 不可执行。
class WingWearRule extends MemoStatusRule {
  @override
  RuleStatus statusOf(DailyContext ctx, DailyTaskInfo task) {
    if (ctx.tables?.call('Wing') == null) {
      return (known: false, completed: false, blocked: null, inline: null);
    }
    final info = ctx.rawInfo;
    if (wornWingOfInfo(info).isNotEmpty) {
      return (known: true, completed: true, blocked: null, inline: null);
    }
    final hasWing = wingGrowOptions(ctx).any((o) => wingOwnedOf(info, o.id));
    if (hasWing) {
      return (known: true, completed: false, blocked: null, inline: '可穿戴');
    }
    return (known: true, completed: false, blocked: '没有翅膀', inline: null);
  }
}

/// 翅膀进阶 / 羽毛镶嵌的规则见上方（`WingAdvanceRule` / `WingInlayRule`）：
/// 2026-11-08 从「只数有没有翅膀」改成「真算有没有得做」。

// ---------------------------------------------------------------------------
// 服用丹药（全部丹药 = 默认口径）
// ---------------------------------------------------------------------------

/// 服用丹药：还有没吃满、且背包里真有的丹药 → 可执行；全满 = 已完成。
class PillUseGateRule extends ExecutabilityRule {
  @override
  bool get usesGate => true;

  @override
  GateOutcome? gate(DailyContext ctx, DailyTaskInfo task) {
    // 四态结论照旧（unknown / block / done / pass），只是多挂一份 ⓘ 丹药表格。
    // 不用 MemoStatusRule 是因为它的 gate 不方便带 detailBuilder。
    final detail = pillUseDetailOf(ctx, task);
    final catalog = MedicalCatalog.fromTable(ctx.tables?.call('Medical'));
    if (catalog.all.isEmpty) {
      return GateOutcome.unknown('配置数据未就绪').withOptionalDetail(detail);
    }
    final raw = ctx.rawInfo;
    if (raw is! Map) {
      return GateOutcome.unknown('配置数据未就绪').withOptionalDetail(detail);
    }
    final p1 = raw['p1'];
    if (p1 is! Map) {
      return GateOutcome.unknown('配置数据未就绪').withOptionalDetail(detail);
    }
    final role = p1.cast<String, Object?>();
    final heartTable = ctx.tables?.call('Heart');

    var left = 0;
    var owned = 0;
    var eatable = 0;
    for (final info in catalog.all) {
      if (catalog.isFull(role, info)) continue;
      left++;
      // 唯一库存口径：背包 + 仓库（开关关着时自动只看背包）。
      final count = ctx.stock.count(info.key, task.spendScope);
      // 读不到（单测 / 探针）时不当"没有"，交给 run 判。
      final known = count.known;
      final has = known == null || known > 0 || !count.complete;
      if (has) owned++;
      // 心法没满级的吃了只会被服务端拒（官方本地就不发包），不算"可吃"。
      // 读不出来（没表 / 存档没 heart）也不猜，照旧算可吃。
      if (has && heartReadyOf(role, info, heartTable: heartTable) != false) {
        eatable++;
      }
    }

    if (left == 0) {
      return GateOutcome.done(suffix: '都已吃满').withOptionalDetail(detail);
    }
    if (owned == 0) {
      final where = ctx.bagWarehouseEnabled ? '背包和仓库里都没有丹药' : '背包里没有丹药';
      return GateOutcome.block(where).withOptionalDetail(detail);
    }
    if (eatable == 0) {
      return GateOutcome.block('心法没满级，暂时不能吃').withOptionalDetail(detail);
    }
    return GateOutcome.pass(suffix: '$eatable 种可吃').withOptionalDetail(detail);
  }
}
