import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/transport/endpoints.dart';
import 'package:zm5/transport/gate_pacer.dart';

void main() {
  test('首次直接放行；不足 350ms 补等差额；超过则立刻放行', () async {
    var now = DateTime(2026, 11, 1, 10, 0, 0);
    final slept = <Duration>[];
    final pacer = GatePacer(
      now: () => now,
      sleep: (d) async {
        slept.add(d);
        now = now.add(d);
      },
    );

    await pacer.wait();
    expect(slept, isEmpty);

    now = now.add(const Duration(milliseconds: 100));
    await pacer.wait();
    expect(slept, <Duration>[
      gateAttemptGap - const Duration(milliseconds: 100),
    ]);

    now = now.add(const Duration(seconds: 1));
    await pacer.wait();
    expect(slept, hasLength(1), reason: '间隔已够，不该再多等');
  });

  test('默认间隔是 350ms（多账号同时上线错开）', () {
    expect(GatePacer().minGap, const Duration(milliseconds: 350));
  });

  test('resetForTest 后重新从「没有上一次」开始', () async {
    final now = DateTime(2026, 11, 1, 10, 0, 0);
    final slept = <Duration>[];
    final pacer = GatePacer(
      now: () => now,
      sleep: (d) async => slept.add(d),
    );
    await pacer.wait();
    pacer.resetForTest();
    await pacer.wait();
    expect(slept, isEmpty);
  });
}
