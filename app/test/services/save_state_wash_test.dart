import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/core/clock.dart';
import 'package:zm5/services/save_state.dart';

/// 符魂 / 法宝 / 阵法洗练的回包 → 存档镜像。
///
/// 官方口径：
/// * 法宝：`newMagicWeapon` 就是已经生效的新法宝（没有保留 / 替换）；
/// * 符魂：洗练只给候选 `newAttr`，不发确认 = 服务端保留原属性 → 确认回包才写；
/// * 阵法：洗完一定弹保留 / 替换，`formationFlagSureRest` 的 `replace` 决定写哪份。
void main() {
  final clock = FakeClock(DateTime(2026, 10, 22, 12));

  Map<String, Object?> baseInfo() => <String, Object?>{
    'serverTime': DateTime(2026, 10, 22, 12).millisecondsSinceEpoch,
    'p1': <String, Object?>{
      'name': '悟空',
      'level': 30,
      'equipments': <String, Object?>{
        'amulet': <String, Object?>{
          'entityId': 'mw1',
          'id': '300000001',
          'growthRate': 30,
          'fiveElements': <int>[1],
          // 服务端原生存档：孔位是 Map 的键，条目里没有 pos。
          'inlay': <String, Object?>{
            '1': <String, Object?>{
              'entityId': 'r1',
              'id': '600000001',
              'type': 'rune',
              'hit': 10,
              'dodge': 5,
            },
          },
        },
      },
    },
    'p2': <String, Object?>{
      'name': '唐僧',
      'level': 30,
      'equipments': <String, Object?>{
        'amulet': <String, Object?>{
          'entityId': 'mw2',
          'id': '300000001',
          'growthRate': 40,
          'fiveElements': <int>[2],
        },
      },
    },
    'formation': <String, Object?>{
      '101': <String, Object?>{
        'entityId': 'f1',
        'id': '220030101',
        'part': '101',
        'hit': 12,
      },
    },
    'bag': <String, Object?>{
      'magicWeapon': <String, Object?>{
        'mw3': <String, Object?>{
          'entityId': 'mw3',
          'id': '300000002',
          'growthRate': 20,
          'fiveElements': <int>[5],
        },
      },
    },
  };

  Object? entryBody([Map<String, Object?>? info]) => <String, Object?>{
    'code': 200,
    'info': info ?? baseInfo(),
  };

  const authBody = <String, Object?>{
    'code': 200,
    'user': <String, Object?>{'ticket': 0, 'yuanbao': 0, 'jingshu': 0},
  };

  SaveState entered() =>
      SaveState(clock)..enter(0, entryBody(), authBody: authBody);

  Map<String, Object?> amulet(SaveState s, String role) =>
      ((((s.info![role] as Map)['equipments'] as Map)['amulet'] as Map)
              .cast<String, Object?>());

  Map<String, Object?> bagMagic(SaveState s) =>
      ((s.info!['bag'] as Map)['magicWeapon'] as Map)['mw3']
          as Map<String, Object?>;

  Map<String, Object?> runeInlay(SaveState s) =>
      ((amulet(s, 'p1')['inlay'] as Map)['1'] as Map).cast<String, Object?>();

  Map<String, Object?> formationNode(SaveState s) =>
      ((s.info!['formation'] as Map)['101'] as Map).cast<String, Object?>();

  group('applyResponse 法宝洗练', () {
    test('newMagicWeapon 直接写回 p1/p2 与背包里的同一件', () {
      final s = entered();

      s.applyResponse(
        'scene.magicWeaponHandler.tryResetAttrFreeVIP',
        <String, Object?>{
          'code': 200,
          'newMagicWeapon': <String, Object?>{
            'entityId': 'mw1',
            'growthRate': 58,
            'fiveElements': <int>[3, 4],
          },
        },
        request: <String, Object?>{'entityId': 'mw1', 'attr': 3},
      );
      expect(amulet(s, 'p1')['growthRate'], 58);
      expect(amulet(s, 'p1')['fiveElements'], <int>[3, 4]);
      expect(amulet(s, 'p1')['id'], '300000001', reason: '回包没带的字段保留');
      expect(
        amulet(s, 'p1').containsKey('inlay'),
        isTrue,
        reason: '法宝上的灵符不能因为洗练被冲掉',
      );
      expect(amulet(s, 'p2')['growthRate'], 40, reason: '别的法宝不动');

      s.applyResponse(
        'scene.magicWeaponHandler.tryResetAttrFreeVIP',
        <String, Object?>{
          'code': 200,
          'newMagicWeapon': <String, Object?>{
            'entityId': 'mw3',
            'growthRate': 66,
          },
        },
        request: <String, Object?>{'entityId': 'mw3', 'attr': 3},
      );
      expect(bagMagic(s)['growthRate'], 66, reason: '背包里的法宝也要写回');
      expect(bagMagic(s)['fiveElements'], <int>[5], reason: '回包没带的旧值保留');
      expect(amulet(s, 'p1')['growthRate'], 58);
    });
  });

  group('applyResponse 符魂洗练', () {
    test('newAttr 确认前不写；confirm 回包的 rune 才写进法宝 inlay', () {
      final s = entered();
      s.applyResponse(
        'scene.magicWeaponHandler.tryResetRuneAttr',
        <String, Object?>{
          'code': 200,
          'newAttr': <String, Object?>{
            'entityId': 'r1',
            'id': '600000001',
            'hit': 30,
            'dodge': 5,
          },
        },
        request: <String, Object?>{'entityId': 'r1', 'type': 2},
      );
      expect(runeInlay(s)['hit'], 10, reason: '确认前保持原属性');

      s.applyResponse(
        'scene.magicWeaponHandler.confirmResetRuneAttr',
        <String, Object?>{
          'code': 200,
          'rune': <String, Object?>{'entityId': 'r1', 'hit': 30},
        },
        request: const <String, Object?>{},
      );
      expect(runeInlay(s)['hit'], 30);
      expect(
        runeInlay(s).containsKey('dodge'),
        isFalse,
        reason: '回包没带的旧词条要删掉',
      );
      expect(runeInlay(s)['id'], '600000001');
    });

    test('确认回包没带 rune 时用待确认的新属性写', () {
      final s = entered();
      s.applyResponse(
        'scene.magicWeaponHandler.tryResetRuneAttr',
        <String, Object?>{
          'code': 200,
          'newAttr': <String, Object?>{
            'entityId': 'r1',
            'id': '600000001',
            'hit': 40,
          },
        },
        request: <String, Object?>{'entityId': 'r1', 'type': 2},
      );
      s.applyResponse(
        'scene.magicWeaponHandler.confirmResetRuneAttr',
        <String, Object?>{'code': 200},
        request: const <String, Object?>{},
      );
      expect(runeInlay(s)['hit'], 40);
      expect(runeInlay(s).containsKey('dodge'), isFalse);
    });
  });

  group('applyResponse 阵法洗练', () {
    test('formationFlagRest 确认前不写；replace=false 保留旧值', () {
      final s = entered();
      s.applyResponse(
        'scene.formationHandler.formationFlagRest',
        <String, Object?>{
          'code': 200,
          'formationFlag': <String, Object?>{
            'entityId': 'f1',
            'id': '220030101',
            'part': '101',
            'hit': 25,
          },
        },
        request: <String, Object?>{
          'entityId': 'f1',
          'lock': <String>[],
          'index': 2,
        },
      );
      expect(formationNode(s)['hit'], 12, reason: '确认前保持原词条');

      s.applyResponse(
        'scene.formationHandler.formationFlagSureRest',
        <String, Object?>{'code': 200},
        request: <String, Object?>{'entityId': 'f1', 'replace': false},
      );
      expect(formationNode(s)['hit'], 12);
      expect(formationNode(s)['entityId'], 'f1');
    });

    test('replace=true 写入新词条（info.formation[part]）', () {
      final s = entered();
      s.applyResponse(
        'scene.formationHandler.formationFlagRest',
        <String, Object?>{
          'code': 200,
          'formationFlag': <String, Object?>{
            'entityId': 'f1',
            'id': '220030101',
            'part': '101',
            'hit': 25,
          },
        },
        request: <String, Object?>{
          'entityId': 'f1',
          'lock': <String>[],
          'index': 2,
        },
      );
      s.applyResponse(
        'scene.formationHandler.formationFlagSureRest',
        <String, Object?>{'code': 200},
        request: <String, Object?>{'entityId': 'f1', 'replace': true},
      );
      expect(formationNode(s)['hit'], 25);
      expect(formationNode(s)['id'], '220030101');
      expect(formationNode(s)['part'], '101');
    });

    test('没有待确认但确认回包带整条阵旗 → 直接写', () {
      final s = entered();
      s.applyResponse(
        'scene.formationHandler.formationFlagSureRest',
        <String, Object?>{
          'code': 200,
          'formationFlag': <String, Object?>{
            'entityId': 'f1',
            'id': '220030101',
            'part': '101',
            'hit': 33,
          },
        },
        request: <String, Object?>{'entityId': 'f1', 'replace': true},
      );
      expect(formationNode(s)['hit'], 33);
    });
  });
}
