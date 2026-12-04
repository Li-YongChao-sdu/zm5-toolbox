import 'dart:typed_data';

import 'errors.dart';

/// 无符号 varint（7 位一组，最高位表示「还有下一字节」）。
Uint8List encodeVarint(int n) {
  final out = BytesBuilder();
  var value = n;
  while (true) {
    final byte = value & 0x7f;
    value >>= 7;
    if (value != 0) {
      out.addByte(byte | 0x80);
    } else {
      out.addByte(byte);
      return out.takeBytes();
    }
  }
}

/// 解码一个 varint，返回 `(value, nextOffset)`。
(int, int) decodeVarint(List<int> buf, int offset) {
  var value = 0;
  var shift = 0;
  while (true) {
    if (offset >= buf.length) {
      throw const PomeloProtocolException(
        'varint 截断',
        kind: PomeloErrorKind.truncated,
      );
    }
    final byte = buf[offset++];
    value |= (byte & 0x7f) << shift;
    if ((byte & 0x80) == 0) return (value, offset);
    shift += 7;
    if (shift > 63) {
      throw const PomeloProtocolException(
        'varint 溢出',
        kind: PomeloErrorKind.overflow,
      );
    }
  }
}
