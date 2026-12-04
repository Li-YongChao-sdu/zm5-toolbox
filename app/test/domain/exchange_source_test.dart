import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/domain/exchange_index.dart' show PropExchangeIndex;
import 'package:zm5/domain/exchange_plan.dart' show exchangeSourceStockOf;
import 'package:zm5/domain/stock.dart' show Stock, StockScope;

/// **`exchangeSourceStockOf`（详情里「可换 Z」的数据源）的行为测试**。
///
/// 钉住：同一兑换链所有更高阶材料 B+C+… 求和、明细按 level 从低到高、
/// 跟随 `StockScope` / 仓库开关、读不到区分 unknown 不当 0（用户 2026-11-08）。
void main() {
  const t = 101006010; // type 5 / level 10（目标）
  const b = 101006011; // type 5 / level 11
  const c = 101006012; // type 5 / level 12
  const d = 101006013; // type 5 / level 13

  Object? Function(String) tables() => (name) => switch (name) {
        'PropExchange' => <String, Object?>{
          '$t': <String, Object?>{'type': 5, 'level': 10},
          '$b': <String, Object?>{'type': 5, 'level': 11},
          '$c': <String, Object?>{'type': 5, 'level': 12},
          '$d': <String, Object?>{'type': 5, 'level': 13},
          '101003014': <String, Object?>{'type': 6, 'level': 34},
        },
        _ => null,
      };

  PropExchangeIndex index() => PropExchangeIndex.fromTables(tables());

  Map<String, Object?> infoWith({
    Map<String, int> bag = const <String, int>{},
    Map<String, int> warehouse = const <String, int>{},
  }) =>
      <String, Object?>{
        'bag': <String, Object?>{
          'item': <String, Object?>{
            for (final e in bag.entries)
              e.key: <String, Object?>{'id': e.key, 'count': e.value},
          },
          'warehouseItem': <String, Object?>{
            for (final e in warehouse.entries)
              e.key: <String, Object?>{'id': e.key, 'count': e.value},
          },
        },
      };

  Stock stockOf(
    Map<String, Object?> info, {
    bool warehouse = true,
  }) =>
      Stock.of(info, warehouseEnabled: warehouse);

  group('B+C 求和与低阶优先', () {
    test('所有更高阶材料可用总量 = B+C+…，目标自己（同阶）排除', () {
      final s = exchangeSourceStockOf(
        targetId: t,
        stock: stockOf(infoWith(bag: <String, int>{'$b': 2, '$c': 3, '$d': 4})),
        index: index(),
      );
      expect(s.unknown, isFalse);
      expect(s.total, 9);
      expect(s.entries.length, 3);
      expect(<int>[for (final e in s.entries) e.sub],
          isNot(contains(t)), reason: '同阶就是目标自己');
    });

    test('明细按 level 从低到高（默认先动低阶、保高阶）', () {
      final s = exchangeSourceStockOf(
        targetId: t,
        stock: stockOf(infoWith(bag: <String, int>{'$d': 1, '$b': 1, '$c': 1})),
        index: index(),
      );
      expect(<int>[for (final e in s.entries) e.level], <int>[11, 12, 13]);
      expect(<int>[for (final e in s.entries) e.sub], <int>[b, c, d]);
    });

    test('目标就是最高阶 → 空明细、unknown=false、total=0', () {
      final s = exchangeSourceStockOf(
        targetId: d,
        stock: stockOf(infoWith(bag: <String, int>{'$b': 5})),
        index: index(),
      );
      expect(s.entries, isEmpty);
      expect(s.unknown, isFalse);
      expect(s.total, 0);
    });
  });

  group('跟随 StockScope 与仓库开关', () {
    test('开关开（bagAndWarehouse）→ 源只在仓库也算进来', () {
      final s = exchangeSourceStockOf(
        targetId: t,
        stock: stockOf(infoWith(warehouse: <String, int>{'$b': 5})),
        index: index(),
        scope: StockScope.bagAndWarehouse,
      );
      expect(s.unknown, isFalse);
      expect(s.total, 5);
    });

    test('scope=bag → 只看背包，仓库源不计入', () {
      final s = exchangeSourceStockOf(
        targetId: t,
        stock: stockOf(infoWith(warehouse: <String, int>{'$b': 5})),
        index: index(),
        scope: StockScope.bag,
      );
      expect(s.total, 0);
    });

    test('存档开关关着（bagAndWarehouse 退化成 bag）→ 仓库源不计入', () {
      final s = exchangeSourceStockOf(
        targetId: t,
        stock: stockOf(
          infoWith(warehouse: <String, int>{'$b': 5}),
          warehouse: false,
        ),
        index: index(),
        scope: StockScope.bagAndWarehouse,
      );
      expect(s.total, 0);
    });

    test('背包 + 仓库都放 → 两半相加', () {
      final s = exchangeSourceStockOf(
        targetId: t,
        stock: stockOf(infoWith(
          bag: <String, int>{'$b': 2, '$c': 1},
          warehouse: <String, int>{'$b': 3, '$d': 4},
        )),
        index: index(),
        scope: StockScope.bagAndWarehouse,
      );
      // b = 背包 2 + 仓库 3 = 5；c = 1；d = 4 → 10
      expect(s.total, 10);
    });
  });

  group('读不到 / 表缺失 → unknown，不许当 0', () {
    test('兑换表缺失 → unknown', () {
      final s = exchangeSourceStockOf(
        targetId: t,
        stock: stockOf(infoWith(bag: <String, int>{'$b': 5})),
        index: PropExchangeIndex.fromTables((_) => null),
      );
      expect(s.unknown, isTrue);
      expect(s.entries, isEmpty);
    });

    test('目标不在兑换表 → unknown', () {
      final s = exchangeSourceStockOf(
        targetId: 999999999,
        stock: stockOf(infoWith()),
        index: index(),
      );
      expect(s.unknown, isTrue);
    });

    test('来源读不到（空 Stock）→ unknown 置位，total 只是已知下限', () {
      final s = exchangeSourceStockOf(
        targetId: t,
        stock: const Stock(),
        index: index(),
      );
      expect(s.unknown, isTrue);
      expect(s.total, 0);
    });
  });
}
