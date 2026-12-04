import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/tasks/cloud_ladder.dart';
import 'package:zm5/tasks/growth_login_reward.dart';
import 'package:zm5/tasks/holiday_welfare.dart';
import 'package:zm5/tasks/liveness_reward.dart';
import 'package:zm5/tasks/new_player_gift.dart';
import 'package:zm5/tasks/task.dart';
import 'package:zm5/tasks/white_dragon.dart';

/// 回归 2026-11-18 日志：这些任务声明 `BagRewards.deferred()` → 引擎不做背包预检
/// → 包满照发 → 服务端回「道具背包空间不足」→ 整个任务中止（同一次运行后面的
/// 包全变成「跳过（已中止）」）。它们的奖励其实**事前都算得出来**，现在逐个
/// 改成 `BagRewards.itemsOf`。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  DailyContext ctx({
    Map<String, Object?>? Function(String table)? tables,
    Map<int, dynamic> questMap = const <int, dynamic>{},
    Map<String, dynamic> everyDay = const <String, dynamic>{},
    Map<String, dynamic> everyWeek = const <String, dynamic>{},
    Map<String, Object?>? holidayWelfare,
    Map<String, Object?>? landingReward,
    Map<String, Object?> rawInfo = const <String, Object?>{},
    int roleLevel = 10,
  }) => DailyContext(
    slot: SlotInfo(index: 0),
    serverTime: DateTime(2026, 11, 18, 12),
    catalog: FunctionOpenCatalog(),
    questMap: questMap,
    passedLevels: const <int, int>{},
    monthCardData: null,
    liveness: 0,
    everyDay: everyDay,
    everyWeek: everyWeek,
    holidayWelfare: holidayWelfare,
    landingReward: landingReward,
    rawInfo: rawInfo,
    roleLevel: roleLevel,
    tables: tables,
  );

  test('新手有礼：可领任务的 rewardId → 道具 id；已领 / 未到天数的不算', () {
    final newPlayer = <String, Object?>{
      '980032': <String, Object?>{
        'id': 980032,
        'shopId': -1,
        'belongDay': 1,
        'order': 1,
        'level': 1,
        'rewardId': 10616,
      },
      '980033': <String, Object?>{
        'id': 980033,
        'shopId': -1,
        'belongDay': 1,
        'order': 2,
        'level': 1,
        'rewardId': 10618,
      },
    };
    final reward = <String, Object?>{
      '10616': <String, Object?>{
        'type': 'item',
        'subType': '101005006,101005102',
        'count': '3,6',
      },
      '10618': <String, Object?>{
        'type': 'item',
        'subType': '101005007',
        'count': '3',
      },
    };
    final c = ctx(
      tables: (t) => switch (t) {
        'NewPlayerTask' => newPlayer,
        'Reward' => reward,
        _ => null,
      },
      questMap: <int, dynamic>{
        980032: <String, Object?>{'id': 980032, 'taskClass': 98, 'status': 2},
        980033: <String, Object?>{'id': 980033, 'taskClass': 98, 'status': 3},
      },
    );
    expect(newPlayerGiftItemIds(c), <String>['101005006', '101005102']);
    expect(
      const NewPlayerGiftTask().info.bagRewards?.kind,
      BagRewardsKind.itemsOf,
      reason: '声明必须是 itemsOf，引擎才会预检',
    );
  });

  test('新手养成：只算每日那批里 status==2 的', () {
    final table = <String, Object?>{
      '8440001': <String, Object?>{
        'id': 4219969,
        'taskClass': 84,
        'resetType': 1,
        'rewardId': 11194,
      },
      '8440002': <String, Object?>{
        'id': 4219970,
        'taskClass': 84,
        'resetType': 1,
        'rewardId': 11195,
      },
      '8440201': <String, Object?>{
        'id': 4220041,
        'taskClass': 84,
        'resetType': 0,
        'rewardId': 11192,
      },
    };
    final reward = <String, Object?>{
      '11194': <String, Object?>{'type': 'item', 'subType': '101022099'},
      '11195': <String, Object?>{'type': 'item', 'subType': '101022100'},
      '11192': <String, Object?>{'type': 'item', 'subType': '101022075'},
    };
    final c = ctx(
      tables: (t) => switch (t) {
        'WhiteDragonTask' => table,
        'Reward' => reward,
        _ => null,
      },
      questMap: <int, dynamic>{
        8440001: <String, Object?>{'id': 8440001, 'taskClass': 84, 'status': 2},
        8440002: <String, Object?>{'id': 8440002, 'taskClass': 84, 'status': 3},
        8440201: <String, Object?>{'id': 8440201, 'taskClass': 84, 'status': 2},
      },
    );
    expect(whiteDragonItemIds(c), <String>['101022099']);
    expect(
      WhiteDragonTask().info.bagRewards?.kind,
      BagRewardsKind.itemsOf,
    );
  });

  test('盛典福利：币不占格但积分要算进档位；够档等级奖励算道具', () {
    final c = ctx(
      tables: (t) => switch (t) {
        'HolidayWelfareHelper' => <String, Object?>{
          '1': <String, Object?>{
            'activityId': 2057,
            'oneHolidayMoney': 100,
            'levelMax': 50,
          },
        },
        'HolidayWelfareTask' => <String, Object?>{
          '900001': <String, Object?>{
            'id': 900001,
            'taskClass': 95,
            'activityId': 2058,
            'rewardId': 10858,
          },
        },
        'Reward' => <String, Object?>{
          '10858': <String, Object?>{
            'type': 'coin',
            'subType': 'holidayMoney',
            'count': '30',
          },
        },
        'HolidayWelfare' => <String, Object?>{
          '1001': <String, Object?>{
            'id': 1001,
            'levelType': 1,
            'type': 'item',
            'subType': 101022092,
            'count': 5,
          },
          '1002': <String, Object?>{
            'id': 1002,
            'levelType': 1,
            'type': 'coin',
            'subType': 'holidayMoney',
            'count': 50,
          },
        },
        _ => null,
      },
      questMap: <int, dynamic>{
        900001: <String, Object?>{'id': 900001, 'taskClass': 95, 'status': 2},
      },
      holidayWelfare: <String, Object?>{
        'holidayMoney': 0,
        'open': <String, Object?>{'1': 1},
        'rewardHistory': <String, Object?>{},
      },
    );
    expect(holidayWelfareItemIds(c), <String>['101022092']);
    expect(
      HolidayWelfareTask().info.bagRewards?.kind,
      BagRewardsKind.itemsOf,
    );
  });

  test('新成长登录有礼：今天那一档行自己的 subType', () {
    final c = ctx(
      tables: (t) => switch (t) {
        'GrowthHelper' => <String, Object?>{
          '1': <String, Object?>{'growthLandingReward': 1840},
        },
        'LandingReward' => <String, Object?>{
          '101': <String, Object?>{
            'id': 101,
            'landingType': 100,
            'activityId': 1840,
            'type': 'item',
            'subType': '101001001,101018001',
            'count': '3,5',
          },
        },
        _ => null,
      },
      landingReward: <String, Object?>{
        'day': 0,
        'lastGetTime': 0,
        'activeId': 1840,
      },
    );
    expect(
      growthLandingItemIds(c),
      <String>['101001001', '101018001'],
    );
    expect(
      GrowthLoginRewardTask().info.bagRewards?.kind,
      BagRewardsKind.itemsOf,
    );
    // 今天已领 → 没有奖励，不该报占格。
    final claimed = ctx(
      tables: (t) => switch (t) {
        'GrowthHelper' => <String, Object?>{
          '1': <String, Object?>{'growthLandingReward': 1840},
        },
        'LandingReward' => <String, Object?>{
          '101': <String, Object?>{
            'id': 101,
            'landingType': 100,
            'activityId': 1840,
            'type': 'item',
            'subType': '101001001',
            'count': '3',
          },
        },
        _ => null,
      },
      landingReward: <String, Object?>{
        'day': 1,
        'lastGetTime': DateTime(2026, 11, 18, 8).millisecondsSinceEpoch,
        'activeId': 1840,
      },
    );
    expect(growthLandingItemIds(claimed), isEmpty);
  });

  test('成长之路·活跃度：任务奖励 + 够档档位（点数含本次任务所得）', () {
    final c = ctx(
      tables: (t) => switch (t) {
        'Liveness' => <String, Object?>{
          '990001': <String, Object?>{
            'id': 990001,
            'rewardId': 10415,
            'activePoint': 10,
            'order': 1,
          },
        },
        'Reward' => <String, Object?>{
          '10415': <String, Object?>{
            'type': 'item',
            'subType': '101051001',
            'count': '2',
          },
        },
        'LivenessReward' => <String, Object?>{
          '1': <String, Object?>{
            'id': 1,
            'activePoint': 30,
            'livenessType': 0,
            'type': 'item;coin',
            'subType': '101026001;holidayMoney',
            'count': '5;5',
          },
          '2': <String, Object?>{
            'id': 2,
            'activePoint': 60,
            'livenessType': 0,
            'type': 'item',
            'subType': '101026002',
            'count': '5',
          },
        },
        _ => null,
      },
      questMap: <int, dynamic>{
        990001: <String, Object?>{'id': 990001, 'taskClass': 99, 'status': 2},
      },
      everyDay: <String, dynamic>{'activePoint': 30},
    );
    // 当前 30 + 任务 10 = 40 点 → 第 1 档够、第 2 档（60）不够。
    expect(
      livenessRewardItemIds(c),
      <String>['101051001', '101026001'],
    );
    expect(
      LivenessRewardTask().info.bagRewards?.kind,
      BagRewardsKind.itemsOf,
    );
  });

  test('登云梯：奖励仍判不了，但声明「材料 / 消耗品各留 1 格」', () {
    final info = CloudLadderTask().info;
    expect(info.bagRewards?.kind, BagRewardsKind.deferred);
    expect(info.bagReserve?.material, 1);
    expect(info.bagReserve?.consume, 1);
  });
}
