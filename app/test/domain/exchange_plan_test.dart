import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/domain/exchange_index.dart' show PropExchangeIndex;
import 'package:zm5/domain/exchange_plan.dart';
import 'package:zm5/domain/spend_plan.dart' show ItemNeed;
import 'package:zm5/domain/stock.dart' show Stock, StockScope;

/// **高换低的唯一实现**（`domain/exchange_plan.dart`）的行为测试。
///
/// 这一组钉的是「所有模块都靠同一份判定」：
/// * 数量只能来自 `Stock`（背包 + 仓库），**不许**自己遍历桶；
/// * 同 type、源 level 更高、1:1、只换缺口、按 level 升序；
/// * 同一批源被多条需求共用时不重复计数；
/// * 判不了（表缺失 / 来源读不到）→ `unknown`，**不许**报成「不足」。
void main() {
  /// 兑换表：type 5 有 4 阶（10→13），type 6 只有 1 阶（不可换）。
  Object? Function(String) tables() => (name) => switch (name) {
    'PropExchange' => <String, Object?>{
      '101006010': <String, Object?>{'type': 5, 'level': 10},
      '101006011': <String, Object?>{'type': 5, 'level': 11},
      '101006012': <String, Object?>{'type': 5, 'level': 12},
      '101006013': <String, Object?>{'type': 5, 'level': 13},
      '101003014': <String, Object?>{'type': 6, 'level': 34},
    },
    _ => null,
  };

  PropExchangeIndex index() => PropExchangeIndex.fromTables(tables());

  Map<String, Object?> infoWith({
    Map<String, int> bag = const <String, int>{},
    Map<String, int> warehouse = const <String, int>{},
  }) => <String, Object?>{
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
  }) => Stock.of(info, warehouseEnabled: warehouse);

  ItemNeed needOf(String id, int count) =>
      (alternatives: <String>[id], count: count);

  group('planExchange', () {
    test('直接够 → 没有动作，且 enough', () {
      final plan = planExchange(
        needs: <ItemNeed>[needOf('101006010', 3)],
        stock: stockOf(infoWith(bag: <String, int>{'101006010': 5})),
        index: index(),
      );
      expect(plan.actions, isEmpty);
      expect(plan.enough, isTrue);
      expect(plan.unknown, isFalse);
    });

    test('缺口只换缺口量，源按 level 升序用（保高阶）', () {
      final plan = planExchange(
        needs: <ItemNeed>[needOf('101006010', 4)],
        stock: stockOf(
          infoWith(
            bag: <String, int>{
              '101006010': 1, // 已有 1 → 缺 3
              '101006013': 9, // 最高阶，应该最后才动
              '101006011': 2,
              '101006012': 5,
            },
          ),
        ),
        index: index(),
      );
      expect(plan.enough, isTrue);
      expect(
        <(String, int)>[for (final a in plan.actions) ('${a.sId}', a.num)],
        <(String, int)>[('101006011', 2), ('101006012', 1)],
        reason: '先 11 阶拿满 2 个再补 1 个 12 阶，13 阶不动',
      );
      expect(plan.total, 3);
    });

    test('源只在仓库 → 照样能换（一键入库的核心回归）', () {
      final plan = planExchange(
        needs: <ItemNeed>[needOf('101006010', 2)],
        stock: stockOf(
          infoWith(warehouse: <String, int>{'101006011': 5}),
        ),
        index: index(),
      );
      expect(plan.enough, isTrue);
      expect(plan.actions.single.sId, 101006011);
      expect(plan.actions.single.num, 2);
    });

    test('背包-仓库开关关着 → 只算背包，源在仓库不算', () {
      final plan = planExchange(
        needs: <ItemNeed>[needOf('101006010', 2)],
        stock: stockOf(
          infoWith(warehouse: <String, int>{'101006011': 5}),
          warehouse: false,
        ),
        index: index(),
      );
      expect(plan.actions, isEmpty);
      expect(plan.enough, isFalse);
      expect(plan.shortTargets, <int>[101006010]);
    });

    test('补不齐 → enough=false 且点名缺口', () {
      final plan = planExchange(
        needs: <ItemNeed>[needOf('101006010', 9)],
        stock: stockOf(infoWith(bag: <String, int>{'101006011': 2})),
        index: index(),
      );
      expect(plan.enough, isFalse);
      expect(plan.shortTargets, <int>[101006010]);
      // 能换的那部分还是要算出来（调用方据此决定换一部分还是整件跳过）
      expect(plan.total, 2);
    });

    test('同 type 没有更高阶（或材料不在兑换表）→ 换不了', () {
      final a = planExchange(
        needs: <ItemNeed>[needOf('101006013', 1)], // 它自己就是最高阶
        stock: stockOf(infoWith(bag: <String, int>{'101006011': 5})),
        index: index(),
      );
      expect(a.enough, isFalse);

      final b = planExchange(
        needs: <ItemNeed>[needOf('101003014', 1)], // type 6 只有一阶
        stock: stockOf(infoWith(bag: <String, int>{'101006011': 5})),
        index: index(),
      );
      expect(b.enough, isFalse);
    });

    test('同一批源被两条需求共用时不重复计数', () {
      final plan = planExchange(
        needs: <ItemNeed>[needOf('101006010', 2), needOf('101006011', 2)],
        stock: stockOf(
          infoWith(bag: <String, int>{'101006012': 3, '101006013': 1}),
        ),
        index: index(),
      );
      // 10 阶缺 2 → 用 12 阶 2 个；11 阶缺 2 → 12 阶只剩 1、再补 13 阶 1
      expect(
        <(int, int)>[for (final a in plan.actions) (a.sId, a.num)],
        <(int, int)>[(101006012, 2), (101006012, 1), (101006013, 1)],
      );
      // 12 阶一共只有 3 个，两次需求合起来正好用完，没有重复计数。
      expect(
        plan.actions
            .where((a) => a.sId == 101006012)
            .fold<int>(0, (s, a) => s + a.num),
        3,
      );
    });

    test('多个备选（a+b）→ 取现有最多的那条算缺口', () {
      final plan = planExchange(
        needs: <ItemNeed>[
          (alternatives: <String>['101006010', '101006011'], count: 3),
        ],
        stock: stockOf(infoWith(bag: <String, int>{'101006011': 3})),
        index: index(),
      );
      expect(plan.enough, isTrue);
      expect(plan.actions, isEmpty, reason: '备选 11 阶已经有 3 个，不用换');
    });

    test('兑换表没加载 → 换不了（表是配置，不算"读不到"）', () {
      final plan = planExchange(
        needs: <ItemNeed>[needOf('101006010', 1)],
        stock: stockOf(infoWith()),
        index: PropExchangeIndex.fromTables((_) => null),
      );
      expect(plan.enough, isFalse);
      expect(plan.unknown, isFalse);
      expect(plan.shortTargets, <int>[101006010]);
    });

    test('库存读不到（没有 bag 桶）→ unknown，不许当「不足」', () {
      final plan = planExchange(
        needs: <ItemNeed>[needOf('101006010', 1)],
        // 空 Stock：没有任何来源 → 读不到。
        stock: const Stock(),
        index: index(),
      );
      expect(plan.unknown, isTrue);
      expect(plan.enough, isFalse);
    });

    test('需求为空 → 空计划且 enough', () {
      final plan = planExchange(
        needs: const <ItemNeed>[],
        stock: stockOf(infoWith()),
        index: index(),
      );
      expect(plan.isEmpty, isTrue);
      expect(plan.enough, isTrue);
      expect(plan.total, 0);
    });

    test('sourceNeeds 汇总同一源（给取料通道用）', () {
      final plan = planExchange(
        needs: <ItemNeed>[needOf('101006010', 4)],
        stock: stockOf(
          infoWith(bag: <String, int>{'101006011': 2, '101006012': 2}),
        ),
        index: index(),
      );
      final needs = plan.sourceNeeds;
      expect(needs.length, 2);
      expect(needs.first.alternatives.first, '101006011');
      expect(needs.first.count, 2);
    });

    test('scope=bag 时只看背包（引擎内联消耗用得上）', () {
      final plan = planExchange(
        needs: <ItemNeed>[needOf('101006010', 2)],
        stock: stockOf(infoWith(warehouse: <String, int>{'101006011': 5})),
        index: index(),
        scope: StockScope.bag,
      );
      expect(plan.enough, isFalse);
    });
  });
}
