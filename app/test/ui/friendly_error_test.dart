import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/ui/widgets/dialogs.dart';

/// 探测失败弹窗的人话映射 + 乱码过滤（回归：user_auth gzip 二进制进过 UI）。
void main() {
  group('friendlyAuthError', () {
    test('限流回包翻成人话', () {
      final f = friendlyAuthError(
          const LoginishException('4399 登录失败：请稍后再试（4399 限流）'));
      expect(f.title, contains('限流'));
      expect(f.body, contains('多试几次'));
    });

    test('captcha 提示先引导网页过验证', () {
      final f = friendlyAuthError(const LoginishException('需要验证码（captcha）'));
      expect(f.title, contains('验证码'));
    });

    test('gate 全失败 → 提示 4399 网络波动（不甩给密码/区服）', () {
      final f = friendlyAuthError(const LoginishException(
          '4399 登录入口连不上（网络波动，不是密码或区服问题）：已试 3 台入口，等几秒再点「登录」'));
      expect(f.title, contains('网络波动'));
      expect(f.body, contains('登录入口'));
      expect(f.body, contains('不是密码或区服'));
    });

    test('auth error 指向上一步被限流', () {
      final f = friendlyAuthError(
          const LoginishException('user_auth 失败：Error: auth error.'));
      expect(f.title, contains('auth error'));
    });

    test('gzip 二进制被过滤成中点，绝不出现 U+FFFD', () {
      const garbage = 'user_auth 失败：\uFFFD\uFFFD\u0000s-*\uFFFD';
      final f = friendlyAuthError(const LoginishException(garbage));
      expect(f.body.contains('\uFFFD'), isFalse);
      expect(f.body.contains('\u0000'), isFalse);
      expect(f.body, contains('·'));
    });

    test('兜底也给日志指引', () {
      final f = friendlyAuthError(const LoginishException('??? whatever'));
      expect(f.body, contains('logs'));
    });
  });

  test('sanitizeForUi 剥控制字符与替换符', () {
    final s = sanitizeForUi('a\u0001b\uFFFDc\n');
    expect(s, 'ab·c\n');
  });
}

/// 最小替身：异常消息形状与 LoginException 一致（不引入 auth 层依赖）。
class LoginishException implements Exception {
  const LoginishException(this.message);
  final String message;
  @override
  String toString() => message;
}
