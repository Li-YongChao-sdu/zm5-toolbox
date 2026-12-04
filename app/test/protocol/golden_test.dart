import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/protocol/codec.dart';

/// 协议黄金样本 —— 字节由 `tools/golden/gen_golden.py`（Python 实现）生成。
///
/// 这是「Python 作为校验工具」（DEV.md §12）的落点：
/// Python 编码 → 存盘 → Dart 解码回放比对。
void main() {
  final file = File('test/fixtures/golden.json');
  if (!file.existsSync()) {
    throw StateError('缺少黄金样本，请先跑：python tools/golden/gen_golden.py');
  }

  final doc = jsonDecode(file.readAsStringSync()) as Map<String, Object?>;
  final cases = (doc['cases'] as List).whereType<Map>().toList();

  List<int> hexOf(String h) => [
        for (var i = 0; i < h.length; i += 2) int.parse(h.substring(i, i + 2), radix: 16),
      ];

  group('黄金样本（Python 生成 → Dart 解码）', () {
    for (final c in cases) {
      final name = '${c['name']}';
      final kind = '${c['kind']}';
      final hex = '${c['hex']}';
      final expectMap = Map<String, Object?>.from(c['expect'] as Map);

      test(name, () {
        final bytes = hexOf(hex);
        if (kind == 'message') {
          final m = decodeMessage(bytes);
          expect(m.type, expectMap['type'], reason: 'msg type');
          expect(m.id, expectMap['id'], reason: 'msg id');
          expect('${m.route}', '${expectMap['route']}', reason: 'route');
          expect(jsonEncode(m.body), jsonEncode(expectMap['body']), reason: 'body');
        } else {
          // packet：只校验 type + payload 原样
          expect(bytes[0], expectMap['type'], reason: 'packet type');
          final len = (bytes[1] << 16) | (bytes[2] << 8) | bytes[3];
          final payload = bytes.sublist(4, 4 + len);
          expect(payload.map((b) => b.toRadixString(16).padLeft(2, '0')).join(),
              expectMap['payload'], reason: 'payload');
        }
      });
    }
  });

  group('编码 ↔ 解码往返（Dart 自洽）', () {
    test('request', () {
      final body = {'uid': 42, 'name': '悟空'};
      final m = decodeMessage(encodeMessage(11, msgRequest,
          'gate.gateHandler.queryEntry', body));
      expect(m.type, msgRequest);
      expect(m.id, 11);
      expect(m.route, 'gate.gateHandler.queryEntry');
      expect(jsonEncode(m.body), jsonEncode(body));
    });

    test('notify 无 id', () {
      final m = decodeMessage(
          encodeMessage(0, msgNotify, 'scene.userHandler.clientClick', {}));
      expect(m.type, msgNotify);
      expect(m.id, 0);
      expect(m.body, <String, Object?>{});
    });

    test('压缩路由（数字码）', () {
      final m = decodeMessage(encodeMessage(5, msgRequest, 65535, {'a': 2}));
      expect(m.route, 65535);
      expect((m.body as Map)['a'], 2);
    });

    test('超过阈值的 body 走 deflate，且能还原', () {
      final text = '造梦西游' * 600;
      final m = decodeMessage(encodeMessage(1, msgRequest, 'big', {'t': text}));
      expect((m.body as Map)['t'], text);
    });
  });

  group('varint', () {
    for (final n in const [0, 1, 127, 128, 300, 16384, 1 << 20]) {
      test('$n 往返', () {
        final b = encodeVarint(n);
        final (v, off) = decodeVarint(b, 0);
        expect(v, n);
        expect(off, b.length);
      });
    }
  });

  group('包头', () {
    test('4 字节 [type][len BE24]', () {
      final p = pack(typeData, [1, 2, 3]);
      expect(p.length, 7);
      expect(p[0], typeData);
      expect(p[1], 0);
      expect(p[2], 0);
      expect(p[3], 3);
      expect(p.sublist(4), [1, 2, 3]);
    });

    test('超大包抛错', () {
      expect(() => pack(typeData, List<int>.filled(1 << 24, 0)),
          throwsA(isA<Exception>()));
    });
  });
}
