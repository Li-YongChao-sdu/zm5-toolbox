import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/domain/function_open.dart';
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/tasks/daily_task_gift.dart';
import 'package:zm5/tasks/holiday_welfare.dart';
import 'package:zm5/tasks/pet_collect.dart';
import 'package:zm5/tasks/registry.dart';
import 'package:zm5/tasks/task.dart';
import 'package:zm5/tasks/weekend_online.dart';
import 'package:zm5/tasks/white_dragon.dart';

/// `TaskInfo.isFinished`（「今天这个任务做完了吗」）—— 后台续跑的**唯一判据**。
///
/// 用户 2026-10-25 拍板：候领 / 循环合到一套模型里 —— 跑完一趟就问任务自己
/// 「今天还有没有没做完的」，不再按四态（给用户看的状态芯片）推导；
/// 「循环」的意义就是做那种**没有上限**的任务（灵宠采集采完还能再开）。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // ---------------------------------------------------------------- 守卫

  test('进后台的任务必须自己回答「今天做完了吗」', () {
    final missing = <String>[];
    for (final type in taskRegistry.keys) {
      final info = getDailyTaskInfo(type);
      if (info == null) continue;
      if (info.background == TaskBackgroundMode.none) continue;
      if (info.isFinished == null) missing.add(type);
    }
    expect(
      missing,
      isEmpty,
      reason: '这些任务进了后台队列，却没实现 TaskInfo.isFinished → '
          '后台只能靠四态猜它做完没有（$missing）',
    );
  });

  // ---------------------------------------------------------------- 灵宠采集

  test('灵宠采集：永远没做完（循环的意义就是这种没有上限的任务）', () {
    expect(petCollectFinished(_ctx(), const <String, Object?>{}), isFalse);
  });

  // ---------------------------------------------------------------- 永久时装

  group('永久时装', () {
    test('今天还能签到 → 没做完', () {
      final ctx = _ctx(
        tables: _giftTables,
        dailyTaskSpecial: <String, Object?>{'lastSignInTime': 0},
      );
      expect(dailyTaskGiftFinished(ctx, const <String, Object?>{}), isFalse);
    });

    test('签到过、在线奖励已领 → 做完了', () {
      final now = DateTime(2026, 10, 25, 12);
      final ctx = _ctx(
        now: now,
        tables: _giftTables,
        dailyTaskSpecial: <String, Object?>{
          'lastSignInTime': DateTime(2026, 10, 25).millisecondsSinceEpoch,
        },
        questMap: <int, dynamic>{
          970002: <String, Object?>{'id': 970002, 'status': 3},
        },
      );
      expect(dailyTaskGiftFinished(ctx, const <String, Object?>{}), isTrue);
    });

    test('在线奖励还在计时 → 没做完', () {
      final ctx = _ctx(
        tables: _giftTables,
        dailyTaskSpecial: <String, Object?>{
          'lastSignInTime': DateTime(2026, 10, 25).millisecondsSinceEpoch,
        },
        questMap: <int, dynamic>{
          970002: <String, Object?>{'id': 970002, 'status': 1},
        },
      );
      expect(dailyTaskGiftFinished(ctx, const <String, Object?>{}), isFalse);
    });
  });

  // ---------------------------------------------------------------- 新手养成

  group('新手养成', () {
    test('每日任务还有进行中的 → 没做完（后台等你打完再来领）', () {
      final ctx = _ctx(
        tables: _wdTables,
        whiteDragon: <String, Object?>{
          'activityId': 1858,
          'expiredTime': DateTime(2026, 12, 31).millisecondsSinceEpoch,
        },
        questMap: <int, dynamic>{
          8440001: <String, Object?>{
            'id': 8440001,
            'taskClass': 84,
            'status': 1,
          },
        },
      );
      expect(whiteDragonFinished(ctx, const <String, Object?>{}), isFalse);
    });

    test('每日任务全领完 → 做完了', () {
      final ctx = _ctx(
        tables: _wdTables,
        whiteDragon: <String, Object?>{
          'activityId': 1858,
          'expiredTime': DateTime(2026, 12, 31).millisecondsSinceEpoch,
        },
        questMap: <int, dynamic>{
          8440001: <String, Object?>{
            'id': 8440001,
            'taskClass': 84,
            'status': 3,
          },
        },
      );
      expect(whiteDragonFinished(ctx, const <String, Object?>{}), isTrue);
    });

    test('活动已结束 → 今天不用再跑', () {
      final ctx = _ctx(
        tables: _wdTables,
        whiteDragon: <String, Object?>{
          'activityId': 1858,
          'expiredTime': DateTime(2026, 1, 1).millisecondsSinceEpoch,
        },
        questMap: <int, dynamic>{
          8440001: <String, Object?>{
            'id': 8440001,
            'taskClass': 84,
            'status': 1,
          },
        },
      );
      expect(whiteDragonFinished(ctx, const <String, Object?>{}), isTrue);
    });
  });

  // ---------------------------------------------------------------- 周末在线

  group('周末在线', () {
    test('还有档位在计时 → 没做完（到点还能领）', () {
      final ctx = _ctx(
        now: DateTime(2026, 10, 25, 12), // 周日
        tables: _owTables,
        catalog: _Catalog(activity: _weekendActivity('0;5;6')),
        questMap: <int, dynamic>{
          960001: <String, Object?>{'id': 960001, 'status': 3},
          960002: <String, Object?>{'id': 960002, 'status': 1},
        },
      );
      expect(weekendOnlineRewardsFinished(ctx, const <String, Object?>{}), isFalse);
    });

    test('档位全领完 → 做完了', () {
      final ctx = _ctx(
        now: DateTime(2026, 10, 25, 12),
        tables: _owTables,
        catalog: _Catalog(activity: _weekendActivity('0;5;6')),
        questMap: <int, dynamic>{
          960001: <String, Object?>{'id': 960001, 'status': 3},
          960002: <String, Object?>{'id': 960002, 'status': 3},
        },
      );
      expect(weekendOnlineRewardsFinished(ctx, const <String, Object?>{}), isTrue);
    });

    test('今天不是开放日 → 今天不用再跑（不挂在队列里等一整个工作日）', () {
      final ctx = _ctx(
        now: DateTime(2026, 10, 19, 12), // 周一
        tables: _owTables,
        catalog: _Catalog(activity: _weekendActivity('0;5;6')),
        questMap: <int, dynamic>{
          960001: <String, Object?>{'id': 960001, 'status': 3},
          960002: <String, Object?>{'id': 960002, 'status': 1},
        },
      );
      expect(weekendOnlineRewardsFinished(ctx, const <String, Object?>{}), isTrue);
    });
  });

  // ---------------------------------------------------------------- 盛典福利

  group('盛典福利', () {
    test('还有可领的盛典任务 → 没做完', () {
      final ctx = _ctx(
        tables: _holidayTables,
        catalog: _Catalog(activity: _holidayActivity(open: true)),
        holidayWelfare: <String, Object?>{'holidayMoney': 0},
        questMap: <int, dynamic>{
          9554001: <String, Object?>{
            'id': 9554001,
            'taskClass': 95,
            'status': 2,
          },
        },
      );
      expect(holidayWelfareFinished(ctx, const <String, Object?>{}), isFalse);
    });

    test('任务与等级奖励全领完 → 做完了', () {
      final ctx = _ctx(
        tables: _holidayTables,
        catalog: _Catalog(activity: _holidayActivity(open: true)),
        holidayWelfare: <String, Object?>{
          'holidayMoney': 0,
          'rewardHistory': <String, Object?>{'1001': 1},
        },
        questMap: <int, dynamic>{
          9554001: <String, Object?>{
            'id': 9554001,
            'taskClass': 95,
            'status': 3,
          },
        },
      );
      expect(holidayWelfareFinished(ctx, const <String, Object?>{}), isTrue);
    });

    test('活动已结束 → 今天不用再跑', () {
      final ctx = _ctx(
        tables: _holidayTables,
        catalog: _Catalog(activity: _holidayActivity(open: false)),
        holidayWelfare: <String, Object?>{'holidayMoney': 0},
        questMap: <int, dynamic>{
          9554001: <String, Object?>{
            'id': 9554001,
            'taskClass': 95,
            'status': 2,
          },
        },
      );
      expect(holidayWelfareFinished(ctx, const <String, Object?>{}), isTrue);
    });
  });
}

