import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/tasks/service/fight_time.dart';

/// 「进图时长 / 时间抖动」的公共口径（五处进图任务共用，见 `tasks/service/fight_time.dart`）。
///
/// 取值来源 = 各任务的参数（`clearSec` / `jitterSec`，缺键 → 各任务默认档）。
void main() {
  group('扫荡最小间隔', () {
    test('effectiveIntervalSec：扫荡至少 3 秒，普通任务原样', () {
      // 2026-10-25（bug#2）：下限从 2 秒抬到 3 秒，与跨任务节奏器 `kSweepGap` 同值。
      expect(kSweepMinIntervalSec, 3);
      // 边界：0 / 1 / 2 / 5
      expect(effectiveIntervalSec(0, sweep: true), 3);
      expect(effectiveIntervalSec(1, sweep: true), 3);
      expect(effectiveIntervalSec(2, sweep: true), 3);
      expect(effectiveIntervalSec(5, sweep: true), 5);
      // 非扫荡完全不动（0 = 不等、1 = 1 秒）
      expect(effectiveIntervalSec(0, sweep: false), 0);
      expect(effectiveIntervalSec(1, sweep: false), 1);
      expect(effectiveIntervalSec(5, sweep: false), 5);
    });

    test('fightIntervalParam 的 hint 只讲规则、不拼常量数值', () {
      final p = fightIntervalParam();
      expect(p.hint, contains('扫荡'));
      // 提示文案一律静态：秒数由代码常量管，写进文案会漂移（2026-11-08）。
      expect(p.hint, isNot(contains('$kSweepMinIntervalSec 秒')));
    });
  });

  group('刷图时间 · 抖动', () {
    test('抖动 0 → 恒定等于设定值', () {
      for (final r in <double>[0, 0.3, 0.99]) {
        expect(fightSleepSeconds(4, 0, r), 4);
      }
    });

    test('4±1 → 落在 [3,5]，两端都能取到', () {
      expect(fightSleepSeconds(4, 1, 0), 3);
      expect(fightSleepSeconds(4, 1, 0.99), 5);
      for (var i = 0; i <= 20; i++) {
        final v = fightSleepSeconds(4, 1, i / 20);
        expect(v, inInclusiveRange(3, 5));
      }
    });

    test('15±10 / 120±60 → 落在区间内，且两端都取得到', () {
      expect(fightSleepSeconds(15, 10, 0), 5);
      expect(fightSleepSeconds(15, 10, 0.999999), 25);
      expect(fightSleepSeconds(120, 60, 0), 60);
      expect(fightSleepSeconds(120, 60, 0.999999), 180);
      for (var i = 0; i <= 40; i++) {
        expect(fightSleepSeconds(120, 60, i / 40), inInclusiveRange(60, 180));
      }
    });

    test('下限钳到 ≥1 秒（抖动大于设定值也不会等到 0 秒）', () {
      expect(fightSleepSeconds(4, 30, 0), kFightSecMin);
      expect(fightSleepSeconds(1, 600, 0.2), kFightSecMin);
    });

    test('设定值 / 抖动越界 → 先钳到合法区间再抽', () {
      expect(fightSleepSeconds(99999, 0, 0.5), kFightSecMax);
      expect(fightSleepSeconds(0, 0, 0.5), kFightSecMin);
      expect(fightSleepSeconds(120, 99999, 0.999999), 120 + kJitterSecMax);
    });

    test('r 非有限值（NaN / Inf）→ 当 0 处理，不抛', () {
      expect(fightSleepSeconds(4, 1, double.nan), 3);
      expect(fightSleepSeconds(4, 1, double.infinity), 3);
    });
  });
}
