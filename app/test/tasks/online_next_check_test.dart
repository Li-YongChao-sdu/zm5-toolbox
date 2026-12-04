import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/tasks/daily_task_gift.dart';
import 'package:zm5/tasks/holiday_welfare.dart';
import 'package:zm5/tasks/service/online_progress.dart';
import 'package:zm5/tasks/task.dart';
import 'package:zm5/tasks/weekend_online.dart';

/// 在线任务「下一次值得检查的时刻」（`nextCheckAt`）的三条口径：
/// **可领 → 现在；进行中 + 快照 → 快照时刻 + 剩余秒；算不出 → null**。
///
/// 返回值一律是**服务器时间**（调用方 `BackgroundService` 再用
/// `localFromServer` 按差值换成本机计时），这里用远离本机真实时间的
/// 固定 `serverTime` 来证明函数没有偷看 `DateTime.now()`。

DailyContext _ctx({
  required DateTime serverTime,
  Map<int, dynamic> questMap = const <int, dynamic>{},
  Map<int, QuestProgressSnapshot> snaps =
      const <int, QuestProgressSnapshot>{},
  Object? Function(String table)? tables,
}) => DailyContext(
  slot: SlotInfo(index: 0),
  serverTime: serverTime,
  catalog: FunctionOpenCatalog(),
  questMap: questMap,
  progressSnaps: snaps,
  passedLevels: null,
  monthCardData: null,
  liveness: 0,
  tables: tables,
);

/// 周末在线档位（只留 2 分钟档 + 累计档；累计档没有时间差）。
const Map<String, Object?> _onlineReward = <String, Object?>{
  '960002': <String, Object?>{
    'id': 960002,
    'taskClass': 96,
    'targetId': 3,
    'targetNum': 120,
    'describe': '在线2分钟',
  },
  '960006': <String, Object?>{
    'id': 960006,
    'taskClass': 96,
    'targetId': 0,
    'targetNum': 0,
    'describe': '累计领取5档',
  },
};

Object? _dailyTables(String table) => switch (table) {
  'DailyTask' => <String, Object?>{
    '970002': <String, Object?>{
      'id': 970002,
      'targetId': 7,
      'targetNum': 1200,
    },
  },
  _ => null,
};

const Map<String, Object?> _holidayTask = <String, Object?>{
  // 累计在线 15 分钟（taskType=27、targetNum 单位秒）。
  '9554001': <String, Object?>{
    'id': 9554001,
    'taskClass': 95,
    'taskType': 27,
    'targetId': 5,
    'targetNum': 900,
  },
  // 挑战类：不按时间推导，nextCheckAt 不该看它。
  '9554002': <String, Object?>{
    'id': 9554002,
    'taskClass': 95,
    'taskType': 1,
    'targetId': 0,
    'targetNum': 1,
  },
};

Object? _holidayTables(String table) => switch (table) {
  'HolidayWelfareTask' => _holidayTask,
  _ => null,
};

