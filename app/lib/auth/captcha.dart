/// 4399 登录验证码的**纯数据**部分：解析、规范化、提交参数。
///
/// 这里不碰网络、不碰 UI，方便单测（`test/auth/captcha_test.dart`）。
/// `normalizeCaptchaCode` 已下沉 `core/captcha_code.dart`（platform / ui 共用）。
library;

import 'dart:typed_data';

export '../core/captcha_code.dart' show normalizeCaptchaCode;

/// 4399 登录页验证码接口（`loginFrame.do` 里 username 失焦时调的就是它）。
const String ptloginVerifyUrl =
    'https://ptlogin.4399.com/ptlogin/verify.do';

/// 验证码图片接口（`captchaId` 由 verify.do / login.do 回包给出）。
const String ptloginCaptchaUrl =
    'https://ptlogin.4399.com/ptlogin/captcha.do';

/// 一次验证码挑战：服务端要什么、图片是什么。
class LoginCaptcha {
  const LoginCaptcha({
    required this.captchaId,
    required this.image,
    this.inputId = 'inputCaptcha',
    this.inputName = 'captcha',
    this.sessionId,
    this.source = 'http',
    this.rawHtml,
  });

  /// `captcha.do?captchaId=...` 里的 id，也是表单 `sessionId` 的值。
  final String captchaId;

  /// JPEG/PNG 图片字节；取不到时为空（仍可让人工看图输入）。
  final Uint8List image;

  /// 验证码输入框的 DOM id（页面里通常是 `inputCaptcha`）。
  final String inputId;

  /// 验证码输入框的 form name（提交给服务端的字段名，通常是 `captcha`）。
  final String inputName;

  /// 表单 hidden `sessionId` 的值；为空时退回 [captchaId]。
  final String? sessionId;

  /// 来源：`http` / `webview`，只用于日志。
  final String source;

  /// 触发验证码的原始回包（诊断用；正常登录不落盘、不展示）。
  final String? rawHtml;

  String get effectiveSessionId =>
      (sessionId == null || sessionId!.isEmpty) ? captchaId : sessionId!;

  LoginCaptcha copyWith({
    String? captchaId,
    Uint8List? image,
    String? inputId,
    String? inputName,
    String? sessionId,
    String? source,
    String? rawHtml,
  }) =>
      LoginCaptcha(
        captchaId: captchaId ?? this.captchaId,
        image: image ?? this.image,
        inputId: inputId ?? this.inputId,
        inputName: inputName ?? this.inputName,
        sessionId: sessionId ?? this.sessionId,
        source: source ?? this.source,
        rawHtml: rawHtml ?? this.rawHtml,
      );
}

/// 登录链需要验证码时抛这个（携带挑战本身；`image` 可能为空）。
class CaptchaRequired implements Exception {
  const CaptchaRequired(this.challenge, [this.message = '需要验证码']);

  final LoginCaptcha challenge;
  final String message;

  @override
  String toString() => '$message（captchaId=${challenge.captchaId}）';
}

/// 从 4399 的 HTML 里解析验证码页面结构。
class CaptchaPage {
  const CaptchaPage({
    this.captchaId,
    this.inputId,
    this.inputName,
    this.sessionId,
    this.imageUrl,
  });

  final String? captchaId;
  final String? inputId;
  final String? inputName;
  final String? sessionId;
  final String? imageUrl;

  bool get hasCaptcha => captchaId != null && captchaId!.isNotEmpty;
}

final RegExp _captchaIdRe =
    RegExp(r'''captchaId=([^"'&\s<>]+)''', caseSensitive: false);
final RegExp _inputCaptchaRe = RegExp(
  r'''<input[^>]*id=["']inputCaptcha["'][^>]*>''',
  caseSensitive: false,
);
final RegExp _nameRe = RegExp(r'''name=["']([^"']+)["']''',
    caseSensitive: false);
final RegExp _sessionIdRe = RegExp(
  r'''id=["']sessionId["'][^>]*value=["']([^"']*)["']''',
  caseSensitive: false,
);
final RegExp _captchaImgRe = RegExp(
  r'''(?:(?:src|data-src)=["'])?((?:https?:)?(?://ptlogin\.4399\.com)?/ptlogin/captcha\.do\?captchaId=[^"'\s<>]+)''',
  caseSensitive: false,
);

/// 真实 captchaId 只接受字母数字 / 下划线 / 连字符。
///
/// 登录页里有一行**注释掉的 JS**：`var matchReg = /captchaId=.*?/gi;` ——
/// 直接正则会把 `.*?/gi;` 当成 id（实测），这里必须挡掉。
String? _validCaptchaId(String? raw) {
  final id = raw?.trim();
  if (id == null || id.length < 6 || id.length > 128) return null;
  if (!RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(id)) return null;
  return id;
}

/// 从回包 HTML / 文案里解析验证码结构。没有 `captchaId` 时 [CaptchaPage.hasCaptcha] 为 false。
CaptchaPage parseCaptchaPage(String html) {
  final imageUrl = _captchaImgRe.firstMatch(html)?.group(1);
  final idFromUrl = imageUrl == null
      ? null
      : RegExp(r'captchaId=([^&\s]+)').firstMatch(imageUrl)?.group(1);
  final id = _validCaptchaId(idFromUrl) ??
      _validCaptchaId(_captchaIdRe.firstMatch(html)?.group(1));
  final inputTag = _inputCaptchaRe.firstMatch(html)?.group(0);
  final inputId = inputTag == null
      ? null
      : RegExp(r'''id=["']([^"']+)["']''', caseSensitive: false)
          .firstMatch(inputTag)
          ?.group(1);
  final inputName = inputTag == null
      ? null
      : _nameRe.firstMatch(inputTag)?.group(1);
  final session = _sessionIdRe.firstMatch(html)?.group(1);
  return CaptchaPage(
    captchaId: id,
    inputId: inputId,
    inputName: inputName,
    sessionId: session,
    imageUrl: imageUrl,
  );
}

/// 这段文字/HTML 是不是「要验证码」（不是「验证码错误」这种普通失败）。
bool looksLikeCaptcha(String text) {
  if (text.isEmpty) return false;
  if (text.contains('账号异常，请输入验证码')) return true;
  if (text.contains('login_captcha')) return true;
  // 必须带一个像样的 id，避免把登录页注释 / 说明文字当成验证码。
  if (RegExp(r'captcha\.do\?captchaId=[A-Za-z0-9_-]{6,}').hasMatch(text)) {
    return true;
  }
  if (text.contains('inputCaptcha') && text.contains('验证码')) return true;
  return false;
}

/// 文字里是不是明确说「验证码错误」。
bool isCaptchaError(String text) => text.contains('验证码错误');

/// 验证码图片地址（`xx` 只是防缓存参数）。
String captchaImageUrl(String captchaId, {int? cacheBust}) {
  final xx = cacheBust ?? DateTime.now().millisecondsSinceEpoch;
  return '$ptloginCaptchaUrl?captchaId=${Uri.encodeQueryComponent(captchaId)}&xx=$xx';
}

/// 浏览器 username 失焦时调的验证接口。
String captchaVerifyUrl(String account, {int? cacheBust}) {
  final t = cacheBust ?? DateTime.now().millisecondsSinceEpoch;
  return '$ptloginVerifyUrl?username=${Uri.encodeQueryComponent(account)}'
      '&appId=&t=$t&inputWidth=iptw2';
}
