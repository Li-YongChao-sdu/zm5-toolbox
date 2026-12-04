import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/core/logger.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/tasks/monster_card_lottery.dart';
import 'package:zm5/tasks/task.dart';

/// 妖王招募（批次 2 #5）：**只抽每日免费**，用尽即停。
/// 免费额度 `MonsterCardLottery[id].vipFreeNum[vipLevel]`，已用
/// `everyDaySetting.monsterCardLottery["freeNum_"+id]`（`MCLPropView.as:118-121`）。
void main() {
  final table = <String, Object?>{
    '1': <String, Object?>{
      'id': '1',
      'vipFreeNum': '1;2;2;3;3;3;3;3;3',
      'roleLevel': '1',
    },
    '2': <String, Object?>{
      'id': '2',
      'vipFreeNum': '0;0;0;0;0;0;0;0;0',
      'roleLevel': '30',
    },
  };

  DailyContext daily(int vipLevel, Map<String, Object?> everyDay) =>
      DailyContext(
        slot: SlotInfo(index: 0),
        serverTime: DateTime(2026, 1, 1),
        catalog: FunctionOpenCatalog(),
        questMap: const <int, dynamic>{},
        passedLevels: null,
        monthCardData: null,
        liveness: 0,
        vipLevel: vipLevel,
        everyDay: everyDay,
      );

  Future<(TaskResult, List<Object?>)> run({
    Object? Function(String)? tables,
    int vipLevel = 0,
    Map<String, Object?> everyDay = const {},
  }) async {
    final ids = <Object?>[];
    final ctx = TaskContext(
      onRequest: (route, body) async {
        ids.add((body as Map)['id']);
        return <String, Object?>{'code': 200};
      },
      log: Logger()..minLevel = LogLevel.error,
      daily: daily(vipLevel, everyDay),
      tables: tables ?? (t) => t == 'MonsterCardLottery' ? table : null,
    );
    final res = await MonsterCardLotteryTask().run(ctx);
    return (res, ids);
  }

  test('VIP2 额度 2、已用 1 → 只抽 1 次池 1', () async {
    final (res, ids) = await run(
      vipLevel: 2,
      everyDay: const {'monsterCardLottery': <String, Object?>{'freeNum_1': 1}},
    );
    expect(res.ok, isTrue, reason: res.message);
    expect(ids, <Object?>[1]);
  });

  test('VIP0 额度 1、未用 → 抽 1 次', () async {
    final (_, ids) = await run(vipLevel: 0);
    expect(ids, <Object?>[1]);
  });

  test('已用 ≥ 额度 → 不抽（成功）', () async {
    final (res, ids) = await run(
      vipLevel: 2,
      everyDay: const {'monsterCardLottery': <String, Object?>{'freeNum_1': 2}},
    );
    expect(res.ok, isTrue);
    expect(ids, isEmpty);
  });

  test('VIP8 额度 3、已用 1 → 抽 2 次', () async {
    final (_, ids) = await run(
      vipLevel: 8,
      everyDay: const {'monsterCardLottery': <String, Object?>{'freeNum_1': 1}},
    );
    expect(ids, <Object?>[1, 1]);
  });

  test('服务端一拒就停手（不按旧快照把剩下的当免费继续发）', () async {
    final ids = <Object?>[];
    final ctx = TaskContext(
      onRequest: (route, body) async {
        ids.add((body as Map)['id']);
        return <String, Object?>{'code': 500, 'error': '免费次数不足'};
      },
      log: Logger()..minLevel = LogLevel.error,
      daily: daily(8, const {}),
      tables: (t) => t == 'MonsterCardLottery' ? table : null,
    );
    final res = await MonsterCardLotteryTask().run(ctx);
    expect(res.ok, isFalse);
    expect(ids, hasLength(1), reason: '第一发被拒就停，不再多发');
  });

  test('缺表 → 失败、不抽', () async {
    final (res, ids) = await run(tables: (_) => null);
    expect(res.ok, isFalse);
    expect(ids, isEmpty);
  });
}
