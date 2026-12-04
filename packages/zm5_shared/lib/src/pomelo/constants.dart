import 'dart:typed_data';

import 'errors.dart';

/// Pomelo 外层包类型。
const int typeHandshake = 1;
const int typeHandshakeAck = 2;
const int typeHeartbeat = 3;
const int typeData = 4;
const int typeKick = 5;

/// 消息 flag（与 `org.idream.pomelo.Message` 对齐）。
const int compressRouteMask = 0x01; // bit0  路由已压缩（数字码）
const int compressGzipMask = 0x10; // bit4  body 用 raw deflate 压缩
const int msgTypeShift = 1; // bit1-3 消息类型
const int msgTypeMask = 7;

const int msgRequest = 0;
const int msgNotify = 1;
const int msgResponse = 2;
const int msgPush = 3;

/// 包头：`[type:1][len:3 big-endian]` —— **4 字节，不是 5 字节**。
///
/// 官方 Node 客户端与 Python 校验工具都是这个长度；写成 5 字节会整体错位，
/// 表现为「能收到字节但一条路由都解不出来」。
Uint8List pack(int type, List<int> body) {
  if (body.length >= 1 << 24) {
    throw const PomeloProtocolException(
      'package too large',
      kind: PomeloErrorKind.overflow,
    );
  }
  final out = Uint8List(4 + body.length);
  out[0] = type & 0xff;
  out[1] = (body.length >> 16) & 0xff;
  out[2] = (body.length >> 8) & 0xff;
  out[3] = body.length & 0xff;
  out.setRange(4, out.length, body);
  return out;
}

/// 剥掉包头：返回 `(type, body)`；字节不够时返回 null。
(int, Uint8List)? unpack(Uint8List frame) {
  if (frame.length < 4) return null;
  final length = (frame[1] << 16) | (frame[2] << 8) | frame[3];
  if (frame.length < 4 + length) return null;
  return (frame[0], Uint8List.sublistView(frame, 4, 4 + length));
}