// ------------------------------------------------------------------ 夹具

class _Catalog implements FunctionOpenCatalogBase {
  _Catalog({this.activity});

  final ActivityEntry? activity;

  @override
  Future<void> load() async {}

  @override
  ActivityEntry? getActivity(int id) => activity;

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
  }) => UnlockResult.unlocked();
}

ActivityEntry _weekendActivity(String weekDay) => ActivityEntry(
  id: kWeekendOnlineActivityId,
  name: '周末在线',
  shelfTime: '2026/1/1-00:00:00',
  underTime: '2035/12/31-23:59:59',
  weekDay: weekDay,
  posName: '0;0;onlineReward',
);

ActivityEntry _holidayActivity({required bool open}) => ActivityEntry(
  id: 2057,
  name: '2026秋枫盛典',
  shelfTime: open ? '2026/10/10-00:00:00' : '2026/9/1-00:00:00',
  underTime: open ? '2026/12/13-23:59:59' : '2026/9/30-23:59:59',
  weekDay: '0;1;2;3;4;5;6',
  posName: '0;0;holidayWelfare',
);

DailyContext _ctx({
  DateTime? now,
  Object? Function(String)? tables,
  Object? catalog,
  Map<int, dynamic> questMap = const <int, dynamic>{},
  Object? dailyTaskSpecial,
  Object? holidayWelfare,
  Object? whiteDragon,
}) => DailyContext(
  slot: SlotInfo(index: 0),
  serverTime: now ?? DateTime(2026, 10, 25, 12),
  catalog: (catalog as FunctionOpenCatalogBase?) ?? _Catalog(),
  questMap: questMap,
  passedLevels: const <int, int>{},
  monthCardData: null,
  liveness: 0,
  dailyTaskSpecial: dailyTaskSpecial,
  holidayWelfare: holidayWelfare,
  whiteDragon: whiteDragon,
  tables: tables,
);

