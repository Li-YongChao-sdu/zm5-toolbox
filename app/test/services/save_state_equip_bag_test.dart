import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/core/clock.dart';
import 'package:zm5/services/save_state.dart';

/// 装备 / 开格 / 法宝合成 回包的镜像增量。
///
/// 官方依据：
/// * 穿装备 `PutonItemCmd.as:107-166`；
/// * 强化 / 进阶 `RefineProxy.as:283-297`（回包 `equip` 是更新后的整件）；
/// * 开格 `BagModelManager.as:689-724`（`{type,newMax}`）；
/// * 法宝合成 `MagicWeaponProxy.as:155-163`（`give[0].data`）。
void main() {
  final clock = FakeClock(DateTime(2026, 11, 3, 10));

  Map<String, Object?> baseInfo() => <String, Object?>{
        'serverTime': DateTime(2026, 11, 3, 10).millisecondsSinceEpoch,
        'p1': <String, Object?>{
          'level': 30,
          'equipments': <String, Object?>{
            'helmet': <String, Object?>{
              'entityId': 'old-helmet',
              'id': '110001',
              'part': 'helmet',
              'level': 3,
              'atk': 10,
            },
          },
        },
        'bag': <String, Object?>{
          'itemBagMax': 48,
          'itemWarehouseMax': 25,
          'equip': <String, Object?>{
            'new-helmet': <String, Object?>{
              'entityId': 'new-helmet',
              'id': '110002',
              'part': 'helmet',
              'level': 0,
              'atk': 30,
            },
          },
          'magicWeapon': <String, Object?>{},
        },
      };

  Object? entryBody(Map<String, Object?> info) =>
      {'code': 200, 'info': info};

  const authBody = <String, Object?>{
    'code': 200,
    'user': {'ticket': 0, 'yuanbao': 0, 'jingshu': 0},
  };

  SaveState entered() => SaveState(clock)
    ..enter(0, entryBody(baseInfo()), authBody: authBody);

  test('putOnEquip：新装备进在穿槽，旧装备回背包', () {
    final s = entered();
    s.applyResponse(
      'scene.characterHandler.putOnEquip',
      <String, Object?>{
        'code': 200,
        'equipEntityId': 'new-helmet',
        'oldEntityId': 'old-helmet',
        'index': 0,
      },
      request: <String, Object?>{
        'entityId': 'new-helmet',
        'type': 'equipment',
        'index': 0,
      },
    );
    final info = s.info!;
    final equipments = (info['p1'] as Map)['equipments'] as Map;
    expect('${(equipments['helmet'] as Map)['entityId']}', 'new-helmet');
    final bagEquip = (info['bag'] as Map)['equip'] as Map;
    expect(bagEquip.containsKey('new-helmet'), isFalse);
    expect(bagEquip.containsKey('old-helmet'), isTrue);
  });

  // 称号走**同一条路由**（`type == "title"`），但落位不同：桶是 `bag.title`、
  // 槽位固定 `equipments.title`、条目不必带 `part`。以前一律交给
  // `applyPutOnEquip`（写死 `bag.equip` + `part`）→ 直接 return false：
  // 镜像里称号既没离开背包也没穿上，下一次门槛就判「一个都没有」
  // → 界面上反而显示「已完成·已穿戴」（2026-11-09 用户截图）。
  test('putOnEquip（type=title）：称号进 equipments.title，旧称号回 bag.title', () {
    final s = entered();
    final info = s.info!;
    final bag = info['bag'] as Map;
    bag['title'] = <String, Object?>{
      't-new': <String, Object?>{'entityId': 't-new', 'id': 140001001},
    };
    ((info['p1'] as Map)['equipments'] as Map)['title'] = <String, Object?>{
      'entityId': 't-old',
      'id': 140001002,
    };

    s.applyResponse(
      'scene.characterHandler.putOnEquip',
      <String, Object?>{
        'code': 200,
        'type': 'title',
        'equipEntityId': 't-new',
        'oldEntityId': 't-old',
        'index': 0,
      },
      request: <String, Object?>{
        'entityId': 't-new',
        'type': 'title',
        'index': 0,
      },
    );

    final equipments = (info['p1'] as Map)['equipments'] as Map;
    expect('${(equipments['title'] as Map)['entityId']}', 't-new');
    final bagTitle = bag['title'] as Map;
    expect(bagTitle.containsKey('t-new'), isFalse, reason: '穿上的要离开背包');
    expect('${(bagTitle['t-old'] as Map)['id']}', '140001002',
        reason: '换下的回背包');
  });

  // 法宝也走同一条路由（`type == "amulet"`），但桶是 `bag.magicWeapon`、
  // 槽位是 `equipments.amulet`。以前一律交给 `applyPutOnEquip`（写死 `bag.equip`
  // + `part`）→ return false：镜像停在「没穿」，合成任务报「穿戴结果未变化」、
  // 下一次穿戴被回「该法宝已装备」（2026-11-18 用户日志）。
  test('putOnEquip（type=amulet）：法宝进 equipments.amulet，旧法宝回 bag.magicWeapon', () {
    final s = entered();
    final info = s.info!;
    final bag = info['bag'] as Map;
    bag['magicWeapon'] = <String, Object?>{
      'am-new': <String, Object?>{'entityId': 'am-new', 'id': '130010001'},
    };
    ((info['p1'] as Map)['equipments'] as Map)['amulet'] = <String, Object?>{
      'entityId': 'am-old',
      'id': '130020001',
    };

    s.applyResponse(
      'scene.characterHandler.putOnEquip',
      <String, Object?>{
        'code': 200,
        'equipEntityId': 'am-new',
        'oldEntityId': 'am-old',
        'index': 0,
      },
      request: <String, Object?>{
        'entityId': 'am-new',
        'type': 'amulet',
        'index': 0,
      },
    );

    final equipments = (info['p1'] as Map)['equipments'] as Map;
    expect('${(equipments['amulet'] as Map)['entityId']}', 'am-new');
    final bagWeapon = bag['magicWeapon'] as Map;
    expect(bagWeapon.containsKey('am-new'), isFalse, reason: '穿上的要离开背包');
    expect('${(bagWeapon['am-old'] as Map)['id']}', '130020001',
        reason: '换下的回背包');
  });

  // 符魂镶嵌 / 卸下走 official `MagicWeaponProxy.updateInlayBack`：
  // 回包 `magicWeapon.inlay` 已变、`runeEntityId` 是镶进去的、`rune` 是卸下来的。
  // 不回并 → 同一根符魂被反复镶，第二次服务端回「灵符不在背包中」（2026-11-18）。
  test('inlayRune：法宝 inlay 写回，镶进去的符魂离开 bag.rune', () {
    final s = entered();
    final info = s.info!;
    final bag = info['bag'] as Map;
    bag['rune'] = <String, Object?>{
      'r1': <String, Object?>{'entityId': 'r1', 'id': '210030015', 'part': 0},
    };
    ((info['p1'] as Map)['equipments'] as Map)['amulet'] = <String, Object?>{
      'entityId': 'a1',
      'id': '130010001',
      'inlay': <String, Object?>{},
    };

    s.applyResponse(
      'scene.magicWeaponHandler.inlayRune',
      <String, Object?>{
        'code': 200,
        'magicWeapon': <String, Object?>{
          'entityId': 'a1',
          'id': '130010001',
          'inlay': <String, Object?>{
            '0': <String, Object?>{'entityId': 'r1', 'id': '210030015'},
          },
        },
        'runeEntityId': 'r1',
        'index': 0,
      },
      request: <String, Object?>{
        'entityId': 'a1',
        'runeEntityId': 'r1',
        'i': 0,
      },
    );

    final amulet = ((info['p1'] as Map)['equipments'] as Map)['amulet'] as Map;
    final inlay = amulet['inlay'] as Map;
    expect('${(inlay['0'] as Map)['entityId']}', 'r1');
    expect((bag['rune'] as Map), isEmpty, reason: '镶进去的不能再留在符魂包');
  });

  test('uninlayRune：卸下的符魂回 bag.rune，孔位清空', () {
    final s = entered();
    final info = s.info!;
    final bag = info['bag'] as Map;
    bag['rune'] = <String, Object?>{};
    ((info['p1'] as Map)['equipments'] as Map)['amulet'] = <String, Object?>{
      'entityId': 'a1',
      'id': '130010001',
      'inlay': <String, Object?>{
        '0': <String, Object?>{'entityId': 'r1', 'id': '210030015'},
      },
    };

    s.applyResponse(
      'scene.magicWeaponHandler.uninlayRune',
      <String, Object?>{
        'code': 200,
        'magicWeapon': <String, Object?>{
          'entityId': 'a1',
          'id': '130010001',
          'inlay': <String, Object?>{},
        },
        'rune': <String, Object?>{
          'entityId': 'r1',
          'id': '210030015',
          'part': 0,
        },
        'index': 0,
      },
      request: <String, Object?>{'entityId': 'a1', 'i': 0},
    );

    final amulet = ((info['p1'] as Map)['equipments'] as Map)['amulet'] as Map;
    expect((amulet['inlay'] as Map), isEmpty);
    expect('${((bag['rune'] as Map)['r1'] as Map)['id']}', '210030015');
  });

  test('refine / advance：回包 equip 按 entityId 写回在穿装备', () {    final s = entered();
    s.applyResponse(
      'scene.equipHandler.refine',
      <String, Object?>{
        'code': 200,
        'equip': <String, Object?>{
          'entityId': 'old-helmet',
          'id': '110001',
          'part': 'helmet',
          'level': 4,
          'atk': 12,
        },
      },
    );
    final equipments = ((s.info!['p1'] as Map)['equipments']) as Map;
    expect((equipments['helmet'] as Map)['level'], 4);

    s.applyResponse(
      'scene.equipHandler.advance',
      <String, Object?>{
        'code': 200,
        'equip': <String, Object?>{
          'entityId': 'old-helmet',
          'id': '110003',
          'part': 'helmet',
          'level': 4,
          'atk': 20,
        },
      },
    );
    expect((equipments['helmet'] as Map)['id'], '110003');
  });

  test('openPack：type=2 写 itemBagMax，type=5 写 itemWarehouseMax', () {
    final s = entered();
    s.applyResponse(
      'scene.recordHandler.openPack',
      <String, Object?>{'code': 200, 'type': 2, 'newMax': 49},
    );
    expect((s.info!['bag'] as Map)['itemBagMax'], 49);
    s.applyResponse(
      'scene.recordHandler.openPack',
      <String, Object?>{'code': 200, 'type': 5, 'newMax': 26},
    );
    expect((s.info!['bag'] as Map)['itemWarehouseMax'], 26);
  });

  test('compose：give 里 type=amulet 的 data 加进 bag.magicWeapon', () {
    final s = entered();
    s.applyResponse(
      'scene.magicWeaponHandler.compose',
      <String, Object?>{
        'code': 200,
        'give': <Object?>[
          <String, Object?>{
            'type': 'amulet',
            'data': <String, Object?>{
              'entityId': 'mw-1',
              'id': '130080001',
              'name': '清境拂尘',
            },
          },
        ],
      },
    );
    final bucket = (s.info!['bag'] as Map)['magicWeapon'] as Map;
    expect(bucket.containsKey('mw-1'), isTrue);
  });

  test('法宝 upgrade / advance：magicWeapon 按 entityId 写回', () {
    final s = entered();
    ((s.info!['bag'] as Map)['magicWeapon'] as Map)['mw-1'] = <String, Object?>{
      'entityId': 'mw-1',
      'id': '130080001',
      'level': 0,
    };
    s.applyResponse(
      'scene.magicWeaponHandler.upgrade',
      <String, Object?>{
        'code': 200,
        'magicWeapon': <String, Object?>{
          'entityId': 'mw-1',
          'id': '130080001',
          'level': 1,
        },
      },
    );
    final node = (s.info!['bag'] as Map)['magicWeapon'] as Map;
    expect((node['mw-1'] as Map)['level'], 1);
  });
}
