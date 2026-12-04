import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/core/logger.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/tasks/growth_challenge.dart';
import 'package:zm5/tasks/growth_login_reward.dart';
import 'package:zm5/tasks/growth_reward.dart';
import 'package:zm5/tasks/new_player_gift.dart';
import 'package:zm5/tasks/nine_tail_reward.dart';
import 'package:zm5/tasks/service/executability_engine.dart';
import 'package:zm5/tasks/service/rules/activity.dart';
import 'package:zm5/tasks/task.dart';

/// 成长有礼三件套（新成长登录有礼 / 新手有礼 / 成长挑战）+ 白龙一次性奖励（九尾）。
/// 口径（用户 2026-11-04）：**解锁了就领、没解锁不领**；付费档未解锁也不领（更不买）。

// ---------------------------------------------------------------------------
// 假表
// ---------------------------------------------------------------------------

/// 8 档登录奖励：`landingType==100`、`activityId==1840`、按 id 升序。
final Map<String, Object?> _landing = <String, Object?>{
  for (var i = 1; i <= 8; i++)
    '${1840000 + i}': <String, Object?>{
      'id': 1840000 + i,
      'landingType': 100,
      'activityId': 1840,
      'name': '第$i天',
      'type': 'item',
      'subType': '1010220${i.toString().padLeft(2, '0')}',
      'count': '$i',
    },
};

const Map<String, Object?> _growthHelper = <String, Object?>{
  '1': <String, Object?>{
    'growthLandingReward': 1840,
    // 阈值表：0 / 10 / 20 / 30 四档（`getExpIndex` 口径）。
    'oneGrowthMoney': '0;10;20;30',
    'levelMax': 18,
  },
};

const Map<String, Object?> _newPlayerTable = <String, Object?>{
  // 表键 1730001，行内 id 1001（两套编号都认）。
  // 真实配置里「没有礼包」写成 AMF3 最大整数哨兵 268435455（不是 -1）。
  '1730001': <String, Object?>{
    'id': 1001,
    'belongDay': 1,
    'order': 1,
    'shopId': 268435455,
    'rewardId': 5001,
    'name': '击败 10 只小怪',
  },
  // 礼包购买行（shopId != -1）：永不领。
  '1730002': <String, Object?>{
    'id': 1002,
    'belongDay': 1,
    'order': 2,
    'shopId': 9001,
    'rewardId': 5002,
    'name': '新手礼包',
  },
  '1730003': <String, Object?>{
    'id': 1003,
    'belongDay': 2,
    'order': 1,
    'shopId': -1,
    'rewardId': 5003,
    'name': '完成 1 次副本',
  },
};

const Map<String, Object?> _growthNewPlayerTable = <String, Object?>{
  '831001': <String, Object?>{
    'id': 2001,
    'belongDay': 1,
    'order': 1,
    'shopId': -1,
    'rewardId': 5004,
    'name': '成长版新手任务',
  },
};

const Map<String, Object?> _challengeRewardTable = <String, Object?>{
  '1001': <String, Object?>{
    'id': 1001,
    'levelType': 1,
    'level': 1,
    'type': 'item',
    'subType': '101022001',
    'count': '1',
  },
  '1002': <String, Object?>{
    'id': 1002,
    'levelType': 1,
    'level': 2,
    'type': 'item',
    'subType': '101022002',
    'count': '2',
  },
  '1003': <String, Object?>{
    'id': 1003,
    'levelType': 1,
    'level': 3,
    'type': 'item',
    'subType': '101022003',
    'count': '3',
  },
  '2001': <String, Object?>{
    'id': 2001,
    'levelType': 2,
    'level': 1,
    'type': 'item',
    'subType': '101022011',
    'count': '1',
  },
  '2002': <String, Object?>{
    'id': 2002,
    'levelType': 2,
    'level': 2,
    'type': 'item',
    'subType': '101022012',
    'count': '2',
  },
};

