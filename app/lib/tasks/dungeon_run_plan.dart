/// 刷图的**时间规划 / 默认值**（纯函数）—— 从 `dungeon_run.dart` 拆出（只搬不改）。
///
/// 覆盖：一轮（**整张图**）的总时长与抖动怎么算、没有星级概念的关按模式给的默认值、
/// 残血比（血量星）/ boss 占比（时间切分）的换算。
///
/// 全是**纯函数**：不吃时钟、不吃网络、不吃异步，随机源由外部注入 ——
/// 测试喂固定值就完全确定，不需要任何容差。
library;

import '../battle/dungeon_route.dart';
import '../core/util.dart';
import 'dungeon_modes.dart';
import 'fight_preset.dart';

export 'fight_preset.dart';

/// 刷图四个参数的**默认值**：**按所选关卡自己的星级阈值反推**。
///
/// 比例由 [FightPreset] 决定（默认 80% / 10%，即稳如老狗；[kFightPresetSteady]）：
///
/// * **有星级配置行且 `star_time > 0`** —— 从阈值打折（比例都取整数，保证结果也是整数）：
///   * **刷图时间** = 该关 `star_time` 的 **`starClearPct`%**（整条链的总时长；链里有几关就摊到几关）；
///   * **时间抖动** = 该关 `star_time` 的 **`starJitterPct`%**（当前可选关的 `star_time` 是
///     180/210/240/300/360 五个值，都是 30 的倍数 → 比例必须取 10 的整数倍，
///     否则会算出 157.5 这种小数）；
///   * **剩余生命** = **`hpPct`%**、**生命抖动** = **`hpJitterPct`%**（血量星阈值全是 0.8 → 85%~95% 稳过）。
/// * **没有星级概念的关**（无配置行 / `star_time <= 0`：新玩法档、活动 boss 等）
///   → 按它所属的**玩法分组**（`DungeonHelper.type`，见 [dungeonModeOfLevel]）给：
///   十殿 / 神兽森林 30±5、精英九宫玄塔 / 四象宝塔 / 七宝玲珑塔 60±10、
///   九宫玄塔 180±30、万象古树 / 天树王 120±20；**其余（含活动 boss 等）一律 60±10**。
///   生命按预设。
/// * **`fixedClearSec` 非空**（「开了」模式）→ 直接固定 `clearSec / fixedJitterSec`，忽略上面两条。
///
/// 纯函数、不读存档 / 网络；`mid <= 0` / 表源缺失 → 也走**兜底档 60±10**（不崩、不猜出离谱值）。
/// 编辑器的 `def` 与 run 的缺键回退**共用这一份**（见 [dungeonRunParams]），防两处漂移。
({int clearSec, int jitterSec, int hpPct, int hpJitterPct}) dungeonFightDefaults(
  Object? Function(String)? tables,
  int mid, {
  FightPreset? preset,
}) {
  final p = preset ?? const FightPreset();
  // 「开了」模式：固定清图时间（忽略三星时间 / 玩法关各自的基础时长）。
  if (p.fixedClearSec != null) {
    return (
      clearSec: p.fixedClearSec!,
      jitterSec: p.fixedJitterSec ?? 0,
      hpPct: p.hpPct,
      hpJitterPct: p.hpJitterPct,
    );
  }
  final grade = _gradeRow(tables, mid);
  final starTime = grade == null ? 0 : asInt(grade['star_time']);
  if (starTime > 0) {
    return (
      clearSec: (starTime * p.starClearPct).round(),
      jitterSec: (starTime * p.starJitterPct).round(),
      hpPct: p.hpPct,
      hpJitterPct: p.hpJitterPct,
    );
  }
  // 没星级概念的关 → 按玩法分组给的默认；「快的一批」等模式按 scale 缩放。
  final def = _modeFightDefaults(dungeonModeOfLevel(tables, mid)?.type ?? 0);
  return (
    clearSec: (def.sec * p.modeClearScale).round(),
    jitterSec: (def.jitter * p.modeJitterScale).round(),
    hpPct: p.hpPct,
    hpJitterPct: p.hpJitterPct,
  );
}

