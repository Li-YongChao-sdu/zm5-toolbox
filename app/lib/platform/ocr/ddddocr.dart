/// ddddocr 离线验证码识别（纯 Dart，不依赖 Flutter）。
///
/// 模型是 ddddocr 的 `common_old.onnx`（MIT，约 13MB），输入约定与原作者一致：
/// * 高度固定 64，宽度按原图比例缩放；
/// * 灰度（PIL `L` 同款亮度公式）；
/// * 像素值 /255，形状 `[1, 1, 64, W]`；
/// * 输出 `[T, 1, 8210]` 的类别分数，CTC 去重 + 去 blank 后查字符表。
///
/// 只保留 ASCII 字母数字的类别（`charset_alnum.json`）；模型输出的其它类别
/// 一律当 blank 丢弃 —— 4399 登录验证码只会是这 62 个字符。
library;

import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

import 'onnx_runtime.dart';

class CaptchaPreprocess {
  const CaptchaPreprocess({
    required this.width,
    required this.input,
    required this.gray,
  });

  final int width;
  final Float32List input;
  final img.Image gray;
}

class DdddOcr {
  DdddOcr._(this._session, this._charset);

  final OrtSession _session;
  final Map<int, String> _charset;

  static const int targetHeight = 64;

  /// [modelBytes] = onnx 模型；[charsetJson] = `{类别下标: 字符}` 的 JSON。
  static DdddOcr open({
    required Uint8List modelBytes,
    required String charsetJson,
    String? dllPath,
  }) {
    final runtime = OrtRuntime.open(dllPath: dllPath);
    final session = runtime.createSession(modelBytes);
    final raw = jsonDecode(charsetJson);
    if (raw is! Map) {
      throw const OrtException('验证码字符表格式不对');
    }
    final charset = <int, String>{};
    raw.forEach((k, v) {
      final index = int.tryParse('$k');
      if (index != null && v is String && v.isNotEmpty) {
        charset[index] = v;
      }
    });
    if (charset.isEmpty) throw const OrtException('验证码字符表为空');
    return DdddOcr._(session, charset);
  }

  /// 识别一张 JPEG/PNG 图片；认不出来返回 `null`。
  ///
  /// 不在这里做长度校验：4399 实际会出现 3 位、4 位的验证码，长度交给上层
  /// 按服务端返回再判断（写死 4 位会把 3 位的账号永远卡在登录页）。
  String? recognize(Uint8List imageBytes) {
    final prep = preprocess(imageBytes);
    if (prep == null) return null;
    final out = _session.run(prep.input, <int>[1, 1, targetHeight, prep.width]);
    return _ctcDecode(out);
  }

  /// 仅供测试/诊断：把图片按模型约定缩放成灰度图。
  CaptchaPreprocess? preprocess(Uint8List imageBytes) {
    final source = img.decodeImage(imageBytes);
    if (source == null || source.width <= 0 || source.height <= 0) return null;

    final width = (source.width * targetHeight / source.height)
        .round()
        .clamp(1, 2000);
    // 必须跟 ddddocr 的 `Image.LANCZOS` 一致：同一张图换 cubic / bilinear
    // 会把个别字符认错（实测 b10 dnxh → dyxh、b12 rh6h → r6h）。
    final resized = _resizeLanczos(source, width, targetHeight);
    final input = Float32List(width * targetHeight);
    final gray = img.Image(width: width, height: targetHeight);
    var at = 0;
    for (var y = 0; y < targetHeight; y++) {
      for (var x = 0; x < width; x++) {
        final p = resized.getPixel(x, y);
        // PIL Image.convert('L') 的 ITU-R 601-2 亮度公式。
        final l = (p.r * 0.299 + p.g * 0.587 + p.b * 0.114).round();
        input[at++] = l / 255.0;
        gray.setPixelRgb(x, y, l, l, l);
      }
    }
    return CaptchaPreprocess(width: width, input: input, gray: gray);
  }

  String? _ctcDecode(OrtTensor out) {
    final shape = out.shape;
    if (shape.length != 3 || shape[0] <= 0 || shape[2] <= 0) return null;
    final steps = shape[0];
    final stride = shape[1] * shape[2];
    final classes = shape[2];

    final buffer = StringBuffer();
    var previous = -1;
    for (var t = 0; t < steps; t++) {
      final base = t * stride;
      var best = 0;
      var bestScore = double.negativeInfinity;
      for (var c = 0; c < classes; c++) {
        final score = out.data[base + c];
        if (score > bestScore) {
          bestScore = score;
          best = c;
        }
      }
      if (best != previous && best != 0) {
        final ch = _charset[best];
        if (ch != null) buffer.write(ch);
      }
      previous = best;
    }
    final text = buffer.toString();
    return text.isEmpty ? null : text;
  }

