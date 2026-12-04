/// 「按时间轴触发」的通用小工具（**与道具/刷图无关**，谁都能用）。
///
/// 一条 [TimelineEntry] = 「在总时长的 X% 处（±抖动%）做某事」；
/// [buildTimeline] 把它展开成**按秒升序**的事件序列。纯函数，可单测。
library;

/// 一个按「总时长百分比」定位的条目。
class TimelineEntry<T> {
  const TimelineEntry(this.value, this.atPct, {this.jitterPct = 0});

  /// 关联数据（如一条道具消耗）。
  final T value;

  /// 在总时长的百分之几触发（0..100）。
  final double atPct;

  /// 触发时间的抖动（±%，作用于 `atPct` 算出的时刻）。
  final double jitterPct;
}

/// 展开成 `(atSec, value)` 列表，按 `atSec` 升序。
///
/// `atSec = totalSec × atPct/100 × (1 ± jitterPct/100)`，夹在 `[0, totalSec]`。
/// [rand] 返回 `[0,1)`（注入以便测试确定化）。
List<({double atSec, T value})> buildTimeline<T>(
  List<TimelineEntry<T>> entries,
  double totalSec, {
  required double Function() rand,
}) {
  final out = <({double atSec, T value})>[];
  for (final e in entries) {
    final base = totalSec * e.atPct / 100;
    final jitter = e.jitterPct == 0
        ? 0.0
        : base * (2 * rand() - 1) * e.jitterPct / 100;
    final at = (base + jitter).clamp(0.0, totalSec);
    out.add((atSec: at, value: e.value));
  }
  out.sort((a, b) => a.atSec.compareTo(b.atSec));
  return out;
}
