import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/core/logger.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/tasks/service/rules/star_maze.dart';
import 'package:zm5/tasks/star_maze.dart';
import 'package:zm5/tasks/star_maze_route.dart';
import 'package:zm5/tasks/task.dart';

/// 星斗幻境执行：以周计数为准——已领满直接成功、半途图接管、图打完才 reset；
/// 三章全通 → 领最高档 ×3；任何异常 → 一次都不领。
///
/// 回包形状按 `MazeDungeonManager` / `MazeDungeonGoToNodeCmd` / `EnterGatewayCmd`
/// 反编译源码构造（2026-10-25 探针同形）：`getMapData` 是 `{code, data:{map,event,
/// chapter,chapterPassed,pos,mazeItem,createTime,serverTime,career}}`，
/// `goto` 带 `event/param/pos/give/consume`，`finishDungeon` 带 `chapterPassed`，
/// 战斗结算后还要 `getRewardList → chooseReward`。
void main() {
  const props = <String, Object?>{
    '100': <String, Object?>{'id': 100, 'type': 2, 'name': '星币'},
    '101': <String, Object?>{'id': 101, 'type': 2, 'name': '体力'},
    '10001': <String, Object?>{'id': 10001, 'type': 3, 'lvMax': 4, 'career': 0, 'quality': 1, 'name': '魔石'},
    '10042': <String, Object?>{'id': 10042, 'type': 3, 'lvMax': 99, 'career': 0, 'quality': 4, 'name': '白虎圣器'},
    '10025': <String, Object?>{'id': 10025, 'type': 3, 'lvMax': 1, 'career': 0, 'quality': 1, 'name': '欧鳇手镯'},
    '1000': <String, Object?>{'id': 1000, 'type': 4, 'lvMax': 0, 'name': '状态'},
    '5001': <String, Object?>{'id': 5001, 'type': 5, 'lvMax': 0, 'number': 10, 'name': '馒头'},
    '6001': <String, Object?>{'id': 6001, 'type': 5, 'lvMax': 0, 'number': -10, 'name': '扣体力'},
  };
  const deploy = <String, Object?>{
    '1': <String, Object?>{
      'RewardMax': 3,
      'mazeReward': '5094;5137;5270',
      'deleteProp': '101,5',
      'initialize': '100,100;101,100',
      'resetTime': 180,
      'roleLevel': 50,
    },
    '2': <String, Object?>{'roleLevel': 60},
    '3': <String, Object?>{'roleLevel': 70},
  };
  const eventTable = <String, Object?>{
    '1024': <String, Object?>{
      'textNum': 3,
      'reward_1': 50261,
      'reward_2': 0,
      'reward_3': 50263,
    },
  };
  const rewardTable = <String, Object?>{
    '50261': <String, Object?>{'public_reward': '6001'},
    '50263': <String, Object?>{'public_reward': '10024;10025;10026'},
  };

  Object? Function(String) tables({
    Map<String, Object?> goods = const <String, Object?>{},
  }) =>
      (t) => switch (t) {
            'MazeDeploy' => deploy,
            'MazeProp' => props,
            'MazeEvent' => eventTable,
            'MazeReward' => rewardTable,
            'MazeGoods' => goods,
            _ => null,
          };

  DailyContext daily({
    Map<String, Object?> everyWeek = const <String, Object?>{},
    Object? Function(String)? tableSet,
  }) =>
      DailyContext(
        slot: SlotInfo(index: 0, roleLevel: 100),
        serverTime: DateTime(2026, 10, 26),
        catalog: FunctionOpenCatalog(),
        questMap: const {},
        passedLevels: const {},
        monthCardData: null,
        liveness: 0,
        tables: tableSet ?? tables(),
        everyWeek: everyWeek,
      );

  group('配置 / 周额度', () {
    test('MazeDeploy：RewardMax / 三档 / 每格体力 / 固定属性等级', () {
      final cfg = starMazeDeployOf(tables())!;
      expect(cfg.rewardMax, 3);
      expect(cfg.rewardIds, <int>[5094, 5137, 5270]);
      expect(cfg.topRewardId, 5270);
      expect(cfg.stepCost, 5);
      expect(cfg.initialize, <int, int>{100: 100, 101: 100});
      expect(cfg.roleLevels, <int>[50, 60, 70]);
      expect(starMazeDeployOf((t) => null), isNull);
    });

    test('周额度 = min(3, mazeCnt) − rewardMazeCnt，库存单列', () {
      final cfg = starMazeDeployOf(tables())!;
      final q = starMazeWeeklyOf(<String, dynamic>{
        'mazeCnt': 3,
        'rewardMazeCnt': 1,
        'mazeReward': <String, Object?>{'5270': 2},
      }, cfg);
      expect(q.mazeCnt, 3);
      expect(q.rewardMazeCnt, 1);
      expect(q.remaining, 2);
      expect(q.stock, 2);
    });

    test('服务端省略零值：缺字段按 0，不返回 null', () {
      final cfg = starMazeDeployOf(tables())!;
      final q0 = starMazeWeeklyOf(null, cfg);
      expect(q0.mazeCnt, 0);
      expect(q0.rewardMazeCnt, 0);
      expect(q0.remaining, 0);
      expect(q0.stock, isNull);
      final q1 = starMazeWeeklyOf(<String, dynamic>{}, cfg);
      expect(q1.remaining, 0);
    });

    test('战斗时长 20±5 落在区间内', () {
      for (final r in <double>[0, 0.25, 0.5, 0.75, 0.99]) {
        final sec = starMazeBattleSeconds(20, 5, r);
        expect(sec, inInclusiveRange(15, 25));
      }
      expect(starMazeBattleSeconds(20, 0, 0.9), 20);
    });
  });

  group('执行', () {
    test('三章全通 → 只领最高档 5270 ×3（免费接口）', () async {
      final fake = _FakeMaze();
      final res = await const StarMazeTask().run(TaskContext(
        onRequest: (route, body) async => fake.handle(route, body),
        log: Logger()..minLevel = LogLevel.error,
        tables: tables(),
        params: const <String, Object?>{
          'battleSec': 20,
          'battleJitterSec': 0,
          'intervalSec': 0,
        },
        daily: daily(),
        rng: Random(7),
        sleep: (Duration d) async {},
      ));
      expect(res.ok, isTrue, reason: res.message);
      expect(res.message, contains('领最高档 ×3'));
      expect(res.message, contains('白虎圣器'),
          reason: '获得物要报 MazeProp 里的名字，不报裸 id');
      expect(fake.chapter, 3);
      expect(fake.claims, 3);
      expect(fake.claimBodies, everyElement(<String, Object?>{
        'type': 0,
        'rewardId': 5270,
      }));
      expect(fake.gotos.length, 6, reason: '每章 2 步 × 3 章');
      expect(fake.chooseIndexes, everyElement(1),
          reason: '候选 [魔石, 白虎圣器] → 选白虎圣器（下标 1）');
      expect(fake.finishTimes, everyElement(20));
      expect(fake.finishWins, everyElement(true));
    });

    test('中途战斗被拒 → 全体中止，一次领奖都不发', () async {
      final fake = _FakeMaze(failChapter: 2);
      final res = await const StarMazeTask().run(TaskContext(
        onRequest: (route, body) async => fake.handle(route, body),
        log: Logger()..minLevel = LogLevel.error,
        tables: tables(),
        params: const <String, Object?>{'battleSec': 1, 'intervalSec': 0},
        daily: daily(),
        rng: Random(1),
        sleep: (Duration d) async {},
      ));
      expect(res.ok, isFalse);
      expect(res.message, contains('不发任何领奖'));
      expect(fake.claims, 0);
      expect(fake.claimBodies, isEmpty);
    });

    test('半途接手：第 2 章站在 (0,1) → 直接打妖王，三章全通后照领', () async {
      final fake = _FakeMaze(startChapter: 2, startPos: const StarMazeNode(0, 1));
      final res = await const StarMazeTask().run(TaskContext(
        onRequest: (route, body) async => fake.handle(route, body),
        log: Logger()..minLevel = LogLevel.error,
        tables: tables(),
        params: const <String, Object?>{'battleSec': 1, 'intervalSec': 0},
        daily: daily(
          everyWeek: <String, Object?>{
            'mazeCnt': 1,
            'rewardMazeCnt': 0,
            'mazeReward': <String, Object?>{'5270': 3},
          },
        ),
        rng: Random(2),
        sleep: (Duration d) async {},
      ));
      expect(res.ok, isTrue, reason: res.message);
      expect(fake.firstGoto, <String, Object?>{'x': 1, 'y': 0});
      expect(fake.claims, 3);
    });

    test('问号节点按选项奖励挑「加伤害最多」的（1024 → 第 3 项）', () async {
      final fake = _FakeMaze(quiz: true);
      final res = await const StarMazeTask().run(TaskContext(
        onRequest: (route, body) async => fake.handle(route, body),
        log: Logger()..minLevel = LogLevel.error,
        tables: tables(),
        params: const <String, Object?>{'battleSec': 1, 'intervalSec': 0},
        daily: daily(
          everyWeek: <String, Object?>{
            'mazeCnt': 1,
            'rewardMazeCnt': 0,
            'mazeReward': <String, Object?>{'5270': 3},
          },
        ),
        rng: Random(3),
        sleep: (Duration d) async {},
      ));
      expect(res.ok, isTrue, reason: res.message);
      expect(fake.optionIndexes, <int>[3, 3, 3]);
    });

    test('商店按优先级买：先 S 档，再 D 档；E 档不买', () async {
      final goods = <String, Object?>{
        '10001': <String, Object?>{'id': 10001, 'price': 30, 'max': 5},
        '10025': <String, Object?>{'id': 10025, 'price': 100, 'max': 1},
        '10042': <String, Object?>{'id': 10042, 'price': 900, 'max': 1},
        '1000': <String, Object?>{'id': 1000, 'price': 10, 'max': 5},
      };
      final fake = _FakeMaze(shop: true);
      final res = await const StarMazeTask().run(TaskContext(
        onRequest: (route, body) async => fake.handle(route, body),
        log: Logger()..minLevel = LogLevel.error,
        tables: tables(goods: goods),
        params: const <String, Object?>{'battleSec': 1, 'intervalSec': 0},
        daily: daily(
          everyWeek: <String, Object?>{
            'mazeCnt': 1,
            'rewardMazeCnt': 0,
            'mazeReward': <String, Object?>{'5270': 3},
          },
        ),
        rng: Random(4),
        sleep: (Duration d) async {},
      ));
      expect(res.ok, isTrue, reason: res.message);
      // 第 1 章：10025（S，100 星币）→ 10001（D，30 星币）；
      // 之后 10025 已到手（lvMax=1）不再买，10042 买不起，1000 是 E 档不买。
      expect(fake.buyIndexes, <int>[1, 0, 0, 0]);
    });

    test('满级道具不再选：10025 已满级 → 改选后面能叠级的 D 档', () async {
      final fake = _FakeMaze(
        rewardList: const <int>[10025, 10001],
        ownFirstReward: true,
      );
      final res = await const StarMazeTask().run(TaskContext(
        onRequest: (route, body) async => fake.handle(route, body),
        log: Logger()..minLevel = LogLevel.error,
        tables: tables(),
        params: const <String, Object?>{'battleSec': 1, 'intervalSec': 0},
        daily: daily(
          everyWeek: <String, Object?>{
            'mazeCnt': 1,
            'rewardMazeCnt': 0,
            'mazeReward': <String, Object?>{'5270': 3},
          },
        ),
        rng: Random(5),
        sleep: (Duration d) async {},
      ));
      expect(res.ok, isTrue, reason: res.message);
      // 前 4 次选能叠的攻击魔石（下标 1）；叠到 lvMax=4 后两个都满级，
      // 按协议仍选第 0 个推进节点。
      expect(fake.chooseIndexes, <int>[1, 1, 1, 1, 0, 0]);
    });

    test('本周免费次数已用完 → 不跑图、不发领奖包', () async {
      final fake = _FakeMaze(claimed: 3);
      final res = await const StarMazeTask().run(TaskContext(
        onRequest: (route, body) async => fake.handle(route, body),
        log: Logger()..minLevel = LogLevel.error,
        tables: tables(),
        params: const <String, Object?>{'battleSec': 1, 'intervalSec': 0},
        daily: daily(
          everyWeek: <String, Object?>{
            'mazeCnt': 3,
            'rewardMazeCnt': 3,
            'mazeReward': <String, Object?>{'5270': 0},
          },
        ),
        rng: Random(6),
        sleep: (Duration d) async {},
      ));
      expect(res.ok, isTrue, reason: res.message);
      expect(fake.claims, 0);
      expect(fake.gotos, isEmpty);
    });

    test('图已打完但额度没满（三章 chapterPassed）→ reset 后全通，领最高档 ×3', () async {
      final fake = _FakeMaze(startChapter: 3, finished: true);
      final res = await const StarMazeTask().run(TaskContext(
        onRequest: (route, body) async => fake.handle(route, body),
        log: Logger()..minLevel = LogLevel.error,
        tables: tables(),
        params: const <String, Object?>{'battleSec': 1, 'intervalSec': 0},
        daily: daily(),
        rng: Random(8),
        sleep: (Duration d) async {},
      ));
      expect(res.ok, isTrue, reason: res.message);
      expect(fake.resets, 1, reason: '恰好重置一次');
      expect(fake.claims, 3);
      expect(res.message, contains('领最高档 ×3'));
    });

    test('半途图（含跨周）不 reset，接管续跑', () async {
      final fake = _FakeMaze(startChapter: 2, startPos: const StarMazeNode(0, 1));
      final res = await const StarMazeTask().run(TaskContext(
        onRequest: (route, body) async => fake.handle(route, body),
        log: Logger()..minLevel = LogLevel.error,
        tables: tables(),
        params: const <String, Object?>{'battleSec': 1, 'intervalSec': 0},
        daily: daily(
          everyWeek: <String, Object?>{
            'mazeCnt': 1,
            'rewardMazeCnt': 0,
            'mazeReward': <String, Object?>{'5270': 3},
          },
        ),
        rng: Random(9),
        sleep: (Duration d) async {},
      ));
      expect(res.ok, isTrue, reason: res.message);
      expect(fake.resets, 0);
      expect(fake.claims, 3);
    });

    test('reset 首次报冷却 → 等待后重试成功，照常全通领奖', () async {
      final fake = _FakeMaze(startChapter: 3, finished: true, resetCdOnce: true);
      final res = await const StarMazeTask().run(TaskContext(
        onRequest: (route, body) async => fake.handle(route, body),
        log: Logger()..minLevel = LogLevel.error,
        tables: tables(),
        params: const <String, Object?>{'battleSec': 1, 'intervalSec': 0},
        daily: daily(),
        rng: Random(10),
        sleep: (Duration d) async {},
      ));
      expect(res.ok, isTrue, reason: res.message);
      expect(fake.resets, 2, reason: '第一次 CD 被拒，第二次成功');
      expect(fake.claims, 3);
    });

    test('新图冷却未到 → 先等满 createTime+resetCd，再发 nextChapter', () async {
      final fake = _FakeMaze(mapAgeSec: 0);
      var slept = Duration.zero;
      final atNextChapter = <Duration>[];
      final res = await const StarMazeTask().run(TaskContext(
        onRequest: (route, body) async {
          if (route == kStarMazeNextChapterRoute) atNextChapter.add(slept);
          return fake.handle(route, body);
        },
        log: Logger()..minLevel = LogLevel.error,
        tables: tables(),
        params: const <String, Object?>{'battleSec': 1, 'intervalSec': 0},
        daily: daily(),
        rng: Random(11),
        sleep: (Duration d) async {
          slept += d;
        },
      ));
      expect(res.ok, isTrue, reason: res.message);
      expect(fake.nextChapterCalls, 2);
      expect(atNextChapter, hasLength(2));
      expect(atNextChapter.first,
          greaterThanOrEqualTo(const Duration(seconds: 180)),
          reason: '第 1→2 章：先等满 180 秒地图冷却');
      expect(atNextChapter.last,
          greaterThanOrEqualTo(const Duration(seconds: 360)),
          reason: '第 2→3 章：假时钟不走，仍按同一张图的冷却再等一轮');
    });

    test('服务端仍报重置CD → 15 秒后重试成功，不影响全通领奖', () async {
      final fake = _FakeMaze(mapAgeSec: 200, nextChapterCdOnce: true);
      final res = await const StarMazeTask().run(TaskContext(
        onRequest: (route, body) async => fake.handle(route, body),
        log: Logger()..minLevel = LogLevel.error,
        tables: tables(),
        params: const <String, Object?>{'battleSec': 1, 'intervalSec': 0},
        daily: daily(),
        rng: Random(12),
        sleep: (Duration d) async {},
      ));
      expect(res.ok, isTrue, reason: res.message);
      expect(fake.nextChapterCalls, 3,
          reason: '第 1→2 章首次被拒 + 重试成功，之后第 2→3 章再发一次');
      expect(fake.claims, 3);
    });

    test('等冷却时用户停止 → 不再发 nextChapter', () async {
      final fake = _FakeMaze(mapAgeSec: 0);
      final res = await const StarMazeTask().run(TaskContext(
        onRequest: (route, body) async => fake.handle(route, body),
        log: Logger()..minLevel = LogLevel.error,
        tables: tables(),
        params: const <String, Object?>{'battleSec': 1, 'intervalSec': 0},
        daily: daily(),
        rng: Random(13),
        shouldStop: () => true,
        sleep: (Duration d) async {},
      ));
      expect(res.ok, isFalse);
      expect(fake.nextChapterCalls, 0, reason: '停止后不许再发进章包');
    });

    test('本周 3 次已领满 → 直接成功，不打图、不重复领奖', () async {
      final fake = _FakeMaze(claimed: 3);
      final res = await const StarMazeTask().run(TaskContext(
        onRequest: (route, body) async => fake.handle(route, body),
        log: Logger()..minLevel = LogLevel.error,
        tables: tables(),
        params: const <String, Object?>{'battleSec': 1, 'intervalSec': 0},
        daily: daily(
          everyWeek: <String, Object?>{
            'mazeCnt': 3,
            'rewardMazeCnt': 3,
            'mazeReward': <String, Object?>{'5270': 0},
          },
        ),
        rng: Random(11),
        sleep: (Duration d) async {},
      ));
      expect(res.ok, isTrue, reason: res.message);
      expect(res.message, contains('本周已领完'));
      expect(fake.resets, 0);
      expect(fake.claims, 0);
      expect(fake.gotos, isEmpty);
    });

    test('脚下格没结算（status=0）→ 重走这一格，不跳过', () async {
      final fake = _FakeMaze(unsettled: true);
      final res = await const StarMazeTask().run(TaskContext(
        onRequest: (route, body) async => fake.handle(route, body),
        log: Logger()..minLevel = LogLevel.error,
        tables: tables(),
        params: const <String, Object?>{'battleSec': 1, 'intervalSec': 0},
        daily: daily(),
        rng: Random(12),
        sleep: (Duration d) async {},
      ));
      expect(res.ok, isTrue, reason: res.message);
      expect(fake.firstGoto, <String, Object?>{'x': 0, 'y': 0},
          reason: '第一格重走，而不是从第 1 行起');
    });

    test('有可领次数 → 直接领最高档，不打图、不 reset', () async {
      final fake = _FakeMaze(claimed: 1)..mazeCnt = 3;
      final res = await const StarMazeTask().run(TaskContext(
        onRequest: (route, body) async => fake.handle(route, body),
        log: Logger()..minLevel = LogLevel.error,
        tables: tables(),
        params: const <String, Object?>{'battleSec': 1, 'intervalSec': 0},
        daily: daily(
          everyWeek: <String, Object?>{
            'mazeCnt': 3,
            'rewardMazeCnt': 1,
            'mazeReward': <String, Object?>{'5270': 2},
          },
        ),
        rng: Random(13),
        sleep: (Duration d) async {},
      ));
      expect(res.ok, isTrue, reason: res.message);
      expect(fake.claims, 2);
      expect(fake.resets, 0);
      expect(fake.gotos, isEmpty);
    });

    test('接管失败 → 自动 reset 从头打，最终全通领奖', () async {
      final fake = _FakeMaze(startChapter: 2, failTakeoverOnce: true);
      final res = await const StarMazeTask().run(TaskContext(
        onRequest: (route, body) async => fake.handle(route, body),
        log: Logger()..minLevel = LogLevel.error,
        tables: tables(),
        params: const <String, Object?>{'battleSec': 1, 'intervalSec': 0},
        daily: daily(),
        rng: Random(14),
        sleep: (Duration d) async {},
      ));
      expect(res.ok, isTrue, reason: res.message);
      expect(fake.resets, 1);
      expect(fake.claims, 3);
    });
  });

  group('六面', () {
    final rule = StarMazeRule();
    final info = DailyTaskInfo.fromTaskInfo(
      const StarMazeTask().info,
      rules: const <String>['starMaze'],
    );

    test('无等级门槛：低等级也放行（roleLevel 只是星斗大阵固定属性等级）', () {
      expect(rule.check(_ctxWithLevel(1, tables()), info), isNull);
      expect(rule.check(_ctxWithLevel(0, tables()), info), isNull);
    });

    test('本周 3 章都通关且领完 → 已完成；还有额度 → 未完成', () {
      final done = daily(
        everyWeek: <String, Object?>{
          'mazeCnt': 3,
          'rewardMazeCnt': 3,
          'mazeReward': <String, Object?>{'5270': 0},
        },
      );
      expect(rule.isCompleted(done, info), isTrue);
      expect(rule.inlineDetail(done, info), '本周已领');

      final canClaim = daily(
        everyWeek: <String, Object?>{
          'mazeCnt': 3,
          'rewardMazeCnt': 1,
          'mazeReward': <String, Object?>{'5270': 2},
        },
      );
      expect(rule.isCompleted(canClaim, info), isFalse);
      expect(rule.inlineDetail(canClaim, info), '可领 2 次');

      final notRun = daily(
        everyWeek: <String, Object?>{
          'mazeCnt': 0,
          'rewardMazeCnt': 0,
        },
      );
      expect(rule.isCompleted(notRun, info), isFalse);
      expect(rule.inlineDetail(notRun, info), '本周未通关');
    });
  });
}

