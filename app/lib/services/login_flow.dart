import 'dart:math';

import '../auth/http_session.dart';
import '../auth/login.dart';
import '../core/clock.dart';
import '../core/log_events.dart';
import '../core/logger.dart';
import '../data/repos.dart';
import '../domain/account.dart';
import '../game/archive.dart';
import '../game/session.dart';

/// 默认登录实现（顶层 `login`）—— 包一层避免被同名实例方法遮蔽。
Future<LoginResult> _defaultLogin(String account, String password) =>
    login(account, password);

/// 游戏服连不上时的自动重连**次数上限**（含首次，共 3 次）。
///
/// 官方是**无限**重连（`LoginSocketProxy.reConnect` 不设上限，玩家在线等一下就好）；
/// 我们跑的是自动日常，无限重试会把任务队列卡死 → 3 次后收工，登记在
/// `docs/DEVIATIONS.md` #21。
const int loginReconnectTries = 3;

/// 两次重连之间等多久：官方 `reConnect()` 里 `int(Math.random()*5+9)*1000`
/// = **随机 9~13 秒**（[LoginSocketProxy.as:62](swf)），照抄原值。
Duration loginReconnectDelay([Random? random]) =>
    Duration(seconds: 9 + (random ?? Random()).nextInt(5));

/// 连游戏服失败后的最终报错（3 次都没连上）。
///
/// 依据（`tmp/zm5.log` 2026-10-29）：门牌正常应答、`queryEntry` 也给了地址，
/// 只有这个账号所在的区服节点端口不通（官方客户端同样登不上）——
/// 不是用户网络、也不是密码的问题。
const String gameNodeUnreachableMessage = '这个角色所在的区服服务器连不上（服务器侧问题，不是你的网络或密码）';

/// 官方 `SocketProxy.showTip()` 的 7:00~7:30 维护话术（原句照抄）。
const String serverMaintenanceMessage = '服务器维护中，请 10 分钟后刷新登录';

/// 登录 / 凭据链路：换 token（免密优先、密码兜底）+ 连游戏 + 登录（读存档列表）
/// + 显式退出登录。
///
/// 登录**只在必要时做**（有 uid/token 就直接用），凭据错误**不重试**。
/// 《例外（对齐官方）》游戏服建连失败 = 官方 `ioError`：随机等 9~13 秒再连，
/// 最多 [loginReconnectTries] 次（官方无限，我们给自动日常加上限）。
/// token 失效时**先拿保存的 Cookie 免密换**（源码 LoginProxy.getAuth 优先），
/// 免密失败才走全量密码登录（换通道不算重试）。
///
/// **命名**：类名带 `Account` 前缀，是为了与 `auth/login.dart` 的低层 `LoginFlow`
/// （4399 登录链本身）区分 —— 两者职责不同、同仓同名会让人读串。
class AccountLoginFlow {
  AccountLoginFlow({
    required this.repos,
    required this.log,
    this.clock = const SystemClock(),
    Future<LoginResult> Function(String account, String password)? loginFn,
    Future<String> Function(HttpSession sess, String account, int uid)?
    userAuthFn,
    this._connectGameFn,
    Random? random,
    Future<void> Function(Duration)? reconnectSleep,
  }) : _loginFn = loginFn ?? _defaultLogin,
       _userAuthFn = userAuthFn ?? userAuth,
       _random = random ?? Random(),
       _reconnectSleep = reconnectSleep ?? _defaultSleep;

  final JsonRepos repos;
  final Logger log;

  /// 时钟（默认系统时间；单测注入 `FakeClock`）。
  final Clock clock;

  final Future<LoginResult> Function(String account, String password) _loginFn;
  final Future<String> Function(HttpSession sess, String account, int uid)
  _userAuthFn;
  final Future<GameSession> Function(Account a, SettingsRepo settings)?
  _connectGameFn;
  final Random _random;
  final Future<void> Function(Duration) _reconnectSleep;

  static Future<void> _defaultSleep(Duration d) => Future<void>.delayed(d);

