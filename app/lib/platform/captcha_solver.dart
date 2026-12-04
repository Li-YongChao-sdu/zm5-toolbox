/// 验证码识别器的**接线口**（纯 Dart，不依赖 Flutter）。
///
/// `auth/login.dart` 只认这个接口；真正的 ONNX 实现在
/// `platform/captcha_ocr.dart`（App 启动时注册）或探针里注册。
/// 没注册 / 识别异常时返回 `null`，登录链会转人工窗口，不会因此失败。
library;

import 'dart:typed_data';

typedef CaptchaImageSolver = Future<String?> Function(Uint8List image);

class CaptchaSolver {
  CaptchaSolver._();

  static CaptchaImageSolver? _handler;

  static bool get available => _handler != null;

  /// 传 `null` = 关闭自动识别（测试 / 排查用）。
  static void register(CaptchaImageSolver? handler) => _handler = handler;

  static Future<String?> solve(Uint8List image) async {
    final handler = _handler;
    if (handler == null || image.isEmpty) return null;
    try {
      return await handler(image);
    } on Object {
      return null;
    }
  }
}