void main() {
  group('weekendOnlineNextCheckAt', () {
    final tiers = weekendOnlineTiers(_onlineReward);
    final now = DateTime(2031, 1, 2, 3, 4, 5); // 明显不是本机真实时间

    test('有档位可领 → 现在（服务器时间）', () {
      final at = weekendOnlineNextCheckAt(
        tiers,
        <int, dynamic>{
          960002: <String, Object?>{'status': 2},
        },
        const <int, QuestProgressSnapshot>{},
        now,
      );
      expect(at, isNotNull);
      expect(at!.isAtSameMomentAs(now), isTrue,
          reason: '可领 = 现在就值得检查；且必须原样用服务器时间，不换成本机时间');
    });

    test('进行中 + 快照 → 快照时刻 + 剩余秒', () {
      final snapAt = now.subtract(const Duration(seconds: 30));
      final at = weekendOnlineNextCheckAt(
        tiers,
        <int, dynamic>{
          960002: <String, Object?>{'status': 1},
        },
        <int, QuestProgressSnapshot>{
          960002: QuestProgressSnapshot(<Object?, Object?>{3: 30}, snapAt),
        },
        now,
      );
      // 还差 120 - 30 = 90 秒；快照是 30 秒前 → 60 秒后到期，再 +5 秒领取余量。
      expect(at, now.add(const Duration(seconds: 65)));
    });

    test('进行中但算不出（无快照）→ null', () {
      expect(
        weekendOnlineNextCheckAt(
          tiers,
          <int, dynamic>{
            960002: <String, Object?>{'status': 1},
          },
          const <int, QuestProgressSnapshot>{},
          now,
        ),
        isNull,
      );
    });

    test('已领完 / 只剩累计档 → null（不猜时间）', () {
      expect(
        weekendOnlineNextCheckAt(
          tiers,
          <int, dynamic>{
            960002: <String, Object?>{'status': 3},
            960006: <String, Object?>{'status': 1},
          },
          const <int, QuestProgressSnapshot>{},
          now,
        ),
        isNull,
      );
    });
  });

  group('dailyOnlineNextCheckAt', () {
    final now = DateTime(2031, 1, 2, 3, 4, 5);

    test('可领 → 现在（服务器时间）', () {
      final ctx = _ctx(
        serverTime: now,
        questMap: <int, dynamic>{
          kDailyOnlineTaskId: <String, Object?>{'status': 2},
        },
        tables: _dailyTables,
      );
      final at = dailyOnlineNextCheckAt(ctx);
      expect(at, isNotNull);
      expect(at!.isAtSameMomentAs(now), isTrue);
    });

    test('快照推导已够 → 现在（clamp 到服务器当前时刻）', () {
      final snapAt = now.subtract(const Duration(seconds: 600));
      final ctx = _ctx(
        serverTime: now,
        questMap: <int, dynamic>{
          kDailyOnlineTaskId: <String, Object?>{'status': 1},
        },
        snaps: <int, QuestProgressSnapshot>{
          kDailyOnlineTaskId: QuestProgressSnapshot(
            <Object?, Object?>{7: 600},
            snapAt,
          ),
        },
        tables: _dailyTables,
      );
      // 600 + 600 = 1200 刚到门槛，还要过 5 秒领取余量（不抢跑）→ 现在是 5 秒后。
      expect(dailyOnlineNextCheckAt(ctx), now.add(const Duration(seconds: 5)));
    });

    test('进行中 + 快照（还差一半）→ 到期时刻', () {
      final snapAt = now.subtract(const Duration(seconds: 600));
      final ctx = _ctx(
        serverTime: now,
        questMap: <int, dynamic>{
          kDailyOnlineTaskId: <String, Object?>{'status': 1},
        },
        snaps: <int, QuestProgressSnapshot>{
          kDailyOnlineTaskId: QuestProgressSnapshot(
            <Object?, Object?>{7: 0},
            snapAt,
          ),
        },
        tables: _dailyTables,
      );
      expect(
        dailyOnlineNextCheckAt(ctx),
        now.add(const Duration(seconds: 605)),
        reason: '还差 600 秒 + 5 秒领取余量',
      );
    });

    test('无快照 / 无配置行 / 已领 → null', () {
      final noSnap = _ctx(
        serverTime: now,
        questMap: <int, dynamic>{
          kDailyOnlineTaskId: <String, Object?>{'status': 1},
        },
        tables: _dailyTables,
      );
      expect(dailyOnlineNextCheckAt(noSnap), isNull);

      final noRow = _ctx(
        serverTime: now,
        questMap: <int, dynamic>{
          kDailyOnlineTaskId: <String, Object?>{'status': 1},
        },
      );
      expect(dailyOnlineNextCheckAt(noRow), isNull);

      final claimed = _ctx(
        serverTime: now,
        questMap: <int, dynamic>{
          kDailyOnlineTaskId: <String, Object?>{'status': 3},
        },
        tables: _dailyTables,
      );
      expect(dailyOnlineNextCheckAt(claimed), isNull);
    });
  });

  group('holidayNextCheckAt', () {
    final now = DateTime(2031, 1, 2, 3, 4, 5);

    test('可领 → 现在（服务器时间）', () {
      final ctx = _ctx(
        serverTime: now,
        questMap: <int, dynamic>{
          9554001: <String, Object?>{
            'id': 9554001,
            'taskClass': 95,
            'status': 2,
          },
        },
        tables: _holidayTables,
      );
      final at = holidayNextCheckAt(ctx);
      expect(at, isNotNull);
      expect(at!.isAtSameMomentAs(now), isTrue);
    });

    test('进行中 + 快照 → 快照时刻 + 剩余秒', () {
      final snapAt = now.subtract(const Duration(seconds: 300));
      final ctx = _ctx(
        serverTime: now,
        questMap: <int, dynamic>{
          9554001: <String, Object?>{
            'id': 9554001,
            'taskClass': 95,
            'status': 1,
          },
        },
        snaps: <int, QuestProgressSnapshot>{
          9554001: QuestProgressSnapshot(<Object?, Object?>{5: 300}, snapAt),
        },
        tables: _holidayTables,
      );
      // 900 - 300 = 600 秒；快照是 300 秒前 → 300 秒后到期，再 +5 秒领取余量。
      expect(holidayNextCheckAt(ctx), now.add(const Duration(seconds: 305)));
    });

    test('无快照 / 非累计在线型 → null', () {
      final noSnap = _ctx(
        serverTime: now,
        questMap: <int, dynamic>{
          9554001: <String, Object?>{
            'id': 9554001,
            'taskClass': 95,
            'status': 1,
          },
        },
        tables: _holidayTables,
      );
      expect(holidayNextCheckAt(noSnap), isNull);

      // 挑战类即便可领也不该给时间点（只认 taskType==27）。
      final notTime = _ctx(
        serverTime: now,
        questMap: <int, dynamic>{
          9554002: <String, Object?>{
            'id': 9554002,
            'taskClass': 95,
            'status': 2,
          },
        },
        tables: _holidayTables,
      );
      expect(holidayNextCheckAt(notTime), isNull);
    });
  });
}
