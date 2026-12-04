import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/core/clock.dart';
import 'package:zm5/services/automation_scheduler.dart';

class _FakeTimer implements Timer {
  _FakeTimer(this.delay, this._cb);

  final Duration delay;
  final void Function(Timer) _cb;
  bool _active = true;

  @override
  bool get isActive => _active;

  @override
  int get tick => 0;

  @override
  void cancel() => _active = false;

  void fire() {
    if (_active) {
      _active = false;
      _cb(this);
    }
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

void main() {
  test('单 Timer：按最早到期时间唤醒，超过 fallback 也只睡 fallback', () async {
    final clock = FakeClock(DateTime(2026, 10, 24, 10));
    _FakeTimer? timer;
    var fired = 0;
    final scheduler = AutomationScheduler(
      clock: clock,
      fallback: const Duration(seconds: 30),
      onFire: () async => fired++,
      timerFactory: (delay, cb) {
        timer = _FakeTimer(delay, cb);
        return timer!;
      },
    );

    scheduler.start();
    expect(timer!.delay, Duration.zero);

    scheduler.scheduleAt(clock.now().add(const Duration(seconds: 10)));
    expect(timer!.delay, const Duration(seconds: 10));

    scheduler.scheduleAt(clock.now().add(const Duration(hours: 1)));
    expect(timer!.delay, const Duration(seconds: 30));

    scheduler.wake();
    expect(timer!.delay, Duration.zero);

    timer!.fire();
    await Future<void>.delayed(Duration.zero);
    expect(fired, 1);
    scheduler.dispose();
  });

  test('秒级到期：按秒醒，不四舍五入到分钟', () async {
    final clock = FakeClock(DateTime(2026, 10, 24, 10, 0, 0));
    _FakeTimer? timer;
    final scheduler = AutomationScheduler(
      clock: clock,
      fallback: const Duration(seconds: 30),
      onFire: () async {},
      timerFactory: (delay, cb) {
        timer = _FakeTimer(delay, cb);
        return timer!;
      },
    );

    scheduler.start();
    scheduler.scheduleAt(DateTime(2026, 10, 24, 10, 0, 30));
    expect(timer!.delay, const Duration(seconds: 30));

    // 30 秒 fallback 仍然封顶：更远的秒级时间也只睡 30 秒再兜底检查。
    scheduler.scheduleAt(DateTime(2026, 10, 24, 10, 1, 30));
    expect(timer!.delay, const Duration(seconds: 30));

    scheduler.scheduleAt(DateTime(2026, 10, 24, 10, 0, 7));
    expect(timer!.delay, const Duration(seconds: 7));
    scheduler.dispose();
  });
}
