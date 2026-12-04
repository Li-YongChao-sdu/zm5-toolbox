import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/battle/consumption.dart';

void main() {
  test('数量不再抖动（2026-10-25）：旧配置带抖 50% 也只按 count 用', () {
    const c = Consumption(itemId: '101009001', count: 10, countJitterPct: 50);
    expect(c.actualCount(0.0), 10);
    expect(c.actualCount(0.5), 10);
    expect(c.actualCount(1.0), 10);
    // 「最坏用量」也不再按抖动放大 → 不会把需求算大、误判道具不足。
    expect(maxCountOf(c), 10);
    expect(consumptionNeeds(<Consumption>[c], 3)['101009001'], 30);
  });

  test('json 往返', () {
    const c = Consumption(
      itemId: '101009001',
      target: '2',
      count: 2,
      atPct: 80,
      atJitterPct: 10,
      countJitterPct: 5,
    );
    final back = Consumption.fromJson(c.toJson());
    expect(back.itemId, '101009001');
    expect(back.target, '2');
    expect(back.count, 2);
    expect(back.atPct, 80);
    expect(back.atJitterPct, 10);
    // 数量抖动已废弃：不再写出（旧 JSON 里的该键读入后仍然兼容，但不参与计算）。
    expect(c.toJson().containsKey('countJitterPct'), isFalse);
    expect(back.countJitterPct, 0);
  });

  test('consumptionsOf：过滤空 itemId、非列表 → 空', () {
    expect(consumptionsOf(null), isEmpty);
    expect(consumptionsOf('x'), isEmpty);
    const targeted = <Consumption>[
      Consumption(itemId: 'a', target: '1'),
      Consumption(itemId: 'b', target: '2'),
      Consumption(itemId: 'c'),
    ];
    expect(
      consumptionsForTarget(targeted, '2').map((c) => c.itemId),
      <String>['b'],
    );
    final list = consumptionsOf(<Object?>[
      <String, Object?>{'itemId': '101009001', 'count': 1},
      <String, Object?>{'itemId': '', 'count': 1},
      'bad',
    ]);
    expect(list.length, 1);
    expect(list.single.itemId, '101009001');
  });

  group('本地数量校验（刷图开跑前判够不够）', () {
    test('maxCountOf：就是配的数量（数量抖动已废弃）；0/负 → 0', () {
      expect(maxCountOf(const Consumption(itemId: 'a', count: 3)), 3);
      // 旧配置里还带着 50% 数量抖动 → 不再放大"最坏用量"（否则会误判道具不足）。
      expect(
          maxCountOf(
              const Consumption(itemId: 'a', count: 3, countJitterPct: 50)),
          3);
      expect(
          maxCountOf(
              const Consumption(itemId: 'a', count: 0, countJitterPct: 50)),
          0);
    });

    test('consumptionNeeds：同道具累加 × 轮数；空表 / 轮数<=0 → 空', () {
      final need = consumptionNeeds(const <Consumption>[
        Consumption(itemId: 'a', count: 2, countJitterPct: 0),
        Consumption(itemId: 'a', count: 1, countJitterPct: 100), // 抖动已废弃 → 记 1
        Consumption(itemId: 'b', count: 1),
      ], 3);
      expect(need['a'], (2 + 1) * 3); // 9
      expect(need['b'], 3);
      expect(consumptionNeeds(const <Consumption>[], 3), isEmpty);
      expect(
          consumptionNeeds(
              const <Consumption>[Consumption(itemId: 'a', count: 1)], 0),
          isEmpty);
    });

    test('consumptionShortage：够 → null；不够 → 一句人话（没有的按 0 算）', () {
      const list = <Consumption>[
        Consumption(itemId: '101009006', count: 2),
      ];
      // 够
      expect(
          consumptionShortage(list, 2, (id) => id == '101009006' ? 4 : 0, null),
          isNull);
      // 不够（需 4，现有 3）
      final s =
          consumptionShortage(list, 2, (id) => id == '101009006' ? 3 : 0, null);
      expect(s, contains('道具不足'));
      expect(s, contains('需 4'));
      expect(s, contains('现有 3'));
      // 背包读不到（null）→ 判不了 → 不表态（**不再当 0**，那会把"判不了"说成"不足"）
      expect(consumptionShortage(list, 1, (id) => null, null), isNull);
    });

    test('consumptionShortage：拿不到背包 → 不表态（null）', () {
      const list = <Consumption>[Consumption(itemId: 'a', count: 1)];
      expect(consumptionShortage(list, 1, null, null), isNull);
    });

    test('consumptionShortage：extra 把免费复活算进还魂丹可用量', () {
      const list = <Consumption>[Consumption(itemId: '101001001', count: 3)];
      // 背包 1 个 + 免费 2 次 = 够 3 次
      expect(
        consumptionShortage(
          list,
          1,
          (id) => id == '101001001' ? 1 : 0,
          null,
          extra: (id) => id == '101001001' ? 2 : 0,
        ),
        isNull,
      );
      // 不带 extra（旧调用）→ 仍按背包判不够。
      expect(
        consumptionShortage(
            list, 1, (id) => id == '101001001' ? 1 : 0, null),
        contains('道具不足'),
      );
    });
  });
}
