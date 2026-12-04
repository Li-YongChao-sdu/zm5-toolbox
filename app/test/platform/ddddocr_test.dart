import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/platform/ocr/ddddocr.dart';

/// 真实 4399 验证码金样本（2026-10-31 抓取）。
///
/// 需要 `assets/captcha/ddddocr.onnx` + `windows/onnxruntime.dll`；缺任何一个
/// （例如 CI 只拉源码）就跳过，不让 OCR 资源问题把整个套件弄红。
void main() {
  test('ddddocr 识别真实 4399 验证码', () {
    final model = File('assets/captcha/ddddocr.onnx');
    final charset = File('assets/captcha/charset_alnum.json');
    final dll = File('windows/onnxruntime.dll');
    if (!model.existsSync() || !charset.existsSync() || !dll.existsSync()) {
      markTestSkipped('缺少验证码模型 / 字符表 / onnxruntime.dll');
      return;
    }
    final ocr = DdddOcr.open(
      modelBytes: model.readAsBytesSync(),
      charsetJson: charset.readAsStringSync(),
      dllPath: dll.path,
    );
    expect(
      ocr.recognize(File('test/fixtures/captcha/b1.jpg').readAsBytesSync()),
      'ex6m',
    );
    expect(
      ocr.recognize(File('test/fixtures/captcha/b16.jpg').readAsBytesSync()),
      'fex',
    );
  });
}
