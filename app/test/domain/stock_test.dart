import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/domain/stock.dart';

/// 存档镜像的最小形状（只放 `bag` 里的桶）。
Map<String, Object?> mirror({
  Object? item,
  Object? warehouse,
  Map<String, Object?>? prop,
}) =>
    <String, Object?>{
      'bag': <String, Object?>{
        'item': ?item,
        'warehouseItem': ?warehouse,
      },
      'prop': ?prop,
    };

void main() {
  group('StockCount', () {
    test('两个来源相加：都读得到才算完整', () {
      const bag = StockCount(3);
      const wh = StockCount(5);
      final sum = bag.plus(wh);
      expect(sum.known, 8);
      expect(sum.complete, isTrue);

      final partial = bag.plus(StockCount.unreadable);
      expect(partial.known, 3);
      expect(partial.complete, isFalse, reason: '仓库读不到 → 真实值可能更多');

      expect(
        StockCount.unreadable.plus(StockCount.unreadable).readable,
        isFalse,
      );
    });

    test('floor 只给显示用，不把判不了变成 0 参与判定', () {
      expect(StockCount.unreadable.floor, 0);
      expect(StockCount.unreadable.readable, isFalse);
      expect(const StockCount(0).readable, isTrue);
    });
  });

  group('Stock 的三个范围', () {
    test('bag：只看背包，仓库有也不算', () {
      final s = Stock.of(
        mirror(item: <String, Object?>{'a': 2}, warehouse: <String, Object?>{'a': 9}),
        warehouseEnabled: true,
      );
      expect(s.count('a', StockScope.bag).known, 2);
      expect(s.count('a', StockScope.bag).complete, isTrue);
    });

    test('bagAndWarehouse：开关关 → 退化成只看背包', () {
      final s = Stock.of(
        mirror(item: <String, Object?>{'a': 2}, warehouse: <String, Object?>{'a': 9}),
        warehouseEnabled: false,
      );
      expect(s.count('a', StockScope.bagAndWarehouse).known, 2);
    });

    test('bagAndWarehouse：开关开 → 背包 + 仓库', () {
      final s = Stock.of(
        mirror(item: <String, Object?>{'a': 2}, warehouse: <String, Object?>{'a': 9}),
        warehouseEnabled: true,
      );
      final c = s.count('a', StockScope.bagAndWarehouse);
      expect(c.known, 11);
      expect(c.complete, isTrue);
    });

    test('仓库桶认不出 → 已知量保留，但标记不完整（不许据此报不足）', () {
      final s = Stock.of(
        mirror(item: <String, Object?>{'a': 2}, warehouse: 'nonsense'),
        warehouseEnabled: true,
      );
      final c = s.count('a', StockScope.bagAndWarehouse);
      expect(c.known, 2);
      expect(c.complete, isFalse);
    });

    test('背包桶认不出 → 只剩仓库的量，仍标记不完整', () {
      final s = Stock.of(
        mirror(item: 42, warehouse: <String, Object?>{'a': 7}),
        warehouseEnabled: true,
      );
      final c = s.count('a', StockScope.bagAndWarehouse);
      expect(c.known, 7);
      expect(c.complete, isFalse);
    });

    test('两个桶都认不出 → 完全判不了', () {
      final s = Stock.of(
        mirror(item: 42, warehouse: 'nonsense'),
        warehouseEnabled: true,
      );
      expect(s.count('a', StockScope.bagAndWarehouse).readable, isFalse);
    });

    test('wallet：没注入来源 = 判不了，不是 0', () {
      final s = Stock.of(mirror(item: <String, Object?>{}));
      expect(s.count('spirit', StockScope.wallet).readable, isFalse);
      expect(s.withWallet((id) => id == 'spirit' ? 40 : null)
          .count('spirit', StockScope.wallet).known, 40);
    });
  });

  group('Stock 的桶形态', () {
    test('List 形态 / Map<id,Map> 形态 / Map<id,数字> 形态都能数', () {
      final asList = Stock.of(mirror(item: <Object?>[
        <String, Object?>{'id': 'a', 'count': 4},
      ]));
      expect(asList.count('a').known, 4);

      final asMap = Stock.of(mirror(item: <String, Object?>{
        'a': <String, Object?>{'count': 6},
      }));
      expect(asMap.count('a').known, 6);

      final asNum = Stock.of(mirror(item: <String, Object?>{'a': 8}));
      expect(asNum.count('a').known, 8);
    });

    test('缺 count 字段按 1（与 bagItemCount 同口径）', () {
      final s = Stock.of(mirror(item: <Object?>[
        <String, Object?>{'id': 'a'},
      ]));
      expect(s.count('a').known, 1);
    });
  });

  group('Stock 的编号兼容', () {
    test('8 位真道具 id ↔ 9 位配置 id：原编号查不到时自动换另一种', () {
      const real = '50508945';
      const cfg = '101018001';
      final prop = <String, Object?>{
        cfg: <String, Object?>{'id': real},
      };
      final s = Stock.of(
        mirror(item: <String, Object?>{cfg: 3}, prop: prop),
        propTable: prop,
      );
      expect(s.count(real).known, 3);
      expect(s.count(cfg).known, 3);
    });
  });
}
