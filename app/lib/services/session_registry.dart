import 'dart:async';

import '../core/clock.dart';
import '../core/logger.dart';
import '../domain/account.dart';
import '../game/session.dart';
import '../protocol/codec.dart' show Msg;
import 'save_state.dart';

/// 上线连接器（注入：生产用 `AccountService.connect`，测试不碰网络）。
typedef SessionConnector = Future<GameSession> Function(
  Account a, {
  bool freshLogin,
});

/// 重新进档的形状（`AccountService.enterSlot`）；只有「回到前台恢复」用。
typedef SessionEnterSlot = Future<void> Function(
  Account account,
  int index,
  GameSession session,
  SaveState save,
);

/// P5 长连接登录的**唯一在线权威源**。
///
/// 语义（DEV.md §0 P5、§17 拍板 #29/#30）：
/// * 点「登录」= [login] 让账号真正上线并**保持长连接**；「退出登录」= [logout]
///   断开（**唯一**主动断开途径）。执行 / 刷新经 [online] 复用在线连接。
/// * 同账号恒一条连接：并发 [login] 共享同一 Future，杜绝同 token 双连接
///   （顶号互踢的根因）。
/// * 断线（服务端踢 / 心跳看门狗 / 网络断）由连接层 `closed` 流**一处**通知
///   （P4：谁改状态谁发通知）→ 这里回落状态并广播 [events]，**不自动重连**
///   （P5-Q2A，对齐官方断线后等手动重登）。
/// * 执行遇未登录账号：调用方经 [login]（`freshLogin:false` 隐式上线，P5-Q1A）。
class SessionRegistry {
  SessionRegistry({
    required this.connector,
    required this.log,
    this.clock = const SystemClock(),
    this.accountOf,
    this.enterSlot,
    this.tableReader,
  });

  final SessionConnector connector;
  final Logger log;
  final Clock clock;

  /// 配置表读取器（组合根注入 `gameInfo.table`），透传给每个 SaveState ——
  /// 经验/等级合并要查 EXP/Common 表。
  final Object? Function(String table)? tableReader;

  /// 按账号 id 取账号对象 —— 只有「回到前台恢复」用（重连要 `Account`）。
  ///
  /// 由组合根注入（`repos.account`）。为 null = 不能恢复（测试里的精简构造），
  /// 此时 [onAppResumed] 只判活、不重连。
  final Account? Function(String accountId)? accountOf;

  /// 重新进档 —— 只有「回到前台恢复」用（`accounts.enterSlot`，由组合根注入）。
  ///
  /// 为什么恢复必须重新进档：断线会清掉会话存档镜像（`_dropSession`），而任务与日常页
  /// 全靠镜像；只重连不进档 = 账号在线但"瞎了"（依赖镜像的步骤会跳过 / 失败）。
  /// 官方断线重连发的也是同一条 `entry(index)`（`DEV.md` §0.3），不算新偏差。
  final SessionEnterSlot? enterSlot;

  final Map<String, GameSession> _online = <String, GameSession>{};

  /// 账号 → uid（只为在会话结束时丢掉该 uid 的**二级密码内存态**）。
  final Map<String, int> _uidOf = <String, int>{};

  /// 账号 → **断线前进入的档**（只给「回到前台恢复」重新进档用，内存态不落盘）。
  ///
  /// 必须在 [_dropSession] **之前**记下来 —— 镜像一清，档号就没了。
  final Map<String, int> _slotBeforeDrop = <String, int>{};

  /// 当前是否在后台（去重：安卓从后台回来时也会先发一次 `hidden`，
  /// 和去后台是同一个状态 —— 不去重会记两遍「切到后台」）。
  bool _paused = false;

  /// 这次切后台的本地时刻（断线日志用它算「后台待了多久」）。
  DateTime? _pausedAt;

  /// 会话存档镜像（P0：官方 `RecordUserManager`+`PlayerInfoVO` 等价物）。
  /// 随在线会话生灭：退出登录 / 断线 / 应用退出即丢弃（§0.3）。
  final Map<String, SaveState> _saves = <String, SaveState>{};

  /// 推送订阅（每会话一条；`onQuestFinish` 等 → 存档镜像增量）。
  final Map<String, StreamSubscription<Msg>> _pushSubs =
      <String, StreamSubscription<Msg>>{};

  /// 断线订阅（每会话一条；`closed` → 回落在线状态）。退出 / 重连时取消，
  /// 免得连接不关时（见 connection 的关闭路径）订阅永久挂着。
  final Map<String, StreamSubscription<String>> _closedSubs =
      <String, StreamSubscription<String>>{};

