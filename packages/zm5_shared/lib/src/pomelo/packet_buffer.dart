import 'dart:typed_data';

/// 一个完整包：`[type][body]`（4 字节头已剥掉）。
class PomeloPacket {
  const PomeloPacket({required this.type, required this.body});

  final int type;
  final Uint8List body;

  int get length => body.length;

  @override
  String toString() => 'PomeloPacket(type=$type, len=${body.length})';
}

/// 增量解析器：处理半包 / 粘包。
///
/// 一条 TLS 记录里可能塞了多个 pomelo 包，也可能一个包被拆成多条记录；
/// 助手走 `dart:io` socket（同样不保证边界），抓包走中继（TCP 分段更碎）。
/// 两边缓冲策略一致，所以这份实现只写一次。
class PomeloPacketBuffer {
  final BytesBuilder _pending = BytesBuilder();

  /// 待凑齐的残留字节数（排查「为什么一直不出包」时有用）。
  int get pendingBytes => _pending.length;

  /// 喂入原始字节，返回本次能凑齐的完整包。
  List<PomeloPacket> feed(List<int> data) {
    if (data.isNotEmpty) _pending.add(data);
    final all = _pending.takeBytes();
    final out = <PomeloPacket>[];
    var offset = 0;

    while (all.length - offset >= 4) {
      final type = all[offset];
      final length =
          (all[offset + 1] << 16) | (all[offset + 2] << 8) | all[offset + 3];
      if (all.length - offset - 4 < length) break; // 半包，等下一批
      out.add(
        PomeloPacket(
          type: type,
          body: Uint8List.sublistView(all, offset + 4, offset + 4 + length),
        ),
      );
      offset += 4 + length;
    }

    if (offset < all.length) {
      // 只把没消费完的部分放回去。
      _pending.add(Uint8List.sublistView(all, offset));
    }
    return out;
  }

  void reset() => _pending.clear();
}