DailyContext _ctxWithLevel(int level, Object? Function(String) tables) =>
    DailyContext(
      slot: SlotInfo(index: 0, roleLevel: level),
      serverTime: DateTime(2026, 10, 26),
      catalog: FunctionOpenCatalog(),
      questMap: const {},
      passedLevels: const {},
      monthCardData: null,
      liveness: 0,
      roleLevel: level,
      tables: tables,
    );

/// 假服务端：按官方回包形状推进三章（默认每章 2 行：途中格 + 妖王）。
class _FakeMaze {
  _FakeMaze({
    int startChapter = 1,
    this.startPos,
    this.failChapter = 0,
    this.quiz = false,
    this.shop = false,
    this.rewardList = const <int>[10001, 10042],
    this.ownFirstReward = false,
    this.finished = false,
    this.unsettled = false,
    this.resetCdOnce = false,
    this.failTakeoverOnce = false,
    this.nextChapterCdOnce = false,
    int mapAgeSec = 200,
    int claimed = 0,
  })  : chapter = startChapter,
        createTimeMs = DateTime.utc(2026, 10, 29, 6).millisecondsSinceEpoch -
            mapAgeSec * 1000,
        serverTimeMs = DateTime.utc(2026, 10, 29, 6).millisecondsSinceEpoch {
    rewardMazeCnt = claimed;
    if (ownFirstReward) owned[10025] = 1;
    if (startPos != null) {
      posRow = startPos!.row;
      posCol = startPos!.col;
    }
    if (finished) chapterPassed = true;
    if (unsettled) {
      posRow = 0;
      posCol = 0;
    }
  }

