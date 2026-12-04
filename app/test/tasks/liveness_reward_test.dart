import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/core/logger.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/tasks/liveness_reward.dart';
import 'package:zm5/tasks/service/rules/growth.dart';
import 'package:zm5/tasks/task.dart';

/// 成长之路·活跃度（批次 2 #1）：档位**自动遍历**，只领达标且未领的。
///
/// 官方 `GrowthProxy.getReward` → `scene.livenessHandler.getReward {rewardId}`
/// （`GrowthProxy.as:43-46`）；可领判据 `GrowthActiveView.update`（`:183-238`）：
/// * `livenessType==0`：`everyDaySetting.activePoint >= activePoint` 且
///   `everyDaySetting.livenessReward` **没有**该 id；
/// * `livenessType==1`：`everyWeekSetting.activePoint >= activePoint` 且
///   `everyWeekSetting.livenessReward` 没有该 id。
void main() {
  // 仿真实表：日 30/60/90/120，周 450/900；外加一条 count=0（灰）与 type=2（隐藏）。
  final table = <String, Object?>{
    '1': <String, Object?>{'id': 1, 'activePoint': 30, 'livenessType': 0, 'count': '5;5'},
    '2': <String, Object?>{'id': 2, 'activePoint': 60, 'livenessType': 0, 'count': '5;5'},
    '3': <String, Object?>{'id': 3, 'activePoint': 90, 'livenessType': 0, 'count': '1;5'},
    '4': <String, Object?>{'id': 4, 'activePoint': 120, 'livenessType': 0, 'count': '5;5'},
    '5': <String, Object?>{'id': 5, 'activePoint': 150, 'livenessType': 0, 'count': 0},
    '6': <String, Object?>{'id': 6, 'activePoint': 200, 'livenessType': 2, 'count': '1'},
    '11': <String, Object?>{'id': 11, 'activePoint': 450, 'livenessType': 1, 'count': '1'},
    '12': <String, Object?>{'id': 12, 'activePoint': 900, 'livenessType': 1, 'count': '1'},
  };

  DailyContext daily({
    Map<String, Object?> everyDay = const {},
    Map<String, Object?> everyWeek = const {},
    Map<int, dynamic> questMap = const <int, dynamic>{},
    Object? Function(String)? tables,
  }) =>
      DailyContext(
        slot: SlotInfo(index: 0),
        serverTime: DateTime(2026, 1, 1),
        catalog: FunctionOpenCatalog(),
        questMap: questMap,
        passedLevels: null,
        monthCardData: null,
        liveness: 0,
        everyDay: everyDay,
        everyWeek: everyWeek,
        tables: tables,
      );

  Future<(TaskResult, List<int>)> run({
    Object? Function(String)? tables,
    Map<String, Object?> everyDay = const {},
    Map<String, Object?> everyWeek = const {},
    Map<int, dynamic> questMap = const <int, dynamic>{},
    Object? liveness,
    List<String>? calls,
    List<int>? gained,
  }) async {
    final ids = <int>[];
    final ctx = TaskContext(
      onRequest: (route, body) async {
        if (route.endsWith('getReward')) {
          ids.add((body as Map)['rewardId'] as int);
          calls?.add('reward');
          // 领奖路由成功必须回奖（否则任务按「领取未生效」判失败）。
          return <String, Object?>{
            'code': 200,
            'give': <Object?>[
              <String, Object?>{'type': 'item', 'subType': 1, 'count': 1},
            ],
          };
        }
        if (route.endsWith('commitQuest')) {
          calls?.add('quest:${(body as Map)['qId']}');
          return <String, Object?>{'code': 200};
        }
        return <String, Object?>{'code': 200};
      },
      log: Logger()..minLevel = LogLevel.error,
      // 引擎接 `SaveState.addLivenessPoint`（官方 `GrowthProxy.commitBack` 的本地累加）。
      onLivenessPointGained: gained?.add,
      daily: daily(
        everyDay: everyDay,
        everyWeek: everyWeek,
        questMap: questMap,
      ),
      tables: tables ??
          (t) => switch (t) {
                'LivenessReward' => table,
                'Liveness' => liveness,
                _ => null,
              },
    );
    final res = await LivenessRewardTask().run(ctx);
    return (res, ids);
  }

  test('日活跃 90：领 30/60/90 三档，不领 120', () async {
    final (res, ids) = await run(everyDay: const {'activePoint': 90});
    expect(res.ok, isTrue, reason: res.message);
    expect(ids, <int>[1, 2, 3]);
  });

  test('已领 1/2 的旗标 → 只领 3', () async {
    final (_, ids) = await run(everyDay: const {
      'activePoint': 90,
      'livenessReward': <String, Object?>{'1': true, '2': true},
    });
    expect(ids, <int>[3]);
  });

  test('周活跃 450：领周档 11（日档未达标不领）', () async {
    final (_, ids) = await run(everyWeek: const {'activePoint': 450});
    expect(ids, <int>[11]);
  });

  test('count==0 / livenessType==2 的档位跳过', () async {
    final (_, ids) = await run(everyDay: const {'activePoint': 9999});
    expect(ids, <int>[1, 2, 3, 4]); // 5 是 count==0，6 是 type==2
  });

  test('无达标档位 → 成功且不发包', () async {
    final (res, ids) = await run(everyDay: const {'activePoint': 10});
    expect(res.ok, isTrue);
    expect(ids, isEmpty);
  });

  test('缺 LivenessReward 表 → 失败、不发包', () async {
    final (res, ids) = await run(tables: (_) => null);
    expect(res.ok, isFalse);
    expect(ids, isEmpty);
  });

  // bug#6：旧判据 =「没有可领的档 + 领过至少一档」→ 周档领到 450 后、日档今天也领过，
  // 就立刻报「已完成」，其实周 900 还没到、日档明天还会刷新。
  // 新判据 =「没有可领的档」**且**「本周期所有有效档都已领（日 && 周）」。
  group('状态规则：本周期档位全领才算「已完成」（bug#6）', () {
    // 仿真实表：日 5 档 30/60/90/120/150 + 周 2 档 450/900（全部 count != 0）。
    final ruleTable = <String, Object?>{
      '1': <String, Object?>{'id': 1, 'activePoint': 30, 'livenessType': 0, 'count': '5;5'},
      '2': <String, Object?>{'id': 2, 'activePoint': 60, 'livenessType': 0, 'count': '5;5'},
      '3': <String, Object?>{'id': 3, 'activePoint': 90, 'livenessType': 0, 'count': '5;5'},
      '4': <String, Object?>{'id': 4, 'activePoint': 120, 'livenessType': 0, 'count': '5;5'},
      '5': <String, Object?>{'id': 5, 'activePoint': 150, 'livenessType': 0, 'count': '5;5'},
      '11': <String, Object?>{'id': 11, 'activePoint': 450, 'livenessType': 1, 'count': '1'},
      '12': <String, Object?>{'id': 12, 'activePoint': 900, 'livenessType': 1, 'count': '1'},
    };

    final rule = LivenessRewardRule();
    final info = DailyTaskInfo.fromTaskInfo(
      LivenessRewardTask().info,
      rules: const <String>['livenessReward'],
    );

    final dayAllClaimed = <String, Object?>{
      for (final id in <int>[1, 2, 3, 4, 5]) '$id': true,
    };

    DailyContext ruleCtx({
      required Map<String, Object?> everyDay,
      required Map<String, Object?> everyWeek,
    }) =>
        DailyContext(
          slot: SlotInfo(index: 0),
          serverTime: DateTime(2026, 1, 1),
          catalog: FunctionOpenCatalog(),
          questMap: const <int, dynamic>{},
          passedLevels: null,
          monthCardData: null,
          liveness: 0,
          everyDay: everyDay,
          everyWeek: everyWeek,
          tables: (t) => t == 'LivenessReward' ? ruleTable : null,
        );

    test('日档全领、周只领 450（周 900 还没到）→ 未完成（回归 bug#6）', () {
      final c = ruleCtx(
        everyDay: <String, Object?>{
          'activePoint': 150,
          'livenessReward': dayAllClaimed,
        },
        everyWeek: <String, Object?>{
          'activePoint': 450,
          'livenessReward': <String, Object?>{'11': true},
        },
      );
      expect(rule.isCompleted(c, info), isFalse,
          reason: '日档明天还会刷新、周 900 还没领 → 不能算「已完成」');
      expect(rule.pending(c, info), '活跃度还差 450 点');
      expect(rule.inlineDetail(c, info), isNull, reason: '此刻确实没有可领的档');
    });

    test('日、周所有有效档都领了 → 已完成', () {
      final c = ruleCtx(
        everyDay: <String, Object?>{
          'activePoint': 150,
          'livenessReward': dayAllClaimed,
        },
        everyWeek: <String, Object?>{
          'activePoint': 450,
          'livenessReward': <String, Object?>{'11': true, '12': true},
        },
      );
      expect(rule.isCompleted(c, info), isTrue);
      expect(rule.pending(c, info), isNull);
      expect(rule.inlineDetail(c, info), isNull);
    });

    test('详情 summary 写明日 / 周各已领多少', () {
      final c = ruleCtx(
        everyDay: <String, Object?>{
          'activePoint': 150,
          'livenessReward': <String, Object?>{'1': true, '2': true, '3': true, '4': true, '5': true},
        },
        everyWeek: <String, Object?>{
          'activePoint': 450,
          'livenessReward': <String, Object?>{'11': true},
        },
      );
      final d = rule.fullDetail(c, info)!;
      expect(d.summary, contains('日 5/5'));
      expect(d.summary, contains('周 1/2'));
    });
  });

  // 用户 2026-10-25：详情要能看出「今天做哪些任务」，且**按账号养成隐藏**
  // （客户端会藏掉等级不够 / 功能没开 / 前置没做的任务，我们也藏）。
  group('详情：今日任务 + 按养成隐藏', () {
    final ruleTable = <String, Object?>{
      '1': <String, Object?>{'id': 1, 'activePoint': 30, 'livenessType': 0, 'count': '5;5'},
      '11': <String, Object?>{'id': 11, 'activePoint': 450, 'livenessType': 1, 'count': '1'},
    };
    const taskTable = <String, Object?>{
      // 等级 48 才能看到、需要 `starMaze` 功能。
      '990001': <String, Object?>{
        'id': 990001, 'name': '星斗挑战', 'describe': '完成一轮星斗挑战',
        'activePoint': 10, 'order': 1, 'level': 48, 'levelMax': 999,
        'openModule': 'starMaze', 'showPreTaskId': -1, 'dungeonId': -1,
      },
      // 等级 7 起，需要 `fuLuShou`。
      '990002': <String, Object?>{
        'id': 990002, 'name': '禄星挑战', 'describe': '通关1次禄星副本。',
        'activePoint': 10, 'order': 2, 'level': 7, 'levelMax': 999,
        'openModule': 'fuLuShou', 'showPreTaskId': -1, 'dungeonId': -1,
      },
      // 有前置任务 990009；`openModuleParam` 是 null（要能容忍）。
      '990003': <String, Object?>{
        'id': 990003, 'name': '使用点券', 'describe': '花费1000点券。',
        'activePoint': 100, 'order': 3, 'level': 20, 'levelMax': 999,
        'openModule': 'mall', 'openModuleParam': null, 'showPreTaskId': 990009,
        'dungeonId': -1,
      },
      // 已过等级上限（老区号）→ 不显示。
      '990004': <String, Object?>{
        'id': 990004, 'name': '旧上限', 'describe': '老活动',
        'activePoint': 5, 'order': 4, 'level': 1, 'levelMax': 10,
        'openModule': null, 'showPreTaskId': -1, 'dungeonId': -1,
      },
      // 要先通关副本 61（万象古树）才显示（官方 `Unify.checkOpen` 的 dungeonId）。
      '990032': <String, Object?>{
        'id': 990032, 'name': '万象古树', 'describe': '通关万象古树1次',
        'activePoint': 10, 'order': 5, 'level': 12, 'levelMax': 999,
        'openModule': 'forest', 'showPreTaskId': -1, 'dungeonId': 61,
      },
    };

    Object? tables(String t) => switch (t) {
          'LivenessReward' => ruleTable,
          'Liveness' => taskTable,
          _ => null,
        };

    DailyContext ctx({
      int roleLevel = 60,
      Object? Function(String)? tableOf,
      Map<int, dynamic> questMap = const <int, dynamic>{},
      FunctionOpenCatalogBase? catalog,
      Map<String, Object?> everyDay = const <String, Object?>{},
      Map<String, Object?> everyWeek = const <String, Object?>{},
      Map<int, int>? passedLevels,
    }) =>
        DailyContext(
          slot: SlotInfo(index: 0),
          serverTime: DateTime(2026, 1, 1),
          catalog: catalog ?? FunctionOpenCatalog(),
          questMap: questMap,
          passedLevels: passedLevels,
          monthCardData: null,
          liveness: 0,
          roleLevel: roleLevel,
          everyDay: everyDay,
          everyWeek: everyWeek,
          tables: tableOf ?? tables,
        );

    test('livenessTasks：按 order 排、null/"null" 归一、字段齐全', () {
      final rows = livenessTasks(taskTable);
      expect(rows.map((t) => t.id), <int>[990001, 990002, 990003, 990004, 990032]);
      expect(rows.first.points, 10);
      expect(rows.first.openModule, 'starMaze');
      expect(rows[2].preTaskId, 990009);
      expect(rows[3].openModule, isEmpty, reason: 'JSON null 要归一成空串');
      expect(rows.first.openParam, isNull);
    });

    // 官方 `Unify.checkOpen` 的 level 分支就是「玩家等级 >= vo.level」，
    // 所以 `level: 9999`（联盟贡献）在客户端**永远不显示** —— 之前我按「不卡」处理是猜的。
    test('level=9999 按字面永不满足 → 不显示；openModule="-1" 归一为空', () {
      const t = <String, Object?>{
        '990015': <String, Object?>{
          'id': 990015, 'name': '联盟贡献', 'describe': '捐献', 'activePoint': 15,
          'order': 1, 'level': 9999, 'levelMax': 999,
          'openModule': '-1', 'showPreTaskId': -1, 'dungeonId': 12,
        },
      };
      final row = livenessTasks(t).single;
      expect(row.minLevel, 9999, reason: '按字面解析，不做哨兵归一');
      expect(row.openModule, isEmpty, reason: '-1 = 没有功能名');
      expect(livenessTaskVisible(ctx(roleLevel: 60), row), isFalse);
      // 但存档里已经有这条任务 → 官方那个 `||` 会显示。
      expect(
        livenessTaskVisible(
          ctx(roleLevel: 60, questMap: <int, dynamic>{
            990015: <String, Object?>{'id': 990015, 'status': 1},
          }),
          row,
        ),
        isTrue,
      );
    });

    test('等级：不够 / 超过上限都隐藏；等级未知（0）则不按等级藏', () {
      final rows = livenessTasks(taskTable);
      final starMaze = rows.firstWhere((t) => t.id == 990001); // level 48
      final oldMax = rows.firstWhere((t) => t.id == 990004); // levelMax 10
      expect(livenessTaskVisible(ctx(roleLevel: 47), starMaze), isFalse);
      expect(livenessTaskVisible(ctx(roleLevel: 48), starMaze), isTrue);
      expect(livenessTaskVisible(ctx(roleLevel: 30), oldMax), isFalse);
      expect(
        livenessTaskVisible(ctx(roleLevel: 10), oldMax),
        isFalse,
        reason: '官方是 level < levelMax（严格小于），等于上限也不显示',
      );
      expect(livenessTaskVisible(ctx(roleLevel: 0), starMaze), isTrue,
          reason: '角色等级未知时不猜，宁可显示');
    });

    // 官方只用 `openModule` 决定按钮是「前往」还是「领取」，**不参与隐藏**
    // （`GrowthActiveView.createItem` 的 checkOpen 名单里没有它）。
    test('功能没开 → 照样显示（openModule 不参与可见性）', () {
      final rows = livenessTasks(taskTable);
      final mall = rows.firstWhere((t) => t.id == 990003);
      expect(
        livenessTaskVisible(ctx(catalog: _LockedCatalog(<String>{'mall'})), mall),
        isTrue,
      );
    });

    // 配置表 32 条里 22 条带 `dungeonId`：没通关那个副本的话，官方列表里根本没有这条，
    // 我们之前漏判 → 一堆「未开始」多出来（用户 2026-10-25）。
    test('副本没通关 → 隐藏；通关了才显示；没有通关数据则不猜', () {
      final forest = livenessTasks(taskTable).last; // dungeonId 61
      expect(forest.dungeonId, 61);
      expect(livenessTaskVisible(ctx(passedLevels: const <int, int>{}), forest), isFalse);
      expect(livenessTaskVisible(ctx(passedLevels: const <int, int>{61: 1}), forest), isTrue);
      expect(
        livenessTaskVisible(ctx(passedLevels: null), forest),
        isTrue,
        reason: '还没进档 / 没有通关数据 → 认不出，不隐藏',
      );
    });

    test('存档里有这条任务 → 无条件显示（官方那个 ||）', () {
      final oldMax =
          livenessTasks(taskTable).firstWhere((t) => t.id == 990004); // levelMax 10
      expect(livenessTaskVisible(ctx(roleLevel: 60), oldMax), isFalse);
      expect(
        livenessTaskVisible(
          ctx(roleLevel: 60, questMap: <int, dynamic>{
            990004: <String, Object?>{'id': 990004, 'status': 3},
          }),
          oldMax,
        ),
        isTrue,
      );
    });

    test('前置任务：明确没做完才藏；存档里没记录不藏（不猜）', () {
      final rows = livenessTasks(taskTable);
      final coupon = rows.firstWhere((t) => t.id == 990003); // showPreTaskId 990009
      expect(
        livenessTaskVisible(
          ctx(questMap: <int, dynamic>{990009: <String, Object?>{'id': 990009, 'status': 1}}),
          coupon,
        ),
        isFalse,
      );
      expect(
        livenessTaskVisible(
          ctx(questMap: <int, dynamic>{990009: <String, Object?>{'id': 990009, 'status': 3}}),
          coupon,
        ),
        isTrue,
      );
      expect(livenessTaskVisible(ctx(), coupon), isTrue,
          reason: '前置任务的记录都没有 → 不猜「没做」');
    });

    test('详情第一组是「今日任务」，每条带积分、状态跟着 quest 走', () {
      final rule = LivenessRewardRule();
      final info = DailyTaskInfo.fromTaskInfo(
        LivenessRewardTask().info,
        rules: const <String>['livenessReward'],
      );
      final d = rule.fullDetail(
        ctx(
          roleLevel: 60,
          questMap: <int, dynamic>{
            990001: <String, Object?>{'id': 990001, 'status': 3},
            990002: <String, Object?>{'id': 990002, 'status': 1},
          },
        ),
        info,
      )!;
      expect(d.groups.first.title, contains('今日任务'));
      expect(d.groups.first.title, contains('1/2'),
          reason: '990003 存档没记录（官方当作「完成」不给按钮）→ 不列；'
              '990004 被等级上限藏掉；990032 副本没通关藏掉');
      expect(d.groups.first.title, contains('+10 点'));
      final labels = d.groups.first.rows.map((r) => r.label).toList();
      expect(labels.first, '完成一轮星斗挑战 · +10 点');
      expect(d.groups.first.rows.first.value, '已完成');
      expect(d.groups.first.rows[1].value, '进行中');
      expect(d.groups.first.rows.length, 2,
          reason: '只剩 990001（已完成）+ 990002（进行中）——「未开始」的行不列');
    });

    test('isFinished：有可领 → false；日/周都领完 → true；缺表 → null', () {
      final dayAll = <String, Object?>{'1': true};
      final weekAll = <String, Object?>{'11': true};
      expect(
        livenessFinished(
          ctx(
            everyDay: <String, Object?>{'activePoint': 30},
            everyWeek: <String, Object?>{'activePoint': 0},
          ),
          const <String, Object?>{},
        ),
        isFalse,
        reason: '日档 30 点够了、还没领 → 现在就能领',
      );
      expect(
        livenessFinished(
          ctx(
            everyDay: <String, Object?>{'activePoint': 30, 'livenessReward': dayAll},
            everyWeek: <String, Object?>{'activePoint': 450, 'livenessReward': weekAll},
          ),
          const <String, Object?>{},
        ),
        isTrue,
        reason: '日、周有效档都领完 = 今天做完了',
      );
      expect(
        livenessFinished(
          ctx(
            everyDay: <String, Object?>{'activePoint': 30, 'livenessReward': dayAll},
            everyWeek: <String, Object?>{'activePoint': 450},
          ),
          const <String, Object?>{},
        ),
        isFalse,
        reason: 'A 方案：周档没领完就还算没做完',
      );
      expect(
        livenessFinished(ctx(tableOf: (t) => null), const <String, Object?>{}),
        isNull,
      );
    });
  });
  // 用户 2026-10-25：活跃度不只领档位 —— `Liveness` 表里的任务做完也是「可领」
  // （界面里「每日登录」「神秘商店购买3次」「完成灵宠采集1次」亮着绿字却没人领）。
  // 这些任务的奖励里含活跃度点数，所以**任务必须先领**：不领点数不涨，档位永远差几点。
  group('任务也能领：先领任务、再领档位', () {
    const livenessTable = <String, Object?>{
      '990001': <String, Object?>{
        'id': 990001, 'name': '每日登录', 'describe': '每日登录。',
        'activePoint': 10, 'order': 1, 'level': 1, 'levelMax': 999,
        'openModule': '-1', 'showPreTaskId': -1,
      },
      '990002': <String, Object?>{
        'id': 990002, 'name': '神秘商店', 'describe': '神秘商店购买3次。',
        'activePoint': 10, 'order': 2, 'level': 1, 'levelMax': 999,
        'openModule': '-1', 'showPreTaskId': -1,
      },
      '990003': <String, Object?>{
        'id': 990003, 'name': '使用点券', 'describe': '花费100点券。',
        'activePoint': 30, 'order': 3, 'level': 1, 'levelMax': 999,
        'openModule': '-1', 'showPreTaskId': -1,
      },
    };

    test('status==2 的任务按 order 先领，然后才领档位', () async {
      final calls = <String>[];
      final (res, ids) = await run(
        liveness: livenessTable,
        calls: calls,
        questMap: <int, dynamic>{
          990001: <String, Object?>{'id': 990001, 'status': 2},
          990002: <String, Object?>{'id': 990002, 'status': 1}, // 进行中，不领
          990003: <String, Object?>{'id': 990003, 'status': 2},
        },
        everyDay: const <String, Object?>{'activePoint': 30},
      );
      // 30（存档）+ 10 + 30（两条任务）= 70 点 → 当场够 30 / 60 两档。
      expect(calls, <String>[
        'quest:990001',
        'quest:990003',
        'reward',
        'reward',
      ]);
      expect(ids, <int>[1, 2], reason: '本地累加后的点数足够前两档');
      expect(res.ok, isTrue, reason: res.message);
      expect(res.message, contains('领 2 条任务奖励'));
      expect(res.message, contains('领 2 个档位'));
    });

    // 用户 2026-10-25：任务奖励领了、档位还提示「差 30」，重登才能领 ——
    // 因为 `commitQuest` 回包不带 `everyDaySetting`，点数要**本地累加**（官方同构）。
    test('领完任务点数刚好够门槛 → 同一趟就把档位领掉（不用重登）', () async {
      final calls = <String>[];
      final gained = <int>[];
      final (res, ids) = await run(
        liveness: livenessTable,
        calls: calls,
        gained: gained,
        questMap: <int, dynamic>{
          990001: <String, Object?>{'id': 990001, 'status': 2}, // +10 点
        },
        everyDay: const <String, Object?>{'activePoint': 20}, // 20 + 10 = 30
      );
      expect(gained, <int>[10], reason: '领到就上报点数，镜像本地累加');
      expect(calls, <String>['quest:990001', 'reward'], reason: '同一趟接着领档位');
      expect(ids, <int>[1], reason: '30 点刚好够第一档');
      expect(res.ok, isTrue, reason: res.message);
      expect(res.message, contains('领 1 条任务奖励'));
      expect(res.message, contains('领 1 个档位'));
    });

    // 防御：万一服务端把新点数随回包下发，镜像已经是最新 —— 再本地加就会算两遍。
    test('回包自带 activePoint → 不本地加、本趟不领档位（防算两遍）', () async {
      final gained = <int>[];
      final ids = <int>[];
      final ctx = TaskContext(
        onRequest: (route, body) async {
          if (route.endsWith('commitQuest')) {
            return <String, Object?>{
              'code': 200,
              'everyDaySetting': <String, Object?>{'activePoint': 30},
            };
          }
          if (route.endsWith('getReward')) ids.add((body as Map)['rewardId'] as int);
          return <String, Object?>{'code': 200};
        },
        log: Logger()..minLevel = LogLevel.error,
        onLivenessPointGained: gained.add,
        daily: daily(
          everyDay: const <String, Object?>{'activePoint': 20},
          questMap: <int, dynamic>{
            990001: <String, Object?>{'id': 990001, 'status': 2},
          },
        ),
        tables: (t) => switch (t) {
          'LivenessReward' => table,
          'Liveness' => livenessTable,
          _ => null,
        },
      );
      final res = await LivenessRewardTask().run(ctx);
      expect(gained, isEmpty, reason: '服务端已下发点数，不能再本地加');
      expect(ids, isEmpty, reason: '本趟按旧快照算不出新点数，留给下一趟');
      expect(res.ok, isTrue, reason: res.message);
      expect(res.message, contains('领 1 条任务奖励'));
    });

    test('任务领取失败 → 不报点数（失败不能把点数加上去）', () async {
      final gained = <int>[];
      final ids = <int>[];
      final ctx = TaskContext(
        onRequest: (route, body) async {
          if (route.endsWith('commitQuest')) {
            return <String, Object?>{'code': 500, 'error': '任务状态异常'};
          }
          if (route.endsWith('getReward')) ids.add((body as Map)['rewardId'] as int);
          return <String, Object?>{'code': 200};
        },
        log: Logger()..minLevel = LogLevel.error,
        onLivenessPointGained: gained.add,
        daily: daily(
          everyDay: const <String, Object?>{'activePoint': 20},
          questMap: <int, dynamic>{
            990001: <String, Object?>{'id': 990001, 'status': 2},
          },
        ),
        tables: (t) => t == 'Liveness' ? livenessTable : null,
      );
      final res = await LivenessRewardTask().run(ctx);
      expect(gained, isEmpty, reason: '失败不加点');
      expect(ids, isEmpty, reason: '点数没涨，档位还不够');
      expect(res.ok, isFalse);
    });

    test('只有任务可领、档位都不够 → 也算成功并领任务', () async {
      final calls = <String>[];
      final (res, ids) = await run(
        liveness: livenessTable,
        calls: calls,
        questMap: <int, dynamic>{
          990001: <String, Object?>{'id': 990001, 'status': 2},
        },
        everyDay: const <String, Object?>{'activePoint': 10},
      );
      expect(calls, <String>['quest:990001']);
      expect(ids, isEmpty);
      expect(res.ok, isTrue, reason: res.message);
      expect(res.message, contains('领 1 条任务奖励'));
    });

    test('一个都没得领 → 「无新任务或档位可领」，不发包', () async {
      final calls = <String>[];
      final (res, _) = await run(
        liveness: livenessTable,
        calls: calls,
        questMap: <int, dynamic>{
          990001: <String, Object?>{'id': 990001, 'status': 3},
        },
        everyDay: const <String, Object?>{'activePoint': 5},
      );
      expect(calls, isEmpty);
      expect(res.ok, isTrue);
      expect(res.message, contains('无新任务或档位可领'));
    });

    test('claimableLivenessQuestIds：只收 status==2、按 order 排、表外 id 不管', () {
      final c = daily(
        tables: (t) => t == 'Liveness' ? livenessTable : null,
        questMap: <int, dynamic>{
          990003: <String, Object?>{'id': 990003, 'status': 2},
          990001: <String, Object?>{'id': 990001, 'status': 2},
          990002: <String, Object?>{'id': 990002, 'status': 3},
          123456: <String, Object?>{'id': 123456, 'status': 2}, // 不在表里
        },
      );
      expect(claimableLivenessQuestIds(c), <int>[990001, 990003]);
    });

    // 「做完没有」只在一处定义：状态灯和后台续跑都走 livenessAllDone。
    test('livenessAllDone：日/周档全领但还有可领任务 → false', () {
      const tiers = <String, Object?>{
        '1': <String, Object?>{'id': 1, 'activePoint': 30, 'livenessType': 0, 'count': '5;5'},
        '11': <String, Object?>{'id': 11, 'activePoint': 450, 'livenessType': 1, 'count': '1'},
      };
      DailyContext c(Map<int, dynamic> quest) => daily(
            tables: (t) => switch (t) {
              'LivenessReward' => tiers,
              'Liveness' => livenessTable,
              _ => null,
            },
            everyDay: const <String, Object?>{
              'activePoint': 30,
              'livenessReward': <String, Object?>{'1': true},
            },
            everyWeek: const <String, Object?>{
              'activePoint': 450,
              'livenessReward': <String, Object?>{'11': true},
            },
            questMap: quest,
          );

      expect(livenessAllDone(c(const <int, dynamic>{})), isTrue, reason: '全领干净');
      expect(
        livenessAllDone(c(<int, dynamic>{
          990001: <String, Object?>{'id': 990001, 'status': 2},
        })),
        isFalse,
        reason: '还有任务奖励没领 = 今天没做完',
      );
      expect(livenessFinished(c(const <int, dynamic>{}), const {}), isTrue);
    });

    test('规则：有可领任务 → 不报「还差 N 点」，后缀带任务数', () {
      const tiers = <String, Object?>{
        '1': <String, Object?>{'id': 1, 'activePoint': 30, 'livenessType': 0, 'count': '5;5'},
      };
      final c = daily(
        tables: (t) => switch (t) {
          'LivenessReward' => tiers,
          'Liveness' => livenessTable,
          _ => null,
        },
        everyDay: const <String, Object?>{'activePoint': 10},
        questMap: <int, dynamic>{
          990001: <String, Object?>{'id': 990001, 'status': 2},
        },
      );
      final info = DailyTaskInfo.fromTaskInfo(
        LivenessRewardTask().info,
        rules: const <String>['livenessReward'],
      );
      final rule = LivenessRewardRule();
      expect(rule.isCompleted(c, info), isFalse);
      expect(rule.pending(c, info), isNull, reason: '现在就能领，不能报黄灯');
      expect(rule.inlineDetail(c, info), '可领 1 条任务');
    });
  });
}

/// 可指定「哪些功能名判定为未解锁」的目录（测试用）。
class _LockedCatalog implements FunctionOpenCatalogBase {
  _LockedCatalog(this.locked);

  final Set<String> locked;

  @override
  Future<void> load() async {}

  @override
  ActivityEntry? getActivity(int id) => null;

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
  }) => functionOpenName != null && locked.contains(functionOpenName)
      ? UnlockResult.locked('需 ${roleLevel + 1} 级')
      : UnlockResult.unlocked();
}
