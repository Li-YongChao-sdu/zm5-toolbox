import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/core/logger.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/tasks/service/executability_engine.dart';
import 'package:zm5/tasks/service/rules/activity.dart';
import 'package:zm5/tasks/task.dart';
import 'package:zm5/tasks/white_dragon.dart';

/// 新手养成（`whiteDragonTask`）—— **只看每日那一批**（`taskClass==84 && resetType==1`），
/// 领奖 `scene.questHandler.commitQuest {qId}`，一次性任务（resetType==0）不领也不进详情。

/// 到期时间（毫秒）：2026-12-25（`serverTime` 2026-10-15 → 未过期）。
final int _futureMs = DateTime(2026, 12, 25).millisecondsSinceEpoch;
final int _pastMs = DateTime(2026, 1, 1).millisecondsSinceEpoch;

const Map<String, Object?> _wdTable = <String, Object?>{
  // 每日（resetType==1）；表键 8440001 与行内 id 4219969 不是一回事。
  '8440001': <String, Object?>{
    'id': 4219969,
    'taskClass': 84,
    'resetType': 1,
    'tabLabel': 0,
    'rewardId': 11164,
    'name': '在线10分钟',
    'describe': '登录游戏',
    'targetNum': '1',
  },
  '8440002': <String, Object?>{
    'id': 4219970,
    'taskClass': 84,
    'resetType': 1,
    'tabLabel': 0,
    'rewardId': 11165,
    'name': '福星挑战',
    'describe': '挑战福星1次',
    'targetNum': '1',
  },
  // 一次性（resetType==0）：等级 / 战力 / 星数，永不进状态/详情。
  '8440201': <String, Object?>{
    'id': 4220041,
    'taskClass': 84,
    'resetType': 0,
    'tabLabel': 2,
    'rewardId': 11192,
    'name': '普通主线星数9',
    'describe': '普通主线星数9',
    'targetNum': '9',
  },
  '8440202': <String, Object?>{
    'id': 4220042,
    'taskClass': 84,
    'resetType': 0,
    'tabLabel': 2,
    'rewardId': 11193,
    'name': '普通主线星数27',
    'describe': '普通主线星数27',
    'targetNum': '27',
  },
};

const Map<String, Object?> _helper = <String, Object?>{
  // 按 activityId 值匹配（行序号 8 不是 1858）。
  '8': <String, Object?>{
    'activityId': 1858,
    'titleName': '九尾圣狐;九尾任务;九尾奖励;超值折扣',
    'buffTaskId': 268435455, // -1：别假设每行都有 buff
  },
};

const Map<String, Object?> _reward = <String, Object?>{
  '11164': <String, Object?>{'id': 11164, 'type': 'coin', 'subType': 'spirit', 'count': '50'},
  '11165': <String, Object?>{'id': 11165, 'type': 'coin', 'subType': 'spirit', 'count': '50'},
  '11192': <String, Object?>{'id': 11192, 'type': 'item', 'subType': '101022075', 'count': '1'},
  '11193': <String, Object?>{'id': 11193, 'type': 'item', 'subType': '101037001', 'count': '1'},
};

Object? _tables(String t) => switch (t) {
      'WhiteDragonTask' => _wdTable,
      'WhiteDragonHelper' => _helper,
      'Reward' => _reward,
      _ => null,
    };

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
  }) =>
      UnlockResult.unlocked();
}

ActivityEntry _activity() => ActivityEntry(
      id: 1858,
      name: '九尾新手养成',
      shelfTime: '2024/9/28-00:00:00',
      underTime: '2126/1/10-23:59:59',
      weekDay: '0;1;2;3;4;5;6',
      posName: '0;0;whiteDragonTask__8',
    );

DailyContext _ctx({
  Object? whiteDragon,
  Map<int, dynamic> questMap = const <int, dynamic>{},
  Object? Function(String)? tables,
  bool withActivity = true,
}) =>
    DailyContext(
      slot: SlotInfo(index: 0),
      serverTime: DateTime(2026, 10, 15),
      catalog: _Catalog(activity: withActivity ? _activity() : null),
      questMap: questMap,
      passedLevels: const <int, int>{},
      monthCardData: null,
      liveness: 0,
      whiteDragon: whiteDragon,
      tables: tables ?? _tables,
    );

