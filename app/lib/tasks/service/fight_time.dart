/// **进图类任务公共的「刷图时间 / 时间抖动」口径**（五处任务统一，2026-10-16 用户拍板）。
///
/// 涉及任务：刷图（`dungeon_run`）、登高采菊（`climb_high`）、福禄寿（`fu_lu_shou`）、
/// 竞技场（`arena`）、斗宠大会（`pet_arena`）。**只有这五个会进图结算**，
/// 其余日常（领 / 买 / 报名 / 抽卡）不进图，没有这两个量。
///
/// **取值从哪来**：是**各任务的参数**（2026-10-17 起从设置页挪回任务弹窗，与刷图一致，
/// **每个方案各存一份**）。任务从 `ctx.params` 拿这一轮的 `(clearSec, jitterSec)`
/// （缺键 → 该任务默认档，见各任务文件里的默认常量），再交给 [fightSleepSeconds] 抽一次。
///
/// 语义：
/// * **刷图时间(秒)** —— 从**开局 / 进本**到**结算**之间，在关卡里耗的秒数；
///   刷图那边是**一轮（整条链）**的总时长（链里有几关就摊到几关）。
/// * **时间抖动(秒)** —— 每次**实际用时**在 `设定值 ± jitterSec` 之间**均匀抽一次**，
///   下限钳到 ≥ 1 秒。每轮 / 每场**各抽一次**（不是整轮一次）。
///
/// ⚠️ **刷图的等待时长会参与星级**：它就是客户端的「本地战斗用时」，会跟该关的
/// `star_time` 比来决定时间星（见 `battle/stars.dart::starInfoForGrade`）。
/// 另外四个任务没有星级概念，等待时长与星级无关。
library;

import 'dart:math';

import '../fight_preset.dart';
import '../task.dart';

/// 「刷图时间」的合法区间（秒）。
const int kFightSecMin = 1;
const int kFightSecMax = 3600;

/// 「时间抖动」的合法上限（秒）。
const int kJitterSecMax = 600;

/// **扫荡的最小间隔（秒）** —— 扫荡不走进图，两轮之间只剩这一个节奏。
///
/// 用户 2026-10-22 拍板：先用测试号测 0~2 秒，间隔很小就把内置下限设成 **2 秒**。
/// 实测（`tool/probe_sweep_gap.dart`）扫荡本身没有时间限流：`passNum` 带对了
/// 0.04 秒连发也能通过；限流提示的根因是**重复提交旧 `passNum`**（见
/// `dungeon_run_sweep.dart::sweepPassNumOf`）。
///
/// 2026-10-25 改为 **3 秒**（bug#2：扫荡太快，第二次就失败）：
/// * 这只是**任务内**（同一个任务两轮之间）的下限；
/// * **跨任务**的间隔由进程级节奏器兜底（`service/rate_limit.dart` 的 `SweepPacer`，
///   它的 `kSweepGap` 与本值**同值**）—— 福星扫完立刻发禄星第一发那条路径原先完全没间隔；
/// * 两头一把尺子：任务内等够了，跨任务那边几乎不用再补。
const int kSweepMinIntervalSec = 3;

/// 这一轮实际要等的「刷图间隔」：**扫荡至少 [kSweepMinIntervalSec] 秒**，其余任务原样。
///
/// 为什么不改参数默认值：普通刷图有进图时长兜底，1 秒间隔没有问题；只有扫荡
/// 不进图、两轮紧挨着发，才需要单独抬高下限。
int effectiveIntervalSec(int configured, {required bool sweep}) =>
    sweep ? max(configured, kSweepMinIntervalSec) : configured;

/// **「刷图间隔」参数**（所有打图任务共用同一份文案与默认值）：两轮之间等待多少秒。
///
/// 为什么要它：我们是**模拟多轮**，连着打很容易撞上服务端的「请勿频繁请求」，
/// 留一段间隔让节奏像真人。默认 1 秒（与 `tasks/dungeon_run.dart` 的 `intervalSec` 同值）；
/// 生成内置模板时按 [preset] 取档位值（「开了」= 0），运行时 `preset` 恒 null。
TaskParam fightIntervalParam([FightPreset? preset]) => TaskParam(
      key: 'intervalSec',
      label: '刷图间隔',
      kind: TaskParamKind.int,
      def: preset?.intervalSec ?? 1,
      min: 0,
      max: 3600,
      hint: '两轮之间等待 N 秒（扫荡时有最短间隔）',
    );

/// **这一轮 / 这一场实际要等的秒数** = `declaredSec ± jitterSec`（`r` ∈ [0,1) 均匀），
/// 下限钳到 ≥ [kFightSecMin]（绝不等到 0 秒 —— 0 秒等于没进图）。
///
/// [r] 传 1.0（或越界）也会被夹到 [0,1)，保证偏移**恰好**落在 `[-j, +j]` 内。
int fightSleepSeconds(int declaredSec, int jitterSec, double r) {
  final d = declaredSec.clamp(kFightSecMin, kFightSecMax);
  final j = jitterSec.clamp(0, kJitterSecMax);
  if (j <= 0) return d;
  // ±j：把 [0,1) 均匀映射到整数偏移 [-j, +j]（`2j+1` 个桶）。
  final rr = r.isFinite ? r.clamp(0.0, 0.999999) : 0.0;
  final off = (rr * (2 * j + 1)).floor() - j;
  final v = d + off;
  return v < kFightSecMin ? kFightSecMin : v;
}