const Map<String, Object?> _challengeTaskTable = <String, Object?>{
  '831001': <String, Object?>{
    'id': 5001,
    'tabLabel': 1,
    'order': 1,
    'rewardId': 6001,
    'name': '登录游戏',
  },
  '831002': <String, Object?>{
    'id': 5002,
    'tabLabel': 1,
    'order': 2,
    'rewardId': 6002,
    'name': '完成 1 次挑战',
  },
};

const Map<String, Object?> _rewardTable = <String, Object?>{
  '5001': <String, Object?>{'id': 5001, 'type': 'coin', 'subType': 'spirit', 'count': '50'},
  '5002': <String, Object?>{'id': 5002, 'type': 'item', 'subType': '101022001', 'count': '1'},
  '5003': <String, Object?>{'id': 5003, 'type': 'item', 'subType': '101022002', 'count': '2'},
  '5004': <String, Object?>{'id': 5004, 'type': 'item', 'subType': '101022003', 'count': '3'},
  '6001': <String, Object?>{'id': 6001, 'type': 'coin', 'subType': 'growthExp', 'count': '5'},
  '6002': <String, Object?>{'id': 6002, 'type': 'coin', 'subType': 'growthExp', 'count': '5'},
  '11192': <String, Object?>{'id': 11192, 'type': 'coin', 'subType': 'spirit', 'count': '100'},
  '11193': <String, Object?>{'id': 11193, 'type': 'item', 'subType': '101022004', 'count': '1'},
  '11194': <String, Object?>{'id': 11194, 'type': 'item', 'subType': '101022005', 'count': '1'},
  '11164': <String, Object?>{'id': 11164, 'type': 'coin', 'subType': 'spirit', 'count': '50'},
};

const Map<String, Object?> _whiteDragonRewardTable = <String, Object?>{
  // 普通列（84）一次性：tabLabel 1 当前等级 / 2 主线星数。
  '8440201': <String, Object?>{
    'id': 4220041,
    'taskClass': 84,
    'resetType': 0,
    'tabLabel': 1,
    'order': 1,
    'rewardId': 11192,
    'describe': '当前等级 36',
  },
  '8440202': <String, Object?>{
    'id': 4220042,
    'taskClass': 84,
    'resetType': 0,
    'tabLabel': 2,
    'order': 1,
    'rewardId': 11193,
    'describe': '主线星数 9',
  },
  // 高级列（85）：`openTaskType[85]` 解锁才领。
  '8440203': <String, Object?>{
    'id': 4220043,
    'taskClass': 85,
    'resetType': 0,
    'tabLabel': 1,
    'order': 2,
    'rewardId': 11194,
    'describe': '高级奖励',
  },
  // 每日（resetType==1）：归 white_dragon，一次任务绝不碰。
  '8440001': <String, Object?>{
    'id': 4219969,
    'taskClass': 84,
    'resetType': 1,
    'tabLabel': 1,
    'rewardId': 11164,
    'name': '每日在线',
  },
};

const Map<String, Object?> _whiteDragonHelper = <String, Object?>{
  // 九尾（1858）那行：titleName 第 3 段 = 「九尾奖励」。
  '8': <String, Object?>{
    'activityId': 1858,
    'titleName': '九尾圣狐;九尾任务;九尾奖励;超值折扣',
  },
};

