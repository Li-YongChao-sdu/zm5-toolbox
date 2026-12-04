import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/domain/magic_weapon.dart';
import 'package:zm5/domain/wash.dart';

/// 法宝模型：存档解析（p1/p2 装备 + 背包，Map/List 两种桶）、
/// 五行两种写法、成长率范围、目标判定、回写镜像。
void main() {
  final Map<String, Object?> magicTable = <String, Object?>{
    '210000001': <String, Object?>{
      'id': 210000001,
      'name': '紫金葫芦',
      'growthRate': '32;65',
    },
    '210000002': <String, Object?>{
      'id': 210000002,
      'name': '玉净瓶',
      'growthRate': 40,
    },
    '210000003': <String, Object?>{
      'id': 210000003,
      'name': '未开窍',
      'growthRate': '-1',
    },
  };

  Map<String, Object?> infoWith({
    Object? bagMagicWeapon,
    Map<String, Object?>? p1,
    Map<String, Object?>? p2,
  }) => <String, Object?>{
    'p1': <String, Object?>{
      'equipments': <String, Object?>{'amulet': p1},
    },
    'p2': <String, Object?>{
      'equipments': <String, Object?>{'amulet': p2},
    },
    'bag': <String, Object?>{'magicWeapon': bagMagicWeapon},
  };

  Map<String, Object?> weapon({
    required String entityId,
    String id = '210000001',
    String name = '紫金葫芦',
    int level = 3,
    Object? growthRate = 85,
    Object? fiveElements = const <int>[2],
    int quality = 2,
  }) => <String, Object?>{
    'entityId': entityId,
    'id': id,
    'name': name,
    'level': level,
    'growthRate': growthRate,
    'fiveElements': fiveElements,
    'quality': quality,
  };

  group('magicWeaponsOf', () {
    test('p1/p2 装备 + 背包 Map：都收，按 entityId 去重，带容器标签', () {
      final info = infoWith(
        p1: weapon(entityId: 'a1'),
        p2: weapon(
          entityId: 'a2',
          id: '210000002',
          name: '玉净瓶',
          fiveElements: '2,3',
        ),
        bagMagicWeapon: <String, Object?>{
          'a3': weapon(entityId: 'a3', name: '背包葫芦'),
          'a1': weapon(entityId: 'a1'), // 重复 entityId 只留第一份
        },
      );
      final r = magicWeaponsOf(info);
      expect(r.known, isTrue);
      expect(r.weapons.map((w) => w.entityId), <String>['a1', 'a2', 'a3']);
      final byId = <String, OwnedMagicWeapon>{
        for (final w in r.weapons) w.entityId: w,
      };
      expect(byId['a1']!.containerKey, 'p1');
      expect(byId['a1']!.containerLabel, '角色1');
      expect(byId['a2']!.containerKey, 'p2');
      expect(byId['a2']!.containerLabel, '角色2');
      expect(byId['a3']!.containerKey, 'bag');
      expect(byId['a3']!.containerLabel, '背包');
      expect(byId['a2']!.fiveElements, <int>[2, 3]);
    });

    test('背包是 List 也能解析', () {
      final r = magicWeaponsOf(
        infoWith(
          bagMagicWeapon: <Object?>[
            weapon(entityId: 'b1'),
            weapon(entityId: 'b2', id: '210000002', name: '玉净瓶'),
          ],
        ),
      );
      expect(r.known, isTrue);
      expect(r.weapons.map((w) => w.entityId), <String>['b1', 'b2']);
    });

    test('读不到存档形状 → known=false', () {
      expect(magicWeaponsOf(null).known, isFalse);
      expect(magicWeaponsOf(const <String, Object?>{}).known, isFalse);
      expect(magicWeaponsOf('不是存档').weapons, isEmpty);
    });

    test('背包桶形状认不出 → known=false', () {
      final r = magicWeaponsOf(infoWith(bagMagicWeapon: <Object?>['坏数据']));
      expect(r.known, isFalse);
    });
  });

  group('fiveElementsOf', () {
    test('List / 逗号字符串 / 单数字；只收 1..5 并去重排序', () {
      expect(fiveElementsOf(<Object?>[3, 2, 3, 0, 6, '4']), <int>[2, 3, 4]);
      expect(fiveElementsOf('3,2, 2'), <int>[2, 3]);
      expect(fiveElementsOf(4), <int>[4]);
      expect(fiveElementsOf(''), isEmpty);
      expect(fiveElementsOf(null), isEmpty);
      expect(fiveElementsOf('-1'), isEmpty);
    });
  });

  group('growthRangeOf', () {
    test('"32;65" / 单数字 / -1', () {
      expect(growthRangeOf(magicTable['210000001']), (min: 32, max: 65));
      expect(growthRangeOf(magicTable['210000002']), (min: 40, max: 40));
      expect(growthRangeOf(magicTable['210000003']), isNull);
      expect(growthRangeOf(const <String, Object?>{}), isNull);
      expect(growthRangeOf(null), isNull);
      expect(magicWeaponRowOf(magicTable, '210000002')?['name'], '玉净瓶');
      expect(magicWeaponRowOf(magicTable, '不存在'), isNull);
    });
  });

  group('fiveElementCapOf', () {
    // `MagicweaponEments[品质].num` = 该品质最多能洗出的五行数量。
    final ements = <String, Object?>{
      '1': <String, Object?>{'id': 1, 'num': 2},
      '2': <String, Object?>{'id': 2, 'num': 2},
      '5': <String, Object?>{'id': 5, 'num': 3},
      '6': <String, Object?>{'id': 6, 'num': 0}, // 0 = 没配，按没有上限
    };

    test('按品质取 num；字符串键 / 整数键都认', () {
      expect(
        fiveElementCapOf(<String, Object?>{'quality': 1}, ements),
        2,
      );
      expect(
        fiveElementCapOf(<String, Object?>{'quality': '5'}, ements),
        3,
      );
      expect(
        fiveElementCapOf(<String, Object?>{'quality': 2}, <Object?, Object?>{
          2: <String, Object?>{'id': 2, 'num': 2},
        }),
        2,
      );
    });

    test('查不到 → null（调用方按无上限处理，不猜）', () {
      expect(fiveElementCapOf(null, ements), isNull);
      expect(fiveElementCapOf(<String, Object?>{'quality': 1}, null), isNull);
      expect(fiveElementCapOf(<String, Object?>{}, ements), isNull);
      expect(fiveElementCapOf(<String, Object?>{'quality': 9}, ements), isNull);
      expect(fiveElementCapOf(<String, Object?>{'quality': 6}, ements), isNull);
    });
  });

  group('magicTargetsMet', () {
    final w = OwnedMagicWeapon(
      entityId: 'a1',
      id: '210000001',
      name: '紫金葫芦',
      level: 3,
      growthRate: 60,
      fiveElements: const <int>[2, 3],
      quality: 2,
      containerKey: 'p1',
      containerLabel: '角色1',
    );

    test('两个条件都没勾 → 不达标', () {
      expect(magicTargetsMet(w, const WashRule(id: '1', name: 'x')), isFalse);
    });

    test('成长率严格大于门槛', () {
      const met = WashRule(
        id: '1',
        name: 'x',
        checkGrowth: true,
        growthMin: 59,
      );
      const edge = WashRule(
        id: '1',
        name: 'x',
        checkGrowth: true,
        growthMin: 60,
      );
      expect(magicTargetsMet(w, met), isTrue);
      expect(magicTargetsMet(w, edge), isFalse);
    });

    test('五行要包含所选全部元素', () {
      const met = WashRule(
        id: '1',
        name: 'x',
        checkFive: true,
        fiveElements: <int>[2, 3],
      );
      const unmet = WashRule(
        id: '1',
        name: 'x',
        checkFive: true,
        fiveElements: <int>[2, 4],
      );
      const empty = WashRule(id: '1', name: 'x', checkFive: true);
      expect(magicTargetsMet(w, met), isTrue);
      expect(magicTargetsMet(w, unmet), isFalse);
      expect(magicTargetsMet(w, empty), isFalse);
    });
  });

  test('applyMagicWeaponUpdate：按 entityId 更新装备 / 背包，保留 index', () {
    final info = infoWith(
      p1: <String, Object?>{
        ...weapon(entityId: 'a1'),
        'index': 7,
      },
      bagMagicWeapon: <String, Object?>{
        'a2': weapon(entityId: 'a2', id: '210000002', name: '玉净瓶'),
      },
    );
    final ok = applyMagicWeaponUpdate(info, <String, Object?>{
      'entityId': 'a1',
      'growthRate': 99,
      'fiveElements': <int>[5],
    });
    expect(ok, isTrue);
    final p1 = ((info['p1'] as Map)['equipments'] as Map)['amulet'] as Map;
    expect(p1['growthRate'], 99);
    expect(p1['fiveElements'], <int>[5]);
    expect(p1['index'], 7, reason: '不在回包里的字段要保留');
    expect(p1['entityId'], 'a1');

    expect(
      applyMagicWeaponUpdate(info, <String, Object?>{
        'entityId': 'a2',
        'growthRate': 41,
      }),
      isTrue,
    );
    final bag = (info['bag'] as Map)['magicWeapon'] as Map;
    expect((bag['a2'] as Map)['growthRate'], 41);

    expect(
      applyMagicWeaponUpdate(info, <String, Object?>{'entityId': '没这件'}),
      isFalse,
    );
    expect(magicWeaponNodeOf(info, 'a1')?['growthRate'], 99);
    expect(magicWeaponNodeOf(info, '没这件'), isNull);
  });

  test('库存列表形状的回写', () {
    final info = infoWith(
      bagMagicWeapon: <Object?>[
        <String, Object?>{...weapon(entityId: 'b1'), 'pos': 2},
      ],
    );
    expect(
      applyMagicWeaponUpdate(info, <String, Object?>{
        'entityId': 'b1',
        'growthRate': 77,
      }),
      isTrue,
    );
    final list = (info['bag'] as Map)['magicWeapon'] as List;
    expect((list.single as Map)['growthRate'], 77);
    expect((list.single as Map)['pos'], 2);
  });

  test('五行中文名', () {
    expect(kFiveElementNames, <String>['', '白虎', '青龙', '玄武', '朱雀', '黄麟']);
    expect(fiveElementLabel(2), '青龙');
    expect(fiveElementLabel(0), '');
    expect(fiveElementLabel(9), '');
  });
}
