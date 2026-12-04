/// App 侧验证码识别初始化：从 assets 加载 ddddocr 模型并注册到 [CaptchaSolver]。
///
/// 只在 Windows 有 ONNX Runtime DLL 时可用；加载失败（缺 DLL / 缺模型 /
/// 平台不支持）只记一条 warn，登录仍可人工输入验证码。
library;

import 'package:flutter/services.dart' show rootBundle;

import '../core/logger.dart';
import 'captcha_solver.dart';
import 'ocr/ddddocr.dart';
import 'ocr/onnx_runtime.dart';

class CaptchaOcr {
  CaptchaOcr._();

  static DdddOcr? _ocr;
  static bool _started = false;

  /// 模型是否已就绪（能自动识别）。
  static bool get ready => _ocr != null;

  /// 幂等；App 启动时调一次。不要阻塞首屏太久：模型 13MB，通常几百毫秒。
  static Future<void> ensureRegistered({Logger? log}) async {
    if (_started) return;
    _started = true;
    if (OrtRuntime.defaultDllPath() == null) {
      // 安卓 / 没带 DLL 的构建：不加载 13MB 模型，直接走人工兜底。
      log?.debug('login', '没有 onnxruntime.dll → 验证码自动识别关闭');
      return;
    }
    try {
      final model = await rootBundle.load('assets/captcha/ddddocr.onnx');
      final charset =
          await rootBundle.loadString('assets/captcha/charset_alnum.json');
      _ocr = DdddOcr.open(
        modelBytes:
            model.buffer.asUint8List(model.offsetInBytes, model.lengthInBytes),
        charsetJson: charset,
      );
      CaptchaSolver.register((image) async => _ocr?.recognize(image));
      log?.debug('login', '验证码自动识别已启用');
    } on Object catch (e) {
      CaptchaSolver.register(null);
      _ocr = null;
      log?.warn('login', '验证码自动识别不可用（不影响登录，失败会转人工）：$e');
    }
  }
}
