import '../task.dart';

/// **跨玩法共用的请求节流**（竞技场 / 斗宠大会 / 龙宫寻宝共用这一处实现）。
///
/// 原 [callWithThrottle] 是**逻辑收口**（三个玩法都走它，**不再有第二份**）——
/// 但**间隔按任务各自给**：每个玩法有自己的常量（[kArenaGap] / [kPetArenaGap] /
/// [kDragonGap]），调 [callWithThrottle] 时各自传进去（用户拍板：**不共用一个兜三个的值**）。
///
/// ## 各任务的间隔常量（两次调用之间至少隔这么久）
///
/// 目的：服务端会把**连发**当成异常节奏，回 `500 请勿频繁请求`（限流）。
/// 间隔值 = **两次「真正执行」之间要隔多久**，各自的实测依据与取值见各常量注释。
///
/// **限流退避重试**收口在 [requestWithBusyRetry]（**只对「限流类」回包退避重试**，
/// 见 [isThrottled]）：[callWithThrottle] 在「等间隔」之后复用它；这只是给
/// 「间隔没卡准 / 偶发瞬时限流」的保险，不代表间隔可以随便小。

/// **竞技场**（`Challenge id=1`）每场开打之间的间隔。
///
/// 实测依据（2026-10-20，`tool/probe_arena_gap.dart` 真打 + **逐包时间戳**，账号 `test`）：
/// 限流**只挂在「开战」(`beginArenaBattle`) 上**，判据 = **距上一次成功开战 ≥ 10 秒**
/// （**不是**「距上一次 `end`」）：
/// * 1 秒连发（begin → +1s end → +1s begin → +1s begin …）：第 2 次起连续 8 次被拒
///   「请勿频繁请求」，到 `begin→begin = 10.96 秒` 那次才通过；
/// * 区分实验（`begin→begin = 16.25 秒`、但 `end→begin` 只有 `1.11 秒`）→ **通过**
///   ⇒ 服务端盯的是 `begin→begin`，不是 `end→begin`；
/// * **被拒的开战不重置计时、不扣场次**（计时只从「上一次成功开战」起算）；
/// * `endArenaBattle` **不受这个限流**（紧跟 begin 1.1 秒发出的 end 全 `200`）。
///
/// ⇒ 阈值 `T ≈ 10 秒`，而**一场的进图时长**（[kArenaFightSec] = 15±3，最小 12 秒）
/// 本身已吃掉大半 → 这里只要 1 秒缓冲：`12 + 1 = 13 ≥ 10` 稳过。依据见
/// `docs/DEVIATIONS.md`。
const Duration kArenaGap = Duration(seconds: 1);

/// **斗宠大会**（`Challenge id=2`）每场开打之间的间隔（**与竞技场各自独立**，不共用）。
///
/// 实测（2026-10-20，同一探针 `--kind pet`）：1 秒连发时第 2 次起连续 7 次被拒，
/// 到 `begin→begin = 10.01 秒` 那次通过 → 阈值与竞技场**同量级（≈10 秒）**、
/// 同一套 `beginArenaBattle` 开战路由族。同样取 1 秒（进图时长 15±3 已抵消大半）。
const Duration kPetArenaGap = Duration(seconds: 1);

/// **龙宫寻宝**（`Activity 2044`）每两次掷骰（`goNext`）之间的间隔。
///
/// 实测依据（2026-10-15，`tool/dragon_rate_probe.dart` 真打，账号 `test1` / `test2`）：
/// 先领奖、`--force-rolls` 直接探骰子（进档快照不显示骰子、领奖回包不带背包）——
/// **2/3 秒档（test1 · 4 骰）与 1 秒档（test2 · 3 骰）连掷均全通过、无「频繁」**
/// → **能通过的最小间隔 `T ≤ 1 秒`**（更小档未测）。取法 = `T + 2 秒`（用户口径）
/// → **3 秒**。依据见 `docs/DEV.md §0#11`。
const Duration kDragonGap = Duration(seconds: 3);

