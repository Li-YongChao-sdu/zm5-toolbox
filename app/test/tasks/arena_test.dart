import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/core/logger.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/services/panel_facts.dart';
import 'package:zm5/tasks/arena.dart';
import 'package:zm5/tasks/pet_arena.dart';
import 'package:zm5/tasks/service/fight_time.dart';
import 'package:zm5/tasks/service/rate_limit.dart';
import 'package:zm5/tasks/task.dart';

/// 竞技场 / 斗宠大会（`Challenge` id=1/2）打 + 报名。
///
/// 依据：`ArenaHomeView.as:75-87`（免费上限 `jjcChallengeNum.split(";")[week]` −
/// `arenaSetting.week[week]`）、`ArenaProxy.as`（begin/end 链路）、
/// `ArenaModule.as:84-118`（报名时段）、`ref/zm5-assistant/daily_auto.py:442-510`。

/// 配置样本（`Challenge.json` 的 id=1/2：jjcChallengeNum 按 周日~周六 排）。
const _challenge = <String, Object?>{
  '1': <String, Object?>{'id': 1, 'jjcChallengeNum': '10;5;5;5;5;10;10'},
  '2': <String, Object?>{'id': 2, 'jjcChallengeNum': '10;5;5;5;5;10;10'},
};

/// `ChallengeApply.json` 的 id=1/2：周五 16:00 ~ 周日 22:00。
/// `level` 就是**宠物上阵门槛**（id=2 斗宠，真服 = 24；id=1 竞技场 = 30，不用它判宠）。
const _challengeApply = <String, Object?>{
  '1': <String, Object?>{
    'id': '1',
    'level': 30,
    'applyStartTime': '5-16:00:00',
    'applyEndTime': '7-22:00:00',
  },
  '2': <String, Object?>{
    'id': '2',
    'level': 24,
    'applyStartTime': '5-16:00:00',
    'applyEndTime': '7-22:00:00',
  },
};

Object? _tables(String t) => switch (t) {
      'Challenge' => _challenge,
      'ChallengeApply' => _challengeApply,
      _ => null,
    };

/// 日常页跑前给的 `everyWeekSetting` 桶（竞技场「本周已打」在它里面的 `arenaSetting`）。
Map<String, dynamic> _weekOf(Map<String, Object?> arenaSetting,
        [Map<String, Object?>? petArenaSetting]) =>
    <String, dynamic>{
      'arenaSetting': arenaSetting,
      'petArenaSetting': ?petArenaSetting,
    };

DailyContext _daily({
  DateTime? now,
  Map<String, Object?>? arenaSetting,
  Map<String, Object?>? petArenaSetting,
  Map<String, dynamic>? everyWeek,
  PanelFacts? panel,
  Object? Function(String)? tables,
}) =>
    DailyContext(
      slot: SlotInfo(index: 0),
      // 2026-10-12 = 周一（星期索引 1 → 上限 5）。
      serverTime: now ?? DateTime(2026, 10, 12, 12),
      catalog: FunctionOpenCatalog(),
      questMap: const {},
      passedLevels: const {},
      monthCardData: null,
      liveness: 0,
      everyWeek: everyWeek ?? const <String, dynamic>{},
      arenaSetting: arenaSetting,
      petArenaSetting: petArenaSetting,
      panel: panel,
      tables: tables ?? _tables,
    );

