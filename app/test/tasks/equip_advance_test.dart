import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/core/logger.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/domain/bag.dart'
    show kRouteWarehouseToBag, kRouteBagToWarehouse;
import 'package:zm5/domain/spend_plan.dart' show ItemNeed;
import 'package:zm5/domain/stock.dart' show StockScope;
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/tasks/bag_warehouse_helper.dart';
import 'package:zm5/tasks/grow/equip_grow.dart';
import 'package:zm5/tasks/service/gate.dart';
import 'package:zm5/tasks/service/rules/grow.dart';
import 'package:zm5/tasks/task.dart';

/// **装备进阶的「高换低」必须算仓库**（2026-11-08 用户报）。
///
/// 原话：「装备洗练已经应用上了背包-仓库算法，但是装备进阶还没有，我必须手动将
/// 材料放入背包中，装备进阶才提示可执行。」
///
/// 洗练吃的是**直接材料**（`planSpend` 走 `bagAndWarehouse`），所以放仓库照样能洗；
/// 进阶在直接材料不够时要走「高换低」，而 `advanceExchangeSourcesOf` 当时只摊
/// `bag.item` 一个桶 —— 一键入库 / 腾位把背包整个存进仓库之后，源材料在仓库里，
/// 预演就判「换不了」→ 芯片「进阶材料不足」、跑起来一次都不换。
///
/// 这里钉三件事：
/// 1. 源材料只在仓库 → 四态仍然是「N 件可高换低」（不是材料不足）；
/// 2. 真跑：先 `warehouseToBag` 把源取进背包，再 `propExchange`，最后 `advance`；
/// 3. 开关关着（bagWarehouse off）→ 不读仓库，照旧判「材料不足」。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// 目标材料：天魂草（type 1 / level 2）、天玄绫（type 2 / level 2）。
  /// 源：高级版同名材料（type 同、level 3）—— 1:1 高换低。
  const t1 = '101000010';
  const t2 = '101000020';
  const s1 = '101000011';
  const s2 = '101000021';

  final tables = <String, Object?>{
    'Equipment': <String, Object?>{
      '2001': <String, Object?>{
        'id': '2001',
        'name': '神将裳',
        'part': 'armor',
        'type': 'equipment',
        'isAdvance': 1,
        'refineMax': 50,
      },
    },
    'EquAdvance': <String, Object?>{
      '2001': <String, Object?>{
        'id': '2001',
        'name': '神将裳',
        'targetId': '2002',
        'consume_type': 'item',
        'consume_subType': '$t1,$t2',
        'consume_count': '2,2',
      },
    },
    'PropExchange': <String, Object?>{
      t1: <String, Object?>{'type': 1, 'level': 2},
      t2: <String, Object?>{'type': 2, 'level': 2},
      s1: <String, Object?>{'type': 1, 'level': 3},
      s2: <String, Object?>{'type': 2, 'level': 3},
    },
    'Prop': <String, Object?>{
      t1: <String, Object?>{'id': 50500010, 'name': '天魂草'},
      t2: <String, Object?>{'id': 50500020, 'name': '天玄绫'},
      s1: <String, Object?>{'id': 50500011, 'name': '圣魂草'},
      s2: <String, Object?>{'id': 50500021, 'name': '圣玄绫'},
    },
  };

  /// 存档：在穿 `2001`；**目标材料一个都没有**，源材料 [where] 放哪儿由参数定。
  Map<String, Object?> mirror({String where = 'warehouse', int count = 10}) =>
      <String, Object?>{
        'bag': <String, Object?>{
          'item': <String, Object?>{
            if (where == 'bag')
              for (final id in <String>[s1, s2])
                id: <String, Object?>{'id': id, 'count': count},
          },
          'warehouseItem': <String, Object?>{
            if (where == 'warehouse')
              for (final id in <String>[s1, s2])
                id: <String, Object?>{'id': id, 'count': count},
          },
          'itemBagMax': 60,
          'itemWarehouseMax': 300,
        },
        'p1': <String, Object?>{
          'equipments': <String, Object?>{
            'armor': <String, Object?>{
              'entityId': 'e1',
              'id': '2001',
              'level': 0,
            },
          },
        },
      };

  DailyContext ctxOf(
    Map<String, Object?> info, {
    bool warehouse = true,
    Map<String, Object?>? withTables,
  }) {
    final t = withTables ?? tables;
    return DailyContext(
      slot: SlotInfo(
        index: 4,
        slotSettings: SlotSettings(bagWarehouse: warehouse),
      ),
      serverTime: DateTime(2026, 11, 8, 15, 0),
      catalog: FunctionOpenCatalog(),
      questMap: const <int, dynamic>{},
      passedLevels: const <int, int>{},
      monthCardData: null,
      liveness: 0,
      tables: (k) => t[k],
      rawInfo: info,
      bagWarehouseEnabled: warehouse,
      itemName: (id) {
        final row = (t['Prop'] as Map)[id];
        return row is Map ? '${row['name']}' : null;
      },
    );
  }

  final advanceTask = DailyTaskInfo(
    type: 'equip_advance',
    title: '装备进阶',
    description: '',
    group: '操作',
    routes: const <String>['scene.equipHandler.advance'],
    params: const <TaskParam>[],
    executabilityRules: const <String>['equipAdvance'],
    spendScope: StockScope.bagAndWarehouse,
  );

  group('四态', () {
    test('源材料只在仓库 → 仍「可高换低」', () {
      final o = EquipAdvanceRule().gate(ctxOf(mirror()), advanceTask)!;
      expect(o.verdict, Verdict.pass, reason: '仓库里的源材料也算');
      expect(o.suffix, contains('可高换低'));
    });

    test('源材料在背包 → 同样「可高换低」（两条路一致）', () {
      final o = EquipAdvanceRule().gate(
        ctxOf(mirror(where: 'bag')),
        advanceTask,
      )!;
      expect(o.verdict, Verdict.pass);
      expect(o.suffix, contains('可高换低'));
    });

    test('两处都没有 → 不可执行（材料不足）', () {
      final o = EquipAdvanceRule().gate(
        ctxOf(mirror(count: 0)),
        advanceTask,
      )!;
      expect(o.verdict, Verdict.block);
      expect(o.reason, contains('进阶材料不足'));
    });

    test('开关关着 → 不读仓库，判材料不足', () {
      final o = EquipAdvanceRule().gate(
        ctxOf(mirror(), warehouse: false),
        advanceTask,
      )!;
      expect(o.verdict, Verdict.block);
    });
  });

  group('真跑', () {
    /// 假服务端：把 `warehouseToBag` / `propExchange` / `advance` 都按真实语义
    /// 落到 `info` 上（否则镜像不变，后续计划永远"不足"，测不出顺序）。
    Future<({List<String> sent, TaskResult result})> run(
      Map<String, Object?> info, {
      bool warehouse = true,
      bool exchange = true,
    }) async {
      final sent = <String>[];
      final ctx = TaskContext(
        onRequest: (route, body) async {
          sent.add(route);
          final bag = info['bag'] as Map;
          final items = bag['item'] as Map;
          final wh = bag['warehouseItem'] as Map;
          final b = body is Map ? body.cast<String, Object?>() : <String, Object?>{};
          final id = '${b['itemId'] ?? ''}';
          final n = b['count'] is int ? b['count'] as int : 0;
          switch (route) {
            case kRouteWarehouseToBag:
              final e = wh[id] as Map?;
              final have = (e?['count'] as int?) ?? 0;
              final move = n < have ? n : have;
              if (move <= 0) return <String, Object?>{'code': 500};
              final left = have - move;
              if (left <= 0) {
                wh.remove(id);
              } else {
                e!['count'] = left;
              }
              final cur = (items[id] as Map?)?['count'] as int? ?? 0;
              items[id] = <String, Object?>{'id': id, 'count': cur + move};
            case kRouteBagToWarehouse:
              // 本用例不该发生（会把刚取的料又搬回去）。
            case 'scene.itemHandler.propExchange':
              // 1:1：源 −num、目标 +num。
              final sId = '${b['sId'] ?? ''}';
              final tId = '${b['tId'] ?? ''}';
              final num = b['num'] is int ? b['num'] as int : 0;
              final src = items[sId] as Map?;
              final have = (src?['count'] as int?) ?? 0;
              final left = have - num;
              if (left <= 0) {
                items.remove(sId);
              } else {
                src!['count'] = left;
              }
              final cur = (items[tId] as Map?)?['count'] as int? ?? 0;
              items[tId] = <String, Object?>{'id': tId, 'count': cur + num};
            case 'scene.equipHandler.advance':
              // 一次进阶：扣掉配方材料（够扣就行）。
              for (final p in <String>[t1, t2]) {
                final e = items[p] as Map?;
                final have = (e?['count'] as int?) ?? 0;
                if (have < 2) return <String, Object?>{'code': 500};
                final left = have - 2;
                if (left <= 0) {
                  items.remove(p);
                } else {
                  e!['count'] = left;
                }
              }
          }
          return <String, Object?>{'code': 200};
        },
        log: Logger()..minLevel = LogLevel.error,
        tables: (t) => tables[t],
        saveInfo: () => info,
        bagWarehouseEnabled: warehouse,
        spendScope: StockScope.bagAndWarehouse,
        params: <String, Object?>{'exchange': exchange},
      );
      final r = await const EquipAdvanceTask().run(ctx);
      return (sent: sent, result: r);
    }

    test('源在仓库 → 先取源、再兑换、再进阶', () async {
      final r = await run(mirror());
      expect(
        r.sent.first,
        kRouteWarehouseToBag,
        reason: '兑换包只认背包，源必须先取进来',
      );
      final exAt = r.sent.indexOf('scene.itemHandler.propExchange');
      final advAt = r.sent.indexOf('scene.equipHandler.advance');
      expect(exAt, greaterThan(0));
      expect(advAt, greaterThan(exAt));
      expect(r.sent.contains(kRouteBagToWarehouse), isFalse);
      expect(r.result.message, isNot(contains('进阶材料不足')));
    });

    test('源在背包 → 一条搬运都不发（不白跑）', () async {
      final r = await run(mirror(where: 'bag'));
      expect(r.sent.contains(kRouteWarehouseToBag), isFalse);
      expect(r.sent.contains(kRouteBagToWarehouse), isFalse);
      expect(r.sent, contains('scene.itemHandler.propExchange'));
    });

    test('开关关着 → 不搬运，判材料不足', () async {
      final r = await run(mirror(), warehouse: false);
      expect(r.sent.contains(kRouteWarehouseToBag), isFalse);
      expect(r.result.message, contains('进阶材料不足'));
    });

    test('高换低关着 → 一个业务包都不发（四态说"可高换低"也不算白跑）', () async {
      final r = await run(mirror(), exchange: false);
      expect(r.sent, isEmpty, reason: '开关关着时不许偷偷兑换/搬运');
      expect(r.result.message, contains('进阶材料不足'));
    });
  });

  // -------------------------------------------------------------------------
  // 2026-11-08 19:00 真服事故：取出来 282 个材料、只进阶 1 次，
  // 连吃两个「道具数量不足」。三条回归用例钉住整单预演 + 账本不双计。
  // -------------------------------------------------------------------------
  group('整单先算后换（1.85.1 回归）', () {
    const exchangeRoute = 'scene.itemHandler.propExchange';
    const advanceRoute = 'scene.equipHandler.advance';

    /// 三件在穿装备共用同一批高阶材料（每件都要 t1/t2 各 2 个）。
    final batchTables = <String, Object?>{
      ...tables,
      'Equipment': <String, Object?>{
        ...(tables['Equipment'] as Map).cast<String, Object?>(),
        for (final id in <String>['2003', '2004'])
          id: <String, Object?>{
            'id': id,
            'name': '测试装备$id',
            'part': 'armor',
            'type': 'equipment',
            'isAdvance': 1,
            'refineMax': 50,
          },
      },
      'EquAdvance': <String, Object?>{
        ...(tables['EquAdvance'] as Map).cast<String, Object?>(),
        for (final id in <String>['2003', '2004'])
          id: <String, Object?>{
            'id': id,
            'name': '测试装备$id',
            'targetId': '2999',
            'consume_type': 'item',
            'consume_subType': '$t1,$t2',
            'consume_count': '2,2',
          },
      },
    };

    Map<String, Object?> batchMirror(
      List<String> equipIds, {
      int sourceCount = 2,
      String where = 'warehouse',
    }) =>
        <String, Object?>{
          'bag': <String, Object?>{
            'item': <String, Object?>{
              if (where == 'bag')
                for (final id in <String>[s1, s2])
                  id: <String, Object?>{'id': id, 'count': sourceCount},
            },
            'warehouseItem': <String, Object?>{
              if (where == 'warehouse')
                for (final id in <String>[s1, s2])
                  id: <String, Object?>{'id': id, 'count': sourceCount},
            },
            'itemBagMax': 60,
            'itemWarehouseMax': 300,
          },
          'p1': <String, Object?>{
            'equipments': <String, Object?>{
              for (final id in equipIds)
                'part_$id': <String, Object?>{
                  'entityId': 'e_$id',
                  'id': id,
                  'level': 0,
                },
            },
          },
        };

    /// 真服语义的假服务端：兑换包 `num` 大于背包实有数就回「道具数量不足」。
    Future<({
      List<String> routes,
      List<Map<String, Object?>> bodies,
      TaskResult result,
    })> batchRun(
      Map<String, Object?> info, {
      bool failExchange = false,
    }) async {
      final routes = <String>[];
      final bodies = <Map<String, Object?>>[];
      int countOf(Map bucket, String id) =>
          (bucket[id] as Map?)?['count'] as int? ?? 0;
      void setCount(Map bucket, String id, int n) {
        if (n <= 0) {
          bucket.remove(id);
        } else {
          bucket[id] = <String, Object?>{'id': id, 'count': n};
        }
      }

      final ctx = TaskContext(
        onRequest: (route, body) async {
          routes.add(route);
          final b = body is Map
              ? body.cast<String, Object?>()
              : <String, Object?>{};
          bodies.add(b);
          final bag = info['bag'] as Map;
          final items = bag['item'] as Map;
          final wh = bag['warehouseItem'] as Map;
          switch (route) {
            case kRouteWarehouseToBag:
              final id = '${b['itemId'] ?? ''}';
              final n = b['count'] as int? ?? 0;
              final have = countOf(wh, id);
              if (n <= 0 || have < n) {
                return <String, Object?>{'code': 500, 'error': '仓库里没有这么多'};
              }
              setCount(wh, id, have - n);
              setCount(items, id, countOf(items, id) + n);
              break;
            case exchangeRoute:
              if (failExchange) {
                return <String, Object?>{'code': 500, 'error': '道具数量不足'};
              }
              final sId = '${b['sId'] ?? ''}';
              final tId = '${b['tId'] ?? ''}';
              final num = b['num'] as int? ?? 0;
              final have = countOf(items, sId);
              if (have < num) {
                return <String, Object?>{'code': 500, 'error': '道具数量不足'};
              }
              setCount(items, sId, have - num);
              setCount(items, tId, countOf(items, tId) + num);
              break;
            case advanceRoute:
              for (final p in <String>[t1, t2]) {
                final have = countOf(items, p);
                if (have < 2) {
                  return <String, Object?>{'code': 500, 'error': '进阶材料不足'};
                }
                setCount(items, p, have - 2);
              }
              break;
          }
          return <String, Object?>{'code': 200};
        },
        log: Logger()..minLevel = LogLevel.error,
        tables: (k) => batchTables[k],
        saveInfo: () => info,
        bagWarehouseEnabled: true,
        spendScope: StockScope.bagAndWarehouse,
        params: const <String, Object?>{'exchange': true},
      );
      final result = await const EquipAdvanceTask().run(ctx);
      return (routes: routes, bodies: bodies, result: result);
    }

    test('多件共用源材料只够 1 件 → 芯片只说 1 件，真跑只动 1 件', () async {
      final ids = <String>['2001', '2003', '2004'];
      final info = batchMirror(ids, sourceCount: 2); // 每种源只够 1 件
      final gate = EquipAdvanceRule().gate(
        ctxOf(info, withTables: batchTables),
        advanceTask,
      )!;
      expect(gate.verdict, Verdict.pass);
      expect(gate.suffix, contains('1 件可高换低'));
      expect(gate.suffix, isNot(contains('3 件')));

      final r = await batchRun(info);
      expect(r.routes.where((x) => x == exchangeRoute).length, 2,
          reason: '只给 1 件换 2 种目标材料，其余两件一笔都不换');
      expect(r.routes.where((x) => x == advanceRoute).length, 1);
      expect(r.result.message, isNot(contains('道具数量不足')));
      expect(r.result.message, contains('剩余 2 件未动'));
    });

    test('取料成功但兑换被拒 → 整单停，不换下一件，日志不说服务端黑话', () async {
      final info = batchMirror(<String>['2001', '2003'], sourceCount: 10);
      final r = await batchRun(info, failExchange: true);
      expect(r.routes.where((x) => x == exchangeRoute).length, 1,
          reason: '第一笔兑换失败后整单停，不许接着换第二件');
      expect(r.routes.where((x) => x == advanceRoute).length, 0);
      expect(r.result.message, contains('兑换没成功，整单已停'));
      expect(r.result.message, isNot(contains('道具数量不足')));
    });

    test('账本双计回归：取料后背包只算一次（镜像是唯一事实）', () async {
      final info = batchMirror(<String>[], sourceCount: 10);
      final moves = <int>[];
      final ctx = TaskContext(
        onRequest: (route, body) async {
          final b = body is Map
              ? body.cast<String, Object?>()
              : <String, Object?>{};
          if (route == kRouteWarehouseToBag) {
            final id = '${b['itemId'] ?? ''}';
            final n = b['count'] as int? ?? 0;
            moves.add(n);
            final bag = info['bag'] as Map;
            final items = bag['item'] as Map;
            final wh = bag['warehouseItem'] as Map;
            final have = (wh[id] as Map)['count'] as int;
            wh[id] = <String, Object?>{'id': id, 'count': have - n};
            items[id] = <String, Object?>{
              'id': id,
              'count': ((items[id] as Map?)?['count'] as int? ?? 0) + n,
            };
          }
          return <String, Object?>{'code': 200};
        },
        log: Logger()..minLevel = LogLevel.error,
        tables: (k) => batchTables[k],
        saveInfo: () => info,
        bagWarehouseEnabled: true,
        spendScope: StockScope.bagAndWarehouse,
      );

      // 第一次取 2 个 → 回包已落地，背包只能算 2（老实现会算成 4）。
      await ctx.ensureItemNeeds(<ItemNeed>[
        (alternatives: <String>[s1], count: 2),
      ]);
      expect(ctx.stock.count(s1, StockScope.bag).known, 2);
      expect(ctx.ledger.moved[s1], 2, reason: '白名单仍要记得这次取过');

      // 模拟 propExchange 把这 2 个源材料消耗光（真服 19:00:52 那一幕）。
      (info['bag'] as Map)['item'] = <String, Object?>{};
      expect(ctx.stock.count(s1, StockScope.bag).known, 0,
          reason: '账本不许把已经消耗掉的材料继续挂在背包上');

      // 下一件需要 3 个：应实取 3 个，而不是「3 − 幻觉里的 2」= 1 个。
      await ctx.ensureItemNeeds(<ItemNeed>[
        (alternatives: <String>[s1], count: 3),
      ]);
      expect(moves, <int>[2, 3]);
      expect(ctx.stock.count(s1, StockScope.bag).known, 3);
    });
  });
}
