import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/services/panel_facts.dart';
import 'package:zm5/tasks/daily_task.dart';
import 'package:zm5/tasks/service/executability_engine.dart';

/// 竞技场 / 斗宠大会四个任务的**六面**（`rules/arena.dart`）：
/// 可执行 / 已完成 / 不可执行 + 后缀 + 边界。

const _challenge = <String, Object?>{
  '1': <String, Object?>{'id': 1, 'jjcChallengeNum': '10;5;5;5;5;10;10'},
  '2': <String, Object?>{'id': 2, 'jjcChallengeNum': '10;5;5;5;5;10;10'},
};
const _challengeApply = <String, Object?>{
  '1': <String, Object?>{
    'id': '1',
    'level': 30,
    'applyStartTime': '5-16:00:00',
    'applyEndTime': '7-22:00:00',
  },
  '2': <String, Object?>{
    'id': '2',
    // 宠物上阵门槛（斗宠）——真服配置 = 24。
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

/// 可控 catalog：`lockedReason` 非空 → `functionUnlock` 判为未解锁。
class _Catalog implements FunctionOpenCatalogBase {
  _Catalog({this.lockedReason});
  final String? lockedReason;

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
  }) =>
      lockedReason == null ? UnlockResult.unlocked() : UnlockResult.fail(lockedReason!);
}

DailyTaskInfo _task(
  String type, {
  String? functionOpenName,
  required List<String> rules,
  TaskStatusCopy? copy,
}) =>
    DailyTaskInfo(
      type: type,
      title: type,
      description: '',
      group: '竞技',
      routes: const [],
      params: const [],
      functionOpenName: functionOpenName,
      executabilityRules: rules,
      statusCopy: copy,
    );

DailyContext _ctx({
  DateTime? now,
  Map<String, Object?>? arenaSetting,
  Map<String, Object?>? petArenaSetting,
  Map<String, dynamic>? everyWeek,
  PanelFacts? panel,
  int applyArena = 0,
  int applyPet = 0,
  String? lockedReason,
  Object? Function(String)? tablesFor,
}) =>
    DailyContext(
      slot: SlotInfo(index: 0),
      serverTime: now ?? DateTime(2026, 10, 12, 12), // 周一
      catalog: _Catalog(lockedReason: lockedReason),
      questMap: const {},
      passedLevels: const {},
      monthCardData: null,
      liveness: 0,
      everyWeek: everyWeek ?? const <String, dynamic>{},
      arenaSetting: arenaSetting,
      petArenaSetting: petArenaSetting,
      panel: panel,
      applyForArenaTime: applyArena,
      applyForPetArenaTime: applyPet,
      tables: tablesFor ?? _tables,
    );

/// 日常页跑前只传的 `everyWeekSetting` 桶（`arena` / `petArena` 计数在里面）。
Map<String, dynamic> _weekOf(Map<String, Object?> arenaSetting,
        [Map<String, Object?>? petArenaSetting]) =>
    <String, dynamic>{
      'arenaSetting': arenaSetting,
      'petArenaSetting': ?petArenaSetting,
    };

