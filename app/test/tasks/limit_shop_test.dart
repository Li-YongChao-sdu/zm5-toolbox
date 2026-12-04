import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/core/logger.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/tasks/limit_shop.dart';
import 'package:zm5/tasks/task.dart';

/// 限时折扣商店：限时抢购(type=1) / 快速养成礼包(type=2)，只买灵魂档。
///
/// **表键 ≠ 行 id** 是这张表的常态（`GlobalBuy.json` 1059 行全部如此：
/// 键 `90003xxx`/`91000xxx`，行的 `id` 才是 `45001xxx`/`45500xxx`）。
/// 官方客户端按**字典键**取行（`ItemVoManager.createVo` → `_jsonSource[表][id]`），
/// 所以 `Double11Proxy.as:45` 推的 `vo.id` **就等于表键**。
/// 2026-10-14 真服探针 `app/tool/probe_limit_shop.dart` 定案：
/// * `{shopIds:[45001988]}`（行内 id）→ `code 500 商品不存在,无法购买!`
/// * `{shopIds:[90003972]}`（**表键**）→ `code 200` + `data{"90003972": 剩余库存}`
///
/// ⇒ 发包的 `shopId` = **配置表的键**（下面的用例里键与行内 id 写成不同的值来验证）。
void main() {
  // 一条当前上架的 type=2 灵魂包（窗口覆盖测试时间 2026/9/25）。
  Map<String, Object?> spiritRow(
    int type, {
    int id = 45500361,
    int cost = 20000,
    String preview = '2026/9/22-00:00:00',
    String shelf = '2026/9/22-00:00:00',
    String under = '2026/10/8-23:59:59',
    String sell = '50525561',
    String sellCount = '1',
  }) =>
      <String, Object?>{
        'id': id,
        'type': type,
        'consume_subType': 'spirit',
        'consume_count': cost,
        'sell_subType': sell,
        'sell_count': sellCount,
        'previewTime': preview,
        'shelfTime': shelf,
        'underTime': under,
      };
  final ticketRow = <String, Object?>{
    'id': 777,
    'type': 2,
    'consume_subType': 'ticket',
    'consume_count': 100,
    'previewTime': '2026/9/22-00:00:00',
    'shelfTime': '2026/9/22-00:00:00',
    'underTime': '2026/10/8-23:59:59',
  };
  // 灵魂但已下架（窗口在测试时间之前）。
  final expiredRow = <String, Object?>{
    'id': 888,
    'type': 2,
    'consume_subType': 'spirit',
    'consume_count': 20000,
    'previewTime': '2026/3/4-00:00:00',
    'shelfTime': '2026/3/4-00:00:00',
    'underTime': '2026/3/16-23:59:59',
  };
  // 表键认不出（非数字键）→ 认不出这一行的商品 id，跳过不发。
  final badKeyRow = <String, Object?>{
    'type': 2,
    'consume_subType': 'spirit',
    'consume_count': 20000,
    'previewTime': '2026/9/22-00:00:00',
    'shelfTime': '2026/9/22-00:00:00',
    'underTime': '2026/10/8-23:59:59',
  };

  DailyContext daily({int spirit = 0}) => DailyContext(
        slot: SlotInfo(index: 0),
        serverTime: DateTime(2026, 9, 25, 12),
        catalog: _Catalog(),
        questMap: const <int, dynamic>{},
        passedLevels: null,
        monthCardData: null,
        liveness: 0,
        spirit: spirit,
      );

  Future<(TaskResult, List<(String, Object?)>)> run({
    required Task task,
    required Object? Function(String) tables,
    required Object? Function(String route, Object? body) response,
    int spirit = 0,
    Map<String, Object?> params = const <String, Object?>{},
  }) async {
    final calls = <(String, Object?)>[];
    final ctx = TaskContext(
      onRequest: (route, body) async {
        calls.add((route, body ?? const <String, Object?>{}));
        return response(route, body ?? const <String, Object?>{});
      },
      log: Logger()..minLevel = LogLevel.error,
      daily: daily(spirit: spirit),
      tables: tables,
      params: params,
      itemName: (id) => '道具$id',
    );
    final res = await task.run(ctx);
    return (res, calls);
  }

  test('正常：上架灵魂包、灵魂够 → 发 getLimitShopInfo 再买', () async {
    final (res, calls) = await run(
      task: SpeedGrowShopTask(),
      tables: (t) => t == 'GlobalBuy'
          ? <String, Object?>{'91000561': spiritRow(2)}
          : null,
      response: (r, b) => switch (r) {
        'scene.shopHandler.getLimitShopInfo' => <String, Object?>{
              'code': 200,
              'data': {'91000561': 1},
            },
        'scene.shopHandler.buyGlobalLimitShop' => <String, Object?>{
              'code': 200,
              'shopId': 91000561,
              'remain': 0,
            },
        _ => <String, Object?>{'code': 200},
      },
      spirit: 100000,
    );
    expect(res.ok, isTrue, reason: res.message);
    expect(calls.map((c) => c.$1).toList(), <String>[
      'scene.shopHandler.getLimitShopInfo',
      'scene.shopHandler.buyGlobalLimitShop',
    ]);
    expect(calls[0].$2, <String, Object?>{
      'shopIds': [91000561],
    });
    expect(calls[1].$2, <String, Object?>{'shopId': 91000561, 'count': 1});
  });

  test('限时抢购(type=1) 同样走两条路由', () async {
    final (res, calls) = await run(
      task: LimitShopTask(),
      tables: (t) => t == 'GlobalBuy'
          ? <String, Object?>{'90003970': spiritRow(1, id: 45001986)}
          : null,
      response: (r, b) => switch (r) {
        'scene.shopHandler.getLimitShopInfo' => <String, Object?>{
              'code': 200,
              'data': {'90003970': 2},
            },
        'scene.shopHandler.buyGlobalLimitShop' =>
          <String, Object?>{'code': 200, 'shopId': 90003970, 'remain': 1},
        _ => <String, Object?>{'code': 200},
      },
      spirit: 100000,
    );
    expect(res.ok, isTrue, reason: res.message);
    expect(calls[0].$2, <String, Object?>{
      'shopIds': [90003970],
    });
    expect(calls.where((c) => c.$1 == 'scene.shopHandler.buyGlobalLimitShop'),
        hasLength(1));
  });

  test('发包的 shopId 用配置表的键，不是行内的 id', () async {
    Object? infoBody;
    final (_, calls) = await run(
      task: SpeedGrowShopTask(),
      tables: (t) => t == 'GlobalBuy'
          ? <String, Object?>{'91000561': spiritRow(2, id: 45500361)}
          : null,
      response: (r, b) {
        if (r == 'scene.shopHandler.getLimitShopInfo') {
          infoBody = b;
          return <String, Object?>{'code': 200, 'data': {'91000561': 1}};
        }
        return <String, Object?>{'code': 200, 'shopId': 91000561, 'remain': 0};
      },
      spirit: 100000,
    );
    expect(infoBody, <String, Object?>{'shopIds': [91000561]},
        reason: '真服探针：表键 91000561 → code 200；服务端的商品 id = 配置表的键');
    expect((infoBody! as Map)['shopIds'], isNot(contains(45500361)),
        reason: '行内的 id 45500361 不是业务 id（探针实测 code 500 商品不存在）');
    expect(calls.last.$2, <String, Object?>{'shopId': 91000561, 'count': 1});
  });

  test('限时抢购(type=1) 也用表键发包，不发行内 id', () async {
    Object? infoBody;
    final (_, calls) = await run(
      task: LimitShopTask(),
      tables: (t) => t == 'GlobalBuy'
          ? <String, Object?>{'90003970': spiritRow(1, id: 45001986)}
          : null,
      response: (r, b) {
        if (r == 'scene.shopHandler.getLimitShopInfo') {
          infoBody = b;
          return <String, Object?>{'code': 200, 'data': {'90003970': 1}};
        }
        return <String, Object?>{'code': 200, 'shopId': 90003970, 'remain': 0};
      },
      spirit: 100000,
    );
    expect(infoBody, <String, Object?>{'shopIds': [90003970]},
        reason: '限时抢购壳(type=1) 与快速养成同一条链路，发的也是表键');
    expect((infoBody! as Map)['shopIds'], isNot(contains(45001986)),
        reason: '行内的 id 45001986 不是业务 id');
    expect(calls.last.$2, <String, Object?>{'shopId': 90003970, 'count': 1});
  });

  test('表键认不出（非数字键）→ 跳过不发，整轮不发包', () async {
    final (res, calls) = await run(
      task: SpeedGrowShopTask(),
      tables: (t) =>
          t == 'GlobalBuy' ? <String, Object?>{'not-a-number': badKeyRow} : null,
      response: (r, b) => <String, Object?>{'code': 200},
      spirit: 100000,
    );
    expect(res.ok, isTrue);
    expect(calls, isEmpty, reason: '表键认不出商品 id 就跳过（宁可不做也不发错 id）');
  });

  test('灵魂不足 → 只发读、不买（本地不发包），并报「需 N」', () async {
    final (res, calls) = await run(
      task: SpeedGrowShopTask(),
      tables: (t) => t == 'GlobalBuy'
          ? <String, Object?>{'91000561': spiritRow(2)}
          : null,
      response: (r, b) => switch (r) {
        'scene.shopHandler.getLimitShopInfo' => <String, Object?>{
              'code': 200,
              'data': {'91000561': 1},
            },
        _ => <String, Object?>{'code': 200},
      },
      spirit: 0,
    );
    expect(res.ok, isTrue);
    expect(calls.map((c) => c.$1).toList(),
        <String>['scene.shopHandler.getLimitShopInfo'],
        reason: '全买不起也不发额外请求');
    expect(res.message, '暂时没买到：灵魂不足（需 20000）');
  });

  test('部分买得起 → 买到能买的，日志点出另有几档灵魂不足', () async {
    final (res, calls) = await run(
      task: SpeedGrowShopTask(),
      tables: (t) => t == 'GlobalBuy'
          ? <String, Object?>{
              '91000561': spiritRow(2, id: 45500361, cost: 100),
              '91000562': spiritRow(2, id: 45500362, cost: 20000),
            }
          : null,
      response: (r, b) => switch (r) {
        'scene.shopHandler.getLimitShopInfo' => <String, Object?>{
              'code': 200,
              'data': {'91000561': 1, '91000562': 1},
            },
        'scene.shopHandler.buyGlobalLimitShop' =>
          <String, Object?>{'code': 200, 'shopId': 91000561, 'remain': 0},
        _ => <String, Object?>{'code': 200},
      },
      spirit: 500,
    );
    expect(res.ok, isTrue, reason: res.message);
    expect(calls.where((c) => c.$1 == 'scene.shopHandler.buyGlobalLimitShop'),
        hasLength(1));
    expect(res.message, contains('买到 1 档'));
    expect(res.message, contains('另有 1 档灵魂不足'));
  });

  test('点券档、已下架行、认不出表键的行都不进 shopIds', () async {
    Object? reqBody = const <String, Object?>{};
    final (res, _) = await run(
      task: SpeedGrowShopTask(),
      tables: (t) => t == 'GlobalBuy'
          ? <String, Object?>{
              '91000561': spiritRow(2),
              '91000777': ticketRow,
              '91000888': expiredRow,
              'not-a-number': badKeyRow,
            }
          : null,
      response: (r, b) {
        if (r == 'scene.shopHandler.getLimitShopInfo') {
          reqBody = b;
          return <String, Object?>{'code': 200, 'data': {'91000561': 1}};
        }
        return <String, Object?>{'code': 200, 'shopId': 91000561, 'remain': 0};
      },
      spirit: 100000,
    );
    expect(res.ok, isTrue);
    expect(reqBody, <String, Object?>{
      'shopIds': [91000561],
    }, reason: '只发当前上架的（灵魂档）表的键，点券/已下架/认不出表键都被滤掉');
  });

  test('remain=0（售罄）→ 不买', () async {
    final (res, calls) = await run(
      task: SpeedGrowShopTask(),
      tables: (t) => t == 'GlobalBuy'
          ? <String, Object?>{'91000561': spiritRow(2)}
          : null,
      response: (r, b) => switch (r) {
        'scene.shopHandler.getLimitShopInfo' => <String, Object?>{
              'code': 200,
              'data': {'91000561': 0},
            },
        _ => <String, Object?>{'code': 200},
      },
      spirit: 100000,
    );
    expect(res.ok, isTrue);
    expect(calls.where((c) => c.$1 == 'scene.shopHandler.buyGlobalLimitShop'),
        isEmpty);
  });

  test('还没开卖（shelfTime 未到）→ 不下单', () async {
    final (res, calls) = await run(
      task: SpeedGrowShopTask(),
      tables: (t) => t == 'GlobalBuy'
          ? <String, Object?>{
              '91000561': spiritRow(
                2,
                preview: '2026/9/22-00:00:00',
                shelf: '2026/10/20-00:00:00',
                under: '2026/10/31-23:59:59',
              ),
            }
          : null,
      response: (r, b) => switch (r) {
        'scene.shopHandler.getLimitShopInfo' => <String, Object?>{
              'code': 200,
              'data': {'91000561': 1},
            },
        _ => <String, Object?>{'code': 200},
      },
      spirit: 100000,
    );
    expect(res.ok, isTrue);
    expect(calls.where((c) => c.$1 == 'scene.shopHandler.buyGlobalLimitShop'),
        isEmpty, reason: '官方 SDShopView.as:236-242 没到上架时间按钮是灰的');
    expect(res.message, contains('开卖'));
    expect(res.message, isNot(contains('灵魂不足')),
        reason: '未开卖不参与“买不起”报价');
  });

  test('缺 GlobalBuy 表 → 失败', () async {
    final (res, _) = await run(
      task: SpeedGrowShopTask(),
      tables: (t) => null,
      response: (r, b) => <String, Object?>{'code': 200},
    );
    expect(res.ok, isFalse);
  });

  test('一笔被拒 → 继续买下一档（官方每格独立），不再整轮失败', () async {
    final (res, calls) = await run(
      task: SpeedGrowShopTask(),
      tables: (t) => t == 'GlobalBuy'
          ? <String, Object?>{
              '91000561': spiritRow(2, id: 45500361),
              '91000562': spiritRow(2, id: 45500362),
            }
          : null,
      response: (r, b) => switch (r) {
        'scene.shopHandler.getLimitShopInfo' => <String, Object?>{
              'code': 200,
              'data': {'91000561': 1, '91000562': 1},
            },
        'scene.shopHandler.buyGlobalLimitShop' =>
            (b! as Map)['shopId'] == 91000561
                ? <String, Object?>{'code': 500, 'error': '已达购买上限'}
                : <String, Object?>{'code': 200, 'shopId': 91000562, 'remain': 0},
        _ => <String, Object?>{'code': 200},
      },
      spirit: 100000,
    );
    final buys =
        calls.where((c) => c.$1 == 'scene.shopHandler.buyGlobalLimitShop');
    expect(buys, hasLength(2), reason: '第一档被拒不能连累第二档');
    expect(res.ok, isTrue, reason: '买到了第二档，不该整轮报失败');
    expect(res.message.contains('道具'),
        isTrue,
        reason: '日志要说清领到了什么');
  });

  test('回包认不出这笔购买（没有 shopId）→ 不谎报成功', () async {
    final (res, calls) = await run(
      task: SpeedGrowShopTask(),
      tables: (t) => t == 'GlobalBuy'
          ? <String, Object?>{'91000561': spiritRow(2)}
          : null,
      response: (r, b) => switch (r) {
        'scene.shopHandler.getLimitShopInfo' => <String, Object?>{
              'code': 200,
              'data': {'91000561': 1},
            },
        // code=200 但没有 shopId：认不出买的是哪一档 → 不算成功。
        'scene.shopHandler.buyGlobalLimitShop' =>
          <String, Object?>{'code': 200, 'remain': 0},
        _ => <String, Object?>{'code': 200},
      },
      spirit: 100000,
    );
    expect(calls.where((c) => c.$1 == 'scene.shopHandler.buyGlobalLimitShop'),
        hasLength(1));
    expect(res.ok, isFalse);
    expect(res.message, contains('认不出'));
  });

  test('回包 shopId 对不上 → 不谎报成功', () async {
    final (res, _) = await run(
      task: SpeedGrowShopTask(),
      tables: (t) => t == 'GlobalBuy'
          ? <String, Object?>{'91000561': spiritRow(2)}
          : null,
      response: (r, b) => switch (r) {
        'scene.shopHandler.getLimitShopInfo' => <String, Object?>{
              'code': 200,
              'data': {'91000561': 1},
            },
        'scene.shopHandler.buyGlobalLimitShop' =>
          <String, Object?>{'code': 200, 'shopId': 99999999, 'remain': 0},
        _ => <String, Object?>{'code': 200},
      },
      spirit: 100000,
    );
    expect(res.ok, isFalse);
    expect(res.message, contains('认不出'));
  });

  test('日志说清领到了什么：道具名 + 数量', () async {
    final (res, _) = await run(
      task: SpeedGrowShopTask(),
      tables: (t) => t == 'GlobalBuy'
          ? <String, Object?>{
              '91000561': spiritRow(2, sell: '50525561', sellCount: '3'),
            }
          : null,
      response: (r, b) => switch (r) {
        'scene.shopHandler.getLimitShopInfo' => <String, Object?>{
              'code': 200,
              'data': {'91000561': 1},
            },
        'scene.shopHandler.buyGlobalLimitShop' => <String, Object?>{
              'code': 200,
              'shopId': 91000561,
              'remain': 0,
              'give': <Object?>[
                <String, Object?>{
                  'type': 'item',
                  'subType': '50525561',
                  'count': 3,
                },
              ],
            },
        _ => <String, Object?>{'code': 200},
      },
      spirit: 100000,
    );
    expect(res.ok, isTrue, reason: res.message);
    expect(res.message, contains('道具50525561×3'));
  });

  // ------------------------------------------------------------ 跑前判据
  group('跑前判据 limitShopStateOf', () {
    final now = DateTime(2026, 9, 25, 12);
    Object? table(List<Map<String, Object?>> rows) {
      var i = 0;
      return <String, Object?>{
        for (final r in rows) '${91000000 + (++i)}': r,
      };
    }

    test('有上架档 + 灵魂够 → onSale/affordable 都有数', () {
      final s = limitShopStateOf(
        table: table(<Map<String, Object?>>[spiritRow(2)]),
        shopType: 2,
        now: now,
        spirit: 100000,
      );
      expect(s, isNotNull);
      expect(s!.onSale, 1);
      expect(s.affordable, 1);
      expect(s.cheapest, 20000);
    });

    test('灵魂不够 → affordable=0，且报最便宜要多少', () {
      final s = limitShopStateOf(
        table: table(<Map<String, Object?>>[spiritRow(2)]),
        shopType: 2,
        now: now,
        spirit: 0,
      )!;
      expect(s.onSale, 1);
      expect(s.affordable, 0);
      expect(s.cheapest, 20000);
    });

    test('全部下架 → onSale=0（判不可执行）', () {
      final s = limitShopStateOf(
        table: table(<Map<String, Object?>>[expiredRow]),
        shopType: 2,
        now: now,
        spirit: 100000,
      )!;
      expect(s.onSale, 0);
      expect(s.affordable, 0);
    });

    test('预览中但还没开卖 → onSale=0、previewing=1', () {
      final s = limitShopStateOf(
        table: table(<Map<String, Object?>>[
          spiritRow(2,
              preview: '2026/9/22-00:00:00',
              shelf: '2026/10/20-00:00:00',
              under: '2026/10/31-23:59:59'),
        ]),
        shopType: 2,
        now: now,
        spirit: 100000,
      )!;
      expect(s.previewing, 1);
      expect(s.onSale, 0);
    });

    test('缺表 / 表不是 Map → null（不拦，交给任务自己判）', () {
      expect(
          limitShopStateOf(
              table: null, shopType: 2, now: now, spirit: 0),
          isNull);
      expect(
          limitShopStateOf(
              table: <Object?>[], shopType: 2, now: now, spirit: 0),
          isNull);
    });
  });
}

class _Catalog implements FunctionOpenCatalogBase {
  @override
  Future<void> load() async {}

  @override
  ActivityEntry? getActivity(int id) => null;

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