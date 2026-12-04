import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/domain/spend_plan.dart';
import 'package:zm5/domain/stock.dart';

Stock stockOf({
  Map<String, Object?>? bag,
  Map<String, Object?>? warehouse,
  bool enabled = true,
  Map<String, Object?>? wallet,
  bool warehouseBroken = false,
}) =>
    Stock.of(
      <String, Object?>{
        'bag': <String, Object?>{
          'item': ?bag,
          // 后写的键覆盖先写的：`broken` 时故意盖掉正常桶，模拟"桶形态认不出"。
          'warehouseItem': ?warehouse,
          if (warehouseBroken) 'warehouseItem': 'broken',
        },
      },
      warehouseEnabled: enabled,
      walletOf: wallet == null ? null : (id) => wallet[id] as int?,
    );

ItemNeed need(String id, int count, {List<String>? alternatives}) =>
    (alternatives: alternatives ?? <String>[id], count: count);

void main() {
  group('planSpend 的三种结论', () {
    test('背包够 → affordable，不排搬运', () {
      final plan = planSpend(
        stockOf(bag: {'a': 10}),
        SpendRequest(items: <ItemNeed>[need('a', 5)]),
      );
      expect(plan.verdict, SpendVerdict.affordable);
      expect(plan.moves, isEmpty);
      expect(plan.reason, isNull);
    });

    test('背包不够、仓库够 → affordable + 只搬差额', () {
      final plan = planSpend(
        stockOf(bag: {'a': 2}, warehouse: {'a': 9}),
        SpendRequest(items: <ItemNeed>[need('a', 10)]),
      );
      expect(plan.verdict, SpendVerdict.affordable);
      expect(plan.moves.single.itemId, 'a');
      expect(plan.moves.single.count, 8, reason: '只搬差的那 8 个');
      expect(plan.moves.single.fromWarehouse, isTrue);
    });

    test('scope=bag 时不看仓库 → short（刷图里打不开背包）', () {
      final plan = planSpend(
        stockOf(bag: {'a': 2}, warehouse: {'a': 9}),
        SpendRequest(items: <ItemNeed>[need('a', 10)], scope: StockScope.bag),
      );
      expect(plan.verdict, SpendVerdict.short);
      expect(plan.moves, isEmpty);
      expect(plan.reason, contains('需 10'));
    });

    test('仓库桶认不出 → unknown，绝不说成"不足"', () {
      final plan = planSpend(
        stockOf(bag: {'a': 2}, warehouseBroken: true),
        SpendRequest(items: <ItemNeed>[need('a', 10)]),
      );
      expect(plan.verdict, SpendVerdict.unknown);
      expect(plan.reason, contains('数据未就绪'));
      expect(plan.reason, isNot(contains('不足')));
    });

    test('完全读不到背包 → unknown', () {
      final plan = planSpend(
        Stock.of(<String, Object?>{'bag': <String, Object?>{'item': 42}},
            warehouseEnabled: true),
        SpendRequest(items: <ItemNeed>[need('a', 1)]),
      );
      expect(plan.verdict, SpendVerdict.unknown);
    });
  });

  group('备选（配置里的 a+b）', () {
    test('第一个不够、第二个够 → 用第二个，且不动仓库', () {
      final plan = planSpend(
        stockOf(bag: {'a': 1, 'b': 9}),
        SpendRequest(items: <ItemNeed>[
          need('a', 5, alternatives: <String>['a', 'b']),
        ]),
      );
      expect(plan.verdict, SpendVerdict.affordable);
      expect(plan.moves, isEmpty);
    });

    test('两个都只在仓库 → 搬合计最多的那个', () {
      final plan = planSpend(
        stockOf(bag: {}, warehouse: {'a': 3, 'b': 8}),
        SpendRequest(items: <ItemNeed>[
          need('a', 5, alternatives: <String>['a', 'b']),
        ]),
      );
      expect(plan.verdict, SpendVerdict.affordable);
      expect(plan.moves.single.itemId, 'b');
      expect(plan.moves.single.count, 5);
    });
  });

  group('高换低', () {
    test('直接材料不够但兑换能补 → affordable，不报不足', () {
      final plan = planSpend(
        stockOf(bag: {'a': 0}, warehouse: {}),
        SpendRequest(
          items: <ItemNeed>[need('a', 5)],
          exchangeCovers: (n) => n.alternatives.contains('a'),
        ),
      );
      expect(plan.verdict, SpendVerdict.affordable);
    });

    test('没开兑换就按不足算', () {
      final plan = planSpend(
        stockOf(bag: {'a': 0}, warehouse: {}),
        SpendRequest(items: <ItemNeed>[need('a', 5)]),
      );
      expect(plan.verdict, SpendVerdict.short);
    });
  });

  group('货币', () {
    test('灵魂不够 → short', () {
      final plan = planSpend(
        stockOf(bag: {}, wallet: {'spirit': 30}),
        SpendRequest(coins: <String, int>{'spirit': 120}),
      );
      expect(plan.verdict, SpendVerdict.short);
      expect(plan.reason, contains('spirit'));
    });

    test('没有余额来源 → unknown（不是 0）', () {
      final plan = planSpend(
        stockOf(bag: {}),
        SpendRequest(coins: <String, int>{'coin': 1000}),
      );
      expect(plan.verdict, SpendVerdict.unknown);
    });
  });

  group('多需求', () {
    test('同一件道具被两条需求共用 → 搬运量累加', () {
      final plan = planSpend(
        stockOf(bag: {'a': 0}, warehouse: {'a': 100}),
        SpendRequest(items: <ItemNeed>[need('a', 3), need('a', 4)]),
      );
      expect(plan.verdict, SpendVerdict.affordable);
      expect(plan.moves.length, 1);
      expect(plan.moves.single.count, 7);
    });

    test('一条够一条不够 → 整体 short', () {
      final plan = planSpend(
        stockOf(bag: {'a': 100, 'b': 1}, warehouse: {}),
        SpendRequest(items: <ItemNeed>[need('a', 1), need('b', 5)]),
      );
      expect(plan.verdict, SpendVerdict.short);
    });

    test('merge：任一 short 就是 short，原因拼在一起', () {
      final a = planSpend(
        stockOf(bag: {'a': 1}, warehouse: {}),
        SpendRequest(items: <ItemNeed>[need('a', 1)]),
      );
      final b = planSpend(
        stockOf(bag: {'b': 1}, warehouse: {}),
        SpendRequest(items: <ItemNeed>[need('b', 5)]),
      );
      final m = a.merge(b);
      expect(m.verdict, SpendVerdict.short);
      expect(m.reason, contains('b'));
    });
  });

  group('scaleNeeds', () {
    test('按轮数放大，非正数丢掉', () {
      final scaled = scaleNeeds(<ItemNeed>[need('a', 2), need('b', 0)], 3);
      expect(scaled.length, 1);
      expect(scaled.single.count, 6);
    });
  });
}
