import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/battle/consumption.dart';
import 'package:zm5/battle/item_use.dart';
import 'package:zm5/core/logger.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/tasks/dungeon_run_params.dart';
import 'package:zm5/tasks/dungeon_run_sim.dart';
import 'package:zm5/tasks/revive.dart';
import 'package:zm5/tasks/task.dart';

/// 复活顺序：**先免费复活、后还魂丹**（用户 2026-10-19 拍板）。
void main() {
  Object? Function(String) tables({bool withVip = true}) => (t) => switch (t) {
        'VIP' => withVip
            ? <String, Object?>{
                '0': <String, Object?>{'resurrectionNum': 2},
              }
            : null,
        'Dungeon' => <String, Object?>{
            '10001': <String, Object?>{
              'id': 10001,
              'name': '普通关',
              'difficult': 3,
              'fixedAttribute': 0,
            },
          },
        _ => null,
      };

  DailyContext daily({
    int freeUsed = 0,
    bool withVip = true,
  }) =>
      DailyContext(
        slot: SlotInfo(index: 0, roleLevel: 100),
        serverTime: DateTime(2026, 10, 19),
        catalog: FunctionOpenCatalog(),
        questMap: const {},
        passedLevels: const {},
        monthCardData: null,
        liveness: 0,
        vipLevel: 0,
        everyDay: <String, dynamic>{'freeResurrectCnt': freeUsed},
        tables: tables(withVip: withVip),
      );

  Future<(int, List<String>)> runRevive({
    required int want,
    required int bagRevive,
    int freeUsed = 0,
    bool withVip = true,
    int Function(String route, int seq)? responseCode,
  }) async {
    final routes = <String>[];
    var seq = 0;
    final ctx = TaskContext(
      onRequest: (route, body) async {
        routes.add(route);
        final code = responseCode?.call(route, ++seq) ?? 200;
        return <String, Object?>{'code': code};
      },
      log: Logger()..minLevel = LogLevel.error,
      daily: daily(freeUsed: freeUsed, withVip: withVip),
      tables: tables(withVip: withVip),
      bagCount: (id) => id == kReviveItemId ? bagRevive : null,
    );
    final ok = await reviveFor(ctx, want);
    return (ok, routes);
  }

  group('freeResurrectRemaining（VIP.resurrectionNum − freeResurrectCnt）', () {
    test('VIP0 resurrectionNum=2、已用 0 → 剩 2', () {
      expect(freeResurrectRemaining(daily()), 2);
    });

    test('已用 1 → 剩 1；已用超过上限 → 0', () {
      expect(freeResurrectRemaining(daily(freeUsed: 1)), 1);
      expect(freeResurrectRemaining(daily(freeUsed: 9)), 0);
    });

    test('VIP 表缺失 → null（判不了，只走还魂丹）', () {
      expect(freeResurrectRemaining(daily(withVip: false)), isNull);
      expect(freeResurrectRemaining(null), isNull);
    });
  });

  group('reviveFor：先免费、后还魂丹', () {
    test('免费 2 + 背包 1 → 两发 freeResurrect 再一发 resurrect', () async {
      final (ok, routes) = await runRevive(want: 3, bagRevive: 1);
      expect(ok, 3);
      expect(routes, <String>[
        kFreeResurrectRoute,
        kFreeResurrectRoute,
        kResurrectRoute,
      ]);
    });

    test('免费 0 + 背包 1 → 只发一发 resurrect', () async {
      final (ok, routes) = await runRevive(want: 3, bagRevive: 1, freeUsed: 2);
      expect(ok, 1);
      expect(routes, <String>[kResurrectRoute]);
    });

    test('免费 2 + 背包 0 → 只发两发 freeResurrect', () async {
      final (ok, routes) = await runRevive(want: 3, bagRevive: 0);
      expect(ok, 2);
      expect(routes, <String>[kFreeResurrectRoute, kFreeResurrectRoute]);
    });

    test('免费次数未知（VIP 表缺）→ 不猜，只发 resurrect', () async {
      final (ok, routes) =
          await runRevive(want: 2, bagRevive: 1, withVip: false);
      expect(ok, 1);
      expect(routes, <String>[kResurrectRoute]);
    });

    test('同一轮内多次调用：免费次数本地递减，不会重复用', () async {
      final routes = <String>[];
      final ctx = TaskContext(
        onRequest: (route, body) async {
          routes.add(route);
          return <String, Object?>{'code': 200};
        },
        log: Logger()..minLevel = LogLevel.error,
        daily: daily(),
        tables: tables(),
        bagCount: (id) => id == kReviveItemId ? 1 : null,
      );
      expect(await reviveFor(ctx, 2), 2);
      expect(routes, <String>[kFreeResurrectRoute, kFreeResurrectRoute]);
      // 免费已用完、丹也只有 1 个（上一轮没动丹）→ 这次只发 1 发丹。
      expect(await reviveFor(ctx, 2), 1);
      expect(routes, <String>[
        kFreeResurrectRoute,
        kFreeResurrectRoute,
        kResurrectRoute,
      ]);
    });

    test('服务端拒绝 → 立即停止，不继续发', () async {
      final (ok, routes) = await runRevive(
        want: 3,
        bagRevive: 1,
        responseCode: (route, seq) => seq == 2 ? 500 : 200,
      );
      expect(ok, 1);
      expect(routes, <String>[kFreeResurrectRoute, kFreeResurrectRoute]);
    });
  });

  group('配置阶段候选', () {
    test('背包逐项判不了（null）→ 还魂丹/回元露都显示', () {
      final ctx = DailyContext(
        slot: SlotInfo(index: 0, roleLevel: 100),
        serverTime: DateTime(2026, 10, 19),
        catalog: FunctionOpenCatalog(),
        questMap: const {},
        passedLevels: const {},
        monthCardData: null,
        liveness: 0,
        tables: tables(),
        bagCount: (_) => null,
      );
      final list = dungeonConsumableOptions(ctx, 10001);
      expect(list, contains(kReviveItemId));
      expect(list, contains('101009001'));
    });

    test('背包 0 个还魂丹、但还有免费复活 → 候选仍含还魂丹', () {
      final ctx = DailyContext(
        slot: SlotInfo(index: 0, roleLevel: 100),
        serverTime: DateTime(2026, 10, 19),
        catalog: FunctionOpenCatalog(),
        questMap: const {},
        passedLevels: const {},
        monthCardData: null,
        liveness: 0,
        tables: tables(),
        everyDay: const <String, dynamic>{'freeResurrectCnt': 0},
        bagCount: (_) => 0,
      );
      expect(dungeonConsumableOptions(ctx, 10001), contains(kReviveItemId));
    });
  });

  group('dungeonConsume 走同一份复活逻辑', () {
    test('还魂丹消耗按「免费 → 丹」顺序发', () async {
      final routes = <String>[];
      final ctx = TaskContext(
        onRequest: (route, body) async {
          routes.add(route);
          return <String, Object?>{'code': 200};
        },
        log: Logger()..minLevel = LogLevel.error,
        daily: daily(),
        tables: tables(),
        bagCount: (id) => id == kReviveItemId ? 1 : null,
      );
      await dungeonConsume(
        ctx,
        const Consumption(itemId: kReviveItemId, count: 3),
        Random(1),
        mid: 10001,
      );
      expect(routes, <String>[
        kFreeResurrectRoute,
        kFreeResurrectRoute,
        kResurrectRoute,
      ]);
    });
  });
}
