import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/domain/gem.dart';
import 'package:zm5/domain/mechanics/stove_catalog.dart';

/// 宝石领域（2026-11-10）：库存统计要含 2p / 宠物装备 / 仓库；
/// 镶满只填空孔；为合成精确卸下；合成后「保留 N 颗战力之和」不许降。
void main() {
  const hp1 = '101201001'; // 1 级生命石 quality1 value10
  const hp2 = '101201002'; // 2 级生命石 quality2 value20
  const hp3 = '101201003'; // 3 级生命石 quality3 value30
  const atk1 = '101203001'; // 1 级攻击石 quality1 value5 → 战力 60

  Map<String, Object?> propRow(
    int propType,
    String attr,
    String name,
    int quality,
    int value,
  ) => <String, Object?>{
    'propType': propType,
    'nameType': '宝石',
    'name': name,
    'quality': quality,
    'attributeV1': attr,
    'attributeV2': value,
  };

  final prop = <String, Object?>{
    hp1: propRow(1201, 'hpMax', '1级生命石', 1, 10),
    hp2: propRow(1201, 'hpMax', '2级生命石', 2, 20),
    hp3: propRow(1201, 'hpMax', '3级生命石', 3, 30),
    atk1: propRow(1203, 'atk', '1级攻击石', 1, 5),
  };

  final equipment = <String, Object?>{
    '110000001': <String, Object?>{
      'id': '110000001',
      'name': '头盔',
      'part': 'helmet',
      'type': 'equipment',
      'hole': '2;2',
    },
    '110000002': <String, Object?>{
      'id': '110000002',
      'name': '衣服',
      'part': 'armor',
      'type': 'equipment',
      'hole': '2;2',
    },
    '110000003': <String, Object?>{
      'id': '110000003',
      'name': '宠物护甲',
      'part': 'armor',
      'type': 'equipment',
      'hole': '3;3',
    },
  };

  Object? tables(String name) => switch (name) {
    'Prop' => prop,
    'Equipment' => equipment,
    _ => null,
  };

  /// 存档：1p 头盔镶 2 级生命；2p 衣服镶 2 级攻击；宠物护甲镶 3 级生命；
  /// 背包衣服空孔；背包散装 1 级生命 ×5、2 级生命 ×1；仓库散装 1 级攻击 ×2。
  Map<String, Object?> mirror() => <String, Object?>{
    'bag': <String, Object?>{
      'item': <String, Object?>{
        hp1: <String, Object?>{'id': hp1, 'count': 5},
        hp2: <String, Object?>{'id': hp2, 'count': 1},
      },
      'warehouseItem': <String, Object?>{
        atk1: <String, Object?>{'id': atk1, 'count': 2},
      },
      'equip': <String, Object?>{
        'be1': <String, Object?>{
          'entityId': 'be1',
          'id': '110000001',
          'inlay': <String, Object?>{},
        },
      },
    },
    'p1': <String, Object?>{
      'equipments': <String, Object?>{
        'helmet': <String, Object?>{
          'entityId': 'e1',
          'id': '110000001',
          'inlay': <String, Object?>{'0': hp2},
        },
        'pet': <String, Object?>{
          'entityId': 'pet1',
          'id': '170000001',
          'equipments': <String, Object?>{
            'armour': <String, Object?>{
              'entityId': 'pe1',
              'id': '110000003',
              'inlay': <String, Object?>{'0': hp3},
            },
          },
        },
      },
    },
    'p2': <String, Object?>{
      'equipments': <String, Object?>{
        'armor': <String, Object?>{
          'entityId': 'e2',
          'id': '110000002',
          'inlay': <String, Object?>{'0': hp2},
        },
      },
    },
  };

  group('库存统计（gemAlgo 打开 = 全身）', () {
    test('1p/2p/宠物/背包装备的 inlay + 背包/仓库散装都算进来', () {
      final info = mirror();
      final equips = gemEquipmentsOf(info, tables, includeAll: true);
      expect(equips.map((e) => e.entityId).toSet(),
          <String>{'e1', 'e2', 'pe1', 'be1'});

      final inv = gemInventoryOf(
        info: info,
        tables: tables,
        includeAll: true,
        equipments: equips,
      );
      // 已镶嵌 3 条 + 背包 2 条 + 仓库 1 条。
      expect(inv.slots, hasLength(6));
      expect(inv.looseCountOf(hp1), 5);
      expect(inv.looseCountOf(hp2), 1);
      expect(inv.looseCountOf(atk1), 2);
      // 生命前 4 颗：3 级 30 + 2 级 20（1p）+ 2 级 20（2p）+ 2 级 20（背包散装）= 90。
      expect(inv.topPowerSum('hpMax', 4), 90);
    });

    test('关闭宝石算法时只看 1p + 背包散装', () {
      final info = mirror();
      final equips = gemEquipmentsOf(info, tables, includeAll: false);
      expect(equips.map((e) => e.entityId).toSet(), <String>{'e1'});
      final inv = gemInventoryOf(
        info: info,
        tables: tables,
        includeAll: false,
        equipments: equips,
      );
      // 只有 1p 那条已镶嵌 + 背包两条散装。
      expect(inv.slots, hasLength(3));
    });
  });

  group('planInlayAll：只填空孔', () {
    test('品质高的先镶；1p 已有的孔不动；散装用完为止', () {
      final info = mirror();
      final equips = gemEquipmentsOf(info, tables, includeAll: true);
      final inv = gemInventoryOf(
        info: info,
        tables: tables,
        includeAll: true,
        equipments: equips,
      );
      final plan = planInlayAll(inventory: inv, equipments: equips);

      // 2 级生命 1 颗 → 背包衣服空孔；1 级攻击 2 颗 → 1p 头盔 / 2p 衣服。
      // 1 级生命放不下：四件装备都已有生命石（同一件不能镶同类型两颗）。
      expect(plan.count, 3);
      expect(plan.steps.first.gemId, hp2);
      expect(plan.steps.first.entityId, 'be1');
      expect(
        plan.steps.any(
          (s) => s.entityId == 'e1' && s.hole == 0,
        ),
        isFalse,
        reason: '1p 头盔第 0 孔已经有宝石，不许替换',
      );
      expect(
        plan.steps.any(
          (s) => s.entityId == 'e1' && s.hole == 1 && s.gemId == atk1,
        ),
        isTrue,
      );
      expect(
        plan.steps.any(
          (s) => s.entityId == 'e2' && s.hole == 1 && s.gemId == atk1,
        ),
        isTrue,
      );
      expect(plan.steps.any((s) => s.gemId == hp1), isFalse);
    });
  });

  group('planUninlayForGem：精确卸下', () {
    test('只要 1 颗就卸 1 颗（同级低战力优先）', () {
      final info = mirror();
      final equips = gemEquipmentsOf(info, tables, includeAll: true);
      final inv = gemInventoryOf(
        info: info,
        tables: tables,
        includeAll: true,
        equipments: equips,
      );
      final plan = planUninlayForGem(
        gemId: hp2,
        n: 1,
        inventory: inv,
        equipments: equips,
      );
      expect(plan.available, 2);
      expect(plan.steps, hasLength(1));
      // 两条同品质同战力，按 entityId 升序 → 先拆 1p 头盔那条。
      expect(plan.steps.single.entityId, 'e1');
    });

    test('要得比现有少时只拆现有数量，不一键全摘', () {
      final info = mirror();
      final equips = gemEquipmentsOf(info, tables, includeAll: true);
      final inv = gemInventoryOf(
        info: info,
        tables: tables,
        includeAll: true,
        equipments: equips,
      );
      final plan = planUninlayForGem(
        gemId: hp2,
        n: 9,
        inventory: inv,
        equipments: equips,
      );
      expect(plan.steps, hasLength(2));
    });
  });

  group('gemComposePlan：保留 N 颗，合成后战力不降才合', () {
    final compose = <String, Object?>{
      '4001': <String, Object?>{
        'id': 4001,
        'labelType': 4,
        'name': '2级生命石',
        'targetId': hp2,
        'targetType': 'item',
        'composeLevel': 1,
        'dungeonId': kNoLimit,
        'mifangId': kNoLimit,
        'consume_type': 'item',
        'consume_subType': hp1,
        'consume_count': '3',
      },
    };
    final recipes = StoveCatalog.fromTable(compose).ofKind(ComposeKind.gem);

    GemInventory invWith(Map<String, int> loose) {
      final info = <String, Object?>{
        'bag': <String, Object?>{
          'item': <String, Object?>{
            for (final e in loose.entries)
              e.key: <String, Object?>{'id': e.key, 'count': e.value},
          },
        },
      };
      return gemInventoryOf(info: info, tables: tables, includeAll: true);
    }

    test('留 4 颗时只有 3 颗 1 级 → 合了会亏，不推荐', () {
      final step = gemComposePlan(
        inventory: invWith(<String, int>{hp1: 3}),
        recipes: recipes,
        keep: const <String, int>{'hpMax': 4},
        propTable: prop,
      );
      expect(step, isNull);
    });

    test('留 1 颗时 3 颗 1 级 → 合成后更强，推荐', () {
      final step = gemComposePlan(
        inventory: invWith(<String, int>{hp1: 3}),
        recipes: recipes,
        keep: const <String, int>{'hpMax': 1},
        propTable: prop,
      );
      expect(step, isNotNull);
      expect(step!.recipe.id, 4001);
      expect(step.target.quality, 2);
      expect(step.topAfter, greaterThanOrEqualTo(step.topBefore));
    });

    test('已镶嵌的 3 级生命也算进「前 N 颗」——合了会降就不推荐', () {
      final info = <String, Object?>{
        'bag': <String, Object?>{
          'item': <String, Object?>{
            hp1: <String, Object?>{'id': hp1, 'count': 3},
          },
        },
        'p1': <String, Object?>{
          'equipments': <String, Object?>{
            'helmet': <String, Object?>{
              'entityId': 'e1',
              'id': '110000001',
              'inlay': <String, Object?>{'0': hp3},
            },
          },
        },
      };
      final equips = gemEquipmentsOf(info, tables, includeAll: true);
      final inv = gemInventoryOf(
        info: info,
        tables: tables,
        includeAll: true,
        equipments: equips,
      );
      final step = gemComposePlan(
        inventory: inv,
        recipes: recipes,
        keep: const <String, int>{'hpMax': 4},
        propTable: prop,
      );
      expect(step, isNull);
    });
  });
}
