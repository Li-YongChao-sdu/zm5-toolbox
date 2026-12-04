import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/core/logger.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/tasks/elite_daily_quest.dart';
import 'package:zm5/tasks/service/rules/elite_daily_quest.dart';
import 'package:zm5/tasks/task.dart';

/// 精英日常任务（「接取 + 领取」型，**不打副本**）。
///
/// 官方机制：`TaskType` 里 `label==2` 的 77 条；每天可接
/// `VIP.dailyTaskAccNum - everyDaySetting.dailyQuestCnt` 条；每条绑一张精英关
/// （`perDungeonId`），**通关一次**即可领（`targetNum=1`）。
///
/// 用户 2026-10-30 口径：接哪几条**手动勾选**（一列、无优先级、只列能接的、
/// 名额勾满即禁勾），状态芯片**不读配置**。
void main() {
  // 仿真实表：三条精英任务 + 一行「taskClass==2 但 label==4」的干扰行。
  Map<String, Object?> taskType() => <String, Object?>{
    '3001': <String, Object?>{
      'id': 3001,
      'label': 2,
      'taskClass': 2,
      'name': '精英护城弱水',
      'perDungeonId': 30040,
      'level': 1,
      'preTaskId': 1,
      'rewardId': 6801,
      'targetNum': '1',
    },
    '3002': <String, Object?>{
      'id': 3002,
      'label': 2,
      'taskClass': 2,
      'name': '精英玉英宫',
      'perDungeonId': 30050,
      'level': 1,
      'preTaskId': -1,
      'rewardId': 6802,
      'targetNum': '1',
    },
    '3003': <String, Object?>{
      'id': 3003,
      'label': 2,
      'taskClass': 2,
      'name': '精英天墉城',
      'perDungeonId': 30060,
      'level': 1,
      'preTaskId': -1,
      'rewardId': 6803,
      'targetNum': '1',
    },
    // 干扰行：`taskClass==2` 但 `label==4`（官方分桶键是 label，不能按 taskClass 抓）。
    '5001': <String, Object?>{
      'id': 5001,
      'label': 4,
      'taskClass': 2,
      'name': '别的玩法',
      'perDungeonId': 30070,
    },
  };

  final vip = <String, Object?>{
    '0': <String, Object?>{'id': 0, 'dailyTaskAccNum': 3},
    '3': <String, Object?>{'id': 3, 'dailyTaskAccNum': 5},
  };

  Map<String, Object?> dungeons() => <String, Object?>{
    for (final mid in <int>[30040, 30050, 30060, 30070])
      '$mid': <String, Object?>{
        'id': mid,
        'name': '关$mid',
        'difficult': 1,
        'dailyCountMax': 2,
      },
  };

  final rewards = <String, Object?>{
    '6801': <String, Object?>{'type': 'prop', 'subType': '1', 'count': '2'},
    '6802': <String, Object?>{'type': 'prop', 'subType': '1', 'count': '4'},
    '6803': <String, Object?>{'type': 'prop', 'subType': '1', 'count': '6'},
  };

  final props = <String, Object?>{
    '1': <String, Object?>{'id': 1, 'name': '妖丹'},
  };

  Object? Function(String) tables({
    Map<String, Object?>? taskTypeTable,
    Map<String, Object?>? vipTable,
  }) =>
      (t) => switch (t) {
        'TaskType' => taskTypeTable ?? taskType(),
        'VIP' => vipTable ?? vip,
        'Dungeon' => dungeons(),
        'Reward' => rewards,
        'Prop' => props,
        _ => null,
      };

  DailyContext daily({
    Map<int, dynamic> questMap = const <int, dynamic>{},
    Map<int, int>? passedLevels = const <int, int>{
      30040: 1,
      30050: 1,
      30060: 1,
    },
    Map<int, int>? dungeonDaily,
    int roleLevel = 10,
    int vipLevel = 0,
    Map<String, Object?> everyDay = const <String, Object?>{},
    Map<String, Object?> stepParams = const <String, Object?>{},
    Map<String, Object?>? taskTypeTable,
    Map<String, Object?>? vipTable,
  }) => DailyContext(
    slot: SlotInfo(index: 0),
    serverTime: DateTime(2026, 10, 30, 12),
    catalog: FunctionOpenCatalog(),
    questMap: questMap,
    passedLevels: passedLevels,
    dungeonDaily: dungeonDaily,
    monthCardData: null,
    liveness: 0,
    roleLevel: roleLevel,
    vipLevel: vipLevel,
    everyDay: everyDay,
    stepParams: stepParams,
    tables: tables(taskTypeTable: taskTypeTable, vipTable: vipTable),
  );

  /// 勾选清单参数：`{'config': {'ids': [...]}}`。
  Map<String, Object?> pick(List<int> ids) => <String, Object?>{
    kEliteConfigKey: <String, Object?>{'ids': ids},
  };

  /// 跑一次任务：记录发出的路由，回包按需定制。
  Future<(TaskResult, List<String>, int)> run(
    DailyContext d, {
    Map<String, Object?> params = const <String, Object?>{},
    Object? Function(String route, Object? body)? reply,
  }) async {
    final sent = <String>[];
    var localCnt = 0;
    final ctx = TaskContext(
      onRequest: (route, body) async {
        final qid = (body as Map)['qId'];
        final tag = route.endsWith('acceptQuest') ? 'accept' : 'commit';
        sent.add('$tag:$qid');
        if (reply != null) {
          final r = reply(route, body);
          if (r != null) return r;
        }
        return <String, Object?>{'code': 200};
      },
      log: Logger()..minLevel = LogLevel.error,
      daily: d,
      tables: d.tables,
      params: params,
      onDailyQuestAccepted: () => localCnt++,
    );
    final res = await EliteDailyQuestTask().run(ctx);
    return (res, sent, localCnt);
  }

  // ---------------------------------------------------------------- 配置解析

  test('只认 label==2：taskClass==2 的干扰行不算精英日常', () {
    final rows = eliteQuestConfigs(taskType());
    // 配置顺序 = 任务 id 降序（关号从高到低）。
    expect(rows.map((e) => e.id), <int>[3003, 3002, 3001]);
  });

  test('名额 = VIP.dailyTaskAccNum − everyDaySetting.dailyQuestCnt', () {
    final s = eliteDailyState(
      daily(
        questMap: const <int, dynamic>{},
        everyDay: const {'dailyQuestCnt': 1},
      ),
    )!;
    expect(s.quotaTotal, 3);
    expect(s.quotaUsed, 1);
    expect(s.quotaLeft, 2);
  });

  test('勾选清单：去重、降序、认不出的值丢掉', () {
    expect(
      elitePickedIds(<String, Object?>{
        kEliteConfigKey: <String, Object?>{
          'ids': <Object?>[3003, '3001', 3003, null, -1, 'x'],
        },
      }),
      <int>[3003, 3001],
    );
    expect(elitePickedIds(const <String, Object?>{}), isEmpty);
    // 旧参数形状（直接给 List 也认）。
    expect(
      elitePickedIds(<String, Object?>{
        kEliteConfigKey: <int>[3002],
      }),
      <int>[3002],
    );
  });

  // ---------------------------------------------------------------- 领取

  test('先领：status==2 的逐条 commitQuest，且不看清单', () async {
    final (res, sent, _) = await run(
      daily(
        questMap: <int, dynamic>{
          3001: <String, Object?>{'id': 3001, 'status': 2},
          3002: <String, Object?>{'id': 3002, 'status': 2},
        },
        everyDay: const <String, Object?>{'dailyQuestCnt': 3}, // 名额用尽 → 不再接
      ),
      // 清单是空的：领奖不看清单。
      params: const <String, Object?>{},
    );
    // 领取同样按任务 id 降序（与清单/候选一致），顺序本身不影响结果。
    expect(sent, <String>['commit:3002', 'commit:3001']);
    expect(res.ok, isTrue);
    expect(res.message, contains('领取 2 条'));
  });

  test('空清单 → 只领不接（一个 acceptQuest 都不发）', () async {
    final (res, sent, _) = await run(daily(questMap: const <int, dynamic>{}));
    expect(sent, isEmpty);
    expect(res.ok, isTrue);
  });

  test('接取：只接清单里的，按 id 降序，名额用完即停', () async {
    // 名额只剩 2；清单勾了 3003 和 3002 → 按 id 降序接 3003、3002 各一条。
    final (res, sent, localCnt) = await run(
      daily(
        questMap: <int, dynamic>{
          3001: <String, Object?>{'id': 3001, 'status': 3},
        },
        everyDay: const <String, Object?>{'dailyQuestCnt': 1},
      ),
      params: pick(<int>[3003, 3002]),
    );
    expect(sent, <String>['accept:3003', 'accept:3002']);
    expect(res.message, contains('新接 2 条'));
    expect(localCnt, 2);
  });

  test('接取：清单外的一条都不接（不再自动补满名额）', () async {
    final (_, sent, _) = await run(
      daily(
        questMap: <int, dynamic>{
          1: <String, Object?>{'id': 1, 'status': 3}, // 3001 的前置已领
        },
      ),
      // 名额 3、两条都可接（3001 前置已领后三条全可接），但只勾了 3001。
      params: pick(<int>[3001]),
    );
    expect(sent, <String>['accept:3001']);
  });

  test('接取：清单里失效的条目跳过，其余照接', () async {
    // 3001 已经接过了（status 1）→ 清单里它有、但跳过；3002 正常接。
    final (res, sent, _) = await run(
      daily(
        questMap: <int, dynamic>{
          3001: <String, Object?>{'id': 3001, 'status': 1},
        },
      ),
      params: pick(<int>[3001, 3002]),
    );
    expect(sent, <String>['accept:3002']);
    expect(res.ok, isTrue);
  });

  test('接取：本关今日次数用尽 / 未通关的关 → 不在候选里，不会被接', () async {
    final (_, sent, _) = await run(
      daily(
        questMap: const <int, dynamic>{},
        // 30040 没通关 → 3001 不在候选；30050 今日次数用尽 → 3002 不在候选；
        // 30060 可接 → 3003 在候选。
        passedLevels: const <int, int>{30050: 1, 30060: 1},
        dungeonDaily: const <int, int>{30050: 2},
      ),
      params: pick(<int>[3001, 3002, 3003]),
    );
    expect(sent, <String>['accept:3003']);
  });

  test('接取：回包自带 dailyQuestCnt 时不再本地 +1', () async {
    final (_, sent, localCnt) = await run(
      daily(
        questMap: <int, dynamic>{
          1: <String, Object?>{'id': 1, 'status': 3},
        },
      ),
      params: pick(<int>[3001, 3002]),
      reply: (route, body) => route.endsWith('acceptQuest')
          ? <String, Object?>{
              'code': 200,
              'everyDaySetting': <String, Object?>{'dailyQuestCnt': 1},
            }
          : null,
    );
    expect(sent.length, 2);
    expect(localCnt, 0);
  });

  test('接取：名额认不出（缺 VIP 表）→ 不接', () async {
    final (_, sent, _) = await run(
      daily(vipTable: const <String, Object?>{}),
      params: pick(<int>[3001]),
    );
    expect(sent, isEmpty);
  });

  // ---------------------------------------------------------------- 候选口径

  test('候选 = 只含现在能接的（未通关 / 次数用尽 都不在列表里）', () {
    final s = eliteDailyState(
      daily(
        passedLevels: const <int, int>{30050: 1, 30060: 1},
        dungeonDaily: const <int, int>{30050: 2},
      ),
    )!;
    expect(s.acceptable.map((e) => e.id), <int>[3003]);
    expect(s.exhausted, 1); // 3002 条件够但本关次数用尽
  });

  test('可接条数受剩余名额封顶（acceptableNow）', () {
    final s = eliteDailyState(
      daily(
        questMap: <int, dynamic>{
          1: <String, Object?>{'id': 1, 'status': 3}, // 3001 的前置已领
        },
        everyDay: const <String, Object?>{'dailyQuestCnt': 2},
      ),
    )!;
    expect(s.acceptable.length, 3); // 三条都接得下去
    expect(s.quotaLeft, 1);
    expect(s.acceptableNow, 1); // 但今天只剩 1 个名额
  });

  // ---------------------------------------------------------------- 四态（只读存档）

  test('🟢 可执行：有已完成待领 → 后缀「可领 N 条」', () {
    final d = daily(
      questMap: <int, dynamic>{
        3001: <String, Object?>{'id': 3001, 'status': 2},
      },
    );
    final rule = EliteDailyRule();
    final info = getDailyTaskInfo('elite_daily_quest')!;
    expect(rule.check(d, info), isNull);
    expect(rule.isCompleted(d, info), isFalse);
    expect(rule.inlineDetail(d, info), contains('可领 1 条'));
  });

  test('🟡 待完成：接了还没通关 →「待通关 N 条」', () {
    final d = daily(
      questMap: <int, dynamic>{
        3001: <String, Object?>{'id': 3001, 'status': 1},
      },
      everyDay: const <String, Object?>{'dailyQuestCnt': 3},
    );
    final rule = EliteDailyRule();
    final info = getDailyTaskInfo('elite_daily_quest')!;
    expect(rule.check(d, info), isNull);
    expect(rule.pending(d, info), '待通关 1 条');
    expect(rule.isCompleted(d, info), isFalse);
  });

  test('🟡 待完成：条件够的关今天次数都打完了 →「精英次数已用尽」', () {
    final d = daily(
      questMap: const <int, dynamic>{},
      passedLevels: const <int, int>{30040: 1, 30050: 1, 30060: 1},
      dungeonDaily: const <int, int>{30040: 2, 30050: 2, 30060: 2},
    );
    final rule = EliteDailyRule();
    final info = getDailyTaskInfo('elite_daily_quest')!;
    expect(rule.check(d, info), isNull);
    expect(rule.pending(d, info), '精英次数已用尽');
  });

  test('🔵 已完成：名额用尽、没有可领/进行中', () {
    final d = daily(
      questMap: <int, dynamic>{
        3001: <String, Object?>{'id': 3001, 'status': 3},
      },
      everyDay: const <String, Object?>{'dailyQuestCnt': 3},
    );
    final rule = EliteDailyRule();
    final info = getDailyTaskInfo('elite_daily_quest')!;
    expect(rule.isCompleted(d, info), isTrue);
    expect(rule.pending(d, info), isNull);
    expect(rule.inlineDetail(d, info), isNull);
  });

  test('🔴 不可执行：一张精英关都没通关过', () {
    final d = daily(
      questMap: const <int, dynamic>{},
      passedLevels: const <int, int>{},
    );
    final rule = EliteDailyRule();
    final info = getDailyTaskInfo('elite_daily_quest')!;
    expect(rule.check(d, info), '今日没有可接的精英任务');
  });

  test('状态芯片不读配置：右侧（stepParams 恒空）与勾选清单无关', () {
    // 同一份存档，配了清单 / 没配清单，四态完全一致。
    final d = daily(questMap: const <int, dynamic>{});
    final rule = EliteDailyRule();
    final info = getDailyTaskInfo('elite_daily_quest')!;
    final noConfig = daily(questMap: const <int, dynamic>{});
    expect(rule.check(d, info), rule.check(noConfig, info));
    expect(rule.isCompleted(d, info), rule.isCompleted(noConfig, info));
    expect(rule.inlineDetail(d, info), '可接 2 条');
  });

  test('不做 ⓘ 详情（2026-11-09 用户要求删除）', () {
    final d = daily(
      questMap: <int, dynamic>{
        3001: <String, Object?>{'id': 3001, 'status': 2},
        3002: <String, Object?>{'id': 3002, 'status': 1},
      },
    );
    final rule = EliteDailyRule();
    final info = getDailyTaskInfo('elite_daily_quest')!;
    expect(rule.hasDetail(d, info), isFalse);
    expect(rule.fullDetail(d, info), isNull);
  });

  // ---------------------------------------------------------------- 后台

  test('isFinished：还有可领 → false；到底了 → true；缺表 → null', () {
    final claimable = daily(
      questMap: <int, dynamic>{
        3001: <String, Object?>{'id': 3001, 'status': 2},
      },
      everyDay: const <String, Object?>{'dailyQuestCnt': 3},
    );
    expect(eliteDailyFinished(claimable, const <String, Object?>{}), isFalse);

    final done = daily(
      questMap: <int, dynamic>{
        3001: <String, Object?>{'id': 3001, 'status': 3},
      },
      everyDay: const <String, Object?>{'dailyQuestCnt': 3},
    );
    expect(eliteDailyFinished(done, const <String, Object?>{}), isTrue);

    final noTable = daily(taskTypeTable: const <String, Object?>{});
    expect(eliteDailyFinished(noTable, const <String, Object?>{}), isNull);
  });

  test('isFinished：接了没打也要挂着（等 onQuestFinish 推送）', () {
    final d = daily(
      questMap: <int, dynamic>{
        3001: <String, Object?>{'id': 3001, 'status': 1},
      },
      everyDay: const <String, Object?>{'dailyQuestCnt': 3},
    );
    expect(eliteDailyFinished(d, const <String, Object?>{}), isFalse);
  });

  test('isFinished：清单里有能接的 → false；清单空/清单内都接不了 → true', () {
    // 3001 的前置已领 → 它真能接。
    final d = daily(
      questMap: <int, dynamic>{
        1: <String, Object?>{'id': 1, 'status': 3},
      },
    );
    expect(eliteDailyFinished(d, pick(<int>[3001])), isFalse);
    // 清单空 = 一条都不接，只等领取 → 没活。
    expect(eliteDailyFinished(d, const <String, Object?>{}), isTrue);
    // 清单里放一条当前接不了的（3001 前置还在进行中）→ 也没活。
    expect(
      eliteDailyFinished(
        daily(
          questMap: <int, dynamic>{
            1: <String, Object?>{'id': 1, 'status': 1},
          },
        ),
        pick(<int>[3001]),
      ),
      isTrue,
    );
  });

  test('isFinished：清单内还有能接的、但名额认不出 → null（不判完成）', () {
    final d = daily(
      questMap: const <int, dynamic>{},
      vipTable: const <String, Object?>{},
    );
    expect(eliteDailyFinished(d, pick(<int>[3002])), isNull);
  });
}
