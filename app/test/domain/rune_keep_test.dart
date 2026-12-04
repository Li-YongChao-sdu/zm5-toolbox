import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/domain/rune_keep.dart';

/// 镇妖塔「出售弱符魂」（用户 2026-11-18 口径）：
/// * 类别按 `Rune.part`（0 / 1 / 2），**不比品质**只比战力；
/// * 基准 = **法宝背包**（`bag.magicWeapon`）里已镶嵌的同类最高战力，不看在穿；
/// * 只卖比基准更弱的；锁定的、已镶嵌的不动；
/// * 某一类背包法宝一根都没镶嵌 → 这一类背包符魂全留着；
/// * 可传承符魂默认保留（同 part 存在 `inheritlevel+1` 且 `inheritTiket>0`）。
void main() {
  Map<String, Object?> rune(
    String entityId,
    int part,
    int hit, {
    String id = '',
  }) =>
      <String, Object?>{
        'type': 'rune',
        'entityId': entityId,
        'id': id.isEmpty ? 'rune_$entityId' : id,
        'part': part,
        'hit': hit,
      };

  test('基准只看背包法宝：在穿的再强也不算，更弱的卖', () {
    final info = <String, Object?>{
      'p1': <String, Object?>{
        'equipments': <String, Object?>{
          'amulet': <String, Object?>{
            'entityId': 'worn1',
            'inlay': <String, Object?>{
              '0': rune('worn0', 0, 500),
              '1': rune('worn1', 1, 500),
            },
          },
        },
      },
      'bag': <String, Object?>{
        'magicWeapon': <String, Object?>{
          'w3': <String, Object?>{
            'entityId': 'w3',
            'inlay': <String, Object?>{'0': rune('bagWorn0', 0, 100)},
          },
        },
        'rune': <String, Object?>{
          'weak0': rune('weak0', 0, 40),
          'wornOnly': rune('wornOnly', 0, 90),
          'strong0': rune('strong0', 0, 100),
          'locked0': <String, Object?>{
            ...rune('locked0', 0, 1),
            'lock': 1,
          },
          // 类别 1 只有身上镶嵌 → 背包法宝没基准，这类全留着。
          'only1': rune('only1', 1, 10),
        },
      },
    };

    final plan = runeCleanupPlan(info, null);
    expect(plan.sellEntityIds.toSet(), <String>{'weak0', 'wornOnly'});
  });

  test('背包法宝上的镶嵌也算基准；读不到存档 → 什么都不卖', () {
    final info = <String, Object?>{
      'bag': <String, Object?>{
        'magicWeapon': <String, Object?>{
          'w3': <String, Object?>{
            'entityId': 'w3',
            'inlay': <String, Object?>{'0': rune('bagWorn0', 0, 30)},
          },
        },
        'rune': <String, Object?>{'bagWeak': rune('bagWeak', 0, 10)},
      },
    };
    expect(runeCleanupPlan(info, null).sellEntityIds, <String>['bagWeak']);
    expect(runeCleanupPlan(null, null).isEmpty, isTrue);
    expect(runeCleanupPlan(const <String, Object?>{}, null).isEmpty, isTrue);
  });

  test('可传承符魂默认保留：亡灵符（16）可传给少阴符（17）', () {
    Object? tables(String name) => switch (name) {
      'Rune' => <String, Object?>{
        // 源：亡灵符（inheritlevel=16、没有传承门票）
        'src': <String, Object?>{'part': 0, 'inheritlevel': 16, 'inheritTiket': -1},
        // 目标：少阴符（17、门票 2000）
        'dst': <String, Object?>{'part': 0, 'inheritlevel': 17, 'inheritTiket': 2000},
      },
      _ => null,
    };
    final info = <String, Object?>{
      'bag': <String, Object?>{
        'magicWeapon': <String, Object?>{
          'w3': <String, Object?>{
            'entityId': 'w3',
            'inlay': <String, Object?>{'0': rune('bagWorn0', 0, 100)},
          },
        },
        'rune': <String, Object?>{
          'legacy': rune('legacy', 0, 10, id: 'src'),
          'plain': rune('plain', 0, 20, id: 'dst'),
        },
      },
    };

    expect(runeCleanupPlan(info, tables).sellEntityIds, <String>['plain']);
    expect(
      runeCleanupPlan(info, tables, keepInheritable: false).sellEntityIds,
      <String>['legacy', 'plain'],
    );
  });

  test('目标没有传承门票 → 不算可传承，照卖', () {
    Object? tables(String name) => switch (name) {
      'Rune' => <String, Object?>{
        'src': <String, Object?>{'part': 0, 'inheritlevel': 16, 'inheritTiket': -1},
        'dst': <String, Object?>{'part': 0, 'inheritlevel': 17, 'inheritTiket': 0},
      },
      _ => null,
    };
    final info = <String, Object?>{
      'bag': <String, Object?>{
        'magicWeapon': <String, Object?>{
          'w3': <String, Object?>{
            'entityId': 'w3',
            'inlay': <String, Object?>{'0': rune('bagWorn0', 0, 100)},
          },
        },
        'rune': <String, Object?>{'legacy': rune('legacy', 0, 10, id: 'src')},
      },
    };
    expect(runeCleanupPlan(info, tables).sellEntityIds, <String>['legacy']);
  });
}
