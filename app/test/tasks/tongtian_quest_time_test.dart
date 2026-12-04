import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/core/logger.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/tasks/quest_claim.dart';
import 'package:zm5/tasks/service/executability_engine.dart';
import 'package:zm5/tasks/service/rules/growth.dart';
import 'package:zm5/tasks/service/rules/quest.dart';
import 'package:zm5/tasks/task.dart';
import 'package:zm5/tasks/tongtian_blessing.dart';

/// 通天祝福 / 主线支线领取的判据与执行。
///
/// 全部注入固定配置表与存档镜像，**不联网**。
void main() {
  DailyContext daily({
    Map<int, dynamic> questMap = const <int, dynamic>{},
    Map<int, dynamic> Function()? liveQuest,
    Map<String, Object?>? rawInfo,
    Map<String, Object?> everyDay = const <String, Object?>{},
    Map<String, Object?> everyWeek = const <String, Object?>{},
    Object? gift,
    Map<int, int>? passedLevels = const <int, int>{100: 1},
    int roleLevel = 10,
    Map<String, Object?> stepParams = const <String, Object?>{},
    Map<String, Map<String, Object?>> stepParamsByType =
        const <String, Map<String, Object?>>{},
    Object? Function(String)? tables,
  }) => DailyContext(
    slot: SlotInfo(index: 0),
    serverTime: DateTime(2026, 11, 3, 12),
    catalog: FunctionOpenCatalog(),
    questMap: questMap,
    liveQuestMap: liveQuest,
    passedLevels: passedLevels,
    monthCardData: null,
    liveness: 0,
    roleLevel: roleLevel,
    everyDay: everyDay,
    everyWeek: everyWeek,
    gift: gift,
    rawInfo: rawInfo,
    stepParams: stepParams,
    stepParamsByType: stepParamsByType,
    tables: tables,
  );

  ExecutabilityEngine engine(String key, ExecutabilityRule rule) =>
      ExecutabilityEngine(FunctionOpenCatalog())
        ..registerRuleForTest(key, rule);

  // ================================================================
  // 通天祝福
  // ================================================================

  group('通天祝福', () {
    Object? Function(String) tables({int? giftId = 501}) => (t) =>
        t == 'Common' && giftId != null
        ? <String, Object?>{
            '1': <String, Object?>{'tongtianBuffGiftId': giftId},
          }
        : null;

    test('giftId 取 Common[1].tongtianBuffGiftId；缺表 / 非正数 → null', () {
      expect(tongtianGiftId(tables()('Common')), 501);
      expect(tongtianGiftId(tables(giftId: null)('Common')), isNull);
      expect(tongtianGiftId(<String, Object?>{'1': <String, Object?>{}}), isNull);
    });

    test('已领认三处 gift：info.gift / everyDaySetting.gift / everyWeekSetting.gift', () {
      final t = tables();
      expect(tongtianClaimed(daily(gift: <String, Object?>{'501': 1}, tables: t), t), isTrue);
      expect(
        tongtianClaimed(
          daily(everyDay: <String, Object?>{'gift': <String, Object?>{'501': 1}}, tables: t),
          t,
        ),
        isTrue,
      );
      expect(
        tongtianClaimed(
          daily(everyWeek: <String, Object?>{'gift': <String, Object?>{'501': 1}}, tables: t),
          t,
        ),
        isTrue,
      );
      expect(tongtianClaimed(daily(tables: t), t), isFalse);
    });

    test('规则：未领可执行、已领完成、缺配置不可执行', () {
      final task = DailyTaskInfo.fromTaskInfo(
        const TongtianBlessingTask().info,
        rules: const <String>['tongtianBlessing'],
      );
      final e = engine('tongtianBlessing', TongtianBlessingRule());

      final ready = e.evaluate(task, daily(tables: tables()));
      expect(ready.state, ExecState.executable);
      expect(ready.chipText, '可执行 · 可领通天祝福');

      final done = e.evaluate(
        task,
        daily(gift: <String, Object?>{'501': 1}, tables: tables()),
      );
      expect(done.state, ExecState.completed);
      expect(done.chipText, '已完成 · 已领取');

      final missing = e.evaluate(task, daily(tables: tables(giftId: null)));
      expect(missing.state, ExecState.blocked);
      expect(missing.chipText, '不可执行 · 缺通天祝福配置');
    });

    test('run 发空 body，回包 200 后报「已领取通天祝福」', () async {
      final sent = <Object?>[];
      final ctx = TaskContext(
        onRequest: (route, body) async {
          sent.add(body);
          return <String, Object?>{'code': 200};
        },
        log: Logger()..minLevel = LogLevel.debug,
        daily: daily(tables: tables()),
        tables: tables(),
      );
      final res = await const TongtianBlessingTask().run(ctx);
      expect(res.ok, isTrue);
      expect(res.message, '已领取通天祝福');
      expect(sent.single, isA<Map<Object?, Object?>>());
      expect((sent.single! as Map).isEmpty, isTrue);
    });
  });

  // ================================================================
  // 主线 / 支线
  // ================================================================

  group('主线 / 支线任务', () {
    Map<String, Object?> taskTypes() => <String, Object?>{
      '1001': <String, Object?>{'id': 1001, 'label': 0, 'name': '主线甲', 'rewardId': 101},
      '1002': <String, Object?>{'id': 1002, 'label': 0, 'name': '主线乙', 'rewardId': 101},
      '1003': <String, Object?>{'id': 1003, 'label': 0, 'name': '主线丙', 'rewardId': 101},
      '2001': <String, Object?>{'id': 2001, 'label': 1, 'name': '支线甲', 'rewardId': 101},
      '2002': <String, Object?>{'id': 2002, 'label': 1, 'name': '支线乙', 'rewardId': 101},
      '3001': <String, Object?>{'id': 3001, 'label': 2, 'name': '精英甲'},
    };

    Object? Function(String) tables() => (t) => switch (t) {
      'TaskType' => taskTypes(),
      'Reward' => <String, Object?>{
        '101': <String, Object?>{
          'type': 'item',
          'subType': '101006010',
          'count': '2',
        },
      },
      'Prop' => <String, Object?>{
        '101006010': <String, Object?>{'name': '一阶草'},
      },
      _ => null,
    };

    test('只认 label + status==2：日常（label 2）和认不出 label 的都不碰', () {
      final qm = <int, dynamic>{
        1001: <String, Object?>{'status': 2},
        1002: <String, Object?>{'status': 3},
        2001: <String, Object?>{'status': 2},
        3001: <String, Object?>{'status': 2},
        9999: <String, Object?>{'status': 2},
      };
      expect(claimableQuestIds(qm, taskTypes(), kMainQuestLabel), <int>[1001]);
      expect(claimableQuestIds(qm, taskTypes(), kBranchQuestLabel), <int>[2001]);
    });

    test('详情：主线 / 支线两组，每行任务名 + 奖励 + 状态', () {
      final d = daily(
        questMap: <int, dynamic>{
          1001: <String, Object?>{'status': 2},
          1002: <String, Object?>{'status': 3},
          2001: <String, Object?>{'status': 1},
          3001: <String, Object?>{'status': 2},
        },
        tables: tables(),
      );
      final rule = QuestClaimRule();
      final info = DailyTaskInfo.fromTaskInfo(
        const QuestClaimTask().info,
        rules: const <String>['questClaim'],
      );
      expect(rule.hasDetail(d, info), isTrue);
      final detail = rule.fullDetail(d, info)!;
      expect(
        detail.groups.map((g) => g.title).toList(),
        <String>['主线（已完成 1/2）', '支线（已完成 0/1）'],
      );
      expect(detail.groups[0].rows[0].label, '主线甲 · 一阶草×2');
      expect(detail.groups[0].rows[0].value, '可领');
      expect(detail.groups[0].rows[1].value, '已领');
      expect(detail.groups[1].rows.single.value, '进行中');
      expect(detail.summary, '可领 1 条 · 已完成 1/3 条');
    });

    test('主线只领 label==0 的可领任务并报名称', () async {
      final qids = <int>[];
      final ctx = TaskContext(
        onRequest: (route, body) async {
          qids.add((body as Map)['qId'] as int);
          return <String, Object?>{'code': 200};
        },
        log: Logger()..minLevel = LogLevel.debug,
        daily: daily(
          questMap: <int, dynamic>{
            1001: <String, Object?>{'status': 2},
            1002: <String, Object?>{'status': 3},
            2001: <String, Object?>{'status': 2},
            3001: <String, Object?>{'status': 2},
          },
          tables: tables(),
        ),
        tables: tables(),
      );
      final res = await const QuestClaimTask().run(ctx);
      expect(qids, <int>[1001, 2001]);
      expect(res.ok, isTrue);
      expect(res.message, '领取 2 条任务：主线甲、支线甲');
    });

    test('支线只领 label==1 的可领任务', () async {
      final qids = <int>[];
      final ctx = TaskContext(
        onRequest: (route, body) async {
          qids.add((body as Map)['qId'] as int);
          return <String, Object?>{'code': 200};
        },
        log: Logger()..minLevel = LogLevel.debug,
        daily: daily(
          questMap: <int, dynamic>{
            2001: <String, Object?>{'status': 2},
            2002: <String, Object?>{'status': 1},
          },
          tables: tables(),
        ),
        tables: tables(),
      );
      final res = await const QuestClaimTask().run(ctx);
      expect(qids, <int>[2001]);
      expect(res.message, '领取 1 条任务：支线甲');
    });

    test('出售进阶材料：只卖本次回包里发的 propType==1006 道具', () async {
      final sold = <String>[];
      final prop = <String, Object?>{
        '101006019': <String, Object?>{
          'name': '井木甲',
          'propType': 1006,
          'isSell': 1,
        },
        '101006021': <String, Object?>{
          'name': '飞廉刺',
          'propType': 1006,
          'isSell': 0,
        },
        '101005002': <String, Object?>{
          'name': '赤血石',
          'propType': 1005,
          'isSell': 1,
        },
      };
      Object? tbl(String name) => switch (name) {
        'TaskType' => taskTypes(),
        'Prop' => prop,
        _ => null,
      };
      // 背包里**原本就有** 5 个井木甲（之前攒的）：不许动它。
      final raw = <String, Object?>{
        'bag': <String, Object?>{
          'item': <String, Object?>{
            'old': <String, Object?>{'id': '101006019', 'count': 5},
          },
        },
      };
      final ctx = TaskContext(
        onRequest: (route, body) async {
          if (route == 'scene.itemHandler.sellObject') {
            final m = body as Map;
            sold.add('${m['id']}×${m['count']}');
            return <String, Object?>{'code': 200};
          }
          // 领取回包：发 2 个井木甲（可卖）+ 2 个飞廉刺（不可卖）+ 2 个赤血石（非进阶材料）。
          return <String, Object?>{
            'code': 200,
            'give': <Object?>[
              <String, Object?>{'type': 'item', 'subType': '101006019', 'count': 2},
              <String, Object?>{'type': 'item', 'subType': '101006021', 'count': 2},
              <String, Object?>{'type': 'item', 'subType': '101005002', 'count': 2},
            ],
          };
        },
        log: Logger()..minLevel = LogLevel.debug,
        params: const <String, Object?>{'sellMaterials': true},
        saveInfo: () => raw,
        daily: daily(
          questMap: <int, dynamic>{
            1001: <String, Object?>{'status': 2},
          },
          tables: tbl,
        ),
        tables: tbl,
      );
      final res = await const QuestClaimTask().run(ctx);
      // 数量按回包给的数量卖，背包里原来的 5 个不动。
      expect(sold, <String>['101006019×2']);
      expect(
        ((raw['bag'] as Map)['item'] as Map)['old'],
        <String, Object?>{'id': '101006019', 'count': 5},
      );
      expect(res.ok, isTrue);
      expect(res.message, contains('出售进阶材料 1 种'));
    });

    test('领一条卖一条：每领一条后立即出售这条回包发的进阶材料', () async {
      final order = <String>[];
      final sold = <String>[];
      final prop = <String, Object?>{
        '101006019': <String, Object?>{
          'name': '井木甲',
          'propType': 1006,
          'isSell': 1,
        },
      };
      Object? tbl(String name) => switch (name) {
        'TaskType' => taskTypes(),
        'Prop' => prop,
        _ => null,
      };
      final ctx = TaskContext(
        onRequest: (route, body) async {
          if (route == 'scene.itemHandler.sellObject') {
            order.add('卖');
            final m = body as Map;
            sold.add('${m['id']}×${m['count']}');
            return <String, Object?>{'code': 200};
          }
          final qid = (body as Map)['qId'] as int;
          order.add('领$qid');
          // 每条领取回包各自发 1 个井木甲。
          return <String, Object?>{
            'code': 200,
            'give': <Object?>[
              <String, Object?>{'type': 'item', 'subType': '101006019', 'count': 1},
            ],
          };
        },
        log: Logger()..minLevel = LogLevel.debug,
        params: const <String, Object?>{'sellMaterials': true},
        daily: daily(
          questMap: <int, dynamic>{
            1002: <String, Object?>{'status': 2},
            1003: <String, Object?>{'status': 2},
          },
          tables: tbl,
        ),
        tables: tbl,
      );
      final res = await const QuestClaimTask().run(ctx);
      // 领一条 → 卖一次 → 再领下一条，背包不会累积到满。
      expect(order, <String>['领1002', '卖', '领1003', '卖']);
      expect(sold, <String>['101006019×1', '101006019×1']);
      expect(ctx.failures, isEmpty);
      expect(res.ok, isTrue);
      expect(res.message, '领取 2 条任务：主线乙、主线丙；出售进阶材料 1 种');
    });

    test('每领一条后重读最新表，且同一 id 不重复领', () async {
      final mirror = <int, dynamic>{
        1002: <String, Object?>{'status': 2},
        1003: <String, Object?>{'status': 1},
      };
      final qids = <int>[];
      final ctx = TaskContext(
        onRequest: (route, body) async {
          final qid = (body as Map)['qId'] as int;
          qids.add(qid);
          // 领掉一条后，服务端把下一条当场翻成可领（任务链式完成）。
          if (qid == 1002) (mirror[1003] as Map<String, Object?>)['status'] = 2;
          return <String, Object?>{'code': 200};
        },
        log: Logger()..minLevel = LogLevel.debug,
        daily: daily(
          questMap: mirror,
          liveQuest: () => mirror,
          tables: tables(),
        ),
        tables: tables(),
      );
      final res = await const QuestClaimTask().run(ctx);
      expect(qids, <int>[1002, 1003]);
      expect(res.ok, isTrue);
    });

    test('规则：有可领则可执行、没有则暂无可领任务', () {
      final task = DailyTaskInfo.fromTaskInfo(
        const QuestClaimTask().info,
        rules: const <String>['questClaim'],
      );
      final e = engine('questClaim', QuestClaimRule());

      final ready = e.evaluate(
        task,
        daily(
          questMap: <int, dynamic>{
            1001: <String, Object?>{'status': 2},
          },
          tables: tables(),
        ),
      );
      expect(ready.state, ExecState.executable);
      expect(ready.chipText, '可执行 · 可领 1 条');

      final blocked = e.evaluate(
        task,
        daily(
          questMap: <int, dynamic>{
            1001: <String, Object?>{'status': 3},
          },
          tables: tables(),
        ),
      );
      expect(blocked.state, ExecState.blocked);
      expect(blocked.chipText, '不可执行 · 暂无可领任务');
    });

    test('日志里的名称串不超过 40 字', () {
      final names = <String>[
        for (var i = 0; i < 20; i++) '很长很长很长很长的任务名称$i',
      ];
      final text = questClaimNameText(names);
      expect(text.length, lessThanOrEqualTo(40));
      expect(text.endsWith('…'), isTrue);
    });
  });

}
