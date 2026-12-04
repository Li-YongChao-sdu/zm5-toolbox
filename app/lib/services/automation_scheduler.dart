/// 自动任务触发调度器：**一个 Timer，按最早到期时间唤醒**。
///
/// 它不关心“谁要跑、跑什么”，只负责回答两个问题：
/// 1. 下一次最早什么时候需要检查？
/// 2. 有外部信号（任务完成 / 存档变化 / 登录）时，立即补一次检查。
///
/// 具体的时间计算和队列状态仍在 `BackgroundService`；本类只做单 Timer 的
/// 收口，避免各个功能各起一个周期 Timer（DEV.md P4）。
library;

import 'dart:async';

import '../core/clock.dart';

/// 一次性 Timer 的默认工厂；把 Timer 自己传给回调，兼容测试注入。
Timer oneShotTimerFactory(
  Duration delay,
  void Function(Timer) callback,
) {
  late Timer timer;
  timer = Timer(delay, () => callback(timer));
  return timer;
}

class AutomationScheduler {
  AutomationScheduler({
    required this.onFire,
    required this.clock,
    this.fallback = const Duration(seconds: 30),
    Timer Function(Duration, void Function(Timer))? timerFactory,
  }) : _timerFactory = timerFactory ?? oneShotTimerFactory;

  /// 被唤醒时执行一次完整检查。
  final Future<void> Function() onFire;

  final Clock clock;

  /// 最长睡多久就强制醒一次：兜底系统休眠、改系统时间、漏信号。
  final Duration fallback;

  final Timer Function(Duration, void Function(Timer)) _timerFactory;

  Timer? _timer;
  bool _started = false;
  bool _disposed = false;

  void start() {
    if (_started || _disposed) return;
    _started = true;
    _armAt(clock.now());
  }

  /// 时间到点或外部信号到来：立即检查一次。
  ///
  /// 多次连续调用会合并成同一个 Timer，不会堆出多个并发检查。
  void wake() {
    if (!_started || _disposed) return;
    _armAt(clock.now());
  }

  /// 安排下一次检查；`null` = 至少 `fallback` 后再兜底检查。
  void scheduleAt(DateTime? at) {
    if (!_started || _disposed) return;
    _armAt(at ?? clock.now().add(fallback));
  }

  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _timer = null;
  }

  void _armAt(DateTime at) {
    _timer?.cancel();
    var delay = at.difference(clock.now());
    if (delay.isNegative) delay = Duration.zero;
    // 即使下一次到期很远，也至少每 fallback 醒一次；这样系统时间被改、
    // 电脑睡眠醒来、某个信号漏掉时，不会一直睡到明天。
    if (delay > fallback) delay = fallback;
    _timer = _timerFactory(delay, (_) {
      _timer = null;
      unawaited(onFire());
    });
  }
}