/// 遇服务端「请勿频繁请求」时的**退避等待**与**重试次数上限**（见 [requestWithBusyRetry]）。
///
/// 参考 `ref/zm5-assistant/daily_auto.py:464-472`：最多重试 10 次、每次等 3 秒（约 30 秒）。
/// 用户 2026-10-16 拍板：退避**固定 5 秒**（参考实现用 3 秒，我们取 5）、上限收窄成 **3 次**
/// —— 够穿一次瞬时限流，又不至于让「一键日常」被一个限流拖太久。
const Duration kRateLimitWait = Duration(seconds: 5);
const int kRateLimitRetries = 3;

/// 发一条请求；**只有**服务端回「限流类」错误（[isThrottled]：频繁 / 重复请求 / 稍后）
/// 才**退避后有限次重试**，**其它任何失败一律不重试**（原样返回，调用方照 P1 记失败继续）。
///
/// ⚠️ 这是 **P1「步骤不重试」的唯一例外**（登记 `docs/DEV.md §0` 行为差异 #11）：
/// 限流是**环境条件**（服务端此刻不接包），不是这一步做错了 —— 原地等一下再发结果不变，
/// 参考实现同样这么做。
///
/// 每次重试前等 [kRateLimitWait]（5 秒）；最多重试 [kRateLimitRetries]（3）次。
/// 用尽仍被限流 → **返回最后一次回包**，调用方按原有语义处理：例如 `endArenaBattle`
/// 最终失败仍是「这一场已白扣 → 立即停手」，**绝不因重试把更多场次烧掉**。
///
/// 这是**共享收口**（单一实现）：[callWithThrottle] 在「等间隔」之后复用它；
/// 别处若要「遇到限流才退避重试」也直接调它，**别另写一份**。
Future<Object?> requestWithBusyRetry(
  TaskContext ctx,
  String route,
  Object? body,
) async {
  for (var i = 0; ; i++) {
    final before = ctx.failures.length;
    final resp = await call(ctx, route, body);
    if (!isThrottled(resp) || i >= kRateLimitRetries) return resp;
    // 这次失败是**限流**，不是步骤失败 → 从失败清单里撤掉（别让汇总多一条「失败 1 项」）。
    if (ctx.failures.length > before) ctx.failures.removeLast();
    ctx.log.warn(
      'task',
      '请求过频，等 ${kRateLimitWait.inSeconds}s 后重试'
      '（第 ${i + 1}/$kRateLimitRetries 次）',
    );
    await ctx.wait(kRateLimitWait);
  }
}

/// 发一条请求，**两次调用之间至少隔 [gap]**（在发之前先等 [gap]），
/// 再按 [requestWithBusyRetry] 对「限流」退避重试（**其它失败不重试**）。
///
/// [gap] = 这次调用相对**上一次调用**至少要隔的时长（**由各任务自己传**，见
/// [kArenaGap] / [kPetArenaGap] / [kDragonGap]）：**每轮首个包 / 轮内连发传
/// [Duration.zero]**（本来就不需要额外等待，如实为模拟战斗 / 答题的连续动作）。
Future<Object?> callWithThrottle(
  TaskContext ctx,
  String route,
  Object? body, {
  required Duration gap,
}) async {
  if (gap > Duration.zero) await ctx.wait(gap);
  return requestWithBusyRetry(ctx, route, body);
}

/// 回包是不是「被限流 / 被当成重复请求」（服务端此刻不接包，等一下再发结果不变）？
///
/// 三类文案**归成同一类**，依据 = 2026-10-23 扫荡探针的实测分类
/// （`app/tool/probe_sweep_gap.dart::_isThrottle`，同一份口径）：
/// * 「频繁」—— 竞技场 / 斗宠开战连发（`500 请勿频繁请求`）；
/// * 「重复请求」—— 扫荡拿旧 `passNum` 连发（`500 重复请求请稍后再试2`）；
/// * 「稍后」—— 上面两句的尾巴（单发「请稍后再试」也按限流算）。
///
/// 为什么要一起认：原先只认「频繁」，扫荡撞上的「重复请求请稍后再试」**一次重试都不触发**
/// → 直接落进调用方的失败分支（福禄寿还会被误判成「本周未解锁速通」）。
///
/// 认不出 → false（**不猜**，照常当普通失败处理）。
bool isThrottled(Object? resp) {
  final err = resp is Map ? '${resp['error'] ?? ''}' : '';
  return err.contains('频繁') || err.contains('重复请求') || err.contains('稍后');
}

