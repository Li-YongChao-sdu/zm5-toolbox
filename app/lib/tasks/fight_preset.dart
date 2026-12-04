/// 内置默认值模板的**档位预设**（稳如老狗 / 快的一批 / 开了）。
///
/// 一份预设决定「清图时间 / 抖动」怎么从配置表算出来：
/// * 有三星时间的关：`clearSec = star_time × starClearPct`、`jitter = star_time × starJitterPct`；
/// * 没有三星时间的玩法关 / **非刷图玩法**：`clearSec = 该玩法基础时长 × modeClearScale`、
///   `jitter = 基础抖动 × modeJitterScale`；
/// * `fixedClearSec` 非空（「开了」）→ 直接固定 `clearSec / fixedJitterSec`，忽略上面的比例；
/// * 生命：`hpPct ± hpJitterPct`（与关卡无关）；
/// * 两轮间隔：`intervalSec`（「开了」= 0，其余 = 1）。
///
/// **只在离线生成内置模板时注入**（`DailyContext.preset`），运行时恒为 null ——
/// 用户启用哪份模板就取哪份 JSON 的值，见 `services/template_service.dart`。
///
/// 三个内置模板各用一个预设（[kFightPresetSteady] / [kFightPresetFast] / [kFightPresetOn]）。
/// 刷图的法宝 / 妖王卡 / 连击按各自 `clearSec` 走 `dungeonCombatDefaults` +
/// `comboForClearSec`，即「基于时间计算」；非刷图玩法保持任务自己的战绩默认值。
///
/// 本文件**零依赖**（不 import 任何东西）—— `daily_task.dart` 要引用它，
/// 若放在 `dungeon_run_plan.dart` 里会绕成 `daily_task ↔ dungeon_run_plan` 的环。
library;

/// 内置模板的一个**档位**。
enum FightPresetTier {
  /// 稳如老狗：与原默认行为完全一致。
  steady,

  /// 快的一批：时间缩到 30%、抖动缩到 50%。
  fast,

  /// 开了：固定 1±0 秒、两轮间隔 0 秒。
  on,
}

class FightPreset {
  const FightPreset({
    this.tier = FightPresetTier.steady,
    this.starClearPct = 0.8,
    this.starJitterPct = 0.1,
    this.modeClearScale = 1.0,
    this.modeJitterScale = 1.0,
    this.fixedClearSec,
    this.fixedJitterSec,
    this.hpPct = 90,
    this.hpJitterPct = 5,
    this.intervalSec = 1,
  });

  /// 这个预设是哪一档（非刷图玩法要按档给保底时用，如竞技场的服务端限流）。
  final FightPresetTier tier;

  /// 有星关：清图时间占三星时间的比例。
  final double starClearPct;

  /// 有星关：时间抖动占三星时间的比例。
  final double starJitterPct;

  /// 玩法关 / 非刷图玩法：清图时间占基础时长的比例。
  final double modeClearScale;

  /// 玩法关 / 非刷图玩法：时间抖动占基础抖动的比例。
  final double modeJitterScale;

  /// 「开了」专用：固定清图时间（非空时忽略上面的百分比）。
  final int? fixedClearSec;

  /// 「开了」专用：固定时间抖动。
  final int? fixedJitterSec;

  /// 剩余生命基准（%）。
  final int hpPct;

  /// 剩余生命抖动（%）。
  final int hpJitterPct;

  /// 两轮之间等待的秒数（「开了」= 0，其余档 = 1）。
  final int intervalSec;
}

/// 稳如老狗：与原默认行为完全一致（三星 80%、抖动 10%、玩法关 100%、生命 90±5）。
const FightPreset kFightPresetSteady = FightPreset();

/// 快的一批：30% 时间、5% 抖动、生命 90±5；玩法关 / 非刷图玩法时长同样缩到 30%（抖动 0.5×）。
const FightPreset kFightPresetFast = FightPreset(
  tier: FightPresetTier.fast,
  starClearPct: 0.3,
  starJitterPct: 0.05,
  modeClearScale: 0.3,
  modeJitterScale: 0.5,
  hpPct: 90,
  hpJitterPct: 5,
);

/// 开了：固定 1±0 秒、两轮间隔 0 秒、生命 100±0；
/// 法宝 / 妖王卡 / 连击按 1 秒分档（全落最低档）。
const FightPreset kFightPresetOn = FightPreset(
  tier: FightPresetTier.on,
  fixedClearSec: 1,
  fixedJitterSec: 0,
  hpPct: 100,
  hpJitterPct: 0,
  intervalSec: 0,
);

/// **非刷图玩法**的一个时间基数套上档位：`null`（运行时）= 原值；
/// 「开了」= 固定 1 秒；「快的一批」= ×0.3；「稳如老狗」= 原值。
int presetSecOf(FightPreset? preset, int base) {
  if (preset == null) return base;
  final fixed = preset.fixedClearSec;
  return fixed ?? (base * preset.modeClearScale).round();
}

/// 同 [presetSecOf]，用于抖动：`null` = 原值；「开了」= 0；「快的一批」= ×0.5。
int presetJitterOf(FightPreset? preset, int base) {
  if (preset == null) return base;
  final fixed = preset.fixedJitterSec;
  return fixed ?? (base * preset.modeJitterScale).round();
}
