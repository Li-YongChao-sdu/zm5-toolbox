import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/core/logger.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/tasks/dragon_treasure.dart';
import 'package:zm5/tasks/service/executability_engine.dart';
import 'package:zm5/tasks/service/rate_limit.dart';
import 'package:zm5/tasks/service/rules/dragon_treasure.dart';
import 'package:zm5/tasks/task.dart';

/// 龙宫寻宝（`Activity 2044`）。
///
/// 官方依据：
/// * 掷骰 `scene.dragonTreasureHandler.goNext {type:0}`（`modules/game45/view/
///   GameControlMediator.as:51-59` 免费档要求背包有 `101048051`）；
/// * 答题 `scene.dragonTreasureHandler.guessChoose {answer:N}`，**下标 0 恒为正确答案**
///   （`modules/game45/controller/ShowWinLoseCmd.as:78,83`）；
/// * 要不要答题 = **纯本地判**：落点格由本地地图表 `DragonTreasureMap_<map>` 的
///   `event==2` 决定（`GameControlView.as:161-169`）；
/// * 领奖 `scene.questHandler.commitQuest {qId}`（筛 `taskClass==91 && status==2`）。

// 本地地图表样例：格 5 = 答题格、格 28 = 奖励格。
const Map<String, Object?> _map11 = <String, Object?>{
  '1': <String, Object?>{'id': '1', 'event': '0'},
  '5': <String, Object?>{'id': '5', 'event': '2'},
  '28': <String, Object?>{'id': '28', 'event': '0'},
  '41': <String, Object?>{'id': '41', 'event': '99'},
};

Object? _tables(String t) => t == 'DragonTreasureMap_11' ? _map11 : null;

/// 一条 `goNext` 回包（单步 step），故意**只带 endPos/map/point**（不带 event），
/// 验证「要不要答题」是本地判的。
Object? _step(int cell, {String map = '11', int point = 3}) => <String, Object?>{
      'code': 200,
      'step': <Object?>[
        <String, Object?>{'start': 0, 'endPos': cell, 'map': map, 'point': point},
      ],
    };

