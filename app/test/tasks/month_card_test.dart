import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/core/logger.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/tasks/month_card.dart';
import 'package:zm5/tasks/task.dart';

/// 月卡（批次 2 #2）：空 body `getMonthCardReward`，服务端挑可领的卡。
/// 可领 = 有卡(`info.monthCard`)、未过期、今日未领（`history` 无 `getFullDate()`）。
void main() {
  final now = DateTime(2026, 10, 11, 12);
  // `expiredTime` 是**毫秒**时间戳（官方 `Game.as` / `DateModelManager.getRemainDay`）。
  final nowMs = now.millisecondsSinceEpoch;

  DailyContext daily(Map<String, dynamic>? data) => DailyContext(
        slot: SlotInfo(index: 0),
        serverTime: now,
        catalog: FunctionOpenCatalog(),
        questMap: const <int, dynamic>{},
        passedLevels: null,
        monthCardData: data,
        liveness: 0,
      );

  Future<(TaskResult, List<String>)> run(Map<String, dynamic>? data) async {
    final routes = <String>[];
    final ctx = TaskContext(
      onRequest: (route, body) async {
        routes.add(route);
        return <String, Object?>{'code': 200};
      },
      log: Logger()..minLevel = LogLevel.error,
      daily: daily(data),
    );
    final res = await MonthCardTask().run(ctx);
    return (res, routes);
  }

  test('有效月卡且今日未领 → 发一次空 body getMonthCardReward', () async {
    final (res, routes) = await run({
      '1': <String, Object?>{
        'expiredTime': nowMs + 86400000,
        'history': <String, Object?>{'2026/10/10': true},
      },
    });
    expect(res.ok, isTrue, reason: res.message);
    expect(routes, <String>['scene.activityHandler.getMonthCardReward']);
  });

  test('今日已领（history 含 getFullDate）→ 不发包、成功', () async {
    final (res, routes) = await run({
      '1': <String, Object?>{
        'expiredTime': nowMs + 86400000,
        'history': <String, Object?>{'2026/10/11': true},
      },
    });
    expect(res.ok, isTrue);
    expect(routes, isEmpty);
  });

  test('已过期 → 不发包、成功', () async {
    final (res, routes) = await run({
      '1': <String, Object?>{'expiredTime': nowMs - 1},
    });
    expect(res.ok, isTrue);
    expect(routes, isEmpty);
  });

  test('未购买（null）/ 空 → 不发包、成功', () async {
    expect((await run(null)).$2, isEmpty);
    expect((await run(<String, dynamic>{})).$2, isEmpty);
  });

  test('getFullDate 不补零：10 月 11 日键是 2026/10/11', () {
    expect(monthCardHasClaimable({
      '1': <String, Object?>{
        'expiredTime': nowMs + 86400000,
        'history': <String, Object?>{'2026/10/5': true},
      },
    }, now), isTrue);
  });

  test('今日已领（history 含今天）→ monthCardHasClaimable=false（不可领）', () {
    expect(monthCardHasClaimable({
      '1': <String, Object?>{
        'expiredTime': nowMs + 86400000,
        'history': <String, Object?>{'2026/10/11': true},
      },
    }, now), isFalse);
  });

  test('expiredTime 是毫秒：比「现在」晚 2 天即为有效（不再当天量/秒算错）', () {
    // 官方毫秒形态（`Game.as`：expiredTime:1736928135334）。若当秒用，这个值
    // 会变成 2000 多万天以后；按毫秒算才是「还有 2 天」。
    expect(monthCardHasClaimable({
      '1': <String, Object?>{'expiredTime': nowMs + 2 * 86400000},
    }, now), isTrue);
  });
}
