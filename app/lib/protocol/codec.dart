/// Pomelo 协议的助手侧入口。
///
/// **字节处理全部在 `package:zm5_shared`**（抓包工具 `tools/route-sniffer/`
/// 用的是同一份实现）—— 包头长度、varint、msgType、deflate 只要两边各写一遍，
/// 迟早会错位，而错位的表现是「能收到字节但一条路由都解不出来」，极难查。
///
/// 这里只保留助手特有的那部分：抛 `ProtocolException` 家族异常（上层
/// `connection.dart` 的日志与重试逻辑按它分流），以及把结果包成 [Msg]。
library;

import 'dart:typed_data';

import 'package:zm5_shared/zm5_shared.dart' as shared;

import 'errors.dart';

/// 常量与字节级工具直接对外转发，调用方（`connection.dart`）不必改 import。
export 'package:zm5_shared/zm5_shared.dart'
    show
        compressGzipMask,
        compressRouteMask,
        decodeVarint,
        deflateThreshold,
        encodeVarint,
        inflate,
        msgNotify,
        msgPush,
        msgRequest,
        msgResponse,
        msgTypeMask,
        msgTypeShift,
        pack,
        tryDeflate,
        typeData,
        typeHandshake,
        typeHandshakeAck,
        typeHeartbeat,
        typeKick;

/// 一条已解码的 pomelo 消息。
class Msg {
  const Msg({
    required this.type,
    required this.id,
    required this.route,
    required this.body,
  });

  final int type;
  final int id;

  /// 路由名；压缩路由且字典没命中时是数字码（保留原行为，避免上游误判成 null）。
  final Object? route;
  final Object? body;

  @override
  String toString() => 'Msg(type=$type, id=$id, route=$route)';
}

/// 与 `org.idream.pomelo.Message.encode` 对齐。
///
/// [route] 为 `String` 是全量路由名；为 `int` 是压缩后的数字码。
Uint8List encodeMessage(int id, int msgType, Object route, Object? body) =>
    shared.encodeMessage(id, msgType, route, body);

/// 与 `org.idream.pomelo.Message.decode` 对齐。
///
/// [routeByCode]：握手下发的路由字典（数字码 → 路由名）。服务端对「非请求」
/// （push/notify）用压缩路由时，官方会 `Routedict.getName(code)` 还原成名字，
/// 这里同样还原；没有字典时保留数字码。
Msg decodeMessage(List<int> data, {Map<int, String>? routeByCode}) {
  try {
    final message = shared.decodeMessage(
      data,
      resolveRoute: routeByCode == null ? null : (code) => routeByCode[code],
    );
    return Msg(
      type: message.messageType,
      id: message.requestId,
      route: message.route ?? message.routeCode,
      body: message.body,
    );
  } on shared.PomeloProtocolException catch (error) {
    // 异常类型保持助手侧原样：上层按 `TruncatedPacketException` 区分
    // 「半包/坏包」与「其他协议错误」。
    if (error.kind == shared.PomeloErrorKind.truncated) {
      throw const TruncatedPacketException();
    }
    throw ProtocolException(error.message);
  }
}
