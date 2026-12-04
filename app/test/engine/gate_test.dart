import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/core/clock.dart';
import 'package:zm5/core/logger.dart';
import 'package:zm5/domain/ticket.dart';
import 'package:zm5/engine/gate.dart';

/// 测试用的可记录发送器。
class _Rec {
  final List<String> sent = <String>[];
  int calls = 0;

  /// 可配置回包（默认 `{code:200}`），用来喂 consume/give 增量。
  Object? resp;

  Future<Object?> call(String route, Object? body) async {
    calls++;
    sent.add(route);
    return resp ?? <String, Object?>{'code': 200, 'route': route};
  }
}

class _Admission implements SpendAdmission {
  _Admission({this.decision = const SpendDecision.allow()});

  SpendDecision decision;
  final List<String> beforeRoutes = <String>[];
  final List<String> afterRoutes = <String>[];
  Object? afterBody;
  SpendReservation? afterReservation;
  Object? afterResp;
  bool afterCalled = false;
  bool throwBefore = false;

  @override
  Future<SpendDecision> before(String route, Object? body) async {
    beforeRoutes.add(route);
    if (throwBefore) throw StateError('admission down');
    return decision;
  }

  @override
  void after(
    String route,
    Object? body,
    SpendReservation? reservation,
    Object? resp,
  ) {
    afterCalled = true;
    afterRoutes.add(route);
    afterBody = body;
    afterReservation = reservation;
    afterResp = resp;
  }
}

RequestGate _gate(_Rec rec, {Clock? clock, GuardRules? guard}) => RequestGate(
      send: rec.call,
      log: Logger()..minLevel = LogLevel.error,
      clock: clock ?? FakeClock(DateTime(2026, 9, 30, 10)),
      guard: guard ?? GuardRules.empty,
      dailyLimit: 5,
      minIntervalMs: 0,
    );