/// 刷图「战绩」里**法宝次数 / 妖王卡次数**的默认基准与抖动。
///
/// **法宝：按文档默认档位**（`docs/mech/dungeon.md`「战斗默认值」）：
/// | 默认刷图时间 `clearSec` | 法宝 |
/// |---|---|
/// | ≥ 150 秒 | 3±2 |
/// | ≥ 100 秒 | 2±1 |
/// | ≥ 60 秒 | 1±1 |
/// | 更短 | 1±0 |
///
/// 这是项目约定的默认值，**不是**从某次实测的 10±10 反推出来的；旧的
/// `10±10` 是历史 bug 值，执行层会按本表归一化（见 `dungeon_run.dart`）。
///
/// **妖王卡：保持原分档**（它没有可依据的 CD，不猜）：
/// | 默认刷图时间 `clearSec` | 妖王卡 |
/// |---|---|
/// | ≥ 60 秒 | 1±1 |
/// | 更短 | 0±1 |
///
/// 为什么跟时长走：图越长，一场里能甩出的法宝 / 妖王卡越多，上报的计数也该跟着变，
/// 每张图都报同一个死值不像真人。
///
/// 纯函数、不读存档 / 网络。`clearSec` 一般就是 [dungeonFightDefaults] 的 `clearSec`
/// （有三星时间的关 = `star_time × 80%`，玩法关 = 内置档）；
/// 直接按关卡算用 [dungeonCombatDefaultsFor]。
({int magicBase, int magicJitter, int bossBase, int bossJitter})
    dungeonCombatDefaults(int clearSec) {
  final magic = clearSec >= 150
      ? (base: 3, jitter: 2)
      : clearSec >= 100
          ? (base: 2, jitter: 1)
          : clearSec >= 60
              ? (base: 1, jitter: 1)
              : (base: 1, jitter: 0);
  // 妖王卡没有可靠 CD 可依，沿用旧分档（≥60 秒 1±1、更短 0±1）。
  final boss = clearSec >= 60 ? (base: 1, jitter: 1) : (base: 0, jitter: 1);
  return (
    magicBase: magic.base,
    magicJitter: magic.jitter,
    bossBase: boss.base,
    bossJitter: boss.jitter,
  );
}

/// 连击的**默认基准 / 抖动**：按一轮（整张图）的总刷图时长 `clearSec` 分档。
///
/// | 总时长 `clearSec` | 连击 |
/// |---|---|
/// | ≥ 150 秒 | 500±150 |
/// | ≥ 100 秒 | 300±100 |
/// | ≥ 60 秒 | 200±50 |
/// | ≥ 30 秒 | 100±30 |
/// | 更短 | 50±10 |
///
/// 时长越长，一场能打出的连击越多，上报的计数也该跟着变 —— 跟法宝 / 妖王卡同理
/// （见 [dungeonCombatDefaults]）。纯函数、不读存档 / 网络。
({int base, int jitter}) comboForClearSec(int clearSec) {
  if (clearSec >= 150) return (base: 500, jitter: 150);
  if (clearSec >= 100) return (base: 300, jitter: 100);
  if (clearSec >= 60) return (base: 200, jitter: 50);
  if (clearSec >= 30) return (base: 100, jitter: 30);
  return (base: 50, jitter: 10);
}

/// 归一化历史 bug 默认值 `10±10`。
///
/// 只认这一个精确组合（旧版本没有保存过别的 10±10 来源），返回当前关卡
/// 文档默认档；其他用户自定义值原样返回。
({int magicBase, int magicJitter}) normalizeMagicWeaponCounts({
  required int magicBase,
  required int magicJitter,
  required int clearSec,
}) {
  if (magicBase == 10 && magicJitter == 10) {
    final fixed = dungeonCombatDefaults(clearSec);
    return (magicBase: fixed.magicBase, magicJitter: fixed.magicJitter);
  }
  return (magicBase: magicBase, magicJitter: magicJitter);
}