/// 永久时装用的最小表：`Common` 指到 helper 行，`DailyTaskHelper` 给截止天数。
const Map<String, Object?> _giftCommon = <String, Object?>{
  '1': <String, Object?>{'dailyTaskSpecial': 10115110},
};
const Map<String, Object?> _giftHelper = <String, Object?>{
  '10115110': <String, Object?>{
    'id': 10115110,
    'activityId': 496,
    'continueTime': 150,
  },
};
const Map<String, Object?> _giftTask = <String, Object?>{
  '970002': <String, Object?>{'id': 970002, 'targetNum': 1200, 'targetId': 0},
};

Object? _giftTables(String t) => switch (t) {
  'Common' => _giftCommon,
  'DailyTaskHelper' => _giftHelper,
  'DailyTask' => _giftTask,
  _ => null,
};

/// 新手养成：每日那批的最小一行（表键 = 存档里的任务 id）。
const Map<String, Object?> _wdTask = <String, Object?>{
  '8440001': <String, Object?>{
    'id': 4219969,
    'taskClass': 84,
    'resetType': 1,
    'rewardId': 11164,
    'name': '在线10分钟',
  },
};

Object? _wdTables(String t) => switch (t) {
  'WhiteDragonTask' => _wdTask,
  _ => null,
};

/// 周末在线：一条 buff 档（960001）+ 一条时间档（960002）。
const Map<String, Object?> _owTable = <String, Object?>{
  '960001': <String, Object?>{
    'id': 960001,
    'taskClass': 96,
    'targetNum': 1,
    'rewardId': 9001,
    'describe': '在线0分钟',
  },
  '960002': <String, Object?>{
    'id': 960002,
    'taskClass': 96,
    'targetNum': 120,
    'rewardId': 9002,
    'describe': '在线2分钟',
  },
};
const Map<String, Object?> _owReward = <String, Object?>{
  '9001': <String, Object?>{'id': 9001, 'type': 'buff'},
  '9002': <String, Object?>{'id': 9002, 'type': 'item'},
};

Object? _owTables(String t) => switch (t) {
  'OnlineReward' => _owTable,
  'Reward' => _owReward,
  _ => null,
};

/// 盛典：一个有效期内的 helper + 一条每日任务 + 一档等级奖励（免费档）。
const Map<String, Object?> _holidayHelper = <String, Object?>{
  '1': <String, Object?>{
    'id': 1,
    'activityId': 2057,
    'oneHolidayMoney': 100,
    'levelMax': 70,
    'activityTimeId': '2058',
    'labelNames': '每日挑战',
  },
};
const Map<String, Object?> _holidayLevel = <String, Object?>{
  '1001': <String, Object?>{
    'id': 1001,
    'levelType': 1,
    'type': 'item',
    'subType': 50515570,
    'count': 1,
    'describe': '烟花',
  },
};
const Map<String, Object?> _holidayTask = <String, Object?>{
  '9554001': <String, Object?>{
    'id': 9554001,
    'taskClass': 95,
    'activityId': 2058,
    'rewardId': 10857,
    'describe': '累计在线15分钟',
  },
};

Object? _holidayTables(String t) => switch (t) {
  'HolidayWelfareHelper' => _holidayHelper,
  'HolidayWelfare' => _holidayLevel,
  'HolidayWelfareTask' => _holidayTask,
  _ => null,
};
