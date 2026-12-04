/// 副本「星级位」（`starInfo`）的忠实计算 —— 照官方 `EnterGatewayCmd.as:111-163`。
///
/// 官方在**战斗结算时**按实际条件逐位置位（`_loc2_ |= …`），`star` = `starInfo` 里 1 的个数
/// （`_loc7_` 计数）；两者一起进 `finishSingleCopy` 的 body（`ExitBattleServerCmd.as:72-83`）：
/// * bit `1` 完成（`star_complete > 0`）
/// * bit `2` 时间（`star_time > 0` 且**本地战斗用时** ≤ `star_time`）
/// * bit `4` 血量（`star_hpPercent > 0` 且**本地残血比** ≥ 阈值）
/// * bit `8` 连击（`star_hitCombo > 0` 且最高连击 ≥ 阈值）—— 我们无战斗过程 → 恒不置位
///
/// **我方的两个"本地量"怎么来**（2026-10-16 用户拍板）：
/// * 用时 = 我们模拟的这一关**在关卡里耗的秒数**（默认 = 该关 `star_time` 的 80%）；
/// * 残血比 = 参数的「剩余生命 ± 生命抖动」（默认 90%±5）。
///
/// **无分表的关**（`DungeonGrade` 里查不到这一关）→ 返回 `1`（只声称「完成」）。这是
/// 改造前的口径，也是**真服实测通过**的兜底（`docs/archive/DUNGEON-PLAN.md:162`：
/// 主线关 `mid 16` 无分表，`finish {star:1, starInfo:1}` → `code 200`）。
library;

import '../core/util.dart';

/// 配置里的「不启用」哨兵：`star_hitCombo == -1` 表示**没有连击星**。
///
/// 实测（`docs/archive/DUNGEON-PLAN.md`）：`30060/30070` 的 `star_hitCombo = -1`
///（旧解析器导出成 `268435455`，这里保留该值兼容旧快照），
/// 声称 4 星（`star=4`）会被服务端判 `code 500 结算错误`；只报 3 星（完成/时间/血量）则通过。
const int kStarSentinel = 268435455;

/// 按 `DungeonGrade` 行 + 本地模拟条件算 `starInfo`。
///
/// [clearSec] = 这一关**本地用掉的秒数**（时间星的判据）；[hpFrac] = **本地残血比**（0..1）。
/// 本模拟**不声称连击星**（真打才有连击），所以最多 3 星 —— 恰好避开服务端对 `star` 计数的校验。
int starInfoForGrade(
  Object? grade, {
  required int clearSec,
  double hpFrac = 1.0,
}) {
  if (grade is! Map) return 1; // 没有分表 → 只声称「完成」（真服实测口径）
  var info = 0;
  if (asInt(grade['star_complete']) > 0) info |= 1;
  final t = asInt(grade['star_time']);
  if (t > 0 && t < kStarSentinel && clearSec <= t) info |= 2;
  final hp = asDouble(grade['star_hpPercent']);
  if (hp > 0 && hp <= 1.0 && hpFrac >= hp) info |= 4;
  return info;
}

/// `starInfo` 里 1 的位数（`star`）—— 官方 `EnterGatewayCmd.as:117-155` 的计数同义。
int starCountOf(int starInfo) {
  var n = 0;
  for (var i = 0; i < 32; i++) {
    if ((starInfo >> i) & 1 == 1) n++;
  }
  return n;
}
