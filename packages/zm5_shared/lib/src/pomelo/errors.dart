/// 协议层错误。
///
/// 这一层被两侧共用（助手 `app/lib/protocol/` 与抓包 `tools/route-sniffer/`），
/// 所以异常也统一在这里，不再各抛 `FormatException` / `ProtocolException`。
///
/// [PomeloErrorKind] 让调用方能按「怎么坏的」分别处理：`truncated` 通常是半包
/// 还没凑齐（等下一批字节），其余是真错。
library;

enum PomeloErrorKind {
  /// 字节不够：包头、varint、路由、包体被截断。
  truncated,

  /// 数值越界（varint 超过 64 位、包体超过 16MB）。
  overflow,

  /// 解压失败。
  deflate,

  /// 其余协议错误（路由过长等）。
  unsupported,
}

class PomeloProtocolException implements Exception {
  const PomeloProtocolException(
    this.message, {
    this.kind = PomeloErrorKind.unsupported,
  });

  final String message;
  final PomeloErrorKind kind;

  @override
  String toString() => 'PomeloProtocolException(${kind.name}): $message';
}
