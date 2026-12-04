import 'dart:convert';
import 'dart:typed_data';

import 'constants.dart';
import 'deflate.dart';
import 'errors.dart';
import 'varint.dart';

/// 一条已解码的 pomelo 消息。
///
/// 两个消费方的关注点不同，所以字段取并集：
///
/// * 助手侧只关心 `messageType` / `requestId` / `route`（名字或数字码）/ `body`；
/// * 抓包侧还要 `routeCode`（字典没命中时仍想显示原始编号）与 `parseError`
///   （body 不是合法 JSON 时留个原因，而不是静默当成字符串）。
class PomeloMessage {
  const PomeloMessage({
    required this.messageType,
    this.requestId = 0,
    this.route,
    this.routeCode,
    this.body,
    this.compressedBody = false,
    this.parseError,
  });

  final int messageType;

  /// request / response 才有；其余类型恒为 0。
  final int requestId;

  /// 已还原的路由名。压缩路由且字典没命中时为 null。
  final String? route;

  /// 压缩路由的原始数字码；未压缩路由为 null。
  final int? routeCode;

  final Object? body;
  final bool compressedBody;
  final String? parseError;

  /// 需要 requestId 的消息类型（request / response）。
  bool get hasRequestId =>
      messageType == msgRequest || messageType == msgResponse;

  /// 需要路由的消息类型（request / notify / push）。
  bool get hasRoute =>
      messageType == msgRequest ||
      messageType == msgNotify ||
      messageType == msgPush;

  /// 路由的显示名：名字优先，否则退回 `route:<编号>`。
  String get routeLabel => route ?? 'route:${routeCode ?? -1}';

  @override
  String toString() =>
      'PomeloMessage(type=$messageType, id=$requestId, route=$routeLabel)';
}

/// 与 `org.idream.pomelo.Message.encode` 对齐。
///
/// [route] 为 `String` 是全量路由名；为 `int` 是压缩后的数字码。
Uint8List encodeMessage(int id, int msgType, Object route, Object? body) {
  final routeIsCode = route is! String;
  var flag = ((id == 0 ? 1 : 0) << msgTypeShift) | (routeIsCode ? 1 : 0);

  final out = BytesBuilder();
  out.addByte(flag); // 先占位，压完 body 再回填
  if (id != 0) out.add(encodeVarint(id));

  if (route is String) {
    final bytes = utf8.encode(route);
    if (bytes.length > 255) {
      throw PomeloProtocolException('route too long: $route');
    }
    out.addByte(bytes.length);
    out.add(bytes);
  } else {
    final code = route as int;
    out.addByte((code >> 8) & 0xff);
    out.addByte(code & 0xff);
  }

  final raw = Uint8List.fromList(
    utf8.encode(jsonEncode(body ?? const <String, Object?>{})),
  );
  final gz = tryDeflate(raw);
  if (gz != null) {
    flag |= compressGzipMask;
    out.add(gz);
  } else {
    out.add(raw);
  }

  final bytes = out.takeBytes();
  bytes[0] = flag;
  return bytes;
}

/// 与 `org.idream.pomelo.Message.decode` 对齐。
///
/// [resolveRoute]：把压缩路由的数字码还原成路由名。助手侧传握手字典，
/// 抓包侧传「本连接字典 + 全局兜底」；返回 null 表示没命中，此时
/// [PomeloMessage.route] 为 null，调用方决定显示成什么。
PomeloMessage decodeMessage(
  List<int> data, {
  String? Function(int code)? resolveRoute,
}) {
  if (data.isEmpty) {
    throw const PomeloProtocolException(
      '空消息',
      kind: PomeloErrorKind.truncated,
    );
  }
  final flag = data[0];
  final compressedRoute = (flag & compressRouteMask) != 0;
  final messageType = (flag >> msgTypeShift) & msgTypeMask;
  var offset = 1;
  var requestId = 0;

  if (messageType == msgRequest || messageType == msgResponse) {
    final decoded = decodeVarint(data, offset);
    requestId = decoded.$1;
    offset = decoded.$2;
  }

  String? route;
  int? routeCode;
  if (messageType == msgRequest ||
      messageType == msgNotify ||
      messageType == msgPush) {
    if (compressedRoute) {
      if (offset + 2 > data.length) {
        throw const PomeloProtocolException(
          '压缩路由截断',
          kind: PomeloErrorKind.truncated,
        );
      }
      routeCode = (data[offset] << 8) | data[offset + 1];
      route = resolveRoute?.call(routeCode);
      offset += 2;
    } else {
      if (offset >= data.length) {
        throw const PomeloProtocolException(
          '路由长度截断',
          kind: PomeloErrorKind.truncated,
        );
      }
      final routeLength = data[offset++];
      if (offset + routeLength > data.length) {
        throw const PomeloProtocolException(
          '路由内容截断',
          kind: PomeloErrorKind.truncated,
        );
      }
      route = utf8.decode(
        _slice(data, offset, offset + routeLength),
        allowMalformed: true,
      );
      offset += routeLength;
    }
  }

  var bodyBytes = _slice(data, offset, data.length);
  final compressedBody = (flag & compressGzipMask) != 0;
  if (compressedBody) bodyBytes = inflate(bodyBytes);

  Object? body;
  String? parseError;
  if (bodyBytes.isNotEmpty) {
    final text = utf8.decode(bodyBytes, allowMalformed: true);
    try {
      body = jsonDecode(text);
    } on FormatException catch (error) {
      // 不是 JSON 也照留原文：抓包里偶尔有「二进制味道」的字段，
      // 整条丢弃比留着更难查。
      body = text;
      parseError = 'JSON 解析失败：${error.message}';
    }
  }

  return PomeloMessage(
    messageType: messageType,
    requestId: requestId,
    route: route,
    routeCode: routeCode,
    body: body,
    compressedBody: compressedBody,
    parseError: parseError,
  );
}

/// 不复制底层字节的前提下切一段。
Uint8List _slice(List<int> data, int start, int end) {
  if (start >= end) return Uint8List(0);
  if (data is Uint8List) return Uint8List.sublistView(data, start, end);
  return Uint8List.fromList(data.sublist(start, end));
}
