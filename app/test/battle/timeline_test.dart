import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/battle/timeline.dart';

void main() {
  test('按百分比展开 + 按时间排序；抖动有界', () {
    // rand 序列：第一次 0（= -100% 抖动），第二次 1（= +100%）。
    final seq = <double>[0, 1];
    var i = 0;
    double rand() => seq[i++ % seq.length];

    final tl = buildTimeline<int>(
      const [
        TimelineEntry<int>(1, 80, jitterPct: 10), // 80s ±10% → 第一次落在 72s
        TimelineEntry<int>(2, 20), // 20s
      ],
      100,
      rand: rand,
    );
    expect(tl.map((e) => e.value).toList(), <int>[2, 1]); // 20 在 80 前
    expect(tl[1].atSec, closeTo(72, 0.001));
  });

  test('无抖动时就是百分比时刻；夹在 [0,total]', () {
    final tl = buildTimeline<String>(
      const [TimelineEntry<String>('a', 0), TimelineEntry<String>('b', 999)],
      10,
      rand: () => 0.5,
    );
    expect(tl.map((e) => e.atSec).toList(), <double>[0, 10]);
  });
}