  /// 显式退出登录：凭据态回落「未登录」并落盘内存 overlay（P5）。
  ///
  /// 语义边界：**用户主动断会 = 未登录**（徽章与「登录」按钮一致）；
  /// **非自愿掉线不降级**（被顶号/网络断 = 凭据仍有效，P-A-3 契约，
  /// 由 `_settleFailedWhileLoggingIn` 与 registry 断线回落处理）。
  Future<void> logout(Account a) async {
    a
      ..loginState = LoginState.none
      ..loginMessage = '';
    await repos.putAccount(a);
  }

  /// 用账号密码换 `uid` + `token`，成功后连**登录态 Cookie 一起**落盘。
  ///
  /// **只换凭据，不改登录态**：`ok` 只由 `connect()` 在**真正连上**之后收
  /// （`_markLoginOk`）—— 换到 token ≠ 登录成功（用户反馈：登录中一直显示「已登录」）。
  /// 失败仍落 `failed` + 原因并原样抛出。
  Future<LoginMeta?> refreshToken(Account a) async {
    if (a.username.isEmpty || a.password.isEmpty) {
      throw const LoginException('未填写 4399 账号或密码');
    }
    try {
      final res = await _loginFn(a.username, a.password);
      a.webCookies = {...res.session.cookies};
      try {
        await res.session.close();
      } on Object {
        // 关闭失败不影响登录结果：凭据已经拿到、Cookie 已落盘。
      }

      a
        ..uid = res.uid
        ..token = res.token
        ..roleName = tokenRoleName(res.token)
        ..loginMessage = '';
      await repos.putAccount(a);
      log.debug(
        'login',
        '${a.label}：凭据已获取（角色 ${a.roleName}，uid 来源 ${res.uidSource}，'
            '账号名来源 ${res.nameSource}）',
      );
      return res.meta;
    } on Object catch (e) {
      a
        ..loginState = LoginState.failed
        ..loginMessage = '$e';
      await repos.putAccount(a);
      rethrow;
    }
  }

  /// 凭据刷新（源码依据：LoginProxy.as `getAuth()` 优先、`login4399()` 兜底）。
  ///
  /// 有保存的 4399 Cookie → `user_auth` 免密换新 token，**不碰密码登录**
  /// （4399 的密码登录是限流大户；正常客户端全程只走免密通道）。
  /// 免密拿不到（Cookie 过期）→ 才退化成全量登录，新 Cookie 再次落盘。
  Future<LoginMeta?> _mintToken(Account a) async {
    // 老账号可能只落了 Cookie、没落 uid（旧链路先查 cuid，失败的账号根本没有
    // uid）。免密通道同样能从 Pauth 补出来，不必强制退回密码登录。
    final cookieUid = uidFromCookies(a.webCookies);
    final uid = a.uid ?? cookieUid;
    final filledFromCookie = a.uid == null && cookieUid != null;
    if (a.webCookies.isNotEmpty && uid != null) {
      final sess = HttpSession();
      try {
        for (final e in a.webCookies.entries) {
          sess.setCookie(e.key, e.value);
        }
        final token = await _userAuthFn(sess, a.username, uid);
        a
          ..uid = uid
          ..token = token
          ..roleName = tokenRoleName(token)
          ..webCookies = {...sess.cookies}
          ..loginMessage = '';
        await repos.putAccount(a);
        if (filledFromCookie) {
          log.debug('login', '${a.label}：从登录 Cookie 补出 uid（Pauth）');
        }
        // 走免密还是走密码是内部路径，用户不需要知道；info 由调用方统一报
        // 「登录成功」（同一次登录原本打 5 行，用户 2026-10-31：日志要精简）。
        log.debug('login', '${a.label}：免密换 token 成功');
        return (
          method: '免密',
          captchaCode: null,
          captchaAttempts: 0,
          captchaAuto: true,
        );
      } on LoginException catch (e) {
        log.debug('login', '${a.label}：免密登录失败（$e），改走账号密码登录');
      } on Object catch (e) {
        log.debug('login', '${a.label}：免密登录异常（$e），改走账号密码登录');
      } finally {
        await sess.close();
      }
    }
    return refreshToken(a);
  }