  final StarMazeNode? startPos;
  final int failChapter;
  final bool quiz;
  final bool shop;
  final List<int> rewardList;
  final bool ownFirstReward;
  final bool finished;
  final bool unsettled;
  final bool resetCdOnce;
  final bool failTakeoverOnce;
  final bool nextChapterCdOnce;

  int createTimeMs;
  int serverTimeMs;
  int resets = 0;
  int nextChapterCalls = 0;

  int chapter;
  int posRow = -1;
  int posCol = -1;
  bool chapterPassed = false;
  int mazeCnt = 0;
  int rewardMazeCnt = 0;
  int stamina = 100;
  int coins = 300;
  final Map<int, int> owned = <int, int>{};

  final List<String> routes = <String>[];
  final List<Map<String, Object?>> gotos = <Map<String, Object?>>[];
  final List<int> chooseIndexes = <int>[];
  final List<int> optionIndexes = <int>[];
  final List<int> buyIndexes = <int>[];
  final List<int> finishTimes = <int>[];
  final List<bool> finishWins = <bool>[];
  final List<Map<String, Object?>> claimBodies = <Map<String, Object?>>[];
  int claims = 0;
  Map<String, Object?>? firstGoto;

  Object? handle(String route, Object? body) {
    routes.add(route.split('.').last);
    switch (route) {
      case kStarMazeMapRoute:
        return _mapResp();
      case kStarMazeNextChapterRoute:
        nextChapterCalls++;
        if (nextChapterCdOnce && nextChapterCalls == 1) {
          return <String, Object?>{'code': 500, 'error': '重置CD中'};
        }
        chapter += 1;
        chapterPassed = false;
        posRow = -1;
        posCol = -1;
        return _mapResp();
      case kStarMazeResetRoute:
        if (resetCdOnce && resets == 0) {
          resets++;
          return <String, Object?>{'code': 500, 'error': '重置CD中'};
        }
        resets++;
        chapter = 1;
        chapterPassed = false;
        posRow = -1;
        posCol = -1;
        mazeCnt = 0;
        // 新图此刻生成，createTime 落在本周，后续不会再判旧图。
        createTimeMs = serverTimeMs;
        return _mapResp();
      case kStarMazeGotoRoute:
        final b = (body is Map ? body : const <String, Object?>{}).cast<String, Object?>();
        firstGoto ??= b;
        gotos.add(b);
        final row = (b['x'] as num).toInt();
        final col = (b['y'] as num).toInt();
        posRow = row;
        posCol = col;
        stamina -= 5;
        final type = row == 0 ? _row0Type : kMazeNodeBoss;
        final param = row == 0 ? _row0Param : 1601;
        return <String, Object?>{
          'code': 200,
          'event': type,
          'param': param,
          'pos': <String, Object?>{'x': row, 'y': col},
          'consume': <Object?>[
            <String, Object?>{'type': 'mazeProp', 'subType': 101, 'count': 5},
          ],
          'give': <Object?>[
            if (type == kMazeNodeHotSpring)
              <String, Object?>{'type': 'mazeProp', 'subType': 101, 'count': 25},
            if (ownFirstReward && row == 0)
              <String, Object?>{'type': 'mazeProp', 'subType': 10025, 'count': 1},
          ],
        };
      case kStarMazeEnterRoute:
        if (failTakeoverOnce && resets == 0) {
          return <String, Object?>{'code': 500, 'error': '战斗异常'};
        }
        if (failChapter > 0 && chapter == failChapter) {
          return <String, Object?>{'code': 500, 'error': '战斗异常'};
        }
        return <String, Object?>{'code': 200};
      case kStarMazeFinishRoute:
        final b = (body is Map ? body : const <String, Object?>{}).cast<String, Object?>();
        finishWins.add(b['win'] == true);
        finishTimes.add((b['time'] as num).toInt());
        final boss = posRow == 1;
        if (boss) {
          chapterPassed = true;
          mazeCnt = chapter;
        }
        return <String, Object?>{
          'code': 200,
          'chapterPassed': chapterPassed,
          'everyWeekSetting': <String, Object?>{
            'mazeCnt': mazeCnt,
            'rewardMazeCnt': rewardMazeCnt,
            'mazeReward': <String, Object?>{'5270': 3 - rewardMazeCnt},
          },
        };
      case kStarMazeRewardListRoute:
        return <String, Object?>{
          'code': 200,
          'rewardList': <Object?>[
            for (final id in rewardList)
              <String, Object?>{'subType': id},
          ],
        };
      case kStarMazeChooseRoute:
        final b = (body is Map ? body : const <String, Object?>{}).cast<String, Object?>();
        final idx = (b['index'] as num).toInt();
        chooseIndexes.add(idx);
        final id = rewardList[idx];
        owned[id] = (owned[id] ?? 0) + 1;
        return <String, Object?>{
          'code': 200,
          'give': <Object?>[
            <String, Object?>{'type': 'mazeProp', 'subType': id, 'count': 1},
          ],
        };
      case kStarMazeOptionRoute:
        final b = (body is Map ? body : const <String, Object?>{}).cast<String, Object?>();
        final idx = (b['index'] as num).toInt();
        optionIndexes.add(idx);
        return <String, Object?>{
          'code': 200,
          'give': <Object?>[
            if (idx == 3)
              <String, Object?>{'type': 'mazeProp', 'subType': 10025, 'count': 1},
          ],
        };
      case kStarMazeShopRoute:
        return <String, Object?>{
          'code': 200,
          'shop': <Object?>[
            <String, Object?>{'id': 10001, 'count': 0},
            <String, Object?>{'id': 10025, 'count': 0},
            <String, Object?>{'id': 10042, 'count': 0},
            <String, Object?>{'id': 1000, 'count': 0},
          ],
        };
      case kStarMazeBuyRoute:
        final b = (body is Map ? body : const <String, Object?>{}).cast<String, Object?>();
        final idx = (b['index'] as num).toInt();
        buyIndexes.add(idx);
        final id = <int>[10001, 10025, 10042, 1000][idx];
        coins -= <int>[30, 100, 900, 10][idx];
        return <String, Object?>{
          'code': 200,
          'give': <Object?>[
            <String, Object?>{'type': 'mazeProp', 'subType': id, 'count': 1},
          ],
        };
      case kStarMazeWeekRewardRoute:
        final b = (body is Map ? body : const <String, Object?>{}).cast<String, Object?>();
        claimBodies.add(b);
        claims++;
        rewardMazeCnt++;
        return <String, Object?>{
          'code': 200,
          'everyWeekSetting': <String, Object?>{
            'mazeCnt': mazeCnt,
            'rewardMazeCnt': rewardMazeCnt,
            'mazeReward': <String, Object?>{'5270': 3 - rewardMazeCnt},
          },
          'give': <Object?>[
            <String, Object?>{'type': 'item', 'subType': '101098001', 'count': 1},
          ],
        };
      default:
        return <String, Object?>{'code': 200};
    }
  }

