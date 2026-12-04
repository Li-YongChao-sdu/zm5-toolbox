/// 多账号同时上线时，给 gate 建连错开一点时间。
///
/// 日志依据（2026-10-31 `dist/windows/data/logs/zm5.log`，09:58:55）：一键日常
/// 同时上线 3 个号，3 条 gate 建连在同一秒打同一个 IP，12 秒后 3 条一起超时。
/// 单台正常只要几十毫秒；错开 350ms 不会让人等，但能避开 SYN/NAT 同时打满。
library;

import 'endpoints.dart' show gateAttemptGap;

/// 进程内共用一个节拍器（所有账号共用）。
class GatePacer {
  GatePacer({
    this.minGap = gateAttemptGap,
    DateTime Function()? now,
    Future<void> Function(Duration)? sleep,
  })  : _now = now ?? DateTime.now,
        _sleep = sleep ?? _defaultSleep;

  static GatePacer instance = GatePacer();

  final Duration minGap;
  final DateTime Function() _now;
  final Future<void> Function(Duration) _sleep;

  DateTime? _last;

  /// 距上次 gate 建连不足 [minGap] 时补等差额。
  Future<void> wait() async {
    final last = _last;
    if (last != null) {
      final elapsed = _now().difference(last);
      if (elapsed < minGap) await _sleep(minGap - elapsed);
    }
    _last = _now();
  }

  /// 测试用：忘掉上一次（每个用例从头算）。
  void resetForTest() => _last = null;

  static Future<void> _defaultSleep(Duration d) => Future<void>.delayed(d);
}
