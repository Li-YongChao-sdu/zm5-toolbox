import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/domain/ornament_keep.dart';

/// 「保留最高战力装备」的清理计划：每组留 N 件，其余出售。
///
/// 口径（用户 2026-11-10 / 2026-11-11）：
/// * 只看背包 `bag.equip`；锁定不卖；称号不参与；
/// * 按「部位 + series」分组，组内按官方战力降序留前 N 件；
/// * 组间互不影响；N = 0 全清。
void main() {
  final tables = <String, Object?>{
    'Equipment': <String, Object?>{
      'e1': <String, Object?>{'id': 'e1', 'part': 'ornament', 'series': 1},
      'e2': <String, Object?>{'id': 'e2', 'part': 'ornament', 'series': 1},
      'e3': <String, Object?>{'id': 'e3', 'part': 'ornament', 'series': 1},
      'w1': <String, Object?>{'id': 'w1', 'part': 'weapon', 'series': 2},
      'w2': <String, Object?>{'id': 'w2', 'part': 'weapon', 'series': 2},
      't1': <String, Object?>{'id': 't1', 'part': 'title', 'series': 9},
    },
    'PowerAttribute': <String, Object?>{
      '1': <String, Object?>{'atk': 1, 'hpMax': 1},
    },
  };
  Object? tablesOf(String name) => tables[name];

  Map<String, Object?> node(String eid, String id, int atk, {int lock = 0}) =>
      <String, Object?>{
        'entityId': eid,
        'id': id,
        'atk': atk,
        'lock': lock,
      };

  Map<String, Object?> info(List<Map<String, Object?>> nodes) =>
      <String, Object?>{
        'bag': <String, Object?>{
          'equip': <String, Object?>{
            for (final n in nodes) '${n['entityId']}': n,
          },
        },
      };

  final four = <Map<String, Object?>>[
    node('a', 'e1', 10),
    node('b', 'e2', 50),
    node('c', 'e3', 30),
    node('d', 'w1', 100),
    node('e', 'w2', 20),
    node('f', 't1', 999),
  ];

  test('默认每组只留最高战力', () {
    final plan = ornamentCleanupPlan(info(four), tablesOf);
    expect(plan.sellEntityIds, <String>['c', 'a', 'e']);
  });

  test('保留 N 件：神兽森林每组留 N 套（默认 0 = 全清）', () {
    expect(
      ornamentCleanupPlan(info(four), tablesOf, keepPerGroup: 2).sellEntityIds,
      <String>['a'],
      reason: '武器组只有两件 → 全留；饰品组留两件 → 只卖最弱那件',
    );
    expect(
      ornamentCleanupPlan(
        info(four),
        tablesOf,
        keepPerGroup: 0,
      ).sellEntityIds.toList()..sort(),
      <String>['a', 'b', 'c', 'd', 'e'],
      reason: '0 = 背包全清（每组一件不留）',
    );
  });

  test('锁定不卖；称号不参与；onlyPart 只处理指定部位', () {
    final withLock = <Map<String, Object?>>[
      ...four,
      node('g', 'e1', 5, lock: 1),
    ];
    expect(
      ornamentCleanupPlan(info(withLock), tablesOf).sellEntityIds,
      isNot(contains('g')),
    );
    expect(
      ornamentCleanupPlan(info(four), tablesOf, onlyPart: 'ornament')
          .sellEntityIds,
      <String>['c', 'a'],
    );
  });

  test('表缺 → 空计划（不猜、不拦）', () {
    expect(ornamentCleanupPlan(info(four), (_) => null).isEmpty, isTrue);
    expect(ornamentCleanupPlan(null, tablesOf).isEmpty, isTrue);
  });

  test('神兽森林只按部位分组：没有系列（series=0）的装备也参与', () {
    final forestTables = <String, Object?>{
      'Equipment': <String, Object?>{
        'o1': <String, Object?>{'id': 'o1', 'part': 'ornament', 'series': 0},
        'o2': <String, Object?>{'id': 'o2', 'part': 'ornament', 'series': 0},
        'o3': <String, Object?>{'id': 'o3', 'part': 'ornament', 'series': 3},
        'w1': <String, Object?>{'id': 'w1', 'part': 'weapon', 'series': 0},
      },
      'PowerAttribute': <String, Object?>{
        '1': <String, Object?>{'atk': 1, 'hpMax': 1},
      },
    };
    final nodes = <Map<String, Object?>>[
      node('x1', 'o1', 10),
      node('x2', 'o2', 40),
      node('x3', 'o3', 20),
      node('x4', 'w1', 5),
    ];
    expect(
      ornamentCleanupPlan(
        info(nodes),
        (name) => forestTables[name],
        groupBySeries: false,
      ).sellEntityIds.toList()..sort(),
      <String>['x1', 'x3'],
      reason: '饰品三件（series 0/0/3）同组留最高 x2，卖 x1/x3；武器只有一件不卖',
    );
    expect(
      ornamentCleanupPlan(
        info(nodes),
        (name) => forestTables[name],
      ).sellEntityIds,
      isEmpty,
      reason: '默认按种类分组时 series=0 的装备判不出同种 → 不参与清理',
    );
  });
}
