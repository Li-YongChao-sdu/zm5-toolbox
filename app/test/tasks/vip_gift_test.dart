import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/core/logger.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/tasks/task.dart';
import 'package:zm5/tasks/vip_gift.dart';

/// VIP 每日礼包（每日的那个）：`scene.giftHandler.getGift {giftId}`，
/// giftId = `VIP[等级].giftBagId`（`GiftBag.timeType==1`）；已领 = `everyDaySetting.gift` 含该 id。
void main() {
  final vip = <String, Object?>{
    '1': <String, Object?>{'id': 1, 'giftBagId': 1, 'vipGiftBagId': 8},
    '3': <String, Object?>{'id': 3, 'giftBagId': 3, 'vipGiftBagId': 10},
  };

  DailyContext daily(int vipLevel, Map<String, Object?> everyDay,
          {Map<String, Object?> everyWeek = const {}}) =>
      DailyContext(
        slot: SlotInfo(index: 0),
        serverTime: DateTime(2026, 10, 12),
        catalog: FunctionOpenCatalog(),
        questMap: const {},
        passedLevels: null,
        monthCardData: null,
        liveness: 0,
        vipLevel: vipLevel,
        everyDay: everyDay,
        everyWeek: everyWeek,
        tables: (t) => t == 'VIP' ? vip : null,
      );

  Future<(TaskResult, List<(String, Object?)>)> run({
    int vipLevel = 0,
    Map<String, Object?> everyDay = const {},
    Map<String, Object?> everyWeek = const {},
  }) async {
    final calls = <(String, Object?)>[];
    final ctx = TaskContext(
      onRequest: (route, body) async {
        calls.add((route, body));
        return <String, Object?>{'code': 200};
      },
      log: Logger()..minLevel = LogLevel.error,
      daily: daily(vipLevel, everyDay, everyWeek: everyWeek),
      tables: (t) => t == 'VIP' ? vip : null,
    );
    final res = await VipDailyGiftTask().run(ctx);
    return (res, calls);
  }

  test('未开通 VIP → 不发包', () async {
    final (res, calls) = await run(vipLevel: 0);
    expect(res.ok, isTrue);
    expect(calls, isEmpty);
  });

  test('VIP3 未领 → getGift {giftId:3}', () async {
    final (res, calls) = await run(vipLevel: 3);
    expect(res.ok, isTrue, reason: res.message);
    expect(calls.single.$1, 'scene.giftHandler.getGift');
    expect(calls.single.$2, <String, Object?>{'giftId': 3});
  });

  test('今日已领 → 不发包', () async {
    final (res, calls) = await run(
      vipLevel: 3,
      everyDay: const {
        'gift': <String, Object?>{'3': '3'},
      },
    );
    expect(res.ok, isTrue);
    expect(calls, isEmpty);
  });

  test('只有**周**礼包记录（官方三处合并）→ 也算已领、不发包', () async {
    final (res, calls) = await run(
      vipLevel: 3,
      everyWeek: const {
        'gift': <String, Object?>{'3': '3'},
      },
    );
    expect(res.ok, isTrue);
    expect(calls, isEmpty);
  });

  test('缺 VIP 表 → 失败、不发包', () async {
    final ctx = TaskContext(
      onRequest: (route, body) async => <String, Object?>{'code': 200},
      log: Logger()..minLevel = LogLevel.error,
      daily: daily(3, const {}),
      tables: (_) => null,
    );
    final res = await VipDailyGiftTask().run(ctx);
    expect(res.ok, isFalse);
  });
}
