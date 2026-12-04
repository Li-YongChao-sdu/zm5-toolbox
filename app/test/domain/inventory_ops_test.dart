import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/domain/bag.dart' show BagClass, kRouteBagToWarehouse, kRouteSyncBagWarehouse, kRouteWarehouseToBag;
import 'package:zm5/domain/inventory_ops.dart';
import 'package:zm5/domain/run_ledger.dart';
import 'package:zm5/domain/spend_plan.dart';
import 'package:zm5/domain/stock.dart';

/// 造一份最小存档：背包 + 仓库两袋 + 容量。
Map<String, Object?> store({
  List<Map<String, Object?>> bag = const [],
  List<Map<String, Object?>> warehouse = const [],
  int itemWarehouseMax = 100,
  int consumablesWarehouseMax = 100,
}) => <String, Object?>{
  'bag': <String, Object?>{
    'item': bag,
    'warehouseItem': warehouse,
    'itemBagMax': 100,
    'consumablesBagMax': 100,
    'itemWarehouseMax': itemWarehouseMax,
    'consumablesWarehouseMax': consumablesWarehouseMax,
  },
};

Map<String, Object?> entry(String id, int count, {int isConsume = 0}) =>
    <String, Object?>{'id': id, 'count': count, 'isConsume': isConsume};