/// 一份「跑前事实」：只带斗宠**上阵阵容**里的宠物条数（斗宠可执行判据）。
PanelFacts _lineup(int count) => PanelFacts()..petLineupCount = count;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final engine = ExecutabilityEngine(FunctionOpenCatalog());

  final arenaBattle = _task(
    'arena',
    functionOpenName: 'arena',
    rules: const <String>['functionUnlock', 'arenaFree'],
    copy: const TaskStatusCopy(done: '今日次数已用尽'),
  );

  group('竞技场（打）三态', () {
    test('everyWeek 桶带 arenaSetting（日常页跑前路径）→ 可执行 ·「今日剩余 N 场」', () {
      // 日常页的 DailyContext **不传 `arenaSetting` 字段**，只传 `everyWeek` 桶 ——
      // 取源必须能从桶里读到（真服实测：进档整档 everyWeekSetting.arenaSetting）。
      // 周一上限 5，已打 2 → 剩余 3。
      final r = engine.evaluate(
        arenaBattle,
        _ctx(everyWeek: _weekOf(<String, Object?>{
          'week': <String, Object?>{'1': 2},
        })),
      );
      expect(r.executable, isTrue);
      expect(r.completed, isFalse);
      expect(r.stateWord, '可执行');
      expect(r.suffix, '剩余 3 场');
      expect(r.chipText, '可执行 · 剩余 3 场');
    });

    test('镜像也有（跑完后）→ 用镜像算剩余', () {
      final r = engine.evaluate(
        arenaBattle,
        _ctx(arenaSetting: <String, Object?>{
          'week': <String, Object?>{'1': 1},
        }),
      );
      expect(r.stateWord, '可执行');
      expect(r.suffix, '剩余 4 场');
    });

    test('镜像 / everyWeek 都没有 → 可执行 **不带后缀**（不谎报满场）', () {
      final r = engine.evaluate(arenaBattle, _ctx());
      expect(r.executable, isTrue);
      expect(r.completed, isFalse);
      expect(r.stateWord, '可执行');
      expect(r.suffix, isEmpty);
      expect(r.chipText, '可执行');
    });

    test('进了档、但本周没打过（服务端省略 arenaSetting）→ 照给「剩余 N 场」', () {
      // 真服整档实录：本周没打过时 `everyWeekSetting` 里**没有** `arenaSetting` 这块
      // （零值 key 被服务端省略）—— 那不是判不了，是已打 0（用户 2026-10-20）。
      final r = engine.evaluate(
        arenaBattle,
        _ctx(everyWeek: <String, dynamic>{
          'resetTime': 1792346570481,
          'shopBuyCount': <String, Object?>{},
        }),
      );
      expect(r.executable, isTrue);
      expect(r.completed, isFalse);
      expect(r.suffix, '剩余 5 场', reason: '周一上限 5，本周没打过 → 剩余 5');
    });

    test('免费场次跑完 → 已完成 ·「今日次数已用尽」', () {
      final r = engine.evaluate(
        arenaBattle,
        _ctx(arenaSetting: <String, Object?>{
          'week': <String, Object?>{'1': 5},
        }),
      );
      expect(r.completed, isTrue);
      expect(r.stateWord, '已完成');
      expect(r.suffix, '今日次数已用尽');
    });

    test('everyWeek 桶判已打满 → 已完成（`arenaSetting` 字段为空也能判）', () {
      final r = engine.evaluate(
        arenaBattle,
        _ctx(everyWeek: _weekOf(<String, Object?>{
          'week': <String, Object?>{'1': 5},
        })),
      );
      expect(r.completed, isTrue);
      expect(r.stateWord, '已完成');
    });

    test('当天上限为 0 且一次没打 → **不能**算「已完成」（`used > 0` 守卫）', () {
      // 某天 `jjcChallengeNum` 配成 0（或存档计数越界导致 `left` 被夹成 0）时，
      // 旧实现只看 `left <= 0` → 会把一次没打的账号误标成「已完成」。真服当前配置
      // 没有 0 值这天，但这是必须挡住的口径漂移。
      final r = engine.evaluate(
        arenaBattle,
        _ctx(
          everyWeek: _weekOf(<String, Object?>{'week': <String, Object>{}}),
          tablesFor: (t) => t == 'Challenge'
              ? <String, Object?>{
                  '1': <String, Object?>{
                    'id': 1,
                    'jjcChallengeNum': '10;0;5;5;5;10;10',
                  },
                }
              : (t == 'ChallengeApply' ? _challengeApply : null),
        ),
      );
      expect(r.completed, isFalse, reason: '一次都没打，不能叫「已完成」');
      expect(r.stateWord, '可执行');
      expect(r.suffix, isEmpty);
    });

    test('功能未开启（等级不足）→ 不可执行', () {
      // `functionUnlock` 用的是**引擎自己的 catalog**（不是 ctx 的），故这里另造一个引擎。
      final locked = ExecutabilityEngine(_Catalog(lockedReason: '需 30 级'));
      final r = locked.evaluate(arenaBattle, _ctx(lockedReason: '需 30 级'));
      expect(r.executable, isFalse);
      expect(r.completed, isFalse);
      expect(r.stateWord, '不可执行');
      expect(r.suffix, contains('需 30 级'));
    });

    test('斗宠用 petArenaSetting 判已完成', () {
      final pet = _task(
        'pet_arena',
        functionOpenName: 'arenaPet',
        rules: const <String>['functionUnlock', 'arenaFree'],
        copy: const TaskStatusCopy(done: '今日次数已用尽'),
      );
      final r = engine.evaluate(
        pet,
        _ctx(petArenaSetting: <String, Object?>{
          'week': <String, Object?>{'1': 5},
        }),
      );
      expect(r.completed, isTrue);
      expect(r.stateWord, '已完成');
    });

    test('斗宠：竞技场 arenaSetting 非空也不能误判斗宠（用 petArenaSetting）', () {
      final pet = _task(
        'pet_arena',
        functionOpenName: 'arenaPet',
        rules: const <String>['functionUnlock', 'arenaFree'],
        copy: const TaskStatusCopy(done: '今日次数已用尽'),
      );
      final r = engine.evaluate(
        pet,
        _ctx(arenaSetting: <String, Object?>{
          'week': <String, Object?>{'1': 5},
        }),
      );
      // 斗宠自己没有 petArenaSetting → 判不了 → 可执行无后缀（不被竞技场数据污染）。
      expect(r.completed, isFalse);
      expect(r.stateWord, '可执行');
      expect(r.suffix, isEmpty);
    });
  });

  group('斗宠「上阵阵容不足 3 只」（存档 info.petTeam）', () {
    final petArena = _task(
      'pet_arena',
      functionOpenName: 'arenaPet',
      rules: const <String>['functionUnlock', 'arenaFree'],
      copy: const TaskStatusCopy(
        done: '今日次数已用尽',
        blocked: '阵容不足 3 只',
      ),
    );

    test('上阵阵容为空（0）→ 不可执行 ·「阵容不足 3 只」', () {
      final r = engine.evaluate(petArena, _ctx(panel: _lineup(0)));
      expect(r.executable, isFalse);
      expect(r.stateWord, '不可执行');
      expect(r.suffix, '阵容不足 3 只');
    });

    test('上阵 1 只 → 不可执行（不足 3 只）', () {
      final r = engine.evaluate(petArena, _ctx(panel: _lineup(1)));
      expect(r.executable, isFalse);
      expect(r.stateWord, '不可执行');
      expect(r.suffix, '阵容不足 3 只');
    });

    test('上阵 2 只 → 不可执行（差 1 只也不能打）', () {
      final r = engine.evaluate(petArena, _ctx(panel: _lineup(2)));
      expect(r.executable, isFalse);
      expect(r.stateWord, '不可执行');
      expect(r.suffix, '阵容不足 3 只');
    });

    test('上阵 3 只 → 不因阵容被拦（等级门槛不归我们判）', () {
      final r = engine.evaluate(petArena, _ctx(panel: _lineup(3)));
      expect(r.executable, isTrue);
      expect(r.stateWord, '可执行');
    });

    test('读不到上阵阵容（未进档）→ 判不了不拦（不谎报不可执行）', () {
      final r = engine.evaluate(petArena, _ctx());
      expect(r.executable, isTrue);
      expect(r.stateWord, '可执行');
    });

    test('竞技场**不受**上阵阵容影响（只斗宠有）', () {
      final arena = _task(
        'arena',
        functionOpenName: 'arena',
        rules: const <String>['functionUnlock', 'arenaFree'],
        copy: const TaskStatusCopy(done: '今日次数已用尽'),
      );
      final r = engine.evaluate(arena, _ctx(panel: _lineup(0)));
      expect(r.executable, isTrue);
      expect(r.stateWord, '可执行');
    });

    test('竞技场 / 斗宠打图**不做 ⓘ 详情**（频率在任务补充说明里）', () {
      final arena = _task(
        'arena',
        functionOpenName: 'arena',
        rules: const <String>['functionUnlock', 'arenaFree'],
        copy: const TaskStatusCopy(done: '今日次数已用尽'),
      );
      expect(engine.evaluate(arena, _ctx()).fullDetail, isNull);
      expect(engine.evaluate(petArena, _ctx(panel: _lineup(3))).fullDetail, isNull);
    });
  });

  group('报名三态', () {
    final arenaApply = _task(
      'arena_apply',
      rules: const <String>['arenaApply'],
      copy: const TaskStatusCopy(
        ready: '可报名',
        done: '已报名',
        blocked: '不在报名时段',
      ),
    );

    test('在报名时段且未报名 → 可执行 ·「可报名」（时段在任务补充说明里）', () {
      final r = engine.evaluate(
        arenaApply,
        _ctx(now: DateTime(2026, 10, 17, 12, 0)), // 周六
      );
      expect(r.executable, isTrue);
      expect(r.stateWord, '可执行');
      expect(r.suffix, '可报名');
      expect(r.chipText, '可执行 · 可报名');
      // 用户拍板：报名**不做 ⓘ 详情**（时段写进任务 description）。
      expect(r.fullDetail, isNull);
    });

    test('已报名（applyForArenaTime>0）→ 已完成 ·「已报名」', () {
      final r = engine.evaluate(
        arenaApply,
        _ctx(now: DateTime(2026, 10, 12, 12, 0), applyArena: 3),
      );
      expect(r.completed, isTrue);
      expect(r.stateWord, '已完成');
      expect(r.suffix, '已报名');
    });

    test('不在报名时段（周一）→ 不可执行 ·「不在报名时段」', () {
      final r = engine.evaluate(arenaApply, _ctx());
      expect(r.executable, isFalse);
      expect(r.stateWord, '不可执行');
      expect(r.suffix, '不在报名时段');
    });

    test('周日 22:00 后 → 不可执行（边界外的窄口）', () {
      final r = engine.evaluate(
        arenaApply,
        _ctx(now: DateTime(2026, 10, 18, 22, 1)),
      );
      expect(r.executable, isFalse);
      expect(r.stateWord, '不可执行');
    });

    test('斗宠报名用 applyForPetArenaTime 判已完成', () {
      final pet = _task(
        'pet_arena_apply',
        rules: const <String>['arenaApply'],
        copy: const TaskStatusCopy(done: '已报名', blocked: '不在报名时段'),
      );
      final r = engine.evaluate(
        pet,
        _ctx(now: DateTime(2026, 10, 12, 12, 0), applyPet: 1),
      );
      expect(r.completed, isTrue);
      expect(r.suffix, '已报名');
    });

    test('等级不足（functionUnlock 表态）→ 不可执行 ·「需 30 级」，压过时段', () {
      // `functionUnlock` 用的是**引擎构造时注入的 catalog**（不是 ctx.catalog），
      // 所以要单造一个「都判未解锁」的引擎来测。
      final locked = ExecutabilityEngine(_Catalog(lockedReason: '需 30 级'));
      final apply = _task(
        'arena_apply',
        functionOpenName: 'arena',
        rules: const <String>['functionUnlock', 'arenaApply'],
        copy: const TaskStatusCopy(blocked: '不在报名时段'),
      );
      // 周六 12:00 本在报名时段内，但等级门槛先报出来。
      final r = locked.evaluate(apply, _ctx(now: DateTime(2026, 10, 17, 12, 0)));
      expect(r.executable, isFalse);
      expect(r.stateWord, '不可执行');
      expect(r.suffix, '需 30 级');
      expect(r.fullDetail, isNull);
    });
  });
}
