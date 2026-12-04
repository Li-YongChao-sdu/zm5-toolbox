import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/transport/endpoints.dart';

/// gate 候选顺序：对齐官方 `zm5.as:156`（8 台随机），并优先复用上次成功的。
void main() {
  group('gateCandidates', () {
    test('没有上次成功记录：8 台都出现、不重复', () {
      final gates = gateCandidates(random: Random(1));
      expect(gates, hasLength(prodHosts.length));
      expect(gates.toSet(), prodHosts.toSet());
    });

    test('上次成功的排第一，其余 7 台都还在', () {
      final last = prodHosts[3];
      final gates = gateCandidates(lastGood: last, random: Random(2));
      expect(gates.first, last);
      expect(gates.toSet(), prodHosts.toSet());
      expect(gates.sublist(1), isNot(contains(last)));
    });

    test('上次成功的不在池里（换了池）→ 不硬塞', () {
      final gates = gateCandidates(
        lastGood: '9.9.9.9',
        pool: <String>['1.1.1.1', '2.2.2.2'],
        random: Random(1),
      );
      expect(gates.toSet(), <String>{'1.1.1.1', '2.2.2.2'});
    });

    test('override 只返回指定的一台（诊断页不换线）', () {
      expect(
        gateCandidates(override: '1.2.3.4', lastGood: prodHosts.first),
        <String>['1.2.3.4'],
      );
    });

    test('随机顺序不是固定列表（官方就是随机选）', () {
      final gates = gateCandidates(random: Random(7));
      expect(gates, isNot(equals(prodHosts)));
    });

    test('不会改动 prodHosts 的原顺序', () {
      final before = List<String>.from(prodHosts);
      gateCandidates(random: Random(3));
      expect(prodHosts, before);
    });
  });

  test('换线预算：单台上限 6 秒，最多 3 台，总预算 15 秒', () {
    expect(gateAttemptTimeout, const Duration(seconds: 6));
    expect(gateFailoverTries, 3);
    expect(gateFailoverBudget, const Duration(seconds: 15));
    expect(gateAttemptGap, const Duration(milliseconds: 350));
  });
}
