/// 协议层错误。全部是「会传给日志的普通异常」，不参与重试（见 DEV.md P1）。
library;

class ProtocolException implements Exception {
  const ProtocolException(this.message);
  final String message;

  @override
  String toString() => 'ProtocolException: $message';
}

class ConnectionClosedException implements Exception {
  const ConnectionClosedException([this.reason = 'server closed']);
  final String reason;

  @override
  String toString() => 'ConnectionClosed: $reason';
}

class HandshakeFailedException implements Exception {
  const HandshakeFailedException(this.code, this.detail);
  final int code;
  final String detail;

  @override
  String toString() => 'HandshakeFailed(code=$code): $detail';
}

class RequestTimeoutException implements Exception {
  const RequestTimeoutException(this.route, this.timeoutMs);
  final String route;
  final int timeoutMs;

  @override
  String toString() => 'RequestTimeout: $route 超过 ${timeoutMs}ms 无响应';
}

class KickedException implements Exception {
  const KickedException();
  @override
  String toString() => '被服务器踢下线';
}

class TruncatedPacketException implements Exception {
  const TruncatedPacketException();
  @override
  String toString() => '包体不完整';
}

/// 心跳看门狗判掉线（P5-Q3）：`2×heartbeatSeconds` 没收到服务端 `type=3`。
///
/// 依据（P4 豁免场景）：服务端踢线**不保证**先发通知（半开连接对客户端
/// 完全无感），心跳超时是唯一可靠的掉线信号。
class HeartbeatLostException implements Exception {
  const HeartbeatLostException(this.timeoutSeconds);
  final int timeoutSeconds;

  @override
  String toString() => '心跳中断（${timeoutSeconds}s 未收到服务端心跳）';
}
