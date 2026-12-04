import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/core/logger.dart';
import 'package:zm5/tasks/service/rate_limit.dart';
import 'package:zm5/tasks/task.dart';

/// 跨玩法共用的**限流退避** + **扫荡节奏器**（`tasks/service/rate_limit.dart`）。
///
/// 规矩：**只有**服务端回「限流类」文案（[isThrottled]：频繁 / 重复请求 / 稍后）才退避重试，
/// 其它错误一律不重试（P1 的唯一例外）；退避固定 [kRateLimitWait]（5 秒）、
/// 上限 [kRateLimitRetries]（3 次）。
///
/// 扫荡节奏器 [SweepPacer] 负责**跨任务**的最小间隔 [kSweepGap]（bug#2）。
void main() {
  // 扫荡节奏器是**进程级**状态（跨任务共用）：每个用例从「本进程还没扫荡过」开始，
  // 否则上一个用例留下的时刻会让这一条多等 3 秒（随机红）。
  setUp(sweepPacer.resetForTest);

  TaskContext ctx({
    required Future<Object?> Function(String, Object?) onRequest,
    List<Duration>? waits,
    List<String>? calls,
  }) =>
      TaskContext(
        onRequest: (route, body) async {
          calls?.add(route);
          return onRequest(route, body);
        },
        sleep: (d) async => waits?.add(d),
        log: Logger()..minLevel = LogLevel.error,
      );

  const busy = <String, Object?>{'code': 500, 'error': '请勿频繁请求'};
  const ok = <String, Object?>{'code': 200};

  group('限流判定与常量', () {
    test('退避固定 5 秒、重试上限 3 次（用户拍板；参考实现用 3 秒）', () {
      expect(kRateLimitWait, const Duration(seconds: 5));
      expect(kRateLimitRetries, 3);
    });

    test('isThrottled：频繁 / 重复请求 / 稍后 都算限流；认不出 → false（不猜）', () {
      // 三类文案同归一类（依据 `tool/probe_sweep_gap.dart::_isThrottle`）。
      expect(isThrottled(busy), isTrue);
      expect(isThrottled(const <String, Object?>{'error': '重复请求请稍后再试2'}), isTrue);
      expect(isThrottled(const <String, Object?>{'error': '请稍后再试'}), isTrue);
      // 非限流类（资源 / 前置问题）→ false。
      expect(isThrottled(const <String, Object?>{'error': '道具不足'}), isFalse);
      expect(isThrottled(const <String, Object?>{'error': '次数已用完'}), isFalse);
      expect(isThrottled(const <String, Object?>{'code': 200}), isFalse);
      expect(isThrottled(null), isFalse);
      // 历史名与之一致（不许留两套口径）。
      expect(isRateLimited(const <String, Object?>{'error': '重复请求请稍后再试2'}), isTrue);
    });
  });

  group('requestWithBusyRetry', () {
    test('「重复请求请稍后再试」也退避 5 秒重试：发 2 次、结果 200', () async {
      var n = 0;
      final waits = <Duration>[];
      final resp = await requestWithBusyRetry(
        ctx(waits: waits, onRequest: (r, b) async {
          n++;
          return n == 1
              ? <String, Object?>{'code': 500, 'error': '重复请求请稍后再试'}
              : ok;
        }),
        'scene.copyHandler.sweep',
        null,
      );
      expect(n, 2, reason: '限流类才重试 → 第 2 次成功就停');
      expect(resp, ok);
      expect(waits, const <Duration>[Duration(seconds: 5)]);
    });
    test('非「频繁」错误**一律不重试**（只发一次，原样返回）', () async {
      var n = 0;
      final resp = await requestWithBusyRetry(
        ctx(onRequest: (r, b) async {
          n++;
          return <String, Object?>{'code': 500, 'error': '次数已用完'};
        }),
        'scene.x.beginArenaBattle',
        null,
      );
      expect(n, 1);
      expect(resp, <String, Object?>{'code': 500, 'error': '次数已用完'});
    });

    test('成功（非频繁）也不重试', () async {
      var n = 0;
      await requestWithBusyRetry(
        ctx(onRequest: (r, b) async {
          n++;
          return ok;
        }),
        'scene.x.beginArenaBattle',
        null,
      );
      expect(n, 1);
    });

    test('首次「频繁」→ 等 5 秒重试一次，成功；限流那次不算失败', () async {
      var n = 0;
      final waits = <Duration>[];
      final c = ctx(
        waits: waits,
        onRequest: (r, b) async => (++n == 1) ? busy : ok,
      );
      final resp = await requestWithBusyRetry(c, 'scene.x.endArenaBattle', null);
      expect(n, 2);
      expect(resp, ok);
      expect(waits, const <Duration>[Duration(seconds: 5)]);
      expect(c.failures, isEmpty);
    });

    test('一直「频繁」→ 上限 3 次就用尽（共 4 次调用），返回最后一次回包', () async {
      var n = 0;
      final waits = <Duration>[];
      final resp = await requestWithBusyRetry(
        ctx(waits: waits, onRequest: (r, b) async {
          n++;
          return busy;
        }),
        'scene.x.endArenaBattle',
        null,
      );
      expect(n, kRateLimitRetries + 1);
      expect(waits, const <Duration>[
        Duration(seconds: 5),
        Duration(seconds: 5),
        Duration(seconds: 5),
      ]);
      // 用尽仍失败 → 返回最后一次回包（调用方按原语义处理）。
      expect(resp, busy);
    });
  });

  group('callWithThrottle（等间隔 + 限流退避，复用同一实现）', () {
    test('先等 gap，再对「频繁」退避 5 秒', () async {
      var n = 0;
      final waits = <Duration>[];
      final c = ctx(
        waits: waits,
        onRequest: (r, b) async => (++n == 1) ? busy : ok,
      );
      final resp =
          await callWithThrottle(c, 'scene.x.beginArenaBattle', null, gap: const Duration(seconds: 20));
      expect(resp, ok);
      // 顺序：先 gap（20s），再限流退避（5s）。
      expect(waits, const <Duration>[Duration(seconds: 20), Duration(seconds: 5)]);
      expect(n, 2);
    });

    test('gap = 0 → 不等间隔（轮内连发）', () async {
      final waits = <Duration>[];
      await callWithThrottle(
        ctx(waits: waits, onRequest: (r, b) async => ok),
        'scene.x.beginArenaBattle',
        null,
        gap: Duration.zero,
      );
      expect(waits, isEmpty);
    });
  });

  group('SweepPacer（跨任务的扫荡节奏；假时钟 → 完全不真等）', () {
    TaskContext pacerCtx(List<Duration> waits) => TaskContext(
          onRequest: (r, b) async => ok,
          sleep: (d) async => waits.add(d),
          log: Logger()..minLevel = LogLevel.error,
        );

    test('kSweepGap = 3 秒（与任务内下限 kSweepMinIntervalSec 同值）', () {
      expect(kSweepGap, const Duration(seconds: 3));
    });

    test('本进程还没扫荡过 → 不等；过 1 秒就发 → 只补 2 秒差额', () async {
      var now = DateTime(2026, 10, 25, 9);
      final pacer = SweepPacer(now: () => now);
      final waits = <Duration>[];
      final c = pacerCtx(waits);

      await pacer.wait(c);
      expect(waits, isEmpty, reason: '第一发不必等');

      pacer.markSent(pacer.now());
      now = now.add(const Duration(seconds: 1));
      await pacer.wait(c);
      expect(waits, const <Duration>[Duration(seconds: 2)], reason: '3 秒 − 已过 1 秒');

      // 等够了（距上次 4 秒）→ 不再补。
      now = now.add(const Duration(seconds: 3));
      await pacer.wait(c);
      expect(waits, hasLength(1));
    });

    test('resetForTest 清掉上次时刻（每个用例 / 每轮测试从零开始）', () async {
      final now = DateTime(2026, 10, 25, 9);
      final pacer = SweepPacer(now: () => now);
      final waits = <Duration>[];
      final c = pacerCtx(waits);
      pacer.markSent(pacer.now());
      pacer.resetForTest();
      await pacer.wait(c);
      expect(waits, isEmpty);
    });

    test('时钟往回拨（差额 > 3 秒）也不会一直等：只在差额为正时补等', () async {
      final now = DateTime(2026, 10, 25, 9);
      final pacer = SweepPacer(now: () => now);
      final waits = <Duration>[];
      pacer.markSent(now.add(const Duration(seconds: 10))); // 上次「更晚」→ 差额为负
      await pacer.wait(pacerCtx(waits));
      expect(waits, isEmpty);
    });
  });
}
