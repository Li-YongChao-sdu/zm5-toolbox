import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/auth/http_session.dart';
import 'package:zm5/auth/login.dart';
import 'package:zm5/core/clock.dart';
import 'package:zm5/core/logger.dart';
import 'package:zm5/data/repos.dart';
import 'package:zm5/data/store.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/game/archive.dart';
import 'package:zm5/game/session.dart';
import 'package:zm5/services/account_service.dart';
import 'package:zm5/services/login_flow.dart';
import 'package:zm5/services/save_state.dart';
import 'package:zm5/services/snapshot_service.dart';

/// 假会话：可配 `deleteRecord` 等发包的返回，测试不断言其它成员。
class _FakeSession implements GameSession {
  _FakeSession({Object? requestResp, this.authBody, Map<int, Object?>? entries})
    : requestResp = requestResp ?? const {'code': 200},
      entries = entries ?? const {};

  final Object? requestResp;
  final List<(String, Object?)> sent = [];

  @override
  Object? authBody;

  @override
  String roleName = '';

  @override
  int slotCount = 0;

  final Map<int, Object?> entries;

  @override
  Future<Object?> entry({int index = 0}) async => entries[index];

  @override
  Future<Object?> request(
    String route,
    Object? body, {
    Duration timeout = const Duration(seconds: 20),
    bool skipSecondPassword = false,
  }) async {
    sent.add((route, body));
    return requestResp;
  }

  @override
  Future<void> close() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('假会话不碰成员');
}

