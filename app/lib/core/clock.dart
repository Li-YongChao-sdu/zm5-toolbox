/// 时间抽象。
///
/// 只为一件事存在：让「跨天检测」「每日熔断」「上次执行时间」可以在
/// 单测里用假时间跑。除此之外全项目不许注入别的东西。
library;

abstract class Clock {
  DateTime now();
}

class SystemClock implements Clock {
  const SystemClock();

  @override
  DateTime now() => DateTime.now();
}

/// 测试用：可手动设置 / 推进。
class FakeClock implements Clock {
  FakeClock(this.current);

  DateTime current;

  @override
  DateTime now() => current;

  void set(DateTime t) => current = t;
}
