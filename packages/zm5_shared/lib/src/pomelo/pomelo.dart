/// Pomelo 协议的最外层入口。
///
/// 只放协议本身的字节处理，不掺业务：谁都能用，谁都不该往里加游戏知识。
library;

export 'constants.dart';
export 'deflate.dart';
export 'errors.dart';
export 'message.dart';
export 'packet_buffer.dart';
export 'varint.dart';
