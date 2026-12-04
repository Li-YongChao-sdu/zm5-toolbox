import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/auth/captcha.dart';

/// 4399 真实验证码页（2026-10-31 白龙号实测，节选）。
const String _captchaHtml = '''
<form onsubmit="return check_login(username, 'j-password', inputCaptcha, 'Msg');"
  id="login_form" method="post" action="/ptlogin/login.do?v=1">
  <input type="hidden" id="sessionId" name="sessionId"
    value="captchaReq446032681a158110688" />
  <div id="Msg">账号异常，请输入验证码</div>
  <input id="inputCaptcha" type="text" autocomplete="off" name="inputCaptcha"
    checkstate="err" class="login_ipt iptw2" value="" />
  <img id='captcha' class="login_captcha"
    src="/ptlogin/captcha.do?captchaId=captchaReq446032681a158110688"
    onClick="javascript:UniLoginChangPIC('captchaReq446032681a158110688');"/>
</form>
''';

/// 普通登录页里注释掉的 JS（不能被当成验证码）。
const String _frameHtml = '''
<form onsubmit="return check_login(username, 'j-password', null, 'Msg');">
  <!-- var matchReg = /captchaId=.*?/gi; -->
</form>
''';

void main() {
  group('parseCaptchaPage', () {
    test('真实验证码页：id / 输入框 / sessionId', () {
      final page = parseCaptchaPage(_captchaHtml);
      expect(page.hasCaptcha, isTrue);
      expect(page.captchaId, 'captchaReq446032681a158110688');
      expect(page.inputId, 'inputCaptcha');
      expect(page.inputName, 'inputCaptcha');
      expect(page.sessionId, 'captchaReq446032681a158110688');
      expect(page.imageUrl, contains('/ptlogin/captcha.do?captchaId='));
    });

    test('注释里的 captchaId=.*?/gi; 不算验证码', () {
      final page = parseCaptchaPage(_frameHtml);
      expect(page.hasCaptcha, isFalse);
    });

    test('普通登录页不算验证码', () {
      expect(looksLikeCaptcha(_frameHtml), isFalse);
    });

    test('真实验证码页算验证码', () {
      expect(looksLikeCaptcha(_captchaHtml), isTrue);
    });
  });

  group('normalizeCaptchaCode', () {
    test('4~6 位字母数字都收（4399 登录页自己就要求 4~6 位）', () {
      expect(normalizeCaptchaCode('ab12'), 'ab12');
      expect(normalizeCaptchaCode(' A1b2 '), 'A1b2');
      expect(normalizeCaptchaCode('abcdef'), 'abcdef');
    });

    test('空 / 太短（模型漏字）/ 太长 / 含符号 → 丢弃', () {
      expect(normalizeCaptchaCode(''), isNull);
      expect(normalizeCaptchaCode('ab1'), isNull);
      expect(normalizeCaptchaCode('ab'), isNull);
      expect(normalizeCaptchaCode('abcdefg'), isNull);
      expect(normalizeCaptchaCode('ab-1'), isNull);
    });
  });

  test('验证码图片地址带 captchaId', () {
    final url = captchaImageUrl('abc123', cacheBust: 1);
    expect(url, contains('captchaId=abc123'));
    expect(url, contains('xx=1'));
  });
}