  /// 存档镜像变更流（**P4：权威源一处发出**）—— 载荷 = 账号 id。
  ///
  /// 存档内容（`SaveState.info`）是**唯一权威源**，任何一处读它的人都靠这条流
  /// 才知道「该重算了」：取代过去「把镜像手抄进 `SlotInfo` → 落盘 → 借
  /// `repos.changes` 通知」的手工同步链。
  ///
  /// **消费者只许一处**（组合根）：`bootstrap.dart` 的 `MirrorRevisionNotifier`
  /// 把它翻成版本号（`mirrorRevisionProvider`），读侧再 `ref.watch` 那个版本号。
  /// 不许别处再订阅这条流（那正是「同一个变化走两条路」的老毛病）。
  final StreamController<String> _mirror = StreamController<String>.broadcast();

  Stream<String> get mirrorChanges => _mirror.stream;

  void _notifyMirror(String accountId) {
    if (!_mirror.isClosed) _mirror.add(accountId);
  }

  /// 账号的会话存档镜像（懒建；未在线时是空镜像）。
  ///
  /// 镜像自带变更回调（`onChanged`）= 上面那条流的唯一入口 —— 「状态由谁改，
  /// 通知就由谁发」，不在读侧轮询、也不逐处手动刷新。
  SaveState saveState(String accountId) => _saves.putIfAbsent(
        accountId,
        () => SaveState(
          clock,
          log: log,
          onChanged: () => _notifyMirror(accountId),
          tableReader: tableReader,
          accountId: accountId,
        ),
      );

  /// 该账号**当前进入的档**（会话真相 = 它自己那份 `SaveState.slot`）。
  ///
  /// **只读、不懒建** —— 未进入 / 未在线 → null（不给一个离线账号凭空造一份空镜像）。
  /// 「当前档」的唯一来源就是这里（每个账号一份、内存唯一）。
  int? enteredSlot(String accountId) => _saves[accountId]?.slot;

  void _dropSession(String accountId) {
    final sub = _pushSubs.remove(accountId);
    if (sub != null) unawaited(sub.cancel());
    final csub = _closedSubs.remove(accountId);
    if (csub != null) unawaited(csub.cancel());
    _saves.remove(accountId)?.leave();
    // 会话没了 = 二级密码的内存态也丢（官方断线即重来）。
    final uid = _uidOf.remove(accountId);
    if (uid != null) {
      forgetSecondPassword(uid);
      // 诊断用（用户报「切号后点解锁不生效」）：记录"谁在什么时候把解锁态丢了"。
      log.debug('sp', '$accountId 会话结束 → 丢弃二级密码态'
          '（uid=…${(uid % 10000).toString().padLeft(4, '0')}）');
    }
  }

  final Map<String, Future<GameSession>> _pending =
      <String, Future<GameSession>>{};
  final StreamController<RegistryEvent> _events =
      StreamController<RegistryEvent>.broadcast();

  /// 在线状态变化流（P4：一处发出，UI 单点订阅）。
  Stream<RegistryEvent> get events => _events.stream;

  /// 当前在线连接；已断未清的懒清理（[closed] 事件在飞时的兜底）。
  GameSession? online(String accountId) {
    final s = _online[accountId];
    if (s != null && s.isClosed) {
      _online.remove(accountId);
      return null;
    }
    return s;
  }

  bool isOnline(String accountId) => online(accountId) != null;

  /// 在线账号数（「有账号在线就保活」的判据，见 `services/online_keepalive.dart`）。
  ///
  /// 顺手做过期清理：连接已断但 `closed` 事件还在飞时不算在线。
  int get onlineCount {
    var n = 0;
    for (final s in _online.values) {
      if (!s.isClosed) n++;
    }
    return n;
  }

  /// 上线（幂等）：已在线直接复用；同账号并发调用共享同一次上线。
  ///
  /// [freshLogin]：登录按钮语义 —— 必换新 token，已在线也重连（先关旧的）。
  /// 失败时连接器的异常原样上抛（`loginState/loginMessage` 由连接器负责）。
  Future<GameSession> login(Account a, {bool freshLogin = false}) {
    final cur = online(a.id);
    if (cur != null && !freshLogin) return Future<GameSession>.value(cur);
    final pending = _pending[a.id];
    if (pending != null) return pending;

    final f = _doLogin(a, freshLogin: freshLogin);
    _pending[a.id] = f;
    // 清 pending 必须挂在**返回给调用方的同一个 Future**上（并发调用
    // identical 断言依赖它）；派生链的错误单独吞掉，避免误报未处理异常。
    final cleanup = f.whenComplete(() {
      if (identical(_pending[a.id], f)) _pending.remove(a.id);
    });
    unawaited(cleanup.then<void>((_) {}, onError: (Object _) {}));
    return f;
  }

