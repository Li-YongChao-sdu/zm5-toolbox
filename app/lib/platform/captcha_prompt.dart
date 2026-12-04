/// 「看图片输验证码」的人工兜底接线口（纯 Dart）。
///
/// Windows 有可见浏览器窗口，不需要它；安卓没有 WebView 登录窗口，自动识别
/// 失败时只能靠这个对话框。UI 在 Shell 启动时注册。
library;

import 'dart:typed_data';

typedef CaptchaPromptHandler = Future<String?> Function(
    Uint8List image, String? hint);

class CaptchaPrompt {
  CaptchaPrompt._();

  static CaptchaPromptHandler? _handler;

  static bool get available => _handler != null;

  static void register(CaptchaPromptHandler? handler) => _handler = handler;

  static Future<String?> ask(Uint8List image, {String? hint}) async {
    final handler = _handler;
    if (handler == null || image.isEmpty) return null;
    try {
      return await handler(image, hint);
    } on Object {
      return null;
    }
  }
}
