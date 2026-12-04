import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/gameinfo/amf3.dart';
import 'package:zm5/gameinfo/cg1.dart';
import 'package:zm5/gameinfo/lzma.dart';

import 'repo_root.dart';

/// GameInfo 解析核心：AMF3 读取 / SWF 容器解压 / cg1 包解析。
void main() {
  group('AMF3', () {
    test('数组先读关联键，再读连续元素，保留对象引用', () {
      final bytes = Uint8List.fromList([
        0x09, 0x05, 0x01, // 两元素数组
        0x0a, 0x0b, 0x01, 0x03, 0x78, 0x04, 7, 0x01, // {x:7}
        0x0a, 0x02, // 对象表索引1，索引0是外层数组
      ]);
      final out = Amf3Reader(bytes).read() as List;
      expect(out, [
        {'x': 7},
        {'x': 7},
      ]);
      expect(identical(out[0], out[1]), isTrue);
      expect(
        Amf3Reader(
          Uint8List.fromList([0x09, 0x03, 0x03, 0x78, 0x04, 7, 0x01, 0x04, 8]),
        ).read(),
        {'x': 7, '0': 8},
      );
    });
    test('sealed 对象 {fn: 2}', () {
      // traits = (1<<4)|0b11 → cnt=1 / ext=0 / dyn=0 / sealed
      final bytes = Uint8List.fromList([
        0x0A, // object
        0x13, // traits
        0x01, // class alias ""（空串不入字符串表）
        0x05, 0x66, 0x6E, // 成员名 "fn"
        0x04, 0x02, // 整数 u29 = 2
      ]);
      expect(Amf3Reader(bytes).read(), {'fn': 2});
    });

    test('字符串', () {
      final bytes = Uint8List.fromList([
        0x06, 0x0B, 0x68, 0x65, 0x6C, 0x6C, 0x6F, // "hello"
      ]);
      expect(Amf3Reader(bytes).read(), 'hello');
    });

    test('byteArray', () {
      final bytes = Uint8List.fromList([
        0x0C, 0x07, 0xAA, 0xBB, 0xCC, // 3 字节
      ]);
      expect(Amf3Reader(bytes).read(), [0xAA, 0xBB, 0xCC]);
    });

    test('U29 1~3 字节', () {
      expect(Amf3Reader(Uint8List.fromList([0x04, 0x05])).read(), 5);
      expect(Amf3Reader(Uint8List.fromList([0x04, 0x81, 0x00])).read(), 128);
      expect(
        Amf3Reader(Uint8List.fromList([0x04, 0xFF, 0xFF, 0x7F])).read(),
        0x1FFFFF,
      );
    });

    test('U29 第 4 字节是完整 8 位', () {
      // 真实字节：低 7 位只剩 2^21，旧实现会把 23,831,110 读成 11,915,590。
      expect(
        Amf3Reader(Uint8List.fromList([0x04, 0x85, 0xD7, 0xA2, 0x46])).read(),
        23831110,
      );
      expect(
        Amf3Reader(Uint8List.fromList([0x04, 0x80, 0xDF, 0x9D, 0x14])).read(),
        3120404,
      );
    });

    test('U29 负整数：-1 是 ff ff ff ff', () {
      expect(
        Amf3Reader(Uint8List.fromList([0x04, 0xFF, 0xFF, 0xFF, 0xFF])).read(),
        -1,
      );
      // -20 的正确编码（旧导出写成了 268435436）。
      expect(
        Amf3Reader(Uint8List.fromList([0x04, 0xFF, 0xFF, 0xFF, 0xEC])).read(),
        -20,
      );
    });
  });

  group('SWF 容器', () {
    test('CWS 解 zlib', () {
      final inner = Uint8List.fromList(
        utf8.encode('gameresources_20261008_1.xml'),
      );
      expect(swfBody(_cws(inner)), equals(inner));
    });

    test('FWS 原样返回', () {
      final raw = Uint8List.fromList(utf8.encode('FWS\x11payload'));
      expect(swfBody(raw), equals(raw));
    });

    test('未知魔数报错', () {
      expect(
        () => swfBody(Uint8List.fromList(utf8.encode('XYZ\x11payload'))),
        throwsFormatException,
      );
    });
  });

  test('cg1 解析（本机有真实包时才跑）', () {
    final dir = repoSub('swf/downloads');
    if (!dir.existsSync()) return;
    final files =
        dir
            .listSync()
            .whereType<File>()
            .where((f) => f.uri.pathSegments.last.startsWith('cg1_'))
            .toList()
          ..sort((a, b) => a.path.compareTo(b.path));
    if (files.isEmpty) return;

    final bundle = Cg1Bundle.parse(files.last.readAsBytesSync());
    expect(bundle.tables.length, greaterThan(300));
    expect(bundle.tables['Activity'], isA<Map<Object?, Object?>>());
    expect(bundle.tables['TeacherLearn'], isA<Map<Object?, Object?>>());
    expect(bundle.hot().keys, containsAll(['Activity', 'VIP', 'TeacherLearn']));
  });
}

Uint8List _cws(Uint8List inner) {
  final z = Uint8List.fromList(ZLibCodec().encode(inner));
  final total = 8 + z.length;
  return Uint8List.fromList([
    ...utf8.encode('CWS'),
    0x11,
    total & 0xff,
    (total >> 8) & 0xff,
    (total >> 16) & 0xff,
    (total >> 24) & 0xff,
    ...z,
  ]);
}