  Future<GameSession> _doLogin(Account a, {required bool freshLogin}) async {
    final old = _online.remove(a.id);
    if (old != null) {
      try {
        await old.close();
      } on Object {
        /* 已断开 */
      }
    }
    // 新会话 = 新存档镜像（官方新登录要重新「进入档」）。
    _dropSession(a.id);
    try {
      final s = await connector(a, freshLogin: freshLogin);
      _online[a.id] = s;
      // 二级密码是否存在 = **登录回包**给的（官方 `RecordUserManager.as:103`
      // 读 `auth.user.secondPassword.havePwd`），不是存档字段。这里只读
      // `authBody` —— 与发包无关、也不会触发任何额外请求。
      final uid = a.uid;
      if (uid != null) {
        _uidOf[a.id] = uid;
        secondPasswordOf(uid).hasPassword = hasSecondPasswordOf(s.authBody);
      }
      // 推送单点消费（P4）：服务器主动事件 → 存档镜像增量。
      _pushSubs[a.id] = s.pushes.listen(
        (Msg m) => saveState(a.id).applyPush(m.route, m.body),
        onError: (Object _) {},
        cancelOnError: false,
      );
      // 断线一处感知（P4）：连接层 closed → 回落状态（P5-Q2A：不自动重连）。
      _closedSubs[a.id] = s.closed.listen(
        (String reason) {
          if (identical(_online[a.id], s)) {
            // 断线前进入的档号要留住：回前台恢复时靠它重新 `entry`（镜像马上就清了）。
            final save = _saves[a.id];
            final slot = save?.slot;
            if (save?.entered == true && slot != null) {
              _slotBeforeDrop[a.id] = slot;
            }
            _online.remove(a.id);
            _dropSession(a.id); // 断线 = 存档镜像清空
            // 断线现场只记「当时在前台还是后台」；errno / 距上次收包由连接层记
            // （那边才有 socket 原始异常）。
            final pausedAt = _pausedAt;
            final scene = !_paused || pausedAt == null
                ? '前台'
                : '后台 ${DateTime.now().difference(pausedAt).inSeconds}s';
            log.debug('conn', '${a.label} 断线现场：$scene');
            log.warn(
              'registry',
              '${a.label} 连接断开（${reason.isEmpty ? '原因未知' : reason}）',
            );
            _emit(a.id, online: false, reason: reason);
          }
        },
        onError: (Object _) {},
        cancelOnError: false,
      );
      log.debug('registry', '${a.label} 已登录');
      _emit(a.id, online: true, reason: '');
      return s;
    } on Object catch (e) {
      _emit(a.id, online: false, reason: '$e');
      rethrow;
    }
  }

  /// 退出登录（P5：唯一主动断开途径）。不存在在线连接时幂等无操作。
  Future<void> logout(String accountId) async {
    final s = _online.remove(accountId);
    // 主动退出 = 用户不想再进这个档了：别让下次「回前台恢复」把它带回来。
    _slotBeforeDrop.remove(accountId);
    _dropSession(accountId);
    if (s == null) return;
    try {
      await s.close();
    } on Object {
      /* 已断开 */
    }
    _emit(accountId, online: false, reason: '退出登录');
  }

  // --------------------------------------------------------- 前后台（判活/恢复）

  /// 前台 → 后台：所有在线连接**挂起「判死」看门狗**，心跳照回。
  ///
  /// 不做这一步的话，安卓冻结进程期间计时器不走，回到前台那条超时定时器会立刻
  /// 补触发 —— 哪怕连接还活着也会被我们自己判死（切后台 >2 分钟必掉的真凶）。
  void onAppPaused() {
    // 安卓「去后台」和「回前台」都会经过 hidden，映射到同一个回调；不去重会把
    // 一次切换记成两条「切到后台」，日志就不可信了。
    if (_paused) return;
    _paused = true;
    _pausedAt = DateTime.now();
    // 在线 0 条也记一行：排查「为什么切后台/回前台没日志」时，0 条和漏记是两回事。
    log.debug('conn', '切到后台：${_online.length} 条连接（心跳继续，判死暂停）');
    if (_online.isEmpty) return;
    for (final s in _online.values) {
      s.suspendKeepAlive();
    }
  }