void main() {
  group('storeAllToWarehouse：一键入库 + 全量存', () {
    test('开关关着 → 一个包都不发', () async {
      final sent = <String>[];
      final out = await storeAllToWarehouse(
        request: (route, body) async {
          sent.add(route);
          return <String, Object?>{'code': 200};
        },
        info: store(bag: [entry('101030001', 1)]),
        classOf: (_) => BagClass.material,
        enabled: false,
      );
      expect(out.stop, StoreStop.disabled);
      expect(sent, isEmpty);
    });

    test('先一键入库，再把背包里的东西逐条存（含消耗品）', () async {
      final sends = <(String, Object?)>[];
      var merged = 0;
      final out = await storeAllToWarehouse(
        request: (route, body) async {
          sends.add((route, body));
          if (route == kRouteSyncBagWarehouse) {
            merged++;
            return <String, Object?>{
              'code': 200,
              'moved': <Object?>[],
            };
          }
          return <String, Object?>{'code': 200};
        },
        info: store(
          bag: [
            entry('101030001', 5),
            entry('101020001', 2),
            entry('102010001', 3, isConsume: 1),
          ],
        ),
        classOf: (_) => BagClass.material,
      );
      expect(merged, 1, reason: '先发一次一键入库（合并同种）');
      final stores = sends.where((s) => s.$1 == kRouteBagToWarehouse).toList();
      expect(stores, hasLength(3), reason: '材料 + 材料 + 消耗品，各存一条');
      expect(stores.map((s) => (s.$2 as Map)['itemId']),
          containsAll(<String>['101030001', '101020001', '102010001']));
      expect((stores.first.$2 as Map)['count'], 5, reason: '存整条，不拆数量');
      expect(out.stop, StoreStop.done);
      expect(out.stored, 3);
    });

    test('白名单里的不存（本次要用的 / 本次取过的）', () async {
      final stored = <String>[];
      await storeAllToWarehouse(
        request: (route, body) async {
          if (route == kRouteBagToWarehouse) {
            stored.add('${(body as Map)['itemId']}');
          }
          return <String, Object?>{'code': 200};
        },
        info: store(
          bag: [entry('101030001', 1), entry('101020001', 1)],
        ),
        classOf: (_) => BagClass.material,
        keep: <String>{'101030001'},
      );
      expect(stored, <String>['101020001']);
    });

    test('仓满（容量到顶）→ 不再发那一条，结论 warehouseFull', () async {
      final stored = <String>[];
      final out = await storeAllToWarehouse(
        request: (route, body) async {
          if (route == kRouteBagToWarehouse) {
            stored.add('${(body as Map)['itemId']}');
          }
          return <String, Object?>{'code': 200};
        },
        info: store(
          bag: [entry('101030001', 1), entry('101020001', 1)],
          warehouse: [entry('101090001', 1)],
          itemWarehouseMax: 1,
        ),
        classOf: (_) => BagClass.material,
      );
      expect(stored, isEmpty, reason: '材料仓库只有 1 格且已占满');
      expect(out.stop, StoreStop.warehouseFull);
    });

    test('仓库里已有同种 → 仍然存（合并），但不占新格', () async {
      final stored = <String>[];
      final out = await storeAllToWarehouse(
        request: (route, body) async {
          if (route == kRouteBagToWarehouse) {
            stored.add('${(body as Map)['itemId']}');
          }
          return <String, Object?>{'code': 200};
        },
        info: store(
          bag: [entry('101030001', 3)],
          warehouse: [entry('101030001', 9)],
          itemWarehouseMax: 1,
        ),
        classOf: (_) => BagClass.material,
      );
      expect(stored, <String>['101030001'], reason: '同种合并，不占新格');
      expect(out.stop, StoreStop.done);
    });

    test('服务端拒绝（非满仓）→ 如实停，不假装成功', () async {
      final out = await storeAllToWarehouse(
        request: (route, body) async =>
            <String, Object?>{'code': 500, 'error': '道具不能存入仓库'},
        info: store(bag: [entry('101030001', 1)]),
        classOf: (_) => BagClass.material,
      );
      expect(out.stop, StoreStop.refused);
      expect(out.reason, contains('不能存入'));
    });

    test('安全阀：超过上限就停，不静默跑到底', () async {
      final out = await storeAllToWarehouse(
        request: (route, body) async =>
            <String, Object?>{'code': 200, 'moved': <Object?>[]},
        info: store(
          bag: [for (var i = 0; i < 5; i++) entry('10103000$i', 1)],
        ),
        classOf: (_) => BagClass.material,
        maxPackets: 2,
      );
      expect(out.stop, StoreStop.budget);
      expect(out.attempted, 2);
      expect(out.reason, contains('安全阀'));
    });
  });

  group('takeNeeds：仓库里的材料自动取到背包', () {
    test('只在仓库 → 发 warehouseToBag 并记账，日志带名字', () async {
      final bodies = <Object?>[];
      final ledger = RunLedger();
      final logs = <String>[];
      final out = await takeNeeds(
        request: (route, body) async {
          expect(route, kRouteWarehouseToBag);
          bodies.add(body);
          return <String, Object?>{'code': 200};
        },
        stock: Stock.of(
          store(warehouse: [entry('101030001', 5)]),
          warehouseEnabled: true,
        ),
        needs: <ItemNeed>[
          (alternatives: <String>['101030001'], count: 3),
        ],
        scope: StockScope.bagAndWarehouse,
        // 日志要能读懂：光一串 101030001 用户看不出是什么（2026-11-08）。
        nameOf: (id) => id == '101030001' ? '燕之翼' : null,
        onMoved: ledger.recordMove,
        log: logs.add,
      );
      expect(out.ok, isTrue);
      expect(bodies.single, <String, Object?>{'itemId': '101030001', 'count': 3});
      expect(ledger.movedIn('101030001'), 3);
      expect(logs.single, '从仓库取 燕之翼（101030001）×3');
    });

    test('名字查不到 → 只打编号（不编名字）', () async {
      final logs = <String>[];
      await takeNeeds(
        request: (route, body) async => <String, Object?>{'code': 200},
        stock: Stock.of(
          store(warehouse: [entry('101030001', 5)]),
          warehouseEnabled: true,
        ),
        needs: <ItemNeed>[
          (alternatives: <String>['101030001'], count: 1),
        ],
        scope: StockScope.bagAndWarehouse,
        nameOf: (_) => null,
        onMoved: (_, _) {},
        log: logs.add,
      );
      expect(logs.single, '从仓库取 101030001×1');
    });

    test('背包 + 仓库都不够 → 不发货，交给「材料不足」', () async {
      var calls = 0;
      final out = await takeNeeds(
        request: (route, body) async {
          calls++;
          return <String, Object?>{'code': 200};
        },
        stock: Stock.of(
          store(warehouse: [entry('101030001', 1)]),
          warehouseEnabled: true,
        ),
        needs: <ItemNeed>[
          (alternatives: <String>['101030001'], count: 3),
        ],
        scope: StockScope.bagAndWarehouse,
        onMoved: (_, _) {},
      );
      expect(out.ok, isFalse);
      expect(out.reason, contains('材料不足'));
      expect(calls, 0);
    });

    test('读不到库存（判不了）→ 不拦，交给服务端', () async {
      final out = await takeNeeds(
        request: (route, body) async => <String, Object?>{'code': 200},
        stock: Stock.of(null, warehouseEnabled: true),
        needs: <ItemNeed>[
          (alternatives: <String>['101030001'], count: 3),
        ],
        scope: StockScope.bagAndWarehouse,
        onMoved: (_, _) {},
      );
      expect(out.ok, isTrue, reason: '判不了不许说成"不足"');
    });
  });

  // 卡牌道具（`isConsume == 2`）**永不入库**：官方仓库可存类型只有
  // `item common` / `item use`（`WarehouseModule.as:144`），客户端根本点不到
  // 「存入仓库」—— 发这条包就是「客户端不会发的包」（2026-11-09 用户报）。
  group('storeAllToWarehouse：卡牌道具不入库', () {
    test('背包里的卡牌道具一条 bagToWarehouse 都不发，其余照存', () async {
      final stored = <String>[];
      final out = await storeAllToWarehouse(
        request: (route, body) async {
          if (route == kRouteBagToWarehouse) {
            stored.add('${(body as Map)['itemId']}');
          }
          return <String, Object?>{'code': 200};
        },
        info: store(
          bag: [
            entry('109901001', 1, isConsume: 2), // 舞剑姬（卡牌道具）
            entry('101030001', 4), // 材料
          ],
        ),
        classOf: (_) => BagClass.material,
      );
      expect(stored, <String>['101030001'], reason: '卡牌道具不该被搬进仓库');
      expect(out.stop, StoreStop.done);
    });

    test('仓库里已有卡牌条目（误存的历史数据）→ 按材料计占用，不崩', () async {
      final out = await storeAllToWarehouse(
        request: (route, body) async => <String, Object?>{'code': 200},
        info: store(
          bag: [entry('101030001', 1)],
          warehouse: [entry('109901001', 1, isConsume: 2)],
          itemWarehouseMax: 2,
        ),
        classOf: (_) => BagClass.material,
      );
      expect(out.stop, StoreStop.done);
      expect(out.stored, 1);
    });
  });

  group('keepSetOf：白名单只有一份', () {    test('本次要用的 + 本次已经取过的都在里面', () {
      final ledger = RunLedger()..recordMove('101030001', 2);
      final keep = keepSetOf(<ItemNeed>[
        (alternatives: <String>['101020001'], count: 1),
      ], ledger);
      expect(keep, containsAll(<String>['101020001', '101030001']));
    });

    test('净存进仓库（负数）的不算"本次取过"', () {
      final ledger = RunLedger()..recordStore('101030001', 2);
      final keep = keepSetOf(const <ItemNeed>[], ledger);
      expect(keep, isEmpty);
    });
  });

  group('movedItemsOf：一键同步回包的 moved', () {
    test('直挂 / data 包装两种形状都认；同 id 合并；坏项跳过', () {
      expect(
        movedItemsOf(<String, Object?>{
          'moved': <Object?>[
            <String, Object?>{'id': '1', 'count': 3},
            <String, Object?>{'id': '1', 'count': 2},
            <String, Object?>{'id': '2', 'count': 1},
          ],
        }),
        <String, int>{'1': 5, '2': 1},
      );
      expect(
        movedItemsOf(<String, Object?>{
          'data': <String, Object?>{
            'moved': <Object?>[
              <String, Object?>{'id': '3', 'count': 4},
            ],
          },
        }),
        <String, int>{'3': 4},
      );
      expect(
        movedItemsOf(<String, Object?>{
          'moved': <Object?>[
            <String, Object?>{'id': '', 'count': 4},
            <String, Object?>{'id': '5', 'count': 0},
            'x',
          ],
        }),
        isEmpty,
      );
      expect(movedItemsOf(null), isEmpty);
      expect(
        movedKindsOf(<String, Object?>{
          'moved': <Object?>[
            <String, Object?>{'id': '1', 'count': 1},
          ],
        }),
        1,
      );
    });
  });
}
