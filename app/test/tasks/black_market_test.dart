import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/core/logger.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/tasks/black_market.dart';
import 'package:zm5/tasks/task.dart';

/// 黑市（批次 2 #3）：买灵魂档 + 只用免费刷新（`docs/archive/DAILY-PLAN.md` §6.3）。
void main() {
  final active = ActivityEntry(
    id: 1951,
    name: '黑市活动',
    shelfTime: '2026/01/01 00:00:00',
    underTime: '2026/12/31 23:59:59',
    weekDay: '0;1;2;3;4;5;6',
    posName: '',
  );

  final spirit1 = <Object?, Object?>{
    'consume_subType': 'spirit',
    'consume_count': '20000',
    'sell_subType': '101026001',
    'sell_count': '5',
  };
  final spiritA = <Object?, Object?>{
    'consume_subType': 'spirit',
    'consume_count': '1000',
  };
  final ticket = <Object?, Object?>{
    'consume_subType': 'ticket',
    'consume_count': '100',
  };

  DailyContext daily({
    required FunctionOpenCatalogBase catalog,
    int spirit = 0,
    int vipLevel = 0,
  }) =>
      DailyContext(
        slot: SlotInfo(index: 0),
        serverTime: DateTime(2026, 6, 1, 12),
        catalog: catalog,
        questMap: const <int, dynamic>{},
        passedLevels: null,
        monthCardData: null,
        liveness: 0,
        vipLevel: vipLevel,
        spirit: spirit,
      );

  Future<(TaskResult, List<(String, Object?)>)> run({
    required Object? Function(String) tables,
    required Map<String, Object?> Function(String route) response,
    required FunctionOpenCatalogBase catalog,
    int spirit = 0,
    int vipLevel = 0,
    String? Function(String)? itemName,
  }) async {
    final calls = <(String, Object?)>[];
    final ctx = TaskContext(
      onRequest: (route, body) async {
        calls.add((route, body));
        return response(route);
      },
      log: Logger()..minLevel = LogLevel.error,
      daily: daily(catalog: catalog, spirit: spirit, vipLevel: vipLevel),
      tables: tables,
      itemName: itemName,
    );
    final res = await BlackMarketTask().run(ctx);
    return (res, calls);
  }

  Map<String, Object?> ok(Map<String, Object?> bmData,
          [Map<String, Object?> ed = const {}]) =>
      <String, Object?>{
        'code': 200,
        'blackMarket': <String, Object?>{'data': bmData},
        'everyDaySetting': ed,
      };

  test('非活动：用 BlackMarket 表 + 无后缀；买下灵魂档、不刷新', () async {
    final (res, calls) = await run(
      catalog: _Catalog(), // getActivity → null = 非活动
      tables: (t) => switch (t) {
            // `Common` 是**单行表**：真表形状是 `{"1": {...}}`，字段在 `"1"` 行里。
            // 以前这里 stub 成扁平形状，把「读表少下一层」的 bug 完美掩盖了（W-01）。
            'Common' => <String, Object?>{
              '1': <String, Object?>{'blackMarketActivityId': '1951'},
            },
            'VIP' => <String, Object?>{'0': <String, Object?>{'freeblackMarketNum': 0}},
            'BlackMarket' => <String, Object?>{'201001': spirit1},
            _ => null,
          },
      response: (r) => switch (r) {
            'scene.shopHandler.getBlackMarket' =>
              ok(<String, Object?>{'201001': 0}),
            'scene.shopHandler.buyBlackMarket' =>
              ok(<String, Object?>{'201001': 1}),
            _ => <String, Object?>{'code': 200},
          },
      spirit: 100000,
      itemName: (id) => id == '101026001' ? '宝石结晶' : null,
    );
    expect(res.ok, isTrue, reason: res.message);
    expect(res.message, contains('宝石结晶×5'));
    expect(calls.map((c) => c.$1).toList(), <String>[
      'scene.shopHandler.getBlackMarket',
      'scene.shopHandler.buyBlackMarket',
    ]);
    expect(calls[1].$2, <String, Object?>{'shopId': 201001});
  });

  test('灵魂不足 → 不买、不刷新（成功）', () async {
    final (res, calls) = await run(
      catalog: _Catalog(),
      tables: (t) => switch (t) {
            // `Common` 是**单行表**：真表形状是 `{"1": {...}}`，字段在 `"1"` 行里。
            // 以前这里 stub 成扁平形状，把「读表少下一层」的 bug 完美掩盖了（W-01）。
            'Common' => <String, Object?>{
              '1': <String, Object?>{'blackMarketActivityId': '1951'},
            },
            'VIP' => <String, Object?>{'0': <String, Object?>{'freeblackMarketNum': 2}},
            'BlackMarket' => <String, Object?>{'201001': spirit1},
            _ => null,
          },
      response: (_) => ok(<String, Object?>{'201001': 0}),
      spirit: 0,
    );
    expect(res.ok, isTrue);
    expect(calls.map((c) => c.$1).toList(),
        <String>['scene.shopHandler.getBlackMarket']);
  });

  test('点券档不买', () async {
    final (res, calls) = await run(
      catalog: _Catalog(),
      tables: (t) => switch (t) {
            // `Common` 是**单行表**：真表形状是 `{"1": {...}}`，字段在 `"1"` 行里。
            // 以前这里 stub 成扁平形状，把「读表少下一层」的 bug 完美掩盖了（W-01）。
            'Common' => <String, Object?>{
              '1': <String, Object?>{'blackMarketActivityId': '1951'},
            },
            'VIP' => <String, Object?>{'0': <String, Object?>{'freeblackMarketNum': 0}},
            'BlackMarket' => <String, Object?>{'201009': ticket},
            _ => null,
          },
      response: (_) => ok(<String, Object?>{'201009': 0}),
      spirit: 999999,
    );
    expect(res.ok, isTrue);
    expect(calls.map((c) => c.$1).toList(),
        <String>['scene.shopHandler.getBlackMarket']);
  });

  test('活动：先买 → 免费刷新 → 再买（VIP5 免费 1 次）', () async {
    var buySeq = 0;
    final (res, calls) = await run(
      catalog: _Catalog(active),
      tables: (t) => switch (t) {
            // `Common` 是**单行表**：真表形状是 `{"1": {...}}`，字段在 `"1"` 行里。
            // 以前这里 stub 成扁平形状，把「读表少下一层」的 bug 完美掩盖了（W-01）。
            'Common' => <String, Object?>{
              '1': <String, Object?>{'blackMarketActivityId': '1951'},
            },
            'VIP' => <String, Object?>{'5': <String, Object?>{'freeblackMarketNum': 1}},
            'BlackMarket_activity' => <String, Object?>{
                '300001': spiritA,
                '300002': spiritA,
              },
            _ => null,
          },
      response: (r) => switch (r) {
            'scene.shopHandler.getBlackMarket_activity' =>
              ok(<String, Object?>{'300001': 0}),
            'scene.shopHandler.buyBlackMarket_activity' => () {
                buySeq++;
                return buySeq == 1
                    ? ok(<String, Object?>{'300001': 1})
                    : ok(<String, Object?>{'300001': 1, '300002': 1});
              }(),
            'scene.shopHandler.freeForceRefreshBlackMarket_activity' =>
              ok(<String, Object?>{'300001': 1, '300002': 0},
                  <String, Object?>{'freeblackMarketNum_activity': 1}),
            _ => <String, Object?>{'code': 200},
          },
      spirit: 10000,
      vipLevel: 5,
    );
    expect(res.ok, isTrue, reason: res.message);
    expect(calls.map((c) => c.$1).toList(), <String>[
      'scene.shopHandler.getBlackMarket_activity',
      'scene.shopHandler.buyBlackMarket_activity',
      'scene.shopHandler.freeForceRefreshBlackMarket_activity',
      'scene.shopHandler.buyBlackMarket_activity',
    ]);
  });

  test('回归 W-01：真表形状 → 必须走活动表 / 活动路由 / 活动免费次数键', () async {
    // 这里**两张表都给**，且商品 id 不重叠：读错表就会去查 `BlackMarket` 里
    // 不存在的 `201001` → 0 项可买 → 一次 buy 都发不出去。
    final (res, calls) = await run(
      catalog: _Catalog(active), // 活动窗口内
      tables: (t) => switch (t) {
            'Common' => <String, Object?>{
                '1': <String, Object?>{'blackMarketActivityId': '1951'},
              },
            'VIP' => <String, Object?>{'0': <String, Object?>{'freeblackMarketNum': 0}},
            'BlackMarket' => <String, Object?>{'201001': spiritA},
            'BlackMarket_activity' => <String, Object?>{'300001': spiritA},
            _ => null,
          },
      response: (r) => switch (r) {
            'scene.shopHandler.getBlackMarket_activity' =>
              ok(<String, Object?>{'300001': 0}),
            'scene.shopHandler.buyBlackMarket_activity' =>
              ok(<String, Object?>{'300001': 1}),
            _ => <String, Object?>{'code': 200},
          },
      spirit: 10000,
    );
    expect(res.ok, isTrue, reason: res.message);
    expect(calls.first.$1, 'scene.shopHandler.getBlackMarket_activity',
        reason: '活动窗口内必须读 `BlackMarket_activity`（读成 `BlackMarket` = W-01 复发）');
    expect(calls[1].$1, 'scene.shopHandler.buyBlackMarket_activity');
    expect(calls[1].$2, <String, Object?>{'shopId': 300001},
        reason: '要买的是活动表里的 300001，不是常驻表的 201001');
    expect(res.message, contains('买 1 档'));
  });

  test('兼容：`Common` 若被 stub 成扁平表也照样读得到（单行表容错）', () async {
    final (res, calls) = await run(
      catalog: _Catalog(active),
      tables: (t) => switch (t) {
            // 平表（非真实形状）：`singleRowOf` 兜底认平表，避免老 stub / 老存档炸掉。
            'Common' => <String, Object?>{'blackMarketActivityId': '1951'},
            'VIP' => <String, Object?>{'0': <String, Object?>{'freeblackMarketNum': 0}},
            'BlackMarket_activity' => <String, Object?>{'300001': spiritA},
            _ => null,
          },
      response: (r) => switch (r) {
            'scene.shopHandler.getBlackMarket_activity' =>
              ok(<String, Object?>{'300001': 0}),
            'scene.shopHandler.buyBlackMarket_activity' =>
              ok(<String, Object?>{'300001': 1}),
            _ => <String, Object?>{'code': 200},
          },
      spirit: 10000,
    );
    expect(res.ok, isTrue, reason: res.message);
    expect(calls.first.$1, 'scene.shopHandler.getBlackMarket_activity');
  });

  test('无可买摊位 / 无免费次数 → 成功、只发 1 次读', () async {
    final (res, calls) = await run(
      catalog: _Catalog(),
      tables: (t) => switch (t) {
            // `Common` 是**单行表**：真表形状是 `{"1": {...}}`，字段在 `"1"` 行里。
            // 以前这里 stub 成扁平形状，把「读表少下一层」的 bug 完美掩盖了（W-01）。
            'Common' => <String, Object?>{
              '1': <String, Object?>{'blackMarketActivityId': '1951'},
            },
            'VIP' => <String, Object?>{'0': <String, Object?>{'freeblackMarketNum': 0}},
            'BlackMarket' => <String, Object?>{'201001': spirit1},
            _ => null,
          },
      response: (_) => ok(const <String, Object?>{}),
      spirit: 999999,
    );
    expect(res.ok, isTrue);
    expect(calls.length, 1);
  });

  test('缺市场配置表 → 失败', () async {
    final (res, _) = await run(
      catalog: _Catalog(),
      tables: (t) => t == 'Common'
          ? <String, Object?>{
              '1': <String, Object?>{'blackMarketActivityId': '1951'},
            }
          : null,
      response: (_) => ok(const <String, Object?>{}),
    );
    expect(res.ok, isFalse);
  });

  test('买被拒 → 不计已买、扣钱、立即停手', () async {
    final (res, calls) = await run(
      catalog: _Catalog(),
      tables: (t) => switch (t) {
            // `Common` 是**单行表**：真表形状是 `{"1": {...}}`，字段在 `"1"` 行里。
            // 以前这里 stub 成扁平形状，把「读表少下一层」的 bug 完美掩盖了（W-01）。
            'Common' => <String, Object?>{
              '1': <String, Object?>{'blackMarketActivityId': '1951'},
            },
            'VIP' => <String, Object?>{'0': <String, Object?>{'freeblackMarketNum': 0}},
            'BlackMarket' => <String, Object?>{
                '201001': spiritA,
                '201002': spiritA,
              },
            _ => null,
          },
      response: (r) => switch (r) {
            'scene.shopHandler.getBlackMarket' =>
              ok(<String, Object?>{'201001': 0, '201002': 0}),
            'scene.shopHandler.buyBlackMarket' =>
              <String, Object?>{'code': 500, 'error': '灵魂不足'},
            _ => <String, Object?>{'code': 200},
          },
      spirit: 100000,
    );
    expect(res.ok, isFalse);
    final buys =
        calls.where((c) => c.$1.endsWith('buyBlackMarket')).length;
    expect(buys, 1, reason: '第一笔被拒就停，不再买第二档');
  });

  group('freeRefreshUsed（官方键名小写 b）', () {
    test('读 everyDaySetting.freeblackMarketNum[_activity]（小写 b）', () {
      expect(
        freeRefreshUsed(<String, Object?>{
          'everyDaySetting': <String, Object?>{'freeblackMarketNum': 2},
        }, false),
        2,
      );
      expect(
        freeRefreshUsed(<String, Object?>{
          'everyDaySetting': <String, Object?>{'freeblackMarketNum_activity': 1},
        }, true),
        1,
      );
    });

    test('大写 B 的错键读不到 → null（不能当 0，否则谎报还有免费刷新）', () {
      expect(
        freeRefreshUsed(<String, Object?>{
          'everyDaySetting': <String, Object?>{'freeBlackMarketNum': 2},
        }, false),
        isNull,
      );
      expect(freeRefreshUsed(<String, Object?>{}, false), isNull);
    });
  });
}

/// 最小 catalog stub：`getActivity` 返回给定活动（默认 null = 非活动）。
class _Catalog implements FunctionOpenCatalogBase {
  _Catalog([this.act]);
  final ActivityEntry? act;

  @override
  Future<void> load() async {}

  @override
  ActivityEntry? getActivity(int id) => act?.id == id ? act : null;

  @override
  UnlockResult checkUnlocked({
    required String? functionOpenName,
    required int? activityId,
    required int roleLevel,
    required Map<String, dynamic>? monthCardData,
    required DateTime serverTime,
    required Map<int, dynamic>? questMap,
    required Map<int, int>? passedLevels,
    required bool inUnion,
  }) =>
      UnlockResult.success();
}
