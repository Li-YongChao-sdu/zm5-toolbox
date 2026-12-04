import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:zm5_shared/zm5_shared.dart';

Uint8List _bytes(String text) => Uint8List.fromList(utf8.encode(text));

void main() {
  group('RouteDictionary', () {
    test('从握手包学字典（{名字: 编号} 形态）', () {
      final dictionary = RouteDictionary();
      final added = dictionary.learnFromHandshake(
        _bytes('{"sys":{"dict":{"onQuestFinish":42,"copy.copyHandler.enter":7}}}'),
      );
      expect(added, 2);
      expect(dictionary.nameOf(42), 'onQuestFinish');
      expect(dictionary.display(7), 'copy.copyHandler.enter');
      expect(dictionary.isNotEmpty, isTrue);
    });

    test('数组形态：下标即编号', () {
      final dictionary = RouteDictionary();
      dictionary.learnFromHandshake(_bytes('{"dict":["a.b","c.d"]}'));
      expect(dictionary.nameOf(0), 'a.b');
      expect(dictionary.nameOf(1), 'c.d');
    });

    test('整体 JSON 坏掉时，从原文抠 dict 子串救回来', () {
      const broken = '{"sys":{"dict":{"x.y":9}},"protos":{坏字节}}';
      final dictionary = RouteDictionary();
      final added = dictionary.learnFromHandshake(_bytes(broken));
      expect(added, 1, reason: '抠出 dict 就够，不必整包可解析');
      expect(dictionary.nameOf(9), 'x.y');
    });

    test('兜底字典：本层查不到去父层找，且条目会下沉', () {
      final global = RouteDictionary()..learn(<int, String>{5: 'g.h'});
      final local = RouteDictionary(fallback: global);

      expect(local.nameOf(5), 'g.h');
      // 本连接学到的新条目应当同时写进兜底：同一游戏所有服共用一套表。
      local.learn(<int, String>{6: 'n.m'});
      expect(global.nameOf(6), 'n.m');
      // 去重后的条数不能把同一条算两遍。
      expect(local.size, 2);
      expect(global.size, 2);
    });

    test('重复学习同一条不算新增', () {
      final dictionary = RouteDictionary();
      dictionary.learn(<int, String>{1: 'a'});
      expect(dictionary.learn(<int, String>{1: 'a'}), 0);
      expect(dictionary.learn(<int, String>{1: ''}), 0, reason: '空名字直接忽略');
    });

    test('toJson / fromJson 往返', () {
      final dictionary = RouteDictionary()..learn(<int, String>{3: 'a.b', 4: 'c.d'});
      final restored = RouteDictionary.fromJson(
        jsonDecode(jsonEncode(dictionary.toJson())),
      );
      expect(restored.merged(), dictionary.merged());
    });
  });
}
