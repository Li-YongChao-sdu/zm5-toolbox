import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/core/logger.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/tasks/holiday_welfare.dart';
import 'package:zm5/tasks/service/executability_engine.dart';
import 'package:zm5/tasks/service/online_progress.dart';
import 'package:zm5/tasks/service/rules/activity.dart';
import 'package:zm5/tasks/task.dart';
import 'package:zm5/tasks/trigger.dart';
import 'package:zm5/tasks/trigger_registry.dart';

/// 盛典福利（`holidayWelfare`）—— 官方 `scene.activityHandler.getHolidayWelfare {id}`
/// 领等级奖励、`scene.questHandler.commitQuest {qId}` 领任务（`GetRewardCommand`）。

const Map<String, Object?> _helper = <String, Object?>{
  '1': <String, Object?>{
    'id': 1,
    'activityId': 2057,
    'oneHolidayMoney': 100,
    'levelMax': 70,
    'activityTimeId': '2058;2059',
    // 与 `activityTimeId` 一一对应：含「每日」的那一段就是每日任务那一期。
    'labelNames': '每日挑战;第一周',
  },
};

const Map<String, Object?> _level = <String, Object?>{
  '1001': <String, Object?>{'id': 1001, 'levelType': 1, 'type': 'item', 'subType': 50515570, 'count': 1, 'holidayMoney': 0, 'describe': '烟花'},
  '1002': <String, Object?>{'id': 1002, 'levelType': 1, 'type': 'item', 'subType': 50510988, 'count': 5, 'holidayMoney': 100, 'describe': '秋枫兑奖券x5'},
  '1003': <String, Object?>{'id': 1003, 'levelType': 1, 'type': 'item', 'subType': 50506017, 'count': 1, 'holidayMoney': 200, 'describe': '灵魂药水'},
  // 至尊特权档（levelType 2，id = 2000 + 档号）：`open` 里没键 2 时**列出但不领**。
  '2001': <String, Object?>{'id': 2001, 'levelType': 2, 'type': 'item', 'subType': 50512981, 'count': 1, 'holidayMoney': 0, 'describe': '幻化石'},
  '2002': <String, Object?>{'id': 2002, 'levelType': 2, 'type': 'item', 'subType': 50510988, 'count': 10, 'holidayMoney': 100, 'describe': '秋枫兑奖券x10'},
};

/// `Prop` 表：**键是 9 位配置 id**，行里的 `id` 才是 8 位真道具 id（盛典表 `subType` 用的就是 8 位）。
const Map<String, Object?> _prop = <String, Object?>{
  '101031026': <String, Object?>{'id': 50515570, 'name': '2026烟花'},
  '101022092': <String, Object?>{'id': 50510988, 'name': '秋枫兑奖券'},
  '101012001': <String, Object?>{'id': 50506017, 'name': '灵魂药水'},
  '101030001': <String, Object?>{'id': 50512981, 'name': '幻化石'},
};

const Map<String, Object?> _hwTask = <String, Object?>{
  '9554001': <String, Object?>{'id': 9554001, 'taskClass': 95, 'activityId': 2058, 'rewardId': 10857, 'describe': '累计在线15分钟'},
  // 累计在线型（`taskType==27`）：够没够由唯一模型推导，`nextCheckAt` 才排得出时刻。
  '9554002': <String, Object?>{'id': 9554002, 'taskClass': 95, 'activityId': 2058, 'rewardId': 10857, 'describe': '累计在线30分钟', 'taskType': 27, 'targetNum': '900', 'targetId': 5},
  // 同一个「福星挑战」模板的三个档位（1/2/4 次）—— 用于「同名折叠」。
  '9554111': <String, Object?>{'id': 9554111, 'taskClass': 95, 'activityId': 2059, 'rewardId': 10858, 'name': '福星挑战', 'describe': '挑战福星1次', 'targetNum': '1'},
  '9554112': <String, Object?>{'id': 9554112, 'taskClass': 95, 'activityId': 2059, 'rewardId': 10858, 'name': '福星挑战', 'describe': '挑战福星2次', 'targetNum': '2'},
  '9554113': <String, Object?>{'id': 9554113, 'taskClass': 95, 'activityId': 2059, 'rewardId': 10858, 'name': '福星挑战', 'describe': '挑战福星4次', 'targetNum': '4'},
};