// 每日两条：8440001（在线10分钟）/ 8440002（福星挑战）——
// ⚠️ **存档 quest id 用「表键」**（`8440001..`），不是行内 `id`（`4219969..`）：
// 依据 `ref/zm5-assistant/new_player_daily.py:6`（`DAILY_IDS = range(8440001, 8440009)`）
// 与 `remaining(8440004, 3)` 的查法（去 `getQuestList` 的 `quest[].id` 里找）。
Map<int, dynamic> _daily(int s1, int s2, {int oneTimeStatus = 1}) => <int, dynamic>{
      8440001: <String, Object?>{'id': 8440001, 'taskClass': 84, 'status': s1},
      8440002: <String, Object?>{'id': 8440002, 'taskClass': 84, 'status': s2},
      // 一次性任务（表键 8440201）：官方 resetType==0，几乎永远是 1（进行中）。
      8440201: <String, Object?>{'id': 8440201, 'taskClass': 84, 'status': oneTimeStatus},
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final engine = ExecutabilityEngine(FunctionOpenCatalog());
  final info = getDailyTaskInfo('white_dragon')!;

  group('新手养成 · 每日集合识别', () {
    test('只认 taskClass==84 && resetType==1 的**表键**（存档 id 就是表键）', () {
      final ids = whiteDragonDailyQuestIds(_wdTable);
      expect(ids, <int>{8440001, 8440002});
      expect(whiteDragonDailyQuestIds(null), isNull);
    });

    test('WhiteDragonHelper 按 activityId 值匹配行（九尾=1858）', () {
      expect(whiteDragonHelperRow(_helper, 1858)?['titleName'],
          startsWith('九尾圣狐'));
      expect(whiteDragonHelperRow(_helper, 1546), isNull);
    });
  });

  group('新手养成 · 六面', () {
    test('🟢 每日有 status==2 → 可执行 ·「有 N 条可领」', () {
      final r = engine.evaluate(
        info,
        _ctx(
          whiteDragon: <String, Object?>{'activityId': 1858, 'expiredTime': _futureMs},
          questMap: _daily(2, 1),
        ),
      );
      expect(r.stateWord, '可执行');
      expect(r.suffix, '可领 1 条');
    });

    test('🟡 每日只剩 status==1 → 待完成 ·「今日任务进行中」', () {
      final r = engine.evaluate(
        info,
        _ctx(
          whiteDragon: <String, Object?>{'activityId': 1858, 'expiredTime': _futureMs},
          questMap: _daily(1, 1),
        ),
      );
      expect(r.pending, isTrue);
      expect(r.stateWord, '待完成');
      expect(r.suffix, '今日进行中');
      expect(r.executable, isFalse);
    });

    test('🔵 每日全 status==3 → 已完成（一次性任务 status==1 不影响）', () {
      final r = engine.evaluate(
        info,
        _ctx(
          whiteDragon: <String, Object?>{'activityId': 1858, 'expiredTime': _futureMs},
          questMap: _daily(3, 3, oneTimeStatus: 1),
        ),
      );
      expect(r.completed, isTrue);
      expect(r.stateWord, '已完成');
      expect(r.suffix, '今日已领');
    });

    test('🔴 已过期（serverTime > expiredTime）→ 不可执行 ·「新手活动已结束」', () {
      final r = engine.evaluate(
        info,
        _ctx(
          whiteDragon: <String, Object?>{'activityId': 1858, 'expiredTime': _pastMs},
          questMap: _daily(2, 1),
        ),
      );
      expect(r.stateWord, '不可执行');
      expect(r.suffix, '新手活动已结束');
    });

    test('不猜：缺 WhiteDragonTask → 不表态', () {
      final r = engine.evaluate(
        info,
        _ctx(
          whiteDragon: <String, Object?>{'activityId': 1858, 'expiredTime': _futureMs},
          questMap: _daily(2, 1),
          tables: (t) => t == 'WhiteDragonTask' ? null : _tables(t),
        ),
      );
      expect(r.completed, isFalse);
      expect(r.pending, isFalse);
      expect(r.executable, isTrue);
    });

    test('详情：只列每日任务；活动名按 activityId 判定职业变体', () {
      final c = _ctx(
        whiteDragon: <String, Object?>{'activityId': 1858, 'expiredTime': _futureMs},
        questMap: _daily(3, 2),
      );
      final rule = WhiteDragonRule();
      expect(rule.hasDetail(c, info), rule.fullDetail(c, info) != null,
          reason: '有每日任务 → 声明详情');
      final r = engine.evaluate(info, c);
      final d = r.fullDetail!;
      expect(d.summary, contains('九尾新手养成'));
      expect(d.summary, contains('2026-12-25'));
      final rows = d.groups.single.rows;
      // 只有每日两条；一次性任务（普通主线星数9/27）不进来。
      expect(rows.length, 2);
      expect(rows.map((x) => x.label).join('|'), contains('登录游戏'));
      expect(rows.first.value, '已领');
      expect(rows.last.value, '可领');
      expect(rows.last.tone, DetailTone.claimable);
    });

    test('标题覆写：按职业显示活动名（有 Activity 行 → 用 Activity 名）', () {
      final r = engine.evaluate(
        info,
        _ctx(
          whiteDragon: <String, Object?>{'activityId': 1858, 'expiredTime': _futureMs},
          questMap: _daily(2, 1),
        ),
      );
      expect(r.titleOverride, '九尾新手养成');
    });

    test('标题覆写：没有 Activity 行 → 退回 WhiteDragonHelper 的 titleName', () {
      final r = engine.evaluate(
        info,
        _ctx(
          whiteDragon: <String, Object?>{'activityId': 1858, 'expiredTime': _futureMs},
          questMap: _daily(2, 1),
          withActivity: false,
        ),
      );
      expect(r.titleOverride, '九尾圣狐');
    });

    test('标题覆写：认不出职业（存档没有 whiteDragon）→ null（UI 退回「新手养成」）', () {
      final r = engine.evaluate(info, _ctx(questMap: _daily(2, 1)));
      expect(r.titleOverride, isNull);
    });
  });

  group('新手养成 · 后台候领', () {
    test('任务声明为候领（做完每日任务后可自动领一次）', () {
      expect(info.background, TaskBackgroundMode.waitClaim);
    });

    test('可领 → nextCheckAt = 现在（服务器时间）', () {
      final r = engine.evaluate(
        info,
        _ctx(
          whiteDragon: <String, Object?>{'activityId': 1858, 'expiredTime': _futureMs},
          questMap: _daily(2, 1),
        ),
      );
      expect(r.nextCheckAt, DateTime(2026, 10, 15));
    });

    test('只剩进行中 → nextCheckAt = null（等任务结算 / 存档变化信号）', () {
      final r = engine.evaluate(
        info,
        _ctx(
          whiteDragon: <String, Object?>{'activityId': 1858, 'expiredTime': _futureMs},
          questMap: _daily(1, 1),
        ),
      );
      expect(r.pending, isTrue);
      expect(r.nextCheckAt, isNull);
    });

    test('今天全领完 → nextCheckAt = null（waitClaim 完成即出队，不再排到明天）', () {
      final r = engine.evaluate(
        info,
        _ctx(
          whiteDragon: <String, Object?>{'activityId': 1858, 'expiredTime': _futureMs},
          questMap: _daily(3, 3),
        ),
      );
      expect(r.completed, isTrue);
      expect(r.nextCheckAt, isNull);
    });

    test('活动已结束 → null（玩法不存在，不排后台检查）', () {
      final r = engine.evaluate(
        info,
        _ctx(
          whiteDragon: <String, Object?>{'activityId': 1858, 'expiredTime': _pastMs},
          questMap: _daily(2, 1),
        ),
      );
      expect(r.nextCheckAt, isNull);
    });

    test('认不出每日任务（缺 WhiteDragonTask 表）→ null（不猜）', () {
      final r = engine.evaluate(
        info,
        _ctx(
          whiteDragon: <String, Object?>{'activityId': 1858, 'expiredTime': _futureMs},
          questMap: _daily(2, 1),
          tables: (t) => t == 'WhiteDragonTask' ? null : _tables(t),
        ),
      );
      expect(r.nextCheckAt, isNull);
    });
  });

  group('新手养成 · 执行', () {
    test('只领每日 status==2，不碰一次性任务', () async {
      final calls = <(String, Map)>[];
      final ctx = TaskContext(
        onRequest: (route, body) async {
          calls.add((route, (body as Map).cast<String, Object?>()));
          // 领奖路由成功必须回奖（否则算「领取未生效」）。
          if (route == kWhiteDragonCommitRoute) {
            return <String, Object?>{
              'code': 200,
              'give': <Object?>[
                <String, Object?>{'type': 'item', 'subType': 50506017, 'count': 1},
              ],
            };
          }
          return <String, Object?>{'code': 200};
        },
        log: Logger()..minLevel = LogLevel.error,
        tables: _tables,
        daily: _ctx(
          whiteDragon: <String, Object?>{'activityId': 1858, 'expiredTime': _futureMs},
          questMap: <int, dynamic>{
            8440001: <String, Object?>{'id': 8440001, 'taskClass': 84, 'status': 2},
            8440002: <String, Object?>{'id': 8440002, 'taskClass': 84, 'status': 1},
            // 一次性 status==2 —— 旧实现会误领，新实现必须跳过。
            8440201: <String, Object?>{'id': 8440201, 'taskClass': 84, 'status': 2},
          },
        ),
      );
      final res = await WhiteDragonTask().run(ctx);
      expect(calls.map((c) => c.$1).toSet(), <String>{kWhiteDragonCommitRoute});
      expect(calls.single.$2['qId'], 8440001);
      expect(res.ok, isTrue, reason: res.message);
      expect(res.message, contains('领取 1 条新手任务'));
    });

    test('无可领 → ok、不发包', () async {
      final calls = <(String, Map)>[];
      final ctx = TaskContext(
        onRequest: (route, body) async {
          calls.add((route, (body as Map).cast<String, Object?>()));
          // 领奖路由成功必须回奖（否则算「领取未生效」）。
          if (route == kWhiteDragonCommitRoute) {
            return <String, Object?>{
              'code': 200,
              'give': <Object?>[
                <String, Object?>{'type': 'item', 'subType': 50506017, 'count': 1},
              ],
            };
          }
          return <String, Object?>{'code': 200};
        },
        log: Logger()..minLevel = LogLevel.error,
        tables: _tables,
        daily: _ctx(
          whiteDragon: <String, Object?>{'activityId': 1858, 'expiredTime': _futureMs},
          questMap: _daily(1, 1),
        ),
      );
      final res = await WhiteDragonTask().run(ctx);
      expect(calls, isEmpty);
      expect(res.ok, isTrue);
      expect(res.message, contains('没有可领'));
    });

    test('缺 WhiteDragonTask 配置 → 不发包（不猜）', () async {
      final calls = <(String, Map)>[];
      final ctx = TaskContext(
        onRequest: (route, body) async {
          calls.add((route, (body as Map).cast<String, Object?>()));
          // 领奖路由成功必须回奖（否则算「领取未生效」）。
          if (route == kWhiteDragonCommitRoute) {
            return <String, Object?>{
              'code': 200,
              'give': <Object?>[
                <String, Object?>{'type': 'item', 'subType': 50506017, 'count': 1},
              ],
            };
          }
          return <String, Object?>{'code': 200};
        },
        log: Logger()..minLevel = LogLevel.error,
        tables: (t) => t == 'WhiteDragonTask' ? null : _tables(t),
        daily: _ctx(
          whiteDragon: <String, Object?>{'activityId': 1858, 'expiredTime': _futureMs},
          questMap: _daily(2, 1),
        ),
      );
      final res = await WhiteDragonTask().run(ctx);
      expect(calls, isEmpty);
      expect(res.ok, isFalse);
      expect(res.message, contains('WhiteDragonTask'));
    });
  });
}
