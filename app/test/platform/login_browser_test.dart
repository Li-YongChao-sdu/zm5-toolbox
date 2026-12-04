import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/core/login_error.dart' show LoginException;
import 'package:zm5/platform/capability.dart';
import 'package:zm5/platform/login_browser.dart';

/// 浏览器内核登录的接线约定：null=HTTP 兜底、异常=不回退、并发排队。
void main() {
  tearDown(() {
    LoginBrowser.unregister();
    LoginAttemptPacer.instance.resetForTest();
  });

  test('未注册处理器 → null（调用方走 HTTP 兜底）', () async {
    LoginBrowser.unregister();
    expect(await LoginBrowser.acquire('u', 'p'), isNull);
  });

  test('已注册：本平台透传 cookie，非本平台仍兜底', () async {
    LoginBrowser.register((u, p) async => (
          cookies: <String, String>{'Pauth': 'x-$u'},
          captchaCode: null,
          captchaAttempts: 0,
          captchaAuto: true,
        ));
    final got = await LoginBrowser.acquire('a', 'b');
    if (PlatformCapability.canBrowserLogin) {
      expect(got?.cookies, <String, String>{'Pauth': 'x-a'});
    } else {
      expect(got, isNull);
    }
  });

  test('处理器返回 null → acquire 原样回 null（兜底信号）', () async {
    LoginBrowser.register((u, p) async => null);
    expect(await LoginBrowser.acquire('u', 'p'), isNull);
  });

  test('处理器抛 LoginException → 原样上抛，不吞不兜底', () async {
    LoginBrowser.register(
        (u, p) async => throw const LoginException('登录未完成：窗口已关闭'));
    await expectLater(
      LoginBrowser.acquire('u', 'p'),
      throwsA(isA<LoginException>()),
    );
  });

  test('并发 acquire 串行执行（一次只开一个登录窗口）', () async {
    var active = 0;
    var maxActive = 0;
    LoginBrowser.register((u, p) async {
      active++;
      if (active > maxActive) maxActive = active;
      await Future<void>.delayed(const Duration(milliseconds: 30));
      active--;
      return null;
    });
    await Future.wait(<Future<LoginWindowResult?>>[
      LoginBrowser.acquire('u1', 'p'),
      LoginBrowser.acquire('u2', 'p'),
      LoginBrowser.acquire('u3', 'p'),
    ]);
    expect(maxActive, 1);
  });

  test('填表脚本对账号密码做 JSON 转义（引号/反斜杠不出错）', () {
    final s = browserFillScript('he said "hi"', r'p\w');
    expect(s, contains('"he said \\"hi\\""'));
    expect(s, contains('"p\\\\w"'));
    expect(s, contains('getElementById("username")'));
  });

  test('提交脚本必须等 check_login 就绪（保护 sec=1 的 AES 加密）', () {
    final s = browserSubmitScript();
    expect(s, contains('check_login'));
    expect(s, contains('"waiting"'));
    expect(s, contains('.click()'));
    expect(s, isNot(contains('form.submit()')));
  });

  group('登录页正文提示（loginPageBanner）', () {
    test('限流文案优先、警示色，且不许再编「等 1~2 分钟」', () {
      final (b, w) = loginPageBanner('请稍后再试');
      expect(b, contains('不受理'));
      expect(b, contains('自动重试'));
      expect(b, isNot(contains('1~2 分钟')));
      expect(w, isTrue);
    });

    test('明确的登录错误原样给第一行，不用警示色', () {
      final (b, w) = loginPageBanner('登录失败\n密码错误，请重试');
      expect(b, '登录失败');
      expect(w, isFalse);
    });

    test('验证码错误按错误处理（不误导去点验证）', () {
      final (b, w) = loginPageBanner('验证码错误');
      expect(b, '验证码错误');
      expect(w, isFalse);
    });

    test('安全验证/滑块页 → 指引在窗口里完成，登录自动继续', () {
      for (final text in const ['请完成安全验证', '拖动滑块完成验证', '输入验证码']) {
        final (b, w) = loginPageBanner(text);
        expect(b, contains('完成'), reason: text);
        expect(w, isTrue, reason: text);
      }
    });

    test('没认出来的正文不提示', () {
      expect(loginPageBanner('欢迎回到4399'), (null, false));
      expect(loginPageBanner(''), (null, false));
    });
  });

  group('验证页补填脚本（browserFillIfEmptyScript）', () {
    test('只在输入框为空时填，不覆盖用户已输入的内容', () {
      final s = browserFillIfEmptyScript('acct', 'pwd');
      expect(s, contains('if(!u.value)'));
      expect(s, contains('if(!p.value)'));
      expect(s, contains('"kept"'));
      expect(s, contains('getElementById("j-password")'));
    });

    test('账号密码做 JSON 转义', () {
      final s = browserFillIfEmptyScript('he said "hi"', r'p\w');
      expect(s, contains('"he said \\"hi\\""'));
      expect(s, contains('"p\\\\w"'));
    });
  });

  group('登录尝试节拍器（LoginAttemptPacer）', () {
    test('首次直接放行；不足最小间隔时补等差额；超过则立刻放行', () async {
      var now = DateTime(2026, 10, 29, 10, 0, 0);
      final slept = <Duration>[];
      final pacer = LoginAttemptPacer(
        now: () => now,
        sleep: (d) async {
          slept.add(d);
          now = now.add(d);
        },
      );

      await pacer.wait();
      expect(slept, isEmpty);

      now = now.add(const Duration(seconds: 2));
      await pacer.wait();
      expect(slept, <Duration>[loginAttemptGap - const Duration(seconds: 2)]);

      now = now.add(const Duration(seconds: 30));
      await pacer.wait();
      expect(slept.length, 1, reason: '间隔已够，不该再多等');
    });

    test('最小间隔是秒级（依据 tmp/zm5.log：一次被拒到出验证码页 9~11 秒）', () {
      expect(loginAttemptGap, lessThanOrEqualTo(const Duration(seconds: 10)));
    });
  });

  group('隐身登录结局判定（silentPageOutcome）', () {
    test('限流文案 → rateLimited（不再换 HTTP 撞冷却）', () {
      final r = silentPageOutcome('对不起，请稍后再试');
      expect(r, isNotNull);
      expect(r!.status, SilentLoginStatus.rateLimited);
    });

    test('凭据类错误 → failed，正文带错误关键词', () {
      for (final bad in const ['密码错误', '账号不存在', '账号或密码不正确']) {
        final r = silentPageOutcome('登录失败：$bad');
        expect(r, isNotNull, reason: bad);
        expect(r!.status, SilentLoginStatus.failed, reason: bad);
        expect(r.detail, isNotEmpty, reason: bad);
      }
    });

    test('验证码错误 → needsVerification（换一张再试，不当凭据失败）', () {
      final r = silentPageOutcome('登录失败：验证码错误');
      expect(r, isNotNull);
      expect(r!.status, SilentLoginStatus.needsVerification);
      expect(r.detail, contains('验证码错误'));
    });

    test('人机验证页 → needsVerification（转可见窗口，不再直接失败）', () {
      final r = silentPageOutcome('请完成安全验证');
      expect(r, isNotNull);
      expect(r!.status, SilentLoginStatus.needsVerification);
      expect(r.detail, contains('人机验证'));
    });

    test('没有结局的正文 → null（继续等）', () {
      expect(silentPageOutcome('欢迎回到4399'), isNull);
      expect(silentPageOutcome(''), isNull);
    });
  });
}
