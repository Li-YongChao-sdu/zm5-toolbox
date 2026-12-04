import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 公共模块的**唯一硬约束**：依赖方向单向。
///
/// 这条不是洁癖：`lib/` 一旦 import Flutter 或反过来 import 消费方，
/// 「两边共用一份实现」就退化成「公共模块被某一方拖着走」，而 app 的
/// A1「内核纯净」也会被绕过（那边只扫 `app/lib/` 自己）。
void main() {
  final libFiles = Directory('lib')
      .listSync(recursive: true)
      .whereType<File>()
      .where((file) => file.path.endsWith('.dart'))
      .toList();

  final forbiddenImport = RegExp(
    r'''^\s*(import|export)\s+['"](package:flutter|package:flutter_test|package:zm5/|dart:ui)''',
  );

  test('lib/ 有文件（扫得到才有意义）', () {
    expect(libFiles, isNotEmpty);
  });

  test('lib/ 不 import Flutter、不 import 消费方', () {
    final offenders = <String>[];
    for (final file in libFiles) {
      final lines = file.readAsStringSync().split('\n');
      for (final line in lines) {
        if (forbiddenImport.hasMatch(line)) {
          offenders.add('${file.path}: ${line.trim()}');
        }
      }
    }
    expect(offenders, isEmpty, reason: offenders.join('\n'));
  });

  test('pubspec 的 dependencies 段里没有 flutter（只在 dev_dependencies 用 flutter_test）', () {
    final text = File('pubspec.yaml').readAsStringSync();
    final runtime = text.split('dev_dependencies:').first;
    expect(runtime.contains('flutter:'), isFalse);
    expect(runtime.contains('package:flutter'), isFalse);
  });
}