/// 跑一个「打」任务：假 request 按路由给回包，`sleep` 记下等待时长（不真等）。
Future<(TaskResult, List<(String, Object?)>, List<Duration>, List<String>)>
    _runBattle(
  Task task, {
  DateTime? now,
  Map<String, Object?> params = const {},
  Map<String, Object?>? arenaSetting,
  Map<String, Object?>? petArenaSetting,
  Map<String, dynamic>? everyWeek,
  PanelFacts? panel,
  Object? Function(String)? tables,
  Object? infoResp,
  /// 第 [i] 次 `getArenaInfo` 的回包（按调用序号给；每场各刷新一次对手）。
  Object? Function(int callIndex)? infoRespAt,
  bool infoOk = true,
  /// `getArenaInfo` 第 1 次回「请勿频繁请求」，之后正常（测限流重试）。
  bool infoRateLimitedOnce = false,
  Object? beginResp,
  /// `getArenaTargetInfo` 回包（默认 `{code:200}` 无 `userData` → 结算退回推荐 rid）。
  Object? targetInfoResp,
  Object? endResp,
  bool beginOk = true,
  bool endOk = true,
  /// `beginArenaBattle` 第 1 次回「请勿频繁请求」，之后正常。
  bool beginRateLimitedOnce = false,
  /// `beginArenaBattle` 每次都回「请勿频繁请求」。
  bool beginRateLimitedAlways = false,
  /// `endArenaBattle` 第 1 次回「请勿频繁请求」，之后正常。
  bool endRateLimitedOnce = false,
  /// `endArenaBattle` 每次都回「请勿频繁请求」。
  bool endRateLimitedAlways = false,
  /// 注入随机源（固定种子 → 等待时长可复现、可精确断言）。不传 = `Random(42)`。
  Random? rng,
}) async {
  final calls = <(String, Object?)>[];
  final waits = <Duration>[];
  var infoCalls = 0;
  var beginCalls = 0;
  var endCalls = 0;
  final ctx = TaskContext(
    onRequest: (route, body) async {
      calls.add((route, body));
      if (route.endsWith('getArenaInfo')) {
        infoCalls++;
        if (infoRateLimitedOnce && infoCalls == 1) {
          return <String, Object?>{'code': 500, 'error': '请勿频繁请求'};
        }
        if (!infoOk) return <String, Object?>{'code': 500, 'error': '读取失败'};
        if (infoRespAt != null) return infoRespAt(infoCalls - 1);
        return infoResp ??
            <String, Object?>{
              'code': 200,
              'recommend': <Object?>[
                <String, Object?>{'rid': 'r1'},
                <String, Object?>{'rid': 'r2'},
              ],
            };
      }
      if (route.endsWith('getArenaTargetInfo')) {
        return targetInfoResp ?? <String, Object?>{'code': 200};
      }
      if (route.endsWith('beginArenaBattle')) {
        beginCalls++;
        if (beginRateLimitedAlways || (beginRateLimitedOnce && beginCalls == 1)) {
          return <String, Object?>{'code': 500, 'error': '请勿频繁请求'};
        }
        return beginOk
            ? (beginResp ?? <String, Object?>{'code': 200})
            : <String, Object?>{'code': 500, 'error': '次数已用完'};
      }
      if (route.endsWith('endArenaBattle')) {
        endCalls++;
        if (endRateLimitedAlways || (endRateLimitedOnce && endCalls == 1)) {
          return <String, Object?>{'code': 500, 'error': '请勿频繁请求'};
        }
        return endOk
            ? (endResp ?? <String, Object?>{'code': 200})
            : <String, Object?>{'code': 500, 'error': '结算失败'};
      }
      if (route.endsWith('applyFor')) {
        return endOk
            ? (endResp ?? <String, Object?>{'code': 200})
            : <String, Object?>{'code': 500, 'error': '不在报名时段'};
      }
      return <String, Object?>{'code': 200};
    },
    sleep: (d) async => waits.add(d),
    log: Logger()..minLevel = LogLevel.error,
    params: params,
    rng: rng ?? Random(42),
    daily: _daily(
      now: now,
      arenaSetting: arenaSetting,
      petArenaSetting: petArenaSetting,
      everyWeek: everyWeek,
      panel: panel,
      tables: tables,
    ),
    tables: tables ?? _tables,
  );
  final res = await task.run(ctx);
  return (res, calls, waits, ctx.failures);
}

/// 等待自 2026-10-20 起切成 **≤1 秒的片**（等待期间刷进度行）—— 所以这里按
/// **总时长**断言（竞技场自己的场间间隔 `kArenaGap` 也是 1 秒，与切片同值，没法按值区分）。
void expectWaitTotal(List<Duration> waits, int seconds, {String? reason}) {
  expect(waits.every((d) => d <= const Duration(seconds: 1)), isTrue,
      reason: '等待要切成 ≤1 秒的片');
  expect(waits.fold(Duration.zero, (a, b) => a + b),
      Duration(seconds: seconds), reason: reason);
}

