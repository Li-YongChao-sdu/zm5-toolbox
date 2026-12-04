import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/core/util.dart';

/// 服务器字段安全转 bool：官方 AS3 把值赋给 `Boolean` 型变量时会强制转换
/// （`1` / `"1"` / `true` 都算真），Dart 侧必须同样宽容。
void main() {
  group('compactWan（战力等大数字 → 万）', () {
    test('整数万不带小数，非整数万保留一位', () {
      expect(compactWan(9999), '9999');
      expect(compactWan(10000), '1w');
      expect(compactWan(200000), '20w');
      expect(compactWan(750000), '75w');
      expect(compactWan(1102000), '110.2w');
      expect(compactWan(1102600), '110.3w');
    });
  });

  group('asBool（服务器布尔字段容错读法）', () {
    /// (原始值, 期望) —— 表驱动，覆盖真机出现过的三种形态。
    const cases = <(Object?, bool)>[
      // —— 真（含线上事故：havePwd 是布尔 true）——
      (true, true),
      (1, true),
      (1.0, true),
      (-1, true),
      ('1', true),
      ('true', true),
      ('TRUE', true),
      (' true ', true),
      ('yes', true),
      ('2', true),
      // —— 假 ——
      (false, false),
      (0, false),
      (0.0, false),
      ('0', false),
      ('false', false),
      ('FALSE', false),
      ('', false),
      ('   ', false),
      ('null', false),
      // —— 其它类型一律 false ——
      (null, false),
      (<Object?>[], false),
      (<String, Object?>{}, false),
      (Object(), false),
    ];

    for (final (raw, expected) in cases) {
      test('${raw.runtimeType} $raw → $expected', () {
        expect(asBool(raw), expected);
      });
    }
  });

  group('asInt / asDouble 未被改动（回归守门）', () {
    test('asInt：num 直取 / 数字串解析 / 其余回退 orElse', () {
      expect(asInt(3), 3);
      expect(asInt('3'), 3);
      expect(asInt('3.9'), 3);
      expect(asInt(true), 0, reason: 'asInt 对 bool 仍回退 orElse（别改成 1）');
      expect(asInt(null, orElse: 7), 7);
    });

    test('asDouble：num 直取 / 数字串解析 / 其余回退 orElse', () {
      expect(asDouble(3), 3.0);
      expect(asDouble('3.5'), 3.5);
      expect(asDouble(true, orElse: 1), 1);
    });
  });

  group('isNoLimit（「无 / 不限」哨兵）', () {
    test('真值 -1 与旧解析器的 268435455 都算「无」', () {
      expect(isNoLimit(-1), isTrue);
      expect(isNoLimit('-1'), isTrue);
      expect(isNoLimit(268435455), isTrue);
      expect(isNoLimit(268435436), isTrue, reason: '旧导出把 -20 也写成 268435xxx');
    });

    test('正常 id / 数值不算「无」', () {
      expect(isNoLimit(0), isFalse);
      expect(isNoLimit(1001), isFalse);
      expect(isNoLimit(null), isFalse);
    });
  });

  group('codeOf（回包 code 宽容读）', () {
    test('数字 / 字符串数字都读成同一个值（对齐官方 AS3 的宽松比较）', () {
      // 官方 `RequestServerCmd.as:82-91` / `Pomelo.as:212` 用的是 AS3 的 `==`，
      // `"200" == 200` 为真 → 官方天然接受字符串形态。
      expect(codeOf(<String, Object?>{'code': 200}), 200);
      expect(codeOf(<String, Object?>{'code': '200'}), 200);
      expect(codeOf(<String, Object?>{'code': ' 200 '}), 200);
    });

    test('缺失 / 非数字 / 非 Map → orElse（默认 -1，任何调用方都别当成功）', () {
      expect(codeOf(const <String, Object?>{}), -1);
      expect(codeOf(const <String, Object?>{'code': 'abc'}), -1);
      expect(codeOf(const <String, Object?>{'code': 'abc'}, orElse: 0), 0);
      expect(codeOf(null), -1);
      expect(codeOf('nope'), -1);
    });
  });
}