Future<(TaskResult, List<(String, Map)>)> _run({
  int? dice = 0,
  Object? dragonTreasure,
  Map<int, dynamic> questMap = const <int, dynamic>{},
  List<Object?>? goNextResponses,
  bool goNextOk = true,
  bool guessOk = true,
  bool commitOk = true,
  List<Duration>? recordWaits,
}) async {
  final calls = <(String, Map)>[];
  var gi = 0;
  final ctx = TaskContext(
    onRequest: (route, body) async {
      final m = (body as Map).cast<String, Object?>();
      calls.add((route, m));
      if (route == kDragonGoNextRoute) {
        if (!goNextOk) return <String, Object?>{'code': 500, 'error': '道具不足'};
        final list = goNextResponses ?? const <Object?>[];
        return gi < list.length
            ? list[gi++]
            : <String, Object?>{'code': 200, 'step': <Object?>[]};
      }
      if (route == kDragonGuessRoute) {
        return guessOk
            ? <String, Object?>{'code': 200}
            : <String, Object?>{'code': 500, 'error': '答案错误'};
      }
      if (route == kDragonCommitRoute) {
        return commitOk
            ? <String, Object?>{'code': 200}
            : <String, Object?>{'code': 500, 'error': '不可领'};
      }
      return <String, Object?>{'code': 200};
    },
    log: Logger()..minLevel = LogLevel.error,
    // 不真等掷骰之间的间隔（`kDragonGap`，见 `service/rate_limit.dart`）；
    // 需要断言等待时长的用例传 [recordWaits]。
    sleep: recordWaits == null
        ? (d) async {}
        : (d) async => recordWaits.add(d),
    bagCount: (id) => id == '$kDragonDiceItemId' ? dice : null,
    daily: DailyContext(
      slot: SlotInfo(index: 0),
      serverTime: DateTime(2026, 10, 15),
      catalog: FunctionOpenCatalog(),
      questMap: questMap,
      passedLevels: const <int, int>{},
      monthCardData: null,
      liveness: 0,
      dragonTreasure: dragonTreasure,
      tables: _tables,
    ),
    tables: _tables,
  );
  final res = await DragonTreasureTask().run(ctx);
  return (res, calls);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('龙宫寻宝 · 执行', () {
    test('无寻宝骰子 → 一包不掷，只领 status==2 的龙宫任务', () async {
      final (res, calls) = await _run(
        dice: 0,
        questMap: <int, dynamic>{
          910001: <String, Object?>{'id': 910001, 'taskClass': 91, 'status': 2},
          910002: <String, Object?>{'id': 910002, 'taskClass': 91, 'status': 3},
        },
      );
      expect(calls.where((c) => c.$1 == kDragonGoNextRoute), isEmpty);
      expect(calls.where((c) => c.$1 == kDragonGuessRoute), isEmpty);
      final commits = calls.where((c) => c.$1 == kDragonCommitRoute).toList();
      expect(commits, hasLength(1));
      expect(commits.single.$2['qId'], 910001);
      expect(res.ok, isTrue, reason: res.message);
      expect(res.message, contains('领奖 1 条'));
    });

    test('**先领奖再掷骰**：所有 commitQuest 都在第一个 goNext 之前', () async {
      final (_, calls) = await _run(
        dice: 1,
        goNextResponses: <Object?>[_step(28)],
        questMap: <int, dynamic>{
          910001: <String, Object?>{'id': 910001, 'taskClass': 91, 'status': 2},
          910005: <String, Object?>{'id': 910005, 'taskClass': 91, 'status': 2},
        },
      );
      final goNextIdx = calls.indexWhere((c) => c.$1 == kDragonGoNextRoute);
      final commitIdxs = <int>[
        for (var i = 0; i < calls.length; i++)
          if (calls[i].$1 == kDragonCommitRoute) i,
      ];
      expect(goNextIdx, greaterThan(0), reason: '领奖在前');
      expect(commitIdxs, hasLength(2));
      expect(commitIdxs.every((i) => i < goNextIdx), isTrue,
          reason: 'commitQuest 全部在第一个 goNext 之前');
    });

    test('领奖后（骰子数在领奖之后再读）有骰子 → 照常掷', () async {
      final (res, calls) = await _run(
        dice: 2,
        goNextResponses: <Object?>[_step(28), _step(28)],
        questMap: <int, dynamic>{
          910001: <String, Object?>{'id': 910001, 'taskClass': 91, 'status': 2},
        },
      );
      // 领奖在前、掷骰在后 —— 骰子数在 commitQuest 之后才读（可能是领奖补上的）。
      expect(calls.first.$1, kDragonCommitRoute);
      expect(calls.where((c) => c.$1 == kDragonGoNextRoute), hasLength(2));
    });

    test('领完仍没骰子 → 不发 goNext（只领奖）', () async {
      final (res, calls) = await _run(
        dice: 0,
        questMap: <int, dynamic>{
          910001: <String, Object?>{'id': 910001, 'taskClass': 91, 'status': 2},
        },
      );
      expect(calls.where((c) => c.$1 == kDragonGoNextRoute), isEmpty);
      final commits = calls.where((c) => c.$1 == kDragonCommitRoute).toList();
      expect(commits, hasLength(1));
      expect(commits.single.$2['qId'], 910001);
      expect(res.ok, isTrue, reason: res.message);
    });

    test('有寻宝骰子 → 掷骰 {type:0}；落点 event==2 才答题 {answer:0}，奖励格不发', () async {
      final (res, calls) = await _run(
        dice: 2,
        goNextResponses: <Object?>[_step(5), _step(28)],
      );
      final goNext = calls.where((c) => c.$1 == kDragonGoNextRoute).toList();
      expect(goNext, hasLength(2));
      expect(goNext.first.$2['type'], 0);
      final guesses = calls.where((c) => c.$1 == kDragonGuessRoute).toList();
      expect(guesses, hasLength(1), reason: '只有格 5 是答题格');
      expect(guesses.single.$2['answer'], 0);
      expect(res.ok, isTrue, reason: res.message);
      expect(res.message, contains('掷骰 2 次'));
      expect(res.message, contains('答题 1 次'));
    });

    test('掷骰与掷骰之间等龙宫自己的 kDragonGap（防连发被服务端限流）', () async {
      final waits = <Duration>[];
      final (_, calls) = await _run(
        dice: 2,
        goNextResponses: <Object?>[_step(28), _step(28)],
        recordWaits: waits,
      );
      expect(calls.where((c) => c.$1 == kDragonGoNextRoute), hasLength(2));
      // 第 1 次不等；第 2 次掷骰前等一个 kDragonGap（第 1 次与第 2 次之间）。
      expect(waits, <Duration>[kDragonGap]);
    });

    test('落点 map 不在本地地图表 → 不猜、跳过答题', () async {
      final (res, calls) = await _run(
        dice: 1,
        goNextResponses: <Object?>[_step(5, map: '99')],
      );
      expect(calls.where((c) => c.$1 == kDragonGoNextRoute), hasLength(1));
      expect(calls.where((c) => c.$1 == kDragonGuessRoute), isEmpty);
      expect(res.ok, isTrue, reason: res.message);
    });

    test('落点格号在表内但没有该格 → 不猜、跳过答题', () async {
      final (_, calls) = await _run(
        dice: 1,
        goNextResponses: <Object?>[_step(999)],
      );
      expect(calls.where((c) => c.$1 == kDragonGuessRoute), isEmpty);
    });

    test('掷骰被拒 → 立即停手（不再往下掷），仍领可领的奖励', () async {
      final (res, calls) = await _run(
        dice: 5,
        goNextOk: false,
        questMap: <int, dynamic>{
          910001: <String, Object?>{'id': 910001, 'taskClass': 91, 'status': 2},
        },
      );
      expect(calls.where((c) => c.$1 == kDragonGoNextRoute), hasLength(1));
      expect(calls.where((c) => c.$1 == kDragonCommitRoute), hasLength(1));
      expect(res.ok, isFalse);
    });

    test('答题被拒 → 立即停手（不再往下掷）', () async {
      final (res, calls) = await _run(
        dice: 3,
        guessOk: false,
        goNextResponses: <Object?>[_step(5)],
      );
      expect(calls.where((c) => c.$1 == kDragonGoNextRoute), hasLength(1));
      expect(calls.where((c) => c.$1 == kDragonGuessRoute), hasLength(1));
      expect(res.ok, isFalse);
    });

    test('只对 taskClass==91 && status==2 发 commitQuest', () async {
      final (_, calls) = await _run(
        dice: 0,
        questMap: <int, dynamic>{
          910001: <String, Object?>{'id': 910001, 'taskClass': 91, 'status': 2},
          910002: <String, Object?>{'id': 910002, 'taskClass': 91, 'status': 1},
          910003: <String, Object?>{'id': 910003, 'taskClass': 92, 'status': 2},
          910004: <String, Object?>{'id': 910004, 'taskClass': 91, 'status': 3},
          910005: <String, Object?>{'id': 910005, 'taskClass': 91, 'status': 2},
        },
      );
      final ids = calls
          .where((c) => c.$1 == kDragonCommitRoute)
          .map((c) => c.$2['qId'])
          .toList();
      expect(ids, <Object?>[910001, 910005]);
    });

    test('拿不到背包寻宝骰子数量 → 不掷骰（不猜），只领奖', () async {
      final (_, calls) = await _run(
        dice: null,
        questMap: <int, dynamic>{
          910001: <String, Object?>{'id': 910001, 'taskClass': 91, 'status': 2},
        },
      );
      expect(calls.where((c) => c.$1 == kDragonGoNextRoute), isEmpty);
      expect(calls.where((c) => c.$1 == kDragonCommitRoute), hasLength(1));
    });
  });

  group('龙宫寻宝 · 落点解析', () {
    test('dragonTreasure.pos / 顶层 pos / step.endPos 三处都认，去重', () {
      final a = dragonLandings(<String, Object?>{
        'code': 200,
        'dragonTreasure': <String, Object?>{'map': '11', 'pos': 5},
      });
      expect(a, hasLength(1));
      expect(a.single.map, '11');
      expect(a.single.cell, 5);

      final b = dragonLandings(<String, Object?>{
        'code': 200,
        'pos': 28,
        'map': '11',
        'step': <Object?>[
          <String, Object?>{'endPos': 28, 'map': '11', 'point': 2},
        ],
      });
      expect(b, hasLength(1), reason: 'pos 与 step 指向同一格 → 去重');
      expect(b.single.cell, 28);
    });

    test('本地地图表取 event：答题格=2，表/格读不到 → null', () {
      expect(dragonCellEvent(_map11, 5), 2);
      expect(dragonCellEvent(_map11, 28), 0);
      expect(dragonCellEvent(_map11, 999), isNull);
      expect(dragonCellEvent(null, 5), isNull);
    });
  });

  group('龙宫寻宝 · 六面 + 详情', () {
    setUpAll(() async {
      // 真实 Activity 表：2044（龙宫寻宝）到 2026/10/18 结束。
      await FunctionOpenCatalog().load();
    });

    final engine = ExecutabilityEngine(FunctionOpenCatalog());
    final info = getDailyTaskInfo('dragon_treasure')!;

    test('🟢 有寻宝骰子 → 可执行 ·「寻宝骰子 N 个」（无 itemName 回调时退回官方名）', () {
      final r = engine.evaluate(info, _ruleCtx(dice: 5));
      expect(r.stateWord, '可执行');
      expect(r.suffix, '寻宝骰子 5 个');
      expect(r.chipText, '可执行 · 寻宝骰子 5 个');
    });

    test('🟢 后缀的道具名优先从配置（itemName 回调）读', () {
      final r = engine.evaluate(
        info,
        _ruleCtx(dice: 3, itemName: (id) => id == '$kDragonDiceItemId' ? '寻宝骰子·改' : null),
      );
      expect(r.suffix, '寻宝骰子·改 3 个');
    });

    test('🟢 寻宝骰子 0 但还有可领奖励 → 可执行（去领奖）', () {
      final r = engine.evaluate(
        info,
        _ruleCtx(
          dice: 0,
          questMap: <int, dynamic>{
            910001: <String, Object?>{'id': 910001, 'taskClass': 91, 'status': 2},
          },
        ),
      );
      expect(r.executable, isTrue);
      expect(r.stateWord, '可执行');
      expect(r.suffix, '有可领奖励');
    });

    test('🔵 寻宝骰子用尽 + 已领过 + 无待领 → 已完成 ·「今日已领」', () {
      final r = engine.evaluate(
        info,
        _ruleCtx(
          dice: 0,
          questMap: <int, dynamic>{
            910001: <String, Object?>{'id': 910001, 'taskClass': 91, 'status': 3},
          },
        ),
      );
      expect(r.completed, isTrue);
      expect(r.stateWord, '已完成');
      expect(r.suffix, '今日已领');
    });

    test('🔵 寻宝骰子用尽 + 只剩进行中 → 已完成 ·「今日已领」（统一说法）', () {
      final r = engine.evaluate(
        info,
        _ruleCtx(
          dice: 0,
          questMap: <int, dynamic>{
            910001: <String, Object?>{'id': 910001, 'taskClass': 91, 'status': 1},
          },
        ),
      );
      expect(r.completed, isTrue);
      expect(r.stateWord, '已完成');
      expect(r.suffix, '今日已领');
    });

    test('🔴 活动已结束 + 骰子已用完 + 已领过 → 不可执行 ·「活动已结束」（不能显示已完成）', () {
      final r = engine.evaluate(
        info,
        _ruleCtx(
          dice: 0,
          activity: _closedActivity(),
          questMap: <int, dynamic>{
            910001: <String, Object?>{'id': 910001, 'taskClass': 91, 'status': 3},
          },
        ),
      );
      // 回归：以前 `completed` 压过活动门槛，活动结束后仍显示「已完成 · 今日已领」。
      expect(r.completed, isFalse);
      expect(r.executable, isFalse);
      expect(r.stateWord, '不可执行');
      expect(r.suffix, '活动已结束');
    });

    test('🔴 活动已结束：只显示活动原因，不叠「没有寻宝骰子」', () {
      final r = engine.evaluate(
        info,
        _ruleCtx(dice: 0, activity: _closedActivity()),
      );
      expect(r.reasons, <String>['活动已结束']);
      expect(r.stateWord, '不可执行');
      expect(r.suffix, '活动已结束');
    });

    test('🔴 活动已结束 → 不可执行 ·「活动已结束」', () {
      final r = engine.evaluate(info, _ruleCtx(dice: 5, activity: _closedActivity()));
      expect(r.executable, isFalse);
      expect(r.stateWord, '不可执行');
      expect(r.suffix, '活动已结束');
    });

    test('🔴 2026-10-19（2044 到 10/18 结束）→ 不可执行 ·「活动已结束」', () {
      final r = engine.evaluate(
        info,
        _ruleCtx(
          dice: 5,
          now: DateTime(2026, 10, 19, 12),
          catalog: FunctionOpenCatalog(),
          // 先过掉 FunctionOpen 的副本 / 任务门槛，才能验证到活动窗那一段。
          passedLevels: const <int, int>{1: 1, 3: 1, 30030: 1},
          questMap: <int, dynamic>{
            1: <String, Object?>{'status': 3},
          },
        ),
      );
      expect(r.executable, isFalse);
      expect(r.stateWord, '不可执行');
      expect(r.suffix, '活动已结束');
    });

    test('两条规则都判「活动已结束」→ 后缀只出现一次', () {
      final r = engine.evaluate(
        info,
        _ruleCtx(
          dice: 5,
          now: DateTime(2026, 10, 19, 12),
          catalog: FunctionOpenCatalog(),
          passedLevels: const <int, int>{1: 1, 3: 1, 30030: 1},
          questMap: <int, dynamic>{
            1: <String, Object?>{'status': 3},
          },
        ),
      );
      // functionUnlock（game45 → 2044）与 dragonTreasure 各报一次，去重后只剩一条。
      expect(r.reasons, <String>['活动已结束']);
      expect(r.suffix, '活动已结束');
      expect('活动已结束'.allMatches(r.suffix), hasLength(1));
    });

    test('🔴 没有寻宝骰子且无可领 → 不可执行 ·「没有寻宝骰子」', () {
      final r = engine.evaluate(info, _ruleCtx(dice: 0));
      expect(r.executable, isFalse);
      expect(r.stateWord, '不可执行');
      expect(r.suffix, '没有寻宝骰子');
    });

    test('详情：龙宫任务（taskClass==91）逐条一行，可领/已领/进行中', () {
      final c = _ruleCtx(
        dice: 0,
        questMap: <int, dynamic>{
          910001: <String, Object?>{'id': 910001, 'taskClass': 91, 'status': 3},
          910002: <String, Object?>{'id': 910002, 'taskClass': 91, 'status': 2},
          910003: <String, Object?>{'id': 910003, 'taskClass': 91, 'status': 1},
          919999: <String, Object?>{'id': 919999, 'taskClass': 92, 'status': 2},
        },
      );
      final rule = DragonTreasureRule();
      expect(rule.hasDetail(c, info), rule.fullDetail(c, info) != null,
          reason: '有龙宫任务 → 声明详情');
      final r = engine.evaluate(info, c);
      final detail = r.fullDetail;
      expect(detail, isNotNull);
      expect(detail!.summary, '可领 1 条');
      final rows = detail.groups.first.rows;
      expect(rows.map((e) => e.label), <String>['910001', '910002', '910003']);
      expect(rows[0].value, '已领');
      expect(rows[0].tone, DetailTone.done);
      expect(rows[1].value, '可领');
      expect(rows[1].tone, DetailTone.claimable);
      expect(rows[2].value, '进行中');
      expect(rows[2].tone, DetailTone.plain);
    });

    test('拿不到龙宫任务 → 不给详情（不猜）', () {
      final c = _ruleCtx(dice: 5);
      final r = engine.evaluate(info, c);
      expect(r.fullDetail, isNull);
      expect(DragonTreasureRule().hasDetail(c, info), isFalse,
          reason: 'hasDetail 必须与 fullDetail 等价');
    });

    test('详情**不含「刷图频率」**（用户拍板：频率写进任务补充说明）', () {
      final r = engine.evaluate(
        info,
        _ruleCtx(
          dice: 0,
          questMap: <int, dynamic>{
            910001: <String, Object?>{'id': 910001, 'taskClass': 91, 'status': 2},
          },
        ),
      );
      expect(r.fullDetail!.groups.single.title, '龙宫任务');
    });

    test('详情：任务简洁描述 + 奖励内容（不再只显示编号）', () {
      final r = engine.evaluate(
        info,
        _ruleCtx(
          dice: 0,
          questMap: <int, dynamic>{
            9110285: <String, Object?>{'id': 9110285, 'taskClass': 91, 'status': 2},
          },
          tables: (t) => switch (t) {
            'DragonTreasureTask' => <String, Object?>{
                '9110285': <String, Object?>{
                  'id': 4555149,
                  'describe': '寻宝走15个格子',
                  'name': '走的格子数',
                  'rewardId': 10862,
                },
              },
            'Reward' => <String, Object?>{
                '10862': <String, Object?>{
                  'type': 'item',
                  'subType': '101022042',
                  'count': '2',
                },
              },
            'Prop' => <String, Object?>{
                '101022042': <String, Object?>{'name': '龙珠'},
              },
            _ => null,
          },
        ),
      );
      final row = r.fullDetail!.groups.first.rows.single;
      expect(row.label, '寻宝走15个格子 · 龙珠×2');
      expect(row.value, '可领');
      expect(row.tone, DetailTone.claimable);
    });

    test('详情：配置表拿不到 → 退回编号、不显示奖励（不编）', () {
      final r = engine.evaluate(
        info,
        _ruleCtx(
          dice: 0,
          questMap: <int, dynamic>{
            910001: <String, Object?>{'id': 910001, 'taskClass': 91, 'status': 2},
          },
        ),
      );
      expect(r.fullDetail!.groups.first.rows.single.label, '910001');
    });
  });
}

