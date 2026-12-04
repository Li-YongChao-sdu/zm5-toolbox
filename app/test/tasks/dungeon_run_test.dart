import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/core/logger.dart';
import 'package:zm5/core/util.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/domain/dungeon_bag.dart';
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/tasks/dungeon_defaults.dart';
import 'package:zm5/tasks/dungeon_modes.dart';
import 'package:zm5/tasks/dungeon_run.dart';
import 'package:zm5/tasks/dungeon_run_sim.dart';
import 'package:zm5/tasks/service/rate_limit.dart';
import 'package:zm5/tasks/task.dart';

void main() {
  // 扫荡节奏器是**进程级**状态：每个用例从「本进程还没扫荡过、真时钟」开始，
  // 否则上一个用例留下的时刻会让这一条多等 3 秒（随机红）。
  setUp(sweepPacer.resetForTest);

  Object? tables(String t) => switch (t) {
        'Dungeon' => <String, Object?>{
            '1': <String, Object?>{
              'id': 1,
              'name': '碧玉阁',
              'isShowList': 0,
              'difficult': 0,
              'needLevel': 1,
              'prevId': '-1',
              'nextId': 2,
              'closeType': 2,
            },
            '2': <String, Object?>{
              'id': 2,
              'name': '邀月廊',
              'isShowList': 0,
              'difficult': 0,
              'needLevel': 1,
              'prevId': '1',
              'nextId': 3,
              'closeType': 2,
            },
            '3': <String, Object?>{
              'id': 3,
              'name': '昆仑宫',
              'isShowList': 0,
              'difficult': 0,
              'needLevel': 1,
              'prevId': '-1',
              'nextId': 4,
              'closeType': 2,
            },
            '30060': <String, Object?>{
              'id': 30060,
              'name': '天墉城',
              'isShowList': 1,
              'difficult': 1,
              'needLevel': 20,
              'prevId': '-1',
              'sceneId': 5,
              'closeType': 1,
              'dailyCountMax': 2,
              // 真服该关 `canTakeItem=1` → 有道具栏（`dungeonItemBarUsable` 的头一道闸）。
              'canTakeItem': 1,
            },
            '30720': <String, Object?>{
              'id': 30720,
              'name': '琼芝星树',
              'isShowList': 1,
              'difficult': 1,
              'needLevel': 1,
              'prevId': '30060',
              'sceneId': 5,
            },
            '99999': <String, Object?>{'id': 99999, 'name': '隐藏', 'isShowList': 0},
            // 隐藏关跑前闸样本：入口关只掉材料，隐藏支线每轮掉 1 件装备。
            '777': <String, Object?>{
              'id': 777,
              'name': '隐藏入口',
              'isShowList': 0,
              'closeType': 0,
              'needLevel': 1,
              'dropId': '9001',
            },
            '778': <String, Object?>{
              'id': 778,
              'name': '隐藏-BOSS',
              'isShowList': 0,
              'closeType': 2,
              'needLevel': 1,
              'dropId': '9002',
            },
            // 算星解耦用的样本：`DungeonGrade.star_time=60`（< 120 秒的等待时长），
            // 用来证明「等待时长不参与算星」（否则 clearSec=120 会掉时间星）。
            '55555': <String, Object?>{
              'id': 55555,
              'name': '解耦样本',
              'isShowList': 0,
              'difficult': 0,
              'needLevel': 1,
              'prevId': '-1',
              'closeType': 2,
            },
            '101': <String, Object?>{
              'id': 101,
              'name': '碧玉阁-隐藏',
              'isShowList': 0,
              'isShow': 0,
              'difficult': 0,
              'fromId': 1,
              'prevId': '-1',
              'closeType': 0,
            },
            '40010': <String, Object?>{
              'id': 40010,
              'name': '噩梦昆仑',
              'isShowList': 1,
              'needLevel': 1,
              'prevId': '-1',
              'sceneId': 5,
              'closeType': 1,
              'difficult': 2,
            },
            // ---- 新玩法档（`DungeonHelper` 分组）的两关样例 ----
            // 神兽森林（type 25）：`mapURL` 以 beast_ 开头 → 进本后补发 getSelectMonster
            '300101': <String, Object?>{
              'id': 300101,
              'name': '火舌峡谷',
              'isShowList': 0,
              'difficult': 3,
              'needLevel': 1,
              'prevId': '-1',
              'closeType': 3,
              'dailyCountMax': 4,
              'mapURL': 'beast_01',
            },
            // 万象古树（type 27）：difficult==41 → 掉落走**共享宝箱**（不是 syncDropInfo）
            '300113': <String, Object?>{
              'id': 300113,
              'name': '丹熏山',
              'isShowList': 0,
              'difficult': 41,
              'needLevel': 130,
              'prevId': '-1',
              'closeType': 3,
              'dailyCountMax': 268435455,
              'treasureShareId': 1400600,
              'mapURL': 'wangxiang_1_V469',
            },
          },
        // 新玩法档的分组表：`shareDailyDungeonId` 是**一串**共享每日次数的关卡。
        'DungeonHelper' => <String, Object?>{
            '300101': <String, Object?>{
              'id': 300101,
              'type': 25,
              'order': 1,
              'name': '火舌峡谷',
              'shareDailyDungeonId': '300101;300102;300112',
            },
            '300113': <String, Object?>{
              'id': 300113,
              'type': 27,
              'order': 11,
              'name': '丹熏山',
              'shareDailyDungeonId': '-1',
            },
          },
        // 主线地图流程表（生成物）：本关 → 必经 / 额外分支（相对本关，不含本关 id）
        'DungeonRoute' => <String, Object?>{
            'levels': <String, Object?>{
              '1': <String, Object?>{'extra': <Object?>[101]},
              '2': <String, Object?>{'main': <Object?>[102]},
              '3': <String, Object?>{
                'main': <Object?>[103, 104],
                'extra': <Object?>[105],
              },
              // 九宫塔二层（真表同款）：入口 → **随机抽 2 间房** → 结算关
              '100021': <String, Object?>{
                'rooms': <String, Object?>{
                  'pool': <Object?>[100022, 100023, 100024, 100025],
                  'count': 2,
                },
                'main': <Object?>[100029],
              },
              // 隐藏关跑前闸样本：勾选后走 778（每轮 1 件装备）。
              '777': <String, Object?>{'extra': <Object?>[778]},
            },
            // 关卡身份（同一份生成物）：3 → 103 → 104 是「纯小怪、纯小怪、纯 boss」，
            // 所以这一轮的链两边都有 → bossPct 走**跨关**划分。
            'mobOnly': <String, Object?>{'3': true, '103': true},
            'bossOnly': <String, Object?>{'104': true},
            'bossMonsters': <Object?>[900],
          },
        // 掉落组（跑前闸用）：入口关 1 格材料，隐藏支线每轮 1 件装备。
        'Drop' => <String, Object?>{
            '9001': <String, Object?>{'id': 9001, 'itemId': '101005002', 'itemMaxNum': 1},
            '9002': <String, Object?>{'id': 9002, 'equMaxNum': 1},
          },
        'Prop' => <String, Object?>{
            '101005002': <String, Object?>{'id': '101005002', 'isConsume': 0},
          },
        'Scene' => <String, Object?>{
            '5': <String, Object?>{'id': 5, 'name': '天宫'},
          },
        // 扫荡配置表（键 = 字符串关卡 id）：只有列在这里的关才能扫荡。
        'Sweep' => <String, Object?>{
            '30060': <String, Object?>{'id': 30060},
          },
        'DungeonGrade' => <String, Object?>{
            '30060': <String, Object?>{
              'id': 30060,
              'star_complete': 1,
              'star_time': 180,
              'star_hpPercent': 0.8,
              'star_hitCombo': 268435455,
            },
            '40010': <String, Object?>{
              'id': 40010,
              'treasureShareId': 1400200,
              'star_complete': 1,
              'star_time': 180,
              'star_hpPercent': 0.8,
              'star_hitCombo': 268435455,
            },
            // `star_time=60`：等待时长一旦 ≥ 60 就没时间星 —— 解耦样本靠它证伪。
            '55555': <String, Object?>{
              'id': 55555,
              'star_complete': 1,
              'star_time': 60,
              'star_hpPercent': 0.8,
              'star_hitCombo': 268435455,
            },
          },
        _ => null,
      };

  DailyContext ctx({
    int roleLevel = 10,
    Map<int, int> passed = const {},
    Map<int, int>? daily,
    Map<int, int>? treasure,
    int? Function(String)? bagCount,
    String? Function(String)? itemName,
    bool noTables = false,
    Map<String, Object?> stepParams = const <String, Object?>{},
  }) =>
      DailyContext(
        slot: SlotInfo(index: 0, roleLevel: roleLevel),
        serverTime: DateTime(2026, 10, 12),
        catalog: FunctionOpenCatalog(),
        questMap: const {},
        passedLevels: passed,
        dungeonDaily: daily,
        dungeonTreasure: treasure,
        monthCardData: null,
        liveness: 0,
        tables: noTables ? null : tables,
        bagCount: bagCount,
        itemName: itemName,
        stepParams: stepParams,
      );

  group('关卡选择器', () {
    test('三档都收（普通主线 + 精英/噩梦列表）；按档分组；等级/前置置灰', () {
      final p = dungeonStageParam(ctx(roleLevel: 10));
      expect(p.options, <String>[
        '碧玉阁',
        '邀月廊',
        '昆仑宫',
        '天墉城',
        '琼芝星树',
        '噩梦昆仑',
        // 新玩法档（`DungeonHelper` 分组）接在三档之后
        '火舌峡谷',
        '丹熏山',
      ]);
      expect(p.optionValues, <Object?>[1, 2, 3, 30060, 30720, 40010, 300101, 300113]);
      expect(p.optionGroups, <String>[
        '普通', '普通', '普通', '精英', '精英', '噩梦',
        '神兽森林', '万象古树',
      ]);
      expect(p.optionDisabled![0], ''); // 普通1：等级够、无前置
      expect(p.optionDisabled![1], '需先通关「碧玉阁」'); // 普通2：前置未通关（列出关卡名）
      expect(p.optionDisabled![2], ''); // 普通3：等级够、无前置
      expect(p.optionDisabled![3], '需要 20 级'); // 精英30060：等级不足
      expect(p.optionDisabled![4], '需先通关「精英天墉城」'); // 精英30720：前置是精英档的30060
      expect(p.optionDisabled![5], ''); // 噩梦：等级够、无前置
      expect(p.optionDisabled![6], ''); // 神兽森林：等级够、无前置、共享次数还有
      expect(p.optionDisabled![7], '需要 130 级'); // 万象古树：等级不足
    });

    test('新玩法档按**共享**每日次数置灰（不是逐关 dailyCountMax）', () {
      // 逐关看：300101 自己只刷了 1 次（上限 4）；但共享名单 300102/300112 也一起刷了 3 次
      // → 共享 4/4 → 置灰。同一组的任何一关都该是这个结论。
      final p = dungeonStageParam(ctx(
        roleLevel: 200,
        daily: {300101: 1, 300102: 2, 300112: 1},
      ));
      expect(p.optionDisabled![6], contains('今日次数已满'));
      expect(p.optionDisabled![7], '', reason: '万象古树不共享每日次数');

      final p2 = dungeonStageParam(ctx(
        roleLevel: 200,
        daily: {300101: 1, 300102: 2},
      ));
      expect(p2.optionDisabled![6], '', reason: '共享 3/4，还能刷');
    });

    test('万象古树：共享宝箱用完 → 置灰（difficult==41 那一族）', () {
      final empty = dungeonStageParam(ctx(roleLevel: 200, treasure: {1400600: 0}));
      expect(empty.optionDisabled![7], contains('今日宝箱已用完'));
      final some = dungeonStageParam(ctx(roleLevel: 200, treasure: {1400600: 1}));
      expect(some.optionDisabled![7], '');
    });

    test('等级够 + 前置已通 → 可选（空原因）', () {
      final p = dungeonStageParam(
          ctx(roleLevel: 200, passed: {1: 1, 30060: 1}));
      expect(p.optionDisabled, <String>['', '', '', '', '', '', '', '']);
    });

    test('今日次数已满（dailyCount ≥ dailyCountMax）→ 置灰', () {
      final p = dungeonStageParam(ctx(
          roleLevel: 30,
          passed: {1: 1, 30060: 1},
          daily: {30060: 2}));
      expect(p.optionDisabled![3], contains('今日次数已满'));
    });

    test('噩梦按共享宝箱池置灰（1400200 空 → 灰；有 → 不灰）', () {
      final empty = dungeonStageParam(ctx(
          roleLevel: 30, passed: {1: 1, 30060: 1}, treasure: {1400200: 0}));
      expect(empty.optionDisabled![5], contains('今日宝箱已用完'));

      final some = dungeonStageParam(ctx(
          roleLevel: 30, passed: {1: 1, 30060: 1}, treasure: {1400200: 2}));
      expect(some.optionDisabled![5], '');
    });
  });

  test('run：create→领掉落→(到点 useItem)→finish→getCard；背包不足则跳过用药', () async {
    final calls = <(String, Object?)>[];
    final task = DungeonRunTask();
    final c = TaskContext(
      onRequest: (route, body) async {
        calls.add((route, body));
        if (route.endsWith('createSinglePlayerCopy')) {
          return <String, Object?>{
            'code': 200,
            'rnd': 1,
            'drops': <Object?>[
              {'type': 'coin', 'subType': 'spirit', 'count': 5},
              {'type': 'item', 'subType': '101005001', 'count': 1},
            ],
          };
        }
        if (route.endsWith('getCard')) {
          return <String, Object?>{
            'code': 200,
            'items': <Object?>['101005002', '101005003'],
          };
        }
        return <String, Object?>{'code': 200};
      },
      // 等待接缝：不真等（默认时长按该关 star_time 反推出来，量级是分钟）。
      sleep: (d) async {},
      log: Logger()..minLevel = LogLevel.error,
      params: <String, Object?>{
        'mid': 30060,
        'times': 1,
        'intervalSec': 0,
        'consumptions': <Object?>[
          <String, Object?>{
            'itemId': '101009001',
            'target': '1',
            'count': 2,
            'atPct': 50,
            'atJitterPct': 0,
            'countJitterPct': 0,
          },
        ],
      },
      bagCount: (_) => 5,
      tables: tables,
    );
    final res = await task.run(c);
    expect(res.ok, isTrue, reason: res.message);
    final routes = calls.map((e) => e.$1).toList();
    expect(routes, contains('scene.copyHandler.createSinglePlayerCopy'));
    expect(routes, contains('scene.itemHandler.useItem'));
    expect(routes, contains('scene.copyHandler.finishSingleCopy'));
    // closeType==1 → 通关后补 getCard 拿牌面，再 turnCard 翻第一张（免费）
    expect(routes, contains('scene.copyHandler.getCard'));
    expect(routes, contains('scene.copyHandler.turnCard'));
    expect(routes.indexOf('scene.copyHandler.turnCard'),
        greaterThan(routes.indexOf('scene.copyHandler.getCard')));
    // 普通/精英：每件掉落一次 syncDropInfo（在 finish 之前）
    final syncs = calls.where((e) => e.$1.endsWith('syncDropInfo')).toList();
    expect(syncs, hasLength(2));
    for (final s in syncs) {
      expect((s.$2! as Map).keys.toSet(), {'index', 'key'});
    }
    final iSync = routes.indexOf('scene.copyHandler.syncDropInfo');
    expect(iSync, lessThan(routes.indexOf('scene.copyHandler.finishSingleCopy')));
    // 正常副本不发 canEnterCopy（官方只有部分活动发）
    expect(routes, isNot(contains('scene.copyHandler.canEnterCopy')));
    final use = calls.firstWhere((e) => e.$1.endsWith('useItem'));
    expect(use.$2, <String, Object?>{'index': 0, 'count': 2, 'id': '101009001'});
    // 星级本地逐位算：30060 的 star_time=180、血量阈值 0.8，
    // 默认用时 144（≤180）+ 默认残血 90%（≥80%）→ 完成/时间/血量三颗。
    final fin = calls.firstWhere((e) => e.$1.endsWith('finishSingleCopy')).$2! as Map;
    expect(fin['star'], 3);
    expect(fin['starInfo'], 7);
  }, timeout: const Timeout(Duration(seconds: 15)));

  // **翻牌被背包卡住 → 交给用户清包**（2026-10-31 用户要求：提示去背包卖材料，
  // 复用「暂停/继续」那套）。三个断言点：
  // ① 本轮算完成（不报 ❌）；② 挂起一次且 detail 明说去「背包」卖材料；
  // ③ 点了「继续」就接着跑剩下的轮，而不是直接收手。
  test('run：翻牌被拒 → 挂起提示去背包卖材料，继续后接着跑剩余轮次', () async {
    final task = DungeonRunTask();
    final details = <String>[];
    var turnCards = 0;
    // 跑前材料背包还有空（否则会被跑前闸直接跳过）；翻牌那一刻变成 0 格。
    var materialFree = 99;
    final c = TaskContext(
      onRequest: (route, body) async {
        if (route.endsWith('createSinglePlayerCopy')) {
          return <String, Object?>{'code': 200, 'rnd': 1, 'drops': <Object?>[]};
        }
        if (route.endsWith('getCard')) {
          return <String, Object?>{
            'code': 200,
            'items': <Object?>['101005002'],
          };
        }
        if (route.endsWith('turnCard')) {
          turnCards++;
          if (turnCards == 1) {
            materialFree = 0;
            return <String, Object?>{
              'code': 500,
              'error': '请预留1个材料背包格子',
            };
          }
        }
        return <String, Object?>{'code': 200};
      },
      sleep: (d) async {},
      log: Logger()..minLevel = LogLevel.error,
      params: <String, Object?>{
        'mid': 30060,
        'times': 2,
        'intervalSec': 0,
      },
      bagFree: () => BagCells(material: materialFree, consume: 9, equip: 9),
      onBagFull: (title, detail) async {
        details.add('$title｜$detail');
        return true;
      },
      tables: tables,
    );
    final res = await task.run(c);
    expect(res.ok, isTrue, reason: res.message);
    expect(details, hasLength(1), reason: '只在翻牌被拒那次挂起');
    expect(details.single, contains('材料背包剩 0 格'));
    expect(details.single, contains('「背包」'));
    expect(details.single, contains('卖'));
    expect(details.single, contains('剩 1 轮'));
    expect(turnCards, 2, reason: '继续后第二轮照常翻牌');
    expect(res.message, contains('2/2'));
  }, timeout: const Timeout(Duration(seconds: 15)));

  test('run：翻牌被拒后用户点「放弃」→ 如实报剩余轮次未跑', () async {
    final task = DungeonRunTask();
    var turnCards = 0;
    var paused = 0;
    var materialFree = 99;
    final c = TaskContext(
      onRequest: (route, body) async {
        if (route.endsWith('createSinglePlayerCopy')) {
          return <String, Object?>{'code': 200, 'rnd': 1, 'drops': <Object?>[]};
        }
        if (route.endsWith('getCard')) {
          return <String, Object?>{
            'code': 200,
            'items': <Object?>['101005002'],
          };
        }
        if (route.endsWith('turnCard')) {
          turnCards++;
          materialFree = 0;
          return <String, Object?>{
            'code': 500,
            'error': '请预留1个材料背包格子',
          };
        }
        return <String, Object?>{'code': 200};
      },
      sleep: (d) async {},
      log: Logger()..minLevel = LogLevel.error,
      params: <String, Object?>{
        'mid': 30060,
        'times': 2,
        'intervalSec': 0,
      },
      bagFree: () => BagCells(material: materialFree, consume: 9, equip: 9),
      onBagFull: (title, detail) async {
        paused++;
        return false; // 用户点了「放弃本次」
      },
      tables: tables,
    );
    final res = await task.run(c);
    expect(paused, 1);
    expect(turnCards, 1, reason: '放弃后不再开下一轮');
    expect(res.ok, isTrue, reason: res.message);
    expect(res.message, contains('1/2'));
    expect(res.message, contains('剩 1 轮未跑'));
  }, timeout: const Timeout(Duration(seconds: 15)));

  test('run：战绩上报 —— 3 项配置照报、sceneBuffScore 恒 0、killMonsterCnt 实算', () async {
    final task = DungeonRunTask();
    Future<Map> finishBody(Map<String, Object?> extra) async {
      final calls = <(String, Object?)>[];
      await task.run(TaskContext(
        onRequest: (route, body) async {
          calls.add((route, body));
          return <String, Object?>{'code': 200, 'rnd': 1};
        },
        sleep: (d) async {},
        log: Logger()..minLevel = LogLevel.error,
        params: <String, Object?>{
          'mid': 30060,
          'times': 1,
          'intervalSec': 0,
          ...extra,
        },
        tables: tables,
      ));
      return calls.firstWhere((e) => e.$1.endsWith('finishSingleCopy')).$2! as Map;
    }

    // `sceneBuffScore` **恒 0**（刷图能选的关都不消费它）；`killMonsterCnt` 实算
    // （`rnd` 回包没有 `drops` → 0）；其余 3 项 = 基准 ± 抖动（每轮现抽）。
    final def = await finishBody(const <String, Object?>{});
    expect(def['sceneBuffScore'], 0, reason: 'sceneBuffScore 恒 0（不给配置项）');
    expect(def['killMonsterCnt'], 0, reason: '回包无 drops → 实算 0');
    for (final k in <String>[
      'maxCombo',
      'useMagicWeaponCnt',
      'useBossCardCnt',
    ]) {
      expect(def[k], isA<int>(), reason: '$k 是个数');
    }
    // 抖动设 0 → 发的就是基准值（确定）。
    final set = await finishBody(const <String, Object?>{
      'maxCombo': 9,
      'maxComboJitter': 0,
      'useMagicWeaponCnt': 1,
      'useMagicWeaponCntJitter': 0,
      'useBossCardCnt': 2,
      'useBossCardCntJitter': 0,
    });
    expect(set['sceneBuffScore'], 0);
    expect(set['maxCombo'], 9);
    expect(set['useMagicWeaponCnt'], 1);
    expect(set['useBossCardCnt'], 2);
  }, timeout: const Timeout(Duration(seconds: 15)));

  test('缺键回退：法宝按文档默认档（30060 → 2±1；300101 → 1±0），妖王卡沿用旧档',
      () async {
    Future<Map> finishOf(int mid) async {
      final calls = <(String, Object?)>[];
      final res = await DungeonRunTask().run(TaskContext(
        onRequest: (route, body) async {
          calls.add((route, body));
          return <String, Object?>{'code': 200, 'rnd': 1};
        },
        sleep: (d) async {},
        log: Logger()..minLevel = LogLevel.error,
        params: <String, Object?>{'mid': mid, 'times': 1, 'intervalSec': 0},
        tables: tables,
      ));
      expect(res.ok, isTrue, reason: res.message);
      return calls.firstWhere((e) => e.$1.endsWith('finishSingleCopy')).$2! as Map;
    }

    for (var i = 0; i < 3; i++) {
      final a = await finishOf(30060);
      // 文档默认档：144 秒落在 ≥100 秒档 → 2±1。
      expect(a['useMagicWeaponCnt'], inInclusiveRange(1, 3),
          reason: '30060 默认 144 秒 → 2±1');
      expect(a['useBossCardCnt'], inInclusiveRange(0, 2),
          reason: '30060 默认 144 秒 → 妖王卡沿用 1±1');
    }
    final b = await finishOf(300101);
    expect(b['useMagicWeaponCnt'], 1,
        reason: '30 秒档 → 文档默认 1±0');
    expect(b['useBossCardCnt'], inInclusiveRange(0, 1),
        reason: '30 秒档 0±1');
  }, timeout: const Timeout(Duration(seconds: 15)));

  test('killMonsterCnt：从进本回包 `drops` 实算（按 monsterId 数 distinct index、排除 boss）',
      () async {
    final calls = <(String, Object?)>[];
    await DungeonRunTask().run(TaskContext(
      onRequest: (route, body) async {
        calls.add((route, body));
        if (route.endsWith('createSinglePlayerCopy')) {
          return <String, Object?>{
            'code': 200,
            'rnd': 1,
            'drops': <Object?>[
              // 小怪 9001：index 0（两条同 index 只算一只）/1/2 → 3 只
              {'type': 'coin', 'subType': 'spirit', 'count': 1, 'monsterId': 9001, 'index': 0},
              {'type': 'coin', 'subType': 'spirit', 'count': 1, 'monsterId': 9001, 'index': 0},
              {'type': 'coin', 'subType': 'spirit', 'count': 1, 'monsterId': 9001, 'index': 1},
              {'type': 'coin', 'subType': 'spirit', 'count': 1, 'monsterId': 9001, 'index': 2},
              // 小怪 9002：index 0/1 → 2 只
              {'type': 'coin', 'subType': 'spirit', 'count': 1, 'monsterId': 9002, 'index': 0},
              {'type': 'coin', 'subType': 'spirit', 'count': 1, 'monsterId': 9002, 'index': 1},
              // boss 900 在 `DungeonRoute.bossMonsters` 里 → 一只都不算
              {'type': 'coin', 'subType': 'spirit', 'count': 1, 'monsterId': 900, 'index': 0},
              {'type': 'coin', 'subType': 'spirit', 'count': 1, 'monsterId': 900, 'index': 1},
              // 认不出是哪只怪（没有 monsterId）→ 不算
              {'type': 'coin', 'subType': 'spirit', 'count': 1, 'index': 0},
            ],
          };
        }
        return <String, Object?>{'code': 200};
      },
      sleep: (d) async {},
      log: Logger()..minLevel = LogLevel.error,
      params: <String, Object?>{
        'mid': 30060,
        'times': 1,
        'intervalSec': 0,
        'consumptions': <Object?>[],
      },
      tables: tables,
    ));
    final fin =
        calls.firstWhere((e) => e.$1.endsWith('finishSingleCopy')).$2! as Map;
    expect(fin['killMonsterCnt'], 5,
        reason: '9001 三只 + 9002 两只 = 5；boss（900）与无 id 的不算');
  }, timeout: const Timeout(Duration(seconds: 15)));

  test('killMonsterCnt：一串关卡时**逐关累加**，只由最后一关结算时上报', () async {
    final calls = <(String, Object?)>[];
    await DungeonRunTask().run(TaskContext(
      onRequest: (route, body) async {
        calls.add((route, body));
        if (route.endsWith('createSinglePlayerCopy')) {
          final m = asInt((body as Map)['mid']);
          // 3 → 2 只、103 → 1 只、104 → 4 只（104 是纯 boss 关，全不算）
          final drops = switch (m) {
            3 => <Object?>[
                {'type': 'coin', 'subType': 'spirit', 'count': 1, 'monsterId': 9001, 'index': 0},
                {'type': 'coin', 'subType': 'spirit', 'count': 1, 'monsterId': 9001, 'index': 1},
              ],
            103 => <Object?>[
                {'type': 'coin', 'subType': 'spirit', 'count': 1, 'monsterId': 9002, 'index': 0},
              ],
            _ => <Object?>[
                for (var i = 0; i < 4; i++)
                  {'type': 'coin', 'subType': 'spirit', 'count': 1, 'monsterId': 900, 'index': i},
              ],
          };
          return <String, Object?>{'code': 200, 'rnd': 1, 'drops': drops};
        }
        return <String, Object?>{'code': 200};
      },
      sleep: (d) async {},
      log: Logger()..minLevel = LogLevel.error,
      params: <String, Object?>{
        'mid': 3, // 链 = 3 → 103 → 104
        'times': 1,
        'intervalSec': 0,
        'clearSec': 3,
        'jitterSec': 0,
        'consumptions': <Object?>[],
      },
      tables: tables,
    ));
    final fin =
        calls.firstWhere((e) => e.$1.endsWith('finishSingleCopy')).$2! as Map;
    expect(fin['killMonsterCnt'], 3,
        reason: '2(关 3) + 1(关 103) + 0(关 104 是 boss) = 3，只由末关结算的上报');
    // 中间关不结算 → 中途没有 finish
    expect(calls.where((e) => e.$1.endsWith('finishSingleCopy')).length, 1);
  }, timeout: const Timeout(Duration(seconds: 15)));

  test('dungeonRunParams：3 项战绩（基准 + 抖动）在，sceneBuffScore / killMonsterCnt 不在', () {
    final ps = dungeonRunParams(ctx());
    // 没选关（mid=0）→ 兜底档 clearSec=60 秒 → 连击分档 ≥60 秒 = 200±50。
    const expectDef = <String, int>{
      'maxCombo': 200,
      'maxComboJitter': 50,
      'useMagicWeaponCnt': 1,
      'useMagicWeaponCntJitter': 1,
      'useBossCardCnt': 1,
      'useBossCardCntJitter': 1,
    };
    for (final e in expectDef.entries) {
      final p = ps.firstWhere((x) => x.key == e.key);
      expect(p.kind, TaskParamKind.int);
      expect(p.def, e.value, reason: '${e.key} 的默认值');
      expect(p.hint, isNotEmpty);
    }
    expect(ps.any((x) => x.key == 'sceneBuffScore'), isFalse,
        reason: '刷图不消费 sceneBuffScore → 不是配置项');
    expect(ps.any((x) => x.key == 'killMonsterCnt'), isFalse,
        reason: 'killMonsterCnt 从回包实算 → 不是配置项');
  });

  test('背包满中止：syncDropInfo 回 201 → 刷图提前收手，不再跑满轮数', () async {
    final task = DungeonRunTask();
    var creates = 0;
    final c = TaskContext(
      onRequest: (route, body) async {
        if (route.endsWith('createSinglePlayerCopy')) {
          creates++;
          return <String, Object?>{
            'code': 200,
            'rnd': 1,
            'drops': <Object?>[
              {'type': 'item', 'subType': '101005001', 'count': 1},
            ],
          };
        }
        if (route.endsWith('syncDropInfo')) {
          return <String, Object?>{'code': 201, 'error': '背包已满'};
        }
        return <String, Object?>{'code': 200};
      },
      sleep: (d) async {},
      log: Logger()..minLevel = LogLevel.error,
      params: <String, Object?>{
        'mid': 30060,
        'times': 3,
        'intervalSec': 0,
      },
      bagCount: (_) => 5,
      tables: tables,
    );
    final res = await task.run(c);
    // 第 1 轮就被背包满中止：不能声称跑完，结果要说清「背包满中止」。
    //
    // **不再判 fail**（2026-10-31 改口）：这一轮 `create` + `finish` 都已经发出去了
    // （结算走「协议义务包」通道，不因中止被拦），次数真用了、本关真结算了 ——
    // 只是掉落那一件被 201 拒掉。这种情况算「跑完了但中途因背包满停下」，
    // 不是「刷图失败」（旧断言 `fail` + `0/3 轮` 是结算还会被拦时的口径，已过期）。
    expect(res.ok, isTrue, reason: '这一轮已结算，只是掉落被拒：${res.message}');
    expect(res.message, contains('背包满中止'));
    // 今日剩余 2 次（`30060` 的 dailyCountMax=2）→ 最多 2 轮，第 1 轮就停。
    expect(res.message, contains('1/2 轮'), reason: '只跑 1 轮，不跑满');
    expect(creates, 1, reason: '中止后不再开下一轮（只进过 1 次本）');
  }, timeout: const Timeout(Duration(seconds: 15)));

  test('run（噩梦）：走共享宝箱 getDungeonTreasureDrop/Reward；无奖励则不发 getCard', () async {
    final calls = <(String, Object?)>[];
    final c = TaskContext(
      onRequest: (route, body) async {
        calls.add((route, body));
        if (route.endsWith('createSinglePlayerCopy')) {
          return <String, Object?>{'code': 200, 'rnd': 7};
        }
        if (route.endsWith('getDungeonTreasureDrop')) {
          return <String, Object?>{'code': 200, 'drop': <Object?>[]};
        }
        return <String, Object?>{'code': 200};
      },
      sleep: (d) async {},
      log: Logger()..minLevel = LogLevel.error,
      params: <String, Object?>{
        'mid': 40010,
        'times': 1,
        'intervalSec': 0,
        'consumptions': <Object?>[],
      },
      tables: tables,
    );
    final res = await DungeonRunTask().run(c);
    expect(res.ok, isTrue, reason: res.message);
    final routes = calls.map((e) => e.$1).toList();
    expect(routes, contains('scene.copyHandler.getDungeonTreasureDrop'));
    expect(routes, isNot(contains('scene.copyHandler.syncDropInfo')));
    expect(routes, isNot(contains('scene.copyHandler.getCard')));
    expect(routes, isNot(contains('scene.copyHandler.turnCard')));
  }, timeout: const Timeout(Duration(seconds: 15)));

  test('run（万象古树 300113）：difficult==41 → 掉落走**共享宝箱**（不发 syncDropInfo）', () async {
    final calls = <(String, Object?)>[];
    final c = TaskContext(
      onRequest: (route, body) async {
        calls.add((route, body));
        if (route.endsWith('createSinglePlayerCopy')) {
          return <String, Object?>{'code': 200, 'rnd': 21};
        }
        if (route.endsWith('getDungeonTreasureDrop')) {
          return <String, Object?>{
            'code': 200,
            'drop': <Object?>[
              {'type': 'item', 'subType': '101005001', 'count': 1, 'dropIndex': 0},
              {'type': 'item', 'subType': '101005001', 'count': 2, 'dropIndex': 1},
            ],
          };
        }
        return <String, Object?>{'code': 200};
      },
      sleep: (d) async {},
      log: Logger()..minLevel = LogLevel.error,
      params: <String, Object?>{
        'mid': 300113,
        'times': 1,
        'intervalSec': 0,
        'consumptions': <Object?>[],
      },
      tables: tables,
    );
    final res = await DungeonRunTask().run(c);
    expect(res.ok, isTrue, reason: res.message);
    final routes = calls.map((e) => e.$1).toList();
    expect(routes, contains('scene.copyHandler.getDungeonTreasureDrop'));
    expect(routes.where((r) => r.endsWith('getDungeonTreasureReward')).length, 2);
    final rewards = calls.where((e) => e.$1.endsWith('getDungeonTreasureReward'));
    expect(rewards.map((e) => e.$2).toList(),
        <Object?>[<String, Object?>{'i': 0}, <String, Object?>{'i': 1}]);
    expect(routes, isNot(contains('scene.copyHandler.syncDropInfo')));
    // closeType==3 → 不翻牌；万象古树**不是**神兽森林 → 不发 getSelectMonster
    expect(routes, isNot(contains('scene.copyHandler.getCard')));
    expect(routes, isNot(contains('scene.copyHandler.turnCard')));
    expect(routes, isNot(contains('scene.copyHandler.getSelectMonster')));
  }, timeout: const Timeout(Duration(seconds: 15)));

  test('run（神兽森林）：beast_ 关在 create 之后补发一次 getSelectMonster', () async {
    final calls = <(String, Object?)>[];
    final c = TaskContext(
      onRequest: (route, body) async {
        calls.add((route, body));
        if (route.endsWith('createSinglePlayerCopy')) {
          return <String, Object?>{
            'code': 200,
            'rnd': 5,
            // 神兽森林的 `drops` 是**整关每只怪各一份**，回包里带 `monsterId`；
            // 只有 `getSelectMonster` 选中的那只的件能领（见 `battle/select_monster.dart`）。
            'drops': <Object?>[
              {
                'type': 'item',
                'subType': '101005001',
                'count': 1,
                'index': 0,
                'monsterId': 700101,
              },
              {
                'type': 'item',
                'subType': '101005001',
                'count': 1,
                'index': 0,
                'monsterId': 700102,
              },
            ],
          };
        }
        if (route.endsWith('getSelectMonster')) {
          return <String, Object?>{
            'code': 200,
            'selectMonster': <String, Object?>{
              '300101': <String, Object?>{
                '700101': <Object?>[100, 1],
              },
            },
          };
        }
        return <String, Object?>{'code': 200};
      },
      sleep: (d) async {},
      log: Logger()..minLevel = LogLevel.error,
      params: <String, Object?>{
        'mid': 300101,
        'times': 1,
        'intervalSec': 0,
        'consumptions': <Object?>[],
      },
      tables: tables,
    );
    final res = await DungeonRunTask().run(c);
    expect(res.ok, isTrue, reason: res.message);
    final routes = calls.map((e) => e.$1).toList();
    final iCreate = routes.indexOf('scene.copyHandler.createSinglePlayerCopy');
    final iMon = routes.indexOf('scene.copyHandler.getSelectMonster');
    expect(iMon, greaterThan(iCreate), reason: '换怪是在 create 之后');
    final mon = calls.firstWhere((e) => e.$1.endsWith('getSelectMonster'));
    expect(mon.$2, isEmpty, reason: '官方 `RequestVO(route, null, …)` = 空 body');
    expect(routes.where((r) => r.endsWith('getSelectMonster')).length, 1,
        reason: '一次就够（每关只补一次）');
    // 掉落照旧逐件 syncDropInfo（difficult==3）
    expect(routes.where((r) => r.endsWith('syncDropInfo')).length, 1);
    expect(routes, contains('scene.copyHandler.finishSingleCopy'));
  }, timeout: const Timeout(Duration(seconds: 15)));

  test('bossPct 参数文案：boss时间占比，默认 70%、范围 10..90', () {
    final p = dungeonRunParams(ctx()).firstWhere((x) => x.key == 'bossPct');
    expect(p.label, 'boss时间占比');
    expect(p.def, 70, reason: '默认 = boss 占 70%');
    expect(p.min, 10);
    expect(p.max, 90, reason: '只准 10..90，不给极值');
    expect(p.hint, isNot(contains('-1')), reason: '文案里不再出现 -1 / 不切分');
    expect(p.hint, contains('70'));
    expect(p.hint, contains('boss'));
    expect(p.hint, contains('小怪'));
  });

  test('bossShareOf：10..90 → 0.1..0.9；老数据里的负数仍当「不切分」', () {
    expect(bossShareOf(70), closeTo(0.7, 1e-9));
    expect(bossShareOf(10), closeTo(0.1, 1e-9));
    expect(bossShareOf(90), closeTo(0.9, 1e-9));
    // 老方案里存过的 -1 不能炸（只保留兼容，新写入恒在 10..90）。
    expect(bossShareOf(-1), 0.0);
  });

  group('dungeonRunSummary：步骤摘要只含「次数 / 扫荡 / 隐藏关」三类', () {
    test('勾隐藏关 → 三类全出；不勾 → 省略隐藏关', () {
      // 参数里塞一堆别的（关卡/间隔/道具/boss比例），摘要都不该带出来。
      final p = <String, Object?>{
        'mid': 30060,
        'times': 3,
        'intervalSec': 2,
        'bossPct': 70,
        'consumptions': <Object?>[1, 2],
        'hidden': true,
      };
      expect(dungeonRunSummary(p), '3 次 · 刷隐藏关');
      // 隐藏关关 = false → 省略
      expect(dungeonRunSummary({...p, 'hidden': false}), '3 次');
    });

    test('缺省参数 → 次数取默认；不出现关卡名/间隔/道具/boss', () {
      final s = dungeonRunSummary(const <String, Object?>{});
      expect(s, '1 次');
      for (final banned in ['碧玉阁', '天墉城', '间隔', '消耗', 'boss', '%']) {
        expect(s.contains(banned), isFalse, reason: '摘要不该带「$banned」');
      }
    });

    test('钩子挂在刷图项任务的 TaskInfo 上（步骤行才能委托到）', () {
      // 2026-11-03 重构：`dungeon_run` 移除，摘要钩子挪到刷图项任务上。
      final info = buildDailyTask('dungeon_nightmare')!.info;
      expect(info.summarize, isNotNull);
      expect(
        info.summarize!(<String, Object?>{
          'cfg': <String, Object?>{
            'mode': 'custom',
            'levels': <String, Object?>{
              '140010': <String, Object?>{'times': 2},
            },
          },
        }),
        '1 关 · 2 次',
      );
    });
  });

  test('run（普通关）：closeType==2 → 不发 getCard，但照样逐件领掉落', () async {
    final calls = <(String, Object?)>[];
    final c = TaskContext(
      onRequest: (route, body) async {
        calls.add((route, body));
        if (route.endsWith('createSinglePlayerCopy')) {
          return <String, Object?>{
            'code': 200,
            'rnd': 11,
            'drops': <Object?>[
              {'type': 'coin', 'subType': 'spirit', 'count': 3},
              {'type': 'item', 'subType': '101005001', 'count': 1},
            ],
          };
        }
        return <String, Object?>{'code': 200};
      },
      sleep: (d) async {},
      log: Logger()..minLevel = LogLevel.error,
      params: <String, Object?>{
        'mid': 1,
        'times': 1,
        'intervalSec': 0,
        'consumptions': <Object?>[],
      },
      tables: tables,
    );
    final res = await DungeonRunTask().run(c);
    expect(res.ok, isTrue, reason: res.message);
    final routes = calls.map((e) => e.$1).toList();
    expect(routes, contains('scene.copyHandler.createSinglePlayerCopy'));
    expect(routes, contains('scene.copyHandler.finishSingleCopy'));
    expect(
        routes.where((r) => r.endsWith('syncDropInfo')).length, 2);
    expect(routes, isNot(contains('scene.copyHandler.getCard')));
    expect(routes, isNot(contains('scene.copyHandler.turnCard')));
  }, timeout: const Timeout(Duration(seconds: 15)));

  group('刷隐藏关（流程表里的 extra）', () {
    test('勾选框文案=刷隐藏关；只在流程表里有 extra 时显示；精英/噩梦不在表里 → 不显示', () {
      final p = dungeonHiddenParam(ctx());
      expect(p.kind, TaskParamKind.bool);
      expect(p.label, '刷隐藏关');
      expect(p.visibleWhen!({'mid': 1}), isTrue); // 有 extra
      expect(p.visibleWhen!({'mid': 2}), isFalse); // 只有 main
      expect(p.visibleWhen!({'mid': 3}), isTrue); // main + extra
      expect(p.visibleWhen!({'mid': 30060}), isFalse); // 精英：表里没有
      expect(p.visibleWhen!({'mid': 40010}), isFalse); // 噩梦：表里没有
    });

    test('run：勾选 → 每轮只走支线（替换必经），支线自带父关 create', () async {
      final calls = <String>[];
      final c = TaskContext(
        onRequest: (route, body) async {
          final mid = body is Map ? (body['mid'] as num?)?.toInt() : null;
          calls.add(mid == null ? route.split('.').last : '$mid:${route.split('.').last}');
          return <String, Object?>{'code': 200, 'rnd': 1};
        },
        sleep: (d) async {},
        log: Logger()..minLevel = LogLevel.error,
        params: <String, Object?>{
          'mid': 1,
          'times': 2,
          'intervalSec': 0,
          'consumptions': <Object?>[],
          'hidden': true,
        },
        tables: tables,
      );
      final res = await DungeonRunTask().run(c);
      expect(res.ok, isTrue, reason: res.message);
      // main 为空、extra = [101] → 每轮 = create(1) → create(101) → finish（只结算一次）
      expect(calls, <String>[
        '1:createSinglePlayerCopy', '101:createSinglePlayerCopy', 'finishSingleCopy',
        '1:createSinglePlayerCopy', '101:createSinglePlayerCopy', 'finishSingleCopy',
      ]);
      expect(res.message, isNot(contains('隐藏关')));
    });

    test('run：3 层必经链 → 按序进、每关领掉落，只在最后一关结算', () async {
      final calls = <String>[];
      final c = TaskContext(
        onRequest: (route, body) async {
          final mid = body is Map ? (body['mid'] as num?)?.toInt() : null;
          calls.add(mid == null ? route.split('.').last : '$mid:${route.split('.').last}');
          if (route.endsWith('createSinglePlayerCopy')) {
            return <String, Object?>{
              'code': 200,
              'rnd': 3,
              'drops': <Object?>[
                {'type': 'coin', 'subType': 'spirit', 'count': 1},
              ],
            };
          }
          return <String, Object?>{'code': 200};
        },
        sleep: (d) async {},
        log: Logger()..minLevel = LogLevel.error,
        params: <String, Object?>{
          'mid': 3,
          'times': 1,
          'intervalSec': 0,
          'consumptions': <Object?>[],
        },
        tables: tables,
      );
      final res = await DungeonRunTask().run(c);
      expect(res.ok, isTrue, reason: res.message);
      // main = [103, 104] → 进 3 → 进 103 → 进 104，全部领掉落，只在 104 后结算一次
      expect(calls, <String>[
        '3:createSinglePlayerCopy',
        'syncDropInfo',
        '103:createSinglePlayerCopy',
        'syncDropInfo',
        '104:createSinglePlayerCopy',
        'syncDropInfo',
        'finishSingleCopy',
      ]);
      expect(res.message, isNot(contains('隐藏关')));
    });

    test('道具按「使用位置」选链上的第 2 关：整轮只发一次', () async {
      final createdMids = <int>[];
      final calls = <String>[];
      final c = TaskContext(
        onRequest: (route, body) async {
          final mid = body is Map ? (body['mid'] as num?)?.toInt() : null;
          calls.add(mid == null ? route.split('.').last : '$mid:${route.split('.').last}');
          if (route.endsWith('createSinglePlayerCopy') && mid != null) {
            createdMids.add(mid);
            return <String, Object?>{'code': 200, 'rnd': 1, 'drops': <Object?>[]};
          }
          return <String, Object?>{'code': 200};
        },
        sleep: (d) async {},
        log: Logger()..minLevel = LogLevel.error,
        params: <String, Object?>{
          'mid': 3,
          'times': 1,
          'intervalSec': 0,
          'consumptions': <Object?>[
            <String, Object?>{
              'itemId': '101001001',
              'target': '2',
              'count': 1,
              'atPct': 0,
              'atJitterPct': 0,
              'countJitterPct': 0,
            },
          ],
        },
        tables: tables,
      );
      final res = await DungeonRunTask().run(c);
      expect(res.ok, isTrue, reason: res.message);
      expect(createdMids, <int>[3, 103, 104]);
      expect(
        calls.where((c) => c == 'resurrect'),
        hasLength(1),
        reason: '选第 2 关就只在那关执行一次，不能整条链每关都执行',
      );
      // 第 1 关（3）和第 3 关（104）不能出现复活请求。
      final firstResurrect = calls.indexOf('resurrect');
      expect(firstResurrect, greaterThan(calls.indexOf('3:createSinglePlayerCopy')));
      expect(firstResurrect, lessThan(calls.indexOf('104:createSinglePlayerCopy')));
    });

    test('run（九宫塔二层）：入口 → 随机抽 2 间房 → 只在结算关结算；每轮重抽、房间都在池里', () async {
      final createdMids = <int>[];
      final c = TaskContext(
        onRequest: (route, body) async {
          if (route.endsWith('createSinglePlayerCopy')) {
            createdMids.add(((body! as Map)['mid'] as num).toInt());
          }
          return <String, Object?>{'code': 200, 'rnd': 1, 'drops': <Object?>[]};
        },
        sleep: (d) async {},
        log: Logger()..minLevel = LogLevel.error,
        params: <String, Object?>{
          'mid': 100021,
          'times': 2,
          'intervalSec': 0,
          'consumptions': <Object?>[],
        },
        tables: tables,
        // 注入固定随机源：随机房间的抽取走它（生产走 `TaskContext.rng`），
        // 使「每轮重抽、房间都在池里、两间不重复」这条性质可复现。
        rng: Random(42),
      );
      final res = await DungeonRunTask().run(c);
      expect(res.ok, isTrue, reason: res.message);
      // 每轮 = 入口 + 2 间房 + 结算关 100029
      expect(createdMids.length, 8, reason: '$createdMids');
      const pool = <int>[100022, 100023, 100024, 100025];
      for (var round = 0; round < 2; round++) {
        final seg = createdMids.sublist(round * 4, round * 4 + 4);
        expect(seg.first, 100021, reason: '本轮第一关是入口层');
        expect(seg.last, 100029, reason: '本轮最后一关是结算关');
        final rooms = seg.sublist(1, 3);
        for (final m in rooms) {
          expect(pool, contains(m));
        }
        expect(rooms.toSet().length, 2, reason: '两间房不重复：$rooms');
      }
    });

    test('run：不勾选 → 只跑必经', () async {
      final createdMids = <int>[];
      final c = TaskContext(
        onRequest: (route, body) async {
          if (route.endsWith('createSinglePlayerCopy')) {
            createdMids.add(((body! as Map)['mid'] as num).toInt());
          }
          return <String, Object?>{'code': 200, 'rnd': 1};
        },
        sleep: (d) async {},
        log: Logger()..minLevel = LogLevel.error,
        params: <String, Object?>{
          'mid': 1,
          'times': 1,
          'intervalSec': 0,
          'consumptions': <Object?>[],
        },
        tables: tables,
      );
      await DungeonRunTask().run(c);
      expect(createdMids, <int>[1]);
    });

    test('run：勾选后支线是**唯一**路径 —— 支线被拒 = 整轮失败', () async {
      final createdMids = <int>[];
      final c = TaskContext(
        onRequest: (route, body) async {
          if (route.endsWith('createSinglePlayerCopy')) {
            final m = ((body! as Map)['mid'] as num).toInt();
            createdMids.add(m);
            if (m == 101) {
              return <String, Object?>{'code': 500, 'error': '不可进入'};
            }
            return <String, Object?>{'code': 200, 'rnd': 1};
          }
          return <String, Object?>{'code': 200};
        },
        sleep: (d) async {},
        log: Logger()..minLevel = LogLevel.error,
        params: <String, Object?>{
          'mid': 1,
          'times': 1,
          'intervalSec': 0,
          'consumptions': <Object?>[],
          'hidden': true,
        },
        tables: tables,
      );
      final res = await DungeonRunTask().run(c);
      expect(res.ok, isFalse, reason: '支线就是这一轮的路，被拒就是整轮失败');
      expect(createdMids, <int>[1, 101]);
      expect(res.message, contains('不可进入'));
    });

    test('run：勾选（3 号关）→ 走支线 [3,105]，必经 [103,104] 不再走', () async {
      final calls = <String>[];
      final c = TaskContext(
        onRequest: (route, body) async {
          final mid = body is Map ? (body['mid'] as num?)?.toInt() : null;
          calls.add(mid == null ? route.split('.').last : '$mid:${route.split('.').last}');
          return <String, Object?>{'code': 200, 'rnd': 1};
        },
        sleep: (d) async {},
        log: Logger()..minLevel = LogLevel.error,
        params: <String, Object?>{
          'mid': 3,
          'times': 1,
          'intervalSec': 0,
          'consumptions': <Object?>[],
          'hidden': true,
        },
        tables: tables,
      );
      final res = await DungeonRunTask().run(c);
      expect(res.ok, isTrue, reason: res.message);
      expect(calls, <String>[
        '3:createSinglePlayerCopy',
        '105:createSinglePlayerCopy',
        'finishSingleCopy',
      ]);
      expect(calls, isNot(contains('103:createSinglePlayerCopy')));
      expect(calls, isNot(contains('104:createSinglePlayerCopy')));
    });

    test('跑前闸：隐藏支线每轮掉的装备也算，放不下就进本前跳过', () async {
      var created = 0;
      final c = TaskContext(
        onRequest: (route, body) async {
          if (route.endsWith('createSinglePlayerCopy')) created++;
          return <String, Object?>{'code': 200, 'rnd': 1};
        },
        sleep: (d) async {},
        log: Logger()..minLevel = LogLevel.error,
        params: <String, Object?>{
          'mid': 777,
          'times': 2,
          'intervalSec': 0,
          'hidden': true,
        },
        // 入口关只掉材料（放得下）；隐藏支线 2 轮 × 1 件装备 → 需要 2 格。
        bagFree: () => const BagCells(material: 9, consume: 9, equip: 0),
        tables: tables,
      );
      final res = await DungeonRunTask().run(c);
      expect(res.ok, isTrue, reason: res.message);
      expect(res.message, contains('跳过：装备背包剩 0 格，需 2 格'));
      expect(created, 0, reason: '已知放不下，不该进本');
    });

    test('跑前闸：不勾隐藏时只按必经路径算（入口关放得下就放行）', () async {
      var created = 0;
      final c = TaskContext(
        onRequest: (route, body) async {
          if (route.endsWith('createSinglePlayerCopy')) created++;
          return <String, Object?>{'code': 200, 'rnd': 1};
        },
        sleep: (d) async {},
        log: Logger()..minLevel = LogLevel.error,
        params: <String, Object?>{
          'mid': 777,
          'times': 2,
          'intervalSec': 0,
        },
        bagFree: () => const BagCells(material: 9, consume: 9, equip: 0),
        tables: tables,
      );
      final res = await DungeonRunTask().run(c);
      expect(res.ok, isTrue, reason: res.message);
      expect(created, 2, reason: '不勾隐藏不跑 778，不该按它的装备拦');
      expect(res.message, isNot(contains('跳过')));
    });

    test('跑前闸：每轮清装备 → 装备只按一轮算，隐藏支线不再被整档跳过', () async {
      var created = 0;
      final c = TaskContext(
        onRequest: (route, body) async {
          if (route.endsWith('createSinglePlayerCopy')) created++;
          return <String, Object?>{'code': 200, 'rnd': 1};
        },
        sleep: (d) async {},
        log: Logger()..minLevel = LogLevel.error,
        // 3 轮 × 1 件装备要 3 格，但每轮跑完会清装备 → 同时只需要 1 格。
        bagFree: () => const BagCells(material: 9, consume: 9, equip: 2),
        tables: tables,
      );
      final res = await runDungeonLevel(
        c,
        777,
        wantTimes: 3,
        opts: dungeonRoundOptsOf(
          const <String, Object?>{'intervalSec': 0, 'hidden': true},
          const DungeonLevelDefaults.fallback(),
          afterRound: () async => 1,
        ),
      );
      expect(res.direct, isNull,
          reason: '每轮清装备 → 只按一轮估，不该「装备背包剩 2 格，需 3 格」');
      expect(res.ok, 3);
      expect(created, 6, reason: '每轮 777 + 778 各进一次');
    }, timeout: const Timeout(Duration(seconds: 15)));
  });

  test('afterRound：每成功跑完一轮调一次（刷饰品用它自动清包）', () async {
    var rounds = 0;
    final c = TaskContext(
      onRequest: (r, b) async => <String, Object?>{'code': 200, 'rnd': 1},
      sleep: (d) async {},
      log: Logger()..minLevel = LogLevel.error,
      tables: tables,
    );
    final res = await runDungeonLevel(
      c,
      1,
      wantTimes: 2,
      opts: dungeonRoundOptsOf(
        const <String, Object?>{'intervalSec': 0},
        const DungeonLevelDefaults.fallback(),
        afterRound: () async {
          rounds++;
          return 1;
        },
      ),
    );
    expect(res.ok, 2);
    expect(rounds, 2, reason: '两轮各清一次，不是整关跑完才清');
  }, timeout: const Timeout(Duration(seconds: 15)));

  test('未选关卡 → 失败', () async {    final c = TaskContext(
      onRequest: (r, b) async => <String, Object?>{'code': 200},
      log: Logger()..minLevel = LogLevel.error,
      params: const <String, Object?>{},
    );
    final res = await DungeonRunTask().run(c);
    expect(res.ok, isFalse);
  });

  test('create 被拒 → 失败带原因，不发 finish', () async {    final calls = <String>[];
    final c = TaskContext(
      onRequest: (route, body) async {
        calls.add(route);
        if (route.endsWith('createSinglePlayerCopy')) {
          return <String, Object?>{'code': 500, 'error': '次数已用完'};
        }
        return <String, Object?>{'code': 200, 'rnd': 1};
      },
      log: Logger()..minLevel = LogLevel.error,
      params: <String, Object?>{
        'mid': 30060,
        'times': 1,
        'intervalSec': 0,
        'consumptions': <Object?>[],
      },
      tables: tables,
    );
    final res = await DungeonRunTask().run(c);
    expect(res.ok, isFalse);
    expect(res.message, contains('次数已用完'));
    expect(calls.any((r) => r.endsWith('finishSingleCopy')), isFalse);
  });

  test('run：进度走**唯一那条进行中行**（同 id 原地刷新：轮次 + 本轮时间 + 阶段 + 细条）；每轮收尾定稿', () async {
    final log = Logger()..minLevel = LogLevel.debug;
    final events = <LogRecord>[];
    final sub = log.stream.listen(events.add);
    final c = TaskContext(
      onRequest: (r, b) async => <String, Object?>{'code': 200, 'rnd': 1},
      sleep: (d) async {},
      log: log,
      params: <String, Object?>{
        'mid': 1,
        'times': 2,
        'intervalSec': 0,
        // 时长走**任务参数**：给这一关一小段时长，断言里的「已用/总时长」才稳定。
        'clearSec': 1,
        'jitterSec': 0,
        'consumptions': <Object?>[],
      },
      tables: tables,
    );
    final res = await DungeonRunTask().run(c);
    await pumpEventQueue();
    expect(res.ok, isTrue, reason: res.message);

    // 「进行中」= 同一个 id **原地刷新的一条行**（不是每处 log.info 各起一行）。
    final live = events.where((r) => r.progressId != null && !r.ended).toList();
    final liveMsgs = live.map((r) => r.message).toList();
    expect(live, isNotEmpty, reason: '刷图期间要有"进行中"行');
    expect(live.map((r) => r.progressId).toSet(), hasLength(1),
        reason: '同一次任务只用一个进度 id（原地刷新，不新起条）');

    // 四个阶段都要在那条行上露过脸（进度只有一个通道 = 那条进行中行）。
    expect(liveMsgs.any((m) => m.contains('进本')), isTrue);
    expect(liveMsgs.any((m) => m.contains('打图中')), isTrue);
    expect(liveMsgs.any((m) => m.contains('结算')), isTrue);
    // 一行同时给两把尺子：第几轮/共几轮 + 本轮 已用/总时长 + 细条（▰▱）。
    expect(liveMsgs.any((m) => m.contains('刷图 · 1/2')), isTrue, reason: '要有轮次');
    expect(liveMsgs.any((m) => m.contains('0:0') && m.contains('/0:')), isTrue,
        reason: '要有本轮时间（已用/总时长）');
    expect(liveMsgs.any((m) => m.contains('▰')), isTrue, reason: '要有细条');
    // 明确不再有"百分比"那种老写法。
    expect(liveMsgs.any((m) => m.contains('%') && m.contains('打图中')), isFalse);

    // **整趟只收尾一次**（用户 2026-11-12）：发一条 `ended` 记录让 UI 删掉瞬时行，
    // 进度行本身不进历史；结果由引擎那一条结果行统一报。
    final ended =
        events.where((r) => r.ended && r.live == LiveKind.progress).toList();
    expect(ended, hasLength(1), reason: '整趟只收尾一条（不再逐轮定稿）');
    expect(log.recent().any((r) => r.progressId != null), isFalse,
        reason: '进度行不进历史');
    expect(liveMsgs.any((m) => m.contains('刷图 · 2/2')), isTrue,
        reason: '最后一轮刷到 2/2');

    // 节流：同一阶段按 25% 档刷新 → 「打图中」的进行中刷新 ≤ 4 次/关。
    final mid = liveMsgs.where((m) => m.contains('打图中')).toList();
    expect(mid.length, lessThanOrEqualTo(8), reason: '打图中要节流，实际 ${mid.length} 条');
    await sub.cancel();
    await log.close();
  });

  test('run：日志给出「刷图获得」（最终掉落）+ 进度文字带已领件数', () async {
    final log = Logger()..minLevel = LogLevel.debug;
    final events = <LogRecord>[];
    final sub = log.stream.listen(events.add);
    final c = TaskContext(
      onRequest: (route, body) async {
        if (route.endsWith('createSinglePlayerCopy')) {
          return <String, Object?>{
            'code': 200,
            'rnd': 1,
            'drops': <Object?>[
              <String, Object?>{'type': 'item', 'subType': '101005001', 'count': 2, 'index': 0},
              <String, Object?>{'type': 'coin', 'subType': 'spirit', 'count': 30, 'index': 0},
            ],
          };
        }
        return <String, Object?>{'code': 200};
      },
      sleep: (d) async {},
      log: log,
      params: <String, Object?>{
        'mid': 1,
        'times': 1,
        'intervalSec': 0,
        'clearSec': 1,
        'jitterSec': 0,
        'consumptions': <Object?>[],
      },
      itemName: (id) => id == '101005001' ? '一品回元露' : null,
      tables: tables,
    );
    final res = await DungeonRunTask().run(c);
    await pumpEventQueue();
    expect(res.ok, isTrue, reason: res.message);
    // 「获得」现在**只在结果行**报一次（引擎的 ✅ 行 ⇒ 就是 `res.message`）——
    // 不再单独补一条 `刷图获得…` 的 info 行（用户 2026-10-20：三行说同一件事）。
    expect(res.message, contains('一品回元露×2'));
    expect(res.message, contains('灵魂+30'));
    final msgs = log.recent().map((r) => r.message).toList();
    // 中间**不许**逐件报掉落（回包太多会刷屏）
    expect(msgs.where((m) => m.startsWith('获得：')).isEmpty, isTrue,
        reason: '刷图中间不报掉落');
    // 进度走那条「进行中」行（D 风格：轮次 + 本轮时间 + 阶段 + 细条）。
    final liveMsgs = events
        .where((r) => r.progressId != null && !r.ended)
        .map((r) => r.message)
        .toList();
    expect(liveMsgs.any((m) => m.contains('打图中')), isTrue);
    expect(liveMsgs.any((m) => m.contains('结算')), isTrue);
    expect(liveMsgs.any((m) => m.contains('刷图 · 1/1')), isTrue,
        reason: '进度行带轮次');
    await sub.cancel();
    await log.close();
  });

  test('run：bossPct 走**跨关**划分（链两边都有）—— 小怪池 / boss 池分开摊', () async {
    final log = Logger()..minLevel = LogLevel.debug;
    final c = TaskContext(
      onRequest: (r, b) async => <String, Object?>{'code': 200, 'rnd': 1},
      sleep: (d) async {},
      log: log,
      params: <String, Object?>{
        'mid': 3, // 链 = 3 → 103 → 104（纯小怪、纯小怪、纯 boss）
        'times': 1,
        'intervalSec': 0,
        'clearSec': 4,
        'jitterSec': 0,
        'bossPct': 50,
        'consumptions': <Object?>[],
      },
      tables: tables,
    );
    final res = await DungeonRunTask().run(c);
    expect(res.ok, isTrue, reason: res.message);
    final msgs = log.recent().map((r) => r.message).toList();
    // boss 池 = round(4 * 0.5) = 2 → 末关 2；小怪池 2 → 前两关 1 / 1
    expect(
      msgs.any((m) => m.contains('跨关划分') && m.contains('[1, 1, 2]')),
      isTrue,
      reason: '应看到跨关划分的结果：$msgs',
    );
  });

  test('run：没填 bossPct 时按**默认 70%** 跨关划分（日志不再出现 -1）', () async {
    final log = Logger()..minLevel = LogLevel.debug;
    final c = TaskContext(
      onRequest: (r, b) async => <String, Object?>{'code': 200, 'rnd': 1},
      sleep: (d) async {},
      log: log,
      params: <String, Object?>{
        'mid': 3, // 链 = 3 → 103 → 104（纯小怪、纯小怪、纯 boss）
        'times': 1,
        'intervalSec': 0,
        'clearSec': 1,
        'jitterSec': 0,
        // 故意**不填** bossPct → 执行层兜底 70
        'consumptions': <Object?>[],
      },
      tables: tables,
    );
    final res = await DungeonRunTask().run(c);
    expect(res.ok, isTrue, reason: res.message);
    final msgs = log.recent().map((r) => r.message).toList();
    expect(msgs.any((m) => m.contains('按 boss 70% 跨关划分')), isTrue,
        reason: '默认就该是 70%：$msgs');
    expect(msgs.where((m) => m.contains('boss -')).isEmpty, isTrue,
        reason: '日志里不该再出现 -1：$msgs');
  });

  test('领取并发来自 TaskContext（设置页可调）：在飞件数 ≤ 设定值', () async {
    var inFlight = 0;
    var maxInFlight = 0;
    final c = TaskContext(
      onRequest: (route, body) async {
        if (route.endsWith('createSinglePlayerCopy')) {
          return <String, Object?>{
            'code': 200,
            'rnd': 1,
            'drops': <Object?>[
              for (var i = 0; i < 12; i++)
                <String, Object?>{'type': 'item', 'subType': '', 'index': 0},
            ],
          };
        }
        if (route.endsWith('syncDropInfo')) {
          inFlight++;
          if (inFlight > maxInFlight) maxInFlight = inFlight;
          await Future<void>.delayed(const Duration(milliseconds: 5));
          inFlight--;
        }
        return <String, Object?>{'code': 200};
      },
      // ⚠️ 这里**不能**用「瞬时返回的假 sleep」：本用例的假 `syncDropInfo` 里有一个
      // 真的 5ms 定时器，而领取排空那段是 `while(...) await sleep(0.15)` 的紧凑循环 ——
      // 瞬时返回的 await 只排微任务，会把定时器所在的**事件队列饿死**，`claimsSent`
      // 永远追不上 `claimsTotal` → 死循环。让每次等待真的让出 1ms 就行。
      sleep: (d) async => Future<void>.delayed(const Duration(milliseconds: 1)),
      log: Logger()..minLevel = LogLevel.error,
      params: <String, Object?>{
        'mid': 1,
        'times': 1,
        'intervalSec': 0,
        'clearSec': 1,
        'jitterSec': 0,
        'consumptions': <Object?>[],
      },
      tables: tables,
      dropClaimConcurrency: 3,
    );
    final res = await DungeonRunTask().run(c);
    expect(res.ok, isTrue, reason: res.message);
    expect(maxInFlight, lessThanOrEqualTo(3), reason: '并发上限来自 TaskContext');
    expect(maxInFlight, greaterThan(1), reason: '确实用了并发');
  });

  // -------------------------------------------------- 日志：进度行只报进度
  group('刷图进度行：轮次 + 倒计时 + 阶段（掉落只进结果行）', () {
    test('dungeonProgressLogger：一行给 地图 / 第几关 / 轮次 / 已用·总时长 / 阶段', () async {
      final log = Logger()..minLevel = LogLevel.debug;
      final events = <LogRecord>[];
      final sub = log.stream.listen(events.add);
      final c = TaskContext(
        onRequest: (r, b) async => <String, Object?>{'code': 200},
        log: log,
      );
      dungeonProgressLogger(c,
          round: 1,
          rounds: 10,
          tag: '凌霄宝殿',
          scope: '第 2/5 关')(0.4, 12, 30, '打图中');
      await pumpEventQueue();
      expect(
        events.single.message,
        '凌霄宝殿 · 第 2/5 关 · 1/10 · 打图中 0:12/0:30 ▰▰▱▱▱▱',
      );
      await sub.cancel();
      await log.close();
    });

    test('run：进度行不掺掉落；结束时瞬时行删掉，获得只在结果行', () async {
      final log = Logger()..minLevel = LogLevel.debug;
      final events = <LogRecord>[];
      final sub = log.stream.listen(events.add);
      final c = TaskContext(
        onRequest: (route, body) async {
          if (route.endsWith('createSinglePlayerCopy')) {
            return <String, Object?>{
              'code': 200,
              'rnd': 1,
              'drops': <Object?>[
                <String, Object?>{
                  'type': 'item',
                  'subType': '101005001',
                  'count': 1,
                  'index': 0,
                },
              ],
            };
          }
          return <String, Object?>{'code': 200};
        },
        // 真让出 1ms：领取是后台队列，瞬时返回的 await 只排微任务会把它饿死。
        sleep: (d) async => Future<void>.delayed(const Duration(milliseconds: 1)),
        log: log,
        params: <String, Object?>{
          'mid': 1,
          'times': 1,
          'intervalSec': 0,
          'clearSec': 2,
          'jitterSec': 0,
          'consumptions': <Object?>[],
        },
        tables: tables,
      );
      final res = await DungeonRunTask().run(c);
      await pumpEventQueue();
      expect(res.ok, isTrue, reason: res.message);
      final live = events
          .where((r) => r.progressId != null && !r.ended)
          .map((r) => r.message)
          .toList();
      expect(live, isNotEmpty);
      // 打图中 / 结算 都在这条行上露过脸。
      expect(live.any((m) => m.contains('打图中')), isTrue);
      expect(live.any((m) => m.contains('结算')), isTrue);
      // 进度行里不掺掉落件数 / 获得清单（用户 2026-11-12）。
      expect(live.any((m) => m.contains('已领') || m.contains('累计')), isFalse,
          reason: '掉落不掺进度行：$live');
      // 收尾：发一条 ended 记录让 UI 删掉瞬时行，获得只在结果行汇总。
      expect(events.where((r) => r.ended && r.live == LiveKind.progress),
          hasLength(1));
      expect(res.message, contains('领 '));
      await sub.cancel();
      await log.close();
    });
  });

  group('刷图时间 = 一轮（这张图整条链）的总时长', () {    test('clearSplitFor：摊平后**和 = 设定值**，每关至少 1 秒', () {
      expect(clearSplitFor(5, 1), <int>[5]);
      expect(clearSplitFor(5, 2), <int>[3, 2]);
      expect(clearSplitFor(6, 3), <int>[2, 2, 2]);
      expect(clearSplitFor(4, 3), <int>[2, 1, 1]);
      // 摊不动（设定秒数 < 关数）→ 每关 1 秒（宁可多花，也不把时长压到 0）
      expect(clearSplitFor(3, 4), <int>[1, 1, 1, 1]);
      expect(clearSplitFor(5, 0), isEmpty);
    });

    test('链上 3 关时**整轮** ≈ 设定时间（不是每关都跑一遍设定时间）', () async {
      final log = Logger()..minLevel = LogLevel.debug;
      final creates = <int>[];
      final sleeps = <Duration>[];
      // **虚拟时间**：假 sleep 把时间推进「等了多久」，时钟读它 —— 于是战斗时间线推进与
      // 「整轮超支扣减」都算在**逻辑时间**上，断言完全确定，不受机器负载影响。
      var virtualSec = 0.0;
      final c = TaskContext(
        onRequest: (route, body) async {
          if (route.endsWith('createSinglePlayerCopy')) {
            creates.add(asInt((body! as Map)['mid']));
            return <String, Object?>{
              'code': 200,
              'rnd': 1,
              'drops': <Object?>[
                {'type': 'coin', 'subType': 'spirit', 'count': 5, 'index': 0},
              ],
            };
          }
          return <String, Object?>{'code': 200};
        },
        // 时长走**任务参数**：普通档 3 秒 / 无抖动。
        log: log,
        params: <String, Object?>{
          'mid': 3, // 必经链 = 3 → 103 → 104（上面 DungeonRoute）
          'times': 1,
          'intervalSec': 0,
          'clearSec': 3,
          'jitterSec': 0,
          'consumptions': <Object?>[],
        },
        tables: tables,
        clock: () => virtualSec,
        sleep: (d) async {
          sleeps.add(d);
          virtualSec += d.inMicroseconds / 1e6;
        },
      );
      final res = await DungeonRunTask().run(c);
      expect(res.ok, isTrue, reason: res.message);
      expect(creates, <int>[3, 103, 104]); // 链上 3 关
      // 计划等待 = 整轮的**逻辑时长**：老行为（每关都按设定值跑）会是 3×3=9s，
      // 现在按链摊下来（各关 [1, 1, 2] 秒，合计 4s）。断言落在逻辑时间上 → 不会偶发。
      final plannedMs = sleeps.fold<int>(0, (a, d) => a + d.inMilliseconds);
      expect(plannedMs, greaterThanOrEqualTo(3000), reason: '不能少于设定时间');
      expect(plannedMs, lessThan(5500), reason: '整轮应≈设定，不是每关都按设定值跑');
      final msgs = log.recent().map((r) => r.message).toList();
      expect(msgs.any((m) => m.contains('刷图第 1/1 轮') && m.contains('设定 3s')), isTrue,
          reason: '日志要给出「用时 vs 设定」，误差可核对');
    });
  });

  // -------------------------------------------------- 扫荡（sweep）
  group('扫荡（sweep=true）', () {
    test('sweepAvailable：Sweep 表里有该 mid 才可扫荡', () {
      expect(sweepAvailable(tables, 30060), isTrue);
      expect(sweepAvailable(tables, 1), isFalse);
      expect(sweepAvailable(null, 30060), isFalse);
      expect(sweepAvailable(tables, 0), isFalse);
    });

    test('dungeonRunParams：sweep 是 bool、默认关、只在可扫荡关卡显示', () {
      final p = dungeonRunParams(ctx()).firstWhere((x) => x.key == 'sweep');
      expect(p.kind, TaskParamKind.bool);
      expect(p.def, false);
      expect(p.visibleWhen!({'mid': 30060}), isTrue);
      expect(p.visibleWhen!({'mid': 1}), isFalse);
    });

    test('dungeonRunSummary：扫荡时多一句「扫荡」，不开则只有次数', () {
      expect(dungeonRunSummary({'times': 3, 'sweep': true}), '3 次 · 扫荡');
      expect(dungeonRunSummary({'times': 3, 'sweep': false}), '3 次');
    });

    test('只发 sweep，body={mid,passNum,type:0}；times 次；不发 create/finish', () async {
      final calls = <(String, Object?)>[];
      final waits = <Duration>[];
      // 扫荡节奏器（进程级）：清掉上次时刻 + 假时钟由假 sleep 推进 → 补等秒数确定。
      var virtualNow = DateTime(2026, 10, 25, 8);
      sweepPacer.resetForTest();
      sweepPacer.nowForTest = () => virtualNow;
      final c = TaskContext(
        onRequest: (route, body) async {
          calls.add((route, body));
          if (route.endsWith('sweep')) {
            return <String, Object?>{
              'code': 200,
              'give': <Object?>[
                {'type': 'coin', 'subType': 'spirit', 'count': 10},
              ],
            };
          }
          return <String, Object?>{'code': 200};
        },
        sleep: (d) async {
          waits.add(d);
          virtualNow = virtualNow.add(d);
        },
        log: Logger()..minLevel = LogLevel.error,
        params: <String, Object?>{
          // 扫荡用例用**普通关**（dailyCountMax 是哨兵 = 不限次）：否则「今日次数收口」
          // 会把 times=3 砍成 2（精英关每天只有 2 次），测不到"逐轮"的行为。
          'mid': 1,
          'times': 3,
          'sweep': true,
          'intervalSec': 0,
        },
        daily: ctx(passed: {1: 2}),
        tables: tables,
      );
      final res = await DungeonRunTask().run(c);
      expect(res.ok, isTrue, reason: res.message);
      final routes = calls.map((e) => e.$1).toList();
      expect(routes.where((r) => r.endsWith('sweep')).length, 3, reason: 'times=3 → 发 3 次');
      expect(routes, isNot(contains('scene.copyHandler.createSinglePlayerCopy')));
      expect(routes, isNot(contains('scene.copyHandler.finishSingleCopy')));
      // 第一轮用存档的 passNum=2；回包没带新值时按「成功一次 +1」兜底 → 2/3/4。
      // body 恒为 {mid, passNum, type:0}（绝不用 type:1）。
      expect(
        calls.map((e) => (e.$2! as Map)['passNum']).toList(),
        <Object?>[2, 3, 4],
      );
      for (final e in calls) {
        expect((e.$2! as Map)['mid'], 1);
        expect((e.$2! as Map)['type'], 0);
      }
      // intervalSec=0 也没紧挨着发：扫荡下限 3 秒。
      expect(waits, <Duration>[
        const Duration(seconds: 3),
        const Duration(seconds: 3),
      ]);
      expect(res.message, contains('3/3'));
    }, timeout: const Timeout(Duration(seconds: 15)));

    test('扫荡每轮用回包里的新 passNum（否则第二发会被当成重复请求）', () async {
      final bodies = <Map>[];
      final c = TaskContext(
        onRequest: (route, body) async {
          if (route.endsWith('sweep')) {
            bodies.add(body! as Map);
            final p = asInt((body as Map)['passNum']);
            return <String, Object?>{
              'code': 200,
              'dungeon': <String, Object?>{'id': 30060, 'passNum': p + 1},
            };
          }
          return <String, Object?>{'code': 200};
        },
        sleep: (d) async {},
        log: Logger()..minLevel = LogLevel.error,
        params: <String, Object?>{
          // 扫荡用例用**普通关**（dailyCountMax 是哨兵 = 不限次）：否则「今日次数收口」
          // 会把 times=3 砍成 2（精英关每天只有 2 次），测不到"逐轮"的行为。
          'mid': 1,
          'times': 3,
          'sweep': true,
          'intervalSec': 0,
        },
        daily: ctx(passed: {1: 2}),
        tables: tables,
      );
      final res = await DungeonRunTask().run(c);
      expect(res.ok, isTrue, reason: res.message);
      expect(bodies.map((b) => b['passNum']).toList(), <Object?>[2, 3, 4]);
    }, timeout: const Timeout(Duration(seconds: 10)));

    test('扫荡也遵守「刷图间隔」：3 轮只等 2 次，第一轮不等（下限 3 秒）', () async {
      final waits = <Duration>[];
      final calls = <String>[];
      final c = TaskContext(
        onRequest: (route, body) async {
          calls.add(route);
          return <String, Object?>{'code': 200};
        },
        sleep: (d) async => waits.add(d),
        log: Logger()..minLevel = LogLevel.error,
        params: <String, Object?>{
          'mid': 1,
          'times': 3,
          'sweep': true,
          'intervalSec': 2,
        },
        tables: tables,
      );
      final res = await DungeonRunTask().run(c);
      expect(res.ok, isTrue, reason: res.message);
      expect(calls.where((r) => r.endsWith('sweep')), hasLength(3));
      // 扫荡有 3 秒下限（`kSweepMinIntervalSec`）：参数填 2 也按 3 秒等。
      expect(waits, <Duration>[
        const Duration(seconds: 3),
        const Duration(seconds: 3),
      ]);
    }, timeout: const Timeout(Duration(seconds: 10)));

    test('扫荡遇「频繁」→ 退避 5 秒重试一次后继续（其它错误不重试）', () async {
      final waits = <Duration>[];
      var n = 0;
      final c = TaskContext(
        onRequest: (route, body) async {
          n++;
          if (n == 2) return <String, Object?>{'code': 500, 'error': '请勿频繁请求'};
          if (route.endsWith('sweep')) {
            return <String, Object?>{'code': 200, 'dungeon': <String, Object?>{'passNum': 3}};
          }
          return <String, Object?>{'code': 200};
        },
        sleep: (d) async => waits.add(d),
        log: Logger()..minLevel = LogLevel.error,
        params: <String, Object?>{
          'mid': 1, // 普通关：不限次，不会被「今日次数收口」砍轮数
          'times': 2,
          'sweep': true,
          'intervalSec': 0,
        },
        daily: ctx(passed: {1: 2}),
        tables: tables,
      );
      final res = await DungeonRunTask().run(c);
      expect(res.ok, isTrue, reason: res.message);
      expect(n, 3, reason: '第 1 次成功 + 第 2 次限流 + 重试成功');
      expect(waits, <Duration>[
        const Duration(seconds: 3), // 两轮之间的扫荡下限（kSweepMinIntervalSec = 3）
        const Duration(seconds: 5), // 限流退避
      ]);
    }, timeout: const Timeout(Duration(seconds: 10)));

    test('sweep 被拒 → 失败并带上原因', () async {
      final c = TaskContext(
        onRequest: (route, body) async => route.endsWith('sweep')
            ? <String, Object?>{'code': 500, 'error': '速通能量不足'}
            : <String, Object?>{'code': 200},
        log: Logger()..minLevel = LogLevel.error,
        params: <String, Object?>{'mid': 1, 'times': 2, 'sweep': true},
        tables: tables,
      );
      final res = await DungeonRunTask().run(c);
      expect(res.ok, isFalse);
      expect(res.message, contains('速通能量不足'));
    }, timeout: const Timeout(Duration(seconds: 10)));
  });

  // -------------------------------------------------- 星级口径（不再算星）
  group('星级口径：本地逐位算（照 DungeonGrade）', () {
    test('默认值 → 三颗星：star:3、starInfo:7（完成 / 时间 / 血量）', () async {
      final calls = <(String, Object?)>[];
      final c = TaskContext(
        onRequest: (route, body) async {
          calls.add((route, body));
          if (route.endsWith('createSinglePlayerCopy')) {
            return <String, Object?>{'code': 200, 'rnd': 1, 'drops': <Object?>[]};
          }
          return <String, Object?>{'code': 200};
        },
        sleep: (d) async {},
        log: Logger()..minLevel = LogLevel.error,
        params: <String, Object?>{
          // 精英：DungeonGrade.star_time=180（默认用时 144 → 有时间星；
          // 残血 90% ≥ 阈值 80% → 有血量星）→ 三颗星。
          'mid': 30060,
          'times': 1,
          'intervalSec': 0,
          'consumptions': <Object?>[],
        },
        tables: tables,
      );
      final res = await DungeonRunTask().run(c);
      expect(res.ok, isTrue, reason: res.message);
      final fin =
          calls.firstWhere((e) => e.$1.endsWith('finishSingleCopy')).$2! as Map;
      expect(fin['star'], 3);
      expect(fin['starInfo'], 7);
    }, timeout: const Timeout(Duration(seconds: 10)));

    test('用时超过该关阈值 → 掉时间星（用时**参与**算星）', () async {
      final calls = <(String, Object?)>[];
      final c = TaskContext(
        onRequest: (route, body) async {
          calls.add((route, body));
          if (route.endsWith('createSinglePlayerCopy')) {
            return <String, Object?>{'code': 200, 'rnd': 1, 'drops': <Object?>[]};
          }
          return <String, Object?>{'code': 200};
        },
        sleep: (d) async {},
        log: Logger()..minLevel = LogLevel.error,
        params: <String, Object?>{
          // 55555 的 star_time = 60；这一轮设成 120 秒 → 拿不到时间星。
          'mid': 55555,
          'times': 1,
          'intervalSec': 0,
          'clearSec': 120,
          'jitterSec': 0,
          'consumptions': <Object?>[],
        },
        tables: tables,
      );
      final res = await DungeonRunTask().run(c);
      expect(res.ok, isTrue, reason: res.message);
      final fin =
          calls.firstWhere((e) => e.$1.endsWith('finishSingleCopy')).$2! as Map;
      expect(fin['starInfo'], 5); // 完成(1) + 血量(4)，**没有**时间(2)
      expect(fin['star'], 2);
    }, timeout: const Timeout(Duration(seconds: 10)));

    test('残血低于该关阈值 → 掉血量星', () async {
      final calls = <(String, Object?)>[];
      final c = TaskContext(
        onRequest: (route, body) async {
          calls.add((route, body));
          if (route.endsWith('createSinglePlayerCopy')) {
            return <String, Object?>{'code': 200, 'rnd': 1, 'drops': <Object?>[]};
          }
          return <String, Object?>{'code': 200};
        },
        sleep: (d) async {},
        log: Logger()..minLevel = LogLevel.error,
        params: <String, Object?>{
          'mid': 30060, // 血量阈值 0.8
          'times': 1,
          'intervalSec': 0,
          'hpPct': 50,
          'hpJitterPct': 0,
          'consumptions': <Object?>[],
        },
        tables: tables,
      );
      final res = await DungeonRunTask().run(c);
      expect(res.ok, isTrue, reason: res.message);
      final fin =
          calls.firstWhere((e) => e.$1.endsWith('finishSingleCopy')).$2! as Map;
      expect(fin['starInfo'], 3); // 完成(1) + 时间(2)，**没有**血量(4)
      expect(fin['star'], 2);
    }, timeout: const Timeout(Duration(seconds: 10)));

    test('满星 0 的关（四个字段全 0）→ star:0 / starInfo:0（照客户端）', () async {
      Object? zeroGrade(String t) => t == 'DungeonGrade'
          ? <String, Object?>{
              '30060': <String, Object?>{
                'id': 30060,
                'star_complete': 0,
                'star_time': 0,
                'star_hpPercent': 0,
                'star_hitCombo': 0,
              },
            }
          : tables(t);
      final calls = <(String, Object?)>[];
      final c = TaskContext(
        onRequest: (route, body) async {
          calls.add((route, body));
          if (route.endsWith('createSinglePlayerCopy')) {
            return <String, Object?>{'code': 200, 'rnd': 1, 'drops': <Object?>[]};
          }
          return <String, Object?>{'code': 200};
        },
        sleep: (d) async {},
        log: Logger()..minLevel = LogLevel.error,
        params: <String, Object?>{
          'mid': 30060,
          'times': 1,
          'intervalSec': 0,
          'consumptions': <Object?>[],
        },
        tables: zeroGrade,
      );
      final res = await DungeonRunTask().run(c);
      expect(res.ok, isTrue, reason: res.message);
      final fin =
          calls.firstWhere((e) => e.$1.endsWith('finishSingleCopy')).$2! as Map;
      expect(fin['starInfo'], 0);
      expect(fin['star'], 0);
    }, timeout: const Timeout(Duration(seconds: 10)));

    test('没有分表的关 → 只声称「完成」：star:1 / starInfo:1（真服实测口径）', () async {
      final calls = <(String, Object?)>[];
      final c = TaskContext(
        onRequest: (route, body) async {
          calls.add((route, body));
          if (route.endsWith('createSinglePlayerCopy')) {
            return <String, Object?>{'code': 200, 'rnd': 1, 'drops': <Object?>[]};
          }
          return <String, Object?>{'code': 200};
        },
        sleep: (d) async {},
        log: Logger()..minLevel = LogLevel.error,
        params: <String, Object?>{
          'mid': 1, // DungeonGrade 里没有 1 → 无分表
          'times': 1,
          'intervalSec': 0,
          'consumptions': <Object?>[],
        },
        tables: tables,
      );
      final res = await DungeonRunTask().run(c);
      expect(res.ok, isTrue, reason: res.message);
      final fin =
          calls.firstWhere((e) => e.$1.endsWith('finishSingleCopy')).$2! as Map;
      expect(fin['starInfo'], 1);
      expect(fin['star'], 1);
    }, timeout: const Timeout(Duration(seconds: 10)));

    test('dungeonRunParams：四个参数都在（时间 / 抖动 / 剩余生命 / 生命抖动）', () {
      final keys = dungeonRunParams(ctx()).map((p) => p.key).toSet();
      for (final k in <String>['clearSec', 'jitterSec', 'hpPct', 'hpJitterPct']) {
        expect(keys, contains(k), reason: '$k 应是任务参数');
      }
    });

    test('dungeonCombatDefaults：法宝按文档默认档（妖王卡沿用旧档）', () {
      expect(dungeonCombatDefaults(150), (magicBase: 3, magicJitter: 2, bossBase: 1, bossJitter: 1));
      expect(dungeonCombatDefaults(149), (magicBase: 2, magicJitter: 1, bossBase: 1, bossJitter: 1));
      expect(dungeonCombatDefaults(100), (magicBase: 2, magicJitter: 1, bossBase: 1, bossJitter: 1));
      expect(dungeonCombatDefaults(99), (magicBase: 1, magicJitter: 1, bossBase: 1, bossJitter: 1));
      expect(dungeonCombatDefaults(60), (magicBase: 1, magicJitter: 1, bossBase: 1, bossJitter: 1));
      expect(dungeonCombatDefaults(59), (magicBase: 1, magicJitter: 0, bossBase: 0, bossJitter: 1));
      expect(dungeonCombatDefaults(5), (magicBase: 1, magicJitter: 0, bossBase: 0, bossJitter: 1));
    });

    test('dungeonFightDefaults：按该关 star_time 反推（80% / 10%），生命 90±5', () {
      expect(dungeonFightDefaults(tables, 30060),
          (clearSec: 144, jitterSec: 18, hpPct: 90, hpJitterPct: 5));
    });

    test('dungeonFightDefaults：必经链里还有纯 boss 关，也不再给 100%（统一 80%）', () {
      // 3 → 103 → 104（104 是纯 boss）——旧口径给满 100%，用户 2026-10-20 拍板统一 80%。
      Object? g(String t) => t == 'DungeonGrade'
          ? <String, Object?>{
              '3': <String, Object?>{'id': 3, 'star_time': 300},
            }
          : tables(t);
      final d = dungeonFightDefaults(g, 3);
      expect(d.clearSec, 240, reason: '有三星时间 → 一律 80%');
      expect(d.jitterSec, 30, reason: '抖动仍是 10%');
      expect(d.hpPct, 90);
      expect(d.hpJitterPct, 5);
    });

    test('比例取 10 的整数倍 → 五个 star_time 算出来都是整数', () {
      for (final e in <(int, int, int)>[
        (180, 144, 18),
        (210, 168, 21),
        (240, 192, 24),
        (300, 240, 30),
        (360, 288, 36),
      ]) {
        Object? g(String t) => t == 'DungeonGrade'
            ? <String, Object?>{
                '7': <String, Object?>{
                  'id': 7,
                  'star_complete': 1,
                  'star_time': e.$1,
                  'star_hpPercent': 0.8,
                },
              }
            : tables(t);
        final d = dungeonFightDefaults(g, 7);
        expect(d.clearSec, e.$2, reason: 'star_time=${e.$1}');
        expect(d.jitterSec, e.$3, reason: 'star_time=${e.$1}');
        expect(d.hpPct, 90);
        expect(d.hpJitterPct, 5);
      }
    });

    test('没有星级概念的关 → 按它所属玩法分组给默认（认不出 → 兜底 60±10）', () {
      Object? noGrade(String t) => t == 'DungeonGrade' ? null : tables(t);
      // 神兽森林（`DungeonHelper.type=25`）→ 30±5
      expect(dungeonFightDefaults(noGrade, 300101),
          (clearSec: 30, jitterSec: 5, hpPct: 90, hpJitterPct: 5));
      // 万象古树（type=27）→ 120±20
      expect(dungeonFightDefaults(noGrade, 300113),
          (clearSec: 120, jitterSec: 20, hpPct: 90, hpJitterPct: 5));
      // 表里没有分组信息的关（如活动 boss 那一族）→ 兜底 60±10
      expect(dungeonFightDefaults(noGrade, 99999),
          (clearSec: 60, jitterSec: 10, hpPct: 90, hpJitterPct: 5));
      // 缺表 / mid 非法 → 同样兜底，不崩。
      expect(dungeonFightDefaults(null, 30060).clearSec, 60);
      expect(dungeonFightDefaults(tables, 0).clearSec, 60);
    });

    test('没有星级概念的关：其余玩法分组各自的默认（合成分组表）', () {
      Object? g(String t) => t == 'DungeonGrade'
          ? null
          : (t == 'DungeonHelper'
              ? <String, Object?>{
                  '10': <String, Object?>{'id': 10, 'type': 3}, // 十殿 → 30±5
                  '11': <String, Object?>{'id': 11, 'type': 1}, // 九宫玄塔 → 180±30
                  '12': <String, Object?>{'id': 12, 'type': 8}, // 精英九宫玄塔 → 60±10
                  '13': <String, Object?>{'id': 13, 'type': 13}, // 四象宝塔 → 60±10
                  '14': <String, Object?>{'id': 14, 'type': 21}, // 七宝玲珑塔 → 60±10
                  '15': <String, Object?>{'id': 15, 'type': 4}, // 天树王 → 120±20
                  '16': <String, Object?>{'id': 16, 'type': 7}, // 活动 boss → 兜底 60±10
                }
              : null);
      expect(dungeonFightDefaults(g, 10), (clearSec: 30, jitterSec: 5, hpPct: 90, hpJitterPct: 5));
      expect(dungeonFightDefaults(g, 11).clearSec, 180);
      expect(dungeonFightDefaults(g, 11).jitterSec, 30);
      expect(dungeonFightDefaults(g, 12).clearSec, 60);
      expect(dungeonFightDefaults(g, 13).clearSec, 60);
      expect(dungeonFightDefaults(g, 14).clearSec, 60);
      expect(dungeonFightDefaults(g, 15), (clearSec: 120, jitterSec: 20, hpPct: 90, hpJitterPct: 5));
      expect(dungeonFightDefaults(g, 16), (clearSec: 60, jitterSec: 10, hpPct: 90, hpJitterPct: 5));
    });

    test('dungeonRunParams：默认值按所选关卡（stepParams.mid）给', () {
      final ps = dungeonRunParams(ctx(stepParams: <String, Object?>{'mid': 30060}));
      expect(ps.firstWhere((p) => p.key == 'clearSec').def, 144);
      expect(ps.firstWhere((p) => p.key == 'jitterSec').def, 18);
      expect(ps.firstWhere((p) => p.key == 'hpPct').def, 90);
      expect(ps.firstWhere((p) => p.key == 'hpJitterPct').def, 5);
      // 144 秒落在 ≥100 秒档 → 法宝 2±1、妖王卡 1±1。
      expect(ps.firstWhere((p) => p.key == 'useMagicWeaponCnt').def, 2);
      expect(ps.firstWhere((p) => p.key == 'useMagicWeaponCntJitter').def, 1);
      expect(ps.firstWhere((p) => p.key == 'useBossCardCnt').def, 1);
      expect(ps.firstWhere((p) => p.key == 'useBossCardCntJitter').def, 1);
    });

    test('dungeonRunParams：30 秒玩法图 → 法宝 1±0、妖王卡 0±1', () {
      final ps = dungeonRunParams(ctx(stepParams: <String, Object?>{'mid': 300101}));
      expect(ps.firstWhere((p) => p.key == 'clearSec').def, 30);
      expect(ps.firstWhere((p) => p.key == 'useMagicWeaponCnt').def, 1);
      expect(ps.firstWhere((p) => p.key == 'useMagicWeaponCntJitter').def, 0);
      expect(ps.firstWhere((p) => p.key == 'useBossCardCnt').def, 0);
      expect(ps.firstWhere((p) => p.key == 'useBossCardCntJitter').def, 1);
    });

    test('dungeonRunParams：剩余各项都带问号说明（道具消耗也说清字段含义）', () {
      final ps = dungeonRunParams(ctx());
      final byKey = <String, TaskParam>{for (final p in ps) p.key: p};
      // 除这些之外，其余每一项都要有问号内容（用户 2026-10-15：所有选项都加问号提示）。
      // 「刷图次数」2026-10-25 起也有了（说明"默认 = 今天还剩几次"），一并覆盖。
      for (final k in <String>[
        'clearSec',
        'jitterSec',
        'intervalSec',
        'sweep',
        'hidden',
        'bossPct',
        'hpPct',
        'hpJitterPct',
        'consumptions',
      ]) {
        expect(byKey[k]?.hint, isNotEmpty, reason: '$k 要有问号说明');
      }
      final hint = byKey['consumptions']!.hint;
      expect(hint, contains('道具'));
      expect(hint, contains('时间%'));
      expect(hint, contains('时间抖动'));
      // 数量抖动已删（2026-10-25：道具用完即进 CD，抖数量没意义）→ 文案里不该再有。
      expect(hint, isNot(contains('数量抖动')));
    });
  });

  // ==================================================================
  // 刷图时间 / 抖动：执行时现取现读（有星时按三星时间打折，无星时按玩法分组给一档）
  // ==================================================================

  group('刷图 run：默认等待跟着所选关卡的星级阈值走', () {
    Duration bigSleep(List<Duration> waits) => waits
        .where((d) => d.inMilliseconds > 200) // 排空轮询 0.15s 不算
        .fold<Duration>(Duration.zero, (a, b) => a + b);

    test('mid 30060（star_time=180）→ 没填参数时默认整轮等 144 秒', () async {
      final waits = <Duration>[];
      final calls = <(String, Object?)>[];
      final c = TaskContext(
        onRequest: (route, body) async {
          calls.add((route, body));
          if (route.endsWith('createSinglePlayerCopy')) {
            return <String, Object?>{'code': 200, 'rnd': 1, 'drops': <Object?>[]};
          }
          return <String, Object?>{'code': 200};
        },
        // 记录每段等待（不真等）。
        sleep: (d) async => waits.add(d),
        log: Logger()..minLevel = LogLevel.error,
        params: <String, Object?>{
          'mid': 30060, // DungeonGrade.star_time=180 → 默认 144
          'times': 1,
          'intervalSec': 0,
          // 抖动关掉，免得随机抽出来的总时长落在 144±18 里没法精确断言
          // （抖动默认值本身在 `dungeonFightDefaults` 的用例里钉死）。
          'jitterSec': 0,
          'consumptions': <Object?>[],
        },
        tables: tables,
      );
      final res = await DungeonRunTask().run(c);
      expect(res.ok, isTrue, reason: res.message);
      expect(bigSleep(waits).inSeconds, 144,
          reason: '该关 star_time=180 → 默认整轮 144 秒：$waits');
      final fin =
          calls.firstWhere((e) => e.$1.endsWith('finishSingleCopy')).$2! as Map;
      expect(fin['star'], 3);
      expect(fin['starInfo'], 7);
    });

    test('方案里存过 clearSec → 以存的为准（不被默认值覆盖）', () async {
      final waits = <Duration>[];
      final c = TaskContext(
        onRequest: (route, body) async => route.endsWith('createSinglePlayerCopy')
            ? <String, Object?>{'code': 200, 'rnd': 1, 'drops': <Object?>[]}
            : <String, Object?>{'code': 200},
        sleep: (d) async => waits.add(d),
        log: Logger()..minLevel = LogLevel.error,
        params: <String, Object?>{
          'mid': 30060, // 默认 144，但方案里存了 30 → 以 30 为准
          'times': 1,
          'intervalSec': 0,
          'clearSec': 30,
          'jitterSec': 0,
          'consumptions': <Object?>[],
        },
        tables: tables,
      );
      final res = await DungeonRunTask().run(c);
      expect(res.ok, isTrue, reason: res.message);
      expect(bigSleep(waits).inSeconds, 30, reason: '一整轮该等存的 30 秒：$waits');
    });
  });


  // ---------------------------------------------------------------- 今日次数收口（bug#7）
  //
  // 用户 2026-10-25：精英关今天只剩 1 次，方案里配着 2 次 —— 第 2 轮进本时服务端
  // 直接扣点券"买次数"。所以执行层必须在**发之前**按 `dailyCountMax − dailyCount` 收口。
  group('今日次数收口（剩几次就只跑几轮）', () {
    test('精英剩 1 次、方案配 2 次 → 只发 1 次进本', () async {
      final creates = <String>[];
      final c = TaskContext(
        onRequest: (route, body) async {
          if (route.endsWith('createSinglePlayerCopy')) creates.add(route);
          return <String, Object?>{'code': 200};
        },
        sleep: (d) async {},
        log: Logger()..minLevel = LogLevel.error,
        params: <String, Object?>{
          'mid': 30060, // 精英关：dailyCountMax = 2
          'times': 2,
          'intervalSec': 0,
          'clearSec': 1,
          'jitterSec': 0,
        },
        // 存档里已用 1 次 → 只剩 1 次
        daily: ctx(daily: <int, int>{30060: 1}),
        tables: tables,
      );
      final res = await DungeonRunTask().run(c);
      expect(res.ok, isTrue, reason: res.message);
      expect(creates, hasLength(1), reason: '只有 1 次免费次数 → 只允许进本 1 次');
      expect(res.message, contains('1 轮'));
    });

    test('今日已打满（剩 0 次）→ 一个包都不发', () async {
      var sent = 0;
      final c = TaskContext(
        onRequest: (route, body) async {
          sent++;
          return <String, Object?>{'code': 200};
        },
        sleep: (d) async {},
        log: Logger()..minLevel = LogLevel.error,
        params: <String, Object?>{'mid': 30060, 'times': 2, 'clearSec': 1},
        daily: ctx(daily: <int, int>{30060: 2}), // 2/2 已满
        tables: tables,
      );
      final res = await DungeonRunTask().run(c);
      expect(res.ok, isTrue, reason: res.message);
      expect(sent, 0, reason: '没次数了就不该发包（更不能花点券买）');
      expect(res.message, contains('今日次数已用完'));
    });

    test('普通关（哨兵 dailyCountMax）→ 不收口，照设定跑', () async {
      expect(dungeonDailyRemain(ctx(), 1), isNull, reason: '普通关不限次');
      expect(dungeonDailyRemain(ctx(daily: <int, int>{30060: 1}), 30060), 1);
      expect(dungeonDailyRemain(ctx(daily: <int, int>{30060: 2}), 30060), 0);
    });
  });

  // ---------------------------------------------------------------- 法宝次数（bug#3）
  group('法宝使用次数按文档默认档', () {
    test('144 秒 → 2±1；60 秒 → 1±1；30 秒 → 1±0；5 秒 → 1±0', () {
      expect(dungeonCombatDefaults(144).magicBase, 2);
      expect(dungeonCombatDefaults(144).magicJitter, 1);
      expect(dungeonCombatDefaults(60).magicBase, 1);
      expect(dungeonCombatDefaults(60).magicJitter, 1);
      expect(dungeonCombatDefaults(30).magicBase, 1);
      expect(dungeonCombatDefaults(30).magicJitter, 0);
      expect(dungeonCombatDefaults(5).magicBase, 1);
      expect(dungeonCombatDefaults(5).magicJitter, 0);
    });

    test('妖王卡沿用旧分档（没有可靠 CD，不猜）', () {
      expect(dungeonCombatDefaults(60).bossBase, 1);
      expect(dungeonCombatDefaults(5).bossBase, 0);
    });

    test('老方案存着 10±10 → 执行时按文档默认值归一化，绝不上报 10±10', () async {
      int? reported;
      final c = TaskContext(
        onRequest: (route, body) async {
          if (route.endsWith('finishSingleCopy') && body is Map) {
            reported = (body['useMagicWeaponCnt'] as num?)?.toInt();
          }
          return <String, Object?>{'code': 200};
        },
        sleep: (d) async {},
        log: Logger()..minLevel = LogLevel.error,
        params: <String, Object?>{
          'mid': 1,
          'times': 1,
          'intervalSec': 0,
          'clearSec': 5,
          'jitterSec': 0,
          'useMagicWeaponCnt': 10,
          'useMagicWeaponCntJitter': 10,
        },
        tables: tables,
      );
      final res = await DungeonRunTask().run(c);
      expect(res.ok, isTrue, reason: res.message);
      expect(reported, 1, reason: '5 秒落到文档默认 1±0，不能再出现 10±10');
    });
  });


}
