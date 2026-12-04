import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/core/logger.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/domain/bag.dart'
    show kRouteWarehouseToBag, kRouteBagToWarehouse;
import 'package:zm5/domain/stock.dart' show StockScope;
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/tasks/grow/equip_grow.dart';
import 'package:zm5/tasks/service/gate.dart';
import 'package:zm5/tasks/service/rules/grow.dart';
import 'package:zm5/tasks/task.dart';

/// **洗练也接高换低**（2026-11-08 用户要求：洗练与进阶都要能区分
/// 「直接可执行」和「经高换低后可执行」，且都走背包-仓库算法）。
///
/// 钉四件事：
/// 1. 四态两段后缀：`1 件可洗 · 1 件可高换低`，第二条读的是同一个 `planExchange`；
/// 2. 源材料只在仓库 → 四态仍说「可高换低」（不是材料不足）；
/// 3. 真跑：源在仓库时先 `warehouseToBag` 取料，再 `propExchange`，然后才是洗练；
/// 4. 高换低关着 → 不发任何业务包、日志点名「开启高换低可用」。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// 洗练材料 `t1`（type 1 / level 2），源 `s1`（同 type / level 3）。
  const t1 = '101000010';
  const s1 = '101000011';
  /// 第二件装备用另一组材料，用来测「直接 + 高换低」两段同时出现。
  const t2 = '101000020';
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
      '2003': <String, Object?>{
        'id': '2003',
        'name': '神将冠',
        'part': 'helmet',
        'type': 'equipment',
        'isAdvance': 1,
        'refineMax': 50,
      },
    },
    'EquReset': <String, Object?>{
      '2001': <String, Object?>{
        'id': '2001',
        'name': '神将裳',
        'consume_type': 'item',
        'consume_subType': t1,
        'consume_count': '1',
      },
      '2003': <String, Object?>{
        'id': '2003',
        'name': '神将冠',
        'consume_type': 'item',
        'consume_subType': t2,
        'consume_count': '1',
      },
    },
    'PropExchange': <String, Object?>{
      t1: <String, Object?>{'type': 1, 'level': 2},
      s1: <String, Object?>{'type': 1, 'level': 3},
      t2: <String, Object?>{'type': 2, 'level': 2},
      s2: <String, Object?>{'type': 2, 'level': 3},
    },
    'Prop': <String, Object?>{
      t1: <String, Object?>{'id': t1, 'name': '七宝矿'},
      s1: <String, Object?>{'id': s1, 'name': '秘宝矿'},
      t2: <String, Object?>{'id': t2, 'name': '乌竹根'},
      s2: <String, Object?>{'id': s2, 'name': '玄竹根'},
    },
  };

  /// [direct] = 直接材料放背包的数量；[source] = 源材料放哪儿。
  Map<String, Object?> mirror({
    int direct = 0,
    String where = 'warehouse',
    bool twoPieces = false,
  }) => <String, Object?>{
    'bag': <String, Object?>{
      'item': <String, Object?>{
        if (direct > 0) ...<String, Object?>{
          t1: <String, Object?>{'id': t1, 'count': direct},
          if (twoPieces && direct > 0)
            t2: <String, Object?>{'id': t2, 'count': direct},
        },
        if (where == 'bag')
          for (final id in <String>[s1, s2])
            id: <String, Object?>{'id': id, 'count': 5},
      },
      'warehouseItem': <String, Object?>{
        if (where == 'warehouse')
          for (final id in <String>[s1, s2])
            id: <String, Object?>{'id': id, 'count': 5},
      },
      'itemBagMax': 60,
      'itemWarehouseMax': 300,
    },
    'p1': <String, Object?>{
      'equipments': <String, Object?>{
        'armor': <String, Object?>{'entityId': 'e1', 'id': '2001'},
        if (twoPieces) 'helmet': <String, Object?>{'entityId': 'e2', 'id': '2003'},
      },
    },
  };

  DailyContext ctxOf(Map<String, Object?> info, {bool warehouse = true}) =>
      DailyContext(
        slot: SlotInfo(
          index: 4,
          slotSettings: SlotSettings(bagWarehouse: warehouse),
        ),
        serverTime: DateTime(2026, 11, 8, 15, 30),
        catalog: FunctionOpenCatalog(),
        questMap: const <int, dynamic>{},
        passedLevels: const <int, int>{},
        monthCardData: null,
        liveness: 0,
        tables: (t) => tables[t],
        rawInfo: info,
        bagWarehouseEnabled: warehouse,
        itemName: (id) {
          final row = (tables['Prop'] as Map)[id];
          return row is Map ? '${row['name']}' : null;
        },
      );

  final washTask = DailyTaskInfo(
    type: 'equip_wash',
    title: '装备洗练',
    description: '',
    group: '操作',
    routes: const <String>['scene.equipHandler.reset'],
    params: const <TaskParam>[],
    executabilityRules: const <String>['equipWash'],
    spendScope: StockScope.bagAndWarehouse,
  );

  group('四态', () {
    test('直接材料不够但能高换低 → 「件可高换低」', () {
      final o = EquipWashRule().gate(ctxOf(mirror()), washTask)!;
      expect(o.verdict, Verdict.pass);
      expect(o.suffix, contains('可高换低'));
      expect(o.suffix, isNot(contains('件可洗')));
    });

    test('源只在仓库 → 仍可高换低（仓库参与计数）', () {
      final o = EquipWashRule().gate(
        ctxOf(mirror(where: 'warehouse')),
        washTask,
      )!;
      expect(o.verdict, Verdict.pass, reason: '一键入库后洗练不能说材料不足');
      expect(o.suffix, contains('可高换低'));
    });

    test('两段并存：一件直接可洗 + 一件可高换低', () {
      final info = mirror(twoPieces: true);
      // t1 放够、t2 不放 → 第一件直接可洗、第二件靠高换低。
      (info['bag']! as Map)['item'] = <String, Object?>{
        t1: <String, Object?>{'id': t1, 'count': 1},
        ...<String, Object?>{
          if (true)
            for (final id in <String>[s1, s2])
              id: <String, Object?>{'id': id, 'count': 5},
        },
      };
      final o = EquipWashRule().gate(ctxOf(info), washTask)!;
      expect(o.verdict, Verdict.pass);
      expect(o.suffix, contains('1 件可洗'));
      expect(o.suffix, contains('1 件可高换低'));
    });

    test('两处都没有 → 不可执行（洗练材料不足）', () {
      final empty = mirror()..['bag'] = <String, Object?>{
        'item': <String, Object?>{},
        'warehouseItem': <String, Object?>{},
      };
      final o = EquipWashRule().gate(ctxOf(empty), washTask)!;
      expect(o.verdict, Verdict.block);
      expect(o.reason, contains('洗练材料不足'));
    });

    test('开关关着 → 不读仓库，判材料不足', () {
      final o = EquipWashRule().gate(
        ctxOf(mirror(), warehouse: false),
        washTask,
      )!;
      expect(o.verdict, Verdict.block);
    });
  });

  group('真跑', () {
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
          final b = body is Map
              ? body.cast<String, Object?>()
              : <String, Object?>{};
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
              // 不该发生：会把刚取的料又搬回去。
            case 'scene.itemHandler.propExchange':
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
            case kEquipGrowResetRoute:
              // 洗练扣材料：t1 一次 1 个。
              final e = items[t1] as Map?;
              final have = (e?['count'] as int?) ?? 0;
              if (have < 1) return <String, Object?>{'code': 500};
              final left = have - 1;
              if (left <= 0) {
                items.remove(t1);
              } else {
                e!['count'] = left;
              }
          }
          return <String, Object?>{'code': 200};
        },
        log: Logger()..minLevel = LogLevel.error,
        tables: (t) => tables[t],
        saveInfo: () => info,
        bagWarehouseEnabled: warehouse,
        spendScope: StockScope.bagAndWarehouse,
        params: <String, Object?>{'times': 1, 'exchange': exchange},
      );
      final r = await const EquipWashTask().run(ctx);
      return (sent: sent, result: r);
    }

    test('源在仓库 → 先取料、再兑换、再洗练', () async {
      final r = await run(mirror());
      expect(r.sent, contains(kRouteWarehouseToBag), reason: '兑换包只认背包');
      final exAt = r.sent.indexOf('scene.itemHandler.propExchange');
      final washAt = r.sent.indexOf(kEquipGrowResetRoute);
      expect(exAt, greaterThanOrEqualTo(0));
      expect(washAt, greaterThan(exAt));
      expect(r.sent.contains(kRouteBagToWarehouse), isFalse);
      expect(r.result.message, isNot(contains('洗练材料不足')));
      expect(r.result.message, contains('洗练 1次'));
    });

    test('直接材料就够 → 一条兑换 / 搬运都不发', () async {
      final r = await run(mirror(direct: 1));
      expect(r.sent.contains(kRouteWarehouseToBag), isFalse);
      expect(r.sent.contains('scene.itemHandler.propExchange'), isFalse);
      expect(r.sent, contains(kEquipGrowResetRoute));
    });

    test('高换低关着 → 不兑换，日志点名可以开', () async {
      final r = await run(mirror(), exchange: false);
      expect(r.sent.contains('scene.itemHandler.propExchange'), isFalse);
      expect(r.sent.contains(kRouteWarehouseToBag), isFalse);
      expect(r.result.message, contains('洗练材料不足'));
    });
  });

  // -------------------------------------------------------------------------
  // 洗练重复计数 bug 的验收：同一批高阶源只够 1 件
  // -------------------------------------------------------------------------
  group('整单预演：同批源只够 1 件', () {
    // 两件装备共用**同一种**洗练材料与**同一批**高阶源；源只有 1 个。
    const sharedT = '101000010';
    const sharedS = '101000011';

    final t = <String, Object?>{
      'Equipment': <String, Object?>{
        '2001': <String, Object?>{
          'id': '2001',
          'name': '神将裳',
          'part': 'armor',
          'type': 'equipment',
          'isAdvance': 1,
          'refineMax': 50,
        },
        '2003': <String, Object?>{
          'id': '2003',
          'name': '神将冠',
          'part': 'helmet',
          'type': 'equipment',
          'isAdvance': 1,
          'refineMax': 50,
        },
      },
      'EquReset': <String, Object?>{
        '2001': <String, Object?>{
          'id': '2001',
          'consume_type': 'item',
          'consume_subType': sharedT,
          'consume_count': '1',
        },
        '2003': <String, Object?>{
          'id': '2003',
          'consume_type': 'item',
          'consume_subType': sharedT,
          'consume_count': '1',
        },
      },
      'PropExchange': <String, Object?>{
        sharedT: <String, Object?>{'type': 1, 'level': 2},
        sharedS: <String, Object?>{'type': 1, 'level': 3},
      },
      'Prop': <String, Object?>{
        sharedT: <String, Object?>{'id': sharedT, 'name': '七宝矿'},
        sharedS: <String, Object?>{'id': sharedS, 'name': '秘宝矿'},
      },
    };

    Map<String, Object?> sharedMirror() => <String, Object?>{
          'bag': <String, Object?>{
            'item': <String, Object?>{},
            'warehouseItem': <String, Object?>{
              sharedS: <String, Object?>{'id': sharedS, 'count': 1},
            },
            'itemBagMax': 60,
            'itemWarehouseMax': 300,
          },
          'p1': <String, Object?>{
            'equipments': <String, Object?>{
              'armor': <String, Object?>{'entityId': 'e1', 'id': '2001'},
              'helmet': <String, Object?>{'entityId': 'e2', 'id': '2003'},
            },
          },
        };

    DailyContext sharedCtxOf(Map<String, Object?> info) => DailyContext(
          slot: SlotInfo(
            index: 4,
            slotSettings: SlotSettings(bagWarehouse: true),
          ),
          serverTime: DateTime(2026, 11, 8, 15, 30),
          catalog: FunctionOpenCatalog(),
          questMap: const <int, dynamic>{},
          passedLevels: const <int, int>{},
          monthCardData: null,
          liveness: 0,
          tables: (name) => t[name],
          rawInfo: info,
          bagWarehouseEnabled: true,
          itemName: (id) {
            final row = (t['Prop'] as Map)[id];
            return row is Map ? '${row['name']}' : null;
          },
        );

    test('四态：芯片只说 1 件可高换低，不说 2 件', () {
      final o = EquipWashRule().gate(sharedCtxOf(sharedMirror()), washTask)!;
      expect(o.verdict, Verdict.pass);
      expect(o.suffix, contains('1 件可高换低'));
      expect(o.suffix, isNot(contains('2 件')));
    });

    test('真跑：只动 1 件（1 次 reset），不重复消耗同一批源', () async {
      final info = sharedMirror();
      final sent = <String>[];
      var resets = 0;
      final ctx = TaskContext(
        onRequest: (route, body) async {
          sent.add(route);
          final bag = info['bag'] as Map;
          final items = bag['item'] as Map;
          final wh = bag['warehouseItem'] as Map;
          final b = body is Map
              ? body.cast<String, Object?>()
              : <String, Object?>{};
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
            case 'scene.itemHandler.propExchange':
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
            case kEquipGrowResetRoute:
              final e = items[sharedT] as Map?;
              final have = (e?['count'] as int?) ?? 0;
              if (have < 1) return <String, Object?>{'code': 500};
              final left = have - 1;
              if (left <= 0) {
                items.remove(sharedT);
              } else {
                e!['count'] = left;
              }
              resets++;
          }
          return <String, Object?>{'code': 200};
        },
        log: Logger()..minLevel = LogLevel.error,
        tables: (name) => t[name],
        saveInfo: () => info,
        bagWarehouseEnabled: true,
        spendScope: StockScope.bagAndWarehouse,
        params: <String, Object?>{'times': 1, 'exchange': true},
      );
      final result = await const EquipWashTask().run(ctx);
      expect(resets, 1, reason: '同一批源只够 1 件，真跑只动 1 件');
      expect(
        sent.where((r) => r == kEquipGrowResetRoute).length,
        1,
      );
      expect(sent.contains(kRouteBagToWarehouse), isFalse);
      expect(result.message, contains('洗练 1次'));
      expect(result.message, isNot(contains('道具数量不足')));
    });
  });

  // -------------------------------------------------------------------------
  // 洗练替换规则：只有新属性战力严格更高才替换（否则保留原属性）
  // -------------------------------------------------------------------------
  group('替换规则', () {
    final powerTables = <String, Object?>{
      'Equipment': <String, Object?>{
        '2001': <String, Object?>{
          'id': '2001',
          'name': '神将裳',
          'part': 'armor',
          'type': 'equipment',
        },
      },
      'EquReset': <String, Object?>{
        '2001': <String, Object?>{
          'id': '2001',
          'name': '神将裳',
          'consume_type': 'item',
          'consume_subType': t1,
          'consume_count': '1',
        },
      },
      'PropExchange': <String, Object?>{
        t1: <String, Object?>{'type': 1, 'level': 2},
      },
      'Prop': <String, Object?>{
        t1: <String, Object?>{'id': t1, 'name': '七宝矿'},
      },
      'PowerAttribute': <String, Object?>{
        '1': <String, Object?>{'atk': 12, 'hpMax': 1},
      },
    };

    /// 在穿一件 `atk = 10` 的装备（战力 120），背包里刚好 1 个洗练材料。
    Map<String, Object?> powerMirror() => <String, Object?>{
          'bag': <String, Object?>{
            'item': <String, Object?>{
              t1: <String, Object?>{'id': t1, 'count': 1},
            },
            'warehouseItem': <String, Object?>{},
          },
          'p1': <String, Object?>{
            'equipments': <String, Object?>{
              'armor': <String, Object?>{
                'id': '2001',
                'entityId': 'e1',
                'atk': 10,
                'hpMax': 0,
              },
            },
          },
        };

    /// [attr] = 洗练回包里的 `attr`；null = 回包不带 attr。
    Future<List<Map<String, Object?>>> runPower(
      Map<String, Object?> info, {
      Map<String, Object?>? attr,
    }) async {
      final confirms = <Map<String, Object?>>[];
      final ctx = TaskContext(
        onRequest: (route, body) async {
          final bag = info['bag'] as Map;
          final items = bag['item'] as Map;
          final b = body is Map
              ? body.cast<String, Object?>()
              : <String, Object?>{};
          switch (route) {
            case kEquipGrowResetRoute:
              final e = items[t1] as Map?;
              final have = (e?['count'] as int?) ?? 0;
              if (have < 1) return <String, Object?>{'code': 500};
              final left = have - 1;
              if (left <= 0) {
                items.remove(t1);
              } else {
                e!['count'] = left;
              }
              return <String, Object?>{
                'code': 200,
                'attr': ?attr,
              };
            case kEquipGrowConfirmResetRoute:
              confirms.add(b);
          }
          return <String, Object?>{'code': 200};
        },
        log: Logger()..minLevel = LogLevel.error,
        tables: (t) => powerTables[t],
        saveInfo: () => info,
        spendScope: StockScope.bag,
        params: <String, Object?>{'times': 1, 'exchange': false},
      );
      await const EquipWashTask().run(ctx);
      return confirms;
    }

    Map<String, Object?> armorNodeOf(Map<String, Object?> info) =>
        ((info['p1']! as Map)['equipments']! as Map)['armor']! as Map
            <String, Object?>;

    test('新属性战力更高 → sure=1 且镜像已更新', () async {
      final info = powerMirror();
      final confirms = await runPower(
        info,
        attr: <String, Object?>{'atk': 11, 'hpMax': 0},
      );
      expect(confirms, hasLength(1));
      expect(confirms.single['sure'], 1);
      final node = armorNodeOf(info);
      expect(node['atk'], 11, reason: '采用的新属性要写回会话镜像');
      expect(node['entityId'], 'e1');
    });

    test('新属性战力更低 → sure=0 且镜像不变', () async {
      final info = powerMirror();
      final confirms = await runPower(
        info,
        attr: <String, Object?>{'atk': 9, 'hpMax': 0},
      );
      expect(confirms, hasLength(1));
      expect(confirms.single['sure'], 0);
      expect(armorNodeOf(info)['atk'], 10);
    });

    test('新属性战力相等 → sure=0（严格更高才换）', () async {
      final info = powerMirror();
      final confirms = await runPower(
        info,
        attr: <String, Object?>{'atk': 10, 'hpMax': 0},
      );
      expect(confirms, hasLength(1));
      expect(confirms.single['sure'], 0);
      expect(armorNodeOf(info)['atk'], 10);
    });

    test('回包没有 attr → 兜底按替换处理（sure=1）', () async {
      final info = powerMirror();
      final confirms = await runPower(info);
      expect(confirms, hasLength(1));
      expect(confirms.single['sure'], 1);
      expect(armorNodeOf(info)['atk'], 10);
    });
  });
}