// ---------------------------------------------------------------------------
// 规则 / 详情（六面）
// ---------------------------------------------------------------------------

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
      id: 2044,
      name: '龙宫寻宝',
      shelfTime: '2026/9/22-23:59:59',
      underTime: '2026/10/18-23:59:59',
      weekDay: '0;1;2;3;4;5;6',
      posName: '0;0;game45',
    );

ActivityEntry _closedActivity() => ActivityEntry(
      id: 2044,
      name: '龙宫寻宝',
      shelfTime: '2026/9/1-23:59:59',
      underTime: '2026/9/30-23:59:59',
      weekDay: '0;1;2;3;4;5;6',
      posName: '0;0;game45',
    );

DailyContext _ruleCtx({
  int? dice = 0,
  Map<int, dynamic> questMap = const <int, dynamic>{},
  ActivityEntry? activity,
  String? Function(String propId)? itemName,
  Object? Function(String table)? tables,
  DateTime? now,
  FunctionOpenCatalogBase? catalog,
  Map<int, int> passedLevels = const <int, int>{1: 1, 2: 1, 3: 1, 30030: 1},
}) =>
    DailyContext(
      // 等级 100 + 下面那张「已通关 / 任务已完成」表：先过掉 FunctionOpen 的
      // 等级 / 副本 / 任务门槛，剩下的才是龙宫自己的活动窗与骰子判据。
      slot: SlotInfo(index: 0, roleLevel: 100),
      serverTime: now ?? DateTime(2026, 10, 15),
      catalog: catalog ?? _Catalog(activity: activity ?? _activeActivity()),
      questMap: <int, dynamic>{
        1: <String, Object?>{'status': 3},
        ...questMap,
      },
      passedLevels: passedLevels,
      monthCardData: null,
      liveness: 0,
      bagCount: (id) => id == '$kDragonDiceItemId' ? dice : null,
      itemName: itemName,
      tables: tables,
    );
