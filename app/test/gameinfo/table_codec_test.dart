import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/gameinfo/table_codec.dart';

void main() {
  test('保留普通字典、数组、标量和空值', () {
    for (final value in [
      {
        '1': {'name': '配置'},
      },
      [1, 'text', false],
      'text',
      42,
      false,
      null,
    ]) {
      expect(decodeConfigTable(jsonDecode(encodeConfigTable(value))), value);
    }
  });

  test('循环引用和共享引用经过JSON缓存仍能恢复', () {
    final root = <String, Object?>{};
    final list = <Object?>[root];
    root['self'] = root;
    root['children'] = list;
    root['alias'] = list;
    final restored =
        decodeConfigTable(jsonDecode(encodeConfigTable(root))) as Map;
    expect(identical(restored, restored['self']), isTrue);
    expect(identical(restored['children'], restored['alias']), isTrue);
    expect(identical((restored['children'] as List).single, restored), isTrue);
  });
}
