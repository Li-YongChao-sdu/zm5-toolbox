/// 账号并发闸 —— 一个信号量，不是调度框架。
///
/// 限制同一时刻有多少个账号在跑，避免把本机或服务端压爆。
/// 顺序仍由调用方决定（`for` 循环里 `await guard(...)`）。
library;

import 'dart:async';

class Scheduler {
  Scheduler({this.limit = 3}) : assert(limit > 0);

  /// 同时并发的账号数。
  int limit;

  int _running = 0;
  final List<Completer<void>> _waiters = <Completer<void>>[];

  /// 当前在跑的账号数。
  int get running => _running;

  /// 排队等待的数量。
  int get waiting => _waiters.length;

  Future<void> acquire() {
    if (_running < limit) {
      _running++;
      return Future<void>.value();
    }
    final c = Completer<void>();
    _waiters.add(c);
    return c.future;
  }

  void release() {
    if (_waiters.isNotEmpty) {
      // 把位置直接交给队首，_running 不变。
      _waiters.removeAt(0).complete();
    } else {
      _running--;
    }
  }

  /// 包一段会占用账号名额的代码。
  Future<T> guard<T>(Future<T> Function() body) async {
    await acquire();
    try {
      return await body();
    } finally {
      release();
    }
  }
}
