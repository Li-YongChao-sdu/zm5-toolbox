import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/core/logger.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/tasks/climb_high.dart';
import 'package:zm5/tasks/task.dart';

/// 登高采菊（重阳节活动 `Activity id=2066` / `FunctionOpen name=gameHighJump`）。
///
/// 官方链（`modules/gameHighJump/`）：`beginClimbHigh {}` →（客户端小游戏算出分数）
/// → `endClimbHigh {score}`。每天免费 `ClimbHigh.freeNum` 次
/// （剩余 = 上限 − `everyDaySetting.climbFreeNum`）。
void main() {
  // 配置表样本：V47.6 / cg1_20261012 的 `ClimbHigh` id=1
  final climbHigh = <String, Object?>{
    '1': <String, Object?>{
      'id': 1,
      'activityId': 2066,
      'freeNum': 3,
      'challengeAgainTicket': 100,
      'itemId': 50511037, // 黄菊
      'perItem':
          '0,0;10,1;20,2;30,3;40,4;50,5;60,6;70,7;80,8;90,9;100,10;99999999,10',
      'jumpHigh': 150,
      'hightDistance': 120,
      'distanceMin': 60,
      'distanceMax': 500,
    },
  };

  group('背包满判定（两种真服表现）', () {
    test('认文案（endClimbHigh = code 500 + 道具背包空间不足）', () {
      expect(
        isBagFullError(<String, Object?>{
          'code': 500,
          'error': '道具背包空间不足',
        }),
        isTrue,
      );
    });

    test('认 code 201（刷图 syncDropInfo 领取被拒）', () {
      expect(isBagFullError(<String, Object?>{'code': 201, 'error': '背包已满'}),
          isTrue);
    });

    test('正常回包 / 别的错 → 不算背包满', () {
      expect(isBagFullError(<String, Object?>{'code': 200}), isFalse);
      expect(isBagFullError(null), isFalse);
      expect(
        isBagFullError(<String, Object?>{'code': 500, 'error': '次数已用完'}),
        isFalse,
      );
    });
  });

  group('分数 → 道具数量（复刻官方 Unify.perItem）', () {
    test('取最后一个「阈值 ≤ 分数」的档位', () {
      const s = '0,0;10,1;100,10;99999999,10';
      expect(climbHighItemCount(s, 0), 0);
      expect(climbHighItemCount(s, 9), 0);
      expect(climbHighItemCount(s, 10), 1);
      expect(climbHighItemCount(s, 45), 1); // 只有 10 那档达标
      expect(climbHighItemCount(s, 100), 10);
      expect(climbHighItemCount(s, 5000), 10); // 顶档兜底
    });

    test('串坏了 / 空表 → 0（不猜）', () {
      expect(climbHighItemCount('', 100), 0);
      expect(climbHighItemCount(null, 100), 0);
      expect(climbHighItemCount('乱写', 100), 0);
    });
  });

  group('免费次数（配置上限 − 存档已用）', () {
    test('正常扣减', () {
      expect(climbHighFreeLeft(freeNum: 3, used: 0), 3);
      expect(climbHighFreeLeft(freeNum: 3, used: 2), 1);
    });

    test('已用超过上限 → 0（不为负）', () {
      expect(climbHighFreeLeft(freeNum: 3, used: 5), 0);
    });

    test('实际轮数 = min(设定次数, 剩余免费)：**绝不碰点券那条**', () {
      expect(climbHighRounds(freeNum: 3, used: 0, want: 3), 3);
      expect(climbHighRounds(freeNum: 3, used: 2, want: 3), 1);
      expect(climbHighRounds(freeNum: 3, used: 0, want: 1), 1);
      expect(climbHighRounds(freeNum: 3, used: 3, want: 3), 0);
    });
  });

  group('任务元信息', () {
    final info = ClimbHighTask().info;

    test('是活动任务：挂 activityId + 功能解锁名', () {
      expect(info.type, 'climb_high');
      expect(info.isActivity, isTrue);
      expect(info.activityId, 2066);
      expect(info.functionOpenName, 'gameHighJump');
    });

    test('路由只用免费两条，**不含**花点券那条', () {
      expect(info.routes, containsAll(<String>[
        'scene.activityHandler.beginClimbHigh',
        'scene.activityHandler.endClimbHigh',
      ]));
      expect(info.routes,
          isNot(contains('scene.activityHandler.beginClimbHighWithTicket')));
    });

    test('可调参数：次数（默认 = min(上限 3, 今日剩余)）+ 单局时长 60 / 抖动 10', () {
      DailyContext withEveryDay(Map<String, Object?> everyDay) => DailyContext(
            slot: SlotInfo(index: 0),
            serverTime: DateTime(2026, 10, 13),
            catalog: FunctionOpenCatalog(),
            questMap: const <int, dynamic>{},
            passedLevels: null,
            monthCardData: null,
            liveness: 0,
            everyDay: everyDay,
            tables: (t) => t == 'ClimbHigh' ? climbHigh : null,
          );

      final defs = <String, Object?>{
        for (final p in info.paramsFor!(withEveryDay(const <String, Object?>{})))
          p.key: p.def,
      };
      expect(defs.keys.toSet(), <String>{'times', 'clearSec', 'jitterSec'});
      expect(defs['times'], 3, reason: '没打过 → 剩余 3');
      expect(defs['clearSec'], 60);
      expect(defs['jitterSec'], 10);

      final defs2 = <String, Object?>{
        for (final p in info.paramsFor!(withEveryDay(const <String, Object?>{'climbFreeNum': 2})))
          p.key: p.def,
      };
      expect(defs2['times'], 1, reason: '已用 2 → 剩余 1');
    });
  });

  group('执行', () {
    DailyContext daily(Map<String, Object?> everyDay) => DailyContext(
          slot: SlotInfo(index: 0),
          serverTime: DateTime(2026, 10, 13),
          catalog: FunctionOpenCatalog(),
          questMap: const {},
          passedLevels: null,
          monthCardData: null,
          liveness: 0,
          vipLevel: 0,
          everyDay: everyDay,
          tables: (t) => t == 'ClimbHigh' ? climbHigh : null,
        );

    Future<(TaskResult, List<(String, Object?)>)> run({
      Map<String, Object?> everyDay = const {},
      Map<String, Object?> params = const {},
      Object? Function(String table)? tables,
      bool beginOk = true,
      Object? endResp,
      List<Duration>? waits,
      Logger? log,
      String? Function(String propId)? itemName,
      /// 注入随机源（固定种子 → 单局时长 / 分数可复现）。不传 = `Random(42)`。
      Random? rng,
    }) async {
      final calls = <(String, Object?)>[];
      var round = 0;
      final ctx = TaskContext(
        onRequest: (route, body) async {
          calls.add((route, body));
          if (route.endsWith('beginClimbHigh')) {
            if (!beginOk) return <String, Object?>{'code': 500, 'msg': '次数已用完'};
            // 官方 `EveryDaySetting.initData(回包)`：begin 回包带最新已用次数。
            round++;
            return <String, Object?>{
              'code': 200,
              'everyDaySetting': <String, Object?>{'climbFreeNum': round},
            };
          }
          if (endResp != null) return endResp;
          return <String, Object?>{
            'code': 200,
            'give': <String, Object?>{'50511037': 10},
          };
        },
        // 等待接缝：测试**不真等**，把「等了多少」记下来断言。
        sleep: (d) async {
          waits?.add(d);
        },
        log: log ?? (Logger()..minLevel = LogLevel.error),
        daily: daily(everyDay),
        tables: tables ?? (t) => t == 'ClimbHigh' ? climbHigh : null,
        itemName: itemName,
        // 单局时长 / 抖动是**任务参数**；不传 → 默认档（登高采菊 60±10）。
        rng: rng ?? Random(42),
        params: params,
      );
      final res = await ClimbHighTask().run(ctx);
      return (res, calls);
    }

    test('免费 3 次 → 3 轮 begin+end，分数为随机 110±5（105~115）', () async {
      final (res, calls) = await run();
      expect(calls.where((c) => c.$1.endsWith('beginClimbHigh')), hasLength(3));
      expect(calls.where((c) => c.$1.endsWith('endClimbHigh')), hasLength(3));
      final scores = <int>[
        for (final c in calls.where((c) => c.$1.endsWith('endClimbHigh')))
          (c.$2 as Map)['score'] as int,
      ];
      // 用户 2026-10-15：分数上限不是 100（100 只是奖励上限），每轮随机 110±5。
      // 注入 `Random(42)` → 3 轮分数可复现且互不相同：[111, 107, 112]。
      expect(scores, <int>[111, 107, 112]);
      for (final s in scores) {
        expect(s, inInclusiveRange(105, 115));
      }
      expect(res.ok, isTrue, reason: res.message);
    });

    test('每轮结算行带上本轮的随机分数（中间轮也看得见）', () async {
      // 每一轮的"结算"行现在写在**那条瞬时行**上（整趟只在结束时定稿一次 ——
      // 用户 2026-10-20）→ 断言要看**流**（含进行中），不是 `recent()`（只留定稿）。
      final log = Logger()..minLevel = LogLevel.debug;
      final msgs = <String>[];
      final sub = log.stream.listen((r) => msgs.add(r.message));
      final (res, calls) = await run(
        log: log,
        params: const <String, Object?>{'times': 2},
      );
      await pumpEventQueue();
      await sub.cancel();
      await log.close();
      expect(res.ok, isTrue, reason: res.message);
      final scores = <int>[
        for (final c in calls.where((c) => c.$1.endsWith('endClimbHigh')))
          (c.$2 as Map)['score'] as int,
      ];
      expect(scores, hasLength(2));
      for (final s in scores) {
        expect(
          msgs.any((m) => m.contains('结算 $s 分')),
          isTrue,
          reason: '打了 $s 分那一轮，阶段词要报出本轮分数（不能只在结尾汇总一次）',
        );
      }
    });

    test('结尾那行不再报分数（各轮分数已在「结算」行里说过）', () async {
      final log = Logger()..minLevel = LogLevel.debug;
      final msgs = <String>[];
      final sub = log.stream.listen((r) => msgs.add(r.message));
      final (res, _) = await run(
        log: log,
        params: const <String, Object?>{'times': 2},
      );
      await pumpEventQueue();
      await sub.cancel();
      await log.close();
      expect(res.ok, isTrue, reason: res.message);
      // 用户 2026-10-15：结尾只留「跑了几轮 + 领到什么」，不再拼一句「分数 N」。
      expect(res.message, isNot(contains('分数')),
          reason: '结尾那行的「分数 N」要去掉');
      expect(res.message, contains('登高采菊 2/2'));
      // 每轮阶段词里的本轮分数**照旧保留**（在瞬时行上，见上一条用例）。
      expect(
        msgs.any((m) => RegExp(r'结算 \d+ 分').hasMatch(m)),
        isTrue,
        reason: '每轮阶段词「结算 N 分」要保留',
      );
    });

    test('获得物只在结果行报一次（不再混进进度行）', () async {
      // 真服 `endClimbHigh` 回包 `give item/101022013 ×10`（黄菊）。
      // 用户 2026-11-12：掉落/获得**只进结果行**，进度行只报轮次与阶段；
      // 运行中的「结算行」可以实时显示已经攒到的获得（那是它的职责）。
      final log = Logger()..minLevel = LogLevel.debug;
      final events = <LogRecord>[];
      final sub = log.stream.listen(events.add);
      final (res, _) = await run(
        log: log,
        itemName: (id) => id == '101022013' ? '黄菊' : null,
        endResp: <String, Object?>{
          'code': 200,
          'give': <Object?>[
            <String, Object?>{'type': 'item', 'subType': '101022013', 'count': 10},
          ],
        },
        params: const <String, Object?>{'times': 1},
      );
      await pumpEventQueue();
      await sub.cancel();
      await log.close();
      expect(res.ok, isTrue, reason: res.message);
      // 进度行里不出现掉落（结算行可以，见下）。
      final progressMsgs = events
          .where((r) => r.isInProgress && !r.isSettle)
          .map((r) => r.message)
          .toList();
      expect(
        progressMsgs.any((m) => m.contains('获得 黄菊')),
        isFalse,
        reason: '掉落不掺进度行（统一由结果行汇总）',
      );
      expect(
        events.any((r) => r.isSettle && r.message.contains('获得 黄菊×10')),
        isTrue,
        reason: '结算行实时显示已经攒到的获得',
      );
      // 也不再有独立的单点「获得：」行。
      expect(
        events.where((r) => r.message.startsWith('获得：')).isEmpty,
        isTrue,
        reason: '获得物不在中途单点报到',
      );
      // 「获得」清单在结果行（✅）只报一次。
      expect(res.message, contains('黄菊×10'));
    });

    test('**全程不发**花点券那条路由', () async {
      final (_, calls) = await run();
      for (final c in calls) {
        expect(c.$1, isNot(contains('WithTicket')));
      }
    });

    test('存档里已用 3 次 → 一包都不发', () async {
      final (res, calls) = await run(
        everyDay: <String, Object?>{'climbFreeNum': 3},
      );
      expect(calls, isEmpty);
      expect(res.ok, isTrue);
    });

    test('次数参数调小 → 只跑那么多轮', () async {
      final (_, calls) = await run(params: const <String, Object?>{'times': 2});
      final ends = calls.where((c) => c.$1.endsWith('endClimbHigh')).toList();
      expect(ends, hasLength(2));
      // 分数不再是参数：每轮随机 110±5（105~115）。固定种子 → 首轮 = 111。
      expect((ends.first.$2 as Map)['score'], 111);
    });

    test('一局时长在 begin→结算之间（按 1 秒小步刷新）；两轮之间再隔 3 秒冷却', () async {
      final waits = <Duration>[];
      final (_, calls) = await run(
        waits: waits,
        params: const <String, Object?>{
          'times': 3,
          'clearSec': 20,
          'jitterSec': 0,
        },
      );
      expect(calls.where((c) => c.$1.endsWith('beginClimbHigh')), hasLength(3));
      // 单局的「时长」现按 **1 秒小步**等待（这样等待期间能刷"进行中"那行，
      // 又不引入后台定时器）—— 总时长不变，只是切成小步。
      expect(
        waits.where((d) => d == const Duration(seconds: 1)).length,
        20 * 3,
        reason: '每轮 begin→结算之间 20 秒，切成 20 个 1 秒小步',
      );
      expect(
        waits.where((d) => d == const Duration(seconds: 3)).length,
        2,
        reason: '轮与轮之间 3 秒开局冷却，最后一轮结算后不再等',
      );
      expect(
        waits.fold(Duration.zero, (a, b) => a + b),
        const Duration(seconds: 20 * 3 + 3 * 2),
        reason: '总等待 = 3 局 × 20 秒 + 2 次冷却 3 秒（时长**不在**轮间空等）',
      );
    });

    test('每轮抽一次抖动：参数 40±5 → 每轮单局时长 3 轮各抽一次（固定种子可复现）', () async {
      final waits = <Duration>[];
      final (res, _) = await run(
        waits: waits,
        params: const <String, Object?>{
          'times': 3,
          'clearSec': 40,
          'jitterSec': 5,
        },
      );
      expect(res.ok, isTrue, reason: res.message);
      // 单局按 1 秒小步等；把 1 秒小步按「3 秒冷却」切成每轮一段，各段秒数 = 各轮抽到的时长。
      final rounds = <int>[];
      var cur = 0;
      for (final d in waits) {
        if (d == const Duration(seconds: 1)) {
          cur++;
        } else {
          rounds.add(cur);
          cur = 0;
        }
      }
      rounds.add(cur);
      // `Random(42)` → 3 轮各抽一次、结果确定且互不相同：[36, 37, 37]。
      expect(rounds, <int>[36, 37, 37], reason: '每轮 = 40±5，各轮**独立**抽一次');
    });

    test('不传时长参数 → 用默认档「登高采菊」60±10（不再是 40 / 0）', () async {
      final waits = <Duration>[];
      final (res, _) = await run(
        waits: waits,
        params: const <String, Object?>{'times': 1},
      );
      expect(res.ok, isTrue, reason: res.message);
      // 固定种子 → 默认档 60±10 抽到 53 秒（不再回退 0 抖动）。
      expect(
        waits.where((d) => d == const Duration(seconds: 1)).length,
        53,
        reason: '默认档的登高采菊 = 60±10（不再回退 0 抖动）',
      );
    });

    test('每轮等待取任务参数 clearSec：3±0 → 每轮精确 3 秒', () async {
      final waits = <Duration>[];
      final (res, _) = await run(
        waits: waits,
        params: const <String, Object?>{
          'times': 2,
          'clearSec': 3,
          'jitterSec': 0,
        },
      );
      expect(res.ok, isTrue, reason: res.message);
      expect(
        waits.where((d) => d == const Duration(seconds: 1)).length,
        3 * 2,
        reason: '2 轮 × 每轮 3 秒（任务参数）',
      );
    });

    test('任务参数生效：同一档换一组值，下一次执行的等待随之变化', () async {
      final w1 = <Duration>[];
      final (r1, _) = await run(
        waits: w1,
        params: const <String, Object?>{
          'times': 1,
          'clearSec': 3,
          'jitterSec': 0,
        },
      );
      expect(r1.ok, isTrue, reason: r1.message);
      expect(w1.where((d) => d == const Duration(seconds: 1)).length, 3);

      final w2 = <Duration>[];
      final (r2, _) = await run(
        waits: w2,
        params: const <String, Object?>{
          'times': 1,
          'clearSec': 7,
          'jitterSec': 0,
        },
      );
      expect(r2.ok, isTrue, reason: r2.message);
      expect(
        w2.where((d) => d == const Duration(seconds: 1)).length,
        7,
        reason: '参数改成 7 秒后，下一次执行即按 7 秒等',
      );
    });

    test('每轮日志：开始行 → 进行中行（按秒刷新，可原地替换）→ 定稿行（含获得）', () async {
      final log = Logger()..minLevel = LogLevel.debug;
      final events = <LogRecord>[];
      final sub = log.stream.listen(events.add);
      final waits = <Duration>[];
      final (res, _) = await run(
        log: log,
        waits: waits,
        params: const <String, Object?>{
          'times': 1,
          'clearSec': 3,
          'jitterSec': 0,
        },
        itemName: (id) => id == '101022013' ? '黄菊' : null,
        endResp: <String, Object?>{
          'code': 200,
          'give': <Object?>[
            <String, Object?>{'type': 'item', 'subType': '101022013', 'count': 1},
          ],
        },
      );
      await pumpEventQueue();
      expect(res.ok, isTrue, reason: res.message);

      // 单局 3 秒 → 3 个 1 秒小步。
      expect(waits.where((d) => d == const Duration(seconds: 1)).length, 3);

      final msgs = events.map((r) => r.message).toList();
      final startIdx = msgs.indexWhere((m) => m.contains('第 1/1 轮 开始'));
      final tickIdx =
          msgs.indexWhere((m) => m.contains('打图中') && m.contains('0:02/0:03'));
      final doneIdx =
          msgs.indexWhere((m) => RegExp(r'结算 \d+ 分').hasMatch(m));

      expect(startIdx, isNonNegative, reason: '开跑前先报一条"正在执行第几次"');
      expect(tickIdx, greaterThan(startIdx), reason: '等待期间有"进行中"迹象');
      expect(doneIdx, greaterThan(tickIdx), reason: '结束后阶段词变「结算 N 分」');

      expect(events[startIdx].isInProgress, isFalse, reason: '开始行是普通行');
      expect(events[tickIdx].isInProgress, isTrue, reason: '进行中行按 id 原地刷新');
      // **整趟只收尾一次**：发一条 `ended` 记录让 UI 删掉瞬时行（只留结果行）。
      final ended =
          events.where((r) => r.ended && r.live == LiveKind.progress).toList();
      expect(ended, hasLength(1), reason: '整趟只收尾一条（不再逐轮定稿）');
      expect(ended.first.progressId, isNotNull);
      await sub.cancel();
      await log.close();
    });

    test('begin 被服务端拒（次数没了）→ 不空转后续轮次', () async {
      final (res, calls) = await run(beginOk: false);
      expect(calls.where((c) => c.$1.endsWith('beginClimbHigh')), hasLength(1));
      expect(calls.where((c) => c.$1.endsWith('endClimbHigh')), isEmpty);
      expect(res.ok, isFalse, reason: res.message);
    });

    test('缺 ClimbHigh 配置表 → 失败，不猜上限', () async {
      final (res, calls) = await run(tables: (_) => null);
      expect(res.ok, isFalse);
      expect(calls, isEmpty);
    });

    // 真服事故 2026-10-13 17:07（账号 test / 档0）：背包满 → endClimbHigh
    // `道具背包空间不足`，我们**照样把 3 次免费全烧光**、0 收益。
    // 现在由**公共层漏斗**（`TaskContext.aborted`）中止，任务里没有背包特判。
    group('背包满：公共层中止（2026-10-13 事故）', () {
      final bagFullResp = <String, Object?>{
        'code': 500,
        'error': '道具背包空间不足',
      };

      test('第 1 轮背包满 → 公共层中止，剩下 2 次不烧', () async {
        final (res, calls) = await run(endResp: bagFullResp);
        expect(calls.where((c) => c.$1.endsWith('beginClimbHigh')), hasLength(1),
            reason: '背包不会自己腾出空位，重试只是白烧次数');
        expect(calls.where((c) => c.$1.endsWith('endClimbHigh')), hasLength(1));
        expect(res.ok, isFalse);
        expect(res.message, contains('背包'));
        expect(res.message, contains('2'), reason: '要说明白还剩几次没消耗');
      });

      test('**非背包**理由的结算失败 → 同样停手（不能接着烧下一轮）', () async {
        final (res, calls) = await run(
          endResp: <String, Object?>{'code': 500, 'error': '结算失败（别的理由）'},
        );
        expect(calls.where((c) => c.$1.endsWith('beginClimbHigh')), hasLength(1),
            reason: '结算已经失败过一次 = 白扣一次，再开局就是再白扣');
        expect(res.ok, isFalse, reason: res.message);
      });

      test('**任务里没有背包判定**（上层规则管）：拿不到背包也照跑', () async {
        final (res, calls) = await run();
        expect(calls.where((c) => c.$1.endsWith('endClimbHigh')), hasLength(3));
        expect(res.ok, isTrue, reason: res.message);
      });
    });
  });
}