const Map<String, Object?> _reward = <String, Object?>{
  '10857': <String, Object?>{'id': 10857, 'type': 'coin', 'subType': 'holidayMoney', 'count': '10'},
  '10858': <String, Object?>{'id': 10858, 'type': 'coin', 'subType': 'holidayMoney', 'count': '30'},
};

/// `ObjectType` 表（币名来源）：`holidayMoney` → 「秋枫积分」。
const Map<String, Object?> _objectType = <String, Object?>{
  '54': <String, Object?>{
    'id': 54,
    'type': 'coin',
    'subType': 'holidayMoney',
    'describe': '秋枫积分',
  },
};

Object? _tables(String t) => switch (t) {
      'HolidayWelfareHelper' => _helper,
      'HolidayWelfare' => _level,
      'HolidayWelfareTask' => _hwTask,
      'Reward' => _reward,
      'ObjectType' => _objectType,
      'Prop' => _prop,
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

ActivityEntry _activeActivity() => ActivityEntry(
      id: 2057,
      name: '2026秋枫盛典',
      shelfTime: '2026/10/10-00:00:00',
      underTime: '2026/12/13-23:59:59',
      weekDay: '0;1;2;3;4;5;6',
      posName: '0;0;holidayWelfare',
    );

ActivityEntry _closedActivity() => ActivityEntry(
      id: 2057,
      name: '2026秋枫盛典',
      shelfTime: '2026/9/1-00:00:00',
      underTime: '2026/9/30-23:59:59',
      weekDay: '0;1;2;3;4;5;6',
      posName: '0;0;holidayWelfare',
    );

DailyContext _ctx({
  Object? holidayWelfare = const <String, Object?>{'holidayMoney': 0},
  Map<int, dynamic> questMap = const <int, dynamic>{},
  Map<int, QuestProgressSnapshot> snaps = const <int, QuestProgressSnapshot>{},
  ActivityEntry? activity,
  Object? Function(String)? tables,
}) =>
    DailyContext(
      slot: SlotInfo(index: 0),
      serverTime: DateTime(2026, 10, 15),
      catalog: _Catalog(activity: activity ?? _activeActivity()),
      questMap: questMap,
      progressSnaps: snaps,
      passedLevels: const <int, int>{},
      monthCardData: null,
      liveness: 0,
      holidayWelfare: holidayWelfare,
      tables: tables ?? _tables,
    );

Map<int, dynamic> _quest(int id, int status) => <int, dynamic>{
      id: <String, Object?>{'id': id, 'taskClass': 95, 'status': status},
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final engine = ExecutabilityEngine(FunctionOpenCatalog());
  final info = getDailyTaskInfo('holiday_welfare')!;

  group('盛典福利 · 六面', () {
    test('🟢 有 status==2 的盛典任务 → 可执行 ·「有 N 条可领」', () {
      final r = engine.evaluate(info, _ctx(questMap: _quest(9554001, 2)));
      expect(r.executable, isTrue);
      expect(r.stateWord, '可执行');
      expect(r.suffix, '可领 1 条');
    });

    test('🟢 无任务、有够档未领的等级奖励 → 可执行 ·「有 N 档奖励可领」', () {
      final r = engine.evaluate(info, _ctx(holidayWelfare: const {'holidayMoney': 100}));
      expect(r.stateWord, '可执行');
      expect(r.suffix, '可领 2 档'); // 1001(0分)、1002(100分)；level=2
    });

    test('🟡 只剩 status==1 → 待完成 ·「今日任务进行中」', () {
      final r = engine.evaluate(
        info,
        _ctx(
          // money=0 → level 1，但 1001 已领 → 无等级奖励可领。
          holidayWelfare: const {'holidayMoney': 0, 'rewardHistory': {'1001': 1}},
          questMap: _quest(9554001, 1),
        ),
      );
      expect(r.pending, isTrue);
      expect(r.stateWord, '待完成');
      expect(r.suffix, '今日进行中');
      expect(r.executable, isFalse);
    });

    test('🔵 任务全领完 + 等级奖励已领 → 已完成', () {
      final r = engine.evaluate(
        info,
        _ctx(
          holidayWelfare: const {
            'holidayMoney': 0,
            'rewardHistory': {'1001': 1},
          },
          questMap: _quest(9554001, 3),
        ),
      );
      expect(r.completed, isTrue);
      expect(r.stateWord, '已完成');
    });

    test('🔴 活动未开 → 不可执行 ·「活动未开放」', () {
      final r = engine.evaluate(
        info,
        _ctx(activity: _closedActivity(), questMap: _quest(9554001, 2)),
      );
      expect(r.executable, isFalse);
      expect(r.stateWord, '不可执行');
      expect(r.suffix, '活动未开放');
    });

    test('不猜：缺 HolidayWelfareHelper / 缺 holidayWelfare → 不表态（可执行）', () {
      final noHelper =
          engine.evaluate(info, _ctx(tables: (t) => t == 'HolidayWelfareHelper' ? null : _tables(t)));
      expect(noHelper.executable, isTrue);
      final noHw = engine.evaluate(info, _ctx(holidayWelfare: null));
      expect(noHw.executable, isTrue);
      expect(noHw.suffix, isEmpty);
      // 缺存档快照 → 两边都判「没有详情」。
      final c = _ctx(holidayWelfare: null);
      expect(HolidayWelfareRule().hasDetail(c, info), isFalse);
      expect(HolidayWelfareRule().fullDetail(c, info), isNull);
    });

    test('详情：本期名 + 起止 + 积分/等级，今日任务 / 本周任务 / 等级奖励三组', () {
      final c = _ctx(
        holidayWelfare: const {'holidayMoney': 150},
        questMap: <int, dynamic>{
          9554001: <String, Object?>{'id': 9554001, 'taskClass': 95, 'status': 3},
          9554111: <String, Object?>{'id': 9554111, 'taskClass': 95, 'status': 2},
        },
      );
      final rule = HolidayWelfareRule();
      expect(rule.hasDetail(c, info), rule.fullDetail(c, info) != null,
          reason: '有盛典任务/等级档 → 声明详情');
      final r = engine.evaluate(info, c);
      final d = r.fullDetail!;
      expect(d.summary, contains('2026秋枫盛典'));
      expect(d.summary, contains('积分 150'));
      final groups = {for (final g in d.groups) g.title: g};
      expect(groups.keys, containsAll(<String>['今日任务', '本周任务', '等级奖励']));
      expect(groups['今日任务']!.rows.single.value, '已领');
      expect(groups['本周任务']!.rows.single.value, '可领');
      // 周任务写明奖励积分（`ObjectType` 里 `holidayMoney` = 秋枫积分 ×30）。
      expect(groups['本周任务']!.rows.single.label, contains('秋枫积分+30'));
      // 等级奖励**一档两行**（`第 N 档`；官方 `HW1View.Item` 就是 `{level}档`），奖励是
      // **道具真名×数量**（按 `Prop` 行内 `id` 反查 8 位 subType；配置行的 describe 只是备注）。
      final lvRows = groups['等级奖励']!.rows;
      expect(lvRows.first.label, '第 1 档 · 普通奖励：2026烟花×1');
      expect(lvRows.first.value, '可领');
      expect(lvRows[1].label, '第 1 档 · 至尊特权：幻化石×1');
      expect(lvRows[1].value, '未购至尊特权', reason: '没买至尊特权也列出来，但不给「可领」');
      expect(lvRows.last.label, '第 3 档 · 普通奖励：灵魂药水×1');
      expect(lvRows.last.value, '还差 50 分');
    });

    test('已购至尊特权（open 里有键 2）→ 至尊特权行给状态，且可领', () {
      final r = engine.evaluate(
        info,
        _ctx(holidayWelfare: const {'holidayMoney': 150, 'open': <String, Object?>{'1': 1, '2': 1}}),
      );
      final groups = {for (final g in r.fullDetail!.groups) g.title: g};
      final vip = groups['等级奖励']!.rows.where((x) => x.label.contains('至尊特权'));
      expect(vip, hasLength(2), reason: '档 1、档 2 各一条至尊特权行');
      expect(vip.first.label, '第 1 档 · 至尊特权：幻化石×1');
      expect(vip.first.value, '可领');
      expect(vip.last.value, '可领');
      expect(vip.first.tone, DetailTone.claimable);
    });

    test('已领的至尊特权档显示「已领」', () {
      final r = engine.evaluate(
        info,
        _ctx(
          holidayWelfare: const {
            'holidayMoney': 150,
            'open': <String, Object?>{'1': 1, '2': 1},
            'rewardHistory': <String, Object?>{'2001': 1},
          },
        ),
      );
      final groups = {for (final g in r.fullDetail!.groups) g.title: g};
      final vip = groups['等级奖励']!.rows.firstWhere((x) => x.label.contains('至尊特权'));
      expect(vip.value, '已领');
      expect(vip.tone, DetailTone.done);
    });

    test('标题覆写 = 当期盛典名（旧期也照实显示旧期名）', () {
      final open = engine.evaluate(info, _ctx());
      expect(open.titleOverride, '2026秋枫盛典');
      final closed = engine.evaluate(info, _ctx(activity: _closedActivity()));
      expect(closed.titleOverride, '2026秋枫盛典');
      // 缺 Helper（认不出当期名）→ 不覆写，UI 退回「盛典福利」。
      final noHelper = engine.evaluate(
          info, _ctx(tables: (t) => t == 'HolidayWelfareHelper' ? null : _tables(t)));
      expect(noHelper.titleOverride, isNull);
    });

    test('每日那一期按 labelNames 定位（顺序颠倒也不分错组）', () {
      // activityTimeId = `2059;2058`，labelNames = `第一周;每日挑战` → 每日 = 2058（第二项）。
      const helper = <String, Object?>{
        '1': <String, Object?>{
          'id': 1,
          'activityId': 2057,
          'oneHolidayMoney': 100,
          'levelMax': 70,
          'activityTimeId': '2059;2058',
          'labelNames': '第一周;每日挑战',
        },
      };
      final r = engine.evaluate(
        info,
        _ctx(
          tables: (t) => t == 'HolidayWelfareHelper' ? helper : _tables(t),
          questMap: <int, dynamic>{
            9554001: <String, Object?>{'id': 9554001, 'taskClass': 95, 'status': 2},
            9554111: <String, Object?>{'id': 9554111, 'taskClass': 95, 'status': 2},
          },
        ),
      );
      final groups = {for (final g in r.fullDetail!.groups) g.title: g};
      expect(groups['今日任务']!.rows.single.label, contains('累计在线15分钟'),
          reason: '2058 是每日那一期（按 labelNames 认，不看顺序）');
      expect(groups['本周任务']!.rows.single.label, contains('挑战福星'));
    });

    test('详情：同一模板、不同档位的周任务折叠成一行（列表太长看不全）', () {
      final r = engine.evaluate(
        info,
        _ctx(
          questMap: <int, dynamic>{
            9554111: <String, Object?>{'id': 9554111, 'taskClass': 95, 'status': 3},
            9554112: <String, Object?>{'id': 9554112, 'taskClass': 95, 'status': 2},
            9554113: <String, Object?>{'id': 9554113, 'taskClass': 95, 'status': 1},
          },
        ),
      );
      final groups = {for (final g in r.fullDetail!.groups) g.title: g};
      final weekly = groups['本周任务']!;
      expect(weekly.rows, hasLength(1), reason: '三条同模板周任务折叠成一行');
      expect(weekly.rows.single.label, contains('挑战福星1/2/4次'));
      // 折叠行同样要写明积分（三档 rewardId 相同 → 取该奖励）。
      expect(weekly.rows.single.label, contains('秋枫积分+30'));
      expect(weekly.rows.single.value, '已领/可领/进行中');
      expect(weekly.rows.single.tone, DetailTone.claimable);
    });
  });

  // ------------------------------------------------------------------
  // `holidayPropNames`：按 `Prop` 表**实例**缓存 —— 同一张表第二次直接返回同一份
  // 映射（盛典详情每次判定都反查，原先每次都扫整表）；换表实例则重建。
  // ------------------------------------------------------------------
  group('盛典福利 · 后台候领', () {
    test('任务声明为候领（模式保持不变）', () {
      expect(info.background, TaskBackgroundMode.waitClaim);
    });

    test('当前可领 → nextCheckAt = 现在（后台立刻去领）', () {
      final r = engine.evaluate(info, _ctx(questMap: _quest(9554002, 2)));
      expect(r.executable, isTrue);
      expect(r.nextCheckAt, DateTime(2026, 10, 15));
    });

    test('已领取完成 → nextCheckAt = null（不重复执行）', () {
      final r = engine.evaluate(
        info,
        _ctx(
          holidayWelfare: const <String, Object?>{
            'holidayMoney': 0,
            'rewardHistory': <String, Object?>{'1001': 1},
          },
          questMap: _quest(9554001, 3),
        ),
      );
      expect(r.completed, isTrue);
      expect(r.nextCheckAt, isNull);
    });

    test('活动未开放 → nextCheckAt = null（玩法不存在，不排后台检查）', () {
      final r = engine.evaluate(
        info,
        _ctx(activity: _closedActivity(), questMap: _quest(9554001, 2)),
      );
      expect(r.nextCheckAt, isNull);
    });

    test('触发声明的时间与规则同源（进行中 + 快照照样对得上）', () {
      final ctx = _ctx(
        questMap: _quest(9554002, 1),
        snaps: <int, QuestProgressSnapshot>{
          9554002: QuestProgressSnapshot(
            <Object?, Object?>{5: 300},
            DateTime(2026, 10, 15).subtract(const Duration(seconds: 300)),
          ),
        },
      );
      final at = triggerOf('holiday_welfare')!.nextAt(ctx);
      expect(at, isNotNull, reason: '进行中 + 有快照 → 排得出到期时刻');
      expect(at, engine.evaluate(info, ctx).nextCheckAt);
      expect(triggerOf('holiday_welfare')!.wakeOn(ctx), contains(TriggerSignal.saveChanged));
    });
  });

  group('盛典福利 · Prop 名字映射缓存', () {
    test('同一张表 → 同一份映射，名字解析正确', () {
      final a = holidayPropNames(_prop);
      final b = holidayPropNames(_prop);
      expect(identical(a, b), isTrue, reason: '同一张 `Prop` 表不再重复扫表');
      expect(a['50510988'], '秋枫兑奖券');
      expect(a['50515570'], '2026烟花');
      expect(a.length, 4);
    });

    test('不同表实例 → 重建（不混用旧表的结果）', () {
      final first = holidayPropNames(_prop);
      final other = <String, Object?>{
        '101022092': <String, Object?>{'id': 50510988, 'name': '改名后的券'},
      };
      final second = holidayPropNames(other);
      expect(identical(first, second), isFalse, reason: '换了表实例 → 重新建映射');
      expect(second['50510988'], '改名后的券');
      expect(second.containsKey('50515570'), isFalse, reason: '不残留旧表的键');
      // 再切回原表 → 也重建（缓存只记最近一张表，不串档）。
      final third = holidayPropNames(_prop);
      expect(identical(third, second), isFalse);
      expect(third['50510988'], '秋枫兑奖券');
    });

    test('不是 Map → 空映射', () {
      expect(holidayPropNames(null), isEmpty);
      expect(holidayPropNames('不是表'), isEmpty);
      expect(holidayPropNames(<Object?>[]), isEmpty);
    });
  });

  group('盛典福利 · 执行', () {
    test('先领任务（拿积分）→ 再按新积分领等级奖励；顺序正确', () async {
      final calls = <(String, Map)>[];
      final ctx = TaskContext(
        onRequest: (route, body) async {
          calls.add((route, (body as Map).cast<String, Object?>()));
          if (route == kHolidayCommitRoute) {
            return <String, Object?>{
              'code': 200,
              'give': <Object?>[
                <String, Object?>{'type': 'coin', 'subType': 'holidayMoney', 'count': 10},
              ],
            };
          }
          // 领等级奖励 = 发奖路由：成功必须回奖（否则算「领取未生效」）。
          return <String, Object?>{
            'code': 200,
            'give': <Object?>[
              <String, Object?>{'type': 'item', 'subType': 50515570, 'count': 1},
            ],
          };
        },
        log: Logger()..minLevel = LogLevel.error,
        tables: _tables,
        daily: _ctx(
          holidayWelfare: const {'holidayMoney': 90},
          questMap: <int, dynamic>{
            9554001: <String, Object?>{'id': 9554001, 'taskClass': 95, 'status': 2},
            9554002: <String, Object?>{'id': 9554002, 'taskClass': 95, 'status': 2},
          },
        ),
      );
      final res = await HolidayWelfareTask().run(ctx);
      // 2 条任务（+20 积分 → 110 → level 2）→ 等级奖励 1001 / 1002。
      final commits = calls.where((c) => c.$1 == kHolidayCommitRoute).toList();
      final levels = calls.where((c) => c.$1 == kHolidayLevelRoute).toList();
      expect(commits.map((c) => c.$2['qId']), <Object?>[9554001, 9554002]);
      expect(levels.map((c) => c.$2['id']), <Object?>[1001, 1002]);
      final firstLevel = calls.indexWhere((c) => c.$1 == kHolidayLevelRoute);
      final lastCommit = calls.lastIndexWhere((c) => c.$1 == kHolidayCommitRoute);
      expect(lastCommit, lessThan(firstLevel), reason: '领任务全部在领等级奖励之前');
      expect(res.ok, isTrue, reason: res.message);
      expect(res.message, contains('领 2 条盛典任务'));
      expect(res.message, contains('2 档等级奖励'));
    });

    test('无任务、已够档 → 只领等级奖励', () async {
      final calls = <(String, Map)>[];
      final ctx = TaskContext(
        onRequest: (route, body) async {
          calls.add((route, (body as Map).cast<String, Object?>()));
          // 领等级奖励 = 发奖路由：成功必须回奖（否则算「领取未生效」）。
          return <String, Object?>{
            'code': 200,
            'give': <Object?>[
              <String, Object?>{'type': 'item', 'subType': 50515570, 'count': 1},
            ],
          };
        },
        log: Logger()..minLevel = LogLevel.error,
        tables: _tables,
        daily: _ctx(holidayWelfare: const {'holidayMoney': 100}),
      );
      final res = await HolidayWelfareTask().run(ctx);
      expect(calls.where((c) => c.$1 == kHolidayCommitRoute), isEmpty);
      expect(calls.where((c) => c.$1 == kHolidayLevelRoute), hasLength(2));
      expect(res.message, contains('领 0 条盛典任务'));
    });

    test('缺配置 / 缺存档 → 失败（不猜）', () async {
      final ctx = TaskContext(
        onRequest: (route, body) async => <String, Object?>{'code': 200},
        log: Logger()..minLevel = LogLevel.error,
        tables: (t) => null,
        daily: _ctx(tables: (t) => null),
      );
      final res = await HolidayWelfareTask().run(ctx);
      expect(res.ok, isFalse);
      expect(res.message, contains('HolidayWelfareHelper'));
    });
  });
}
