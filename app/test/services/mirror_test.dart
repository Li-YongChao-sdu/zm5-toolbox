import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/domain/mirror.dart';

void main() {
  group('ticketDeltaOf（点券保护的回包增量源）', () {
    test('consume 的 coin ticket 记负（消耗）', () {
      final d = ticketDeltaOf({
        'code': 200,
        'consume': [
          {'type': 'coin', 'subType': 'ticket', 'count': 3},
        ],
      });
      expect(d, -3);
    });

    test('give 的 coin ticket 记正（获得）', () {
      final d = ticketDeltaOf({
        'code': 200,
        'give': [
          {'type': 'coin', 'subType': 'ticket', 'count': 5},
        ],
      });
      expect(d, 5);
    });

    test('consume 与 give 混合时取净额', () {
      final d = ticketDeltaOf({
        'code': 200,
        'consume': [
          {'type': 'coin', 'subType': 'ticket', 'count': 10},
        ],
        'give': [
          {'type': 'coin', 'subType': 'ticket', 'count': 4},
        ],
      });
      expect(d, -6);
    });

    test('失败回包（code != 200）与无 code 一律不计（中央总闸）', () {
      expect(
        ticketDeltaOf({
          'code': 500,
          'consume': [
            {'type': 'coin', 'subType': 'ticket', 'count': 3},
          ],
        }),
        0,
      );
      expect(
        ticketDeltaOf({
          'consume': [
            {'type': 'coin', 'subType': 'ticket', 'count': 3},
          ],
        }),
        0,
      );
    });

    test('非 ticket 货币 / 无 consume-give 的成功回包 = 0', () {
      expect(ticketDeltaOf({'code': 200}), 0);
      expect(
        ticketDeltaOf({
          'code': 200,
          'consume': [
            {'type': 'coin', 'subType': 'yuanbao', 'count': 9},
          ],
        }),
        0,
      );
    });
  });

  group('applyBagDelta（背包增量，存档格式）', () {
    Map<String, Object?> bagWithItem({int count = 5}) => <String, Object?>{
        'itemBagMax': 60,
        'item': <String, Object?>{
          '101001001': {
            'id': '101001001',
            'count': count,
            'type': 'item',
            'isConsume': 1,
          },
        },
        'card': <String, Object?>{
          '180100101': {'entityId': '180100101', 'id': 180100101, 'level': 1},
        },
      };

    test('consume item：按 id 扣 count', () {
      final bag = bagWithItem();
      final changed = applyBagDelta(bag, {
        'code': 200,
        'consume': [
          {'type': 'item', 'subType': '101001001', 'count': 2},
        ],
      });
      expect(changed, isTrue);
      final item = (bag['item'] as Map)['101001001'] as Map;
      expect(item['count'], 3);
    });

    test('consume item：扣到 0 删除条目', () {
      final bag = bagWithItem(count: 2);
      applyBagDelta(bag, {
        'code': 200,
        'consume': [
          {'type': 'item', 'subType': '101001001', 'count': -1},
        ],
      });
      expect((bag['item'] as Map).containsKey('101001001'), isFalse);
    });

    test('consume 带 entityId：整条删（card 类语义）', () {
      final bag = bagWithItem();
      applyBagDelta(bag, {
        'code': 200,
        'consume': [
          {
            'type': 'card',
            'subType': '180100101',
            'entityId': '180100101',
            'count': 1,
          },
        ],
      });
      expect((bag['card'] as Map).containsKey('180100101'), isFalse);
    });

    test('give item：新条目入桶（id = subType）', () {
      final bag = bagWithItem();
      applyBagDelta(bag, {
        'code': 200,
        'give': [
          {'type': 'item', 'subType': '101002001', 'count': 3},
        ],
      });
      final item = (bag['item'] as Map)['101002001'] as Map;
      expect(item['count'], 3);
      expect(item['id'], '101002001');
    });

    test('give item：包里已有同 id → 累加 count（官方 BagVO.addItem）', () {
      final bag = bagWithItem(count: 5);
      applyBagDelta(bag, {
        'code': 200,
        'give': [
          {'type': 'item', 'subType': '101001001', 'count': 3},
        ],
      });
      final item = (bag['item'] as Map)['101001001'] as Map;
      expect(item['count'], 8, reason: '5 + 3，不能整条覆盖成 3');
    });

    test('失败回包不动镜像（中央总闸）', () {
      final bag = bagWithItem();
      final changed = applyBagDelta(bag, {
        'code': 500,
        'consume': [
          {'type': 'item', 'subType': '101001001', 'count': 2},
        ],
      });
      expect(changed, isFalse);
      expect(((bag['item'] as Map)['101001001'] as Map)['count'], 5);
    });

    test('未知桶（pet 等非背包类）跳过并回调 onSkip，不崩', () {
      final bag = bagWithItem();
      final skipped = <String>[];
      final changed = applyBagDelta(
        bag,
        {
          'code': 200,
          'give': [
            {'type': 'pet', 'subType': '1', 'count': 1, 'data': {}},
          ],
        },
        onSkip: skipped.add,
      );
      expect(changed, isFalse);
      expect(skipped, hasLength(1));
      expect(skipped.single, contains('pet'));
    });

    test('无该条目 / 无该桶：安静返回 false', () {
      final bag = <String, Object?>{'item': <String, Object?>{}};
      expect(
        applyBagDelta(bag, {
          'code': 200,
          'consume': [
            {'type': 'item', 'subType': '404', 'count': 1},
          ],
        }),
        isFalse,
      );
      final empty = <String, Object?>{};
      expect(
        applyBagDelta(empty, {
          'code': 200,
          'consume': [
            {'type': 'item', 'subType': '404', 'count': 1},
          ],
        }),
        isFalse,
      );
    });

    test('coin 条目不经背包（货币镜像另走 ticketDeltaOf）', () {
      final bag = bagWithItem();
      final changed = applyBagDelta(bag, {
        'code': 200,
        'consume': [
          {'type': 'coin', 'subType': 'ticket', 'count': 1},
        ],
      });
      expect(changed, isFalse);
    });
  });

  group('applyWarehouseDelta（背包↔仓库互转，官方 WarehouseProxy.as:57-224）', () {
    Map<String, Object?> bagWith({
      int? itemCount,
      int? whCount,
      int? swhCount,
    }) =>
        <String, Object?>{
          if (itemCount != null)
            'item': <String, Object?>{
              '101001001': {
                'id': '101001001',
                'count': itemCount,
                'type': 'item',
              },
            },
          if (whCount != null)
            'warehouseItem': <String, Object?>{
              '101001001': {
                'id': '101001001',
                'count': whCount,
                'type': 'item',
              },
            },
          if (swhCount != null)
            // 超级仓库桶：官方有、我们不提供 → 镜像不消费它的路由。
            'superWareHouseItem': <String, Object?>{
              '101001001': {
                'id': '101001001',
                'count': swhCount,
                'type': 'item',
              },
            },
        };

    test('bagToWarehouse：按请求 itemId/count 背包扣、仓库加', () {
      final bag = bagWith(itemCount: 5, whCount: 2);
      final changed = applyWarehouseDelta(
        bag,
        'scene.recordHandler.bagToWarehouse',
        const {'code': 200},
        request: const {'itemId': '101001001', 'count': 3},
      );
      expect(changed, isTrue);
      expect(((bag['item']! as Map)['101001001']! as Map)['count'], 2);
      expect(((bag['warehouseItem']! as Map)['101001001']! as Map)['count'], 5);
    });

    test('warehouseToBag：反向', () {
      final bag = bagWith(itemCount: 1, whCount: 4);
      applyWarehouseDelta(
        bag,
        'scene.recordHandler.warehouseToBag',
        const {'code': 200},
        request: const {'itemId': '101001001', 'count': 4},
      );
      expect((bag['warehouseItem']! as Map).containsKey('101001001'), isFalse,
          reason: '扣到 0 删除条目');
      expect(((bag['item']! as Map)['101001001']! as Map)['count'], 5);
    });

    test('存入空仓库（桶不存在）→ 建桶', () {
      final bag = bagWith(itemCount: 2);
      applyWarehouseDelta(
        bag,
        'scene.recordHandler.bagToWarehouse',
        const {'code': 200},
        request: const {'itemId': '101001001', 'count': 2},
      );
      expect(((bag['warehouseItem']! as Map)['101001001']! as Map)['count'], 2);
    });

    test('syncBagAndWarehouse：按 moved + operateType 搬（1=入库 / 2=入包）', () {
      final bag = bagWith(itemCount: 3, whCount: 1);
      applyWarehouseDelta(
        bag,
        'scene.recordHandler.syncBagAndWarehouse',
        const {
          'code': 200,
          'operateType': 1,
          'moved': [
            {'id': '101001001', 'count': 3},
          ],
        },
        request: const {'operateType': 1},
      );
      expect((bag['item']! as Map).containsKey('101001001'), isFalse);
      expect(((bag['warehouseItem']! as Map)['101001001']! as Map)['count'], 4);
    });

    test('失败回包不动镜像', () {
      final bag = bagWith(itemCount: 5, whCount: 2);
      final changed = applyWarehouseDelta(
        bag,
        'scene.recordHandler.bagToWarehouse',
        const {'code': 500},
        request: const {'itemId': '101001001', 'count': 3},
      );
      expect(changed, isFalse);
      expect(((bag['item']! as Map)['101001001']! as Map)['count'], 5);
    });

    test('超级仓库那两条路由我们不发 → 镜像也不消费', () {
      final bag = bagWith(itemCount: 5, swhCount: 2);
      expect(
        applyWarehouseDelta(bag, 'scene.recordHandler.bagToSuperWarehouse',
            const {'code': 200},
            request: const {'itemId': '101001001', 'count': 1}),
        isFalse,
      );
      expect(
        applyWarehouseDelta(bag, 'scene.recordHandler.superWarehouseToBag',
            const {'code': 200},
            request: const {'itemId': '101001001', 'count': 1}),
        isFalse,
      );
      expect(((bag['item']! as Map)['101001001']! as Map)['count'], 5);
    });
  });

  group('applyLockDelta（锁定回包 → 条目 lock，BagMediator.as:85-95）', () {
    test('回包 equip 非 0 → 条目 lock = 1', () {
      final bag = <String, Object?>{
        'equip': <String, Object?>{
          'E-1': {'id': 301001001, 'entityId': 'E-1', 'lock': 0},
        },
      };
      final changed = applyLockDelta(
        bag,
        const {'code': 200, 'equip': 1},
        type: 'equipment',
        entityId: 'E-1',
      );
      expect(changed, isTrue);
      expect(((bag['equip']! as Map)['E-1']! as Map)['lock'], 1);
    });

    test('回包 equip 是布尔 true（服务端原样下发）→ 条目 lock = 1', () {
      final bag = <String, Object?>{
        'equip': <String, Object?>{
          'E-1': {'id': 301001001, 'entityId': 'E-1', 'lock': 0},
        },
      };
      final changed = applyLockDelta(
        bag,
        const {'code': 200, 'equip': true},
        type: 'equipment',
        entityId: 'E-1',
      );
      expect(changed, isTrue,
          reason: '官方 BagMediator 直接把 equip 喂给 Prop.checkLock（int），'
              'AS3 会把 true 转成 1；asInt(true) 会读成 0 → 锁图标反了');
      expect(((bag['equip']! as Map)['E-1']! as Map)['lock'], 1);
    });

    test('回包 equip 是字符串 "1" → 条目 lock = 1', () {
      final bag = <String, Object?>{
        'equip': <String, Object?>{
          'E-1': {'id': 301001001, 'entityId': 'E-1', 'lock': 0},
        },
      };
      expect(
        applyLockDelta(bag, const {'code': 200, 'equip': '1'},
            type: 'equipment', entityId: 'E-1'),
        isTrue,
      );
      expect(((bag['equip']! as Map)['E-1']! as Map)['lock'], 1);
    });

    test('回包 equip 是布尔 false → 条目 lock = 0（解锁）', () {
      final bag = <String, Object?>{
        'equip': <String, Object?>{
          'E-1': {'id': 301001001, 'entityId': 'E-1', 'lock': 1},
        },
      };
      expect(
        applyLockDelta(bag, const {'code': 200, 'equip': false},
            type: 'equipment', entityId: 'E-1'),
        isTrue,
      );
      expect(((bag['equip']! as Map)['E-1']! as Map)['lock'], 0);
    });

    test('回包 equip 是对象 {entityId, lock:1} → 锁定（官方 BagView.checkLock）', () {
      final bag = <String, Object?>{
        'equip': <String, Object?>{
          'E-1': {'id': 301001001, 'entityId': 'E-1', 'lock': 0},
        },
      };
      expect(
        applyLockDelta(
          bag,
          const {
            'code': 200,
            'equip': {'entityId': 'E-1', 'lock': 1},
          },
          type: 'equipment',
          entityId: 'E-1',
        ),
        isTrue,
      );
      expect(((bag['equip']! as Map)['E-1']! as Map)['lock'], 1);
    });

    test('回包 equip 是对象 {entityId, lock:0} → 解锁', () {
      final bag = <String, Object?>{
        'equip': <String, Object?>{
          'E-1': {'id': 301001001, 'entityId': 'E-1', 'lock': 1},
        },
      };
      expect(
        applyLockDelta(
          bag,
          const {
            'code': 200,
            'equip': {'entityId': 'E-1', 'lock': 0},
          },
          type: 'equipment',
          entityId: 'E-1',
        ),
        isTrue,
      );
      expect(((bag['equip']! as Map)['E-1']! as Map)['lock'], 0);
    });

    test('回包对象自带 entityId → 请求没带也能命中', () {
      final bag = <String, Object?>{
        'equip': <String, Object?>{
          'E-1': {'id': 301001001, 'entityId': 'E-1', 'lock': 0},
        },
      };
      expect(
        applyLockDelta(
          bag,
          const {
            'code': 200,
            'equip': {'entityId': 'E-1', 'lock': true},
          },
          type: 'equipment',
          entityId: null,
        ),
        isTrue,
      );
      expect(((bag['equip']! as Map)['E-1']! as Map)['lock'], 1);
    });

    test('无 equip 字段 / entityId 缺失 → 不改', () {
      final bag = <String, Object?>{
        'equip': <String, Object?>{
          'E-1': {'id': 301001001, 'entityId': 'E-1', 'lock': 0},
        },
      };
      expect(
        applyLockDelta(bag, const {'code': 200}, type: 'equipment', entityId: 'E-1'),
        isFalse,
      );
      expect(
        applyLockDelta(bag, const {'code': 200, 'equip': 1},
            type: 'equipment', entityId: null),
        isFalse,
      );
    });
  });

  group('applySellDelta（出售回包顶层 id/count/type，SellItemCmd.as:57-81）', () {
    Map<String, Object?> bagWith({int itemCount = 5}) => <String, Object?>{
          'item': <String, Object?>{
            '101001001': {'id': '101001001', 'count': itemCount, 'type': 'item'},
          },
          'card': <String, Object?>{
            'C-9': {'entityId': 'C-9', 'id': 180100101, 'level': 1},
          },
        };

    test('item：按 id 扣 count（回包顶层 {id,count,type}）', () {
      final bag = bagWith();
      final changed = applySellDelta(bag, kSellObjectRoute, <String, Object?>{
        'code': 200,
        'id': '101001001',
        'count': 2,
        'type': 'item',
      });
      expect(changed, isTrue);
      expect(((bag['item']! as Map)['101001001']! as Map)['count'], 3);
    });

    test('item：扣到 0 → 删条目（官方 removeItemById）', () {
      final bag = bagWith(itemCount: 2);
      applySellDelta(bag, kSellObjectRoute, <String, Object?>{
        'code': 200,
        'id': '101001001',
        'count': 2,
        'type': 'item',
      });
      expect((bag['item']! as Map).containsKey('101001001'), isFalse);
    });

    test('非 item：回包 id = entityId → 整条删（官方 removeItemByEntityId）', () {
      final bag = bagWith();
      final changed = applySellDelta(bag, kSellObjectRoute, <String, Object?>{
        'code': 200,
        'id': 'C-9',
        'count': 1,
        'type': 'card',
      });
      expect(changed, isTrue);
      expect((bag['card']! as Map).containsKey('C-9'), isFalse);
    });

    test('路由不符 / 失败回包 / 形状不全 / 无该条目 → 不改（不猜）', () {
      final bag = bagWith();
      expect(
        applySellDelta(bag, 'scene.itemHandler.useItem',
            const {'code': 200, 'id': '101001001', 'count': 2, 'type': 'item'}),
        isFalse,
        reason: '只消费出售路由，别的路由回包形状可能撞车',
      );
      expect(
        applySellDelta(bag, kSellObjectRoute,
            const {'code': 500, 'id': '101001001', 'count': 2, 'type': 'item'}),
        isFalse,
      );
      expect(applySellDelta(bag, kSellObjectRoute, const {'code': 200}), isFalse);
      expect(
        applySellDelta(bag, kSellObjectRoute,
            const {'code': 200, 'id': '404', 'count': 1, 'type': 'item'}),
        isFalse,
      );
      expect(((bag['item']! as Map)['101001001']! as Map)['count'], 5);
    });
  });

  group('applyCoinDelta（存档镜像的货币增量，官方 updateMoney）', () {
    test('consume 扣 / give 加；返回是否有变更', () {
      final info = <String, Object?>{'ticket': 100, 'spirit': 10};
      final changed = applyCoinDelta(info, {
        'code': 200,
        'consume': [
          {'type': 'coin', 'subType': 'ticket', 'count': 30},
        ],
        'give': [
          {'type': 'coin', 'subType': 'spirit', 'count': 2},
        ],
      });
      expect(changed, isTrue);
      expect(info['ticket'], 70);
      expect(info['spirit'], 12);
    });

    test('字段缺失按 0、字符串数值也认（服务端把数字下发成字符串）', () {
      final info = <String, Object?>{'energy': '50'};
      applyCoinDelta(info, {
        'code': 200,
        'consume': [
          {'type': 'coin', 'subType': 'energy', 'count': '20'},
        ],
      });
      expect(info['energy'], 30);
      // 镜像里本来没有 `yuanbao`（缺失字段）→ 从 0 起算。
      applyCoinDelta(info, {
        'code': 200,
        'give': [
          {'type': 'coin', 'subType': 'yuanbao', 'count': 5},
        ],
      });
      expect(info['yuanbao'], 5);
    });

    test('未收录子类 / 空 subType / count=0 → 不动、返回 false（跑后 entry 兜底）', () {
      final info = <String, Object?>{'ticket': 1, 'unionMoney': 5};
      expect(
        applyCoinDelta(info, {
          'code': 200,
          'give': [
            {'type': 'coin', 'subType': 'unionMoney', 'count': 9},
          ],
        }),
        isFalse,
        reason: '未收录的货币不猜，靠跑后 entry 回填',
      );
      expect(
        applyCoinDelta(info, {
          'code': 200,
          'give': [
            {'type': 'coin', 'subType': '', 'count': 9},
          ],
        }),
        isFalse,
      );
      expect(
        applyCoinDelta(info, {
          'code': 200,
          'give': [
            {'type': 'coin', 'subType': 'ticket', 'count': 0},
          ],
        }),
        isFalse,
        reason: 'count=0 = 无变化',
      );
      expect(info['unionMoney'], 5);
      expect(info['ticket'], 1);
    });

    test('失败回包（code != 200）/ 无 code / 非法元素 → 一律不动', () {
      final info = <String, Object?>{'energy': 7};
      expect(
        applyCoinDelta(info, {
          'code': 500,
          'consume': [
            {'type': 'coin', 'subType': 'energy', 'count': 3},
          ],
        }),
        isFalse,
      );
      expect(
        applyCoinDelta(info, {
          'consume': [
            {'type': 'coin', 'subType': 'energy', 'count': 3},
          ],
        }),
        isFalse,
        reason: '无 code = 中央总闸丢弃',
      );
      expect(
        applyCoinDelta(info, {
          'code': 200,
          'consume': <Object?>[null, 'nope'],
        }),
        isFalse,
        reason: '元素不是对象 → 跳过',
      );
      expect(info['energy'], 7);
    });
  });

  // 卡牌道具（`isConsume == 2`）走**独立袋** `cardItem`（官方
  // `addItemByObj` 的 `ITEM_CARD` 分支，`BagModelManager.as:416-419`）。
  // 以前一律按 `bag.item` 处理 → 占材料格、显示成材料、还能「存入仓库」
  // （官方客户端从不发那条 `bagToWarehouse`，2026-11-09 用户报）。
  group('applyBagDelta 卡牌道具分袋（isConsume == 2 → cardItem）', () {
    Map<String, Object?> cardBag() => <String, Object?>{
      'itemBagMax': 60,
      'consumablesBagMax': 60,
      'item': <String, Object?>{},
    };

    test('give 卡牌道具 → 进 cardItem（袋不存在时建桶），item 桶不动', () {
      final bag = cardBag();
      final changed = applyBagDelta(bag, {
        'code': 200,
        'give': [
          {'type': 'item', 'subType': '109901001', 'count': 2, 'isConsume': 2},
        ],
      });
      expect(changed, isTrue);
      final card = bag['cardItem'] as Map;
      expect((card['109901001'] as Map)['count'], 2);
      expect((bag['item'] as Map).containsKey('109901001'), isFalse,
          reason: '卡牌道具不该再落进材料桶');
    });

    test('give 材料 / 消耗品 → 仍进 item（回归：没被分袋抢走）', () {
      final bag = cardBag();
      applyBagDelta(bag, {
        'code': 200,
        'give': [
          {'type': 'item', 'subType': '101001001', 'count': 1, 'isConsume': 0},
          {'type': 'item', 'subType': '101005004', 'count': 1, 'isConsume': 1},
        ],
      });
      expect((bag['item'] as Map).length, 2);
      expect(bag.containsKey('cardItem'), isFalse, reason: '没卡牌道具就不建桶');
    });

    test('旧数据迁移：item 桶里已有同 id → 数量搬到 cardItem，旧位置清掉', () {
      final bag = cardBag();
      (bag['item'] as Map)['109901001'] = <String, Object?>{
        'id': '109901001',
        'count': 3,
        'type': 'item',
        'isConsume': 2,
      };
      applyBagDelta(bag, {
        'code': 200,
        'give': [
          {'type': 'item', 'subType': '109901001', 'count': 2, 'isConsume': 2},
        ],
      });
      expect(((bag['cardItem'] as Map)['109901001'] as Map)['count'], 5,
          reason: '3（旧位置）+ 2（新给的）');
      expect((bag['item'] as Map).containsKey('109901001'), isFalse);
    });

    test('consume 卡牌道具 → 从 cardItem 扣 count', () {
      final bag = cardBag();
      bag['cardItem'] = <String, Object?>{
        '109901001': <String, Object?>{'id': '109901001', 'count': 4},
      };
      applyBagDelta(bag, {
        'code': 200,
        'consume': [
          {'type': 'item', 'subType': '109901001', 'count': 4, 'isConsume': 2},
        ],
      });
      expect((bag['cardItem'] as Map).containsKey('109901001'), isFalse);
    });

    test('旧数据迁移：bag.item 是 List 形态也要认（真服两种都见过）', () {
      final bag = cardBag();
      bag['item'] = <Object?>[
        <String, Object?>{'id': '109901001', 'count': 3, 'isConsume': 2},
        <String, Object?>{'id': '101001001', 'count': 1, 'isConsume': 0},
      ];
      applyBagDelta(bag, {
        'code': 200,
        'give': [
          {'type': 'item', 'subType': '109901001', 'count': 2, 'isConsume': 2},
        ],
      });
      expect(((bag['cardItem'] as Map)['109901001'] as Map)['count'], 5);
      final rest = bag['item'] as List;
      expect(rest, hasLength(1), reason: '卡牌那条被摘走，材料那条留着');
      expect('${(rest.single as Map)['id']}', '101001001');
    });

    test('consume 时卡牌袋里没有、旧位置有 → 从 item 扣（不留双份）', () {      final bag = cardBag();
      (bag['item'] as Map)['109901001'] = <String, Object?>{
        'id': '109901001',
        'count': 1,
      };
      applyBagDelta(bag, {
        'code': 200,
        'consume': [
          {'type': 'item', 'subType': '109901001', 'count': 1, 'isConsume': 2},
        ],
      });
      expect((bag['item'] as Map).containsKey('109901001'), isFalse);
    });
  });

  // 云梯落点奖励放在 `operate[].give`（官方 `CloudLadderProxy.startBack`
  // 逐条发 `CMD_GIVE_ITEM`）——和顶层 `give` 走同一条入账路，不能漏。
  group('operate[].give 与顶层 give 同样入账（云梯落点奖励）', () {
    test('背包：operate 里的 item 也入桶', () {
      final bag = <String, Object?>{
        'item': <String, Object?>{
          '101001001': {'id': '101001001', 'count': 1, 'type': 'item'},
        },
      };
      final changed = applyBagDelta(bag, {
        'code': 200,
        'operate': [
          {
            'start': 3,
            'endPos': 4,
            'give': [
              {'type': 'item', 'subType': '101001001', 'count': 2},
            ],
          },
        ],
      });
      expect(changed, isTrue);
      expect(((bag['item'] as Map)['101001001'] as Map)['count'], 3);
    });

    test('货币：operate 里的 coin 也记账', () {
      final info = <String, Object?>{'spirit': 10};
      final changed = applyCoinDelta(info, {
        'code': 200,
        'operate': [
          {
            'give': [
              {'type': 'coin', 'subType': 'spirit', 'count': 5},
            ],
          },
        ],
      });
      expect(changed, isTrue);
      expect(info['spirit'], 15);
    });
  });
}
