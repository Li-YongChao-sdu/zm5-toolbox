import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/core/logger.dart';
import 'package:zm5/domain/account.dart' show SlotInfo;
import 'package:zm5/domain/bag.dart' show bagItemCount;
import 'package:zm5/domain/equipment.dart';
import 'package:zm5/domain/exchange_index.dart' show PropExchangeIndex;
import 'package:zm5/domain/exchange_plan.dart';
import 'package:zm5/domain/spend_plan.dart' show ItemNeed;
import 'package:zm5/domain/stock.dart' show Stock, StockScope;
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/tasks/equip_ops.dart';
import 'package:zm5/tasks/grow/equip_grow.dart';
import 'package:zm5/tasks/task.dart';

/// 装备（穿戴 / 强化 / 进阶 / 洗练）的纯逻辑与合并后任务的行为测试。
///
/// 口径来源：`domain/equipment.dart`（战力公式 / 配方）、`tasks/equip_ops.dart`
/// （同部位挑最高 / 清石 / 高换低）、`tasks/grow/equip_grow.dart`（2026-11-07 合并后
/// 一条任务管四步；四态在 `rules/power_grow.dart::EquipGrowGateRule`，
/// 由 `equip_grow_gate_test.dart` 守着）。
void main() {
  // ---------------------------------------------------------------- 配置夹具

  /// 战力权重：atk 权重 2，其余 1（测试只关心相对大小）。
  final powerAttribute = <String, Object?>{
    '1': <String, Object?>{
      'hpMax': 1,
      'mpMax': 1,
      'atk': 2,
      'phyDef': 1,
      'hit': 1,
      'dodge': 1,
      'critical': 1,
      'toughness': 1,
      'lucky': 1,
      'guardian': 1,
      'reHP': 1,
      'reMP': 1,
    },
  };

  Map<String, Object?> equipTable() => <String, Object?>{
    'swordA': <String, Object?>{
      'id': 'swordA',
      'name': '青锋剑',
      'type': 'equipment',
      'part': '1',
      'series': 1,
      'refineMax': 3,
      'roleConditions': 0,
      'isAdvance': 1,
    },
    'swordB': <String, Object?>{
      'id': 'swordB',
      'name': '斩月刀',
      'type': 'equipment',
      'part': '1',
      'series': 1,
      'refineMax': 3,
      'roleConditions': 0,
      'isAdvance': 1,
    },
    'swordC': <String, Object?>{
      'id': 'swordC',
      'name': '劣质剑',
      'type': 'equipment',
      'part': '1',
      'series': 1,
      'refineMax': 3,
      'roleConditions': 0,
      'isAdvance': 1,
    },
    'helmA': <String, Object?>{
      'id': 'helmA',
      'name': '护心盔',
      'type': 'equipment',
      'part': '2',
      'series': 2,
      'refineMax': 3,
      'roleConditions': 0,
    },
    'role1': <String, Object?>{
      'id': 'role1',
      'name': '限定一职剑',
      'type': 'equipment',
      'part': '1',
      'series': 1,
      'refineMax': 3,
      'roleConditions': 1,
    },
    'role2': <String, Object?>{
      'id': 'role2',
      'name': '限定二职剑',
      'type': 'equipment',
      'part': '1',
      'series': 1,
      'refineMax': 3,
      'roleConditions': 2,
    },
    '1100001': <String, Object?>{
      'id': '1100001',
      'name': '玄铁铠',
      'type': 'equipment',
      'part': '3',
      'series': 3,
      'refineMax': 0,
      'isAdvance': 1,
    },
    '1100002': <String, Object?>{
      'id': '1100002',
      'name': '流金铠',
      'type': 'equipment',
      'part': '3',
      'series': 3,
      'refineMax': 0,
      'isAdvance': 1,
    },
    'ornA': <String, Object?>{
      'id': 'ornA',
      'name': '青玉坠',
      'type': 'equipment',
      'part': 'ornament',
      'series': 1,
      'refineMax': 3,
      'roleConditions': 0,
    },
  };

  Map<String, Object?> refineTable() => <String, Object?>{
    // series 1，强化 0 → 1 级：灵魂 50 + 赤血石(第 1 阶) 或 万能石 3 个。
    '1001': <String, Object?>{
      'series': 1,
      'refineLev': 1,
      'consume_type': 'coin;item',
      'consume_subType': 'spirit;101005002+101005001',
      'consume_count': '50;3',
    },
    // 1 → 2 级要第 2 阶（橙玉石）。
    '1002': <String, Object?>{
      'series': 1,
      'refineLev': 2,
      'consume_type': 'coin;item',
      'consume_subType': 'spirit;101005003+101005001',
      'consume_count': '80;4',
    },
    // 2 → 3 级要第 3 阶。
    '1003': <String, Object?>{
      'series': 1,
      'refineLev': 3,
      'consume_type': 'coin;item',
      'consume_subType': 'spirit;101005004+101005001',
      'consume_count': '120;5',
    },
  };

  Map<String, Object?> advanceTable() => <String, Object?>{
    '1100001': <String, Object?>{
      'id': '1100001',
      'targetId': 1100002,
      'consume_type': 'item',
      'consume_subType': '101006010',
      'consume_count': '2',
    },
  };

  Map<String, Object?> exchangeTable() => <String, Object?>{
    '101006010': <String, Object?>{'type': 5, 'level': 10},
    '101006011': <String, Object?>{'type': 5, 'level': 11},
    '101006012': <String, Object?>{'type': 5, 'level': 12},
  };

  Map<String, Object?> propTable() => <String, Object?>{
    '101005001': <String, Object?>{
      'id': '101005001',
      'name': '万能强化石',
      'propType': 1005,
      'isSell': 1,
    },
    '101005002': <String, Object?>{
      'id': '101005002',
      'name': '赤血石',
      'propType': 1005,
      'isSell': 1,
    },
    '101005003': <String, Object?>{
      'id': '101005003',
      'name': '橙玉石',
      'propType': 1005,
      'isSell': 1,
    },
    '101005004': <String, Object?>{
      'id': '101005004',
      'name': '紫水晶',
      'propType': 1005,
      'isSell': 1,
    },
    '101022013': <String, Object?>{
      'id': '101022013',
      'name': '别的材料',
      'propType': 1002,
      'isSell': 1,
    },
  };

  Object? Function(String) tables({
    Map<String, Object?>? equip,
    Map<String, Object?>? refine,
    Map<String, Object?>? advance,
    Map<String, Object?>? exchange,
    Map<String, Object?>? prop,
  }) =>
      (name) => switch (name) {
        'Equipment' => equip ?? equipTable(),
        'PowerAttribute' => powerAttribute,
        'EquRefine' => refine ?? refineTable(),
        'EquAdvance' => advance ?? advanceTable(),
        'PropExchange' => exchange ?? exchangeTable(),
        'Prop' => prop ?? propTable(),
        _ => null,
      };

  Map<String, Object?> wornNode(
    String entityId,
    String id, {
    int level = 0,
    int atk = 10,
    int hpMax = 0,
  }) => <String, Object?>{
    'entityId': entityId,
    'id': id,
    'level': level,
    'atk': atk,
    'hpMax': hpMax,
  };

  Map<String, Object?> bagNode(
    String entityId,
    String id, {
    String part = '1',
    int atk = 10,
    int hpMax = 0,
  }) => <String, Object?>{
    'entityId': entityId,
    'id': id,
    'part': part,
    'atk': atk,
    'hpMax': hpMax,
  };

  /// 一份最小整档：p1 穿 [worn]，背包 equip [bagEquip]，item 桶 [items]。
  Map<String, Object?> infoOf({
    String charId = '1200',
    Map<String, Object?> worn = const <String, Object?>{},
    Map<String, Object?> bagEquip = const <String, Object?>{},
    Map<String, Object?> items = const <String, Object?>{},
    Map<String, Object?> warehouseItems = const <String, Object?>{},
    int spirit = 0,
  }) => <String, Object?>{
    'spirit': spirit,
    'p1': <String, Object?>{
      'charId': charId,
      // 注意：默认 worn 是 const {}，回包镜像要往里写 → 必须拷成可变 map。
      'equipments': Map<String, Object?>.of(worn),
    },
    'bag': <String, Object?>{
      'equip': bagEquip,
      'item': items,
      'warehouseItem': warehouseItems,
    },
  };

  DailyContext dailyOf(
    Object? rawInfo, {
    Object? Function(String)? tablesOf,
    int spirit = 0,
    bool spiritKnown = true,
    Map<String, Object?> stepParams = const <String, Object?>{},
  }) => DailyContext(
    slot: SlotInfo(index: 0),
    serverTime: DateTime(2026, 11, 3),
    catalog: FunctionOpenCatalog(),
    questMap: const <int, dynamic>{},
    passedLevels: const <int, int>{},
    monthCardData: null,
    liveness: 0,
    rawInfo: rawInfo,
    tables: tablesOf ?? tables(),
    spirit: spirit,
    spiritKnown: spiritKnown,
    bagCount: (id) => bagItemCount(rawInfo, id),
    stepParams: stepParams,
  );

  // ---------------------------------------------------------------- 战力公式

  test('战力公式：官方 PowerAttribute 第 1 行权重（atk 权重 2）', () {
    final node = <String, Object?>{'hpMax': 100, 'atk': 50};
    expect(
      equipPowerOf(node, powerAttribute),
      200,
      reason: '100×1 + 50×2 = 200',
    );
    expect(equipPowerOf(const <String, Object?>{}, powerAttribute), 0);
    expect(equipPowerOf(node, null), 0, reason: '表缺 → 0，不猜');
  });

  // ---------------------------------------------------------------- 挑最高 / 职业

  test('同部位只挑战力最高的一件，低于当前在穿的不参与', () {
    final info = infoOf(
      worn: <String, Object?>{
        '1': wornNode('w1', 'swordA', atk: 10),
        '2': wornNode('w2', 'helmA', atk: 50, hpMax: 100),
      },
      bagEquip: <String, Object?>{
        'b1': bagNode('eB', 'swordB', atk: 60),
        'b2': bagNode('eC', 'swordC', atk: 30),
        // 头盔候选比在穿的弱 → 不该出现。
        'b3': bagNode('eH', 'helmA', part: '2', atk: 10),
      },
    );
    final picks = betterBagEquipmentsOf(info, tables());
    expect(picks.length, 1, reason: '只有一个部位有更强候选');
    expect(picks.single.candidate.id2, 'swordB');
    expect(picks.single.candidate.entityId, 'eB');
  });

  test('职业过滤：roleConditions 与 charId 第 4 位不符的候选跳过', () {
    // charId 第 4 位 = '2' → 当前职业 2。
    final info = infoOf(
      charId: '1202',
      bagEquip: <String, Object?>{
        'b1': bagNode('eRole1', 'role1', atk: 100),
        'b2': bagNode('eRole2', 'role2', atk: 60),
      },
    );
    final picks = betterBagEquipmentsOf(info, tables());
    expect(picks.single.candidate.entityId, 'eRole2');
  });

  test('槽空 + 背包有装备 → 也算候选（战力算成 0 也要穿）', () {
    // 用户 2026-11-09：穿戴的本意是「没穿就穿上，穿了才比战力」。
    // 原来空槽也要求 `power > 0`，战力算不出来的装备就永远穿不上。
    final info = infoOf(
      bagEquip: <String, Object?>{'b1': bagNode('eB', 'swordB', atk: 0)},
    );
    final picks = betterBagEquipmentsOf(info, tables());
    expect(picks.length, 1);
    expect(picks.single.current, isNull, reason: '该部位还没穿');
    expect(picks.single.candidate.entityId, 'eB');
  });

  // ---------------------------------------------------------------- 强化配方 / 清石

  test('强化配方：key = series+"00"+下一级，灵魂与强化石口径对得上', () {
    final info = infoOf(worn: <String, Object?>{'1': wornNode('w1', 'swordA')});
    final worn = wornEquipmentsOf(info, tables());
    final recipe = refineRecipeOf(tables(), worn.single)!;
    expect(recipe.key, '1001');
    expect(recipe.nextLevel, 1);
    expect(recipe.spiritCost, 50);
    expect(recipe.stoneCount, 3);
    expect(recipe.stoneAlternatives, <String>['101005002', '101005001']);
  });

  test('清理强化石：只卖低于当前最低阶段，万能石 / 锁定 / 高阶都不卖', () {
    final info = infoOf(
      worn: <String, Object?>{'1': wornNode('w1', 'swordA', level: 1)},
      items: <String, Object?>{
        // 第 1 阶（低于最低需求第 2 阶）→ 卖。
        'a': <String, Object?>{'id': '101005002', 'count': 5},
        // 同 id 但锁定 → 不卖。
        'b': <String, Object?>{'id': '101005002', 'count': 1, 'lock': 1},
        // 第 3 阶（高于最低需求）→ 不卖。
        'c': <String, Object?>{'id': '101005004', 'count': 2},
        // 万能石（认不出阶段）→ 永远不卖。
        'd': <String, Object?>{'id': '101005001', 'count': 9},
        // 不是强化石 → 不卖。
        'e': <String, Object?>{'id': '101022013', 'count': 4},
      },
    );
    final cleanup = stoneCleanupOf(info, tables());
    expect(cleanup.minRank, 2);
    expect(cleanup.stones.length, 1);
    expect(cleanup.stones.single.id, '101005002');
    expect(cleanup.stones.single.count, 5);
  });

  test('清理强化石：全部满级 → 没有最低阶段，一件都不卖', () {
    final info = infoOf(
      worn: <String, Object?>{'1': wornNode('w1', 'swordA', level: 3)},
      items: <String, Object?>{
        'a': <String, Object?>{'id': '101005002', 'count': 5},
      },
    );
    final cleanup = stoneCleanupOf(info, tables());
    expect(cleanup.minRank, isNull);
    expect(cleanup.stones, isEmpty);
  });

  test('清理强化石（背包-仓库）：仓库里的低阶石一起算，高阶不卖', () {
    final info = infoOf(
      worn: <String, Object?>{'1': wornNode('w1', 'swordA', level: 1)},
      items: <String, Object?>{
        'a': <String, Object?>{'id': '101005002', 'count': 5},
      },
      warehouseItems: <String, Object?>{
        'b': <String, Object?>{'id': '101005002', 'count': 2},
        'c': <String, Object?>{'id': '101005004', 'count': 9},
      },
    );
    final stock = Stock.of(
      info,
      warehouseEnabled: true,
      propTable: propTable(),
    );
    final cleanup = stoneCleanupOf(
      info,
      tables(),
      stock: stock,
      scope: StockScope.bagAndWarehouse,
    );
    expect(cleanup.minRank, 2);
    expect(cleanup.stones.single.id, '101005002');
    expect(cleanup.stones.single.count, 7, reason: '背包 5 + 仓库 2');
  });

  // ---------------------------------------------------------------- 进阶清材料

  Map<String, Object?> advanceCleanupTables({bool maxed = false}) => <String, Object?>{
    'Equipment': equipTable(),
    'Prop': <String, Object?>{
      ...propTable(),
      '101006010': <String, Object?>{
        'name': '一阶草',
        'propType': 1002,
        'isSell': 1,
      },
      '101006011': <String, Object?>{
        'name': '二阶草',
        'propType': 1002,
        'isSell': 1,
      },
      '101006012': <String, Object?>{
        'name': '三阶草',
        'propType': 1002,
        'isSell': 1,
      },
    },
    'EquAdvance': maxed
        ? <String, Object?>{}
        : <String, Object?>{
            '1100001': <String, Object?>{
              'id': '1100001',
              'targetId': 1100002,
              'consume_type': 'item',
              'consume_subType': '101006012',
              'consume_count': '2',
            },
            // p2 的配方只到第 1 阶：清理只看 p1，不能被 p2 拉到第 1 阶。
            '1100002': <String, Object?>{
              'id': '1100002',
              'targetId': 1100001,
              'consume_type': 'item',
              'consume_subType': '101006010',
              'consume_count': '2',
            },
          },
    'PropExchange': <String, Object?>{
      '101006010': <String, Object?>{'type': 5, 'level': 10},
      '101006011': <String, Object?>{'type': 5, 'level': 11},
      '101006012': <String, Object?>{'type': 5, 'level': 12},
    },
  };

  test('进阶清材料：只卖低于 1p 下一阶最低阶段的材料（背包+仓库）', () {
    final table = advanceCleanupTables();
    final info = infoOf(
      worn: <String, Object?>{'3': wornNode('w1', '1100001')},
      items: <String, Object?>{
        'a': <String, Object?>{'id': '101006010', 'count': 2},
      },
      warehouseItems: <String, Object?>{
        'b': <String, Object?>{'id': '101006011', 'count': 3},
        'c': <String, Object?>{'id': '101006012', 'count': 1},
        'd': <String, Object?>{'id': '101006010', 'count': 4},
      },
    );
    // p2 也在穿一件只差第 1 阶材料的装备：清理只看 p1，不能被它拉低。
    info['p2'] = <String, Object?>{
      'equipments': <String, Object?>{
        '3': wornNode('p2', '1100002'),
      },
    };
    final stock = Stock.of(
      info,
      warehouseEnabled: true,
      propTable: table['Prop'],
    );
    final cleanup = advanceMaterialCleanupOf(
      info,
      (t) => table[t],
      stock,
      scope: StockScope.bagAndWarehouse,
    );
    expect(cleanup.minStage, 3);
    expect(
      cleanup.materials.map((m) => m.id).toList(),
      <String>['101006010', '101006011'],
    );
    expect(cleanup.materials[0].count, 6, reason: '背包 2 + 仓库 4');
    expect(cleanup.materials[1].count, 3, reason: '仓库 3');
  });

  test('进阶清材料：全部满阶 → 判不出最低阶段，一件都不卖', () {
    final table = advanceCleanupTables(maxed: true);
    final info = infoOf(
      worn: <String, Object?>{'3': wornNode('w1', '1100001')},
      items: <String, Object?>{
        'a': <String, Object?>{'id': '101006010', 'count': 2},
      },
    );
    final stock = Stock.of(
      info,
      warehouseEnabled: true,
      propTable: table['Prop'],
    );
    final cleanup = advanceMaterialCleanupOf(
      info,
      (t) => table[t],
      stock,
      scope: StockScope.bagAndWarehouse,
    );
    expect(cleanup.minStage, isNull);
    expect(cleanup.materials, isEmpty);
  });

  // ---------------------------------------------------------------- 高换低

  test('进阶材料不足：同 type 更高阶材料按 level 升序作为兑换源', () {
    final info = infoOf(
      items: <String, Object?>{
        'a': <String, Object?>{'id': '101006011', 'count': 3},
        'b': <String, Object?>{'id': '101006012', 'count': 1},
      },
    );
    final plan = planExchange(
      needs: <ItemNeed>[
        (alternatives: <String>['101006010'], count: 4),
      ],
      stock: Stock.of(info, propTable: propTable()),
      index: PropExchangeIndex.fromTables(tables()),
    );
    expect(plan.enough, isTrue);
    expect(
      plan.actions.map((a) => a.sId).toList(),
      <int>[101006011, 101006012],
    );
    expect(plan.actions.first.num, 3);
  });

  // ---------------------------------------------------------------- 合并后的养成任务

  /// 只勾要做的那几步（其余显式关掉，避免相邻步骤互相干扰）。
  Map<String, Object?> cfgOf({
    bool wear = false,
    bool strengthen = false,
    bool advance = false,
    bool wash = false,
    bool exchangeDown = false,
  }) => <String, Object?>{
    'steps': <String, Object?>{
      'wear': wear,
      'strengthen': strengthen,
      'advance': advance,
      'wash': wash,
    },
    'options': <String, Object?>{'exchangeDown': exchangeDown},
  };

  test('装备养成：槽空时不自动穿（只看在穿装备，用户 2026-11-09）', () async {
    final info = infoOf(
      bagEquip: <String, Object?>{'eB': bagNode('eB', 'swordB', atk: 60)},
    );
    final sent = <String>[];
    final ctx = TaskContext(
      onRequest: (route, body) async {
        sent.add(route);
        final b = body! as Map;
        final eid = '${b['entityId']}';
        final node = ((info['bag']! as Map)['equip']! as Map)[eid]! as Map;
        final worn = (info['p1']! as Map)['equipments']! as Map;
        final old = worn[node['part']];
        applyPutOnEquip(info, b, <String, Object?>{
          'equipEntityId': eid,
          'oldEntityId': old is Map ? old['entityId'] : null,
          'equip': node,
        });
        return <String, Object?>{'code': 200};
      },
      log: Logger()..minLevel = LogLevel.error,
      daily: dailyOf(info),
      tables: tables(),
      params: <String, Object?>{'cfg': cfgOf(strengthen: true)},
      saveInfo: () => info,
      bagCount: (id) => bagItemCount(info, id),
    );
    final res = await runEquipGrow(ctx);
    // 背包里明明有装备，但身上一件没穿 → 不替用户穿，也不发任何包。
    expect(sent, isEmpty);
    expect(res.message, contains('没有在穿装备'));
  });

  test('装备养成：勾了穿戴 → 每个部位穿一件，回包后重读实时存档', () async {
    final info = infoOf(
      worn: <String, Object?>{
        '1': wornNode('w1', 'swordA', atk: 10),
        '2': wornNode('w2', 'helmA', atk: 50, hpMax: 100),
      },
      bagEquip: <String, Object?>{
        'eB': bagNode('eB', 'swordB', atk: 60),
        'eH': bagNode('eH', 'helmA', part: '2', atk: 80, hpMax: 160),
      },
    );
    final sent = <String>[];
    final ctx = TaskContext(
      onRequest: (route, body) async {
        sent.add(route);
        final b = body! as Map;
        final eid = '${b['entityId']}';
        final node = ((info['bag']! as Map)['equip']! as Map)[eid]! as Map;
        final worn = (info['p1']! as Map)['equipments']! as Map;
        final old = worn[node['part']];
        applyPutOnEquip(info, b, <String, Object?>{
          'equipEntityId': eid,
          'oldEntityId': old is Map ? old['entityId'] : null,
          'equip': node,
        });
        return <String, Object?>{'code': 200};
      },
      log: Logger()..minLevel = LogLevel.error,
      daily: dailyOf(info),
      tables: tables(),
      params: <String, Object?>{'cfg': cfgOf(wear: true)},
      saveInfo: () => info,
      bagCount: (id) => bagItemCount(info, id),
    );
    final res = await runEquipGrow(ctx);
    expect(sent.length, 2);
    expect(ctx.failures, isEmpty, reason: ctx.failures.join(' | '));
    expect(res.message, contains('穿戴 2件'));
  });

  test('装备养成：强化到满级就停（穿戴 / 进阶都关着就不发那些包）', () async {
    final info = infoOf(
      worn: <String, Object?>{
        '1': wornNode('w1', 'swordA', level: 0),
      },
      items: <String, Object?>{
        '101005002': <String, Object?>{'id': '101005002', 'count': 3},
        '101005003': <String, Object?>{'id': '101005003', 'count': 4},
        '101005004': <String, Object?>{'id': '101005004', 'count': 5},
      },
      spirit: 999,
    );
    final sent = <String>[];
    final ctx = TaskContext(
      onRequest: (route, body) async {
        sent.add(route);
        if (route == kEquipGrowRefineRoute) {
          final node = ((info['p1']! as Map)['equipments']! as Map)['1']! as Map;
          node['level'] = (node['level']! as int) + 1;
        }
        return <String, Object?>{'code': 200};
      },
      log: Logger()..minLevel = LogLevel.error,
      daily: dailyOf(info, spirit: 999),
      tables: tables(),
      params: <String, Object?>{'cfg': cfgOf(strengthen: true)},
      saveInfo: () => info,
      bagCount: (id) => bagItemCount(info, id),
    );
    final res = await runEquipGrow(ctx);
    expect(sent, <String>[
      kEquipGrowRefineRoute,
      kEquipGrowRefineRoute,
      kEquipGrowRefineRoute,
    ]);
    expect(res.message, contains('强化 3级'));
  });

  test('装备养成：进阶材料够就进，进到没配方为止', () async {
    final info = infoOf(
      worn: <String, Object?>{'1': wornNode('w1', '1100001')},
      items: <String, Object?>{
        '101006010': <String, Object?>{'id': '101006010', 'count': 2},
      },
    );
    final sent = <String>[];
    final ctx = TaskContext(
      onRequest: (route, body) async {
        sent.add(route);
        if (route == kEquipGrowAdvanceRoute) {
          final node = ((info['p1']! as Map)['equipments']! as Map)['1']! as Map;
          node['id'] = '1100002'; // 第二阶段没有进阶配方 → 下一轮自然停
        }
        return <String, Object?>{'code': 200};
      },
      log: Logger()..minLevel = LogLevel.error,
      daily: dailyOf(info),
      tables: tables(),
      params: <String, Object?>{'cfg': cfgOf(advance: true)},
      saveInfo: () => info,
      bagCount: (id) => bagItemCount(info, id),
    );
    final res = await runEquipGrow(ctx);
    expect(sent, <String>[kEquipGrowAdvanceRoute]);
    expect(res.message, contains('进阶 1次'));
  });

  test('装备养成：进阶材料不足且没开高换低 → 一件都不发，日志说清原因', () async {
    final info = infoOf(
      worn: <String, Object?>{'1': wornNode('w1', '1100001')},
      items: <String, Object?>{
        // 缺 101006010，背包只有更高阶的同类材料；没开高换低 → 不许换。
        '101006011': <String, Object?>{'id': '101006011', 'count': 3},
      },
    );
    final sent = <String>[];
    final ctx = TaskContext(
      onRequest: (route, body) async {
        sent.add(route);
        return <String, Object?>{'code': 200};
      },
      log: Logger()..minLevel = LogLevel.error,
      daily: dailyOf(info),
      tables: tables(),
      params: <String, Object?>{'cfg': cfgOf(advance: true)},
      saveInfo: () => info,
      bagCount: (id) => bagItemCount(info, id),
    );
    final res = await runEquipGrow(ctx);
    expect(sent, isEmpty);
    expect(res.message, contains('进阶材料不足'));
  });

  test('装备养成：开了高换低 → 先换材料再进阶（兑换包在进阶包之前）', () async {
    final info = infoOf(
      worn: <String, Object?>{'1': wornNode('w1', '1100001')},
      items: <String, Object?>{
        '101006011': <String, Object?>{'id': '101006011', 'count': 3},
      },
    );
    final sent = <String>[];
    final ctx = TaskContext(
      onRequest: (route, body) async {
        sent.add(route);
        if (route == kEquipGrowExchangeRoute) {
          final b = body! as Map;
          final items = (info['bag']! as Map)['item']! as Map;
          final src = items['${b['sId']}']! as Map;
          src['count'] = (src['count']! as int) - 2;
          items['${b['tId']}'] = <String, Object?>{'id': '${b['tId']}', 'count': 2};
        }
        if (route == kEquipGrowAdvanceRoute) {
          final node = ((info['p1']! as Map)['equipments']! as Map)['1']! as Map;
          node['id'] = '1100002';
        }
        return <String, Object?>{'code': 200};
      },
      log: Logger()..minLevel = LogLevel.error,
      daily: dailyOf(info),
      tables: tables(),
      params: <String, Object?>{'cfg': cfgOf(advance: true, exchangeDown: true)},
      saveInfo: () => info,
      bagCount: (id) => bagItemCount(info, id),
    );
    final res = await runEquipGrow(ctx);
    expect(sent.first, kEquipGrowExchangeRoute);
    expect(sent.last, kEquipGrowAdvanceRoute);
    expect(res.message, contains('换材料'));
    expect(res.message, contains('进阶 1次'));
  });
}

/// 测试里给 `BagEquipCandidate` 补一个只读便捷访问（不新增公共 API）。
extension on BagEquipCandidate {
  String get id2 => '${node['id']}';
}
