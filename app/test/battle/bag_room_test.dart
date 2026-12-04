import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/battle/bag.dart';

/// 背包容量查询 —— **官方同构**（`BagModelManager.as:743-844`）。
///
/// 存档里的 `info.bag.item` 是**合并桶**（材料 + 消耗品混在一起），
/// 官方客户端按 `PropVo.isConsume` 拆成两个背包，各比各的容量：
/// * 材料袋 `itemBagMax`（`commonItemsBag`，官方提示 420「材料背包需要预留num个空格子」）
/// * 消耗品袋 `consumablesBagMax`（`useItemsBag`，官方提示 419）
///
/// 关键：**条数不能直接和单个容量比大小**（2026-10-13 踩过：合并 67 条 vs 普通容量 48
/// → 假「超 19 格」）。
void main() {
  const reward = '50511037'; // 黄菊（`ClimbHigh.itemId`）→ 材料
  const mat2 = '101000002'; // 材料
  const potion = '101014002'; // 消耗品
  const potion2 = '101014001'; // 消耗品

  final propTable = <String, Object?>{
    reward: <String, Object?>{'id': 50511037, 'isConsume': 0, 'name': '黄菊'},
    mat2: <String, Object?>{'id': 101000002, 'isConsume': 0, 'name': '材料甲'},
    potion: <String, Object?>{'id': 101014002, 'isConsume': 1, 'name': '血瓶'},
    potion2: <String, Object?>{'id': 101014001, 'isConsume': 1, 'name': '蓝瓶'},
  };

  BagClass? classOf(String id) => bagClassOf(propTable, id);

  Map<String, Object?> info({
    int commonMax = 48,
    int consumeMax = 25,
    List<String> common = const <String>[],
    List<String> consume = const <String>[],
    bool withBag = true,
    bool withCaps = true,
  }) {
    if (!withBag) return <String, Object?>{};
    final item = <String, Object?>{};
    for (final id in common) {
      item[id] = <String, Object?>{'count': 3};
    }
    for (final id in consume) {
      item[id] = <String, Object?>{'count': 3};
    }
    return <String, Object?>{
      'bag': <String, Object?>{
        if (withCaps) 'itemBagMax': commonMax,
        if (withCaps) 'consumablesBagMax': consumeMax,
        'item': item,
      },
    };
  }

  group('道具属于哪个背包（官方 PropVo.isConsume）', () {
    test('isConsume=0 → 材料袋；=1 → 消耗品袋', () {
      expect(classOf(reward), BagClass.material);
      expect(classOf(potion), BagClass.consume);
    });

    test('查不到 / 表缺失 → null（不猜）', () {
      expect(classOf('99999999'), isNull);
      expect(bagClassOf(null, reward), isNull);
      expect(bagClassOf(<String, Object?>{}, reward), isNull);
    });

    test('带等级后缀 `<id>_<step>`（Fairy/Wing 类）→ 剥后缀再查', () {
      final t = <String, Object?>{
        '190010001': <String, Object?>{'id': 190010001, 'isConsume': 0},
      };
      expect(bagClassOf(t, '190010001_3'), BagClass.material);
      expect(bagClassOf(t, '190010001'), BagClass.material);
    });
  });

  group('占用 / 上限（官方 BagVO.hasEmptyNum = itemMax − 条数）', () {
    test('合并桶按类拆开数', () {
      final u = bagUsage(
        info(common: <String>[reward, mat2], consume: <String>[potion]),
        classOf: classOf,
      );
      expect(u, isNotNull);
      expect(u!.material.used, 2);
      expect(u.material.max, 48);
      expect(u.material.free, 46);
      expect(u.consume.used, 1);
      expect(u.consume.max, 25);
      expect(u.consume.free, 24);
    });

    test('拿不到 bag / 缺容量 → null（判断不了就别判）', () {
      expect(bagUsage(info(withBag: false), classOf: classOf), isNull);
      expect(bagUsage(info(withCaps: false), classOf: classOf), isNull);
      expect(bagUsage(null, classOf: classOf), isNull);
    });

    test('桶里有认不出的 id → 整组 null（不猜它是哪类）', () {
      final inf = info(common: <String>[mat2]);
      ((inf['bag']! as Map)['item']! as Map)['88888888'] =
          <String, Object?>{'count': 1};
      expect(bagUsage(inf, classOf: classOf), isNull);
    });

    test('**存档条目自带的 `isConsume` 优先**（官方读的就是它，不是查表）', () {
      final inf = info(common: <String>[mat2]);
      // 存档说它是消耗品、Prop 表说材料 → 以存档为准（官方 `initItemBag` 口径）。
      ((inf['bag']! as Map)['item']! as Map)[mat2] =
          <String, Object?>{'count': 3, 'isConsume': 1};
      final u = bagUsage(inf, classOf: classOf);
      expect(u!.consume.used, 1, reason: '按存档字段归到消耗品袋');
      expect(u.material.used, 0);
    });

    test('条目没带 `isConsume` → 回落 Prop 表', () {
      final u = bagUsage(info(common: <String>[mat2]), classOf: classOf);
      expect(u!.material.used, 1);
    });
  });

  group('放得下吗（官方 getHasEmptyByItemIds 同构）', () {
    test('材料袋还有空位 → ok', () {
      final r = bagRoomFor(
        info(commonMax: 2, common: <String>[mat2]),
        <String>[reward],
        classOf: classOf,
      );
      expect(r!.ok, isTrue);
      expect(r.reason, isEmpty);
    });

    test('奖励**已在包里** → 会堆叠，不占新格 → ok', () {
      final r = bagRoomFor(
        info(commonMax: 1, common: <String>[reward]),
        <String>[reward],
        classOf: classOf,
      );
      expect(r!.ok, isTrue);
    });

    test('材料袋满 + 奖励不在包里 → 不 ok，**官方文案**', () {
      final r = bagRoomFor(
        info(commonMax: 1, common: <String>[mat2]),
        <String>[reward],
        classOf: classOf,
      );
      expect(r!.ok, isFalse);
      expect(r.reason, '材料背包需要预留1个空格子');
      expect(r.material.free, 0);
    });

    test('消耗品袋满 → 文案说的是「消耗品背包」', () {
      final r = bagRoomFor(
        info(consumeMax: 1, consume: <String>[potion2]),
        <String>[potion],
        classOf: classOf,
      );
      expect(r!.ok, isFalse);
      expect(r.reason, '消耗品背包需要预留1个空格子');
    });

    test('两个都不够 → 两句拼一起（官方同款，空格分隔）', () {
      final r = bagRoomFor(
        info(
          commonMax: 1,
          consumeMax: 1,
          common: <String>[mat2],
          consume: <String>[potion2],
        ),
        <String>[reward, potion],
        classOf: classOf,
      );
      expect(r!.ok, isFalse);
      // 官方顺序：先 419（消耗品）后 420（材料），`BagModelManager.as:833-842`。
      expect(r.reason, '消耗品背包需要预留1个空格子 材料背包需要预留1个空格子');
    });

    test('要两件、只差一格 → 预留数按需要量算（官方 _loc2_ = 需要数）', () {
      final r = bagRoomFor(
        info(commonMax: 1, common: <String>[mat2]),
        <String>[reward, '50511038'],
        classOf: (id) => id == '50511038' ? BagClass.material : classOf(id),
      );
      expect(r!.ok, isFalse);
      expect(r.reason, '材料背包需要预留2个空格子');
    });

    test('判断不了 → null（拿不到 bag / 缺 Prop 表 / 请求里有查不到的 id）', () {
      expect(bagRoomFor(null, <String>[reward], classOf: classOf), isNull);
      expect(bagRoomFor(info(), <String>[reward], classOf: (id) => null), isNull);
      expect(
        bagRoomFor(info(), <String>[reward, '99999999'], classOf: classOf),
        isNull,
      );
    });
  });
}