  /// 后台 → 前台：按「最近有没有收到服务端的包」判活，失效的**恢复一次**。
  ///
  /// 判据在连接层（`PomeloConnection.resumeKeepAlive`）—— 不看切了多久：保活 5 小时
  /// 和冻死 5 分钟时长一样、生死相反，唯一能区分的是「最近收没收到包」。
  ///
  /// 恢复**只试一次**（P1 不变）：失败就如实回落「未登录」，等用户手动重登。
  Future<void> onAppResumed() async {
    _paused = false;
    _pausedAt = null;
    log.debug('conn', '回到前台：在线 ${_online.length} 条');
    if (_online.isEmpty) {
      log.debug('conn', '回到前台：没有在线连接（已掉线的账号不恢复）');
      return;
    }
    final stale = <String>[];
    for (final e in _online.entries.toList()) {
      if (!e.value.resumeKeepAlive()) stale.add(e.key);
    }
    if (stale.isEmpty) {
      log.debug('conn', '回到前台：${_online.length} 条连接都还活着');
      return;
    }
    log.warn(
      'conn',
      '回到前台：${stale.length}/${_online.length} 条连接已失效 → 各恢复一次',
    );
    for (final id in stale) {
      await _recover(id);
    }
    log.info('conn', '回到前台恢复结束：在线 ${_online.length} 条');
  }

  /// **回到前台的一次性恢复**：关旧连接 → 用旧 token 重连 → 回到原档。
  ///
  /// 为什么复用 `login()`：它已经把「关旧 / 连新 / 重建镜像 / 广播在线态」做全了；
  /// 这里只多补一条「重新进档」。`freshLogin: false` 是刻意的 —— 手里 token 通常还有效，
  /// 省掉一次 4399 请求；真失效时 `AccountLoginFlow.connect` 自己会换凭据再连一次。
  Future<void> _recover(String accountId) async {
    final a = accountOf?.call(accountId);
    if (a == null) {
      log.warn('conn', '回到前台恢复跳过：取不到账号 $accountId');
      return;
    }
    final slot = _slotBeforeDrop.remove(accountId) ??
        (_saves[accountId]?.entered == true
            ? _saves[accountId]?.slot
            : null);
    // 先从表里摘掉再关：closed 事件那边的 `identical` 判断就不会重复回落一次状态。
    final old = _online.remove(accountId);
    _dropSession(accountId);
    if (old != null) {
      try {
        await old.close();
      } on Object {
        /* 已断开 */
      }
    }
    try {
      final s = await login(a); // freshLogin: false → 复用旧 token
      final enter = enterSlot;
      if (slot == null || enter == null) {
        log.info('conn', '${a.label} 已恢复连接（未进档）');
        return;
      }
      // 进档失败**不算恢复失败**：连接已经回来了，只是镜像没读到 ——
      // 用户点一下存档 / 跑任务时的隐式进档都能补上，别把账号判成掉线。
      try {
        await enter(a, slot, s, saveState(accountId));
        log.info('conn', '${a.label} 已恢复连接并回到档$slot');
      } on Object catch (e) {
        log.warn('conn', '${a.label} 已重连，但回到档$slot 失败：$e');
      }
    } on Object catch (e) {
      log.error('conn', '${a.label} 回到前台恢复失败：$e');
      _emit(accountId, online: false, reason: '回到前台恢复失败：$e');
    }
  }

  /// 应用退出：统一断开全部连接。可重复调用（幂等）。
  Future<void> closeAll() async {
    final all = Map<String, GameSession>.from(_online);
    _online.clear();
    for (final id in {..._pushSubs.keys, ..._saves.keys}) {
      _dropSession(id);
    }
    for (final e in all.entries) {
      try {
        await e.value.close();
      } on Object {
        /* 已断开 */
      }
      log.debug('registry', '退出登录：${e.key}');
    }
    if (!_events.isClosed) await _events.close();
    if (!_mirror.isClosed) await _mirror.close();
  }

  void _emit(String accountId, {required bool online, required String reason}) {
    if (_events.isClosed) return;
    _events.add(RegistryEvent(
      accountId: accountId,
      online: online,
      reason: reason,
    ));
  }
}

/// 在线状态变化事件（`SessionRegistry.events` 的载荷）。
class RegistryEvent {
  const RegistryEvent({
    required this.accountId,
    required this.online,
    required this.reason,
  });

  final String accountId;
  final bool online;
  final String reason;
}
