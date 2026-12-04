import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/battle/item_use.dart';
import 'package:zm5/core/logger.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/services/panel_facts.dart';
import 'package:zm5/tasks/service/rules/sky_tree.dart';
import 'package:zm5/tasks/sky_tree.dart';
import 'package:zm5/tasks/task.dart';

/// 噩梦天树王：`getDungeonWingId` → `beginDungeonWing` → 打一局 →
/// 逐件 `getDungeonWingReward` → `endDungeonWing`（每周 2 次、关卡由服务端下发）。
void main() {
  Object? Function(String) tables() => (t) => switch (t) {
        'Dungeon' => <String, Object?>{
            '700301': <String, Object?>{
              'id': 700301,
              'name': '天树王·金翅大鹏雕',
              'powerMin2': 268435455,
            },
            '700601': <String, Object?>{
              'id': 700601,
              'name': '噩梦盘云根',
              'powerMin2': 500000,
              'prevId': '700301',
            },
            '700602': <String, Object?>{
              'id': 700602,
              'name': '噩梦擎天茎',
              'powerMin2': 500000,
              'prevId': '700301',
            },
            '700603': <String, Object?>{
              'id': 700603,
              'name': '噩梦覆日梢',
              'powerMin2': 500000,
              'prevId': '700301',
            },
          },
        _ => null,
      };

  DailyContext dailyCtx({
    int power = 600000,
    Map<int, int>? passedLevels = const <int, int>{700301: 1},
    Object? Function(String)? table,
    PanelFacts? panel,
  }) =>
      DailyContext(
        slot: SlotInfo(index: 0, roleLevel: 100),
        serverTime: DateTime(2026, 10, 22),
        catalog: FunctionOpenCatalog(),
        questMap: const {},
        passedLevels: passedLevels,
        monthCardData: null,
        liveness: 0,
        power: power,
        tables: table ?? tables(),
        panel: panel,
      );

  /// 进档补拉的翼链快照（`getDungeonWingId` 回包）。
  PanelFacts wingPanel(int cnt) => PanelFacts()
    ..dungeonWing = <String, Object?>{'code': 200, 'cnt': cnt, 'dungeonId': 700601};

  /// 一局的标准回包；测试只改自己关心的那一条。
  ///
  /// [statusFor] / [beginFor] 按**局号**（1 起）给回包 —— 多局循环里每局都要
  /// 重读 status、且 begin 的 cnt 要跟着递减，静态回包表达不了。
  Future<({TaskResult res, List<(String, Object?)> calls})> runTask({
    Map<String, Object?>? status,
    Map<String, Object?>? begin,
    Map<String, Object?> Function(Object? body)? reward,
    Map<String, Object?>? end,
    DailyContext? daily,
    Map<String, Object?> params = const <String, Object?>{},
    Random? rng,
    Map<String, Object?> Function(int round)? statusFor,
    Map<String, Object?> Function(int round)? beginFor,
  }) async {
    final calls = <(String, Object?)>[];
    var statusCalls = 0;
    var beginCalls = 0;
    final res = await const SkyTreeTask().run(TaskContext(
      onRequest: (route, body) async {
        calls.add((route, body));
        switch (route) {
          case skyTreeStatusRoute:
            statusCalls++;
            return statusFor?.call(statusCalls) ??
                status ??
                <String, Object?>{
                  'code': 200,
                  'cnt': 2,
                  'dungeonId': 700601,
                };
          case skyTreeBeginRoute:
            beginCalls++;
            return beginFor?.call(beginCalls) ??
                begin ??
                <String, Object?>{'code': 200, 'cnt': 1};
          case skyTreeRewardRoute:
            return reward?.call(body) ?? <String, Object?>{'code': 200};
          case skyTreeEndRoute:
            return end ?? <String, Object?>{'code': 200};
        }
        return <String, Object?>{'code': 200};
      },
      sleep: (d) async {},
      log: Logger()..minLevel = LogLevel.error,
      tables: tables(),
      daily: daily,
      params: params,
      rng: rng,
    ));
    return (res: res, calls: calls);
  }

  Map<Object?, Object?> endBodyOf(List<(String, Object?)> calls) =>
      calls.firstWhere((c) => c.$1 == skyTreeEndRoute).$2
          as Map<Object?, Object?>;

  group('纯函数', () {
    test('每周上限 = 2（DungeonWingHelper[1].challengeNumMax）', () {
      expect(skyTreeLimit(), 2);
    });

    test('三张图的击杀数：700601→3 / 700602→2 / 700603→3', () {
      expect(<int>[
        skyTreeKillCountOf(700601),
        skyTreeKillCountOf(700602),
        skyTreeKillCountOf(700603),
      ], <int>[3, 2, 3]);
      // 认不出的图不编数字。
      expect(skyTreeKillCountOf(700604), 0);
    });

    test('一局时长 = stageSec ± jitterSec（默认 30±5，随机源外部喂）', () {
      expect(skyTreeStageSeconds(30, 5, 0), 25);
      expect(skyTreeStageSeconds(30, 5, 0.5), 30);
      expect(skyTreeStageSeconds(30, 5, 0.999999), 35);
      // 抖动 0 = 固定值。
      expect(skyTreeStageSeconds(45, 0, 0.7), 45);
    });

    test('战力门槛读三张图的 powerMin2（读不到 → 0 = 判不了）', () {
      expect(skyTreeNeedPower(tables()), 500000);
      expect(skyTreeNeedPower(null), 0);
      expect(
        skyTreeNeedPower((t) => t == 'Dungeon'
            ? <String, Object?>{
                '700601': <String, Object?>{'id': 700601, 'powerMin2': 268435455},
              }
            : null),
        0,
        reason: '哨兵值 = 不要求，不是 0 战力',
      );
    });

    test('参数集：基础区 3 项 + 高级区战绩/道具，缺省默认值与常量同源', () {
      final ps = skyTreeParams(dailyCtx());
      Object? def(String key) {
        for (final p in ps) {
          if (p.key == key) return p.defaultValue;
        }
        return null;
      }

      // 每周就 2 次 → 添加时默认给满（用户 2026-11-03 三轮）。
      expect(def('times'), 2);
      expect(def('stageSec'), kSkyTreeStageSec);
      expect(def('stageJitterSec'), kSkyTreeStageJitterSec);
      expect(def('intervalSec'), 1, reason: '与刷图间隔同值（dungeon_run_params.dart:465）');
      expect(def('maxCombo'), kSkyTreeMaxCombo);
      expect(def('useMagicWeaponCnt'), kSkyTreeMagicWeaponCnt);
      expect(def('useBossCardCnt'), kSkyTreeBossCardCnt);
      expect(def('killMonsterCnt'), 0, reason: '0 = 按图自动');
      // times 每周只有 2 次 → 上限钉死 2。
      for (final p in ps) {
        if (p.key == 'times') expect(p.max, 2);
      }
    });
  });

  group('执行（run）', () {
    test('默认（无 params）= 1 局；begin 一次，回包 cnt=1 后正常 reward → end', () async {
      final r = await runTask(
        begin: <String, Object?>{
          'code': 200,
          'cnt': 1,
          'drop': <Object?>[
            <String, Object?>{'type': 'item', 'subType': '101026006', 'count': 1},
            <String, Object?>{'type': 'coin', 'subType': 'spirit', 'count': 100},
          ],
        },
        reward: (body) => <String, Object?>{
          'code': 200,
          'give': <Object?>[
            <String, Object?>{
              'type': 'coin',
              'subType': 'spirit',
              'count': 50,
            },
          ],
        },
      );
      expect(r.res.ok, isTrue, reason: r.res.message);
      expect(
        r.calls.map((c) => c.$1),
        <String>[
          skyTreeStatusRoute,
          skyTreeBeginRoute,
          skyTreeRewardRoute,
          skyTreeRewardRoute,
          skyTreeEndRoute,
        ],
        reason: '顺序必须是 读次数 → 进本 → 打 → 逐件领 → 结算',
      );
      expect(r.res.message, contains('完成 1/1 局（噩梦盘云根）'));
      expect(r.res.message, contains('灵魂+100'));
    });

    test('times: 2 → begin/end 各 2 次，每局前都重读 status，cnt 递减 2→1→0', () async {
      final r = await runTask(
        params: const <String, Object?>{'times': 2},
        statusFor: (round) => <String, Object?>{
          'code': 200,
          'cnt': 3 - round, // 第 1 局读剩 2，第 2 局读剩 1
          'dungeonId': 700601,
        },
        beginFor: (round) => <String, Object?>{
          'code': 200,
          'cnt': 2 - round, // 进本后剩 1 → 0
        },
      );
      expect(r.res.ok, isTrue, reason: r.res.message);
      expect(
        r.calls.map((c) => c.$1),
        <String>[
          skyTreeStatusRoute,
          skyTreeBeginRoute,
          skyTreeEndRoute,
          skyTreeStatusRoute, // 第二局重新实读
          skyTreeBeginRoute,
          skyTreeEndRoute,
        ],
        reason: '每局都要重读本周剩余（局与局之间次数/地图可能变）；'
            '这局没配 drop → 没有逐件领取',
      );
      expect(r.res.message, contains('完成 2/2 局'));
    });

    test('times: 2 但 cnt 只有 1 → 第二局前停，结果 ok 且注明用尽', () async {
      final r = await runTask(
        params: const <String, Object?>{'times': 2},
        statusFor: (round) => <String, Object?>{
          'code': 200,
          'cnt': round == 1 ? 1 : 0,
          'dungeonId': 700601,
        },
        beginFor: (round) => <String, Object?>{'code': 200, 'cnt': 0},
      );
      expect(r.res.ok, isTrue, reason: r.res.message);
      expect(r.res.message, contains('完成 1/2 局'));
      expect(r.res.message, contains('本周次数已用尽'));
      final ends = r.calls.where((c) => c.$1 == skyTreeEndRoute).length;
      expect(ends, 1, reason: '只打完了第 1 局');
    });

    test('end body 用参数值（抖动 0 → 完全确定；rng 可注入）', () async {
      final r = await runTask(
        params: const <String, Object?>{
          'times': 1,
          'stageSec': 20,
          'stageJitterSec': 0,
          'maxCombo': 33,
          'maxComboJitter': 0,
          'useMagicWeaponCnt': 2,
          'useMagicWeaponCntJitter': 0,
          'useBossCardCnt': 3,
          'useBossCardCntJitter': 0,
          'killMonsterCnt': 5,
        },
        rng: Random(7),
      );
      expect(r.res.ok, isTrue, reason: r.res.message);
      final body = endBodyOf(r.calls);
      expect(body.keys.toSet(), <Object?>{
        'win',
        'maxCombo',
        'killMonsterCnt',
        'useMagicWeaponCnt',
        'useBossCardCnt',
      });
      expect(body['win'], 0, reason: '官方 isNewSkyTree 分支硬编码 0（ExitBattleServerCmd.as:95-105）');
      expect(body['maxCombo'], 33);
      expect(body['useMagicWeaponCnt'], 2);
      expect(body['useBossCardCnt'], 3);
      expect(body['killMonsterCnt'], 5, reason: '配了就用配置值');
    });

    test('缺省战绩：连击/法宝/Boss卡落在默认档 ± 抖动内；击杀数按图给', () async {
      Future<Map<Object?, Object?>> bodyOf(int mid) async {
        final r = await runTask(
          status: <String, Object?>{
            'code': 200,
            'cnt': 2,
            'dungeonId': mid,
          },
          rng: Random(42),
        );
        expect(r.res.ok, isTrue, reason: r.res.message);
        return endBodyOf(r.calls);
      }

      final a = await bodyOf(700601);
      expect(a['killMonsterCnt'], 3);
      expect(a['maxCombo'], inInclusiveRange(20, 40),
          reason: '默认 30 ± 10');
      expect(a['useMagicWeaponCnt'], 1,
          reason: '默认 1 ± 0（30 秒档）→ 恒 1');
      expect(a['useBossCardCnt'], inInclusiveRange(0, 1),
          reason: '默认 0 ± 1（30 秒档）');

      final b = await bodyOf(700602);
      expect(b['killMonsterCnt'], 2, reason: '擎天茎只有 2 只小怪');

      final c = await bodyOf(700603);
      expect(c['killMonsterCnt'], 3);
    });

    test('有 consumptions → 等待期内发出 useItem（战斗内用药）', () async {
      final r = await runTask(
        params: const <String, Object?>{
          'consumptions': <Object?>[
            <String, Object?>{
              'itemId': '101009001',
              'target': '',
              'count': 1,
              'atPct': 50,
              'atJitterPct': 0,
              'countJitterPct': 0,
            },
          ],
        },
      );
      expect(r.res.ok, isTrue, reason: r.res.message);
      expect(
        r.calls.any((c) => c.$1 == kUseItemRoute),
        isTrue,
        reason: '单局等待期间要按时间线把配的道具用掉（照 dungeon_run_sim 同一套）',
      );
    });

    test('cnt=0 → 只读一次状态就收手，结果 ok「本周次数已用尽」', () async {
      final r = await runTask(
        status: <String, Object?>{
          'code': 200,
          'cnt': 0,
          'dungeonId': 700601,
        },
      );
      expect(r.res.ok, isTrue);
      expect(r.res.message, contains('本周次数已用尽'));
      expect(r.calls.map((c) => c.$1), <String>[skyTreeStatusRoute]);
    });

    test('cnt 缺失 → fail 且不发 begin（不浪费次数）', () async {
      final r = await runTask(
        status: <String, Object?>{'code': 200, 'dungeonId': 700601},
      );
      expect(r.res.ok, isFalse);
      expect(r.res.message, contains('无法确认周次数'));
      expect(r.res.message, contains('避免浪费次数'));
      expect(r.calls.map((c) => c.$1), <String>[skyTreeStatusRoute]);
    });

    test('cnt=3（超出免费上限）→ fail 且不发 begin', () async {
      final r = await runTask(
        status: <String, Object?>{
          'code': 200,
          'cnt': 3,
          'dungeonId': 700601,
        },
      );
      expect(r.res.ok, isFalse);
      expect(r.res.message, contains('无法确认周次数'));
      expect(r.calls.map((c) => c.$1), <String>[skyTreeStatusRoute]);
    });

    test('读取失败（code≠200）→ fail「读不到本周次数」，不发 begin', () async {
      final r = await runTask(
        status: <String, Object?>{'code': 500, 'error': '服务器忙'},
      );
      expect(r.res.ok, isFalse);
      expect(r.res.message, contains('读不到本周次数'));
      expect(r.calls.map((c) => c.$1), <String>[skyTreeStatusRoute]);
    });

    test('dungeonId 不在三张周轮换图里 → fail，不猜、不发 begin', () async {
      final r = await runTask(
        status: <String, Object?>{
          'code': 200,
          'cnt': 2,
          'dungeonId': 700604,
        },
      );
      expect(r.res.ok, isFalse);
      expect(r.res.message, contains('认不出'));
      expect(r.calls.map((c) => c.$1), <String>[skyTreeStatusRoute]);
    });

    test('begin 回包 cnt 没递减 → fail，提示本次机会可能已用掉', () async {
      final r = await runTask(
        begin: <String, Object?>{'code': 200, 'cnt': 2, 'drop': <Object?>[]},
      );
      expect(r.res.ok, isFalse);
      expect(r.res.message, contains('本次机会可能已用掉'));
      expect(
        r.calls.map((c) => c.$1),
        <String>[skyTreeStatusRoute, skyTreeBeginRoute],
        reason: '次数不对就不再领奖 / 结算，免得再白扣一次',
      );
    });

    test('begin 成功 → 扣后的 cnt 写回进档快照（芯片立刻变「剩 1 次」）', () async {
      final panel = PanelFacts()
        ..dungeonWing = <String, Object?>{'code': 200, 'cnt': 2, 'dungeonId': 700601};
      final r = await runTask(daily: dailyCtx(panel: panel));
      expect(r.res.ok, isTrue, reason: r.res.message);
      expect(r.calls, isNotEmpty);
      expect(panel.dungeonWingCnt, 1, reason: 'begin 回包的 cnt 是扣后权威值');
    });

    test('begin 被拒 → fail，不发领奖 / 结算', () async {
      final r = await runTask(
        begin: <String, Object?>{'code': 500, 'error': '次数不足'},
      );
      expect(r.res.ok, isFalse);
      expect(
        r.calls.map((c) => c.$1),
        <String>[skyTreeStatusRoute, skyTreeBeginRoute],
      );
    });

    test('drop 2 件 → getDungeonWingReward 按 dropIndex 发 2 次（缺则用下标）', () async {
      final r = await runTask(
        begin: <String, Object?>{
          'code': 200,
          'cnt': 1,
          'drop': <Object?>[
            <String, Object?>{'dropIndex': 5},
            <String, Object?>{},
          ],
        },
      );
      expect(r.res.ok, isTrue, reason: r.res.message);
      final indexes = r.calls
          .where((c) => c.$1 == skyTreeRewardRoute)
          .map((c) => (c.$2 as Map)['index'])
          .toList();
      expect(indexes, <Object?>[5, 1], reason: '缺 dropIndex = 数组下标（LevelDropVo.as:54-62）');
    });

    test('结算被拒 → fail，提示机会可能已用掉', () async {
      final r = await runTask(
        end: <String, Object?>{'code': 500, 'error': '挑战已结束'},
      );
      expect(r.res.ok, isFalse);
      expect(r.res.message, contains('本次机会可能已用掉'));
    });

    test('获得物只认 reward / end 的 give，不认 begin 的 drop', () async {
      final r = await runTask(
        begin: <String, Object?>{
          'code': 200,
          'cnt': 1,
          // `drop` 只是「这一局会掉什么」，不是到手的东西（STYLE §9）。
          'drop': <Object?>[
            <String, Object?>{'type': 'item', 'subType': '109999999', 'count': 9},
          ],
        },
        reward: (body) => <String, Object?>{
          'code': 200,
          'give': <Object?>[
            <String, Object?>{
              'type': 'item',
              'subType': '101026006',
              'count': 3,
            },
          ],
        },
        end: <String, Object?>{
          'code': 200,
          'give': <Object?>[
            <String, Object?>{'type': 'coin', 'subType': 'spirit', 'count': 500},
          ],
        },
      );
      expect(r.res.ok, isTrue, reason: r.res.message);
      expect(r.res.message, contains('101026006×3'));
      expect(r.res.message, contains('灵魂+500'));
      expect(r.res.message, isNot(contains('109999999')));
      expect(r.calls.last.$1, skyTreeEndRoute, reason: '领完才结算');
    });
  });

  group('六面（SkyTreeRule）', () {
    final info = DailyTaskInfo.fromTaskInfo(
      const SkyTreeTask().info,
      rules: const <String>['functionUnlock', 'skyTree'],
    );

    test('战力不足 → 不可执行 ·「战力不足（需 50w）」', () {
      final rule = SkyTreeRule();
      expect(rule.check(dailyCtx(power: 400000), info), '战力不足（需 50w）');
    });

    test('前置关 700301 未通关 → 「需先通关天树王·金翅大鹏雕」', () {
      final rule = SkyTreeRule();
      expect(
        rule.check(dailyCtx(passedLevels: const <int, int>{}), info),
        '需先通关天树王·金翅大鹏雕',
      );
      expect(
        rule.check(dailyCtx(passedLevels: const <int, int>{700301: 0}), info),
        '需先通关天树王·金翅大鹏雕',
      );
    });

    test('战力够 + 前置已通关 + 没有翼链快照 → 可执行、不编剩余次数', () {
      final rule = SkyTreeRule();
      final c = dailyCtx();
      expect(rule.check(c, info), isNull);
      // 快照拉不到（进档补拉失败 / 旧档）→ 不猜：不判完成、不给数字。
      expect(rule.isCompleted(c, info), isFalse);
      expect(rule.inlineDetail(c, info), isNull);
    });

    test('快照 cnt=2 → 可执行 ·「剩 2 次」', () {
      final rule = SkyTreeRule();
      final c = dailyCtx(panel: wingPanel(2));
      expect(rule.isCompleted(c, info), isFalse);
      expect(rule.check(c, info), isNull);
      expect(rule.inlineDetail(c, info), '剩 2 次');
    });

    test('快照 cnt=0 → 已完成 ·「本周次数已用尽」（用户报的 bug 回归）', () {
      final rule = SkyTreeRule();
      final c = dailyCtx(panel: wingPanel(0));
      expect(rule.isCompleted(c, info), isTrue,
          reason: '用尽后不能再显示「可执行」');
      expect(rule.inlineDetail(c, info), '本周次数已用尽');
    });

    test('快照 cnt 越界（5）→ 不猜：不判完成、不给数字', () {
      final rule = SkyTreeRule();
      final c = dailyCtx(panel: wingPanel(5));
      expect(rule.isCompleted(c, info), isFalse);
      expect(rule.inlineDetail(c, info), isNull);
    });

    test('数据不足（没进档 / 没配置表）→ 不拦', () {
      final rule = SkyTreeRule();
      expect(
        rule.check(dailyCtx(passedLevels: null, table: (t) => null), info),
        isNull,
      );
    });
  });
}