/// 历史名，等价于 [isThrottled]（2026-10-25 起也认「重复请求 / 稍后」）。
bool isRateLimited(Object? resp) => isThrottled(resp);

/// **同一进程内两次扫荡请求之间的最小间隔**（跨任务、跨方案都算：
/// 福星 → 禄星、刷图扫荡 → 福禄寿，同一套扫荡路由族）。
///
/// 为什么要有它：间隔原先只作用在**同一个任务的两轮之间**（`if (i > 0)`），
/// 任务与任务之间是**零间隔** —— 福星扫完，禄星第一发约 0.2 秒就出去，
/// 只剩引擎那 200ms 全局兜底 → 被服务端当成重复请求（`500 重复请求请稍后再试`）。
///
/// 取值 = 任务内下限 `kSweepMinIntervalSec`（`service/fight_time.dart`）同值 3 秒：
/// 两头用一把尺子，任务内等够了这里几乎不补，任务之间靠它兜底。
const Duration kSweepGap = Duration(seconds: 3);

/// **进程级扫荡节奏器**：只做一件事 —— 两次扫荡请求之间至少隔 [kSweepGap]。
///
/// 单例 [sweepPacer] 被扫荡的两个调用点共用（`dungeon_run_sweep.dart` 每轮、
/// `fu_lu_shou.dart` 的速通分支每轮）→「跨任务」自动成立：上一个任务最后一次扫荡的
/// 时刻记在这里，下一个任务的第一发会先补够差额。
///
/// 用法：**发之前** `await sweepPacer.wait(ctx)`；**发完**（成功失败都算，包已经出去了）
/// `sweepPacer.markSent(sweepPacer.now())`。
class SweepPacer {
  /// [now] 可注入：生产默认 `DateTime.now`；单测传真时钟的替身 → 完全不真等。
  SweepPacer({DateTime Function()? now}) : _now = now ?? DateTime.now;

  DateTime Function() _now;

  /// 上一次**真的发出**扫荡请求的时刻；null = 本进程还没扫荡过（第一发不必等）。
  DateTime? _lastSent;

  /// 当前时刻（= [SweepPacer] 用的那个时钟）。
  ///
  /// 记时刻请用它，**别在调用点直接写 `DateTime.now()`** —— 否则单测注入的假时钟对不上。
  DateTime now() => _now();

  /// **单测接缝**：换掉读时钟的方式（生产别用），配合 [resetForTest] 就完全确定。
  /// 这里不用 `@visibleForTesting`：tasks 层保持纯 Dart（不引 Flutter 依赖）。
  set nowForTest(DateTime Function() value) => _now = value;

  /// 距上次扫荡不足 [kSweepGap] → 补等差额；够了 / 还没扫荡过 → 不等。
  Future<void> wait(TaskContext ctx) async {
    final last = _lastSent;
    if (last == null) return;
    final elapsed = _now().difference(last);
    // 时钟往回拨（系统对时 / 注入的假钟）→ 当成"已隔够"，不能按负差额算出一个更长的等待。
    if (elapsed.isNegative) return;
    final gap = kSweepGap - elapsed;
    if (gap > Duration.zero) await ctx.wait(gap);
  }

  /// 记下「刚发出一次扫荡」的时刻（[at] 传 [now] 的返回值）。
  void markSent(DateTime at) => _lastSent = at;

  /// 清掉上次时刻**并把时钟还原成 `DateTime.now`**：单测每个用例都从
  /// 「本进程还没扫荡过、用真时钟」开始（防止上一个用例注入的假钟漏到下一个用例）。
  void resetForTest() {
    _lastSent = null;
    _now = DateTime.now;
  }
}

/// 全进程共用的扫荡节奏器（**唯一实例**，见 [SweepPacer]）。
final SweepPacer sweepPacer = SweepPacer();
