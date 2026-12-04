import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/engine/scheduler.dart';

void main() {
  group('Scheduler（账号并发闸）', () {
    test('limit = 3 时最多 3 个同时在跑', () async {
      final s = Scheduler(limit: 3);
      var running = 0;
      var peak = 0;

      Future<void> task() async {
        running++;
        if (running > peak) peak = running;
        await Future<void>.delayed(const Duration(milliseconds: 5));
        running--;
      }

      await Future.wait(List<Future<void>>.generate(12, (_) => s.guard(task)));
      expect(peak, 3);
      expect(s.running, 0);
      expect(s.waiting, 0);
    });

    test('limit = 1 时严格串行', () async {
      final s = Scheduler(limit: 1);
      final order = <int>[];
      await Future.wait(List<Future<void>>.generate(5, (i) async {
        await s.guard(() async {
          order.add(i);
          await Future<void>.delayed(const Duration(milliseconds: 1));
        });
      }));
      expect(order.length, 5);
      expect(s.running, 0);
    });

    test('body 抛异常也会释放名额', () async {
      final s = Scheduler(limit: 1);
      await expectLater(
        s.guard(() async => throw StateError('x')),
        throwsStateError,
      );
      expect(s.running, 0);
      final v = await s.guard(() async => 42);
      expect(v, 42);
    });

    test('等待队列会被逐个放行', () async {
      final s = Scheduler(limit: 1);
      final first = Completer<int>();
      final done = <int>[];

      final a = s.guard(() => first.future);
      final b = s.guard(() async {
        done.add(2);
        return 2;
      });
      final c = s.guard(() async {
        done.add(3);
        return 3;
      });

      expect(s.waiting, 2);
      first.complete(1);
      expect(await a, 1);
      expect(await b, 2);
      expect(await c, 3);
      expect(done, [2, 3]);
      expect(s.running, 0);
    });
  });
}
