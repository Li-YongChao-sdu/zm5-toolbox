import 'dart:typed_data';

import 'package:zm5_shared/zm5_shared.dart' as shared;

/// 一个完整包：`[type][body]`（4 字节头已剥掉）。
class Packet {
  const Packet(this.type, this.body);

  final int type;
  final Uint8List body;

  @override
  String toString() => 'Packet(type=$type, len=${body.length})';
}

/// 增量解析器：处理半包 / 粘包。
///
/// 缓冲区逻辑在 `package:zm5_shared`（抓包工具用的是同一份）—— 这条以前
/// 两边各写一遍，边界条件（半包残留、粘包切片）稍有出入就会一边正常一边丢包。
class PacketBuffer {
  final shared.PomeloPacketBuffer _inner = shared.PomeloPacketBuffer();

  /// 还没凑齐的残留字节数。
  int get pendingBytes => _inner.pendingBytes;

  /// 喂入原始字节，返回本次能凑齐的完整包。
  List<Packet> feed(List<int> data) => <Packet>[
    for (final packet in _inner.feed(data)) Packet(packet.type, packet.body),
  ];

  void reset() => _inner.reset();
}
