import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/tasks/service/executability_engine.dart';
import 'package:zm5/tasks/task.dart';

/// 「待完成」与「不可执行原因」不再叠报（用户 2026-10-22 拍板）：
/// 活动已结束 = 玩法不存在，`pending` 必须与 `check` 共用同一道过期门让位 ——
/// 展示层虽是 check 压过 pending（`docs/TASK-FACES.md`「判定顺序」），
/// 但规则层 `ExecutabilityResult.pending` 仍算出 true，会被拿去叠副原因。
/// 这里钉死三个任务：新手养成 / 永久时装 / 周末在线（防御性）。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('新手养成：活动过期后 pending 不再报「今日进行中」', () {
    // 每日那批（taskClass==84 && resetType==1）最小一行：存档 quest id = 表键。
    const wdTable = <String, Object?>{
      '8440001': <String, Object?>{
        'id': 4219969,
        'taskClass': 84,
        'resetType': 1,
        'rewardId': 11164,
        'name': '在线10分钟',
        'describe': '登录游戏',
        'targetNum': '1',
      },
    };
    Object? wdTables(String t) => t == 'WhiteDragonTask' ? wdTable : null;
    // expiredTime 过去时（官方 `ToolProxy.as:436-440` 写存的毫秒）。
    final wdPastMs = DateTime(2026, 1, 1).millisecondsSinceEpoch;

    final engine = ExecutabilityEngine(FunctionOpenCatalog());
    final info = getDailyTaskInfo('white_dragon')!;

    test('活动已过期 + 每日任务仍进行中 → 不可执行（pending=false）', () {
      final r = engine.evaluate(
        info,
        DailyContext(
          slot: SlotInfo(index: 0),
          serverTime: DateTime(2026, 10, 15),
          catalog: FunctionOpenCatalog(),
          questMap: <int, dynamic>{
            8440001: <String, Object?>{
              'id': 8440001, 'taskClass': 84, 'status': 1,
            },
          },
          passedLevels: const <int, int>{},
          monthCardData: null,
          liveness: 0,
          whiteDragon: <String, Object?>{
            'activityId': 1858, 'expiredTime': wdPastMs,
          },
          tables: wdTables,
        ),
      );
      expect(r.pending, isFalse,
          reason: '活动已结束不该再报待完成（改前这条 pending=true）');
      expect(r.stateWord, '不可执行');
      expect(r.reasons, contains('新手活动已结束'));
      expect(r.suffix, '新手活动已结束');
    });
  });

  group('永久时装：活动过期后 pending 不再报「还差 N 分钟」', () {
    const giftCommon = <String, Object?>{
      '1': <String, Object?>{'dailyTaskSpecial': 10115110},
    };
    const giftHelper = <String, Object?>{
      '10115110': <String, Object?>{
        'id': 10115110, 'activityId': 496, 'continueTime': 150,
      },
    };
    Object? giftTables(String t) => switch (t) {
          'Common' => giftCommon,
          'DailyTaskHelper' => giftHelper,
          'DailyTask' => const <String, Object?>{
              '970002': <String, Object?>{
                'id': 970002, 'targetNum': 1200, 'targetId': 0,
              },
            },
          _ => null,
        };
    // startTime 2026-01-01 + 150 天 → overTime 2026-05-31（已过期）。
    final giftOldStartMs = DateTime(2026, 1, 1).millisecondsSinceEpoch;
    final giftSignedToday = DateTime(2026, 10, 15, 8).millisecondsSinceEpoch;

    final engine = ExecutabilityEngine(FunctionOpenCatalog());
    final info = getDailyTaskInfo('daily_task_gift')!;

    test('活动已过期 + 今天已签到 + 在线任务进行中 → 不可执行（pending=false）', () {
      final r = engine.evaluate(
        info,
        DailyContext(
          slot: SlotInfo(index: 0),
          serverTime: DateTime(2026, 10, 15, 13),
          catalog: FunctionOpenCatalog(),
          questMap: <int, dynamic>{
            970002: <String, Object?>{
              'id': 970002, 'taskClass': 97, 'status': 1,
            },
          },
          passedLevels: const <int, int>{},
          monthCardData: null,
          liveness: 0,
          dailyTaskSpecial: <String, Object?>{
            'lastSignInTime': giftSignedToday,
            'startTime': giftOldStartMs,
            'day': 3,
          },
          tables: giftTables,
        ),
      );
      expect(r.pending, isFalse,
          reason: '活动已结束不该再报「还差 N 分钟」（改前这条 pending=true）');
      expect(r.stateWord, '不可执行');
      expect(r.reasons, contains('活动已结束'));
      expect(r.suffix, '活动已结束');
    });
  });

  group('周末在线：活动窗门（防御性，现网 230 是常驻）', () {
    // 最小 OnlineReward：一个时间档（120s），进度 60s → 差 1 分钟（pending 的前置）。
    Object? onlineTables(String t) => t == 'OnlineReward'
        ? <String, Object?>{
            '960002': <String, Object?>{
              'id': 960002, 'taskClass': 96, 'targetId': 0, 'targetNum': 120,
            },
          }
        : null;
    Map<int, dynamic> questMap() => <int, dynamic>{
          960002: <String, Object?>{
            'id': 960002, 'status': 1, 'progress': <String, Object?>{'0': 60},
          },
        };

    DailyContext ctx(FunctionOpenCatalogBase catalog) => DailyContext(
          slot: SlotInfo(index: 0),
          // 2026-10-17 周六（weekDay '0;5;6' 含 6）：非周末时 pending 本来就 null。
          serverTime: DateTime(2026, 10, 17, 12),
          catalog: catalog,
          questMap: questMap(),
          passedLevels: const <int, int>{},
          monthCardData: null,
          liveness: 0,
          tables: onlineTables,
        );

    test('a. 活动在窗口内（现网哨兵 end=2119）+ 周六 → 仍是「待完成」（回归）', () {
      // 现网 `Activity.json` 230 行：end 2119/6/30-23:59:59 = 常驻哨兵。
      final live = _FakeCatalog(ActivityEntry(
        id: 230,
        name: '周末在线奖励',
        shelfTime: '2024/1/1-00:00:00',
        underTime: '2119/6/30-23:59:59',
        weekDay: '0;5;6',
        posName: '',
      ));
      final r = ExecutabilityEngine(live).evaluate(
        getDailyTaskInfo('weekend_online')!,
        ctx(live),
      );
      expect(r.pending, isTrue, reason: '窗口没死，门不得误杀正常 pending');
      expect(r.stateWord, '待完成');
      expect(r.suffix, contains('还差 1 分钟'));
    });

    test('b. 活动结束时间改到过去 + 周六 → pending=false、不可执行', () {
      final ended = _FakeCatalog(ActivityEntry(
        id: 230,
        name: '周末在线奖励',
        shelfTime: '2024/1/1-00:00:00',
        underTime: '2026/2/1-23:59:59',
        weekDay: '0;5;6',
        posName: '',
      ));
      final r = ExecutabilityEngine(ended).evaluate(
        getDailyTaskInfo('weekend_online')!,
        ctx(ended),
      );
      expect(r.pending, isFalse, reason: '活动结束不该再报「还差 N 分钟」');
      expect(r.stateWord, '不可执行');
      expect(r.reasons, contains('活动已结束'));
    });
  });
}

/// 最小 catalog（fixture 表自造 Activity 行用），照 `executability_test.dart` 的 `_DupCatalog`。
class _FakeCatalog implements FunctionOpenCatalogBase {
  _FakeCatalog(this.activity);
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
  }) =>
      UnlockResult.unlocked();
}