  /// 连上正式服（必要时先登录）。凭据类失败**不重试**：同一凭据失败直接抛。
  ///
  /// 例外 1（对齐官方）：**游戏服建连失败**（[GameNodeUnreachable]）→ 官方
  /// `ioError` 处理是「提示服务器连接失败 + 随机 9~13 秒重连」，我们也重连，
  /// 最多 [loginReconnectTries] 次（见 [_connectWithReconnect]）。
  /// 例外 2（换通道，不是重试）：手里已有 token 却在 auth 阶段被判失效
  /// （过期 / 被顶号，见 [isAuthInvalidError]）→ 先免密换新 token，
  /// 不行再密码登录，**再连一次**；第二次失败仍直接抛。
  /// 反之，**刚换/刚签发的新 token 仍被判 auth 失效 = 凭据链到头**，
  /// 直接收 `failed`，不二次换凭据。
  ///
  /// [freshLogin]：「登录」按钮语义（对齐官方 `_authed=false → 必 Auth()`）——
  /// 不管手里有没有 token 都先换新 token 再连（免密优先、密码兜底）。
  /// 执行路径（RunService）不传：对齐官方「会话内已登录复用连接」。
  /// 登录入口：只负责「开始/结束各一条 INFO」，细节在 [_connectInternal]。
  Future<GameSession> connect(
    Account a, {
    required SettingsRepo settings,
    bool freshLogin = false,
  }) async {
    final sw = Stopwatch()..start();
    log.info('login', loginStartLine(a.label));
    LoginMeta? meta;
    try {
      final r = await _connectInternal(
        a,
        settings: settings,
        freshLogin: freshLogin,
        onMeta: (m) => meta = m,
      );
      log.info(
        'login',
        loginDoneLine(
          label: a.label,
          ok: true,
          method: r.method,
          captchaCode: meta?.captchaCode,
          captchaAttempts: meta?.captchaAttempts ?? 0,
          captchaAuto: meta?.captchaAuto ?? true,
          role: r.session.roleName,
          slots: r.session.slotCount,
          ms: sw.elapsedMilliseconds,
        ),
      );
      return r.session;
    } on Object catch (e) {
      log.error(
        'login',
        loginDoneLine(
          label: a.label,
          ok: false,
          method: meta?.method ?? '密码',
          captchaCode: meta?.captchaCode,
          captchaAttempts: meta?.captchaAttempts ?? 0,
          captchaAuto: meta?.captchaAuto ?? true,
          ms: sw.elapsedMilliseconds,
          error: '$e',
        ),
      );
      rethrow;
    }
  }

