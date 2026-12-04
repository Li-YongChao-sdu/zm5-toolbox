import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/protocol/connection.dart';

/// 「切后台回来这条连接还活着吗」的判据只有一条：**最近有没有收到服务端的包**。
///
/// 为什么不能用「切了多久」：被前台服务保活时挂后台 5 小时、连接照样活着；
/// 进程被冻死 5 分钟，时长差不多但连接早断了 —— 两者只能靠收包时刻区分。
void main() {
  final t0 = DateTime(2026, 10, 27, 0, 0, 0);
  const window = Duration(seconds: 120); // = 2×heartbeat（heartbeat=60s）

  test('窗口内收到过包 → 活着（不重连）', () {
    expect(
      isConnectionStale(
        lastInboundAt: t0,
        now: t0.add(const Duration(seconds: 90)),
        staleAfter: window,
      ),
      isFalse,
    );
  });

  test('超过窗口没收到包 → 判死（走一次恢复）', () {
    expect(
      isConnectionStale(
        lastInboundAt: t0,
        now: t0.add(const Duration(seconds: 121)),
        staleAfter: window,
      ),
      isTrue,
    );
  });

  test('一包都没收到过 → 判死（握手都不成，没什么可保的）', () {
    expect(
      isConnectionStale(lastInboundAt: null, now: t0, staleAfter: window),
      isTrue,
    );
  });
}
