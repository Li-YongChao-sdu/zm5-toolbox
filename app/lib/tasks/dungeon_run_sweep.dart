/// 刷图的**扫荡**分支 —— 从 `dungeon_run.dart` 拆出（只搬不改）。
///
/// 扫荡**完全不走** `BattleSim` / 关卡链：直接发官方 `scene.copyHandler.sweep`。
library;

import '../core/util.dart';
import '../game/archive.dart' show dungeonDailyOf, dungeonTreasureOf;
import 'gain_log.dart';
import 'service/fight_time.dart';
import 'service/rate_limit.dart';
import 'sweep_guard.dart';
import 'task.dart';

/// **扫荡**（官方 `scene.copyHandler.sweep`）：**完全不走** BattleSim / 关卡链 ——
/// 按 `times` 次循环发 `{mid, passNum: <存档该关 passNum>, type: 0}`，每轮把回包
/// 获得物并进总账，最后按 `ok/times` 收尾。
///
/// 两轮之间按 `intervalSec` 等（与普通刷图同一个「刷图间隔」参数，但
/// **扫荡下限 [kSweepMinIntervalSec] 秒**，见 [effectiveIntervalSec]）。
/// **跨任务**的间隔由 [sweepPacer] 兜底（进程级，福星 → 禄星这类也算）。
///
/// `passNum` 第一次取存档该关的 passNum（`ctx.daily?.passedLevels?[mid] ?? 0`），
/// **之后每轮用回包里的新值**（[sweepPassNumOf]）：每扫荡成功一次 `passNum` 就 +1，
/// 还拿旧值再发会被服务端当成重复请求（实测回「重复请求请稍后再试」）。
/// `type` **恒为 0**（正常扫荡）—— 绝不用 `type:1`（那会花点券买次数）。
Future<TaskResult> dungeonRunSweep(
  TaskContext ctx,
  int mid,
  int times, {
  int intervalSec = 0,
  Future<String?> Function()? ensureAttempt,
}) async {
  var passNum = ctx.daily?.passedLevels?[mid] ?? 0;
  // 中间不逐轮报掉落（回包可能很多），只在最后汇总一行总账。
  ctx.quietGains = true;
  var ok = 0;
  final gained = <String, int>{};
  String? lastErr;
  /// 因为「再扫就要花钱」而主动收手的原因（要给用户看的那句人话）。
  String? paidStop;
  for (var i = 0; i < times; i++) {
    if (ctx.aborted) {
      // 结果行会说明「已中止（原因）：N/M 轮」，这里不重复。
      ctx.log.debug('task', '扫荡：环境不满足（${ctx.abortReason}），不再开下一轮');
      break;
    }
    // **停止的唯一检查点**：上一轮已经扫完（扫荡是单包原子操作），下一轮不再开。
    if (ctx.stopBeforeNextRound('扫荡', done: ok, total: times)) break;
    // **花钱闸门**（`tasks/sweep_guard.dart`）：速通能量 / 今日剩余次数，
    // 任一道不满足就**在发下一包之前**停下。
    //
    // 官方在能量不足时按 `sweepEnergyTicket(2) × 缺口` 折算点券、次数用完时
    // 额外买次数（`SweepModule.as:283-311`）；我们以前完全不看，真号实测
    // 2026-10-31 就是「扫 1 轮成功 → 下一轮 500 点券不足」。
    //
    // 开了时光能量换次数 → 只跳过「剩余次数」这一道（由兑换计数器保证），
    // 速通能量仍然要拦，否则会按点券折算扣钱。
    //
    // 次数读**实时镜像**（扫荡回包带 `dungeon.dailyCount`，官方 `startBack` 就是
    // 拿它更新本地记录）：镜像实时时 `done` 传 0 —— 回包已经扣过了，再减一次
    // 会少扫一半。没有实时镜像（单测 / 探针）才退回快照 + 本轮已扫数。
    final info = ctx.saveInfo?.call();
    final live = info != null;
    final guardStop = sweepStopReason(
      tables: ctx.tables,
      info: info,
      mid: mid,
      usedDaily: live ? dungeonDailyOf(info) : ctx.daily?.dungeonDaily,
      treasure: live ? dungeonTreasureOf(info) : ctx.daily?.dungeonTreasure,
      done: live ? 0 : ok,
      ignoreAttempts: ensureAttempt != null,
    );
    if (guardStop != null) {
      paidStop = guardStop;
      // 只进 debug：完整原因由任务结果那行（引擎的 `刷图·…`）说一次，
      // 这里再 warn 一遍就是同一句话在日志里出现两遍（2026-10-31 用户报重复）。
      ctx.log.debug('task', '扫荡闸门：$guardStop');
      break;
    }
    // 开了时光能量换次数：免费次数用完 → 换一次；换不动就停（周额度 / 能量不足）。
    if (ensureAttempt != null) {
      final why = await ensureAttempt();
      if (why != null) {
        paidStop = why;
        ctx.log.debug('task', '扫荡闸门：$why');
        break;
      }
    }
    // 扫荡同样遵守「刷图间隔」：第一轮不等，之后每轮开打前等
    // （扫荡下限 3 秒 —— 参数填 0 也不紧挨着发）。
    if (i > 0) {
      final gap = effectiveIntervalSec(intervalSec, sweep: true);
      if (gap > 0) await ctx.wait(Duration(seconds: gap));
    }
    // **跨任务**的扫荡节奏：上面只管「本任务两轮之间」，任务与任务之间原先零间隔
    // （福星扫完 → 禄星第一发、刷图扫荡 → 福禄寿），只有引擎 200ms 兜底 → 撞限流。
    // 只有**第一轮**需要补：第 2 轮起上面那句 `effectiveIntervalSec(…, sweep: true)`
    // 已经保证 ≥ [kSweepMinIntervalSec]（= 同一个 3 秒），再补一次就是白等。
    if (i == 0) await sweepPacer.wait(ctx);
    try {
      final resp = await requestWithBusyRetry(
          ctx, 'scene.copyHandler.sweep', <String, Object?>{
        'mid': mid,
        'passNum': passNum,
        'type': 0,
      });
      // 包已经出去了（成功失败都算）→ 记时刻，下一发（哪怕换个任务）从这里起算。
      sweepPacer.markSent(sweepPacer.now());
      final err = serverError(resp);
      if (err != null) {
        lastErr = err;
        ctx.log.debug('task', '扫荡第 ${i + 1}/$times 轮失败（$err）');
        ctx.progress(
            label: '扫荡',
            done: ok,
            total: times,
            phase: '第 ${i + 1} 轮失败',
            fraction: times > 0 ? ok / times : null);
        break;
      }
      // **保命闸**：扫荡本该只花速通能量。回包一旦出现点券/元宝消耗，
      // 说明前面的判断漏了某种情况（月卡读不到 / 次数被别的任务用掉 / 配置改了）——
      // 立刻收手，最多只烧了这一轮。
      final paid = sweepPaidConsumeOf(resp);
      if (paid > 0) {
        paidStop = '扫荡扣了点券 ×$paid，已停止后续';
        ctx.log.warn('task', paidStop);
        for (final e in gainsOfResponseEntries(resp).entries) {
          gained[e.key] = (gained[e.key] ?? 0) + e.value;
        }
        ok++;
        break;
      }
      for (final e in gainsOfResponseEntries(resp).entries) {
        gained[e.key] = (gained[e.key] ?? 0) + e.value;
      }
      // 扫荡成功一次 `passNum` 必然 +1；回包没带新值时按 +1 兜底，
      // 免得下一发仍拿旧值再被当成重复请求。
      passNum = sweepPassNumOf(resp, passNum + 1);
      ok++;
      // 每轮明细只进 debug（含关卡 id）；结尾「扫荡获得」那行才是给用户看的。
      ctx.log.debug('task', '扫荡第 ${i + 1}/$times 轮「$mid」完成');
    } on Object catch (e) {
      lastErr = '$e';
      ctx.log.debug('task', '扫荡第 ${i + 1}/$times 轮失败（$e）');
      ctx.progress(
          label: '扫荡',
          done: ok,
          total: times,
          phase: '第 ${i + 1} 轮失败',
          fraction: times > 0 ? ok / times : null);
      break;
    }
    // 每轮只**刷瞬时行**（整趟结束时删掉，结果由引擎那一条结果行统一报）。
    ctx.progress(
        label: '扫荡',
        done: ok,
        total: times,
        phase: '完成',
        fraction: times > 0 ? ok / times : null);
  }
  // 收尾：删掉瞬时行（扫没扫成、领到什么，由下面那一条结果行说清）。
  ctx.finishProgress();
  // 「获得」只在**结果行**报一次（下面的 `TaskResult` → 引擎的 ✅ 行）。
  final gainedText = formatGains(gained, itemName: ctx.itemName);
  if (ok == 0) {
    if (ctx.aborted) {
      return TaskResult.fail(
          '已中止（${ctx.abortReason}）：0/$times 轮');
    }
    // 一轮都没扫、但不是网络/服务端错，而是**再扫就要花钱** → 这不是失败，
    // 是保护。用 ok 收尾并说清原因（否则用户看到"失败"会以为程序坏了）。
    if (paidStop != null) return TaskResult.ok('未扫荡：$paidStop');
    return TaskResult.fail('扫荡失败${lastErr == null ? '' : '：$lastErr'}');
  }
  final stop = paidStop != null
      ? '（$paidStop）'
      : (ctx.aborted ? '（背包满中止）' : '');
  final fail = ok < times && lastErr != null && paidStop == null && !ctx.aborted
      ? ' · 失败：$lastErr'
      : '';
  final gain = gainedText == null ? '' : ' · 领 $gainedText';
  return TaskResult.ok('扫荡 $ok/$times 轮$stop$fail$gain');
}

/// 扫荡回包里**新的 `passNum`**（`dungeon.passNum`）；回包没带就保持 [fallback]。
///
/// 为什么必须取：扫荡是「打一次、`passNum` +1」的流水账，第二发仍带旧值会被服务端
/// 当成重复提交（真服实测 `500 重复请求请稍后再试2`，见 `tool/probe_sweep_gap.dart`）。
/// 官方客户端同样以 `LevelModelManager.recordVo.passNum` 为准（`FuLuShouProxy.as:17-25`）。
int sweepPassNumOf(Object? resp, int fallback) {
  if (resp is! Map) return fallback;
  final dun = resp['dungeon'];
  if (dun is! Map) return fallback;
  final p = dun['passNum'];
  return p == null ? fallback : asInt(p, orElse: fallback);
}
