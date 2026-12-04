import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/core/logger.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/tasks/service/executability_engine.dart';
import 'package:zm5/tasks/task.dart';
import 'package:zm5/tasks/treasure_shop.dart';

/// 藏宝洞商店（官方「藏宝商店」）：`Shop` 表 `type==8`，购买 `scene.shopHandler.buy`。

const Map<String, Object?> _props = <String, Object?>{
  '101029001': <String, Object?>{'name': '乾金玉'},
  '101098010': <String, Object?>{'name': '瑶池妖幡卷一'},
  '101097013': <String, Object?>{'name': '瑶池宝袋'},
  '101016016': <String, Object?>{'name': '仙玉土'},
};

Map<String, Object?> _shop({
  int type = 8,
  int showLevel = 1,
  int week = 268435455,
  int purchase = 268435455,
  int day = 268435455,
  String shelf = '-1',
  String under = '-1',
}) => <String, Object?>{
      'type': type,
      'showLevel': showLevel,
      'shelfTime': shelf,
      'underTime': under,
      'visibleAfterDungeonId': 268435455,
      'hideAfterDungeonId': 268435455,
      'weekPurchaseMaxNum': week,
      'purchaseMaxNum': purchase,
      'dayPurchaseMaxNum': day,
    };

/// 三条可自动兑换 + 一条点券档（必须被跳过）。
final Map<String, Object?> _shopTable = <String, Object?>{
  '8001': <String, Object?>{
    ..._shop(day: 5),
    'id': 8001,
    'name': '瑶池妖幡卷一(日限)',
    'sell_type': 'item',
    'sell_subType': '101098010',
    'sell_count': 1,
    'consume_type': 'coin',
    'consume_subType': 'fairyMoney',
    'consume_count': 40,
  },
  '8003': <String, Object?>{
    ..._shop(purchase: 20),
    'id': 8003,
    'name': '瑶池妖幡卷一',
    'sell_type': 'item',
    'sell_subType': '101098010',
    'sell_count': 1,
    'consume_type': 'coin',
    'consume_subType': 'spirit',
    'consume_count': 500,
  },
  '8007': <String, Object?>{
    ..._shop(week: 2),
    'id': 8007,
    'name': '万能强化石(周限)',
    'sell_type': 'item',
    'sell_subType': '101097013',
    'sell_count': 2,
    'consume_type': 'item',
    'consume_subType': '101029001',
    'consume_count': 10,
  },
  '9001': <String, Object?>{
    ..._shop(),
    'id': 9001,
    'name': '点券礼包',
    'sell_type': 'item',
    'sell_subType': '101016016',
    'sell_count': 1,
    'consume_type': 'coin',
    'consume_subType': 'ticket',
    'consume_count': 100,
  },
};

Object? _tables(String t) => switch (t) {
      'Shop' => _shopTable,
      'Prop' => _props,
      _ => null,
    };

Map<String, Object?> _info({
  int spirit = 10000,
  int fairyMoney = 100,
  int item = 50,
  Map<String, Object?>? week,
  Map<String, Object?>? day,
  Map<String, Object?>? forever,
}) => <String, Object?>{
      'spirit': spirit,
      'fairyMoney': fairyMoney,
      'everyWeekSetting': <String, Object?>{'shopBuyCount': week ?? <String, Object?>{}},
      'everyDaySetting': <String, Object?>{'shopBuyCount': day ?? <String, Object?>{}},
      'shop': forever ?? <String, Object?>{},
      'bag': <String, Object?>{
        'item': <String, Object?>{
          '101029001': <String, Object?>{'count': item},
        },
      },
    };

int? _bagCount(String id, Map<String, Object?> info) {
  final bag = info['bag'];
  final item = bag is Map ? bag['item'] : null;
  final row = item is Map ? item[id] : null;
  return row is Map ? (row['count'] as num?)?.toInt() : null;
}

String _name(String id) {
  final row = _props[id];
  final name = row is Map ? '${row['name'] ?? ''}' : '';
  return name.isEmpty ? id : name;
}

