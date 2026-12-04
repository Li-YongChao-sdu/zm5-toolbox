import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/auth/http_session.dart';
import 'package:zm5/auth/login.dart';
import 'package:zm5/platform/captcha_prompt.dart';
import 'package:zm5/platform/captcha_solver.dart';
import 'package:zm5/platform/login_browser.dart';

/// 登录链约定（P0 静默化）：
/// 隐身 WebView 成功 → 不碰 HTTP；
/// 隐身不可用 → HTTP ptlogin 兜底；
/// 限流（隐身或 HTTP）→ 询问式可见浏览器，用户放弃 → 抛限流异常（不重试，P1）；
/// 凭据类失败 → 直接抛，不换通道。
void main() {
  tearDown(() {
    LoginBrowser.unregister();
    CaptchaSolver.register(null);
    CaptchaPrompt.register(null);
    LoginAttemptPacer.instance.resetForTest();
  });

  const okToken = '100|user|瑶瑶|123|sign';

  LoginWindowResult win(
    Map<String, String> cookies, {
    String? code,
    int attempts = 0,
    bool auto = true,
  }) => (
    cookies: cookies,
    captchaCode: code,
    captchaAttempts: attempts,
    captchaAuto: auto,
  );

  group('LoginFlow', () {
    late List<String> calls;

    LoginFlow makeFlow({
      required Future<SilentLoginResult> Function(String u, String p) silent,
      required Future<String> Function(HttpSession sess, String u, String p)
      ptlogin,
      required Future<LoginWindowResult?> Function(String u, String p) ask,
      Future<String> Function(HttpSession sess, String u, int uid)? userAuth,
      Future<int> Function(String u)? getUid,
      CaptchaAttemptStep? captchaAttempt,
      CaptchaRefreshStep? captchaRefresh,
    }) {
      return LoginFlow(
        getUidFn: (u) async {
          calls.add('uid');
          return getUid == null ? 42 : getUid(u);
        },
        silentFn: (u, p) async {
          calls.add('silent');
          return silent(u, p);
        },
        ptloginFn: (sess, u, p) async {
          calls.add('ptlogin');
          final err = await ptlogin(sess, u, p);
          // 真实 ptlogin 成功时服务端会给 Pauth；测试替身补上，走主路径。
          if (err.isEmpty) sess.setCookie('Pauth', '42|http');
          return err;
        },
        askFn: (u, p, reason) async {
          calls.add('ask:${reason.name}');
          return ask(u, p);
        },
        userAuthFn: (sess, u, uid) async {
          calls.add('auth');
          return userAuth == null ? okToken : userAuth(sess, u, uid);
        },
        captchaAttemptFn:
            captchaAttempt ??
            (sess, u, p, challenge, code) async {
              calls.add('captcha-submit:$code');
              // 验证码提交成功同样会建立登录态（Pauth），走主路径。
              sess.setCookie('Pauth', '42|captcha');
              return const CaptchaAttemptResult.ok();
            },
        captchaRefreshFn:
            captchaRefresh ??
            (sess, u) async {
              calls.add('captcha-refresh');
              return null;
            },
      );
    }

    setUp(() => calls = <String>[]);

    test('隐身成功 → 跳过 HTTP 与询问，cookie 落进会话', () async {
      final flow = makeFlow(
        silent: (u, p) async =>
            SilentLoginResult.success(const <String, String>{'Pauth': '42|v'}),
        ptlogin: (s, u, p) async => fail('隐身成功后不该发 ptlogin'),
        ask: (u, p) async => fail('隐身成功后不该询问'),
      );
      final res = await flow.run('acct', 'pwd');
      expect(res.uid, 42);
      expect(res.uidSource, 'Pauth', reason: '官方同源：uid 从登录会话取');
      expect(res.token, okToken);
      expect(res.session.cookies['Pauth'], '42|v');
      expect(res.meta?.method, '隐身');
      expect(calls, <String>[
        'silent',
        'auth',
      ], reason: '有 Pauth 就不该再按用户名查 uid');
    });

    test('隐身不可用 → HTTP ptlogin 兜底，成功且不询问', () async {
      final flow = makeFlow(
        silent: (u, p) async => const SilentLoginResult.unavailable(),
        ptlogin: (s, u, p) async => '',
        ask: (u, p) async => fail('HTTP 成功不该询问'),
      );
      final res = await flow.run('acct', 'pwd');
      expect(res.uidSource, 'Pauth');
      expect(res.token, okToken);
      expect(calls, <String>['silent', 'ptlogin', 'auth']);
    });

    test('隐身报限流 → 跳过 HTTP；询问取消 → 抛限流异常', () async {
      final flow = makeFlow(
        silent: (u, p) async => const SilentLoginResult.rateLimited(),
        ptlogin: (s, u, p) async => fail('限流后不该再发 ptlogin'),
        ask: (u, p) async => null,
      );
      await expectLater(
        flow.run('acct', 'pwd'),
        throwsA(
          isA<LoginException>().having(
            (e) => e.message,
            'message',
            contains('不受理'),
          ),
        ),
      );
      expect(calls, <String>['silent', 'ask:rateLimited']);
    });

    test('隐身看到验证码页 → 走询问（可见窗口），不再直接报错', () async {
      final flow = makeFlow(
        silent: (u, p) async => const SilentLoginResult.needsVerification(),
        ptlogin: (s, u, p) async => fail('要验证码时不该发 ptlogin'),
        ask: (u, p) async => win(<String, String>{'Pauth': '42|captcha-ok'}),
      );
      final res = await flow.run('acct', 'pwd');
      expect(res.session.cookies['Pauth'], '42|captcha-ok');
      expect(calls, <String>['silent', 'ask:verification', 'auth']);
    });

    test('验证码询问取消 → 抛含「验证码」的异常', () async {
      final flow = makeFlow(
        silent: (u, p) async => const SilentLoginResult.needsVerification(),
        ptlogin: (s, u, p) async => fail('要验证码时不该发 ptlogin'),
        ask: (u, p) async => null,
      );
      await expectLater(
        flow.run('acct', 'pwd'),
        throwsA(
          isA<LoginException>().having(
            (e) => e.message,
            'message',
            contains('验证码'),
          ),
        ),
      );
      expect(calls, <String>['silent', 'ask:verification']);
    });

    test('HTTP 要验证码 → 自动识别+提交成功，不弹窗', () async {
      CaptchaSolver.register((_) async => 'ab12');
      final flow = makeFlow(
        silent: (u, p) async => const SilentLoginResult.unavailable(),
        ptlogin: (s, u, p) async => throw CaptchaRequired(
          LoginCaptcha(
            captchaId: 'abc123',
            image: Uint8List.fromList(<int>[1, 2, 3]),
          ),
        ),
        ask: (u, p) async => fail('自动识别成功不该弹窗'),
      );
      final res = await flow.run('acct', 'pwd');
      expect(res.token, okToken);
      expect(res.meta?.method, 'HTTP');
      expect(res.meta?.captchaCode, 'ab12');
      expect(res.meta?.captchaAttempts, 1);
      expect(calls, <String>[
        'silent',
        'ptlogin',
        'captcha-submit:ab12',
        'auth',
      ]);
    });

    test('HTTP 要验证码、识别不出来 → 转询问窗口', () async {
      CaptchaSolver.register((_) async => null);
      final flow = makeFlow(
        silent: (u, p) async => const SilentLoginResult.unavailable(),
        ptlogin: (s, u, p) async => throw CaptchaRequired(
          LoginCaptcha(captchaId: 'abc123', image: Uint8List(0)),
        ),
        ask: (u, p) async => win(<String, String>{'Pauth': '42|asked'}),
      );
      final res = await flow.run('acct', 'pwd');
      expect(res.session.cookies['Pauth'], '42|asked');
      expect(calls, <String>[
        'silent',
        'ptlogin',
        'captcha-refresh',
        'ask:verification',
        'auth',
      ]);
    });

    test('HTTP 要验证码、识别器未注册 → 直接询问，不空撞网络', () async {
      CaptchaSolver.register(null);
      final flow = makeFlow(
        silent: (u, p) async => const SilentLoginResult.unavailable(),
        ptlogin: (s, u, p) async => throw CaptchaRequired(
          LoginCaptcha(captchaId: 'abc123', image: Uint8List(0)),
        ),
        ask: (u, p) async => win(<String, String>{'Pauth': '42|asked'}),
      );
      final res = await flow.run('acct', 'pwd');
      expect(res.session.cookies['Pauth'], '42|asked');
      expect(calls, <String>['silent', 'ptlogin', 'ask:verification', 'auth']);
    });

    test('HTTP 要验证码、没有窗口平台 → 图片输入框兜底', () async {
      CaptchaSolver.register((_) async => null);
      CaptchaPrompt.register((image, hint) async => 'ab12');
      final flow = makeFlow(
        silent: (u, p) async => const SilentLoginResult.unavailable(),
        ptlogin: (s, u, p) async => throw CaptchaRequired(
          LoginCaptcha(
            captchaId: 'abc123',
            image: Uint8List.fromList(<int>[1, 2, 3]),
          ),
        ),
        ask: (u, p) async => fail('图片输入框成功不该再弹窗口'),
      );
      final res = await flow.run('acct', 'pwd');
      expect(res.token, okToken);
      expect(calls, <String>[
        'silent',
        'ptlogin',
        'captcha-refresh',
        'captcha-submit:ab12',
        'auth',
      ]);
    });

    test('HTTP 202 限流 → 询问，用户确认拿到 cookie → 成功', () async {
      final flow = makeFlow(
        silent: (u, p) async => const SilentLoginResult.unavailable(),
        ptlogin: (s, u, p) async => '请稍后再试（4399 限流）',
        ask: (u, p) async => win(<String, String>{'Pauth': '42|asked'}),
      );
      final res = await flow.run('acct', 'pwd');
      expect(res.token, okToken);
      expect(res.session.cookies['Pauth'], '42|asked');
      expect(calls, <String>['silent', 'ptlogin', 'ask:rateLimited', 'auth']);
    });

    test('HTTP 密码错误 → 抛失败，不询问不换通道', () async {
      final flow = makeFlow(
        silent: (u, p) async => const SilentLoginResult.unavailable(),
        ptlogin: (s, u, p) async => '密码错误',
        ask: (u, p) async => fail('凭据错误不该询问'),
      );
      await expectLater(
        flow.run('acct', 'pwd'),
        throwsA(
          isA<LoginException>().having(
            (e) => e.message,
            'message',
            contains('密码错误'),
          ),
        ),
      );
      expect(calls, <String>['silent', 'ptlogin']);
    });

    test('隐身报凭据失败 → 直接抛，不走 HTTP', () async {
      final flow = makeFlow(
        silent: (u, p) async => const SilentLoginResult.failed('密码错误'),
        ptlogin: (s, u, p) async => fail('凭据失败后不该换 HTTP 通道'),
        ask: (u, p) async => fail('凭据失败不该询问'),
      );
      await expectLater(
        flow.run('acct', 'pwd'),
        throwsA(
          isA<LoginException>().having(
            (e) => e.message,
            'message',
            contains('密码错误'),
          ),
        ),
      );
      expect(calls, <String>['silent']);
    });

    test('询问抛 LoginException（用户在窗口里明确失败）→ 原样上抛', () async {
      final flow = makeFlow(
        silent: (u, p) async => const SilentLoginResult.rateLimited(),
        ptlogin: (s, u, p) async => fail('限流后不该发 ptlogin'),
        ask: (u, p) async => throw const LoginException('登录未完成：窗口已关闭'),
      );
      await expectLater(
        flow.run('acct', 'pwd'),
        throwsA(
          isA<LoginException>().having(
            (e) => e.message,
            'message',
            contains('窗口已关闭'),
          ),
        ),
      );
    });

    test('登录会话里的 Pauth 不是数字 → 回退按用户名查 uid', () async {
      final flow = makeFlow(
        silent: (u, p) async =>
            SilentLoginResult.success(const <String, String>{'Pauth': 'v'}),
        ptlogin: (s, u, p) async => fail('隐身成功后不该发 ptlogin'),
        ask: (u, p) async => fail('隐身成功后不该询问'),
        getUid: (u) async {
          expect(u, 'acct');
          return 42;
        },
      );
      final res = await flow.run('acct', 'pwd');
      expect(res.uid, 42);
      expect(res.uidSource, 'cuid');
      expect(calls, <String>['silent', 'uid', 'auth']);
    });

    test('没有 Pauth 且备用查询失败 → 报「登录成功但取不到 uid」', () async {
      final flow = makeFlow(
        silent: (u, p) async =>
            SilentLoginResult.success(const <String, String>{}),
        ptlogin: (s, u, p) async => fail('隐身成功后不该发 ptlogin'),
        ask: (u, p) async => fail('隐身成功后不该询问'),
        getUid: (_) async => throw const LoginException('获取 uid 失败，返回：'),
      );
      await expectLater(
        flow.run('acct', 'pwd'),
        throwsA(
          isA<LoginException>().having(
            (e) => e.message,
            'message',
            allOf(
              contains('4399 登录成功'),
              contains('Pauth'),
              contains('备用 uid 查询'),
            ),
          ),
        ),
      );
      expect(calls, <String>[
        'silent',
        'uid',
      ], reason: '取不到 uid 就不能继续 user_auth');
    });

    test('user_auth 的 userName 用 Pauth 第二段，不用输入值', () async {
      String? seen;
      final flow = makeFlow(
        silent: (u, p) async => SilentLoginResult.success(
          const <String, String>{'Pauth': '42|realacct|昵称|1|sig'},
        ),
        ptlogin: (s, u, p) async => fail('隐身成功后不该发 ptlogin'),
        ask: (u, p) async => fail('隐身成功后不该询问'),
        userAuth: (s, u, uid) async {
          seen = u;
          return okToken;
        },
      );
      final res = await flow.run('输入的手机号', 'pwd');
      expect(seen, 'realacct', reason: '官方 PlatformManager 传的是登录账号名');
      expect(res.nameSource, 'Pauth');
    });

    test('Pauth 没有第二段 → userName 退回输入值', () async {
      String? seen;
      final flow = makeFlow(
        silent: (u, p) async =>
            SilentLoginResult.success(const <String, String>{'Pauth': '42|'}),
        ptlogin: (s, u, p) async => fail('隐身成功后不该发 ptlogin'),
        ask: (u, p) async => fail('隐身成功后不该询问'),
        userAuth: (s, u, uid) async {
          seen = u;
          return okToken;
        },
      );
      final res = await flow.run('acct', 'pwd');
      expect(seen, 'acct');
      expect(res.nameSource, '输入');
    });
  });

  group('authNameFromCookies', () {
    test('Pauth 第二段就是登录账号名', () {
      expect(
        authNameFromCookies(const {'Pauth': '12345|user|name|1|sig'}),
        'user',
      );
    });

    test('没有 Pauth / 段数不够 / 空段 → null（退回输入值）', () {
      expect(authNameFromCookies(const <String, String>{}), isNull);
      expect(authNameFromCookies(const {'Pauth': '12345'}), isNull);
      expect(authNameFromCookies(const {'Pauth': '12345|'}), isNull);
      expect(authNameFromCookies(const {'Pauth': '12345|  '}), isNull);
    });
  });

  group('uidFromCookies', () {
    test('Pauth 第一段就是 uid（官方登录会话同源）', () {
      expect(uidFromCookies(const {'Pauth': '12345|user|name|1|sig'}), 12345);
    });

    test('没有 / 空 / 非数字 / 非正数 → null（交给备用查询）', () {
      expect(uidFromCookies(const <String, String>{}), isNull);
      expect(uidFromCookies(const {'Pauth': ''}), isNull);
      expect(uidFromCookies(const {'Pauth': 'abc|user'}), isNull);
      expect(uidFromCookies(const {'Pauth': '0|user'}), isNull);
    });
  });

  group('LoginBrowser 静默/询问接线', () {
    test('未注册隐身处理器 → unavailable（调用方走 HTTP）', () async {
      final r = await LoginBrowser.acquireSilent('u', 'p');
      expect(r.status, SilentLoginStatus.unavailable);
    });

    test('已注册隐身处理器 → 结果透传', () async {
      LoginBrowser.registerSilent(
        (u, p) async =>
            SilentLoginResult.success(<String, String>{'Pauth': 'x'}),
      );
      final r = await LoginBrowser.acquireSilent('u', 'p');
      expect(r.status, SilentLoginStatus.success);
      expect(r.cookies['Pauth'], 'x');
    });

    test('未注册询问处理器 → null（等价用户放弃）', () async {
      expect(await LoginBrowser.acquireAfterRateLimit('u', 'p'), isNull);
    });

    test('已注册询问处理器 → 透传结果与询问原因', () async {
      var seen = <String>[];
      LoginBrowser.registerRateLimitAsk((u, p, reason) async {
        seen = <String>[u, reason.name];
        return win(<String, String>{'Pauth': 'ask'});
      });
      final first = await LoginBrowser.acquireAfterRateLimit('u', 'p');
      expect(first?.cookies['Pauth'], 'ask');
      expect(seen, <String>['u', 'rateLimited']);

      final second = await LoginBrowser.acquireAfterRateLimit(
        'u',
        'p',
        LoginAskReason.verification,
      );
      expect(second?.cookies['Pauth'], 'ask');
      expect(seen, <String>['u', 'verification']);
    });

    test('隐身处理器抛 LoginException → 转 failed（不吞成 unavailable）', () async {
      LoginBrowser.registerSilent(
        (u, p) => Future<SilentLoginResult>.error(
          const LoginException('登录超时：2 分钟未完成'),
        ),
      );
      final r = await LoginBrowser.acquireSilent('u', 'p');
      expect(r.status, SilentLoginStatus.failed);
      expect(r.detail, contains('超时'));
    });

    test('隐身处理器抛其它异常 → unavailable（技术故障走 HTTP 兜底）', () async {
      LoginBrowser.registerSilent(
        (u, p) => Future<SilentLoginResult>.error(StateError('boom')),
      );
      final r = await LoginBrowser.acquireSilent('u', 'p');
      expect(r.status, SilentLoginStatus.unavailable);
    });
  });
}
