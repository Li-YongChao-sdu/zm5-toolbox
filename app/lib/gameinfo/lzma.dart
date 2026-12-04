/// LZMA / SWF 容器解压。
///
/// 两种布局（都是实测格式，见 `docs/GAME-REF.md` §5、`zm5-gameinfo` skill）：
/// * **`LZMA-alone`**：`cg1_*.swf`（其实是**裸 AMF3**）里每张表的 `data`。
///   13 字节头 = 1 props + 4 dictSize + 8 uncompressedSize。
/// * **`ZWS`**：主 SWF `v<版本>.swf`（LZMA）。
///   8B 头 + 4B 压缩长度 + 5B props + 原始 LZMA 流；未压缩长度在 SWF 头 `[4..8)`。
///
/// 解码器用 `package:archive` 的 `LzmaDecoder`（纯 Dart，实测 3~49 MB/s）。
library;

import 'dart:io' show ZLibCodec;
import 'dart:typed_data';

// `package:archive` 的公开入口 `archive.dart` 并未再导出 `LzmaDecoder`（见该包
// 3.6.1 版 `lib/archive.dart` 的 export 清单，只导出了 bzip2/gzip/xz/zip/zlib 等
// 解码器）。容器解压离不开它的纯 Dart LZMA 解码器，自己重写一遍不划算 —— 破例直取。
// ignore: implementation_imports
import 'package:archive/src/lzma/lzma_decoder.dart';
// `InputStream` 是 decoder 所在的同一内部层（`src/util/`）；既已直取 src，就一起从
// src 引，免得再拉 `archive.dart` 这个 barrel 把整包解压器都带进来。
// ignore: implementation_imports
import 'package:archive/src/util/input_stream.dart';

/// 解 SWF 容器，返回内部字节。
///
/// * `FWS` 未压缩 → 原样返回
/// * `CWS` zlib → 解压 `[8..]`
/// * `ZWS` LZMA → 按 ZWS 布局解压
Uint8List swfBody(Uint8List swf) {
  if (swf.length < 8) throw const FormatException('SWF 太短');
  final magic = String.fromCharCodes(swf, 0, 3);
  switch (magic) {
    case 'FWS':
      return swf;
    case 'CWS':
      return zlibDecode(Uint8List.sublistView(swf, 8));
    case 'ZWS':
      final size = _le32(swf, 4) - 8;
      return _lzma(Uint8List.sublistView(swf, 17), size, Uint8List.sublistView(swf, 12, 17));
    default:
      throw FormatException('未知 SWF 魔数: $magic');
  }
}

/// 解 `LZMA-alone`（13 字节头）。
Uint8List lzmaAlone(Uint8List data) {
  if (data.length < 14) throw const FormatException('LZMA-alone 太短');
  var size = 0;
  for (var i = 5; i < 13; i++) {
    size |= (data[i] & 0xff) << (8 * (i - 5));
  }
  return _lzma(Uint8List.sublistView(data, 13), size, Uint8List.sublistView(data, 0, 5));
}

/// zlib 解压；失败则按 raw deflate 再试一次（对齐 Python 侧 `try_inflate`）。
Uint8List zlibDecode(Uint8List data) {
  try {
    return Uint8List.fromList(ZLibCodec().decode(data));
  } catch (_) {
    return Uint8List.fromList(ZLibCodec(raw: true).decode(data));
  }
}

int _le32(Uint8List b, int at) =>
    b[at] | (b[at + 1] << 8) | (b[at + 2] << 16) | (b[at + 3] << 24);

/// 5 字节 props = `[pb*5+lp]*9+lc` + 4 字节 dictSize（解码器自己长字典，忽略 dictSize）。
Uint8List _lzma(Uint8List compressed, int size, Uint8List props) {
  if (size <= 0) throw const FormatException('LZMA 未压缩长度非法');
  final b = props[0];
  final lc = b % 9;
  final rest = b ~/ 9;
  final lp = rest % 5;
  final pb = rest ~/ 5;
  final decoder = LzmaDecoder()
    ..reset(
      literalContextBits: lc,
      literalPositionBits: lp,
      positionBits: pb,
      resetDictionary: true,
    );
  return decoder.decode(InputStream(compressed), size);
}