/// 按关卡现算 [dungeonCombatDefaults]：先取该关的**默认刷图时间**，再按时长分档。
///
/// 与 [dungeonFightDefaults] 同源（同一张三星表 / 同一套玩法内置档），
/// 编辑器缺键回退与切图同步都用它，防两处漂移。
({int magicBase, int magicJitter, int bossBase, int bossJitter})
    dungeonCombatDefaultsFor(Object? Function(String)? tables, int mid) =>
        dungeonCombatDefaults(dungeonFightDefaults(tables, mid).clearSec);

/// 「没有星级概念的关」按 `DungeonHelper.type` 分组给的默认时长（`sec ± jitter`）。
///
/// 分组来源 = `docs/mech/dungeon.md` 的四族表 + 十殿（`type` 见 [kDungeonModeNames]）。
/// **不认识的 type（含活动 boss 的 5 / 7 / 9 / 10 / 12 / 14…26 等）一律 60±10**。
({int sec, int jitter}) _modeFightDefaults(int type) => switch (type) {
      3 || 25 => (sec: 30, jitter: 5), // 十殿 / 神兽森林
      8 || 13 || 21 => (sec: 60, jitter: 10), // 精英九宫玄塔 / 四象宝塔 / 七宝玲珑塔
      1 => (sec: 180, jitter: 30), // 九宫玄塔
      27 || 4 => (sec: 120, jitter: 20), // 万象古树 / 天树王
      _ => (sec: 60, jitter: 10), // 兜底（活动 boss 等）
    };

/// 「剩余生命」抽一次残血比：`(hpPct + (2*rand01-1)*hpJitterPct) / 100`，夹在 `0..1`。
///
/// 纯函数：`rand01` 由外部注入（测试喂固定值 → 完全确定、零容忍度）。
/// `rand01 = 0` → 下界 `(hpPct − hpJitterPct)/100`；`rand01 = 1` → 上界。
double hpFracFor(int hpPct, int hpJitterPct, double rand01) =>
    ((hpPct + (2 * rand01 - 1) * hpJitterPct) / 100).clamp(0.0, 1.0);

/// `bossPct`（10..90）→ boss 段占比 `0.1..0.9`。
///
/// 负数（老方案里存过的 `-1`）仍当「不切分」= 0.0 —— **只为兼容旧数据**，
/// 新写入的值恒在 `10..90`（参数 `min`/`max` 与执行层的 `clamp(10, 90)` 一起兜底，
/// 所以日志里不会出现 0 / -1）。
double bossShareOf(int bossPct) =>
    bossPct < 0 ? 0.0 : (bossPct / 100).clamp(0.0, 1.0);