/// 凭据刷新路径（源码依据：LoginProxy.as 的 getAuth 优先、login4399 兜底）。
///
/// 1. 保存了 Cookie → 先 `user_auth` 免密换 token，绝不碰密码登录；
/// 2. 免密失败 → 才走全量登录，登录后 Cookie 落盘供下次免密；
/// 3. 没有 Cookie → 直接全量登录，登录成功 Cookie 落盘。
void main() {
  late Directory tmp;
  late JsonStore store;
  late JsonRepos repos;
  late SettingsRepo settings;
  late Logger log;

  setUp(() async {
    tmp = Directory.systemTemp.createTempSync('zm5_svc');
    store = JsonStore('${tmp.path}${Platform.pathSeparator}store.json');
    await store.load();
    repos = JsonRepos(store);
    settings = SettingsRepo(store);
    log = Logger()..minLevel = LogLevel.error;
  });

  tearDown(() {
    try {
      tmp.deleteSync(recursive: true);
    } on Object {
      /* Windows 上偶发占用，忽略 */
    }
  });

  Account account({Map<String, String> cookies = const {}}) => Account(
    id: 'a1',
    label: '测试',
    username: 'user4399',
    password: 'pw',
    uid: 2803138983,
    token: '2803138983|user4399|旧名|111|sig',
    webCookies: cookies,
  );

  const authDead = SessionException('auth 失败：ConnectionClosed: 服务端断开');

  group('游戏服连不上 → 按官方节拍重连', () {
    /// 直接构造 [AccountLoginFlow]（重连的随机等待 / 超可以注入）。
    AccountLoginFlow flowWith({
      required Future<GameSession> Function(Account, SettingsRepo) connect,
      Random? random,
      Future<void> Function(Duration)? sleep,
      Clock clock = const SystemClock(),
    }) => AccountLoginFlow(
      repos: repos,
      log: log,
      clock: clock,
      connectGameFn: connect,
      userAuthFn: (sess, username, uid) async =>
          '2803138983|user4399|旧名|111|sig2',
      loginFn: (u, p) async => throw StateError('不应走密码登录'),
      random: random,
      reconnectSleep: sleep,
    );

    GameNodeUnreachable unreachable() => const GameNodeUnreachable(
      host: 'g1-zm5.4399zmxy.com',
      port: 3210,
      cause: SocketException('Connection timed out'),
    );

    test('等待是官方的随机 9~13 秒', () {
      final r = Random(7);
      final seens = <int>[];
      for (var i = 0; i < 400; i++) {
        seens.add(loginReconnectDelay(r).inSeconds);
      }
      expect(seens.every((s) => s >= 9 && s <= 13), isTrue);
      expect(seens.toSet().length, 5, reason: '9/10/11/12/13 都要能取到');
    });

    test('第 1、2 次连不上 → 等随机 9~13 秒再连，第 3 次成功 → 已登录', () async {
      var calls = 0;
      final waits = <int>[];
      final flow = flowWith(
        connect: (a, st) async {
          calls++;
          if (calls < loginReconnectTries) throw unreachable();
          return _FakeSession();
        },
        sleep: (d) async => waits.add(d.inSeconds),
      );
      final a = account()..token = '2803138983|user4399|旧名|111|sig';
      final s = await flow.connect(a, settings: settings);
      expect(s, isNotNull);
      expect(calls, loginReconnectTries);
      expect(waits, hasLength(loginReconnectTries - 1));
      expect(waits.every((w) => w >= 9 && w <= 13), isTrue);
    });

    test('3 次都连不上 → 抛人话报错（区服服务器），不无限重试', () async {
      var calls = 0;
      final flow = flowWith(
        connect: (a, st) async {
          calls++;
          throw unreachable();
        },
        sleep: (d) async {},
      );
      final a = account()..token = '2803138983|user4399|旧名|111|sig';
      await expectLater(
        flow.connect(a, settings: settings),
        throwsA(isA<SessionException>().having(
          (e) => e.message,
          'message',
          allOf(contains('区服服务器'), contains('不是你的网络')),
        )),
      );
      expect(calls, loginReconnectTries);
      expect(a.loginState, LoginState.failed);
    });

    test('7:00~7:30 用官方维护话术', () async {
      final flow = flowWith(
        connect: (a, st) async => throw unreachable(),
        sleep: (d) async {},
        clock: FakeClock(DateTime(2026, 10, 29, 7, 5)),
      );
      final a = account()..token = '2803138983|user4399|旧名|111|sig';
      await expectLater(
        flow.connect(a, settings: settings),
        throwsA(isA<SessionException>().having(
          (e) => e.message,
          'message',
          contains('服务器维护中'),
        )),
      );
    });

    test('凭据类 / 门牌类失败不按 9~13 秒节拍重连', () async {
      var calls = 0;
      final flow = flowWith(
        connect: (a, st) async {
          calls++;
          throw const SessionException('queryEntry 返回错误');
        },
        sleep: (d) async => fail('非游戏服建连失败不该等'),
      );
      final a = account()..token = '2803138983|user4399|旧名|111|sig';
      await expectLater(
        flow.connect(a, settings: settings),
        throwsA(isA<SessionException>()),
      );
      expect(calls, 1);
    });

    test('gate 全失败 → 直接抛 GateUnreachable，不按 9~13 秒重连', () async {
      var calls = 0;
      final flow = flowWith(
        connect: (a, st) async {
          calls++;
          throw GateUnreachable(
            tried: const <String>['82.157.236.253', '101.43.232.80'],
            cause: SocketException('Connection timed out'),
          );
        },
        sleep: (d) async => fail('gate 失败不该等 9~13 秒'),
      );
      final a = account()..token = '2803138983|user4399|旧名|111|sig';
      await expectLater(
        flow.connect(a, settings: settings),
        throwsA(isA<GateUnreachable>().having(
          (e) => e.message,
          'message',
          allOf(contains('登录入口'), contains('网络波动')),
        )),
      );
      expect(calls, 1);
    });
  });

  group('connect 凭据刷新', () {
    test('Cookie 还在时免密换 token，不碰密码登录', () async {
      final a = account(cookies: {'USESSIONID': 'abc'});
      var userAuthCalls = 0;
      var loginCalls = 0;
      var gameCalls = 0;
      final svc = AccountService(
        repos: repos,
        log: log,
        connectGameFn: (acc, st) async {
          gameCalls++;
          if (gameCalls == 1) throw authDead;
          throw const SessionException('第二次连接到此为止');
        },
        userAuthFn: (sess, username, uid) async {
          userAuthCalls++;
          expect(sess.cookies['USESSIONID'], 'abc', reason: '免密要带上保存的 Cookie');
          expect(username, 'user4399');
          expect(uid, 2803138983);
          return '2803138983|user4399|新名|999|sig2';
        },
        loginFn: (u, p) async {
          loginCalls++;
          throw StateError('免密通道可用时不允许走密码登录');
        },
      );

      await expectLater(
        svc.connect(a, settings: settings),
        throwsA(
          isA<SessionException>().having(
            (e) => e.message,
            'message',
            '第二次连接到此为止',
          ),
        ),
      );
      expect(userAuthCalls, 1);
      expect(loginCalls, 0);
      expect(gameCalls, 2, reason: '换凭据后再连一次（P1 换通道不算重试）');
      expect(a.token, '2803138983|user4399|新名|999|sig2');
      expect(a.roleName, '新名');
      expect(a.webCookies['USESSIONID'], 'abc', reason: '免密后 Cookie 保持落盘');
    });

    test('老账号只有 Cookie、没有 uid：免密从 Pauth 补出 uid', () async {
      final a = Account(
        id: 'a1',
        label: '测试',
        username: 'user4399',
        password: 'pw',
        webCookies: const {'Pauth': '2803138983|user4399|测试|111|sig'},
      );
      int? seenUid;
      final svc = AccountService(
        repos: repos,
        log: log,
        connectGameFn: (acc, st) async =>
            throw const SessionException('到此为止'),
        userAuthFn: (sess, username, uid) async {
          seenUid = uid;
          return '2803138983|user4399|新名|999|sig2';
        },
        loginFn: (u, p) async =>
            fail('能从 Cookie 补出 uid 时不该走密码登录'),
      );

      await expectLater(
        svc.connect(a, settings: settings),
        throwsA(isA<SessionException>()),
      );
      expect(seenUid, 2803138983, reason: 'Pauth 第一段就是 uid');
      expect(a.uid, 2803138983, reason: '补出的 uid 落盘，下次免密直接用');
      expect(a.token, '2803138983|user4399|新名|999|sig2');
    });

    test('免密失败才回退密码登录，登录后新 Cookie 落盘', () async {
      final a = account(cookies: {'USESSIONID': 'stale'});
      var userAuthCalls = 0;
      var loginCalls = 0;
      final svc = AccountService(
        repos: repos,
        log: log,
        connectGameFn: (acc, st) async => throw authDead,
        userAuthFn: (sess, username, uid) async {
          userAuthCalls++;
          throw const LoginException('user_auth 失败：Error');
        },
        loginFn: (u, p) async {
          loginCalls++;
          final s = HttpSession()..setCookie('USESSIONID', 'fresh');
          return LoginResult(
            uid: 2803138983,
            token: '2803138983|user4399|新角色|888|sig3',
            session: s,
          );
        },
      );

      // 第一次 auth 失效 → 免密失败 → 密码登录换凭据 → 第二次连接成功返回不了
      // GameSession，这里让它抛一个与 auth 无关的错来收尾，断言只看刷新行为。
      await expectLater(
        svc.connect(a, settings: settings),
        throwsA(isA<SessionException>()),
      );
      expect(userAuthCalls, 1, reason: '免密只试一次');
      expect(loginCalls, 1, reason: '免密失败后才密码登录');
      expect(a.token, '2803138983|user4399|新角色|888|sig3');
      expect(a.roleName, '新角色');
      expect(a.webCookies['USESSIONID'], 'fresh', reason: '新 Cookie 落盘供下次免密');
    });

    test('login(freshLogin: false)（会话内复用 token 的轻量路径）：'
        '复用手里 token，不发 user_auth 不碰密码登录', () async {
      final a = account(cookies: {'USESSIONID': 'abc'});
      const oldToken = '2803138983|user4399|旧名|111|sig';
      expect(a.token, oldToken);
      var userAuthCalls = 0;
      var loginCalls = 0;
      final fake = _FakeSession(
        authBody: {
          'code': 200,
          'user': {
            'uid': 2803138983,
            'name': '测试',
            'recordCount': 1,
            'records': [
              {
                'index': 0,
                'status': 1,
                'p1': {'name': '瑶瑶', 'level': 33},
              },
            ],
          },
        },
        entries: {
          0: {
            'code': 200,
            'info': {
              'bag': {'item': {}},
            },
          },
        },
      );
      final svc = AccountService(
        repos: repos,
        log: log,
        connectGameFn: (acc, st) async {
          expect(acc.token, oldToken, reason: '刷新必须复用手里已有的 token');
          return fake;
        },
        userAuthFn: (sess, username, uid) async {
          userAuthCalls++;
          throw StateError('刷新不该发 user_auth');
        },
        loginFn: (u, p) async {
          loginCalls++;
          throw StateError('刷新不该碰密码登录');
        },
      );

      final msg = await svc.login(a, settings: settings, freshLogin: false);
      expect(msg, isNotEmpty);
      expect(userAuthCalls, 0, reason: '轻量路径：不换凭据');
      expect(loginCalls, 0);
      expect(a.token, oldToken, reason: 'token 原样保留');
      expect(a.loginState, LoginState.ok);
      expect(a.slots.where((s) => s.occupied).length, 1, reason: '存档槽照常合并');
    });

    test('没有 Cookie 时直接密码登录，成功后 Cookie 落盘', () async {
      final a = account();
      a.token = '';
      var loginCalls = 0;
      var userAuthCalls = 0;
      final svc = AccountService(
        repos: repos,
        log: log,
        connectGameFn: (acc, st) async {
          throw const SessionException('第一次连接就到此为止');
        },
        userAuthFn: (sess, username, uid) async {
          userAuthCalls++;
          throw StateError('没有 Cookie 时不允许调 user_auth');
        },
        loginFn: (u, p) async {
          loginCalls++;
          final s = HttpSession()..setCookie('USESSIONID', 'brandnew');
          return LoginResult(
            uid: 2803138983,
            token: '2803138983|user4399|名字|777|sig4',
            session: s,
          );
        },
      );

      await expectLater(
        svc.connect(a, settings: settings),
        throwsA(isA<SessionException>()),
      );
      expect(loginCalls, 1);
      expect(userAuthCalls, 0);
      expect(a.token, '2803138983|user4399|名字|777|sig4');
      expect(a.webCookies['USESSIONID'], 'brandnew');
      final saved = repos.account('a1');
      expect(
        saved?.webCookies['USESSIONID'],
        'brandnew',
        reason: 'Cookie 要写进 store',
      );
    });
  });

  group('freshLogin（「登录」按钮语义：对齐官方每次点登录必换新 token）', () {
    test('手里已有 token+Cookie → 仍先免密换新 token 再连接', () async {
      final a = account(cookies: {'USESSIONID': 'abc'});
      var userAuthCalls = 0;
      var gameCalls = 0;
      final svc = AccountService(
        repos: repos,
        log: log,
        connectGameFn: (acc, st) async {
          gameCalls++;
          expect(
            acc.token,
            '2803138983|user4399|新名|999|sig2',
            reason: '连接必须用刚换的新 token，不是手里旧的',
          );
          return _FakeSession();
        },
        userAuthFn: (sess, username, uid) async {
          userAuthCalls++;
          return '2803138983|user4399|新名|999|sig2';
        },
        loginFn: (u, p) async => throw StateError('免密可用时不允许密码登录'),
      );

      await svc.connect(a, settings: settings, freshLogin: true);
      expect(
        userAuthCalls,
        1,
        reason: '对齐官方：启动后首次点登录必走 Auth()（_authed=false → 必换 token）',
      );
      expect(gameCalls, 1);
      expect(a.loginState, LoginState.ok);
    });

    test('无 Cookie 只有旧 token → 走密码登录换新 token', () async {
      final a = account(); // 无 Cookie，有旧 token
      var loginCalls = 0;
      var gameCalls = 0;
      final svc = AccountService(
        repos: repos,
        log: log,
        connectGameFn: (acc, st) async {
          gameCalls++;
          expect(
            acc.token,
            '2803138983|user4399|新角色|888|sig3',
            reason: '旧 token 不得直接用，必须换新',
          );
          return _FakeSession();
        },
        userAuthFn: (sess, username, uid) async =>
            throw StateError('没有 Cookie 不允许调 user_auth'),
        loginFn: (u, p) async {
          loginCalls++;
          final s = HttpSession()..setCookie('USESSIONID', 'fresh');
          return LoginResult(
            uid: 2803138983,
            token: '2803138983|user4399|新角色|888|sig3',
            session: s,
          );
        },
      );

      await svc.connect(a, settings: settings, freshLogin: true);
      expect(loginCalls, 1, reason: 'freshLogin 不复用旧 token，凭据链走满');
      expect(gameCalls, 1);
      expect(a.webCookies['USESSIONID'], 'fresh');
      expect(a.loginState, LoginState.ok);
    });

    test('freshLogin 免密成功 → 不碰密码登录', () async {
      final a = account(cookies: {'USESSIONID': 'abc'});
      var loginCalls = 0;
      final svc = AccountService(
        repos: repos,
        log: log,
        connectGameFn: (acc, st) async => _FakeSession(),
        userAuthFn: (sess, username, uid) async =>
            '2803138983|user4399|新名|999|sig2',
        loginFn: (u, p) async {
          loginCalls++;
          throw StateError('免密成功不允许密码登录');
        },
      );

      await svc.connect(a, settings: settings, freshLogin: true);
      expect(loginCalls, 0);
      expect(a.token, '2803138983|user4399|新名|999|sig2');
    });

    test('freshLogin 换到的新 token 仍被判 auth 失效 → 凭据链到头，'
        '不二次换凭据，直接 failed', () async {
      final a = account(cookies: {'USESSIONID': 'abc'});
      var userAuthCalls = 0;
      var gameCalls = 0;
      final svc = AccountService(
        repos: repos,
        log: log,
        connectGameFn: (acc, st) async {
          gameCalls++;
          throw authDead;
        },
        userAuthFn: (sess, username, uid) async {
          userAuthCalls++;
          return '2803138983|user4399|新名|999|sig2';
        },
        loginFn: (u, p) async => throw StateError('免密可用不允许密码登录'),
      );

      await expectLater(
        svc.connect(a, settings: settings, freshLogin: true),
        throwsA(isA<SessionException>()),
      );
      expect(
        userAuthCalls,
        1,
        reason: '刚签发的新 token 再失效不值得再换一次（与 !hadToken 路径一致）',
      );
      expect(gameCalls, 1, reason: '不换凭据重连第二次');
      expect(a.loginState, LoginState.failed);
    });
  });

  group('登录态 = 凭据态（P-A-3）', () {
    test('refreshToken 只换凭据，不把登录态置 ok（换 token ≠ 登录成功）', () async {
      final a = account()..token = '';
      final svc = AccountService(
        repos: repos,
        log: log,
        loginFn: (u, p) async =>
            LoginResult(uid: 1, token: '1|u|角色|1|sig', session: HttpSession()),
      );
      await svc.refreshToken(a);
      expect(a.token, '1|u|角色|1|sig');
      expect(a.uid, 1);
      expect(
        a.loginState,
        LoginState.none,
        reason: '只换凭据：ok 由 connect() 连上之后才收（登录中不能显示「已登录」）',
      );
      expect(a.lastLoginAt, isNull, reason: 'lastLoginAt 只在真正连上时写');
      expect(repos.account('a1')?.canConnect, isTrue, reason: '凭据已就绪');
    });

    test('refreshToken 失败 → 内存态 failed + loginMessage；不落盘 + 原样抛出', () async {
      final a = account()..token = '';
      final svc = AccountService(
        repos: repos,
        log: log,
        loginFn: (u, p) async => throw const LoginException('4399 限流，请稍后再试'),
      );
      await expectLater(svc.refreshToken(a), throwsA(isA<LoginException>()));
      expect(a.loginState, LoginState.failed);
      expect(a.loginMessage, contains('限流'));
      expect(
        repos.account('a1')?.loginState,
        LoginState.failed,
        reason: '失败态也走会话内重读（徽章显示登录失败）',
      );
      expect(a.canConnect, isFalse, reason: '失败不得留半截凭据');
    });

    test('登录按钮（freshLogin）：换 token 期间仍是「登录中」，连上才「已登录」', () async {
      final a = account(cookies: {'USESSIONID': 'abc'});
      final seen = <LoginState>[];
      final svc = AccountService(
        repos: repos,
        log: log,
        connectGameFn: (acc, st) async {
          // 连游戏那一刻 UI 看到的状态 —— 用户反馈缺陷的判据。
          seen.add(acc.loginState);
          return _FakeSession();
        },
        userAuthFn: (sess, u, uid) async => '2803138983|user4399|新名|222|sig',
        loginFn: (u, p) async => throw StateError('免密成功不该走密码登录'),
      );

      await svc.connect(a, settings: settings, freshLogin: true);
      expect(seen, [
        LoginState.loggingIn,
      ], reason: '换到 token 不算登录成功：连上门之前必须显示「登录中」');
      expect(a.loginState, LoginState.ok);
    });

    test('登录成功 → repos 会话内重读保留 loginState；JSON 永远不含运行时键'
        '（重启即未登录）', () async {
      final a = account();
      final svc = AccountService(
        repos: repos,
        log: log,
        connectGameFn: (acc, st) async => _FakeSession(),
        userAuthFn: (sess, u, uid) async => throw StateError('有 token 不该免密'),
        loginFn: (u, p) async => throw StateError('有 token 不该密码登录'),
      );
      await svc.connect(a, settings: settings);
      expect(a.loginState, LoginState.ok);

      // UI 刷新链 refreshAccounts → repos.accounts()/account() 重读：
      // 会话内必须保留，否则登录成功后徽章回退「未登录」。
      expect(repos.account('a1')?.loginState, LoginState.ok);
      expect(repos.accounts().single.loginState, LoginState.ok);

      // 不落盘的真正判据：原始 JSON 无该键 —— 重启（新进程读盘）即未登录。
      final raw = store.listOf('accounts').single;
      expect(
        raw.containsKey('loginState'),
        isFalse,
        reason: '对齐官方 GameData.isLogin：登录态不进 store.json',
      );
      expect(raw.containsKey('loginMessage'), isFalse);
    });

    test('显式退出登录：凭据态回落「未登录」（P5；非自愿掉线不降级）', () async {
      final a = account();
      final svc = AccountService(
        repos: repos,
        log: log,
        connectGameFn: (acc, st) async => _FakeSession(),
        userAuthFn: (sess, u, uid) async => throw StateError('有 token 不该免密'),
        loginFn: (u, p) async => throw StateError('有 token 不该密码登录'),
      );
      await svc.connect(a, settings: settings);
      expect(a.loginState, LoginState.ok);

      await svc.logout(a);
      expect(
        a.loginState,
        LoginState.none,
        reason: '显式退出 = 未登录（徽章不能停在「已登录」与「登录」按钮矛盾）',
      );
      expect(a.loginMessage, isEmpty);
      expect(
        repos.account('a1')?.loginState,
        LoginState.none,
        reason: '会话内重读也要回落',
      );
    });

    test('免密换 token 成功但连接失败 → failed（换 token ≠ 登录成功）', () async {
      final a = account(cookies: {'USESSIONID': 'abc'});
      var gameCalls = 0;
      final svc = AccountService(
        repos: repos,
        log: log,
        connectGameFn: (acc, st) async {
          gameCalls++;
          if (gameCalls == 1) throw authDead;
          throw const SessionException('网络不通');
        },
        userAuthFn: (sess, username, uid) async =>
            '2803138983|user4399|新名|999|sig2',
        loginFn: (u, p) async => throw StateError('不允许走密码登录'),
      );
      await expectLater(
        svc.connect(a, settings: settings),
        throwsA(isA<SessionException>()),
      );
      expect(a.loginState, LoginState.failed,
          reason: '没连上就是登录失败 —— 换到 token 不算登录成功（用户反馈）');
      expect(a.canConnect, isTrue, reason: '凭据仍有效：下次 connect 直接复用，不用重登 4399');
    });

    test('换凭据后 auth 仍被判失效 → failed（凭据链到头）', () async {
      final a = account(cookies: {'USESSIONID': 'abc'});
      final svc = AccountService(
        repos: repos,
        log: log,
        connectGameFn: (acc, st) async => throw authDead,
        userAuthFn: (sess, username, uid) async =>
            '2803138983|user4399|新名|999|sig2',
        loginFn: (u, p) async => throw StateError('不允许走密码登录'),
      );
      await expectLater(
        svc.connect(a, settings: settings),
        throwsA(isA<SessionException>()),
      );
      expect(a.loginState, LoginState.failed);
      expect(a.loginMessage, isNotEmpty);
      expect(
        repos.account('a1')?.loginState,
        LoginState.failed,
        reason: '失败态会话内重读保留（徽章显登录失败）；不落盘由 JSON 无键保证',
      );
    });

    test('无 token 直连：新 token 被判 auth 失效 → failed（徽章不得停留已登录）', () async {
      final a = account(cookies: {'USESSIONID': 'abc'})..token = '';
      var userAuthCalls = 0;
      final svc = AccountService(
        repos: repos,
        log: log,
        connectGameFn: (acc, st) async => throw authDead,
        userAuthFn: (sess, username, uid) async {
          userAuthCalls++;
          return '2803138983|user4399|新名|999|sig2';
        },
        loginFn: (u, p) async => throw StateError('免密可用不允许密码登录'),
      );
      await expectLater(
        svc.connect(a, settings: settings),
        throwsA(isA<SessionException>()),
      );
      expect(userAuthCalls, 1, reason: '刚签发的新凭据已试过，不二次换凭据');
      expect(
        a.loginState,
        LoginState.failed,
        reason: 'auth 被拒 = 凭据链到头（此前 mint 置 ok 后 settle 是 no-op → 恒显已登录）',
      );
    });

    test('凭据链全断（免密+密码都失败）→ failed 带原因', () async {
      final a = account(cookies: {'USESSIONID': 'stale'})..token = '';
      final svc = AccountService(
        repos: repos,
        log: log,
        connectGameFn: (acc, st) async => throw authDead,
        userAuthFn: (sess, username, uid) async =>
            throw const LoginException('user_auth 失败：Cookie 过期'),
        loginFn: (u, p) async => throw const LoginException('4399 限流'),
      );
      await expectLater(
        svc.connect(a, settings: settings),
        throwsA(isA<LoginException>()),
      );
      expect(a.loginState, LoginState.failed);
      expect(a.loginMessage, contains('限流'));
    });
  });

  group('connect 过渡态（Fix-3：连接期间 UI 显示登录中）', () {
    test('直连：游戏连接阶段=loggingIn，成功收 ok + lastLoginAt 落盘', () async {
      final a = account();
      var seenInGame = LoginState.none;
      final svc = AccountService(
        repos: repos,
        log: log,
        connectGameFn: (acc, st) async {
          seenInGame = acc.loginState;
          return _FakeSession();
        },
        userAuthFn: (sess, username, uid) async =>
            throw StateError('有 token 不该免密'),
        loginFn: (u, p) async => throw StateError('有 token 不该密码登录'),
      );

      await svc.connect(a, settings: settings);
      expect(seenInGame, LoginState.loggingIn, reason: '连接阶段要给 UI 一个「登录中」过渡态');
      expect(a.loginState, LoginState.ok, reason: '直连成功当前不置 ok（缺陷），修后必须收 ok');
      expect(a.lastLoginAt, isNotNull);
      expect(
        repos.account('a1')?.loginState,
        LoginState.ok,
        reason: '会话内重读保留 ok（重启即未登录由 JSON 无键保证）',
      );
    });

    test('直连网络失败 → 收 failed，不悬在登录中', () async {
      final a = account();
      final svc = AccountService(
        repos: repos,
        log: log,
        connectGameFn: (acc, st) async => throw const SessionException('网络不通'),
        userAuthFn: (sess, username, uid) async =>
            throw StateError('有 token 不该免密'),
        loginFn: (u, p) async => throw StateError('有 token 不该密码登录'),
      );

      await expectLater(
        svc.connect(a, settings: settings),
        throwsA(isA<SessionException>()),
      );
      expect(
        a.loginState,
        LoginState.failed,
        reason: '失败路径不能悬在 loggingIn（凭据 ok 不降级的契约在下一组）',
      );
      expect(repos.account('a1')?.loginState, LoginState.failed);
    });

    test('传输层原始异常（非 SessionException）+ freshLogin → 收 failed', () async {
      final a = account(cookies: {'USESSIONID': 'abc'});
      final svc = AccountService(
        repos: repos,
        log: log,
        // 实测缺陷：gate TLS 超时抛的是原始 SocketException（没包成
        // SessionException），旧代码只 catch SessionException → 状态停在 ok。
        connectGameFn: (acc, st) async =>
            throw const SocketException('Connection timed out'),
        userAuthFn: (sess, username, uid) async =>
            '2803138983|user4399|新名|222|sig',
        loginFn: (u, p) async => throw StateError('免密成功不该走密码登录'),
      );

      await expectLater(
        svc.connect(a, settings: settings, freshLogin: true),
        throwsA(isA<SocketException>()),
      );
      expect(
        a.loginState,
        LoginState.failed,
        reason: '换 token 成功（ok）≠ 登录成功：没连上不能显示「已登录」',
      );
      expect(repos.account('a1')?.loginState, LoginState.failed);
    });
  });

  group('删除存档（对齐官方 RecordMediator.as 动作序列）', () {
    Account twoSlots() => account()
      ..mergeSlots([
        (
          index: 0,
          status: 1,
          roleName: '悟空',
          roleLevel: 45,
          roleName2: '',
          roleLevel2: 0,
          createdAt: null,
          blockTime: null,
        ),
        (
          index: 1,
          status: 1,
          roleName: '唐僧',
          roleLevel: 30,
          roleName2: '',
          roleLevel2: 0,
          createdAt: null,
          blockTime: null,
        ),
      ], at: DateTime(2026, 10, 3));

    test('200 → 发 deleteRecord {index} 并清槽落盘，相邻槽不动', () async {
      final a = twoSlots();
      final fake = _FakeSession(
        requestResp: const {'code': 200, 'recordCount': 1},
      );
      final svc = AccountService(
        repos: repos,
        log: log,
        connectGameFn: (acc, st) async => fake,
        userAuthFn: (sess, username, uid) async =>
            throw StateError('有 token 不该免密'),
        loginFn: (u, p) async => throw StateError('有 token 不该密码登录'),
      );

      await svc.deleteSlot(a, 0, settings: settings);

      expect(fake.sent, hasLength(1));
      expect(fake.sent.single.$1, 'connector.roleHandler.deleteRecord');
      expect(fake.sent.single.$2, <String, Object?>{'index': 0});
      final s0 = a.slots.firstWhere((s) => s.index == 0);
      expect(s0.status, 0, reason: '官方 removeRecordByIndex → 本地清槽');
      expect(s0.roleName, isEmpty);
      expect(s0.roleLevel, 0);
      expect(s0.probedAt, isNotNull, reason: '删档记一次探测时间（元数据）');
      expect(s0.plans, isNotEmpty, reason: '日常方案是本地配置，保留');
      expect(
        a.slots.firstWhere((s) => s.index == 1).status,
        1,
        reason: '相邻槽不动',
      );
      final saved = repos.account('a1')!;
      expect(
        saved.slots.firstWhere((s) => s.index == 0).status,
        0,
        reason: '清槽要落盘',
      );
    });

    test('只剩最后一个存档 → 拦截：不连接不发包', () async {
      final a = account()
        ..mergeSlots([
          (
            index: 0,
            status: 1,
            roleName: '悟空',
            roleLevel: 45,
            roleName2: '',
            roleLevel2: 0,
            createdAt: null,
            blockTime: null,
          ),
        ], at: DateTime(2026, 10, 3));
      var connected = false;
      final fake = _FakeSession();
      final svc = AccountService(
        repos: repos,
        log: log,
        connectGameFn: (acc, st) async {
          connected = true;
          return fake;
        },
        userAuthFn: (sess, username, uid) async => throw StateError('不该免密'),
        loginFn: (u, p) async => throw StateError('不该密码登录'),
      );

      await expectLater(
        svc.deleteSlot(a, 0, settings: settings),
        throwsA(
          isA<SessionException>().having(
            (e) => e.message,
            'message',
            contains('最后一个存档'),
          ),
        ),
      );
      expect(connected, isFalse, reason: '官方 createRemoveWarnBar 先拦再谈连接');
      expect(fake.sent, isEmpty);
      expect(a.slots.first.status, 1, reason: '本地数据不动');
    });

    test('非 200 → 原样抛出，不清槽', () async {
      final a = twoSlots();
      final fake = _FakeSession(requestResp: const {'code': 500, 'msg': '忙碌'});
      final svc = AccountService(
        repos: repos,
        log: log,
        connectGameFn: (acc, st) async => fake,
        userAuthFn: (sess, username, uid) async => throw StateError('不该免密'),
        loginFn: (u, p) async => throw StateError('不该密码登录'),
      );

      await expectLater(
        svc.deleteSlot(a, 0, settings: settings),
        throwsA(isA<SessionException>()),
      );
      expect(
        a.slots.firstWhere((s) => s.index == 0).status,
        1,
        reason: '没删成不能本地清槽',
      );
    });
  });

  group('创建存档（对齐官方 CreateRoleMediator 动作序列）', () {
    Account oneEmpty() => account()
      ..mergeSlots([
        (
          index: 0,
          status: 0,
          roleName: '',
          roleLevel: 0,
          roleName2: '',
          roleLevel2: 0,
          createdAt: null,
          blockTime: null,
        ),
        (
          index: 1,
          status: 1,
          roleName: '唐僧',
          roleLevel: 30,
          roleName2: '',
          roleLevel2: 0,
          createdAt: null,
          blockTime: null,
        ),
      ], at: DateTime(2026, 10, 3));

    AccountService svcWith(_FakeSession fake) => AccountService(
      repos: repos,
      log: log,
      connectGameFn: (acc, st) async => fake,
      userAuthFn: (sess, username, uid) async =>
          throw StateError('有 token 不该免密'),
      loginFn: (u, p) async => throw StateError('有 token 不该密码登录'),
    );

    test('200 → 发 {index,isNewPlayer,roleId1}，本地建槽并回填角色', () async {
      final a = oneEmpty();
      final fake = _FakeSession(
        requestResp: const {
          'code': 200,
          'record': {
            'index': 0,
            'status': 1,
            'p1': {'name': '孙悟空', 'level': 1},
          },
        },
      );
      final svc = svcWith(fake);

      await svc.createSlot(a, 0, roleIds: [2001], settings: settings);

      expect(fake.sent, hasLength(1));
      expect(fake.sent.single.$1, 'connector.roleHandler.createRecord');
      expect(fake.sent.single.$2, <String, Object?>{
        'index': 0,
        'isNewPlayer': true,
        'roleId1': 2001,
      });
      final s0 = a.slots.firstWhere((s) => s.index == 0);
      expect(s0.status, 1, reason: '官方 buildFromObject(record) → 本地建槽');
      expect(s0.roleName, '孙悟空');
      expect(s0.roleLevel, 1);
      expect(
        a.slots.firstWhere((s) => s.index == 1).roleName,
        '唐僧',
        reason: '相邻槽不动',
      );
      final saved = repos.account('a1')!;
      expect(
        saved.slots.firstWhere((s) => s.index == 0).status,
        1,
        reason: '建槽要落盘',
      );
    });

    test('双角色 → body 带 roleId2', () async {
      final a = oneEmpty();
      final fake = _FakeSession(
        requestResp: const {
          'code': 200,
          'record': {
            'index': 0,
            'status': 1,
            'p1': {'name': '孙悟空', 'level': 1},
            'p2': {'name': '唐三藏', 'level': 1},
          },
        },
      );
      final svc = svcWith(fake);

      await svc.createSlot(a, 0, roleIds: [2001, 2002], settings: settings);

      expect(fake.sent.single.$2, <String, Object?>{
        'index': 0,
        'isNewPlayer': true,
        'roleId1': 2001,
        'roleId2': 2002,
      });
      final s0 = a.slots.firstWhere((s) => s.index == 0);
      expect(s0.roleName2, '唐三藏', reason: 'p2 也回填');
    });

    test('roleIds 个数非法 → 直接抛，不连接', () async {
      final a = oneEmpty();
      var connected = false;
      final fake = _FakeSession();
      final svc = AccountService(
        repos: repos,
        log: log,
        connectGameFn: (acc, st) async {
          connected = true;
          return fake;
        },
        userAuthFn: (sess, username, uid) async => throw StateError('x'),
        loginFn: (u, p) async => throw StateError('x'),
      );

      await expectLater(
        svc.createSlot(a, 0, roleIds: const [], settings: settings),
        throwsA(isA<SessionException>()),
      );
      expect(connected, isFalse);
      expect(fake.sent, isEmpty);
    });

    test('非 200 → 原样抛出，槽保持空', () async {
      final a = oneEmpty();
      final fake = _FakeSession(requestResp: const {'code': 500, 'msg': '忙碌'});
      final svc = svcWith(fake);

      await expectLater(
        svc.createSlot(a, 0, roleIds: [2001], settings: settings),
        throwsA(isA<SessionException>()),
      );
      expect(a.slots.firstWhere((s) => s.index == 0).status, 0);
    });
  });

  // 原先这里两组「entry 抄进 SlotInfo」的用例（`fillBagFromEntry` /
  // `fillInfoFromEntry`）随 helper 一起删（2026-10-17 收口）—— 存档内容
  // （整档 / 背包）只有**会话镜像**一个权威源，进口/出口都在 `SaveState`。
  group('存档内容只进会话镜像（不抄进槽位）', () {
    test('enterSlot：整档进镜像（日常页/可执行性数据源）+ 槽位只留元数据 + 记开局快照',
        () async {
      final a = account(cookies: {'USESSIONID': 'abc'});
      final fake = _FakeSession(
        authBody: {
          'code': 200,
          'user': {
            'uid': 2803138983,
            'name': '测试',
            'recordCount': 1,
            'ticket': 66,
            'records': [
              {
                'index': 0,
                'status': 1,
                'p1': {'name': '瑶瑶', 'level': 33},
              },
            ],
          },
        },
        entries: {
          0: {
            'code': 200,
            'info': {
              'bag': {'item': {}},
              'energy': 90,
              'chapter': {
                'dungeon': {
                  '12': {'passNum': 1},
                },
              },
              'quest': [
                {'id': 1, 'status': 2},
              ],
              // entry 的角色名/等级（回填**元数据**用，与 auth 的 records 同源）。
              'p1': {'name': '瑶瑶', 'level': 33},
            },
          },
        },
      );
      final snaps = SnapshotService();
      final svc = AccountService(
        repos: repos,
        log: log,
        snapshots: snaps,
        connectGameFn: (acc, st) async => fake,
      );

      final save = SaveState(const SystemClock());
      final first = await svc.enterSlot(a, 0, session: fake, save: save);
      expect(first, isTrue, reason: '首次进入档 → 读一次整档');
      expect(save.isIn(0), isTrue);

      // 幂等：已在场不重读（官方选档进入语义）。
      final second = await svc.enterSlot(a, 0, session: fake, save: save);
      expect(second, isFalse, reason: '已在场 → 不重读整档');

      // 存档内容进**镜像**（日常页 / 可执行性的唯一数据源）。
      expect(save.info?['chapter'], isNotNull, reason: '整档进镜像');
      expect(passedLevelsOf(save.info)?[12], 1, reason: '通关副本在 chapter.dungeon');
      // 槽位只回填**元数据**（角色名 / 等级）；存档内容不再抄进槽、更没有副本落盘。
      final s = a.slotOrNull(0)!;
      expect(s.roleName, '瑶瑶', reason: 'entry 的角色名回填槽位（元数据）');
      expect(s.roleLevel, 33);
      final saved = repos.account('a1')!;
      expect(saved.slotOrNull(0)!.roleName, '瑶瑶',
          reason: '元数据经内存层保留（不落盘，见 store_test）');
      final snap = snaps.latest('a1:0');
      expect(snap, isNotNull, reason: '进入档 = 开局状态，记一份快照');
      expect(snap!.ticket, 66, reason: '点券来自 auth.user');
      expect(snap.energy, 90, reason: '体力来自 entry');
    });
  });

  group('师徒关系探测（授课需有徒弟）', () {
    test('my.userdata 非空 → 有徒弟', () async {
      final fake = _FakeSession(
        requestResp: {
          'code': 200,
          'my': {
            'userdata': {
              '123': {'uid': 123},
            },
          },
        },
      );
      expect(await fetchHasStudent(fake), isTrue);
    });

    test('无 my / 空 userdata / 非 200 → 无徒弟（不抛）', () async {
      expect(
        await fetchHasStudent(_FakeSession(requestResp: {'code': 200})),
        isFalse,
      );
      expect(
        await fetchHasStudent(
          _FakeSession(
            requestResp: {
              'code': 200,
              'my': {'userdata': <String, Object?>{}},
            },
          ),
        ),
        isFalse,
      );
      expect(
        await fetchHasStudent(_FakeSession(requestResp: {'code': 500})),
        isFalse,
      );
    });
  });

  group('登录日志：一次登录只打开始 + 结束两条 INFO', () {
    test('成功摘要带方式/角色/存档', () async {
      final log = Logger()..minLevel = LogLevel.debug;
      final flow = AccountLoginFlow(
        repos: repos,
        log: log,
        connectGameFn: (a, st) async {
          final s = _FakeSession();
          s
            ..roleName = '羊肉串aaaaaa'
            ..slotCount = 1;
          return s;
        },
        loginFn: (u, p) async => throw StateError('不该换凭据'),
      );
      final a = account()..token = '2803138983|user4399|旧名|111|sig';
      await flow.connect(a, settings: settings);
      final infos = log.recent()
          .where((r) => r.level == LogLevel.info)
          .map((r) => r.message)
          .toList();
      expect(infos, hasLength(2), reason: '一次登录只允许开始/结束两条 INFO');
      expect(infos[0], contains('正在登录'));
      expect(infos[1], contains('登录成功'));
      expect(infos[1], contains('方式=复用'));
      expect(infos[1], contains('角色=羊肉串aaaaaa'));
      expect(infos[1], contains('1 个存档'));
      await log.close();
    });

    test('失败摘要带原因（登录入口）', () async {
      final log = Logger()..minLevel = LogLevel.debug;
      final flow = AccountLoginFlow(
        repos: repos,
        log: log,
        connectGameFn: (a, st) async => throw GateUnreachable(
          tried: const <String>['82.157.236.253', '101.43.232.80'],
          cause: SocketException('Connection timed out'),
        ),
        loginFn: (u, p) async => throw StateError('不该换凭据'),
      );
      final a = account()..token = '2803138983|user4399|旧名|111|sig';
      await expectLater(
        flow.connect(a, settings: settings),
        throwsA(isA<GateUnreachable>()),
      );
      final infos = log.recent()
          .where((r) => r.level == LogLevel.info)
          .map((r) => r.message)
          .toList();
      final errors = log.recent()
          .where((r) => r.level == LogLevel.error)
          .map((r) => r.message)
          .toList();
      expect(infos, hasLength(1));
      expect(infos.single, contains('正在登录'));
      expect(errors, hasLength(1));
      expect(errors.single, contains('登录失败'));
      expect(errors.single, contains('登录入口'));
      await log.close();
    });
  });
}