  int get _row0Type {
    if (quiz) return kMazeNodeQuiz;
    if (shop) return kMazeNodeShop;
    return kMazeNodeBoxB;
  }

  int get _row0Param {
    if (quiz) return 1024;
    if (shop) return 1;
    return 601451;
  }

  Object? _mapResp() {
    final cells = (quiz || shop) ? 1 : 2;
    return <String, Object?>{
      'code': 200,
      'data': <String, Object?>{
        'map': <Object?>[
          <Object?>[
            for (var c = 0; c < cells; c++) <Object?>[0],
          ],
          <Object?>[<Object?>[], <Object?>[]],
        ],
        'event': <Object?>[
          <Object?>[
            for (var c = 0; c < cells; c++)
              if (c == 0)
                <Object?>[_row0Type, _row0Param]
              else
                <Object?>[kMazeNodeMonster, 101],
          ],
          <Object?>[
            <Object?>[kMazeNodeBoss, 1601],
            <Object?>[0, 0],
          ],
        ],
        'chapter': chapter,
        'chapterPassed': chapterPassed,
        'pos': posRow >= 0
            ? <String, Object?>{'x': posRow, 'y': posCol}
            : null,
        'mazeItem': <String, Object?>{
          '100': <String, Object?>{'id': '100', 'count': coins},
          '101': <String, Object?>{'id': '101', 'count': stamina},
        },
        'mazeBuff': <Object?>[],
        'posHistory': <Object?>[],
        'career': 8,
        'createTime': createTimeMs,
        'serverTime': serverTimeMs,
        // 脚下格没结算时 status=0；正常图由服务端按结算情况给 1。
        'status': unsettled ? 0 : (posRow >= 0 ? 1 : 0),
      },
    };
  }
}
