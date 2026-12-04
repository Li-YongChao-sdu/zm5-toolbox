import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/domain/exchange_index.dart' show PropExchangeIndex;
import 'package:zm5/domain/mechanics/stove_catalog.dart';
import 'package:zm5/domain/stock.dart' show Stock;
import 'package:zm5/tasks/stove_level_three.dart';

/// 升三级炼丹炉的批量预算：合成段次数 + 材料总需求。
void main() {
  const kNoLimit = 268435455;

  // 只放二品(2)、三品(3)回元露两张配方，每次都给 10 经验。
  final composeTable = <String, Object?>{
    '2': <String, Object?>{
      'labelType': 3,
      'id': 2,
      'name': '二品回元露',
      'composeLevel': 1,
      'composeExp': 10,
      'consume_subType': '101002001',
      'consume_count': '2',
      'consume_type': 'item',
      'dungeonId': kNoLimit,
      'mifangId': kNoLimit,
    },
    '3': <String, Object?>{
      'labelType': 3,
      'id': 3,
      'name': '三品回元露',
      'composeLevel': 2,
      'composeExp': 10,
      'consume_subType': '101002002,101002003',
      'consume_count': '1,1',
      'consume_type': 'item,item',
      'dungeonId': kNoLimit,
      'mifangId': kNoLimit,
    },
  };

  final levelTable = <String, Object?>{
    '2': <String, Object?>{'exp': 400},
    '3': <String, Object?>{'exp': 1800},
  };

  final stove = StoveCatalog.fromTable(composeTable);

  test('1 级炉 0 经验：先二品 40 次再三品 140 次，共 180 次', () {
    final plan = StoveLevelThreeTask.buildPlan(
      level: 1,
      curExp: 0,
      levelTable: levelTable,
      stove: stove,
    );
    expect(plan.segments.map((s) => s.recipeId), <int>[2, 3]);
    expect(plan.segments.map((s) => s.times), <int>[40, 140]);
    expect(plan.totalComposes, 180);
    // 二品材料嗜血藻每次 2 个 → 80；三品两材料各 140。
    expect(plan.needs['101002001'], 80);
    expect(plan.needs['101002002'], 140);
    expect(plan.needs['101002003'], 140);
  });

  test('2 级炉 400 经验：只用三品 140 次', () {
    final plan = StoveLevelThreeTask.buildPlan(
      level: 2,
      curExp: 400,
      levelTable: levelTable,
      stove: stove,
    );
    expect(plan.segments.single.recipeId, 3);
    expect(plan.totalComposes, 140);
    expect(plan.needs['101002002'], 140);
    expect(plan.needs['101002003'], 140);
    expect(plan.needs.containsKey('101002001'), isFalse);
  });

  test('已有部分经验：次数按缺口向上取整', () {
    // 1 级炉已有 350 经验 → 还差 50，二品 5 次。
    final plan = StoveLevelThreeTask.buildPlan(
      level: 1,
      curExp: 350,
      levelTable: levelTable,
      stove: stove,
    );
    expect(plan.segments.first.times, 5);
    expect(plan.needs['101002001'], 10);
  });

  test('planBlocker：直接够 / 高换低补齐 / 都补不齐', () {
    final plan = StoveLevelThreeTask.buildPlan(
      level: 2,
      curExp: 400,
      levelTable: levelTable,
      stove: stove,
    );
    // 三品回元露两种材料各 140；101003002 是 101002002 的同 type 更高阶源。
    final index = PropExchangeIndex.fromTables(
      (t) => t == 'PropExchange'
          ? <String, Object?>{
              '101002002': <String, Object?>{'type': 2, 'level': 2},
              '101003002': <String, Object?>{'type': 2, 'level': 3},
            }
          : null,
    );
    String? block(int low, int high) => StoveLevelThreeTask.planBlocker(
      plan: plan,
      index: index,
      stock: Stock.of(<String, Object?>{
        'bag': <String, Object?>{
          'item': <String, Object?>{
            '101002002': <String, Object?>{'id': 101002002, 'count': low},
            '101002003': <String, Object?>{'id': 101002003, 'count': 140},
            '101003002': <String, Object?>{'id': 101003002, 'count': high},
          },
        },
      }),
      allowExchange: true,
    );
    expect(block(140, 0), isNull);
    expect(block(100, 40), isNull, reason: '缺口 40 由高阶材料 1:1 补齐');
    expect(block(100, 20), '材料不足');
  });
}
