import 'dart:io';
import 'dart:typed_data';

import 'errors.dart';

/// body 超过这个长度才尝试 deflate（与 Python 实现一致）。
const int deflateThreshold = 1024;

final ZLibCodec _rawDeflate = ZLibCodec(raw: true);

/// 返回 raw deflate 结果；不压缩更短时返回 null。
Uint8List? tryDeflate(List<int> raw) {
  if (raw.length <= deflateThreshold) return null;
  try {
    final out = _rawDeflate.encode(raw);
    return out.length < raw.length ? Uint8List.fromList(out) : null;
  } on Object {
    return null;
  }
}

/// 依次尝试 raw deflate、zlib 头（与 Python `wbits=-15 / 15` 对齐）。
///
/// 只试 raw 的话，服务端用 zlib 封包时整条消息会被判成解析失败 —— 这是
/// 「明明有字典却读不出路由」那类问题的真凶之一，别省这一步。
Uint8List inflate(List<int> data) {
  try {
    return Uint8List.fromList(_rawDeflate.decode(data));
  } on Object {
    // 落到 zlib 头再试。
  }
  try {
    return Uint8List.fromList(ZLibCodec().decode(data));
  } on Object {
    throw const PomeloProtocolException(
      'deflate 解压失败',
      kind: PomeloErrorKind.deflate,
    );
  }
}
