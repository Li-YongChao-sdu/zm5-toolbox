import 'dart:async';

import '../core/logger.dart';
import 'session_registry.dart';

/// 「有账号在线就一直保活」的**触发点**。
///
/// 判据只有一条：`SessionRegistry` 的在线账号数 `0 → >0` 起服务、`>0 → 0` 停服务。
/// **与跑不跑任务无关** —— 目的是保住账号在线的这条连接本身（在线时长类奖励按连接时长
/// 累计，掉线就停表）。用户 2026-10-27 定稿。
///
/// **不建轮询**（P4）：唯一信号源是 `registry.events`（在线状态的权威源，本来就在发）。
/// 平台动作由 [apply] 注入（生产 = `KeepAlive.start/stop`，测试 = 记录器），
/// 于是本文件不碰任何平台 IO，可以直接单测。
class OnlineKeepAlive {
  OnlineKeepAlive({
    required this.registry,
    required this.apply,
    required this.log,
    this.enabled = true,
  });

  final SessionRegistry registry;

  /// 真正去起 / 停平台保活服务。返回是否真的成功（启动失败要能重试，
  /// 不能先记「已启动」再把失败吞掉）。
  final Future<bool> Function(bool active) apply;

  final Logger log;

  /// 用户开关（设置页「后台保持在线」，默认开）。关掉 = 不再起服务（退回老行为）。
  bool enabled;

  bool _active = false;
  bool _syncing = false;
  bool _dirty = false;
  StreamSubscription<RegistryEvent>? _sub;

  /// 保活服务当前是否在跑（测试断言用）。
  bool get active => _active;

  /// 挂上在线状态信号并立刻对一次账（启动时可能已经有账号在线）。
  void start() {
    _sub ??= registry.events.listen((_) => unawaited(sync()));
    unawaited(sync());
  }

  /// 对一次账：该不该起服务。开关变化后也要调（关掉要立刻停）。
  ///
  /// 并发安全：正在 await 平台调用时又来了变化 → 记一个 [dirty] 再跑一轮，
  /// 不会把「刚登录又刚退出」这种连击吞掉。
  Future<void> sync() async {
    if (_syncing) {
      _dirty = true;
      return;
    }
    _syncing = true;
    try {
      do {
        _dirty = false;
        final want = enabled && registry.onlineCount > 0;
        if (want == _active) continue;
        var ok = false;
        try {
          ok = await apply(want);
        } on Object catch (e) {
          log.warn('keepalive', '保活服务${want ? '启动' : '停止'}异常：$e');
        }
        if (ok) {
          _active = want;
          log.debug(
            'keepalive',
            want ? '有账号在线 → 前台服务已启动' : '没有在线账号 → 保活服务已停',
          );
        } else {
          // 不置 _active：下次在线状态变化时会再试一次。
          log.warn(
            'keepalive',
            '保活服务${want ? '启动' : '停止'}失败（下次在线状态变化时重试）',
          );
        }
      } while (_dirty);
    } finally {
      _syncing = false;
    }
  }

  /// 应用退出：停服务并断开信号。
  Future<void> dispose() async {
    await _sub?.cancel();
    _sub = null;
    if (!_active) return;
    _active = false;
    try {
      await apply(false);
    } on Object {
      /* 退出路径不挡 */
    }
  }
}
