import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/protocol/codec.dart';
import 'package:zm5/protocol/packet_buffer.dart';

void main() {
  List<int> hexOf(String h) => [
        for (var i = 0; i < h.length; i += 2)
          int.parse(h.substring(i, i + 2), radix: 16),
      ];

  final doc = jsonDecode(
    File('test/fixtures/golden.json').readAsStringSync(),
  ) as Map<String, Object?>;
  final cases = (doc['cases'] as List)
      .whereType<Map>()
      .where((c) => c['kind'] == 'packet')
      .toList();

  group('PacketBuffer', () {
    test('整包一次喂入', () {
      final buf = PacketBuffer();
      for (final c in cases) {
        final pkts = buf.feed(hexOf('${c['hex']}'));
        expect(pkts.length, 1, reason: '${c['name']}');
        expect(pkts.first.type, (c['expect'] as Map)['type']);
      }
      expect(buf.feed(const <int>[]), isEmpty);
    });

    test('逐字节喂入（半包）', () {
      for (final c in cases) {
        final buf = PacketBuffer();
        final bytes = hexOf('${c['hex']}');
        final got = <Packet>[];
        for (final b in bytes) {
          got.addAll(buf.feed([b]));
        }
        expect(got.length, 1, reason: '${c['name']} 应当恰好凑出一个包');
        expect(got.first.type, (c['expect'] as Map)['type']);
        expect(buf.feed(const <int>[]), isEmpty, reason: '不应有残留');
      }
    });

    test('粘包：两个包一次喂入', () {
      final buf = PacketBuffer();
      final a = pack(typeHeartbeat, const <int>[]);
      final b = pack(typeHandshakeAck, const <int>[]);
      final got = buf.feed([...a, ...b]);
      expect(got.length, 2);
      expect(got[0].type, typeHeartbeat);
      expect(got[1].type, typeHandshakeAck);
    });

    test('数据包能解出里面的 message', () {
      final buf = PacketBuffer();
      for (final c in cases) {
        final pkts = buf.feed(hexOf('${c['hex']}'));
        if (pkts.first.type != typeData) continue;
        final m = decodeMessage(pkts.first.body);
        expect(m.type, msgRequest);
        expect(m.route, 'gate.gateHandler.queryEntry');
        expect((m.body as Map)['uid'], 1);
      }
    });

    test('reset 清空残留', () {
      final buf = PacketBuffer();
      buf.feed(const [typeData, 0, 0, 10, 1]); // 只有半个包
      buf.reset();
      expect(buf.feed(pack(typeHeartbeat, const <int>[])).length, 1);
    });
  });
}
