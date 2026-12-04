import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/core/logger.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/tasks/pet_elf_lottery.dart';
import 'package:zm5/tasks/task.dart';

/// 聚灵（批次 2 #6）：**只抽每日免费**，用尽即停。
/// 免费额度 `PetElfLottery[id].vipFreeNum[vipLevel]`，已用
/// `everyDaySetting.petElfLottery[id]`（`PELLotteryView.as:108-113`）。
void main() {
  final table = <String, Object?>{
    '1': <String, Object?>{'id': '1', 'vipFreeNum': '0;0;0;0;0;0;1;1;1'},
    '2': <String, Object?>{'id': '2', 'vipFreeNum': '0;0;0;0;0;0;0;0;0'},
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
      tables: tables ?? (t) => t == 'PetElfLottery' ? table : null,
    );
    final res = await PetElfLotteryTask().run(ctx);
    return (res, ids);
  }

  test('VIP6 额度 1、未用 → 抽 1 次池 1', () async {
    final (res, ids) = await run(vipLevel: 6);
    expect(res.ok, isTrue, reason: res.message);
    expect(ids, <Object?>[1]);
  });

  test('VIP6、已用 1 → 不抽（成功）', () async {
    final (res, ids) = await run(
      vipLevel: 6,
      everyDay: const {'petElfLottery': <String, Object?>{'1': 1}},
    );
    expect(res.ok, isTrue);
    expect(ids, isEmpty);
  });

  test('VIP0 额度 0 → 不抽', () async {
    final (_, ids) = await run(vipLevel: 0);
    expect(ids, isEmpty);
  });

  test('缺表 → 失败、不抽', () async {
    final (res, ids) = await run(tables: (_) => null);
    expect(res.ok, isFalse);
    expect(ids, isEmpty);
  });

  test('服务端一拒就停手（不按旧快照把剩下的当免费继续发）', () async {
    final two = <String, Object?>{
      '1': <String, Object?>{'id': '1', 'vipFreeNum': '0;0;0;0;0;0;2;2;2'},
    };
    final ids = <Object?>[];
    final ctx = TaskContext(
      onRequest: (route, body) async {
        ids.add((body as Map)['id']);
        return <String, Object?>{'code': 500, 'error': '免费次数不足'};
      },
      log: Logger()..minLevel = LogLevel.error,
      daily: daily(6, const {}),
      tables: (t) => t == 'PetElfLottery' ? two : null,
    );
    final res = await PetElfLotteryTask().run(ctx);
    expect(res.ok, isFalse);
    expect(ids, hasLength(1), reason: '第一发被拒就停，不再多发（那会动到收费材料）');
  });
}