void main() {
  group('RequestGate', () {
    test('共享计数：同一账号跨闸门累计（跨执行 / 跨存档都算在同一天账上）', () async {
      final c = DailyCounters();
      final rec = _Rec();
      final g1 = RequestGate(
        send: rec.call,
        log: Logger()..minLevel = LogLevel.error,
        clock: FakeClock(DateTime(2026, 9, 30, 10)),
        dailyLimit: 3,
        minIntervalMs: 0,
        counters: c,
      );
      final g2 = RequestGate(
        send: rec.call,
        log: Logger()..minLevel = LogLevel.error,
        clock: FakeClock(DateTime(2026, 9, 30, 11)),
        dailyLimit: 3,
        minIntervalMs: 0,
        counters: c,
      );
      for (var i = 0; i < 3; i++) {
        await g1.request('a.b.c', null);
      }
      expect(rec.calls, 3);
      final r = await g2.request('a.b.c', null);
      expect(rec.calls, 3, reason: '第二个闸门不许绕过今日上限再发');
      expect((r as Map)['code'], 503);
    });

    test('跨天归零：换一天后计数从头开始', () async {
      final c = DailyCounters();
      final rec = _Rec();
      final clock = FakeClock(DateTime(2026, 9, 30, 23));
      final g = RequestGate(
        send: rec.call,
        log: Logger()..minLevel = LogLevel.error,
        clock: clock,
        dailyLimit: 2,
        minIntervalMs: 0,
        counters: c,
      );
      await g.request('a.b.c', null);
      await g.request('a.b.c', null);
      expect(rec.calls, 2);
      clock.set(DateTime(2026, 10, 1, 1)); // 跨到次日
      final r = await g.request('a.b.c', null);
      expect((r as Map)['code'], 200, reason: '新的一天应重新放行');
      expect(rec.calls, 3);
    });

    test('正常发包会计数', () async {
      final rec = _Rec();
      final g = _gate(rec);
      await g.request('a.b.c', null);
      await g.request('a.b.c', null);
      expect(rec.calls, 2);
      expect(g.sentToday, 2);
    });

    test('危险路由被拦截且不发包', () async {
      final rec = _Rec();
      final g = _gate(
        rec,
        guard: GuardRules(
          spendTicket: {'scene.x.y'},
          notes: {'scene.x.y': '花点券'},
        ),
      );
      final r = await g.request('scene.x.y', null);
      expect(rec.calls, 0);
      expect(r, containsPair('gate', true));
      expect(g.tripped, isFalse);
    });

    test('到达上限后熔断：不再发包 + tripped', () async {
      final rec = _Rec();
      final g = _gate(rec); // dailyLimit = 5
      for (var i = 0; i < 5; i++) {
        await g.request('a.b.c', null);
      }
      expect(g.tripped, isFalse);
      final r = await g.request('a.b.c', null);
      expect(g.tripped, isTrue);
      expect(rec.calls, 5, reason: '第 6 次不该真发出去');
      expect(r, containsPair('gate', true));

      // 之后一律短路
      final r2 = await g.request('a.b.c', null);
      expect(rec.calls, 5);
      expect(r2, containsPair('gate', true));
      expect(g.announceTrip(), isTrue);
      expect(g.announceTrip(), isFalse, reason: '只告警一次');
    });

    test('跨天清零熔断与计数', () async {
      final rec = _Rec();
      final clock = FakeClock(DateTime(2026, 9, 30, 10));
      final g = _gate(rec, clock: clock);
      for (var i = 0; i < 5; i++) {
        await g.request('a.b.c', null);
      }
      await g.request('a.b.c', null); // 第 6 次触发熔断
      expect(g.tripped, isTrue);
      expect(rec.calls, 5);

      clock.set(DateTime(2026, 10, 1, 0, 1));
      await g.request('a.b.c', null);
      expect(g.tripped, isFalse);
      expect(g.sentToday, 1);
      expect(rec.calls, 6);
    });

    test('限流：两次请求之间至少隔 minIntervalMs', () async {
      final rec = _Rec();
      final g = RequestGate(
        send: rec.call,
        log: Logger()..minLevel = LogLevel.error,
        clock: FakeClock(DateTime(2026, 9, 30, 10)),
        dailyLimit: 100,
        minIntervalMs: 40,
      );
      final sw = Stopwatch()..start();
      await g.request('a', null);
      await g.request('a', null);
      await g.request('a', null);
      sw.stop();
      expect(sw.elapsedMilliseconds, greaterThanOrEqualTo(60));
      expect(rec.calls, 3);
    });

    test('发送失败也计数并原样抛出（不重试）', () async {
      var calls = 0;
      final g = RequestGate(
        send: (r, b) async {
          calls++;
          throw Exception('boom');
        },
        log: Logger()..minLevel = LogLevel.error,
        clock: FakeClock(DateTime(2026, 9, 30, 10)),
        dailyLimit: 10,
        minIntervalMs: 0,
      );
      await expectLater(g.request('a', null), throwsException);
      expect(calls, 1, reason: '绝不重试');
      expect(g.sentToday, 1);
    });
  });

  group('点券保护（P5-Q4B：回包增量，不再每步 entry）', () {
    test('consume 的 ticket 立即累计 → 超限置 ticketExceeded', () async {
      final rec = _Rec()
        ..resp = <String, Object?>{
          'code': 200,
          'consume': [
            {'type': 'coin', 'subType': 'ticket', 'count': 6},
          ],
        };
      final g = _gate(rec)..ticketLimit = 10;
      await g.request('a.b.c', null);
      expect(g.ticketSpentToday, 6);
      expect(g.ticketExceeded, isFalse);
      await g.request('a.b.c', null);
      expect(g.ticketSpentToday, 12);
      expect(g.ticketExceeded, isTrue);
    });

    test('超限 = 硬熔断：后面的包一包都不发（2026-10-25 修「点券没拦住」）', () async {
      final rec = _Rec()
        ..resp = <String, Object?>{
          'code': 200,
          'consume': [
            {'type': 'coin', 'subType': 'ticket', 'count': 11},
          ],
        };
      final g = _gate(rec)..ticketLimit = 10;
      await g.request('a.b.c', null);
      expect(g.ticketExceeded, isTrue);
      expect(g.tripped, isTrue, reason: '超限要熔断，不能只打一行日志继续跑');

      final before = rec.calls;
      final r = await g.request('a.b.c', null);
      expect(rec.calls, before, reason: '熔断后这一包不该发出去');
      expect((r as Map)['gate'], isTrue);
    });

    // 2026-10-25 用户定稿：点券只有一份判断 —— 「允许消耗多少」。
    // `0` = 不使用点券（任何扣费都是意外，当场熔断）；`< 0` = 不限制（探针路径）。
    test('ticketLimit=0（不使用点券）：一笔消耗立刻累计并熔断', () async {
      final rec = _Rec()
        ..resp = <String, Object?>{
          'code': 500,
          'consume': [
            {'type': 'coin', 'subType': 'ticket', 'count': 6},
          ],
        };
      final g = _gate(rec)..ticketLimit = 10;
      await g.request('a.b.c', null);
      expect(g.ticketSpentToday, 0, reason: '失败回包不累计（中央总闸）');

      final rec2 = _Rec()
        ..resp = <String, Object?>{
          'code': 200,
          'consume': [
            {'type': 'coin', 'subType': 'ticket', 'count': 6},
          ],
        };
      final g2 = _gate(rec2)..ticketLimit = 0;
      await g2.request('a.b.c', null);
      expect(g2.ticketSpentToday, 6, reason: '0 = 一分都不许花，但花出去的要记账');
      expect(g2.ticketExceeded, isTrue, reason: '任何扣费都超了「允许 0」');
      expect(g2.tripped, isTrue, reason: '不使用点券策略下扣费 = 立刻熔断');
    });

    test('ticketLimit<0（不限制）：零开销，累计也不熔断', () async {
      final rec = _Rec()
        ..resp = <String, Object?>{
          'code': 200,
          'consume': [
            {'type': 'coin', 'subType': 'ticket', 'count': 6},
          ],
        };
      final g = _gate(rec)..ticketLimit = -1;
      await g.request('a.b.c', null);
      expect(g.ticketSpentToday, 0, reason: '不限制 = 连账都不记（零开销）');
      expect(g.ticketExceeded, isFalse);
      expect(g.tripped, isFalse);
    });

    test('默认构造 ticketLimit=-1（不限制）：探针 / 旧单测零改动', () async {
      final g = _gate(_Rec());
      expect(g.ticketLimit, -1);
      expect(g.ticketExceeded, isFalse);
    });

    test('onResponse 只在真发包成功后调（拦截不调）', () async {
      final rec = _Rec();
      final g = _gate(rec);
      final seen = <String>[];
      g.onResponse = (route, body, resp) => seen.add(route);
      await g.request('a.b.c', null);
      expect(seen, ['a.b.c']);

      // 危险路由被拦 → 回包不算"成功"，不进镜像
      final blocked = _gate(
        rec,
        guard: GuardRules(spendTicket: {'x.y.z'}, notes: {'x.y.z': '花点券'}),
      );
      final seen2 = <String>[];
      blocked.onResponse = (route, body, resp) => seen2.add(route);
      await blocked.request('x.y.z', null);
      expect(seen2, isEmpty, reason: '被拦截的请求不进镜像');
    });
  });

  group('点券准入（SpendAdmission）', () {
    test('blocked 时不发包，也不调 onResponse / after', () async {
      final rec = _Rec();
      final admission = _Admission(
        decision: const SpendDecision.block('今日免费次数已用完'),
      );
      final g = RequestGate(
        send: rec.call,
        log: Logger()..minLevel = LogLevel.error,
        clock: FakeClock(DateTime(2026, 9, 30, 10)),
        dailyLimit: 100,
        minIntervalMs: 0,
        spendAdmission: admission,
      );
      var mirrored = 0;
      g.onResponse = (route, body, resp) => mirrored++;

      final r = await g.request('scene.copyHandler.createSinglePlayerCopy',
          <String, Object?>{'mid': 30060});
      expect(rec.calls, 0, reason: '准入失败必须一包都不发');
      expect(mirrored, 0);
      expect(admission.afterCalled, isFalse);
      expect((r as Map)['gate'], isTrue);
      expect(admission.beforeRoutes, ['scene.copyHandler.createSinglePlayerCopy']);
    });

    test('allow 时带回 body / 预扣，并调用 after(resp)', () async {
      final rec = _Rec()..resp = <String, Object?>{'code': 200};
      const reservation = SpendReservation(
        route: 'scene.copyHandler.copyBuyCount',
        cost: 100,
      );
      final admission = _Admission(
        decision: const SpendDecision.allow(reservation: reservation),
      );
      final g = RequestGate(
        send: rec.call,
        log: Logger()..minLevel = LogLevel.error,
        clock: FakeClock(DateTime(2026, 9, 30, 10)),
        dailyLimit: 100,
        minIntervalMs: 0,
        spendAdmission: admission,
      );

      final body = <String, Object?>{'id': 30060};
      final r = await g.request('scene.copyHandler.copyBuyCount', body);
      expect((r as Map)['code'], 200);
      expect(admission.afterCalled, isTrue);
      expect(admission.afterBody, same(body));
      expect(admission.afterReservation, same(reservation));
      expect(admission.afterResp, isNotNull);
    });

    test('guard 的收费路由在准入存在时可被预算模式放行；不可逆仍硬拦', () async {
      final rec = _Rec();
      final admission = _Admission();
      final guard = GuardRules(
        spendTicket: {'scene.x.paid'},
        irreversible: {'scene.x.delete'},
      );
      final g = RequestGate(
        send: rec.call,
        log: Logger()..minLevel = LogLevel.error,
        clock: FakeClock(DateTime(2026, 9, 30, 10)),
        dailyLimit: 100,
        minIntervalMs: 0,
        guard: guard,
        spendAdmission: admission,
      );

      await g.request('scene.x.paid', null);
      expect(rec.calls, 1, reason: '有准入层时由它判断，不再一刀切');
      await g.request('scene.x.delete', null);
      expect(rec.calls, 1, reason: '不可逆永远拦');
    });

    test('准入检查抛错 → 阻止发包', () async {
      final rec = _Rec();
      final admission = _Admission()..throwBefore = true;
      final g = RequestGate(
        send: rec.call,
        log: Logger()..minLevel = LogLevel.error,
        clock: FakeClock(DateTime(2026, 9, 30, 10)),
        dailyLimit: 100,
        minIntervalMs: 0,
        spendAdmission: admission,
      );
      final r = await g.request('scene.copyHandler.createSinglePlayerCopy', null);
      expect(rec.calls, 0);
      expect((r as Map)['gate'], isTrue);
    });

    test('发送失败 → after(null) 释放预扣', () async {
      final admission = _Admission(
        decision: const SpendDecision.allow(
          reservation: SpendReservation(route: 'x', cost: 100),
        ),
      );
      final g = RequestGate(
        send: (r, b) async => throw Exception('timeout'),
        log: Logger()..minLevel = LogLevel.error,
        clock: FakeClock(DateTime(2026, 9, 30, 10)),
        dailyLimit: 100,
        minIntervalMs: 0,
        spendAdmission: admission,
      );
      await expectLater(g.request('x', null), throwsException);
      expect(admission.afterCalled, isTrue);
      expect(admission.afterResp, isNull);
    });
  });

  group('GuardRules', () {
    test('分类与说明', () {
      const g = GuardRules(
        spendTicket: {'a.b'},
        irreversible: {'c.d'},
        notes: {'a.b': '补签'},
      );
      expect(g.categoryOf('a.b'), 'spendTicket');
      expect(g.categoryOf('c.d'), 'irreversible');
      expect(g.categoryOf('x.y'), isNull);
      expect(g.isGuarded('a.b'), isTrue);
      expect(g.noteOf('a.b'), '补签');
      expect(g.noteOf('c.d'), '危险操作');
    });

    test('从 json 反序列化', () {
      final g = GuardRules.fromJson(<String, Object?>{
        'spendTicket': ['a'],
        'irreversible': ['b'],
        'notes': <String, Object?>{'a': 'x'},
      });
      expect(g.spendTicket, {'a'});
      expect(g.irreversible, {'b'});
      expect(g.noteOf('a'), 'x');
    });
  });
}
