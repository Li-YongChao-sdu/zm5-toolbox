import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/domain/rune.dart';

/// 符魂（法宝上镶嵌的灵符）的存档解析与写回。
///
/// 依据：
/// * 法宝在 `p1/p2.equipments.amulet` 与 `bag.magicWeapon`（Map / List 两种形态）。
/// * 法宝的 `inlay` 是 `{孔位: 条目}`，灵符条目带 `type: "rune"` 与 `part`。
/// * 洗练回包 / 确认回包给的是**一整条灵符**（`newAttr` / `rune`）。
void main() {
  Map<String, Object?> info() => <String, Object?>{
    'p1': <String, Object?>{
      'equipments': <String, Object?>{
        'amulet': <String, Object?>{
          'entityId': 'm1',
          'id': '1001',
          'name': '乾坤袋',
          'inlay': <Object?, Object?>{
            0: <String, Object?>{
              'type': 'rune',
              'entityId': 'r1',
              'id': '2001',
              'name': '火符',
              'part': 0,
              'atk': 10,
              'hit': 5,
            },
            1: 101026006, // 非灵符镶嵌（int）不该被当成灵符
          },
        },
      },
    },
    'p2': <String, Object?>{
      'equipments': <String, Object?>{
        'amulet': <String, Object?>{
          'entityId': 'm2',
          'id': '1002',
          'name': '阴阳镜',
          'inlay': <Object?, Object?>{
            0: <String, Object?>{
              'type': 'rune',
              'entityId': 'r2',
              'id': '2001',
              'name': '水符',
              'part': 0,
              'dodge': 20,
            },
          },
        },
      },
    },
    'bag': <String, Object?>{
      'magicWeapon': <String, Object?>{
        'm3': <String, Object?>{
          'entityId': 'm3',
          'id': '1003',
          'name': '葫芦',
          'inlay': <Object?, Object?>{
            2: <String, Object?>{
              'type': 'rune',
              'entityId': 'r3',
              'id': '2001',
              'name': '金符',
              'part': 2,
              'critical': 30,
            },
          },
        },
      },
      'rune': <String, Object?>{
        'r1': <String, Object?>{
          'entityId': 'r1',
          'id': '2001',
          'atk': 10,
          'hit': 5,
        },
      },
    },
  };

  group('runesOf', () {
    test('p1/p2/背包法宝的灵符都能读到，按 entityId 去重', () {
      final r = runesOf(info());
      expect(r.known, isTrue);
      expect(r.runes.map((e) => e.entityId).toList(), <String>[
        'r1',
        'r2',
        'r3',
      ]);
      final r1 = r.runes.firstWhere((e) => e.entityId == 'r1');
      expect(r1.magicEntityId, 'p1:m1');
      expect(r1.magicName, '乾坤袋');
      expect(r1.pos, 0);
      expect(r1.slotLabel, '第1孔');
      expect(r1.attrs, <String, int>{'atk': 10, 'hit': 5});
      final r3 = r.runes.firstWhere((e) => e.entityId == 'r3');
      expect(r3.magicEntityId, 'bag:m3');
      expect(r3.pos, 2);
      expect(r3.attrs, <String, int>{'critical': 30});
    });

    test('没有法宝 = 已知且空列表；inlay 形状坏 = 未知', () {
      final empty = runesOf(<String, Object?>{'p1': <String, Object?>{}});
      expect(empty.known, isTrue);
      expect(empty.runes, isEmpty);

      final badInlay = runesOf(<String, Object?>{
        'p1': <String, Object?>{
          'equipments': <String, Object?>{
            'amulet': <String, Object?>{
              'entityId': 'm1',
              'inlay': '不是 Map 也不是 List',
            },
          },
        },
      });
      expect(badInlay.known, isFalse);
    });

    test('inlay 是 List 时也能读（part 给孔位）', () {
      final r = runesOf(<String, Object?>{
        'p1': <String, Object?>{
          'equipments': <String, Object?>{
            'amulet': <String, Object?>{
              'entityId': 'm1',
              'name': '乾坤袋',
              'inlay': <Object?>[
                <String, Object?>{
                  'type': 'rune',
                  'entityId': 'r1',
                  'id': '2001',
                  'part': 1,
                  'atk': 10,
                },
              ],
            },
          },
        },
      });
      expect(r.known, isTrue);
      expect(r.runes.single.pos, 1);
      expect(r.runes.single.slotLabel, '第2孔');
    });
  });

  group('runeFromNode', () {
    test('解析整条灵符；缺 entityId / id → null；part 缺省用 fallback', () {
      final fallback = OwnedRune(
        entityId: 'r1',
        id: '2001',
        name: '火符',
        attrs: const <String, int>{'atk': 10},
        magicEntityId: 'p1:m1',
        magicName: '乾坤袋',
        pos: 2,
        slotLabel: '第3孔',
      );
      final r = runeFromNode(<String, Object?>{
        'type': 'rune',
        'entityId': 'r1',
        'id': '2001',
        'atk': 62,
      }, fallback: fallback);
      expect(r, isNotNull);
      expect(r!.attrs, <String, int>{'atk': 62});
      expect(r.pos, 2);
      expect(r.magicEntityId, 'p1:m1');
      expect(r.magicName, '乾坤袋');

      expect(runeFromNode(<String, Object?>{'id': '2001'}), isNull);
      expect(runeFromNode(<String, Object?>{'entityId': 'r1'}), isNull);
      expect(
        runeFromNode(<String, Object?>{
          'type': 'feather',
          'entityId': 'r1',
          'id': '2001',
        }),
        isNull,
      );
    });
  });

  group('applyRuneUpdate', () {
    test('按 entityId 写回法宝 inlay，旧词条被替换、part 保留', () {
      final i = info();
      final ok = applyRuneUpdate(i, <String, Object?>{
        'type': 'rune',
        'entityId': 'r1',
        'id': '2001',
        'name': '火符',
        'part': 0,
        'atk': 60,
        'dodge': 8,
      });
      expect(ok, isTrue);
      final amulet =
          (i['p1'] as Map)['equipments']['amulet'] as Map<String, Object?>;
      final node = (amulet['inlay'] as Map)[0] as Map;
      expect(node['atk'], 60);
      expect(node['dodge'], 8);
      expect(node.containsKey('hit'), isFalse, reason: '回包没带的旧词条要删掉');
      expect(node['part'], 0);
      // 背包里同 entityId 的条目也同步。
      final bagRune = (i['bag'] as Map)['rune'] as Map;
      final bagNode = bagRune['r1'] as Map;
      expect(bagNode['atk'], 60);
      expect(bagNode['dodge'], 8);
      expect(bagNode.containsKey('hit'), isFalse);
    });

    test('背包法宝（List 形态）里的灵符也能写回；找不到 → false', () {
      final i = <String, Object?>{
        'bag': <String, Object?>{
          'magicWeapon': <Object?>[
            <String, Object?>{
              'entityId': 'm1',
              'name': '葫芦',
              'inlay': <Object?>[
                <String, Object?>{
                  'type': 'rune',
                  'entityId': 'r1',
                  'id': '2001',
                  'part': 1,
                  'atk': 10,
                },
              ],
            },
          ],
        },
      };
      expect(
        applyRuneUpdate(i, <String, Object?>{
          'entityId': 'r1',
          'id': '2001',
          'part': 1,
          'atk': 99,
        }),
        isTrue,
      );
      final mw = ((i['bag'] as Map)['magicWeapon'] as List).single as Map;
      final node = (mw['inlay'] as List).single as Map;
      expect(node['atk'], 99);
      expect(node['part'], 1);
      expect(
        applyRuneUpdate(i, <String, Object?>{'entityId': 'nope', 'id': '2001'}),
        isFalse,
      );
    });
  });

  test('runeNodeOf 同时找法宝镶嵌与背包灵符', () {
    final i = info();
    expect(runeNodeOf(i, 'r1')?['atk'], 10);
    expect(runeNodeOf(i, 'r1')?['entityId'], 'r1');
    expect(runeNodeOf(i, 'missing'), isNull);
  });

  test('runeAttrKeysOf：配置 attributes 优先，补当前词条，按 12 种顺序', () {
    final row = <String, Object?>{'attributes': 'hit;dodge'};
    expect(
      runeAttrKeysOf(row, <String, int>{'atk': 1, 'dodge': 2, 'bogus': 3}),
      <String>['atk', 'hit', 'dodge'],
    );
    expect(runeAttrKeysOf(null, <String, int>{'critical': 1}), <String>[
      'critical',
    ]);
  });
}