  void dispose() => _session.dispose();
}

/// Lanczos-3 重采样，按 Pillow `ImagingResample` 的两趟（水平→垂直）实现。
///
/// 不能图省事用 `package:image` 的 cubic：同一张图 b10 会从 `dnxh` 变成
/// `dyxh`、b12 从 `rh6h` 变成 `r6h`，验证码就废了。这里对齐 Pillow 的窗口
/// 公式 `(center ± support + 0.5)` 和 8bit 中间结果。
img.Image _resizeLanczos(img.Image src, int dstW, int dstH) {
  if (dstW == src.width && dstH == src.height) return src;
  final horizontal = _resizeHorizontal(src, dstW);
  return _resizeVertical(horizontal, dstH);
}

img.Image _resizeHorizontal(img.Image src, int dstW) {
  final out = img.Image(width: dstW, height: src.height);
  final scale = src.width / dstW;
  final filterscale = math.max(1.0, scale);
  const support = 3.0 * 1.0;
  final supportScaled = support * filterscale;
  for (var y = 0; y < src.height; y++) {
    for (var x = 0; x < dstW; x++) {
      final center = (x + 0.5) * scale - 0.5;
      final xmin = (center - supportScaled + 0.5).floor().clamp(0, src.width);
      final xmax = (center + supportScaled + 0.5).floor().clamp(0, src.width);
      var sumR = 0.0;
      var sumG = 0.0;
      var sumB = 0.0;
      var sumW = 0.0;
      for (var sx = xmin; sx < xmax; sx++) {
        final w = _lanczos((sx - center) / filterscale);
        if (w == 0) continue;
        final p = src.getPixel(sx, y);
        sumR += p.r * w;
        sumG += p.g * w;
        sumB += p.b * w;
        sumW += w;
      }
      _writePixel(
          out, x, y, sumR, sumG, sumB, sumW, center, y.toDouble(), src, true);
    }
  }
  return out;
}

img.Image _resizeVertical(img.Image src, int dstH) {
  final out = img.Image(width: src.width, height: dstH);
  final scale = src.height / dstH;
  final filterscale = math.max(1.0, scale);
  const supportScaled = 3.0;
  for (var y = 0; y < dstH; y++) {
    final center = (y + 0.5) * scale - 0.5;
    final ymin = (center - supportScaled * filterscale + 0.5)
        .floor()
        .clamp(0, src.height);
    final ymax = (center + supportScaled * filterscale + 0.5)
        .floor()
        .clamp(0, src.height);
    for (var x = 0; x < src.width; x++) {
      var sumR = 0.0;
      var sumG = 0.0;
      var sumB = 0.0;
      var sumW = 0.0;
      for (var sy = ymin; sy < ymax; sy++) {
        final w = _lanczos((sy - center) / filterscale);
        if (w == 0) continue;
        final p = src.getPixel(x, sy);
        sumR += p.r * w;
        sumG += p.g * w;
        sumB += p.b * w;
        sumW += w;
      }
      _writePixel(
          out, x, y, sumR, sumG, sumB, sumW, x.toDouble(), center, src, false);
    }
  }
  return out;
}

void _writePixel(
  img.Image out,
  int x,
  int y,
  double sumR,
  double sumG,
  double sumB,
  double sumW,
  double cx,
  double cy,
  img.Image src,
  bool horizontal,
) {
  if (sumW == 0) {
    final p = horizontal
        ? src.getPixel(cx.round().clamp(0, src.width - 1), y)
        : src.getPixel(x, cy.round().clamp(0, src.height - 1));
    out.setPixelRgb(x, y, p.r, p.g, p.b);
    return;
  }
  out.setPixelRgb(
    x,
    y,
    (sumR / sumW).round().clamp(0, 255),
    (sumG / sumW).round().clamp(0, 255),
    (sumB / sumW).round().clamp(0, 255),
  );
}

double _lanczos(double x) {
  if (x == 0) return 1;
  final ax = x.abs();
  if (ax >= 3) return 0;
  final px = math.pi * x;
  return 3 * math.sin(px) * math.sin(px / 3) / (px * px);
}