void main() {
  group('星期索引与免费上限（Challenge.jjcChallengeNum 按 周日~周六 取）', () {
    test('周日=0 取 10 场；周三=3 取 5 场；周五/周六取 10 场', () {
      // 2026-10-11 周日 / 10-14 周三 / 10-16 周五 / 10-17 周六。
      expect(arenaWeekIndex(DateTime(2026, 10, 11)), 0);
      expect(arenaWeekIndex(DateTime(2026, 10, 14)), 3);
      expect(
        arenaDailyLimit(_challenge, DateTime(2026, 10, 11), pet: false),
        10,
      );
      expect(
        arenaDailyLimit(_challenge, DateTime(2026, 10, 14), pet: false),
        5,
      );
      expect(
        arenaDailyLimit(_challenge, DateTime(2026, 10, 16), pet: false),
        10,
      );
      expect(
        arenaDailyLimit(_challenge, DateTime(2026, 10, 17), pet: true),
        10,
      );
    });

    test('星期索引边界：周日=0、周六=6（官方 `DateModelManager.week` 口径）', () {
      // 2026-10-11 周日 → 0；2026-10-17 周六 → 6。
      expect(arenaWeekIndex(DateTime(2026, 10, 11)), 0);
      expect(arenaWeekIndex(DateTime(2026, 10, 17)), 6);
      expect(
        arenaDailyLimit(_challenge, DateTime(2026, 10, 11), pet: false),
        10, // 周日
      );
      expect(
        arenaDailyLimit(_challenge, DateTime(2026, 10, 17), pet: false),
        10, // 周六
      );
    });

    test('表缺失 / 串不符 → null（不猜）', () {
      expect(arenaDailyLimit(null, DateTime(2026, 10, 11), pet: false), isNull);
      expect(
        arenaDailyLimit(
          <String, Object?>{
            '1': <String, Object?>{'jjcChallengeNum': '乱写'},
          },
          DateTime(2026, 10, 11),
          pet: false,
        ),
        isNull,
      );
    });

    test('今日剩余 = 上限 − arenaSetting.week[星期]（缺键 = 0）', () {
      final s = arenaFreeState(
        _challenge,
        DateTime(2026, 10, 14), // 周三 → 上限 5
        pet: false,
        setting: <String, Object?>{
          'week': <String, Object?>{'3': 2},
        },
      );
      expect(s, isNotNull);
      expect(s!.limit, 5);
      expect(s.used, 2);
      expect(s.left, 3);

      // 没带 setting / week → 已打 0，剩满额。
      final z = arenaFreeState(
        _challenge,
        DateTime(2026, 10, 14),
        pet: false,
        setting: null,
      );
      expect(z!.used, 0);
      expect(z.left, 5);
    });

    test('已打超过上限 → 剩余不为负', () {
      expect(arenaFreeLeft(limit: 5, used: 7), 0);
    });
  });

  group('竞技场（打）任务', () {
    test('类型/路由/门控/奖励声明', () {
      final info = ArenaTask().info;
      expect(info.type, 'arena');
      expect(info.functionOpenName, 'arena');
      expect(info.bagRewards!.kind, BagRewardsKind.deferred);
      expect(info.routes, containsAll(kArenaBattleRoutes));
      // **绝不**把花点券那条放进路由。
      expect(info.routes, isNot(contains('scene.arenaHandler.beginArenaBattleWithTicket')));
    });

    test('剩余内每场：先发 getArenaTargetInfo{targetId}（推荐末位）、begin 空 body、end 用同一 rid、每场等 刷图时间±抖动', () async {
      // 无「场次」参数：打满当天剩余免费（周一上限 5、已打 3 → 2 场）。
      final (res, calls, waits, _) = await _runBattle(
        ArenaTask(),
        arenaSetting: <String, Object?>{
          'week': <String, Object?>{'1': 3},
        },
      );
      expect(res.ok, isTrue, reason: res.message);
      // **每场都发一次** getArenaInfo（每场刷新对手，用户拍板）。
      expect(calls.where((c) => c.$1.endsWith('getArenaInfo')), hasLength(2));
      final begins =
          calls.where((c) => c.$1.endsWith('beginArenaBattle')).toList();
      final ends = calls.where((c) => c.$1.endsWith('endArenaBattle')).toList();
      expect(begins, hasLength(2));
      expect(ends, hasLength(2));
      // **竞技场先发 getArenaTargetInfo {targetId}**（官方进战斗前取对手数据）；
      // 对手 = 每场该场回包 recommend 的**末位**（两场都取 r2）。
      final targetInfos =
          calls.where((c) => c.$1.endsWith('getArenaTargetInfo')).toList();
      expect(targetInfos, hasLength(2));
      for (final t in targetInfos) {
        expect(t.$2, <String, Object?>{'targetId': 'r2'});
      }
      // begin body **恒空 `{}`**（官方两条 `beginArenaBattle` 都是空 body）。
      for (final b in begins) {
        expect(b.$2, <String, Object?>{});
      }
      for (final e in ends) {
        expect(e.$2, <String, Object?>{'targetId': 'r2', 'win': 1});
      }
      // 两场：开打→结算各等「刷图时间±抖动」（默认 15±3）；另有第 2 场
      // begin 前的场间间隔（竞技场自己的 kArenaGap）。注入 `Random(42)` → 两场抖动
      // 各抽一次、结果确定：第 1 场 13s、第 2 场 16s。
      // 等待自 2026-10-20 起切成 ≤1 秒的片（等待期间刷进度行）→ 按**总时长**断言
      // （`kArenaGap` 本身也是 1 秒，与切片同值，没法按值区分）。
      expectWaitTotal(waits, 13 + 16 + 1,
          reason: '两场 13+16 + 第 2 场 begin 前 1 秒间隔');
    });

    test('参数：刷图次数（默认 = 今日剩余）+ 进图时长 / 抖动（默认档 15±3）', () {
      // 2026-10-17：时长/抖动是任务参数（每个方案各存一份）；2026-10-18：加「刷图次数」，
      // 默认 = min(今日上限, 今日剩余)。2026-10-12 是周一（索引 1 → 上限 5）。
      final a = ArenaTask().info.paramsFor!(_daily(
        now: DateTime(2026, 10, 12, 12),
        arenaSetting: <String, Object?>{
          'week': <String, Object?>{'1': 2},
        },
      ));
      expect(a.map((p) => p.key), containsAll(<String>['times', 'clearSec', 'jitterSec']));
      expect(a.firstWhere((p) => p.key == 'times').def, 3, reason: '上限 5 − 已打 2 = 3');
      expect(a.firstWhere((p) => p.key == 'clearSec').def, 15);
      expect(a.firstWhere((p) => p.key == 'jitterSec').def, 3);
      expect(a.firstWhere((p) => p.key == 'jitterSec').advanced, isTrue,
          reason: '抖动归入高级区，与其它打图任务一致');
      expect(ArenaTask().info.dungeonConfigFor!(_daily()), isNotNull,
          reason: '走统一配置对话框');

      final pa = PetArenaTask().info.paramsFor!(_daily(
        now: DateTime(2026, 10, 12, 12),
        petArenaSetting: <String, Object?>{
          'week': <String, Object?>{'1': 0},
        },
      ));
      expect(pa.firstWhere((p) => p.key == 'times').def, 5, reason: '斗宠周一上限 5、未打');
      expect(pa.firstWhere((p) => p.key == 'clearSec').def, 15);
      expect(pa.firstWhere((p) => p.key == 'jitterSec').def, 3);
      expect(PetArenaTask().info.dungeonConfigFor!(_daily()), isNotNull,
          reason: '斗宠也走统一配置对话框');
    });

    test('刷图次数调小生效、填大不越界（剩余 2 场）', () async {
      // 周一上限 5、已打 3 → 剩 2 场。传 times=1 → 只打 1 场；传 99 → 仍只打 2 场。
      final (res1, calls1, _, _) = await _runBattle(
        ArenaTask(),
        params: const <String, Object?>{'times': 1},
        arenaSetting: <String, Object?>{
          'week': <String, Object?>{'1': 3},
        },
      );
      expect(res1.ok, isTrue, reason: res1.message);
      expect(calls1.where((c) => c.$1.endsWith('beginArenaBattle')), hasLength(1));

      final (_, calls2, _, _) = await _runBattle(
        ArenaTask(),
        params: const <String, Object?>{'times': 99},
        arenaSetting: <String, Object?>{
          'week': <String, Object?>{'1': 3},
        },
      );
      expect(calls2.where((c) => c.$1.endsWith('beginArenaBattle')), hasLength(2),
          reason: '超过剩余 → 只按剩余生效');
    });

    test('每场都刷新对手：每场各发一次 getArenaInfo，各取该场回包 recommend 末位', () async {
      final (res, calls, _, _) = await _runBattle(
        ArenaTask(),
        // 剩 2 场（周一上限 5、已打 3）。
        arenaSetting: <String, Object?>{
          'week': <String, Object?>{'1': 3},
        },
        // 第 1 场回包末位 = a2，第 2 场回包末位 = b1（两场对手不同 → 证明每场都刷新）。
        infoRespAt: (i) => <String, Object?>{
          'code': 200,
          'recommend': i == 0
              ? <Object?>[
                  <String, Object?>{'rid': 'a1'},
                  <String, Object?>{'rid': 'a2'},
                ]
              : <Object?>[
                  <String, Object?>{'rid': 'b1'},
                ],
        },
      );
      expect(res.ok, isTrue, reason: res.message);
      expect(calls.where((c) => c.$1.endsWith('getArenaInfo')), hasLength(2));
      final targetInfos = calls
          .where((c) => c.$1.endsWith('getArenaTargetInfo'))
          .map((c) => c.$2)
          .toList();
      expect(targetInfos, <Object?>[
        <String, Object?>{'targetId': 'a2'},
        <String, Object?>{'targetId': 'b1'},
      ]);
      final begins = calls
          .where((c) => c.$1.endsWith('beginArenaBattle'))
          .map((c) => c.$2)
          .toList();
      expect(begins, <Object?>[<String, Object?>{}, <String, Object?>{}]);
      final ends = calls
          .where((c) => c.$1.endsWith('endArenaBattle'))
          .map((c) => c.$2)
          .toList();
      expect(ends, <Object?>[
        <String, Object?>{'targetId': 'a2', 'win': 1},
        <String, Object?>{'targetId': 'b1', 'win': 1},
      ]);
    });

    test('等待时长来自任务参数 clearSec/jitterSec（每个方案各存一份）', () async {
      // 剩 2 场（周一上限 5、已打 3）。
      final setting = <String, Object?>{
        'week': <String, Object?>{'1': 3},
      };
      final (r1, _, w1, _) = await _runBattle(
        ArenaTask(),
        arenaSetting: setting,
        params: const <String, Object?>{'clearSec': 3, 'jitterSec': 0},
      );
      expect(r1.ok, isTrue, reason: r1.message);
      expectWaitTotal(w1, 3 + 3 + 1, reason: 'clearSec 3 → 两场各 3 秒 + 1 秒间隔');
      // 换一组参数值 → 随之变化。
      final (r2, _, w2, _) = await _runBattle(
        ArenaTask(),
        arenaSetting: setting,
        params: const <String, Object?>{'clearSec': 7, 'jitterSec': 0},
      );
      expect(r2.ok, isTrue, reason: r2.message);
      expectWaitTotal(w2, 7 + 7 + 1, reason: 'clearSec 7 → 两场各 7 秒 + 1 秒间隔');
    });

    test('抖动生效：参数 8±3 → 两场各抽一次、结果确定', () async {
      final (_, _, waits, _) = await _runBattle(
        ArenaTask(),
        arenaSetting: <String, Object?>{
          'week': <String, Object?>{'1': 3}, // 2 场
        },
        params: const <String, Object?>{'clearSec': 8, 'jitterSec': 3},
      );
      // `Random(42)` 前两次抽到 6s / 9s（落在 8±3 → [5,11] 内）。
      expectWaitTotal(waits, 6 + 9 + 1, reason: '两场 6+9 + 1 秒间隔');
      // 公共口径本身：8±3 两端都能取到（[5,11]）。
      expect(fightSleepSeconds(8, 3, 0), 5);
      expect(fightSleepSeconds(8, 3, 0.999999), 11);
    });

    test('循环中途某场取不到推荐对手 → 停手，不再开下一场（不空转、不烧次数）', () async {
      final (res, calls, _, _) = await _runBattle(
        ArenaTask(),
        // 剩 2 场（周一上限 5、已打 3）。
        arenaSetting: <String, Object?>{
          'week': <String, Object?>{'1': 3},
        },
        // 第 1 场有对手、第 2 场回包没 recommend。
        infoRespAt: (i) => <String, Object?>{
          'code': 200,
          'recommend': i == 0
              ? <Object?>[<String, Object?>{'rid': 'r1'}]
              : <Object?>[],
        },
      );
      // 第 1 场正常打完；第 2 场取不到对手 → 停手。
      expect(calls.where((c) => c.$1.endsWith('getArenaInfo')), hasLength(2));
      expect(calls.where((c) => c.$1.endsWith('beginArenaBattle')), hasLength(1));
      expect(calls.where((c) => c.$1.endsWith('endArenaBattle')), hasLength(1));
      expect(res.ok, isTrue, reason: res.message);
      expect(res.message, contains('1/2'));
    });

    test('对手取 recommend **最后一项带 rid 的**（尾项无 rid 也不退回前项）', () async {
      final (res, calls, _, _) = await _runBattle(
        ArenaTask(),
        // 剩 1 场（周一上限 5、已打 4）。
        arenaSetting: <String, Object?>{
          'week': <String, Object?>{'1': 4},
        },
        infoResp: <String, Object?>{
          'code': 200,
          'recommend': <Object?>[
            <String, Object?>{'rid': 'rA'},
            <String, Object?>{'rid': 'rB'},
            <String, Object?>{'name': '尾项没有 rid'},
          ],
        },
      );
      expect(res.ok, isTrue, reason: res.message);
      expect(
        calls.singleWhere((c) => c.$1.endsWith('getArenaTargetInfo')).$2,
        <String, Object?>{'targetId': 'rB'},
      );
      expect(
        calls.singleWhere((c) => c.$1.endsWith('beginArenaBattle')).$2,
        <String, Object?>{},
      );
      expect(
        calls.singleWhere((c) => c.$1.endsWith('endArenaBattle')).$2,
        <String, Object?>{'targetId': 'rB', 'win': 1},
      );
    });

    test('竞技场：结算用 getArenaTargetInfo 回包的 userData.rid（官方链路）', () async {
      final (res, calls, _, _) = await _runBattle(
        ArenaTask(),
        arenaSetting: <String, Object?>{
          'week': <String, Object?>{'1': 4},
        },
        infoResp: <String, Object?>{
          'code': 200,
          'recommend': <Object?>[
            <String, Object?>{'rid': 'rA'},
          ],
        },
        // 对手数据回包的 rid 与推荐里的不同 → 结算应取**它**。
        targetInfoResp: <String, Object?>{
          'code': 200,
          'userData': <String, Object?>{'rid': 'rZ'},
        },
      );
      expect(res.ok, isTrue, reason: res.message);
      expect(
        calls.singleWhere((c) => c.$1.endsWith('beginArenaBattle')).$2,
        <String, Object?>{},
      );
      expect(
        calls.singleWhere((c) => c.$1.endsWith('endArenaBattle')).$2,
        <String, Object?>{'targetId': 'rZ', 'win': 1},
        reason: '结算 targetId = getArenaTargetInfo 回包的 userData.rid',
      );
    });

    test('begin 遇「频繁」→ 退避重试后成功；限流那次不算失败', () async {
      final (res, calls, waits, failures) = await _runBattle(
        ArenaTask(),
        arenaSetting: <String, Object?>{
          'week': <String, Object?>{'1': 4},
        },
        beginRateLimitedOnce: true,
      );
      expect(res.ok, isTrue, reason: res.message);
      expect(calls.where((c) => c.$1.endsWith('beginArenaBattle')), hasLength(2));
      // begin 是首包（gap 0）→ 第一次等待就是那次限流退避（5 秒）。
      expect(waits.first, kRateLimitWait);
      expect(failures, isEmpty);
    });

    test('begin 遇**非「频繁」**错误 → 不重试（P1 只对限流例外）', () async {
      final (res, calls, waits, _) = await _runBattle(
        ArenaTask(),
        arenaSetting: <String, Object?>{
          'week': <String, Object?>{'1': 4},
        },
        beginOk: false, // '次数已用完'
      );
      expect(res.ok, isFalse);
      expect(calls.where((c) => c.$1.endsWith('beginArenaBattle')), hasLength(1));
      expect(waits, isEmpty);
    });

    test('end 遇「频繁」→ 退避重试后成功结算', () async {
      final (res, calls, waits, _) = await _runBattle(
        ArenaTask(),
        arenaSetting: <String, Object?>{
          'week': <String, Object?>{'1': 4},
        },
        endRateLimitedOnce: true,
      );
      expect(res.ok, isTrue, reason: res.message);
      expect(calls.where((c) => c.$1.endsWith('endArenaBattle')), hasLength(2));
      expect(waits, contains(kRateLimitWait));
    });

    test('end 一直「频繁」→ 退避上限用尽仍失败：**只打 1 场即停手**（不白扣更多）', () async {
      final (res, calls, waits, _) = await _runBattle(
        ArenaTask(),
        // 剩 3 场（周一上限 5、已打 2），但第 1 场 end 未成功 → 只能打 1 场。
        arenaSetting: <String, Object?>{
          'week': <String, Object?>{'1': 2},
        },
        endRateLimitedAlways: true,
        // 进图时长参数钉死 4 秒、抖动 0（默认 4±1 会随机抽到 5 秒，与退避等待撞值）。
        params: const <String, Object?>{'clearSec': 4, 'jitterSec': 0},
      );
      expect(res.ok, isFalse, reason: res.message);
      // end 首次 + kRateLimitRetries 次重试 = 4 次。
      expect(calls.where((c) => c.$1.endsWith('endArenaBattle')),
          hasLength(kRateLimitRetries + 1));
      // **绝不因重试多烧场次**：begin 只发过 1 次。
      expect(calls.where((c) => c.$1.endsWith('beginArenaBattle')), hasLength(1));
      // 退避等待 3 次（每次 5 秒）。**进图时长固定 4 秒、抖动 0**，免得它恰好抽到 5 秒
      // 被这里误数成退避等待（默认 4±1 是随机的，测试里要钉死）。
      expect(waits.where((d) => d == kRateLimitWait), hasLength(kRateLimitRetries));
    });

    test('遇「请勿频繁请求」→ 等待后有限次重试（P1 唯一例外，DEV.md §0#11）', () async {
      final (res, calls, waits, failures) = await _runBattle(
        ArenaTask(),
        // 剩 1 场（周一上限 5、已打 4）。
        arenaSetting: <String, Object?>{
          'week': <String, Object?>{'1': 4},
        },
        infoRateLimitedOnce: true,
      );
      expect(res.ok, isTrue, reason: res.message);
      // getArenaInfo 被限流 → 重试一次（共 2 次调用），并在重试前等了 kRateLimitWait。
      expect(calls.where((c) => c.$1.endsWith('getArenaInfo')), hasLength(2));
      expect(waits.first, kRateLimitWait);
      // 限流那次**不算步骤失败**（从失败清单里撤掉了），所以汇总里没有「失败 N 项」。
      expect(failures, isEmpty);
      expect(res.message, isNot(contains('失败')));
    });

    test('限流重试**上限**用完仍失败 → 照常记失败、不无限重试', () async {
      final calls = <String>[];
      final ctx = TaskContext(
        onRequest: (route, body) async {
          calls.add(route);
          // getArenaInfo 每次都「请勿频繁请求」。
          if (route.endsWith('getArenaInfo')) {
            return <String, Object?>{'code': 500, 'error': '请勿频繁请求'};
          }
          return <String, Object?>{'code': 200};
        },
        sleep: (d) async {},
        log: Logger()..minLevel = LogLevel.error,
        daily: _daily(),
        tables: _tables,
      );
      final res = await ArenaTask().run(ctx);
      expect(res.ok, isFalse);
      // 首次 + kRateLimitRetries 次重试。
      expect(calls.where((r) => r.endsWith('getArenaInfo')).length,
          kRateLimitRetries + 1);
      expect(ctx.failures, isNotEmpty);
    });

    test('免费场次用尽 → 一包都不发（尤其不转点券）', () async {
      final (res, calls, _, _) = await _runBattle(
        ArenaTask(),
        // 周一上限 5，已打 5 → 剩余 0。
        arenaSetting: <String, Object?>{
          'week': <String, Object?>{'1': 5},
        },
      );
      expect(calls, isEmpty);
      expect(res.ok, isTrue);
      expect(res.message, contains('已打完'));
    });

    test('镜像没给 arenaSetting 字段 → 从 everyWeek 桶读（日常页跑前只传它）', () async {
      final (res, calls, _, _) = await _runBattle(
        ArenaTask(),
        // `ctx.arenaSetting` 为空，但原始 `everyWeekSetting` 桶带本周已打 5 → 剩余 0。
        everyWeek: _weekOf(<String, Object?>{
          'week': <String, Object?>{'1': 5},
        }),
      );
      expect(calls, isEmpty);
      expect(res.ok, isTrue);
      expect(res.message, contains('已打完'));
    });

    test('全程不含花点券那条路由（WithTicket）', () async {
      final (_, calls, _, _) = await _runBattle(ArenaTask());
      for (final c in calls) {
        expect(c.$1, isNot(contains('WithTicket')));
      }
    });

    test('begin 被拒 → 停手，不发结算', () async {
      final (res, calls, _, _) = await _runBattle(ArenaTask(), beginOk: false);
      expect(calls.where((c) => c.$1.endsWith('beginArenaBattle')), hasLength(1));
      expect(calls.where((c) => c.$1.endsWith('endArenaBattle')), isEmpty);
      expect(res.ok, isFalse, reason: res.message);
    });

    test('结算失败 → 停手（不再烧下一场）', () async {
      final (res, calls, _, _) = await _runBattle(
        ArenaTask(),
        endOk: false,
      );
      expect(calls.where((c) => c.$1.endsWith('beginArenaBattle')), hasLength(1));
      expect(calls.where((c) => c.$1.endsWith('endArenaBattle')), hasLength(1));
      expect(res.ok, isFalse, reason: res.message);
    });

    test('getArenaInfo 没返回推荐对手 → 失败，不发 begin', () async {
      final (res, calls, _, _) = await _runBattle(
        ArenaTask(),
        infoResp: <String, Object?>{'code': 200, 'recommend': <Object?>[]},
      );
      expect(res.ok, isFalse, reason: res.message);
      expect(calls.where((c) => c.$1.endsWith('beginArenaBattle')), isEmpty);
    });

    test('结算 targetId 优先取 begin 回包 userData.rid', () async {
      final (_, calls, _, _) = await _runBattle(
        ArenaTask(),
        // 剩 1 场（周一上限 5、已打 4），便于断言「唯一一条 end」。
        arenaSetting: <String, Object?>{
          'week': <String, Object?>{'1': 4},
        },
        beginResp: <String, Object?>{
          'code': 200,
          'userData': <String, Object?>{'rid': 'R9'},
        },
      );
      final end =
          calls.singleWhere((c) => c.$1.endsWith('endArenaBattle'));
      expect(end.$2, <String, Object?>{'targetId': 'R9', 'win': 1});
    });

    test('缺 Challenge 配置表 → 失败，不猜上限、不发包', () async {
      final (res, calls, _, _) = await _runBattle(ArenaTask(), tables: (_) => null);
      expect(res.ok, isFalse);
      expect(calls, isEmpty);
    });
  });

  group('斗宠大会（打）任务', () {
    test('begin **不带参数**（body 空 {}）—— 与竞技场不同', () async {
      final (res, calls, _, _) = await _runBattle(PetArenaTask());
      expect(res.ok, isTrue, reason: res.message);
      for (final b in calls.where((c) => c.$1.endsWith('beginArenaBattle'))) {
        expect(b.$2, const <String, Object?>{});
      }
      // handler 走 petArenaHandler。
      expect(
        calls.any((c) => c.$1 == 'scene.petArenaHandler.beginArenaBattle'),
        isTrue,
      );
    });

    test('斗宠时长来自任务参数 clearSec/jitterSec（每个方案各存一份）', () async {
      final (res, _, waits, _) = await _runBattle(
        PetArenaTask(),
        // 剩 1 场（周一上限 5、已打 4）。
        petArenaSetting: <String, Object?>{
          'week': <String, Object?>{'1': 4},
        },
        panel: PanelFacts()..petLineupCount = 3,
        params: const <String, Object?>{'clearSec': 6, 'jitterSec': 0},
      );
      expect(res.ok, isTrue, reason: res.message);
      expectWaitTotal(waits, 6, reason: 'clearSec 6 → 一场 6 秒');
    });

    test('不传参数 → 用默认档（15±3）→ 这一场等待确定', () async {
      final (res, calls, waits, _) = await _runBattle(
        PetArenaTask(),
        // 剩 1 场（周一上限 5、已打 4）。
        petArenaSetting: <String, Object?>{
          'week': <String, Object?>{'1': 4},
        },
        panel: PanelFacts()..petLineupCount = 3,
      );
      expect(res.ok, isTrue, reason: res.message);
      expect(calls.where((c) => c.$1.endsWith('beginArenaBattle')), hasLength(1));
      // 1 场、begin gap 0 → 只有这一场结算等待。注入 `Random(42)` → 15±3 抽到 13s。
      expectWaitTotal(waits, 13, reason: '单场 13 秒');
    });

    test('免费场次按 petArenaSetting.week 算', () async {
      final (res, calls, _, _) = await _runBattle(
        PetArenaTask(),
        // 周一上限 5，斗宠已打 5 → 剩余 0（不能错读成竞技场的 arenaSetting）。
        arenaSetting: <String, Object?>{'week': <String, Object?>{'1': 0}},
        petArenaSetting: <String, Object?>{'week': <String, Object?>{'1': 5}},
      );
      expect(calls, isEmpty);
      expect(res.ok, isTrue);
      expect(res.message, contains('已打完'));
    });

    test('斗宠阵容为空（0 只）→ 一包都不发', () async {
      final (res, calls, _, _) = await _runBattle(
        PetArenaTask(),
        panel: PanelFacts()..petLineupCount = 0,
      );
      expect(calls, isEmpty);
      expect(res.ok, isFalse);
      expect(res.message, contains('阵容不足 3 只'));
    });

    test('阵容不足 3 只（2 只）→ 一包都不发', () async {
      final (res, calls, _, _) = await _runBattle(
        PetArenaTask(),
        panel: PanelFacts()..petLineupCount = 2,
      );
      expect(calls, isEmpty);
      expect(res.ok, isFalse);
      expect(res.message, contains('阵容不足 3 只'));
    });

    test('斗宠阵容 3 只 → 正常开打', () async {
      final (res, calls, _, _) = await _runBattle(
        PetArenaTask(),
        // 剩 1 场（周一上限 5、已打 4）。
        petArenaSetting: <String, Object?>{
          'week': <String, Object?>{'1': 4},
        },
        panel: PanelFacts()..petLineupCount = 3,
      );
      expect(res.ok, isTrue, reason: res.message);
      expect(calls.where((c) => c.$1.endsWith('beginArenaBattle')), hasLength(1));
    });

    test('拿不到上阵阵容（未进档 / panel 为空）→ 判不了不拦，照常跑', () async {
      final (res, calls, _, _) = await _runBattle(
        PetArenaTask(),
        petArenaSetting: <String, Object?>{
          'week': <String, Object?>{'1': 4},
        },
      );
      expect(res.ok, isTrue, reason: res.message);
      expect(calls.where((c) => c.$1.endsWith('beginArenaBattle')), hasLength(1));
    });
  });

  group('报名任务（applyFor {index: 0}）', () {
    test('竞技场报名：body 只有 index=0，成功文案带「第 1 角色」', () async {
      final (res, calls, _, _) = await _runBattle(ArenaApplyTask());
      expect(res.ok, isTrue, reason: res.message);
      final c = calls.single;
      expect(c.$1, 'scene.arenaHandler.applyFor');
      expect(c.$2, <String, Object?>{'index': 0});
      expect(res.message, contains('已报名（第 1 角色）'));
    });

    test('斗宠报名：走 petArenaHandler.applyFor', () async {
      final (res, calls, _, _) = await _runBattle(PetArenaApplyTask());
      expect(res.ok, isTrue, reason: res.message);
      expect(calls.single.$1, 'scene.petArenaHandler.applyFor');
    });

    test('服务端拒绝 → 失败', () async {
      final (res, _, _, _) = await _runBattle(ArenaApplyTask(), endOk: false);
      expect(res.ok, isFalse, reason: res.message);
    });

    test('报名任务不声明背包奖励（none），但挂等级门槛', () {
      expect(ArenaApplyTask().info.bagRewards!.kind, BagRewardsKind.none);
      expect(PetArenaApplyTask().info.bagRewards!.kind, BagRewardsKind.none);
      // 等级门槛（与本体同一道门）：竞技场 30 级 / 斗宠 36 级。
      expect(ArenaApplyTask().info.functionOpenName, 'arena');
      expect(PetArenaApplyTask().info.functionOpenName, 'arenaPet');
    });
  });

  group('报名时段（ChallengeApply 折成本周五 16:00 ~ 本周日 22:00）', () {
    bool open(DateTime at) => arenaApplyOpen(at, _challengeApply, pet: false);

    test('周五 16:00 前不在时段；16:00 起（含边界）在时段', () {
      expect(open(DateTime(2026, 10, 16, 15, 59)), isFalse);
      expect(open(DateTime(2026, 10, 16, 16, 0)), isTrue);
    });

    test('周六 / 周日 22:00 前在时段；周日 22:00 后不在', () {
      expect(open(DateTime(2026, 10, 17, 12, 0)), isTrue);
      expect(open(DateTime(2026, 10, 18, 21, 59)), isTrue);
      expect(open(DateTime(2026, 10, 18, 22, 0)), isTrue);
      expect(open(DateTime(2026, 10, 18, 22, 1)), isFalse);
    });

    test('周一~周四不在时段', () {
      expect(open(DateTime(2026, 10, 12, 12, 0)), isFalse); // 周一
      expect(open(DateTime(2026, 10, 15, 12, 0)), isFalse); // 周四
    });

    test('配置缺失 → 不拦（true）', () {
      expect(arenaApplyOpen(DateTime(2026, 10, 12), null, pet: false), isTrue);
    });
  });
}
