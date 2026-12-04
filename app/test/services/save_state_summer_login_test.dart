import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/core/clock.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/services/save_state.dart';
import 'package:zm5/tasks/login_reward.dart';
import 'package:zm5/tasks/service/rules/login_reward.dart';
import 'package:zm5/tasks/task.dart';

/// bug#4：登录 15 天好礼领完仍提示「可领」。
///
/// 根因：领取回包**自带最新存档**（官方 `LR15Proxy.rewardOneBack` → `LR15Manager.initData`
/// 读 `param1.summerLogin[activityId]`），但镜像 `SaveState.applyResponse` 只合并了
/// quest / everyDaySetting / 背包……**唯独没有 `summerLogin`** → `totalReward` 永久冻在
/// 进档那一份 → `loginRewardClaimableDays` 永远认为还有没领的天。
///
/// 这里钉死：回包带 `summerLogin` → 并进镜像（按活动 id 整块替换、其它活动保留）→
/// 可领天号变空、`LoginRewardRule.isCompleted` 变 true。
void main() {
  final clock = FakeClock(DateTime(2026, 10, 20, 10));
  const actId = 2042;

  /// `totalReward` 形状 = 官方存档：`{天号: 1}`（已领的天号）。
  Map<String, Object?> dayRewards(int from, int to) => <String, Object?>{
        for (var d = from; d <= to; d++) '$d': 1,
      };

  Object? Function(String) tables() => (t) => switch (t) {
        'LandingReward15Helper' => <String, Object?>{
            '1': <String, Object?>{'activityId': actId, 'day': 15},
          },
        'LandingReward15' => <String, Object?>{
            for (var d = 1; d <= 15; d++)
              '$d': <String, Object?>{
                'id': d,
                'day': d,
                'levelType': 1,
                'subType': '101001001',
                'count': 1,
              },
          },
        _ => null,
      };

  /// 进档那一刻：本期只领了第 1 天；另有一个「别的期」活动，合并时必须保留。
  SaveState entered() => SaveState(clock)
    ..enter(0, <String, Object?>{
      'code': 200,
      'info': <String, Object?>{
        'serverTime': clock.now().millisecondsSinceEpoch,
        'p1': <String, Object?>{'name': '悟空', 'level': 100},
        'summerLogin': <String, Object?>{
          '$actId': <String, Object?>{
            'days': 15,
            'zhizun': 0,
            'totalReward': dayRewards(1, 1),
          },
          '2000': <String, Object?>{
            'days': 3,
            'zhizun': 0,
            'totalReward': <String, Object?>{'1': 1},
          },
        },
      },
    });

  DailyContext ctxOf(SaveState s) => DailyContext(
        slot: SlotInfo(index: 0, roleLevel: 100),
        serverTime: clock.now(),
        catalog: FunctionOpenCatalog(),
        questMap: const <int, dynamic>{},
        passedLevels: null,
        monthCardData: null,
        liveness: 0,
        summerLogin: s.info?['summerLogin'],
        tables: tables(),
      );

  final taskInfo = DailyTaskInfo.fromTaskInfo(
    const LoginRewardTask().info,
    rules: const <String>['loginReward'],
  );

  test('领取回包自带的 summerLogin 并进镜像（按活动 id 整块替换、其它活动保留）', () {
    final s = entered();
    s.applyResponse(
      LoginRewardTask.routeClaimAll,
      <String, Object?>{
        'code': 200,
        'summerLogin': <String, Object?>{
          '$actId': <String, Object?>{
            'days': 15,
            'zhizun': 0,
            'totalReward': dayRewards(1, 15),
          },
        },
      },
    );
    final sl = s.info!['summerLogin'] as Map;
    expect((sl['$actId'] as Map)['totalReward'], dayRewards(1, 15));
    expect(
      (sl['2000'] as Map)['totalReward'],
      <String, Object?>{'1': 1},
      reason: '别的期活动不能被这期回包擦掉',
    );
  });

  test('合并后：可领天号变空、登录有礼判「已完成」（回归 bug#4）', () {
    final s = entered();
    final rows = loginRewardRows(tables()('LandingReward15'));

    final before = loginRewardData(ctxOf(s).summerLogin, actId)!;
    expect(
      loginRewardClaimableDays(rows, before.days, before.claimed),
      isNotEmpty,
      reason: '进档那份只领了第 1 天 → 还提示可领',
    );
    expect(LoginRewardRule().isCompleted(ctxOf(s), taskInfo), isFalse);

    s.applyResponse(
      LoginRewardTask.routeClaimAll,
      <String, Object?>{
        'code': 200,
        'summerLogin': <String, Object?>{
          '$actId': <String, Object?>{
            'days': 15,
            'zhizun': 0,
            'totalReward': dayRewards(1, 15),
          },
        },
      },
    );

    final after = loginRewardData(ctxOf(s).summerLogin, actId)!;
    expect(after.claimed, hasLength(15));
    expect(loginRewardClaimableDays(rows, after.days, after.claimed), isEmpty);
    expect(LoginRewardRule().isCompleted(ctxOf(s), taskInfo), isTrue);
  });
}