Object? _tables(String t) => switch (t) {
      'GrowthHelper' => _growthHelper,
      'LandingReward' => _landing,
      'NewPlayerTask' => _newPlayerTable,
      'GrowthNewPlayerTask' => _growthNewPlayerTable,
      'GrowthChallengeReward' => _challengeRewardTable,
      'GrowthChallengeTask' => _challengeTaskTable,
      'WhiteDragonTask' => _whiteDragonRewardTable,
      'WhiteDragonHelper' => _whiteDragonHelper,
      'Reward' => _rewardTable,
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

ActivityEntry _growthActivity() => ActivityEntry(
      id: 1840,
      name: '新成长登录有礼',
      shelfTime: '2025/1/1-00:00:00',
      underTime: '2126/1/10-23:59:59',
      weekDay: '0;1;2;3;4;5;6',
      posName: '0;0;growthChallenge',
    );

final DateTime _serverTime = DateTime(2026, 11, 4, 12);
final int _futureMs = DateTime(2027, 1, 1).millisecondsSinceEpoch;
final int _pastMs = DateTime(2026, 1, 1).millisecondsSinceEpoch;

DailyContext _ctx({
  Object? landingReward,
  Object? growthChallenge,
  Object? whiteDragon,
  Map<int, dynamic> questMap = const <int, dynamic>{},
  Object? Function(String)? tables,
  bool withActivity = true,
  Map<String, Object?> rawInfo = const <String, Object?>{},
}) => DailyContext(
      slot: SlotInfo(index: 0),
      serverTime: _serverTime,
      catalog: _Catalog(activity: withActivity ? _growthActivity() : null),
      questMap: questMap,
      passedLevels: const <int, int>{},
      monthCardData: null,
      liveness: 0,
      landingReward: landingReward,
      growthChallenge: growthChallenge,
      whiteDragon: whiteDragon,
      rawInfo: rawInfo,
      tables: tables ?? _tables,
    );

/// 测试用 TaskContext：领奖回包统一回一包 `give`（否则算「领取未生效」）。
TaskContext _taskCtx(
  DailyContext daily, {
  List<(String, Map<String, Object?>)>? calls,
  Object? Function(String route, Map<String, Object?> body)? reply,
  Object? Function()? saveInfo,
  Object? Function(String)? tables,
}) => TaskContext(
      onRequest: (route, body) async {
        final b = (body as Map?)?.cast<String, Object?>() ?? <String, Object?>{};
        calls?.add((route, b));
        final custom = reply?.call(route, b);
        if (custom != null) return custom;
        return <String, Object?>{
          'code': 200,
          'give': <Object?>[
            <String, Object?>{
              'type': 'item',
              'subType': '101022001',
              'count': 1,
            },
          ],
        };
      },
      log: Logger()..minLevel = LogLevel.error,
      tables: tables ?? _tables,
      daily: daily,
      saveInfo: saveInfo,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final engine = ExecutabilityEngine(FunctionOpenCatalog());

  // -------------------------------------------------------------------------
  // 新成长登录有礼
  // -------------------------------------------------------------------------
  group('新成长登录有礼（1840）', () {
    final info = getDailyTaskInfo('growth_login_reward')!;

    test('活动 id 取 GrowthHelper.growthLandingReward，不硬编码', () {
      expect(growthLandingActivityId(_tables), 1840);
      expect(growthLandingActivityId((t) => null), isNull);
    });

    test('等级折算：exp 落在阈值表哪一档（封顶 levelMax）', () {
      // 阈值表 `0;10;20;30`：exp=0 落在第 1 档（`0 < 10`），与官方 getExpIndex 一致。
      expect(growthChallengeLevel('0;10;20;30', 0, 18), 1);
      expect(growthChallengeLevel('0;10;20;30', 15, 18), 2);
      expect(growthChallengeLevel('0;10;20;30', 20, 18), 3);
      expect(growthChallengeLevel('0;10;20;30', 99, 18), 4);
    });

    test('🟢 昨天领过、今天没领 → 可执行「可领第 4 天」', () {
      final r = engine.evaluate(
        info,
        _ctx(
          landingReward: <String, Object?>{
            'day': 3,
            'lastGetTime': DateTime(2026, 11, 3).millisecondsSinceEpoch,
          },
        ),
      );
      expect(r.stateWord, '可执行');
      expect(r.suffix, '可领第 4 天');
      expect(r.executable, isTrue);
    });

    test('🔵 今天已领 → 已完成', () {
      final r = engine.evaluate(
        info,
        _ctx(
          landingReward: <String, Object?>{
            'day': 3,
            'lastGetTime': _serverTime.millisecondsSinceEpoch,
          },
        ),
      );
      expect(r.stateWord, '已完成');
      expect(r.completed, isTrue);
    });

    test('🔵 8 天领满 → 已完成', () {
      final r = engine.evaluate(
        info,
        _ctx(
          landingReward: <String, Object?>{
            'day': 8,
            'lastGetTime': DateTime(2026, 11, 1).millisecondsSinceEpoch,
          },
        ),
      );
      expect(r.completed, isTrue);
    });

    test('🔴 活动已结束 → 不可执行', () {
      final c = DailyContext(
        slot: SlotInfo(index: 0),
        serverTime: DateTime(2026, 11, 4),
        catalog: _Catalog(
          activity: ActivityEntry(
            id: 1840,
            name: '新成长登录有礼',
            shelfTime: '2025/1/1-00:00:00',
            underTime: '2026/1/1-23:59:59',
            weekDay: '0;1;2;3;4;5;6',
            posName: '0;0;growthChallenge',
          ),
        ),
        questMap: const <int, dynamic>{},
        passedLevels: const <int, int>{},
        monthCardData: null,
        liveness: 0,
        landingReward: <String, Object?>{'day': 3, 'lastGetTime': 0},
        tables: _tables,
      );
      final r = engine.evaluate(info, c);
      expect(r.stateWord, '不可执行');
      expect(r.suffix, '活动已结束');
    });

    test('详情：8 档逐行（已领 / 可领 / 未解锁）', () {
      final c = _ctx(
        landingReward: <String, Object?>{
          'day': 3,
          'lastGetTime': DateTime(2026, 11, 3).millisecondsSinceEpoch,
        },
      );
      final d = GrowthLoginRewardRule().fullDetail(c, info)!;
      expect(d.groups.single.title, '登录奖励');
      final rows = d.groups.single.rows;
      expect(rows.length, 8);
      expect(rows[0].value, '已领');
      expect(rows[2].value, '已领');
      expect(rows[3].value, '可领');
      expect(rows[3].tone, DetailTone.claimable);
      expect(rows[4].value, '未解锁');
      expect(d.summary, contains('已领 3/8 天'));
    });

    test('执行：发 getLandingReward {loginAct: 1840}', () async {
      final calls = <(String, Map<String, Object?>)>[];
      final ctx = _taskCtx(
        _ctx(
          landingReward: <String, Object?>{
            'day': 3,
            'lastGetTime': DateTime(2026, 11, 3).millisecondsSinceEpoch,
          },
        ),
        calls: calls,
      );
      final res = await GrowthLoginRewardTask().run(ctx);
      expect(calls.single.$1, kGrowthLandingRoute);
      expect(calls.single.$2['loginAct'], 1840);
      expect(res.ok, isTrue, reason: res.message);
      expect(res.message, contains('第 4 天'));
    });

    test('今天已领 → 不发包', () async {
      final calls = <(String, Map<String, Object?>)>[];
      final ctx = _taskCtx(
        _ctx(
          landingReward: <String, Object?>{
            'day': 3,
            'lastGetTime': _serverTime.millisecondsSinceEpoch,
          },
        ),
        calls: calls,
      );
      final res = await GrowthLoginRewardTask().run(ctx);
      expect(calls, isEmpty);
      expect(res.ok, isTrue);
    });
  });

  // -------------------------------------------------------------------------
  // 新手有礼
  // -------------------------------------------------------------------------
  group('新手有礼（活动 173）', () {
    final info = getDailyTaskInfo('new_player_gift')!;

    Map<int, dynamic> quests({
      required int q1,
      required int q2,
      int q3 = 1,
      int giftStatus = 2,
    }) => <int, dynamic>{
      1730001: <String, Object?>{'id': 1730001, 'taskClass': 98, 'status': q1},
      1730003: <String, Object?>{'id': 1730003, 'taskClass': 98, 'status': q2},
      1730002: <String, Object?>{'id': 1730002, 'taskClass': 98, 'status': giftStatus},
      831001: <String, Object?>{'id': 831001, 'taskClass': 83, 'status': q3},
    };

    test('只认表键 / 行内 id 两套编号，礼包购买行不算任务', () {
      final ids = newPlayerIds(newPlayerRows(_ctx()));
      expect(ids.contains(1730001), isTrue);
      expect(ids.contains(1001), isTrue);
      expect(ids.contains(1730002), isFalse, reason: 'shopId 是真实礼包 id（18001..）');
      expect(ids.contains(1002), isFalse);
    });

    test('🟢 有 status==2 → 可执行「可领 1 条」（礼包行不算）', () {
      final r = engine.evaluate(info, _ctx(questMap: quests(q1: 2, q2: 1)));
      expect(r.stateWord, '可执行');
      expect(r.suffix, '可领 1 条');
    });

    test('🟡 只剩进行中 → 待完成「任务进行中」', () {
      final r = engine.evaluate(
        info,
        _ctx(questMap: quests(q1: 1, q2: 1, q3: 1, giftStatus: 1)),
      );
      expect(r.stateWord, '待完成');
      expect(r.suffix, '任务进行中');
    });

    test('🔵 全部已领 → 已完成', () {
      final r = engine.evaluate(
        info,
        _ctx(questMap: quests(q1: 3, q2: 3, q3: 3, giftStatus: 3)),
      );
      expect(r.completed, isTrue);
      expect(r.stateWord, '已完成');
    });

    test('详情：按天分组，写明已领 / 可领 / 进行中', () {
      final c = _ctx(
        questMap: <int, dynamic>{
          1730001: <String, Object?>{'id': 1730001, 'taskClass': 98, 'status': 3},
          1730003: <String, Object?>{'id': 1730003, 'taskClass': 98, 'status': 2},
        },
      );
      final d = NewPlayerGiftRule().fullDetail(c, info)!;
      expect(d.groups.length, 2);
      expect(d.groups.first.title, '第 1 天');
      expect(d.groups.first.rows.single.value, '已领');
      expect(d.groups.last.title, '第 2 天');
      expect(d.groups.last.rows.single.value, '可领');
      expect(d.summary, contains('已领 1/2 条'));
    });

    test('执行：只领 status==2 的非礼包任务（不碰成长挑战 / 礼包 / 每日）', () async {
      final calls = <(String, Map<String, Object?>)>[];
      final ctx = _taskCtx(
        _ctx(questMap: quests(q1: 2, q2: 1, q3: 1)),
        calls: calls,
      );
      final res = await NewPlayerGiftTask().run(ctx);
      expect(calls.single.$1, kNewPlayerCommitRoute);
      expect(calls.single.$2['qId'], 1730001);
      expect(res.ok, isTrue, reason: res.message);
      expect(res.message, contains('领取 1 条新手有礼任务'));
    });

    test('缺两张新手表 → 不发包（不猜）', () async {
      final calls = <(String, Map<String, Object?>)>[];
      final daily = _ctx(
        questMap: quests(q1: 2, q2: 1),
        tables: (t) =>
            (t == 'NewPlayerTask' || t == 'GrowthNewPlayerTask') ? null : _tables(t),
      );
      final ctx = _taskCtx(daily, calls: calls);
      final res = await NewPlayerGiftTask().run(ctx);
      expect(calls, isEmpty);
      expect(res.ok, isFalse);
    });
  });

  // -------------------------------------------------------------------------
  // 成长挑战
  // -------------------------------------------------------------------------
  group('成长挑战', () {
    final info = getDailyTaskInfo('growth_challenge')!;

    Map<String, Object?> gc({
      int lv = 1,
      int exp = 15,
      Map<String, Object?> rewards = const <String, Object?>{'1001': 1},
      int endTime = 0,
    }) => <String, Object?>{
      'lv': lv,
      'exp': exp,
      'rewards': rewards,
      'endTime': endTime,
    };

    Map<int, dynamic> quests({int q1 = 2, int q2 = 1}) => <int, dynamic>{
      831001: <String, Object?>{'id': 831001, 'taskClass': 83, 'status': q1},
      831002: <String, Object?>{'id': 831002, 'taskClass': 83, 'status': q2},
    };

    test('快照：level = exp 按 oneGrowthMoney 折算（封顶 levelMax）', () {
      final snap = growthChallengeSnapshot(_ctx(growthChallenge: gc(exp: 25)))!;
      expect(snap.level, 3);
      expect(snap.lv, 1);
      expect(snap.claimed, <int>{1001});
      expect(snap.levelMax, 18);
    });

    test('可领等级奖励：够档 + 已解锁 + 未领；付费未解锁不领', () {
      final snap = growthChallengeSnapshot(_ctx(growthChallenge: gc()))!;
      final ids = growthChallengeClaimable(
        _challengeRewardTable,
        snap,
      ).map((r) => r.id).toList();
      // level 2：免费档 1002 可领；付费 2002 因 lv=1 不领。1001 已领。
      expect(ids, <int>[1002]);
    });

    test('付费档 lv>=2 时也领', () {
      final snap = growthChallengeSnapshot(_ctx(growthChallenge: gc(lv: 2)))!;
      final ids = growthChallengeClaimable(
        _challengeRewardTable,
        snap,
      ).map((r) => r.id).toList();
      // 1001 已领；1002 免费档，2001/2002 付费档（lv=2 已解锁）。
      expect(ids, <int>[1002, 2001, 2002]);
    });

    test('🟢 有可领任务 + 奖励 → 可执行「可领 2 项」', () {
      final r = engine.evaluate(
        info,
        _ctx(growthChallenge: gc(), questMap: quests()),
      );
      expect(r.stateWord, '可执行');
      expect(r.suffix, '可领 2 项');
    });

    test('🟡 只剩进行中的任务 → 待完成', () {
      final r = engine.evaluate(
        info,
        _ctx(
          // exp 5 → 等级 1；1001 已领、1002 够不着、付费档未解锁 → 没有可领奖励。
          growthChallenge: gc(exp: 5, rewards: const <String, Object?>{'1001': 1}),
          questMap: quests(q1: 1, q2: 1),
        ),
      );
      expect(r.stateWord, '待完成');
      expect(r.suffix, '任务进行中');
    });

    test('🔴 endTime 已过 → 不可执行「活动已结束」', () {
      final r = engine.evaluate(
        info,
        _ctx(growthChallenge: gc(endTime: _pastMs), questMap: quests()),
      );
      expect(r.stateWord, '不可执行');
      expect(r.suffix, '活动已结束');
    });

    test('详情：挑战任务 + 等级奖励（付费未解锁照列但标「付费未解锁」）', () {
      final c = _ctx(growthChallenge: gc(), questMap: quests(q1: 3, q2: 2));
      final d = GrowthChallengeRule().fullDetail(c, info)!;
      final taskGroup = d.groups.firstWhere((g) => g.title == '挑战任务');
      expect(taskGroup.rows.first.value, '已领');
      expect(taskGroup.rows.last.value, '可领');
      final levelGroup = d.groups.firstWhere((g) => g.title == '等级奖励');
      final labels = levelGroup.rows.map((r) => r.label).join('|');
      expect(labels, contains('第 2 档 · 普通奖励'));
      expect(labels, contains('第 2 档 · 付费奖励'));
      expect(
        levelGroup.rows
            .firstWhere((r) => r.label.contains('第 2 档 · 付费奖励'))
            .value,
        '付费未解锁',
      );
      expect(d.summary, contains('等级 2'));
    });

    test('执行：先领任务（give 涨 exp）→ 再按新等级逐档领，绝不领付费档', () async {
      final calls = <(String, Map<String, Object?>)>[];
      // 回包给成长值 +5：exp 15 → 20，等级 2 → 3（官方 GiveItemCmd 本地加账）。
      final ctx = _taskCtx(
        _ctx(growthChallenge: gc(), questMap: quests()),
        calls: calls,
        reply: (route, body) {
          if (route == kGrowthChallengeCommitRoute) {
            return <String, Object?>{
              'code': 200,
              'give': <Object?>[
                <String, Object?>{
                  'type': 'coin',
                  'subType': 'growthExp',
                  'count': 5,
                },
              ],
            };
          }
          return null;
        },
      );
      final res = await GrowthChallengeTask().run(ctx);
      expect(res.ok, isTrue, reason: res.message);
      final routes = calls.map((c) => c.$1).toList();
      expect(routes.first, kGrowthChallengeCommitRoute);
      expect(calls.first.$2['qId'], 831001);
      // exp 20 → level 3：1002 + 1003（1001 已领），2001/2002 付费未解锁。
      final rewardIds = <Object?>[
        for (final c in calls.skip(1))
          if (c.$1 == kGrowthChallengeRewardRoute) c.$2['id'],
      ];
      expect(rewardIds, <Object?>[1002, 1003]);
      expect(res.message, contains('1 条挑战任务、2 档等级奖励'));
    });

    test('缺 GrowthChallengeReward → 不发包（不猜）', () async {
      final calls = <(String, Map<String, Object?>)>[];
      final ctx = _taskCtx(
        _ctx(growthChallenge: gc(), questMap: quests()),
        calls: calls,
        tables: (t) => t == 'GrowthChallengeReward' ? null : _tables(t),
      );
      final res = await GrowthChallengeTask().run(ctx);
      expect(calls, isEmpty);
      expect(res.ok, isFalse);
    });
  });

  // -------------------------------------------------------------------------
  // 九尾奖励（白龙一次性奖励）
  // -------------------------------------------------------------------------
  group('九尾奖励（白龙一次性）', () {
    final info = getDailyTaskInfo('nine_tail_reward')!;

    Map<int, dynamic> quests({
      int p1 = 2,
      int p2 = 3,
      int p3 = 2,
      int daily = 2,
    }) => <int, dynamic>{
      8440201: <String, Object?>{'id': 8440201, 'taskClass': 84, 'status': p1},
      8440202: <String, Object?>{'id': 8440202, 'taskClass': 84, 'status': p2},
      8440203: <String, Object?>{'id': 8440203, 'taskClass': 85, 'status': p3},
      8440001: <String, Object?>{'id': 8440001, 'taskClass': 84, 'status': daily},
    };

    Object? wd({bool superOn = false}) => <String, Object?>{
      'activityId': 1858,
      'expiredTime': _futureMs,
      'openTaskType': superOn ? <String, Object?>{'85': 1} : <String, Object?>{},
    };

    test('只收 resetType==0 的一次性行（每日留给 white_dragon）', () {
      final rows = nineTailRewardRows(_ctx(whiteDragon: wd()));
      expect(rows.map((r) => r.qId), <int>[8440201, 8440203, 8440202]);
      expect(rows.any((r) => r.qId == 8440001), isFalse);
    });

    test('标题：WhiteDragonHelper.titleName 第 3 段 =「九尾奖励」', () {
      expect(nineTailRewardTitle(_ctx(whiteDragon: wd())), '九尾奖励');
      expect(
        engine.evaluate(info, _ctx(whiteDragon: wd(), questMap: quests())).titleOverride,
        '九尾奖励',
      );
    });

    test('🟢 有可领 → 可执行「可领 1 条」（高级未解锁不领）', () {
      final r = engine.evaluate(
        info,
        _ctx(whiteDragon: wd(), questMap: quests()),
      );
      expect(r.stateWord, '可执行');
      expect(r.suffix, '可领 1 条');
      expect(r.executable, isTrue);
    });

    test('高级解锁后 → 可领 2 条（解锁了就领）', () {
      final r = engine.evaluate(
        info,
        _ctx(whiteDragon: wd(superOn: true), questMap: quests()),
      );
      expect(r.suffix, '可领 2 条');
    });

    test('🔵 已解锁的全领完 → 已完成（高级未解锁不算没领）', () {
      final r = engine.evaluate(
        info,
        _ctx(
          whiteDragon: wd(),
          questMap: quests(p1: 3, p2: 3, p3: 1),
        ),
      );
      expect(r.completed, isTrue);
      expect(r.stateWord, '已完成');
    });

    test('🔴 活动已结束 → 不可执行', () {
      final r = engine.evaluate(
        info,
        _ctx(
          whiteDragon: <String, Object?>{
            'activityId': 1858,
            'expiredTime': _pastMs,
            'openTaskType': <String, Object?>{},
          },
          questMap: quests(),
        ),
      );
      expect(r.stateWord, '不可执行');
      expect(r.suffix, '活动已结束');
    });

    test('执行：只领 84 的一次性 status==2，不碰每日、不碰未解锁的高级', () async {
      final calls = <(String, Map<String, Object?>)>[];
      final ctx = _taskCtx(
        _ctx(whiteDragon: wd(), questMap: quests()),
        calls: calls,
      );
      final res = await NineTailRewardTask().run(ctx);
      expect(calls.single.$1, kNineTailCommitRoute);
      expect(calls.single.$2['qId'], 8440201);
      expect(res.ok, isTrue, reason: res.message);
      expect(res.message, contains('领取 1 条九尾奖励'));
    });

    test('高级解锁 → 连同 85 的 status==2 一起领', () async {
      final calls = <(String, Map<String, Object?>)>[];
      final ctx = _taskCtx(
        _ctx(whiteDragon: wd(superOn: true), questMap: quests()),
        calls: calls,
      );
      final res = await NineTailRewardTask().run(ctx);
      expect(calls.map((c) => c.$2['qId']), <Object?>[8440201, 8440203]);
      expect(res.ok, isTrue, reason: res.message);
    });

    test('详情：按官方 3 个页签分组，高级未解锁标「高级未解锁」', () {
      final c = _ctx(whiteDragon: wd(), questMap: quests());
      final d = NineTailRewardRule().fullDetail(c, info)!;
      expect(d.groups.map((g) => g.title), <String>['当前等级', '主线星数']);
      final first = d.groups.first.rows;
      expect(first.first.value, '可领');
      expect(
        first.firstWhere((r) => r.label.contains('高级奖励')).value,
        '高级未解锁',
      );
      expect(d.groups.last.rows.single.value, '已领');
      expect(d.summary, contains('九尾奖励'));
      expect(d.summary, contains('已领 1/2 条'));
    });
  });

  group('新手有礼·按开服天数过滤（不发包）', () {
    Map<int, dynamic> allClaimable() => <int, dynamic>{
      1730001: <String, Object?>{'id': 1730001, 'taskClass': 98, 'status': 2},
      1730003: <String, Object?>{'id': 1730003, 'taskClass': 98, 'status': 2},
    };

    test('起始时间为 0 → 第 1 天', () {
      final c = _ctx(
        questMap: allClaimable(),
        rawInfo: <String, Object?>{'newPlayerStartTime': 0},
      );
      expect(newPlayerCurrDayOf(c), 1);
    });

    test('第 1 天：次日任务计入 locked、不进 due', () {
      final c = _ctx(
        questMap: allClaimable(),
        rawInfo: <String, Object?>{'newPlayerStartTime': 0},
      );
      final r = newPlayerDueClaimableIds(c);
      expect(r.due, <int>[1730001]);
      expect(r.locked, 1, reason: '1730003 是 belongDay=2 的任务');
    });

    test('第 3 天（开始 2 天多前）：两条都可领', () {
      final start = _serverTime
          .subtract(const Duration(days: 2, hours: 1))
          .millisecondsSinceEpoch;
      final c = _ctx(
        questMap: allClaimable(),
        rawInfo: <String, Object?>{'newPlayerStartTime': start},
      );
      expect(newPlayerCurrDayOf(c), 3);
      final r = newPlayerDueClaimableIds(c);
      expect(r.due, <int>[1730001, 1730003]);
      expect(r.locked, 0);
    });

    test('没有可领任务时 due 为空', () {
      final c = _ctx(
        questMap: <int, dynamic>{
          1730001: <String, Object?>{'id': 1730001, 'taskClass': 98, 'status': 1},
          1730003: <String, Object?>{'id': 1730003, 'taskClass': 98, 'status': 2},
        },
        rawInfo: <String, Object?>{'newPlayerStartTime': 0},
      );
      final r = newPlayerDueClaimableIds(c);
      expect(r.due, isEmpty);
      expect(r.locked, 1);
    });
  });
}