  Future<({GameSession session, LoginMeta? meta, String method})>
  _connectInternal(
    Account a, {
    required SettingsRepo settings,
    bool freshLogin = false,
    void Function(LoginMeta?)? onMeta,
  }) async {
    // 是否「手里有可直接用的旧 token」：`freshLogin` 必先换新 —— 换完就是刚
    // 签发的新凭据，auth 再被判失效即凭据链到头（走 `!hadToken` 分支直接收
    // failed，不二次换凭据），语义与「无 token 直连」路径一致。
    final hadToken = a.canConnect && !freshLogin;
    LoginMeta? meta;
    var method = hadToken ? '复用' : '密码';
    onMeta?.call((
      method: method,
      captchaCode: null,
      captchaAttempts: 0,
      captchaAuto: true,
    ));
    // 过渡态（Fix-3）：按钮按下到进游戏之间给 UI 一个「登录中」，
    // 收尾在成功（ok）/失败（failed）两头，不留空窗。
    a
      ..loginState = LoginState.loggingIn
      ..loginMessage = '';
    await repos.putAccount(a);
    if (freshLogin) {
      // 对齐官方：启动后首次点「登录」必走 Auth() 换新 token，不复用旧的。
      meta = await _mintToken(a);
      method = meta?.method ?? '密码';
      onMeta?.call(meta);
    } else if (!hadToken) {
      meta = await _mintToken(a);
      method = meta?.method ?? '密码';
      onMeta?.call(meta);
    }
    try {
      final s = await _connectWithReconnect(a, settings: settings);
      await _markLoginOk(a);
      return (session: s, meta: meta, method: method);
    } on SessionException catch (e) {
      if (!isAuthInvalidError(e)) {
        // 非 auth 失败（网络/entry 层）：本次登录没成功 → 收 failed（用户反馈：
        // 换 token 成功只代表拿到凭据，不代表登录成功，不能停在「已登录」）。
        await _settleLoginFailed(a, e, freshLogin: freshLogin);
        rethrow;
      }
      if (!hadToken) {
        // 刚换/刚签发的新 token（freshLogin 或本就无 token）仍被判 auth
        // 失效 = 凭据链到头：不二次换凭据，直接 failed。
        a
          ..loginState = LoginState.failed
          ..loginMessage = '登录态失效：新 token 仍被服务端拒绝';
        await repos.putAccount(a);
        rethrow;
      }
      // 手里旧 token 被判失效（过期 / 被顶号）→ 换凭据（免密→密码）
      // **再连一次**（换通道，不是重试）；第二次失败仍直接抛。
      log.debug('login', '${a.label} 登录态失效，重新登录');
      meta = await _mintToken(a);
      method = meta?.method ?? method;
      onMeta?.call(meta);
      try {
        final s = await _connectWithReconnect(a, settings: settings);
        await _markLoginOk(a);
        return (session: s, meta: meta, method: method);
      } on SessionException catch (e2) {
        if (isAuthInvalidError(e2)) {
          // 换了新凭据还被判失效 = 凭据链到头（P-A-3）。
          a
            ..loginState = LoginState.failed
            ..loginMessage = '登录态失效：换凭据后仍被服务端拒绝';
          await repos.putAccount(a);
        } else {
          await _settleLoginFailed(a, e2, freshLogin: freshLogin);
        }
        rethrow;
      } on Object catch (e2) {
        await _settleLoginFailed(a, e2, freshLogin: freshLogin);
        rethrow;
      }
    } on Object catch (e) {
      // 传输层异常没包成 SessionException（实测：gate TLS `Connection timed out`
      // 抛原始 SocketException）。必须收成 failed，否则换 token 成功留下的
      // `ok` 会一直把徽章显示成「已登录」。
      await _settleLoginFailed(a, e, freshLogin: freshLogin);
      rethrow;
    }
  }

  /// 直连成功：收 `ok`（此前成功路径不写状态，徽章停在旧值是缺陷）。
  Future<void> _markLoginOk(Account a) async {
    a
      ..loginState = LoginState.ok
      ..lastLoginAt = clock.now()
      ..loginMessage = '';
    await repos.putAccount(a);
  }

  /// 登录尝试失败：把悬着的 `loggingIn` 收成 `failed`。
  ///
  /// **显式登录按钮**（`freshLogin`）额外覆盖「换 token 已成功」留下的 `ok`：
  /// 拿到凭据 ≠ 登录成功，连接没建立就不能显示「已登录」（用户反馈缺陷）。
  /// 后台路径（`freshLogin == false`，如 RunService 复用连接）保持 P-A-3：
  /// 已在 `ok` 的凭据态不因一次网络失败降级。
  Future<void> _settleLoginFailed(
    Account a,
    Object e, {
    required bool freshLogin,
  }) async {
    final stuck =
        a.loginState == LoginState.loggingIn ||
        (freshLogin && a.loginState == LoginState.ok);
    if (!stuck) return;
    a
      ..loginState = LoginState.failed
      ..loginMessage = '$e';
    await repos.putAccount(a);
  }

  /// 重连包装（对齐官方「连接失败 → 等 9~13 秒 → 再连」）。
  ///
  /// 只对**游戏服建连失败**（[GameNodeUnreachable]）重连 —— 官方也只有
  /// `LoginSocketProxy`（游戏服）会自动重连；门牌（gate）失败官方只提示不重连。
  /// 3 次都没连上 → 抛人话报错（7:00~7:30 用官方维护话术）。
  Future<GameSession> _connectWithReconnect(
    Account a, {
    required SettingsRepo settings,
  }) async {
    for (var attempt = 1; ; attempt++) {
      try {
        return await _connectGame(a, settings: settings);
      } on GameNodeUnreachable catch (e) {
        if (attempt >= loginReconnectTries) {
          log.warn(
            'login',
            '${a.label}：${e.host}:${e.port} 连续 $attempt 次连不上 → '
                '${_maintenanceWindow() ? serverMaintenanceMessage : gameNodeUnreachableMessage}',
          );
          throw SessionException(
            _maintenanceWindow()
                ? serverMaintenanceMessage
                : gameNodeUnreachableMessage,
          );
        }
        final wait = loginReconnectDelay(_random);
        log.warn(
          'login',
          '${a.label}：服务器连接失败，正在重新连接'
              '（第 $attempt/$loginReconnectTries 次，约 ${wait.inSeconds} 秒后）',
        );
        await _reconnectSleep(wait);
      }
    }
  }

