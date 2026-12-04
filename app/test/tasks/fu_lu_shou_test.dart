import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/core/logger.dart';
import 'package:zm5/core/util.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/tasks/fu_lu_shou.dart';
import 'package:zm5/tasks/service/rate_limit.dart';
import 'package:zm5/tasks/task.dart';

/// 福禄寿（福/禄/寿三关，`difficult==3`）。
///
/// 官方依据：`modules/fuLuShou/FuLuShouModule.as:139`
/// （上限 = `dailyCountMax + getCountByLevel(vipCountMax)`）、
/// `model/FuLuShouProxy.as:17-25`（`sweepBuffCopy {mid, passNum}`）、
/// `controllers/ExitBattleServerCmd.as:72-83`（`finishSingleCopy`）。
void main() {
  // 扫荡节奏器是**进程级**状态：每个用例从「本进程还没扫荡过、真时钟」开始，
  // 否则上一个用例留下的时刻会让这一条多等 3 秒（随机红）。
  setUp(sweepPacer.resetForTest);

  final common = <String, Object?>{
    '1': <String, Object?>{'fulushou': '200101;200201;200301'},
  };
  final dungeon = <String, Object?>{
    '200101': <String, Object?>{
      'id': 200101, 'name': '福禄寿—福星',
      'dailyCountMax': 1, 'vipCountMax': '0;0;0;1;1;1;1;1;1',
    },
    '200201': <String, Object?>{
      'id': 200201, 'name': '福禄寿—禄星',
      'dailyCountMax': 1, 'vipCountMax': '0;0;0;1;1;1;1;1;1',
    },
    '200301': <String, Object?>{
      'id': 200301, 'name': '福禄寿—寿星',
      'dailyCountMax': 1, 'vipCountMax': '0;0;0;1;1;1;1;1;1',
    },
  };

  Object? tables(String t) => switch (t) {
        'Common' => common,
        'Dungeon' => dungeon,
        'VIP' => <String, Object?>{
            '0': <String, Object?>{'flsSweep': 0},
            '3': <String, Object?>{'flsSweep': 1},
          },
        _ => null,
      };

  DailyContext daily({
    int vipLevel = 0,
    Map<int, int>? dungeonDaily = const <int, int>{},
    Map<int, int>? passedLevels = const <int, int>{},
  }) =>
      DailyContext(
        slot: SlotInfo(index: 0),
        serverTime: DateTime(2026, 10, 13),
        catalog: FunctionOpenCatalog(),
        questMap: const <int, dynamic>{},
        passedLevels: passedLevels,
        monthCardData: null,
        liveness: 0,
        vipLevel: vipLevel,
        dungeonDaily: dungeonDaily,
      );

  Future<(TaskResult, List<(String, Map)>)> run({
    /// 跑哪几关（0=福 / 1=禄 / 2=寿）；默认只跑福星。传三关 = 依次跑三个任务。
    List<int> levels = const <int>[0],
    int vipLevel = 0,
    Map<int, int>? dungeonDaily = const <int, int>{},
    Map<int, int>? passedLevels = const <int, int>{},
    Map<String, Object?> params = const <String, Object?>{},
    Object? Function(String)? tablesFn,
    bool sweepOk = true,
    /// 按顺序消费的速通回包（用于「先频繁、后成功」这类场景）；用尽后回到 [sweepOk]。
    List<Map<String, Object?>>? sweepReplies,
    bool createOk = true,
    bool finishOk = true,
    Logger? log,
    List<Duration>? waits,
    /// 注入随机源（固定种子 → `rnd` / 等待时长可复现）。不传 = `Random(42)`。
    Random? rng,
  }) async {
    final calls = <(String, Map)>[];
    var serverRnd = 0;
    var sweepSeen = 0;
    // 等待**一律走接缝**（不真等）：挑战分支现在会等「刷图时间 ± 抖动」，
    // 不注入的话默认 40 秒会把套件拖垮。传 [waits] 就把每段等待记进去断言。
    final recorded = waits ?? <Duration>[];
    // **扫荡节奏器**（进程级单例）：每个用例清掉「上次扫荡时刻」，并把时钟换成虚拟时间
    // —— 假 sleep 推进它 → 跨任务要补等多少秒完全确定，也不读真表。
    var virtualNow = DateTime(2026, 10, 25, 8);
    sweepPacer.resetForTest();
    sweepPacer.nowForTest = () => virtualNow;
    final ctx = TaskContext(
      onRequest: (route, body) async {
        final m = (body as Map).cast<String, Object?>();
        calls.add((route, m));
        if (route.endsWith('sweepBuffCopy')) {
          final replies = sweepReplies;
          if (replies != null && sweepSeen < replies.length) {
            return replies[sweepSeen++];
          }
          return sweepOk
              ? <String, Object?>{'code': 200, 'buffs': <Object?>[1, 2]}
              : <String, Object?>{'code': 500, 'error': '本周积分未达标'};
        }
        if (route.endsWith('createSinglePlayerCopy')) {
          if (!createOk) return <String, Object?>{'code': 500, 'error': '非法进入关卡'};
          serverRnd = 4321;
          return <String, Object?>{'code': 200, 'rnd': serverRnd};
        }
        if (route.endsWith('finishSingleCopy')) {
          if (!finishOk) return <String, Object?>{'code': 500, 'error': '结算失败'};
          return <String, Object?>{'code': 200, 'dungeon': <String, Object?>{'id': m['mid']}};
        }
        return <String, Object?>{'code': 200};
      },
      // 等待接缝：测试**不真等**，把「等了多少」记下来断言；同时推进虚拟时钟
      // （扫荡节奏器读它 → 跨任务补等多少秒可算死）。
      sleep: (d) async {
        recorded.add(d);
        virtualNow = virtualNow.add(d);
      },
      log: log ?? (Logger()..minLevel = LogLevel.error),
      daily: daily(
        vipLevel: vipLevel,
        dungeonDaily: dungeonDaily,
        passedLevels: passedLevels,
      ),
      tables: tablesFn ?? tables,
      params: params,
      rng: rng ?? Random(42),
    );
    var res = await FuLuShouTask(levels.first).run(ctx);
    for (final lv in levels.skip(1)) {
      res = await FuLuShouTask(lv).run(ctx);
    }
    return (res, calls);
  }

  group('配置读取（不硬编码）', () {
    test('三关 mid 从 Common.fulushou 读', () {
      expect(fuLuShouMids(common), <int>[200101, 200201, 200301]);
      expect(fuLuShouMids(<String, Object?>{
        '1': <String, Object?>{'fulushou': '1;2'},
      }), <int>[1, 2]);
      expect(fuLuShouMids(null), isNull);
    });

    test('免费上限 = dailyCountMax + vipCountMax[VIP]：VIP0/1/2 → 1，VIP3+ → 2', () {
      final row = fuLuShouDungeonRow(dungeon, 200101)!;
      expect(fuLuShouFreeMax(row, 0), 1);
      expect(fuLuShouFreeMax(row, 1), 1);
      expect(fuLuShouFreeMax(row, 2), 1);
      expect(fuLuShouFreeMax(row, 3), 2);
      expect(fuLuShouFreeMax(row, 8), 2);
    });

    test('VIP flsSweep：VIP0=0 / VIP3=1（决定有没有速通入口）', () {
      final vip = <String, Object?>{
        '0': <String, Object?>{'flsSweep': 0},
        '3': <String, Object?>{'flsSweep': 1},
      };
      expect(fuLuShouVipSweep(vip, 0), 0);
      expect(fuLuShouVipSweep(vip, 3), 1);
    });
  });

  group('执行：免费次数内、绝不花点券', () {
    test('VIP0（无速通权限）→ 三关各 1 次挑战（create+finish），不发扫荡', () async {
      final (res, calls) = await run(levels: const <int>[0, 1, 2], vipLevel: 0);
      expect(res.ok, isTrue, reason: res.message);
      expect(calls.where((c) => c.$1.endsWith('sweepBuffCopy')), isEmpty);
      expect(calls.where((c) => c.$1.endsWith('createSinglePlayerCopy')), hasLength(3));
      expect(calls.where((c) => c.$1.endsWith('finishSingleCopy')), hasLength(3));
    });

    test('VIP3 + 优先速通 → 直接用速通拿满（三关各 2 次 = 6），不进本', () async {
      final waits = <Duration>[];
      final (res, calls) =
          await run(levels: const <int>[0, 1, 2], vipLevel: 3, waits: waits);
      expect(res.ok, isTrue, reason: res.message);
      expect(calls.where((c) => c.$1.endsWith('sweepBuffCopy')), hasLength(6));
      expect(calls.where((c) => c.$1.endsWith('createSinglePlayerCopy')), isEmpty);
      // 扫荡 body = {mid, passNum}
      final first = calls.firstWhere((c) => c.$1.endsWith('sweepBuffCopy'));
      expect(first.$2['mid'], 200101);
      expect(first.$2.containsKey('passNum'), isTrue);
      // 扫荡不走进图：每关 2 轮 → 任务内第二轮等 3 秒下限（福/禄/寿各一次），
      // 跨任务第一发由 `SweepPacer` 补 3 秒（禄 / 寿各一次）→ 共 5 次。
      expect(waits, <Duration>[
        const Duration(seconds: 3),
        const Duration(seconds: 3),
        const Duration(seconds: 3),
        const Duration(seconds: 3),
        const Duration(seconds: 3),
      ]);
    });

    test('速通每轮用回包里的新 passNum（否则第二发会被当成重复请求）', () async {
      final (res, calls) = await run(
        levels: const <int>[0],
        vipLevel: 3,
        passedLevels: const <int, int>{200101: 5},
        sweepReplies: <Map<String, Object?>>[
          <String, Object?>{
            'code': 200,
            'buffs': <Object?>[1],
            'dungeon': <String, Object?>{'id': 200101, 'passNum': 6},
          },
          <String, Object?>{
            'code': 200,
            'buffs': <Object?>[2],
            'dungeon': <String, Object?>{'id': 200101, 'passNum': 7},
          },
        ],
      );
      expect(res.ok, isTrue, reason: res.message);
      final sweeps = calls.where((c) => c.$1.endsWith('sweepBuffCopy')).toList();
      expect(sweeps.map((c) => c.$2['passNum']).toList(), <Object?>[5, 6]);
    });

    test('优先速通关掉 → VIP3 也走挑战', () async {
      final (res, calls) = await run(
        levels: const <int>[0, 1, 2],
        vipLevel: 3,
        params: const <String, Object?>{'sweepFirst': false},
      );
      expect(res.ok, isTrue, reason: res.message);
      expect(calls.where((c) => c.$1.endsWith('sweepBuffCopy')), isEmpty);
      expect(calls.where((c) => c.$1.endsWith('createSinglePlayerCopy')), hasLength(6));
    });

    test('免费次数已用满 → 一包都不发（不花点券）', () async {
      final (res, calls) = await run(
        levels: const <int>[0, 1, 2],
        dungeonDaily: const <int, int>{
          200101: 1,
          200201: 1,
          200301: 1,
        },
      );
      expect(calls, isEmpty);
      expect(res.ok, isTrue);
    });

    test('create body 与官方同构：带 costGem: 0（CreateBattleServerCmd.as:152-156）', () async {
      final (_, calls) = await run(vipLevel: 0);
      final create = calls.firstWhere((c) => c.$1.endsWith('createSinglePlayerCopy'));
      expect(create.$2['mid'], 200101);
      expect(create.$2['costGem'], 0);
      expect(create.$2.containsKey('rnd'), isTrue);
    });

    test('finish body：win=1 / star=3 / sceneBuffScore 在 110~130 / 连击走参数 / rnd=ServerRand^MyRand',
        () async {
      final (_, calls) = await run();
      final create = calls.firstWhere((c) => c.$1.endsWith('createSinglePlayerCopy'));
      final myRand = asInt(create.$2['rnd']);
      // `CreateBattleServerCmd.as:152-156` 的 `rnd = 1..10000` 随机；固定种子 → 首轮 = 1510。
      expect(myRand, 1510);
      expect(myRand, inInclusiveRange(1, 10000));
      final fin = calls.firstWhere((c) => c.$1.endsWith('finishSingleCopy'));
      expect(fin.$2['win'], 1);
      expect(fin.$2['star'], 3);
      // 战斗分**本地不配置 → 内置 110~130 随机**（每轮独立取一次），不是固定值。
      expect(fin.$2['sceneBuffScore'], inInclusiveRange(110, 130));
      // 最高连击**走任务参数**（缺键 → 默认 100±50，每轮抽一次）——用户 2026-10-18 拍板。
      expect(fin.$2['maxCombo'], inInclusiveRange(50, 150));
      // 其余战绩仍恒 0：法宝这三关 `closeMagicWeapon=1`、击杀数我们不打、Boss卡不报。
      expect(fin.$2['killMonsterCnt'], 0);
      expect(fin.$2['useMagicWeaponCnt'], 0);
      expect(fin.$2['useBossCardCnt'], 0);
      expect(fin.$2['rnd'], 4321 ^ myRand);
      expect(fin.$2.containsKey('starInfo'), isFalse, reason: '无 DungeonGrade → 不带 starInfo');
    });
  });

  group('被拒 / 失败的保护', () {
    test('扫荡被拒 → 转挑战（不瞎循环），挑战成功后下一轮又能扫', () async {
      // VIP3：每关 2 轮。每轮先探一次扫荡（被拒）→ 走挑战成功 → 下一轮再探。
      final (res, calls) =
          await run(levels: const <int>[0, 1, 2], vipLevel: 3, sweepOk: false);
      expect(res.ok, isTrue, reason: res.message);
      expect(calls.where((c) => c.$1.endsWith('sweepBuffCopy')), hasLength(6));
      expect(calls.where((c) => c.$1.endsWith('createSinglePlayerCopy')), hasLength(6));
      expect(calls.where((c) => c.$1.endsWith('finishSingleCopy')), hasLength(6));
    });

    test('**结算失败 → 立即停**（次数已扣，不再开下一轮）', () async {
      final (res, calls) = await run(vipLevel: 0, finishOk: false);
      expect(res.ok, isFalse);
      // 只在第一关的第一轮发过一次 create+finish 就停。
      expect(calls.where((c) => c.$1.endsWith('createSinglePlayerCopy')), hasLength(1));
      expect(calls.where((c) => c.$1.endsWith('finishSingleCopy')), hasLength(1));
      expect(res.message, contains('未结算'));
    });

    test('进本被拒（一次都没消耗）→ 停本关后续轮次，不白扣', () async {
      final (res, calls) = await run(
        levels: const <int>[0, 1, 2],
        vipLevel: 3,
        createOk: false,
        params: const <String, Object?>{'sweepFirst': false},
      );
      // 三关各在第 1 轮被拒就停（无 finish、无白扣）。
      expect(calls.where((c) => c.$1.endsWith('finishSingleCopy')), isEmpty);
      expect(calls.where((c) => c.$1.endsWith('createSinglePlayerCopy')), hasLength(3));
      expect(res.ok, isFalse);
    });

    test('缺 Common.fulushou → 失败，不发包', () async {
      final (res, calls) = await run(tablesFn: (t) => t == 'Dungeon' ? dungeon : null);
      expect(res.ok, isFalse);
      expect(calls, isEmpty);
    });
  });

  group('进度：唯一通道（同一 id 原地刷新 + 结束时删行）', () {
    test('VIP0 三关各 1 轮：进行中行只有一个 id，每关结束时删行', () async {
      final log = Logger()..minLevel = LogLevel.debug;
      final events = <LogRecord>[];
      final sub = log.stream.listen(events.add);
      final (res, _) =
          await run(levels: const <int>[0, 1, 2], vipLevel: 0, log: log);
      await pumpEventQueue();
      expect(res.ok, isTrue, reason: res.message);

      final live =
          events.where((r) => r.progressId != null && !r.ended).toList();
      expect(live, isNotEmpty, reason: '要有"进行中"行');
      expect(live.map((r) => r.progressId).toSet(), hasLength(1),
          reason: '同一个"进行中"只用一个 id（原地刷新，不新起条）');
      expect(live.any((r) => r.message.contains('挑战中')), isTrue);
      expect(live.any((r) => r.message.contains('福禄寿—福星 · 0/1')), isTrue);

      // **每关（= 一个任务）只收尾一条**（用户 2026-11-12）：三关三任务 → 三条
      // `ended` 记录删掉各自的瞬时行；进度行本身不进历史。
      final ended =
          events.where((r) => r.ended && r.live == LiveKind.progress).toList();
      expect(ended, hasLength(3), reason: '三关各收尾一条（每关只一条）');
      expect(log.recent().any((r) => r.progressId != null), isFalse,
          reason: '进度行不进历史');
      await sub.cancel();
      await log.close();
    });

    test('结算失败 → 瞬时行上报出来、整趟仍收尾一次（不留进行中残影）', () async {
      final log = Logger()..minLevel = LogLevel.debug;
      final events = <LogRecord>[];
      final sub = log.stream.listen(events.add);
      final (res, _) = await run(vipLevel: 0, finishOk: false, log: log);
      await pumpEventQueue();
      await sub.cancel();
      expect(res.ok, isFalse);
      // 失败写在**瞬时行**上（本轮结果看得见）。
      expect(events.any((r) => r.message.contains('结算失败')), isTrue,
          reason: '失败那一轮要在瞬时行上报出来');
      // 但整趟仍**收尾一次** → 不会永远卡在"进行中"。
      expect(events.where((r) => r.ended && r.live == LiveKind.progress),
          hasLength(1));
      await log.close();
    });
  });

  group('进图时长 / 时间抖动（任务参数，每个方案各存一份）', () {
    test('挑战分支每轮取任务参数：默认 45±15，每轮各抽一次（固定种子可复现）', () async {
      final waits = <Duration>[];
      final log = Logger()..minLevel = LogLevel.debug;
      final rows = <String>[];
      final sub = log.stream.listen((r) => rows.add(r.message));
      final (res, calls) = await run(
          levels: const <int>[0, 1, 2], vipLevel: 0, waits: waits, log: log);
      await pumpEventQueue();
      await sub.cancel();
      await log.close();
      expect(res.ok, isTrue, reason: res.message);
      // VIP0 三关各 1 轮挑战 → 各等一次（每轮抽一次抖动）。注入 `Random(42)` → 确定。
      expect(calls.where((c) => c.$1.endsWith('createSinglePlayerCopy')), hasLength(3));
      // 等待已切成 ≤1 秒的片（等待期间刷新进度行：条按时间推进、秒在跳，用户 2026-10-20）。
      expect(waits.every((d) => d <= const Duration(seconds: 1)), isTrue);
      expect(
        waits.fold(Duration.zero, (a, b) => a + b),
        const Duration(seconds: 48 + 45 + 36),
        reason: '默认 45±15，每轮各抽一次'
            '（另每轮还抽一次连击抖动 + 战斗分，会推移后续抽签）',
      );
      // 每轮那条「进行中」行的总时长 = 本轮抽到的时长（收尾那一拍是「已用=总时长」）。
      final text = rows.join('\n');
      expect(text, contains('0:48/0:48'));
      expect(text, contains('0:45/0:45'));
      expect(text, contains('0:36/0:36'));
    });

    test('速通（扫荡）分支**不进图**，但两轮之间走 3 秒下限', () async {
      final waits = <Duration>[];
      // 间隔填 0 也只验「没有进图时长等待」——剩下的只有扫荡下限。
      final (res, calls) = await run(
        levels: const <int>[0, 1, 2],
        vipLevel: 3,
        waits: waits,
        params: const <String, Object?>{'intervalSec': 0},
      );
      expect(res.ok, isTrue, reason: res.message);
      expect(calls.where((c) => c.$1.endsWith('sweepBuffCopy')), hasLength(6));
      expect(waits, <Duration>[
        const Duration(seconds: 3),
        const Duration(seconds: 3),
        const Duration(seconds: 3),
        const Duration(seconds: 3),
        const Duration(seconds: 3),
      ], reason: '扫荡不走进图（没有 1 秒切片）：任务内 3 秒 + 跨任务补 3 秒');
    });

    test('挑战分支仍用原间隔：intervalSec=0 时没有 2 秒下限', () async {
      final waits = <Duration>[];
      final (res, _) = await run(
        levels: const <int>[0],
        vipLevel: 0,
        waits: waits,
        params: const <String, Object?>{
          'intervalSec': 0,
          'clearSec': 1,
          'jitterSec': 0,
        },
      );
      expect(res.ok, isTrue, reason: res.message);
      expect(waits.where((d) => d == const Duration(seconds: 2)), isEmpty,
          reason: '挑战分支不该被扫荡下限抬高');
    });

    test('速通遇「频繁」→ 退避 5 秒重试成功后继续速通（不急着切挑战）', () async {
      final waits = <Duration>[];
      final (res, calls) = await run(
        levels: const <int>[0],
        vipLevel: 3,
        waits: waits,
        sweepReplies: <Map<String, Object?>>[
          <String, Object?>{'code': 500, 'error': '请勿频繁请求'},
          <String, Object?>{
            'code': 200,
            'buffs': <Object?>[1],
            'dungeon': <String, Object?>{'passNum': 6},
          },
        ],
      );
      expect(res.ok, isTrue, reason: res.message);
      // 第 1 发频繁 → 等 5 秒重试成功；第 2 轮间隔 3 秒后再扫荡。
      expect(calls.where((c) => c.$1.endsWith('sweepBuffCopy')), hasLength(3));
      expect(calls.where((c) => c.$1.endsWith('createSinglePlayerCopy')), isEmpty);
      expect(waits, <Duration>[
        const Duration(seconds: 5),
        const Duration(seconds: 3),
      ]);
    });

    test('「重复请求请稍后再试」按限流处理：重试成功，**不**降级成挑战（bug#2）', () async {
      final (res, calls) = await run(
        levels: const <int>[0],
        vipLevel: 3,
        sweepReplies: <Map<String, Object?>>[
          <String, Object?>{'code': 500, 'error': '重复请求请稍后再试2'},
          <String, Object?>{
            'code': 200,
            'buffs': <Object?>[1, 2],
            'dungeon': <String, Object?>{'id': 200101, 'passNum': 6},
          },
          <String, Object?>{'code': 200, 'buffs': <Object?>[3]},
        ],
      );
      expect(res.ok, isTrue, reason: res.message);
      // 第 1 轮：1 发被限流 + 退回重试成功；第 2 轮再速通一次 → 共 3 发、**一包 create 都没有**。
      expect(calls.where((c) => c.$1.endsWith('sweepBuffCopy')), hasLength(3));
      expect(calls.where((c) => c.$1.endsWith('createSinglePlayerCopy')), isEmpty,
          reason: '限流不是「未解锁速通」，不该转挑战（会白等 45 秒、还真实扣次数）');
      expect(calls.where((c) => c.$1.endsWith('finishSingleCopy')), isEmpty);
      // 已领轮次照常计数：两轮都算完成。
      expect(res.message, contains('2/2'));
    });

    test('速通回「无法速通」（非限流）→ 转挑战兜底（原有语义不变）', () async {
      final (res, calls) = await run(
        levels: const <int>[0],
        vipLevel: 3,
        sweepReplies: <Map<String, Object?>>[
          <String, Object?>{'code': 500, 'error': '无法速通'},
          <String, Object?>{'code': 500, 'error': '无法速通'},
        ],
      );
      expect(res.ok, isTrue, reason: res.message);
      // 每轮先探一次速通（被拒）→ 改走挑战成功 → 下一轮又探（服务端还是拒）。
      expect(calls.where((c) => c.$1.endsWith('sweepBuffCopy')), hasLength(2));
      expect(calls.where((c) => c.$1.endsWith('createSinglePlayerCopy')), hasLength(2));
      expect(calls.where((c) => c.$1.endsWith('finishSingleCopy')), hasLength(2));
    });

    test('速通重试耗尽仍「频繁」→ **不再降级**：本轮跳过（不发 create），下一轮再试', () async {
      final (res, calls) = await run(
        levels: const <int>[0],
        vipLevel: 3,
        sweepReplies: <Map<String, Object?>>[
          for (var i = 0; i < 10; i++)
            <String, Object?>{'code': 500, 'error': '请勿频繁请求'},
        ],
      );
      // 每轮：1 发 + 3 次重试都频繁 → 本轮按「未完成」放过，**不转挑战**；本关 2 轮。
      expect(calls.where((c) => c.$1.endsWith('sweepBuffCopy')), hasLength(8));
      expect(calls.where((c) => c.$1.endsWith('createSinglePlayerCopy')), isEmpty,
          reason: '限流不等于未解锁，不许降级成挑战');
      expect(res.message, contains('0/2'), reason: '被限流的两轮都算未完成');
    });

    test('两轮之间等「刷图间隔」：第二轮前等 intervalSec 秒（VIP3 每关 2 轮）', () async {
      final waits = <Duration>[];
      final (res, _) = await run(
        levels: const <int>[0],
        vipLevel: 3,
        waits: waits,
        params: const <String, Object?>{'intervalSec': 3},
      );
      expect(res.ok, isTrue, reason: res.message);
      // 福星 2 轮：第一轮不等、第二轮前等一次 3 秒。
      expect(waits.where((d) => d == const Duration(seconds: 3)), hasLength(1),
          reason: '两轮 → 只在第二轮前等一次间隔');
    });

    test('参数生效：传 clearSec/jitterSec = 50±10，每轮各抽一次（固定种子可复现）', () async {
      final waits = <Duration>[];
      final log = Logger()..minLevel = LogLevel.debug;
      final rows = <String>[];
      final sub = log.stream.listen((r) => rows.add(r.message));
      final (res, _) = await run(
        levels: const <int>[0, 1, 2],
        vipLevel: 0,
        waits: waits,
        log: log,
        params: const <String, Object?>{'clearSec': 50, 'jitterSec': 10},
      );
      await pumpEventQueue();
      await sub.cancel();
      await log.close();
      expect(res.ok, isTrue, reason: res.message);
      expect(waits.every((d) => d <= const Duration(seconds: 1)), isTrue);
      expect(
        waits.fold(Duration.zero, (a, b) => a + b),
        const Duration(seconds: 52 + 50 + 44),
        reason: '传 50±10，固定种子 → 每轮各抽一次（另每轮还抽一次连击抖动 + 战斗分）',
      );
      final text = rows.join('\n');
      expect(text, contains('0:52/0:52'));
      expect(text, contains('0:50/0:50'));
      expect(text, contains('0:44/0:44'));
    });

    test('参数：刷图次数 + clearSec / jitterSec（默认 45 / 15）+「优先速通」，战斗分已不是参数', () {
      DailyContext withDaily({int vipLevel = 0, Map<int, int>? dungeonDaily}) => DailyContext(
            slot: SlotInfo(index: 0),
            serverTime: DateTime(2026, 10, 13),
            catalog: FunctionOpenCatalog(),
            questMap: const <int, dynamic>{},
            passedLevels: null,
            monthCardData: null,
            liveness: 0,
            vipLevel: vipLevel,
            dungeonDaily: dungeonDaily,
            tables: tables,
          );
      final ps = FuLuShouTask(0).info.paramsFor!(withDaily());
      final keys = ps.map((p) => p.key).toSet();
      expect(keys,
          containsAll(<String>['times', 'clearSec', 'jitterSec', 'intervalSec', 'sweepFirst']));
      final iv = ps.firstWhere((p) => p.key == 'intervalSec');
      expect(iv.label, '刷图间隔');
      expect(iv.def, 1);
      expect(ps.firstWhere((p) => p.key == 'clearSec').label, '刷图时间');
      expect(ps.firstWhere((p) => p.key == 'jitterSec').label, '时间抖动');
      expect(ps.firstWhere((p) => p.key == 'times').def, 1,
          reason: 'VIP0：免费上限 1、剩余 1 → 默认打满剩余');
      expect(ps.firstWhere((p) => p.key == 'clearSec').def, 45);
      expect(ps.firstWhere((p) => p.key == 'jitterSec').def, 15);
      expect(keys, isNot(contains('buffScore')), reason: '战斗分改为内置 110~130 随机上报');

      // VIP3：免费上限 2；已打 1 → 默认 = 剩余 1
      final ps3 = FuLuShouTask(0)
          .info
          .paramsFor!(withDaily(vipLevel: 3, dungeonDaily: const <int, int>{200101: 1}));
      expect(ps3.firstWhere((p) => p.key == 'times').def, 1);
    });
  });
}
