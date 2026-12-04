import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/domain/bag.dart';

/// 「物品」页二级分类 + 右键菜单口径（官方 `BagModelManager.as` / `MenuManager.as`）。
void main() {
  BagClass? classOf(String id) => switch (id) {
        '101001001' => BagClass.material,
        '101001002' => BagClass.consume,
        _ => null,
      };

  group('背包桶摊平 bagEntries（三种存档形态）', () {
    test('List<Map>：直接摊平，id 原样保留', () {
      final info = <String, Object?>{
        'bag': <String, Object?>{
          'item': <Object?>[
            <String, Object?>{'id': '101001001', 'count': 2},
            <String, Object?>{'id': '101001002', 'count': 3},
          ],
        },
      };
      final entries = bagEntries(info)!;
      expect(entries, hasLength(2));
      expect(entries[0]['id'], '101001001');
      expect(entries[0]['count'], 2);
      expect(bagItemCount(info, '101001002'), 3);
      expect(bagItemCount(info, '999999999'), 0);
    });

    test('Map<id, Map>：条目缺 id 时用键补', () {
      final info = <String, Object?>{
        'bag': <String, Object?>{
          'item': <String, Object?>{
            '101001001': <String, Object?>{'count': 4},
            '101001002': <String, Object?>{'id': '101001002', 'count': 1},
          },
        },
      };
      final entries = bagEntries(info)!;
      expect(entries.firstWhere((e) => e['count'] == 4)['id'], '101001001');
      expect(bagItemCount(info, '101001001'), 4);
      expect(bagItemCount(info, '101001002'), 1);
    });

    test('Map<id, 数字>：生成 {id, count}', () {
      final info = <String, Object?>{
        'bag': <String, Object?>{
          'item': <String, Object?>{'101001001': 7},
        },
      };
      expect(bagEntries(info), <Map<String, Object?>>[
        <String, Object?>{'id': '101001001', 'count': 7},
      ]);
      expect(bagItemCount(info, '101001001'), 7);
    });

    test('键不是 id 的桶：按 entry.id 匹配，而不是按键', () {
      final info = <String, Object?>{
        'bag': <String, Object?>{
          'item': <String, Object?>{
            'group-a': <String, Object?>{'id': '101001001', 'count': 9},
          },
        },
      };
      expect(bagItemCount(info, '101001001'), 9);
      expect(bagItemCount(info, 'group-a'), 0);
    });

    test('认不出的形态 → null（不拿 0 冒充“确实没有”）', () {
      expect(
        bagEntries(<String, Object?>{
          'bag': <String, Object?>{'item': 'oops'},
        }),
        isNull,
      );
      expect(
        bagItemCount(
          <String, Object?>{
            'bag': <String, Object?>{'item': <String, Object?>{'1': true}},
          },
          '1',
        ),
        isNull,
      );
      expect(bagEntries(null), isNull);
      expect(bagEntries(<String, Object?>{}), isNull, reason: '没有 bag');
      expect(bagItemCount(null, '1'), isNull);
      expect(bagItemCount(<String, Object?>{}, '1'), isNull);
    });

    test('item 桶缺失 → 空表 / 0（确实没有）', () {
      final info = <String, Object?>{'bag': <String, Object?>{}};
      expect(bagEntries(info), isEmpty);
      expect(bagItemCount(info, '101001001'), 0);
    });

    test('bagUsage 也走同一份摊平：List 形态按 isConsume 拆两袋', () {
      final usage = bagUsage(
        <String, Object?>{
          'bag': <String, Object?>{
            'itemBagMax': 10,
            'consumablesBagMax': 20,
            'item': <Object?>[
              <String, Object?>{'id': '101001001', 'isConsume': 0},
              <String, Object?>{'id': '101001002', 'isConsume': 1},
            ],
          },
        },
        classOf: classOf,
      )!;
      expect(usage.material.used, 1);
      expect(usage.consume.used, 1);
    });
  });

  group('二级分类（官方袋子口径）', () {
    test('equip 桶 → 装备', () {
      expect(
        bagGroupOf('equip', const {'id': 301001001}, classOf: classOf),
        BagGroup.equipment,
      );
    });

    test('item 桶按条目自带 isConsume 拆成材料/消耗品', () {
      expect(
        bagGroupOf('item', const {'id': '101001001', 'isConsume': 0},
            classOf: classOf),
        BagGroup.material,
      );
      expect(
        bagGroupOf('item', const {'id': '101001002', 'isConsume': 1},
            classOf: classOf),
        BagGroup.consume,
      );
    });

    test('条目没有 isConsume → 回落到 Prop 表（bagClassOfEntry 同口径）', () {
      expect(
        bagGroupOf('item', const {'id': '101001001'}, classOf: classOf),
        BagGroup.material,
      );
      expect(
        bagGroupOf('item', const {'id': '101001002'}, classOf: classOf),
        BagGroup.consume,
      );
    });

    test('warehouseItem 桶同样按 isConsume 拆（官方 warehouseCommons/Uses）', () {
      expect(
        bagGroupOf(kBucketWarehouse, const {'id': '101001001', 'isConsume': 0},
            classOf: classOf),
        BagGroup.warehouseMaterial,
      );
      expect(
        bagGroupOf(kBucketWarehouse, const {'id': '101001002', 'isConsume': 1},
            classOf: classOf),
        BagGroup.warehouseConsume,
      );
    });

    test('判不出来的（缺 isConsume 且查不到 Prop 行）→ 归「其他道具」，不瞎猜', () {
      expect(
        bagGroupOf('item', const {'id': '999999999'}, classOf: classOf),
        BagGroup.misc,
      );
      expect(
        bagGroupOf(kBucketWarehouse, const {'id': '999999999'},
            classOf: classOf),
        BagGroup.misc,
      );
    });

    // 幻兽单独一个二级 tab（用户 2026-10-20）。
    test('fairy 桶 → 幻兽', () {
      expect(bagGroupOf('fairy', const {'id': '1'}, classOf: classOf),
          BagGroup.fairy);
    });

    // 用户 2026-10-22 拍板：把「其他道具」里**有明确官方归属的桶**各自拆成一个
    // tab。判据**只看桶名**（官方 `BagModelManager.as:109-127` 逐个读 `bag.xxx`，
    // 一件道具只可能落在一个桶里）—— 所以每条只归一个 tab，天然互斥、不叠加。
    test('其余桶各归各的 tab（桶 → 分类）', () {
      const expected = <String, BagGroup>{
        'fashion': BagGroup.fashion,
        'card': BagGroup.card,
        // 卡牌道具（`cardItem` 桶）与卡牌同一个 tab。
        'cardItem': BagGroup.card,
        'magicWeapon': BagGroup.magicWeapon,
        'rune': BagGroup.rune,
        'formationFlag': BagGroup.formationFlag,
        'title': BagGroup.title,
        // 翅膀 / 羽毛合成一档（羽毛极少见，不值得单开一档）。
        'wing': BagGroup.wingFeather,
        'feather': BagGroup.wingFeather,
        'petElf': BagGroup.petElf,
        // 官方名：宠物 = `ObjectType.json` #20 `pet`；器灵 = `Tips.json` #1225；
        // 表情 = `Emoji.json` 每条 `nameType: "表情"`。
        'pet': BagGroup.pet,
        'weaponSpirit': BagGroup.weaponSpirit,
        'emoji': BagGroup.emoji,
        // 灵宠乱斗符箓 = `ObjectType.json` #76（附魔 / 背水一战…全在
        // `PetBattleFuLu.json`，18 种）；天赋桶（#77）若出现也归这里。
        'petBtlFuLu': BagGroup.petBtl,
        'petBtlTianFu': BagGroup.petBtl,
      };
      expected.forEach((b, g) {
        expect(bagGroupOf(b, const {'id': '1'}, classOf: classOf), g,
            reason: b);
      });
    });

    // 没列出的桶（迷宫 / 以后新加的桶）一律兜底 ——
    // 沿用 `bag.dart`「判不出来不猜」的老口径。
    test('未列出的桶 → 其他道具（兜底）', () {
      for (final b in const [
        'maze',
        'xxxxx', // 未知桶
      ]) {
        expect(bagGroupOf(b, const {'id': '1'}, classOf: classOf), BagGroup.misc,
            reason: b);
      }
    });

    // 回归：新分类分支只认桶名，不许把 `item` 合并桶里的条目抢走 ——
    // 「背包·材料 / 背包·消耗品」的内容一个字都不变（卡牌道具除外，见下一条）。
    test('item 桶仍按 isConsume 二分（不被新桶分支抢走）', () {
      expect(
        bagGroupOf('item', const {'id': '1', 'isConsume': 0},
            classOf: classOf),
        BagGroup.material,
      );
      expect(
        bagGroupOf('item', const {'id': '1', 'isConsume': 1},
            classOf: classOf),
        BagGroup.consume,
      );
    });

    // `isConsume == 2` = 卡牌道具（官方 `addItemByObj` 的 `ITEM_CARD` 分支）：
    // 它**不显示成材料**（用户在「卡牌」档里找得到），但仍归 `BagGroup.card`
    // 而不是新开一档 —— 分类是展示口径，袋子才有容量语义。
    test('isConsume==2（卡牌道具）→ 卡牌档，不是材料', () {
      expect(
        bagGroupOf('item', const {'id': '1', 'isConsume': 2},
            classOf: classOf),
        BagGroup.card,
      );
      expect(
        bagGroupOf('cardItem', const {'id': '1', 'isConsume': 2},
            classOf: classOf),
        BagGroup.card,
      );
    });

    test('每个分类都有中文显示名', () {
      for (final g in BagGroup.values) {
        expect(bagGroupLabel(g), isNotEmpty);
      }
    });

    // 「材料」「消耗品」背包和仓库各有一份，只写分类名会分不清是哪边的袋子
    // → 四档统一带前缀。名字钉死，防止以后单边改动又漂回不一致。
    test('背包 / 仓库四档 tab 名带「背包·」「仓库·」前缀', () {
      expect(bagGroupLabel(BagGroup.material), '背包·材料');
      expect(bagGroupLabel(BagGroup.consume), '背包·消耗品');
      expect(bagGroupLabel(BagGroup.warehouseMaterial), '仓库·材料');
      expect(bagGroupLabel(BagGroup.warehouseConsume), '仓库·消耗品');
    });

    test('新拆出来的 tab 名（含 2026-10-22 二批：翅膀改名 + 3 新档）', () {
      expect(bagGroupLabel(BagGroup.fashion), '时装');
      expect(bagGroupLabel(BagGroup.card), '卡牌');
      expect(bagGroupLabel(BagGroup.magicWeapon), '法宝');
      expect(bagGroupLabel(BagGroup.rune), '灵符');
      expect(bagGroupLabel(BagGroup.formationFlag), '精魄');
      expect(bagGroupLabel(BagGroup.title), '称号');
      // 羽毛极少见：桶合并不变，只改显示名（用户 2026-10-22）。
      expect(bagGroupLabel(BagGroup.wingFeather), '翅膀');
      expect(bagGroupLabel(BagGroup.petElf), '真灵');
      // 官方名：宠物 = `ObjectType.json` #20；器灵 = `Tips.json` #1225；
      // 表情 = `Emoji.json` `nameType`。
      expect(bagGroupLabel(BagGroup.pet), '宠物');
      expect(bagGroupLabel(BagGroup.weaponSpirit), '器灵');
      expect(bagGroupLabel(BagGroup.emoji), '表情');
      // 不叫「灵宠乱斗·灵符」——「灵符」是 rune 桶那档，会混淆；官方 #76 名拆中点。
      expect(bagGroupLabel(BagGroup.petBtl), '灵宠乱斗·符箓');
      expect(bagGroupLabel(BagGroup.misc), '其他道具');
    });

    // 用户 2026-10-22 指定的顺序：幻兽在仓库两档之后，宠物 / 器灵 / 表情排在
    // 真灵之后，「其他道具」固定最后兜底。UI 直接按下标铺 tab，顺序必须钉死。
    test('kBagGroups 顺序：19 档，其他道具固定最后', () {
      expect(kBagGroups, const <BagGroup>[
        BagGroup.all,
        BagGroup.equipment,
        BagGroup.material,
        BagGroup.consume,
        BagGroup.warehouseMaterial,
        BagGroup.warehouseConsume,
        BagGroup.fairy,
        BagGroup.fashion,
        BagGroup.card,
        BagGroup.magicWeapon,
        BagGroup.rune,
        BagGroup.formationFlag,
        BagGroup.title,
        BagGroup.wingFeather,
        BagGroup.petElf,
        BagGroup.pet,
        BagGroup.weaponSpirit,
        BagGroup.emoji,
        BagGroup.petBtl,
        BagGroup.misc,
      ]);
      // 兜底档必须在最后（新桶随时可能冒出来，跑到前面会挡住正常分类）。
      expect(kBagGroups.last, BagGroup.misc);
    });
  });

  group('右键菜单 = 官方菜单里我们**有路由**的项', () {
    List<String> actionsFor(
      String bucket,
      Map<String, Object?> entry,
      Object? propTable,
    ) =>
        bagMenuActions(bucket, entry, propTable: propTable)
            .map((e) => e.action.name)
            .toList();

    const prop = <String, Object?>{
      '101001001': {
        'propSubType': 0,
        'isUse': 1,
        'isSell': 1,
        'isBatch': 1,
      },
      '101001002': {
        'propSubType': 0,
        'isUse': 0,
        'isSell': 0,
        'isBatch': 0,
      },
      '101001003': {
        'propSubType': 1,
        'isUse': 1,
        'isSell': 1,
        'isBatch': 1,
      },
    };

    test('equipment：出售 + 锁定（穿戴官方有路由但我们没接 → 不画）', () {
      expect(
        actionsFor('equip', const {'id': 301001001, 'level': 10, 'entityId': 'E1'},
            prop),
        <String>['sell', 'lock'],
      );
    });

    test('equipment 等级 >= equLevelSell（100）→ 出售置灰', () {
      final items = bagMenuActions(
        'equip',
        const {'id': 301001001, 'level': 100, 'entityId': 'E1'},
        propTable: prop,
      );
      expect(items.firstWhere((e) => e.action == BagAction.sell).enabled, isFalse);
    });

    test('item：批量使用/全部使用/使用/出售（isBatch=1 时前置）', () {
      expect(
        actionsFor('item', const {'id': '101001001'}, prop),
        <String>['batchUse', 'allUse', 'use', 'sell', 'toWarehouse'],
      );
    });

    test('item：isUse=0 置灰「使用」，isSell=0 置灰「出售」', () {
      final items =
          bagMenuActions('item', const {'id': '101001002'}, propTable: prop);
      expect(items.firstWhere((e) => e.action == BagAction.use).enabled, isFalse);
      expect(items.firstWhere((e) => e.action == BagAction.sell).enabled, isFalse);
    });

    test('item 且 propSubType==1（分解类）→ 只给使用，不给批量/出售', () {
      expect(
        actionsFor('item', const {'id': '101001003'}, prop),
        <String>['use', 'toWarehouse'],
      );
    });

    test('rune：出售 + 锁定（穿戴没接 → 不画）', () {
      expect(
        actionsFor('rune', const {'id': '401001001', 'entityId': 'R1'}, prop),
        <String>['sell', 'lock'],
      );
    });

    test('formationFlag：只有锁定（穿戴/分解没接）', () {
      expect(
        actionsFor('formationFlag', const {'id': '501001001', 'entityId': 'F1'},
            prop),
        <String>['lock'],
      );
    });

    test('锁定的道具显示「解锁」而不是「锁定」', () {
      final locked = bagMenuActions(
        'equip',
        const {'id': 301001001, 'level': 10, 'entityId': 'E1', 'lock': 1},
        propTable: prop,
      );
      expect(locked.firstWhere((e) => e.action == BagAction.lock).label, '解锁');
      final open = bagMenuActions(
        'equip',
        const {'id': 301001001, 'level': 10, 'entityId': 'E1', 'lock': 0},
        propTable: prop,
      );
      expect(open.firstWhere((e) => e.action == BagAction.lock).label, '锁定');
    });

    test('fashion / amulet / petElf 等：官方菜单项我们都没路由 → 一项都不画', () {
      expect(actionsFor('fashion', const {'id': '1', 'entityId': 'F'}, prop),
          isEmpty);
      expect(actionsFor('magicWeapon', const {'id': '1', 'entityId': 'M'}, prop),
          isEmpty);
      expect(actionsFor('petElf', const {'id': '1', 'entityId': 'P'}, prop),
          isEmpty);
      expect(actionsFor('emoji', const {'id': '1', 'entityId': 'E'}, prop),
          isEmpty);
    });

    test('仓库里的道具只能取出（官方仓库道具也没有出售/使用/锁定）', () {
      expect(
        actionsFor(kBucketWarehouse, const {'id': '101001001', 'count': 9}, prop),
        <String>['fromWarehouse'],
      );
    });
  });

  // 8 位真道具 id 会被多行复用：`50515057` 既是「燕之翼」`101030001`，也是
  // 「青雀凝华」`101030129`。老实现 `return` 第一行 → 站在青雀凝华那行就永远
  // 数不到燕之翼（2026-11-07 用户报解锁失败的直接原因之一）。
  group('8 位道具 id ↔ 9 位配置 id（一行可被复用）', () {
    const prop = <String, Object?>{
      '101030001': <String, Object?>{'id': 50515057, 'name': '燕之翼'},
      '101030129': <String, Object?>{'id': 50515057, 'name': '青雀凝华'},
      '101018001': <String, Object?>{'id': 50508945, 'name': '仙织革'},
    };

    test('唯一对应：两种编号互相换算', () {
      expect(bagItemIdAlternates(prop, '50508945'), <String>['101018001']);
      expect(bagItemIdAlternates(prop, '101018001'), <String>['50508945']);
      expect(bagItemIdAlternate(prop, '50508945'), '101018001');
    });

    test('一行被多行复用：全查得到两个配置 id，单选版本不猜（null）', () {
      expect(
        bagItemIdAlternates(prop, '50515057'),
        <String>['101030001', '101030129'],
      );
      expect(bagItemIdAlternate(prop, '50515057'), isNull, reason: '有歧义时不许瞎挑');
      expect(bagItemIdAlternates(prop, ''), isEmpty);
      expect(bagItemIdAlternates(null, '50515057'), isEmpty);
      // 行内 id 与配置 key 相同 = 没有另一种编号（旧实现也跳过，不许自己映射自己）。
      expect(
        bagItemIdAlternates(
          const <String, Object?>{
            '101018001': <String, Object?>{'id': 101018001},
          },
          '101018001',
        ),
        isEmpty,
      );
    });

    test('背包里只有其中一件时也能数到（求和，不是只看第一行）', () {
      final info = <String, Object?>{
        'bag': <String, Object?>{
          'item': <Object?>[
            <String, Object?>{'id': '101030129', 'count': 2},
          ],
        },
      };
      expect(
        bagItemCountAny(info, prop, '50515057', (id) => bagItemCount(info, id)),
        2,
      );
    });
  });

  // 卡牌道具（`isConsume == 2`）：官方独立袋 `cardItem`，**不占**材料 / 消耗品格、
  // **不进**仓库（`WarehouseModule.as:144` 可存类型只有 `item common` / `item use`）。
  // 以前当材料处理 → 包里少一格、还能被「存入仓库」搬走（2026-11-09）。
  group('卡牌道具（isConsume == 2）的袋子语义', () {
    const cardId = '109901001';
    final prop = <String, Object?>{
      cardId: <String, Object?>{
        'propSubType': 0,
        'isUse': 1,
        'isSell': 1,
        // 真服 `Prop` 表里这 97 种卡牌道具全部 isConsume = 2（热表实测）。
        'isConsume': 2,
      },
    };

    test('bagClassOf 读 Prop 表 → card（不是 material）', () {
      expect(bagClassOf(prop, cardId), BagClass.card);
      expect(
        bagClassOfEntry(const {'id': cardId, 'isConsume': 2}, cardId,
            fallback: (_) => BagClass.material),
        BagClass.card,
      );
    });

    test('bagUsage 不把卡牌道具算进材料格（旧数据留在 item 桶也不例外）', () {
      final usage = bagUsage(
        <String, Object?>{
          'bag': <String, Object?>{
            'itemBagMax': 10,
            'consumablesBagMax': 20,
            'item': <Object?>[
              <String, Object?>{'id': '101001001', 'isConsume': 0},
              <String, Object?>{'id': cardId, 'isConsume': 2},
            ],
          },
        },
        classOf: classOf,
      )!;
      expect(usage.material.used, 1, reason: '卡牌道具不占材料格');
      expect(usage.consume.used, 0);
    });

    test('bagRoomFor：卡牌掉落不需要空格（材料袋只剩 0 格也放行）', () {
      final info = <String, Object?>{
        'bag': <String, Object?>{
          'itemBagMax': 1,
          'consumablesBagMax': 20,
          'item': <Object?>[
            <String, Object?>{'id': '101001001', 'isConsume': 0},
          ],
        },
      };
      final room = bagRoomFor(
        info,
        <String>[cardId],
        classOf: (id) => id == cardId ? BagClass.card : BagClass.material,
      );
      expect(room, isNotNull);
      expect(room!.ok, isTrue, reason: '卡牌道具进独立袋，不占材料格');
      expect(room.shortMaterial, 0);
    });

    test('右键菜单：卡牌道具没有「存入仓库」，但仍可出售（用户拍板允许）', () {
      final actions = bagMenuActions(
        'cardItem',
        const {'id': cardId, 'count': 1, 'isConsume': 2},
        propTable: prop,
      ).map((e) => e.action).toList();
      expect(actions, isNot(contains(BagAction.toWarehouse)));
      expect(actions, contains(BagAction.sell));

      // 旧数据还在 `item` 桶里时（异常态）同样不给「存入仓库」。
      final legacy = bagMenuActions(
        'item',
        const {'id': cardId, 'count': 1, 'isConsume': 2},
        propTable: prop,
      ).map((e) => e.action).toList();
      expect(legacy, isNot(contains(BagAction.toWarehouse)));
    });

    test('itemTypeOfBucket(cardItem) = item（卖/用的判据走道具那一套）', () {
      expect(itemTypeOfBucket('cardItem'), 'item');
    });
  });
}