  /// 官方 `SocketProxy.showTip()` 的维护窗口：**7:00~7:30**。
  bool _maintenanceWindow() {
    final now = clock.now();
    return now.hour == 7 && now.minute <= 30;
  }

  Future<GameSession> _connectGame(
    Account a, {
    required SettingsRepo settings,
  }) async {
    final fn = _connectGameFn;
    if (fn != null) return fn(a, settings);
    final uid = a.uid;
    if (uid == null || a.token.isEmpty) {
      throw const SessionException('没有可用的 uid/token');
    }
    final session = await GameSession.connect(
      uid: uid,
      token: a.token,
      log: log,
      // gate 地址不对外开放设置（DEV.md §0.1：现在是内置 8 IP 轮询）。
      gateOverride: null,
    );
    // token 可能过期/被换 → 用服务端返回的校正角色名
    final auth = session.authBody;
    final name = (auth is Map && auth['user'] is Map)
        ? (auth['user'] as Map)['name']
        : null;
    if (name != null && '$name'.isNotEmpty && '$name' != a.roleName) {
      a.roleName = '$name';
      await repos.putAccount(a);
    }
    return session;
  }

  /// 「登录」（账号页「登录」按钮 / 日常页右键）：对齐官方动作链 ——
  /// 连游戏读 `user.records` 合并存档列表并落盘。**不读整档** ——
  /// 官方「登录」≠「进入游戏」，整档只在 [enterSlot] 读一次（DEV.md §0.3）。
  ///
  /// [freshLogin]：`true`（登录按钮，默认）必先换新 token（免密优先、密码兜底）。
  /// [reuse]（P5）：在线连接直接复用 —— 此时**不新建也不关闭**（长连接保持
  /// 在线）；为 null 才走自建临时连接并在收尾关闭（离线的低频操作）。
  Future<String> login(
    Account a, {
    required SettingsRepo settings,
    bool freshLogin = true,
    GameSession? reuse,
  }) async {
    final owned = reuse == null;
    final session =
        reuse ?? await connect(a, settings: settings, freshLogin: freshLogin);
    try {
      final payload = AuthPayload.parse(session.authBody);
      if (payload.slots.isEmpty) {
        throw const SessionException('auth 未返回存档槽');
      }
      a.mergeSlots([
        for (final s in payload.slots)
          (
            index: s.index,
            status: s.status,
            roleName: s.roleName,
            roleLevel: s.roleLevel,
            roleName2: s.roleName2,
            roleLevel2: s.roleLevel2,
            createdAt: s.createdAt,
            blockTime: s.blockTime,
          ),
      ], at: clock.now());
      await repos.putAccount(a);

      final parts = a.slots.map(
        (s) => switch (s.status) {
          1 =>
            s.rolesLabel.isEmpty
                ? '档${s.index}（有存档）'
                : '档${s.index}（有存档·${s.rolesLabel} Lv.${s.roleLevel}）',
          0 => '档${s.index}（空）',
          3 => '档${s.index}（已封号）',
          _ => '档${s.index}（未探测）',
        },
      );
      // 全量档位明细只进 debug：8 个档位拼一行 140+ 字，日志里没人看得完。
      log.debug('login', '${a.label}：${parts.join('、')}');
      final occupied = a.slots.where((s) => s.status == 1).length;
      log.debug('login', '${a.label}：${a.slots.length} 个存档槽，$occupied 个有存档');
      return 'OK：${parts.join('、')}';
    } finally {
      if (owned) {
        try {
          await session.close();
        } on Object {
          /* 已断开 */
        }
      }
    }
  }
}
