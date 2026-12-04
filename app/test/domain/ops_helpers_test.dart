import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/domain/bag_manage.dart';
import 'package:zm5/domain/consume_recipe.dart';
import 'package:zm5/domain/equipment.dart';
import 'package:zm5/domain/magic_weapon_ops.dart';
import 'package:zm5/domain/stock.dart';
import 'package:zm5/domain/time_energy.dart';

void main() {
  group('消耗配方解析', () {
    test('spirit + 强化石或万能石', () {
      final row = <String, Object?>{
        'consume_type': 'coin;item',
        'consume_subType': 'spirit;101005005+101005001',
        'consume_count': '49;4',
      };
      final groups = consumeGroupsOf(row);
      expect(groups.length, 2);
      expect(spiritCostOf(row), 49);
      final needs = itemNeedsOf(row);
      expect(needs.single.count, 4);
      expect(needs.single.alternatives, <String>['101005005', '101005001']);
    });
  });

  group('装备战力与配方', () {
    const powerTable = <String, Object?>{
      '1': <String, Object?>{
        'hpMax': 1,
        'atk': 12,
        'phyDef': 40,
        'critical': 6,
      },
    };
    test('按 PowerAttribute[1] 加权求和', () {
      final node = <String, Object?>{
        'hpMax': 100,
        'atk': 10,
        'phyDef': 5,
        'critical': 2,
      };
      expect(equipmentPowerOf(node, powerTable), 100 + 120 + 200 + 12);
    });

    test('强化配方 key = series + 00 + (level+1)', () {
      final equipTable = <String, Object?>{
        '110001': <String, Object?>{
          'id': '110001',
          'type': 'equipment',
          'series': 85,
          'refineMax': 2,
          'part': 'helmet',
          'name': '测试头盔',
        },
      };
      final refineTable = <String, Object?>{
        '85001': <String, Object?>{
          'series': 85,
          'refineLev': 1,
          'consume_type': 'coin;item',
          'consume_subType': 'spirit;101005005+101005001',
          'consume_count': '49;4',
        },
      };
      Object? tables(String name) => switch (name) {
            'Equipment' => equipTable,
            'EquRefine' => refineTable,
            _ => null,
          };
      final worn = wornEquipmentsOf(
        <String, Object?>{
          'p1': <String, Object?>{
            'equipments': <String, Object?>{
              'helmet': <String, Object?>{
                'entityId': 'e1',
                'id': '110001',
                'level': 0,
              },
            },
          },
        },
        tables,
      );
      final recipe = refineRecipeOf(tables, worn.single)!;
      expect(recipe.key, '85001');
      expect(recipe.spiritCost, 49);
      expect(recipe.stoneCount, 4);
      expect(recipe.stoneAlternatives.contains('101005005'), isTrue);
    });
  });

  group('背包开格', () {
    test('比较下一格成本，仓库更便宜时选仓库', () {
      final tables = <String, Object?>{
        'Common': <String, Object?>{
          '1': <String, Object?>{'packMaxNum': 500, 'wareHouseMaxNum': 250},
        },
        'OpenPack': <String, Object?>{
          '2049': <String, Object?>{
            'id': 2049,
            'consume_subType': '50508945',
            'consume_count': '5',
          },
          '5026': <String, Object?>{
            'id': 5026,
            'consume_subType': '50508945',
            'consume_count': '3',
          },
        },
      };
      Object? table(String n) => tables[n];
      final plan = bagExpandPlanOf(
        <String, Object?>{
          'bag': <String, Object?>{'itemBagMax': 48, 'itemWarehouseMax': 25},
        },
        table,
        Stock(bagOf: (_) => 10),
      );
      expect(plan.canOpen, isTrue);
      expect(plan.choice!.type, 5);
      expect(plan.choice!.cost, 3);
    });

    test('一边已满：仍能开另一边，不报缺配置', () {
      final tables = <String, Object?>{
        'Common': <String, Object?>{
          '1': <String, Object?>{'packMaxNum': 500, 'wareHouseMaxNum': 250},
        },
        'OpenPack': <String, Object?>{
          '5026': <String, Object?>{
            'id': 5026,
            'consume_subType': '50508945',
            'consume_count': '5',
          },
        },
      };
      Object? table(String n) => tables[n];
      final plan = bagExpandPlanOf(
        <String, Object?>{
          'bag': <String, Object?>{'itemBagMax': 500, 'itemWarehouseMax': 25},
        },
        table,
        Stock(bagOf: (_) => 10),
      );
      expect(plan.canOpen, isTrue);
      expect(plan.choice!.type, 5);
      expect(plan.bag!.full, isTrue);
    });

    test('两边都满', () {
      final tables = <String, Object?>{
        'Common': <String, Object?>{
          '1': <String, Object?>{'packMaxNum': 500, 'wareHouseMaxNum': 250},
        },
        'OpenPack': <String, Object?>{},
      };
      Object? table(String n) => tables[n];
      final plan = bagExpandPlanOf(
        <String, Object?>{
          'bag': <String, Object?>{'itemBagMax': 500, 'itemWarehouseMax': 250},
        },
        table,
        Stock(bagOf: (_) => 10),
      );
      expect(plan.canOpen, isFalse);
      expect(plan.reason, '两边都开满了');
    });

    test('仙织革不够最便宜的一格', () {
      final tables = <String, Object?>{
        'Common': <String, Object?>{
          '1': <String, Object?>{'packMaxNum': 500, 'wareHouseMaxNum': 250},
        },
        'OpenPack': <String, Object?>{
          '2049': <String, Object?>{
            'id': 2049,
            'consume_subType': '50508945',
            'consume_count': '5',
          },
          '5026': <String, Object?>{
            'id': 5026,
            'consume_subType': '50508945',
            'consume_count': '5',
          },
        },
      };
      Object? table(String n) => tables[n];
      final plan = bagExpandPlanOf(
        <String, Object?>{
          'bag': <String, Object?>{'itemBagMax': 48, 'itemWarehouseMax': 25},
        },
        table,
        Stock(bagOf: (_) => 3),
      );
      expect(plan.canOpen, isFalse);
      expect(plan.reason, contains('材料不足'));
      expect(plan.isShort, isTrue);
    });
  });

  group('法宝候选', () {
    test('每个 series 只取最低阶，未拥有且材料配方存在', () {
      final magicTable = <String, Object?>{
        '130080001': <String, Object?>{
          'id': '65040001',
          'name': '清境拂尘',
          'series': 8,
          'order': 1,
          'dungeonId': 33,
          'showItemId': -1,
          'isAdvance': 1,
        },
        '130080002': <String, Object?>{
          'id': '65040002',
          'name': '二阶清境拂尘',
          'series': 8,
          'order': 2,
          'dungeonId': 33,
          'showItemId': -1,
          'isAdvance': 1,
        },
      };
      final levelTable = <String, Object?>{
        '130080001_0': <String, Object?>{
          'consume_type': 'item',
          'consume_subType': '101301014',
          'consume_count': '22',
        },
      };
      final cands = magicWeaponComposeCandidates(
        magicTable,
        levelTable,
        <String, Object?>{
          'p1': <String, Object?>{'equipments': <String, Object?>{}},
          'bag': <String, Object?>{'magicWeapon': <String, Object?>{}},
        },
        <int, int>{33: 1},
        (_) => 0,
      );
      expect(cands.length, 1);
      expect(cands.single.configKey, '130080001');
      expect(cands.single.act, MagicWeaponAct.compose);
      expect(cands.single.needs.single.count, 22);
    });
  });

  group('时光能量', () {
    test('可见性 + 目标 + 周已用 + 守卫', () {
      final row = TimeEnergyRow(
        id: 1,
        name: '镇妖塔次数',
        type: 2,
        cost: 2,
        weeklyMax: 3,
        row: <String, Object?>{
          'id': 1,
          'type': 2,
          'consume_count': 2,
          'weekChangeNum': 3,
          'showLevel': 0,
          'showDungeonId': -1,
        },
      );
      expect(timeEnergyVisible(row, const <int, int>{}, 0), isTrue);
      final target = timeEnergyTargetOf(
        row,
        <String, Object?>{
          'demonTower': <String, Object?>{'count': 2},
        },
        (n) => n == 'Common'
            ? <String, Object?>{
                '1': <String, Object?>{'demonTowerChallengeNumMax': 5},
              }
            : null,
      );
      expect(target.needed, isTrue);
      expect(target.label, '剩余 2/5 次');
      expect(
        timeEnergyWeeklyUsed(
          <String, Object?>{
            'everyWeekSetting': <String, Object?>{
              'timeEnergy': <String, Object?>{'1': 1},
            },
          },
          1,
        ),
        1,
      );
      expect(
        timeEnergyBlockReason(
          online: true,
          energy: 3,
          cost: 2,
          weeklyUsed: 1,
          weeklyMax: 3,
          needed: true,
        ),
        isNull,
      );
    });
  });
}