/// 一轮（**整张图**）的时间安排：**抖动整张图只抽一次**，再摊到链上每一关。
///
/// 用户要求：设 30 秒、抖动 5 秒 → 实际落在 25~35 秒之间的某个数。
/// 老做法是「每关各抽一次」，那样链越长总时长的方差越大，也不符合
/// 「这一趟刷图花多久」的直觉。
///
/// **纯函数**：不吃时钟、不吃网络、不吃异步，`rand01` 由外部注入 ——
/// 测试喂固定值就完全确定，不需要任何容差；也可以用计数器直接断言
/// **`rand01` 无论链上几关都只被调用一次**（这就是「整图只抽一次」）。
///
/// 摊法分三种（[sides] = 链上每一关的身份，见 `dungeon_route.dart`）：
/// * **跨关（B）**：链上既有纯小怪关又有纯 boss 关 → 总时长按 [bossShare] 先分成
///   「小怪池 / boss 池」，各池在自己的关卡里均摊。
///   例 `14 → 1009 → 1010 → 1008`（前三关 mob、末关 boss）：小怪 20s 摊 3 关、boss 10s 给 1 关。
///   混合房若也在这条链上，**算进小怪池**（它的关内 boss 段由 `BattleSim.bossShare` 负责，
///   不在这里重复扣）。
/// * **关内（A）**：链上**只有一关**且它是混合房 → 整关照摊，占比留给 `BattleSim`
///   在关内切「小怪拨 / boss 拨」两段（`battle/drops.dart::wavePctsWithBossSplit`）。
/// * 其它（链上只有小怪 / 只有 boss / 认不出）→ 老的平均摊法。
({int totalSec, List<int> perLevelSec, bool byChain}) planRoundTime({
  required int clearSec,
  required int jitterSec,
  required double bossShare,
  required List<LevelSide> sides,
  required double Function() rand01,
}) {
  final total = jitteredRoundSeconds(clearSec, jitterSec, rand01());
  final even = clearSplitFor(total, sides.length);
  // 占比没设 / 极值 → 不切。
  if (!(bossShare > 0) || !(bossShare < 1)) {
    return (totalSec: total, perLevelSec: even, byChain: false);
  }

  final mobIdx = <int>[];
  final bossIdx = <int>[];
  for (var i = 0; i < sides.length; i++) {
    if (sides[i] == LevelSide.boss) {
      bossIdx.add(i);
    } else if (sides[i] == LevelSide.mob || sides[i] == LevelSide.mixed) {
      mobIdx.add(i);
    }
  }
  // 跨关划分要**两边都有**才成立。
  if (mobIdx.isEmpty || bossIdx.isEmpty) {
    return (totalSec: total, perLevelSec: even, byChain: false);
  }

  final bossPool = (total * bossShare).round().clamp(1, 3600);
  final mobPool = (total - bossPool).clamp(1, 3600);
  final per = List<int>.filled(sides.length, 1);
  final mobSecs = clearSplitFor(mobPool, mobIdx.length);
  final bossSecs = clearSplitFor(bossPool, bossIdx.length);
  for (var k = 0; k < mobIdx.length; k++) {
    per[mobIdx[k]] = mobSecs[k];
  }
  for (var k = 0; k < bossIdx.length; k++) {
    per[bossIdx[k]] = bossSecs[k];
  }
  return (totalSec: total, perLevelSec: per, byChain: true);
}

/// 一轮（**整张图**）的**实际总时长**：抖动整张图**只抽一次**。
///
/// 用户要求：设 30 秒、抖动 5 秒 → 实际落在 25~35 秒之间的某个数。
/// 老做法是「每关各抽一次」，那样链越长总时长的方差越大，也不符合
/// 「这一趟刷图花多久」的直觉。
///
/// 对称抖动：`actual = clearSec + (2*rand01 - 1) * jitterSec`，夹在 `[1, 3600]`。
/// 纯函数：`rand01` 由外部注入（测试喂固定值 → 完全确定、零容忍度）。
int jitteredRoundSeconds(int clearSec, int jitterSec, double rand01) {
  if (jitterSec <= 0) return clearSec.clamp(1, 3600);
  return (clearSec + (2 * rand01 - 1) * jitterSec).round().clamp(1, 3600);
}

/// 把"一轮的总时长"摊到链上的每一关（**和 = 总时长**；每关至少 1 秒）。
///
/// 这是**基础均摊**；实跑时还会按各关实际耗时把超支扣到后面几关（见 `dungeonRunPath`）。
///
/// 例：`clearSec=5`、链 `13→1007` 两关 → `[3, 2]`（不是每关 5 秒）。
List<int> clearSplitFor(int clearSec, int levels) {
  if (levels <= 0) return const <int>[];
  final base = clearSec ~/ levels;
  final extra = clearSec % levels;
  return <int>[
    for (var i = 0; i < levels; i++)
      (base + (i < extra ? 1 : 0)).clamp(1, 3600),
  ];
}

/// 取 `DungeonGrade` 里 `id == mid` 的行（表可能是 Map 或 List）；查不到 → null
/// （= 这一关**没有星级分表**，客户端在那条路上也算不了星，见 `stars.dart`）。
Map<Object?, Object?>? _gradeRow(Object? Function(String)? tables, int mid) {
  final g = tables?.call('DungeonGrade');
  final rows = switch (g) {
    Map() => g.values,
    List() => g,
    _ => const <Object?>[],
  };
  for (final v in rows) {
    if (v is Map && asInt(v['id']) == mid) return v.cast<Object?, Object?>();
  }
  return null;
}