DailyContext _ctx(
  Map<String, Object?> info, {
  Map<int, int> passedLevels = const <int, int>{},
}) => DailyContext(
  slot: SlotInfo(index: 0),
  serverTime: DateTime(2026, 11, 10, 12),
  catalog: FunctionOpenCatalog(),
  questMap: const <int, dynamic>{},
  passedLevels: passedLevels,
  monthCardData: null,
  liveness: 0,
  roleLevel: 90,
  rawInfo: info,
  tables: _tables,
  bagCount: (id) => _bagCount(id, info),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final engine = ExecutabilityEngine(FunctionOpenCatalog());
  final info = getDailyTaskInfo('treasure_shop')!;

  group('藏宝洞商店 · 商品口径', () {
    test('只留 item / 灵魂 / 仙魄；点券档跳过', () {
      final offers = treasureShopOffers(
        tables: _tables,
        info: _info(),
        now: DateTime(2026, 11, 10),
        passedLevels: const <int, int>{},
        roleLevel: 90,
        bagCount: (id) => 50,
      );
      expect(offers.map((o) => o.id), <int>[8001, 8003, 8007]);
    });

    test('已购次数三级取：week → day → info.shop', () {
      final offers = treasureShopOffers(
        tables: _tables,
        info: _info(
          week: <String, Object?>{'8007': <String, Object?>{'buyCount': 1}},
          day: <String, Object?>{'8001': <String, Object?>{'buyCount': 2}},
          forever: <String, Object?>{'8003': <String, Object?>{'buyCount': 3}},
        ),
        now: DateTime(2026, 11, 10),
        passedLevels: const <int, int>{},
        roleLevel: 90,
        bagCount: (id) => 50,
      );
      final byId = <int, TreasureShopOffer>{for (final o in offers) o.id: o};
      expect(byId[8007]!.used, 1);
      expect(byId[8007]!.remaining, 1); // week 2 − 1
      expect(byId[8001]!.used, 2);
      expect(byId[8001]!.remaining, 3); // day 5 − 2
      expect(byId[8003]!.used, 3);
      expect(byId[8003]!.remaining, 17); // purchase 20 − 3
    });

    test('参数解析：勾选 id 集合；新形态 true / 老形态数量都认；没配 = 空', () {
      expect(treasureShopEntriesOf(const <String, Object?>{}), isEmpty);
      expect(
        treasureShopEntriesOf(const <String, Object?>{
          'entries': <String, Object?>{'8003': 2, '8007': 1},
        }),
        <int>{8003, 8007},
      );
      expect(
        treasureShopEntriesOf(const <String, Object?>{
          'entries': <String, Object?>{'8003': true, '8007': false},
        }),
        <int>{8003},
      );
    });
  });

  group('藏宝洞商店 · 四态', () {
    test('🟢 可执行「N 项可换」', () {
      final r = engine.evaluate(info, _ctx(_info()));
      expect(r.stateWord, '可执行');
      expect(r.suffix, '3 项可换');
    });

    test('🟡 待完成「乾金玉不足（需 10）」', () {
      final r = engine.evaluate(
        info,
        _ctx(_info(spirit: 0, fairyMoney: 0, item: 0)),
      );
      expect(r.stateWord, '待完成');
      expect(r.suffix, '乾金玉不足（需 10）');
    });

    test('🔵 已完成「今日已换完」', () {
      final r = engine.evaluate(
        info,
        _ctx(_info(
          week: <String, Object?>{'8007': <String, Object?>{'buyCount': 2}},
          day: <String, Object?>{'8001': <String, Object?>{'buyCount': 5}},
          forever: <String, Object?>{'8003': <String, Object?>{'buyCount': 20}},
        )),
      );
      expect(r.stateWord, '已完成');
      expect(r.suffix, '今日已换完');
    });

    test('🔴 不可执行「没有可换的」：等级不够', () {
      final table = <String, Object?>{
        for (final e in _shopTable.entries)
          e.key: <String, Object?>{
            ...(e.value! as Map),
            'showLevel': 100,
          },
      };
      final ctx = DailyContext(
        slot: SlotInfo(index: 0),
        serverTime: DateTime(2026, 11, 10, 12),
        catalog: FunctionOpenCatalog(),
        questMap: const <int, dynamic>{},
        passedLevels: const <int, int>{},
        monthCardData: null,
        liveness: 0,
        roleLevel: 90,
        rawInfo: _info(),
        tables: (t) => t == 'Shop' ? table : _tables(t),
        bagCount: (id) => 50,
      );
      final r = engine.evaluate(info, ctx);
      expect(r.stateWord, '不可执行');
      expect(r.suffix, '没有可换的');
    });
  });

  group('藏宝洞商店 · 执行', () {
    test('按勾选换到余额/限购完：日志写清买到什么', () async {
      final calls = <(String, Map)>[];
      // 8003 灵魂只够 2 次（每次 500）；8007 周限 2、已购 1 → 还能买 1 次。
      final d = _ctx(_info(
        spirit: 1000,
        week: <String, Object?>{'8007': <String, Object?>{'buyCount': 1}},
      ));
      final ctx = TaskContext(
        onRequest: (route, body) async {
          calls.add((route, (body as Map).cast<String, Object?>()));
          return <String, Object?>{'code': 200};
        },
        log: Logger()..minLevel = LogLevel.error,
        params: const <String, Object?>{
          'entries': <String, Object?>{'8003': true, '8007': true},
        },
        daily: d,
        tables: _tables,
        bagCount: (id) => _bagCount(id, _info(item: 50)),
        itemName: _name,
      );
      final res = await TreasureShopTask().run(ctx);
      expect(res.ok, isTrue, reason: res.message);
      // 批量：每条只发一次 buy，count 直接是该条能买的数量。
      expect(calls.map((c) => c.$1), <String>[
        'scene.shopHandler.buy',
        'scene.shopHandler.buy',
      ]);
      expect(calls.map((c) => c.$2['shopId']), <int>[8003, 8007]);
      expect(calls.map((c) => c.$2['count']), <int>[2, 1]);
      expect(res.message, contains('兑换 3 次'));
      expect(res.message, contains('瑶池妖幡卷一×2'));
      expect(res.message, contains('瑶池宝袋×2'));
    });

    test('被拒只停这一条：后一条照买，收尾报失败', () async {
      final calls = <(String, Map)>[];
      final ctx = TaskContext(
        onRequest: (route, body) async {
          final b = (body as Map).cast<String, Object?>();
          calls.add((route, b));
          if (b['shopId'] == 8003) {
            return <String, Object?>{'code': 500, 'error': '商品已下架'};
          }
          return <String, Object?>{'code': 200};
        },
        log: Logger()..minLevel = LogLevel.error,
        params: const <String, Object?>{
          'entries': <String, Object?>{'8003': true, '8007': true},
        },
        daily: _ctx(_info()),
        tables: _tables,
        bagCount: (id) => _bagCount(id, _info(item: 50)),
        itemName: _name,
      );
      final res = await TreasureShopTask().run(ctx);
      // 8003 一次批量 count=20 被拒；8007 一次批量 count=2 成功。
      expect(calls.map((c) => c.$2['shopId']), <int>[8003, 8007]);
      expect(calls.map((c) => c.$2['count']), <int>[20, 2]);
      expect(res.ok, isFalse);
      expect(res.message, contains('瑶池宝袋×4'));
    });
  });
}
