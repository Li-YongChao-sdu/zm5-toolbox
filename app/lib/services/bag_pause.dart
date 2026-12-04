/// **背包满挂起**的协调器：任务停在那里等，界面挂一条常驻提示，用户清完点「继续」。
///
/// ## 为什么是「挂起」而不是「退本」
///
/// 退本（`win:0`）会**丢掉这一轮**：次数已经扣了、奖励没结算、人也被踢出副本。
/// 用户 2026-10-31 定的口径是「模拟官方打开背包的状态」——人在副本里不动，
/// 等清完继续。
///
/// 我们比官方还干净：官方"打开背包"只是客户端渲染阻塞（`BackpackMediator`
/// **一个协议都不发**，服务端毫无感知），怪还在打你；我们**不发下一包**，
/// 服务端就一直认为你还在副本里 —— 这才是真的停住。
///
/// ## 界面形态：常驻浮层，不是模态弹窗
///
/// 模态对话框会盖住整个界面，用户**点不到背包页**去卖东西 → 直接死锁。
/// 所以这是一条**顶部横幅**：不遮挡导航，一直在，卖完回来点「继续」。
///
/// ## 超时
///
/// [_timeout] 到点自动按「放弃」处理（不发下一轮、如实报剩余次数未使用）。
/// 为什么不无限等：程序可能被用户放着不管，后台队列会一直卡在这一步。
library;

import 'dart:async';

import '../core/clock.dart';

/// 一次「等用户清背包」的请求（界面据此渲染横幅）。
class BagPauseState {
  const BagPauseState({
    required this.title,
    required this.detail,
    required this.at,
  });

  /// 标题（固定「背包已满」，给了方便界面直接渲染）。
  final String title;

  /// 说明（含"哪个包剩几格"这种具体数字；由 `BagWatch` / `bagLimitBlockReason` 生成）。
  final String detail;

  final DateTime at;
}

/// 挂起协调器：**一个进程一个**（`RunService` 持有）。
///
/// 同一时刻只允许一处挂起（后台队列本来也是串行执行方案步骤）。
class BagPauseCenter {
  BagPauseCenter({
    this.timeout = const Duration(minutes: 15),
    this.clock = const SystemClock(),
  });

  /// 等多久没人理就按「放弃」。
  final Duration timeout;

  final Clock clock;
  final StreamController<BagPauseState?> _out =
      StreamController<BagPauseState?>.broadcast();

  Completer<bool>? _waiting;
  BagPauseState? _current;
  Timer? _timer;

  /// 当前挂着的那条提示（null = 没挂起）。界面初次构建时读它补状态。
  BagPauseState? get current => _current;

  bool get paused => _waiting != null;

  /// 状态流：挂起时推一条，结束后推 null。
  Stream<BagPauseState?> get stream => _out.stream;

  /// 请求挂起并**等**用户表态；`true` = 已清理、继续；`false` = 放弃 / 超时。
  ///
  /// 重入安全：上一处还在等时先按「放弃」放掉（不叠加两个等待者）。
  Future<bool> ask(String title, String detail) async {
    _finish(false); // 上一处（如果有）先放掉
    final c = Completer<bool>();
    _waiting = c;
    final state = BagPauseState(title: title, detail: detail, at: clock.now());
    _current = state;
    _out.add(state);
    _timer = Timer(timeout, () => _finish(false));
    try {
      return await c.future;
    } finally {
      _timer?.cancel();
      _timer = null;
    }
  }

  /// 用户点了「继续」。
  void resume() => _finish(true);

  /// 用户点了「放弃」（或点了横幅上的关闭）。
  void giveUp() => _finish(false);

  void _finish(bool ok) {
    final c = _waiting;
    _waiting = null;
    _current = null;
    if (!_out.isClosed) _out.add(null);
    if (c != null && !c.isCompleted) c.complete(ok);
  }

  void dispose() {
    _finish(false);
    _out.close();
  }
}
