/// 刷图「**这一关的默认值**」—— 一处产出，三处同源消费。
///
/// | 消费方 | 位置 |
/// |---|---|
/// | 配置弹窗 / 参数清单的 `def` | `dungeon_run_params.dart::dungeonRunParams` |
/// | 执行层缺键回退 | `dungeon_run.dart::DungeonRunTask.run` |
/// | 关卡行（`DungeonLevelRow.defaults`，可显示也可复用） | `dungeon_index.dart` 构建时 |
///
/// 为什么收成一份对象（2026-10-25 重构）：
/// * 以前「刷图时间 / 抖动 / 生命 / 战绩」的默认值在编辑器、参数清单、执行层**各算一遍**
///   （`dungeonFightDefaults` + `dungeonCombatDefaults` 被调用 3~4 次），一处改口径另外
///   两处就漂移；
/// * 默认值**只依赖配置表**（`DungeonGrade.star_time` / `DungeonHelper.type` /
///   `Dungeon` 行），不依赖存档 → 可以在构建关卡目录时**一次算好**挂在行上；
/// * 唯一例外是「刷图次数」：它按**今天剩余免费次数**走，天然会随时间变，所以**不在这里**
///   （见 `dungeon_run_params.dart::dungeonTimesDefault`）。
library;

import 'dungeon_run_plan.dart';

/// 一个关卡的全套默认刷图参数（不可变；只依赖配置表）。
class DungeonLevelDefaults {
  const DungeonLevelDefaults({
    required this.clearSec,
    required this.jitterSec,
    required this.hpPct,
    required this.hpJitterPct,
    required this.magicBase,
    required this.magicJitter,
    required this.bossBase,
    required this.bossJitter,
    required this.comboBase,
    required this.comboJitter,
    this.intervalSec = 1,
  });

  /// 兜底档（缺表 / 认不出关卡时用）：与 `_modeFightDefaults(0)` 同值 60±10，
  /// 生命 90±5，法宝 1±1，妖王卡 1±1。**不再另编一套数字**。
  const DungeonLevelDefaults.fallback()
    : clearSec = 60,
      jitterSec = 10,
      hpPct = 90,
      hpJitterPct = 5,
      magicBase = 1,
      magicJitter = 1,
      bossBase = 1,
      bossJitter = 1,
      comboBase = 200,
      comboJitter = 50,
      intervalSec = 1;

  /// 一轮（这张图整条链）的总时长：有三星时间的关 = `star_time × 80%`，
  /// 玩法关 = 该玩法的内置档（十殿/神兽森林 30±5、九宫塔族 60±10…）。
  final int clearSec;

  /// 刷图时间抖动（`clearSec ± jitterSec`）。
  final int jitterSec;

  /// 剩余生命基准（%）与抖动（%）。
  final int hpPct;
  final int hpJitterPct;

  /// 战绩：法宝次数 / 妖王卡次数的基准与抖动（按 [clearSec] 分档）。
  final int magicBase;
  final int magicJitter;
  final int bossBase;
  final int bossJitter;

  /// 连击的基准与抖动（按 [clearSec] 分档，见 [comboForClearSec]）。
  final int comboBase;
  final int comboJitter;

  /// 两轮之间等待的秒数（所有关卡一样，但放在这里让「默认值」是一份完整快照）。
  final int intervalSec;
}

/// 算一个关卡的默认值（纯配置表、不读存档）。`mid <= 0` / 缺表 → [DungeonLevelDefaults.fallback]。
///
/// 内部就是原来的 [dungeonFightDefaults] + [dungeonCombatDefaults] 两个算法，
/// **只是把结果收进一个对象**，防止调用方各取一半再拼。
DungeonLevelDefaults dungeonLevelDefaults(
  Object? Function(String)? tables,
  int mid, {
  FightPreset? preset,
}) {
  if (mid <= 0) return const DungeonLevelDefaults.fallback();
  final fight = dungeonFightDefaults(tables, mid, preset: preset);
  final combat = dungeonCombatDefaults(fight.clearSec);
  final combo = comboForClearSec(fight.clearSec);
  return DungeonLevelDefaults(
    clearSec: fight.clearSec,
    jitterSec: fight.jitterSec,
    hpPct: fight.hpPct,
    hpJitterPct: fight.hpJitterPct,
    magicBase: combat.magicBase,
    magicJitter: combat.magicJitter,
    bossBase: combat.bossBase,
    bossJitter: combat.bossJitter,
    comboBase: combo.base,
    comboJitter: combo.jitter,
    intervalSec: preset?.intervalSec ?? 1,
  );
}
