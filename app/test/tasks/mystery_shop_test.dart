import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/core/logger.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/services/panel_facts.dart';
import 'package:zm5/tasks/mystery_shop.dart';
import 'package:zm5/tasks/task.dart';

/// 神秘商店：用尽每日免费购买额度，按格位从高到低买灵魂档。
///
/// 机制见 `tasks/mystery_shop.dart` 文件头（`ShopProxy.as:225-292`）。
void main() {
  const get = 'scene.shopHandler.getMysteryShop';
  const buy = 'scene.shopHandler.buyMysteryShop';

  // 配置行：id → 格位 / 灵魂价（真实表键是 6 位，这里短一点方便断言）。
  const slotOf = <int, int>{101: 1, 103: 3, 105: 5};
  const costOf = <int, int>{101: 500, 103: 1500, 105: 3000};

  Object? Function(String) tables(String num) => (String t) => switch (t) {
        'Common' => <String, Object?>{
            '1': <String, Object?>{'mysteryShopNum': num},
          },
        'MysteryShop' => <String, Object?>{
            for (final e in costOf.entries)
              '${e.key}': <String, Object?>{
                'id': e.key,
                'stallNum': slotOf[e.key],
                'name': '格${slotOf[e.key]}',
                'consume_type': 'coin',
                'consume_subType': 'spirit',
                'consume_count': '${e.value}',
                'sell_count': 1,
                'sell_subType': '50506505',
              },
          },
        _ => null,
      };

  Map<String, Object?> body(int count, Map<String, int> stall) =>
      <String, Object?>{
        'code': 200,
        'mysteryShop': <String, Object?>{
          'count': count,
          'time': 0,
          'stall': stall,
        },
      };

  DailyContext daily({
    required int spirit,
    int vipLevel = 0,
    Map<String, Object?>? panelBody,
  }) => DailyContext(
    slot: SlotInfo(index: 0),
    serverTime: DateTime(2026, 10, 22, 12),
    catalog: FunctionOpenCatalog(),
    questMap: const <int, dynamic>{},
    passedLevels: const <int, int>{},
    monthCardData: null,
    liveness: 0,
    vipLevel: vipLevel,
    spirit: spirit,
    panel: panelBody == null
        ? null
        : (PanelFacts()..mysteryShop = panelBody),
  );

  test('面板快照直接开买：5 → 3 → 1（格位从高到低）', () async {
    final stall = <String, int>{'1': 101, '3': 103, '5': 105};
    var used = 0;
    final calls = <(String, Object?)>[];
    final ctx = TaskContext(
      onRequest: (route, payload) async {
        calls.add((route, payload));
        if (route == get) return body(used, stall);
        used++;
        final n = (payload! as Map<Object?, Object?>)['stallNum'] as int;
        stall.removeWhere((_, id) => slotOf[id] == n);
        return body(used, stall);
      },
      log: Logger()..minLevel = LogLevel.error,
      daily: daily(spirit: 100000, panelBody: body(0, stall)),
      tables: tables('5;10;10;10;10;10;10;10;10'),
    );

    final res = await MysteryShopTask().run(ctx);

    expect(res.ok, isTrue, reason: res.message);
    expect(
      calls.map((c) => c.$1).toList(),
      <String>[buy, buy, buy],
      reason: '进了档就别再补读（官方进档就拉这条）',
    );
    expect(calls.map((c) => c.$2).toList(), <Object?>[
      <String, Object?>{'stallNum': 5},
      <String, Object?>{'stallNum': 3},
      <String, Object?>{'stallNum': 1},
    ]);
    // 三格全买完、额度还有剩 → 报「今日无货」（格子买走就没了）。
    expect(res.message, '买 3 格：格5、格3、格1（今日无货）');
    // 红线：永不花点券买次数。
    expect(
      calls.map((c) => c.$1),
      isNot(contains('scene.shopHandler.buyMysteryShopCount')),
    );
  });

  test('额度用完即停：上限 2 只买两格（5 → 3）', () async {
    final stall = <String, int>{'1': 101, '3': 103, '5': 105};
    var used = 0;
    final calls = <(String, Object?)>[];
    final ctx = TaskContext(
      onRequest: (route, payload) async {
        calls.add((route, payload));
        if (route == get) return body(used, stall);
        used++;
        final n = (payload! as Map<Object?, Object?>)['stallNum'] as int;
        stall.removeWhere((_, id) => slotOf[id] == n);
        return body(used, stall);
      },
      log: Logger()..minLevel = LogLevel.error,
      daily: daily(spirit: 100000, panelBody: body(0, stall)),
      tables: tables('2;10;10;10;10;10;10;10;10'),
    );

    final res = await MysteryShopTask().run(ctx);

    expect(res.ok, isTrue, reason: res.message);
    expect(calls.map((c) => c.$2).toList(), <Object?>[
      <String, Object?>{'stallNum': 5},
      <String, Object?>{'stallNum': 3},
    ]);
    expect(res.message, '买 2 格：格5、格3');
  });

  test('灵魂不够：只买得起 3 号 → 买完停手并报「灵魂不足」', () async {
    final stall = <String, int>{'1': 101, '3': 103, '5': 105};
    var used = 0;
    final calls = <(String, Object?)>[];
    final ctx = TaskContext(
      onRequest: (route, payload) async {
        calls.add((route, payload));
        if (route == get) return body(used, stall);
        used++;
        final n = (payload! as Map<Object?, Object?>)['stallNum'] as int;
        stall.removeWhere((_, id) => slotOf[id] == n);
        return body(used, stall);
      },
      log: Logger()..minLevel = LogLevel.error,
      daily: daily(spirit: 1500),
      tables: tables('5;10;10;10;10;10;10;10;10'),
    );

    final res = await MysteryShopTask().run(ctx);

    expect(res.ok, isTrue, reason: res.message);
    expect(calls.map((c) => c.$1).toList(), <String>[get, buy]);
    expect(calls.last.$2, <String, Object?>{'stallNum': 3});
    expect(res.message, contains('灵魂不足'));
    expect(res.message, contains('买 1 格'));
  });

  test('count 已达上限 → 一次都不买，直接 ok', () async {
    final calls = <(String, Object?)>[];
    final ctx = TaskContext(
      onRequest: (route, payload) async {
        calls.add((route, payload));
        return body(5, <String, int>{});
      },
      log: Logger()..minLevel = LogLevel.error,
      daily: daily(
        spirit: 100000,
        panelBody: body(5, <String, int>{'1': 101, '3': 103, '5': 105}),
      ),
      tables: tables('5;10;10;10;10;10;10;10;10'),
    );

    final res = await MysteryShopTask().run(ctx);

    expect(res.ok, isTrue);
    expect(res.message, '今日购买次数已用完');
    expect(calls, isEmpty);
  });

  test('购买被拒（code 500）→ 立刻停、结果失败、不算买成', () async {
    final calls = <(String, Object?)>[];
    final ctx = TaskContext(
      onRequest: (route, payload) async {
        calls.add((route, payload));
        if (route == get) {
          return body(0, <String, int>{'1': 101, '3': 103, '5': 105});
        }
        return <String, Object?>{'code': 500, 'error': '次数不足'};
      },
      log: Logger()..minLevel = LogLevel.error,
      daily: daily(spirit: 100000),
      tables: tables('5;10;10;10;10;10;10;10;10'),
    );

    final res = await MysteryShopTask().run(ctx);

    expect(res.ok, isFalse);
    expect(calls.map((c) => c.$1).toList(), <String>[get, buy]);
    expect(
      calls.map((c) => c.$1),
      isNot(contains('scene.shopHandler.buyMysteryShopCount')),
    );
  });

  test('无货（stall 空）→ 不发 buy', () async {
    final calls = <(String, Object?)>[];
    final ctx = TaskContext(
      onRequest: (route, payload) async {
        calls.add((route, payload));
        return body(0, <String, int>{});
      },
      log: Logger()..minLevel = LogLevel.error,
      daily: daily(spirit: 100000),
      tables: tables('5;10;10;10;10;10;10;10;10'),
    );

    final res = await MysteryShopTask().run(ctx);

    expect(res.ok, isTrue);
    expect(res.message, '今日无货');
    expect(calls.map((c) => c.$1).toList(), <String>[get]);
  });

  test('非灵魂档一律不买（换表后混进点券档也不碰）', () async {
    final calls = <(String, Object?)>[];
    final ctx = TaskContext(
      onRequest: (route, payload) async {
        calls.add((route, payload));
        return body(0, <String, int>{'1': 201});
      },
      log: Logger()..minLevel = LogLevel.error,
      daily: daily(spirit: 100000),
      tables: (String t) => switch (t) {
        'Common' => <String, Object?>{
            '1': <String, Object?>{
              'mysteryShopNum': '5;10;10;10;10;10;10;10;10',
            },
          },
        'MysteryShop' => <String, Object?>{
            '201': <String, Object?>{
              'id': 201,
              'stallNum': 1,
              'name': '点券货',
              'consume_type': 'coin',
              'consume_subType': 'ticket',
              'consume_count': 100,
              'sell_count': 1,
            },
          },
        _ => null,
      },
    );

    final res = await MysteryShopTask().run(ctx);

    expect(res.ok, isTrue);
    expect(res.message, '今日无货');
    expect(calls.map((c) => c.$1).toList(), <String>[get]);
  });
}
