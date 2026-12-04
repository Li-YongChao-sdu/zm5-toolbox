import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/domain/exchange_index.dart' show PropExchangeIndex;
import 'package:zm5/domain/exchange_plan.dart';
import 'package:zm5/domain/mechanics/stove_catalog.dart';
import 'package:zm5/domain/spend_plan.dart' show ItemNeed;
import 'package:zm5/domain/stock.dart' show Stock;
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/tasks/grow/stove_compose.dart';
import 'package:zm5/tasks/service/executability_engine.dart';
import 'package:zm5/tasks/task.dart';

/// **炼丹炉终于和背包-仓库算法同一口径**（2026-11-08 用户报「炼丹炉也一样」）。
///
/// 原来 `StoveCatalog.materialCount` 直接遍历 `bag.item`，「一键入库」把材料
/// 存进仓库后，炉子一律判「材料不足」。现在数量只能来自 `Stock`，
/// 高换低预演与 run 都走 `planExchange`（同 type、更高 level、1:1）。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// 配方 `pill`：材料 `101` 每次 2 个；`111` 是同 type 的更高阶（兑换源）。
  const target = '101';
  const source = '111';

  Object? Function(String) tables() => (t) => switch (t) {
    'Compose' => <String, Object?>{
      'pill': <String, Object?>{
        'id': 3001,
        'labelType': 3,
        'name': '一品丹',
        'targetId': '501',
        'targetType': 'item',
        'composeLevel': 1,
        'dungeonId': 268435455,
        'mifangId': 268435455,
        'composeExp': 10,
        'consume_type': 'item',
        'consume_subType': target,
        'consume_count': '2',
      },
    },
    'PropExchange' => <String, Object?>{
      target: <String, Object?>{'type': 5, 'level': 10},
      source: <String, Object?>{'type': 5, 'level': 11},
    },
    'Prop' => <String, Object?>{
      target: <String, Object?>{'id': target, 'name': '嗜血藻'},
      source: <String, Object?>{'id': source, 'name': '赤血藻'},
    },
    _ => null,
  };

  Map<String, Object?> infoOf({
    Map<String, int> bag = const <String, int>{},
    Map<String, int> warehouse = const <String, int>{},
  }) => <String, Object?>{
    'compose': <String, Object?>{'level': 1, 'exp': 0},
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

  DailyContext ctxOf(Map<String, Object?> info, {bool warehouse = true}) =>
      DailyContext(
        slot: SlotInfo(
          index: 0,
          slotSettings: SlotSettings(bagWarehouse: warehouse),
        ),
        serverTime: DateTime(2026, 11, 8, 15, 40),
        catalog: FunctionOpenCatalog(),
        questMap: const <int, dynamic>{},
        passedLevels: const <int, int>{},
        monthCardData: null,
        liveness: 0,
        tables: tables(),
        rawInfo: info,
        bagWarehouseEnabled: warehouse,
        itemName: (id) => null,
      );

  test('materialCount 走 Stock：仓库里的材料也算', () {
    final info = infoOf(warehouse: <String, int>{target: 7});
    final stock = Stock.of(info, warehouseEnabled: true);
    final stove = StoveCatalog.fromTable(tables()('Compose'));
    final recipe = stove.byId(3001)!;
    expect(stove.materialCount(stock, target), 7);
    expect(stove.affordableTimes(stock, recipe), 3);

    // 开关关着 → 只看背包（老行为，用于对照）。
    final off = Stock.of(info, warehouseEnabled: false);
    expect(stove.materialCount(off, target), 0);
  });

  test('可合次数：直接材料在仓库 → 1 次（2 个材料 / 每次 2 个）', () {
    final info = infoOf(warehouse: <String, int>{target: 2});
    final stock = Stock.of(info, warehouseEnabled: true);
    final stove = StoveCatalog.fromTable(tables()('Compose'));
    final recipe = stove.byId(3001)!;
    final index = PropExchangeIndex.fromTables(tables());
    expect(stove.affordableTimes(stock, recipe), 1);
    expect(
      recipeTimesWithExchange(recipe, stove, stock, index),
      1,
    );
  });

  test('可合次数：目标没有、源材料只在仓库 → 高换低能补 2 次', () {
    final info = infoOf(warehouse: <String, int>{source: 5});
    final stock = Stock.of(info, warehouseEnabled: true);
    final stove = StoveCatalog.fromTable(tables()('Compose'));
    final recipe = stove.byId(3001)!;
    final index = PropExchangeIndex.fromTables(tables());
    expect(stove.affordableTimes(stock, recipe), 0);
    expect(
      recipeTimesWithExchange(recipe, stove, stock, index),
      2,
      reason: '仓库里的源也算，5 个源换 4 个低阶 → 2 次',
    );
  });

  test('可合次数：两处都没有 → 0（编辑器不列这一行）', () {
    final info = infoOf();
    final stock = Stock.of(info, warehouseEnabled: true);
    final stove = StoveCatalog.fromTable(tables()('Compose'));
    final recipe = stove.byId(3001)!;
    final index = PropExchangeIndex.fromTables(tables());
    expect(recipeTimesWithExchange(recipe, stove, stock, index), 0);
  });

  test('可合次数：背包-仓库开关关着 → 仓库不算', () {
    final info = infoOf(warehouse: <String, int>{target: 2, source: 5});
    final stock = Stock.of(info, warehouseEnabled: false);
    final stove = StoveCatalog.fromTable(tables()('Compose'));
    final recipe = stove.byId(3001)!;
    final index = PropExchangeIndex.fromTables(tables());
    expect(recipeTimesWithExchange(recipe, stove, stock, index), 0);
  });

  test('四态：炼丹炉合成永远「可执行」且无后缀（2026-11-11 取消四态）', () {
    final engine = ExecutabilityEngine(FunctionOpenCatalog());
    final result = engine.evaluate(
      getDailyTaskInfo('stove_compose')!,
      ctxOf(infoOf()),
    );
    expect(result.state, ExecState.executable);
    expect(result.stateWord, '可执行');
    expect(result.suffix, isEmpty);
  });

  test('planExchange 能补齐（炉子与进阶/洗练同一份判定）', () {
    final info = infoOf(warehouse: <String, int>{source: 4});
    final index = PropExchangeIndex.fromTables(tables());
    final plan = planExchange(
      needs: <ItemNeed>[
        (alternatives: <String>[target], count: 2),
      ],
      stock: Stock.of(info, warehouseEnabled: true),
      index: index,
    );
    expect(plan.enough, isTrue);
    expect(plan.actions.single.sId, int.parse(source));
    expect(plan.actions.single.num, 2);
  });
}
