import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:zm5_shared/zm5_shared.dart';

void main() {
  group('varint', () {
    test('往返：0 / 1 / 127 / 128 / 16384 / 大数', () {
      for (final value in <int>[0, 1, 127, 128, 300, 16384, 1 << 40]) {
        final bytes = encodeVarint(value);
        final decoded = decodeVarint(bytes, 0);
        expect(decoded.$1, value, reason: '$value');
        expect(decoded.$2, bytes.length, reason: '$value 应当正好读完');
      }
    });

    test('截断抛 truncated（不是越界崩溃）', () {
      expect(
        () => decodeVarint(const <int>[0x80], 0),
        throwsA(
          isA<PomeloProtocolException>().having(
            (e) => e.kind,
            'kind',
            PomeloErrorKind.truncated,
          ),
        ),
      );
    });
  });

  group('包头', () {
    test('4 字节，长度按大端写在低 3 位', () {
      final frame = pack(typeData, <int>[0xaa, 0xbb]);
      expect(frame.length, 6);
      expect(frame[0], typeData);
      expect(frame[1], 0);
      expect(frame[2], 0);
      expect(frame[3], 2);
      expect(frame.sublist(4), <int>[0xaa, 0xbb]);
    });

    test('unpack 能还原，字节不够时返回 null', () {
      final frame = pack(typeHandshake, <int>[1, 2, 3]);
      final got = unpack(frame);
      expect(got, isNotNull);
      expect(got!.$1, typeHandshake);
      expect(got.$2, <int>[1, 2, 3]);
      expect(unpack(Uint8List.fromList(frame.sublist(0, 5))), isNull);
    });
  });

  group('消息编解码', () {
    test('请求：id + 路由 + body 往返', () {
      final bytes = encodeMessage(
        7,
        msgRequest,
        'scene.userHandler.getPower',
        const <String, Object?>{'p1': 1},
      );
      final m = decodeMessage(bytes);
      expect(m.messageType, msgRequest);
      expect(m.requestId, 7);
      expect(m.route, 'scene.userHandler.getPower');
      expect(m.routeCode, isNull);
      expect(m.body, const <String, Object?>{'p1': 1});
      expect(m.hasRequestId, isTrue);
    });

    test('notify：没有 requestId', () {
      final bytes = encodeMessage(0, msgNotify, 'copy.copyHandler.loadComplete', null);
      final m = decodeMessage(bytes);
      expect(m.messageType, msgNotify);
      expect(m.requestId, 0);
      expect(m.hasRequestId, isFalse);
      // 编码时 body 统一写 `{}`（官方实现就是这样），解回来是空对象而不是 null。
      expect(m.body, isEmpty);
    });

    test('压缩路由：字典命中还原名字，没命中保留编号', () {
      final bytes = encodeMessage(0, msgPush, 42, const <String, Object?>{'a': 1});
      final hit = decodeMessage(bytes, resolveRoute: (code) => 'onQuestFinish');
      expect(hit.route, 'onQuestFinish');
      expect(hit.routeCode, 42);

      final miss = decodeMessage(bytes);
      expect(miss.route, isNull);
      expect(miss.routeCode, 42);
      expect(miss.routeLabel, 'route:42');
    });

    test('大 body 走 deflate，解回来一字不差', () {
      final body = <String, Object?>{
        'list': List<Object?>.generate(200, (i) => <String, Object?>{'i': i}),
      };
      final bytes = encodeMessage(3, msgRequest, 'a.b.c', body);
      final m = decodeMessage(bytes);
      expect(m.compressedBody, isTrue, reason: '超过 1024 字节且可压缩，应当压缩');
      expect(jsonEncode(m.body), jsonEncode(body));
    });

    test('body 不是 JSON 时留原文 + parseError，不抛异常', () {
      final route = utf8.encode('a.b.c');
      final raw = utf8.encode('not-json');
      final bytes = <int>[
        (msgNotify << msgTypeShift),
        route.length,
        ...route,
        ...raw,
      ];
      final m = decodeMessage(Uint8List.fromList(bytes));
      expect(m.body, 'not-json');
      expect(m.parseError, isNotNull);
    });

    test('空字节抛 truncated', () {
      expect(
        () => decodeMessage(const <int>[]),
        throwsA(isA<PomeloProtocolException>()),
      );
    });
  });

  group('包缓冲', () {
    test('整包、逐字节、粘包三种喂法结果一致', () {
      final a = pack(typeData, <int>[1, 2, 3]);
      final b = pack(typeHeartbeat, const <int>[]);
      final all = <int>[...a, ...b];

      final once = PomeloPacketBuffer().feed(all);
      expect(once.map((p) => p.type), <int>[typeData, typeHeartbeat]);
      expect(once.first.body, <int>[1, 2, 3]);

      final buffer = PomeloPacketBuffer();
      final got = <PomeloPacket>[];
      for (final byte in all) {
        got.addAll(buffer.feed(<int>[byte]));
      }
      expect(got.map((p) => p.type), <int>[typeData, typeHeartbeat]);
      expect(buffer.pendingBytes, 0, reason: '不应有残留');
    });

    test('半包留着等下一批', () {
      final buffer = PomeloPacketBuffer();
      expect(buffer.feed(<int>[typeData, 0, 0, 5, 1, 2]), isEmpty);
      expect(buffer.pendingBytes, 6);
      final rest = buffer.feed(<int>[3, 4, 5]);
      expect(rest, hasLength(1));
      expect(rest.single.body, <int>[1, 2, 3, 4, 5]);
    });

    test('reset 清空残留', () {
      final buffer = PomeloPacketBuffer()..feed(<int>[typeData, 0, 0, 9, 1]);
      buffer.reset();
      expect(buffer.feed(pack(typeHeartbeat, const <int>[])), hasLength(1));
    });
  });
}
