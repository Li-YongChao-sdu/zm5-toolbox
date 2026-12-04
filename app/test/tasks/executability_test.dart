import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/domain/panel_facts.dart';
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/tasks/service/daily_registry.dart';
import 'package:zm5/tasks/service/executability_engine.dart';
import 'package:zm5/tasks/task.dart';

/// 「已完成」判定：官方**周**计数 `EveryWeekSetting.devote`（联盟捐献）/
/// **日**计数 `EveryDaySetting`（学艺 personFreeLearnNum·personPayLearnNum /
/// 授课 teachFreeNum）。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final engine = ExecutabilityEngine(FunctionOpenCatalog());

  DailyTaskInfo task(String type, {List<String> rules = const ['alreadyCompleted']}) =>
      DailyTaskInfo(
        type: type,
        title: type,
        description: '',
        group: '测试',
        routes: const <String>[],
        params: const <TaskParam>[],
        executabilityRules: rules,
      );

  DailyContext ctx({
    Map<String, dynamic> everyDay = const {},
    Map<String, dynamic> everyWeek = const {},
    Object? leagueDevote,
    bool hasTeacher = false,
    bool hasStudent = false,
    Object? Function(String)? tables,
    DateTime? now,
    FunctionOpenCatalogBase? catalog,
    PanelFacts? panel,
  }) =>
      DailyContext(
        slot: SlotInfo(index: 0),
        serverTime: now ?? DateTime(2026, 1, 1),
        catalog: catalog ?? FunctionOpenCatalog(),
        questMap: const {},
        passedLevels: null,
        monthCardData: null,
        liveness: 0,
        everyDay: everyDay,
        everyWeek: everyWeek,
        leagueDevote: leagueDevote,
        hasTeacher: hasTeacher,
        hasStudent: hasStudent,
        tables: tables,
        panel: panel,
      );

  // 背包满**不是**可执行性规则（2026-10-13 用户拍板）：它是「运行那一刻」的环境
  // 条件，判定在引擎逐步执行的运行期检查里（`engine/pipeline.dart`
  // `_bagSkipReason`）→ 满了就 `⏭ 跳过` 那一步并写明原因。
  // 规则层/运行期各自的用例见 `pipeline_test.dart`「运行期背包检查」。

  // 登高采菊的免费次数规则（状态里必须写明「还剩几次」）。
  final climbTable = <String, Object?>{
    '1': <String, Object?>{'id': 1, 'freeNum': 3},
  };
  Object? climbTables(String t) => t == 'ClimbHigh' ? climbTable : null;
  DailyTaskInfo climbTask() =>
      task('climb_high', rules: const ['climbHighFree']);

  test('登高采菊：可执行时写明「今日剩余 N/3 次」', () {
    final r = engine.evaluate(
      climbTask(),
      ctx(everyDay: {'climbFreeNum': 1}, tables: climbTables),
    );
    expect(r.executable, isTrue);
    expect(r.completed, isFalse);
    expect(r.suffix, contains('剩余 2/3 次'));
  });

  test('登高采菊：免费次数跑完 → 已完成（不是「不可执行」）', () {
    final r = engine.evaluate(
      climbTask(),
      ctx(everyDay: {'climbFreeNum': 3}, tables: climbTables),
    );
    expect(r.completed, isTrue);
    expect(r.reasons, isEmpty);
  });

  test('登高采菊：一次都没跑却没次数（配置/手动跑过）→ 明确不可执行', () {
    final r = engine.evaluate(
      climbTask(),
      ctx(everyDay: {'climbFreeNum': 0}, tables: climbTables),
    );
    expect(r.completed, isFalse);
    expect(r.executable, isTrue, reason: 'freeNum=3 时不该拦');
  });

  test('登高采菊：配置表缺失 → 不拦、不编（规则返回 null）', () {
    final r = engine.evaluate(climbTask(), ctx(everyDay: {'climbFreeNum': 9}));
    expect(r.executable, isTrue);
    expect(r.suffix, isNot(contains('剩余')), reason: '没有表就不说剩余');
  });

  test('联盟贡献：本周捐过（everyWeekSetting.devote，官方源）→ 已完成', () {
    final r = engine.evaluate(
      task('union_devote'),
      ctx(everyWeek: {
        'devote': {'1': 1},
      }),
    );
    expect(r.completed, isTrue);
    expect(r.executable, isFalse);
    expect(r.reasons, contains('今日已完成'));
  });

  test('联盟贡献：league.leagueDevote（entry）也判已完成', () {
    final r = engine.evaluate(
      task('union_devote'),
      ctx(leagueDevote: {'1': 2}),
    );
    expect(r.completed, isTrue);
  });

  test('联盟贡献：旧的 everyDaySetting.leagueDevote 仍兼容', () {
    final r = engine.evaluate(
      task('union_devote'),
      ctx(everyDay: {
        'leagueDevote': {'1': 1},
      }),
    );
    expect(r.completed, isTrue);
  });

  test('联盟贡献：未捐过 → 未完成、可执行', () {
    final r = engine.evaluate(task('union_devote'), ctx());
    expect(r.completed, isFalse);
    expect(r.executable, isTrue);
  });

  test('学艺：免费/点券次数任一 >0 → 已完成（字符串计数也认）', () {
    expect(
        engine
            .evaluate(task('apprentice_data'),
                ctx(everyDay: {'personFreeLearnNum': '1'}))
            .completed,
        isTrue);
    expect(
        engine
            .evaluate(task('apprentice_data'),
                ctx(everyDay: {'personPayLearnNum': 1}))
            .completed,
        isTrue);
    expect(engine.evaluate(task('apprentice_data'), ctx()).completed, isFalse);
  });

  test('授课：giveLessonCnt >=1 → 已完成', () {
    expect(
        engine
            .evaluate(task('apprentice_lesson'),
                ctx(everyDay: {'giveLessonCnt': 1}))
            .completed,
        isTrue);
    expect(
        engine.evaluate(task('apprentice_lesson'), ctx()).completed, isFalse);
  });

  test('未配置已完成规则的任务不受影响', () {
    final r = engine.evaluate(
      DailyTaskInfo(
        type: 'apprentice_lesson',
        title: 't',
        description: '',
        group: 'c',
        routes: const [],
        params: const [],
        executabilityRules: const [],
      ),
      ctx(everyDay: {'giveLessonCnt': 9}),
    );
    expect(r.completed, isFalse);
  });

  group('师徒关系规则（学艺需师父 / 授课需徒弟）', () {
    test('学艺：没有师父 → 不可执行，红色提示', () {
      final r = engine.evaluate(
          task('apprentice_data', rules: const ['teacherStudent']),
          ctx(hasTeacher: false));
      expect(r.executable, isFalse);
      expect(r.reasons, contains('未拜师'));
    });

    test('学艺：有师父（info.masterUid 非空）→ 可执行', () {
      final r = engine.evaluate(
          task('apprentice_data', rules: const ['teacherStudent']),
          ctx(hasTeacher: true));
      expect(r.executable, isTrue, reason: r.reasons.join(';'));
    });

    test('授课：没有徒弟 → 不可执行，红色提示', () {
      final r = engine.evaluate(
          task('apprentice_lesson', rules: const ['teacherStudent']),
          ctx(
            hasStudent: false,
            // 判据读当场拉到的关系数据（`my.apprenticeCnt`），不再读 `userdata`
            // （进档那条简单数据根本没有 `userdata`，2026-10-27 修）。
            panel: PanelFacts()
              ..apprentice = <String, Object?>{
                'my': <String, Object?>{'apprenticeCnt': 0},
              },
          ));
      expect(r.executable, isFalse);
      expect(r.reasons, contains('未收徒'));
    });

    test('授课：有徒弟（只有 apprenticeCnt）→ 可执行', () {
      final r = engine.evaluate(
          task('apprentice_lesson', rules: const ['teacherStudent']),
          ctx(
            hasStudent: false, // 存档里的旧布尔是过期的 false，不该拦住
            panel: PanelFacts()
              ..apprentice = <String, Object?>{
                'my': <String, Object?>{'apprenticeCnt': 3},
              },
          ));
      expect(r.executable, isTrue, reason: r.reasons.join(';'));
    });

    test('授课：关系数据没拉到（判不了）→ 不拦，交给服务端', () {
      final r = engine.evaluate(
          task('apprentice_lesson', rules: const ['teacherStudent']),
          ctx(hasStudent: false));
      expect(r.executable, isTrue, reason: r.reasons.join(';'));
    });

    test('授课：有徒弟 → 可执行', () {
      final r = engine.evaluate(
          task('apprentice_lesson', rules: const ['teacherStudent']),
          ctx(hasStudent: true));
      expect(r.executable, isTrue, reason: r.reasons.join(';'));
    });
  });

  /// **注册表键名守卫**：`daily_registry` 里每个任务挂的 `ruleKey` 都必须在
  /// [ExecutabilityEngine] 里注册过。拼错 / 漏挂 → 那条门槛被**无声丢弃**
  /// （该拦不拦，用户在点了之后才发现）；引擎里的 `assert` 会让这里直接红。
  test('每个任务的 executabilityRules 键都已在引擎注册', () {
    expect(dailyTaskRegistry, isNotEmpty);
    for (final e in dailyTaskRegistry.entries) {
      final info = e.value();
      expect(
        () => engine.evaluate(info, ctx()),
        returnsNormally,
        reason: '${e.key} 的规则键有未注册的：${info.executabilityRules}',
      );
    }
  });

  /// 第 4 态「待完成」（黄）的判定顺序：**completed > check（真门槛）> pending > 可执行**。
  group('四态判定顺序（completed > check > pending > 可执行；活动窗原因例外）', () {
    Object? livenessTables(String t) => t == 'LivenessReward'
        ? <String, Object?>{
            '1': <String, Object?>{
              'id': 1,
              'activePoint': 30,
              'livenessType': 0,
              'count': '5',
            },
          }
        : null;

    test('已完成压过待完成：今天领过了 → 显示「已完成」（不是「待完成」）', () {
      final r = engine.evaluate(
        task('union_devote', rules: const ['alreadyCompleted', 'livenessReward']),
        ctx(everyWeek: {'devote': {'1': 1}}, tables: livenessTables),
      );
      expect(r.completed, isTrue);
      expect(r.stateWord, '已完成');
    });

    test('真门槛压过待完成：未购买月卡 + 活跃度还差 → 显示「不可执行」（不是「待完成」）', () {
      final r = engine.evaluate(
        task('month_card', rules: const ['monthCard', 'livenessReward']),
        ctx(tables: livenessTables),
      );
      expect(r.pending, isTrue, reason: '活跃度确实还差（pending 被算出）');
      expect(r.reasons, contains('未购买月卡'));
      expect(r.stateWord, '不可执行');
      expect(r.executable, isFalse);
    });

    test('待完成：没有真门槛、也没完成 → 显示「待完成」且不可执行', () {
      final r = engine.evaluate(
        task('liveness_reward', rules: const ['livenessReward']),
        ctx(tables: livenessTables),
      );
      expect(r.pending, isTrue);
      expect(r.completed, isFalse);
      expect(r.reasons, isEmpty);
      expect(r.stateWord, '待完成');
      expect(r.executable, isFalse);
      expect(r.suffix, contains('活跃度还差 30 点'));
    });
  });

  group('原因去重（同一件事只说一次）', () {
    // 活动还没开始（2026/12/1 开始），两条规则都会给出「活动未开放」。
    final act = ActivityEntry(
      id: 1,
      name: '测试活动',
      shelfTime: '2026/12/1-00:00:00',
      underTime: '2026/12/8-23:59:59',
      weekDay: '0;1;2;3;4;5;6',
      posName: '',
    );

    DailyTaskInfo gated() => DailyTaskInfo(
          type: 'dup_gate',
          title: 'dup',
          description: '',
          group: '测试',
          routes: const <String>[],
          params: const <TaskParam>[],
          activityId: 1,
          executabilityRules: const <String>['functionUnlock', 'activityOpen'],
        );

    test('两条规则同原因 → reasons / suffix 只出现一次', () {
      final e = ExecutabilityEngine(_DupCatalog(act));
      final r = e.evaluate(gated(), ctx(now: DateTime(2026, 10, 19, 12), catalog: _DupCatalog(act)));
      expect(r.executable, isFalse);
      expect(r.reasons, <String>['活动未开放']);
      expect(r.suffix, '活动未开放');
      expect(r.stateWord, '不可执行');
    });

    test('ExecutabilityResult.fail 同样保序去重', () {
      final r = ExecutabilityResult.fail(<String>['活动已结束', '活动已结束', '需 30 级']);
      expect(r.reasons, <String>['活动已结束', '需 30 级']);
      expect(r.suffix, '活动已结束；需 30 级');
    });
  });
}

/// 最小 catalog：`checkUnlocked` 恒给「活动未开放」，`getActivity` 返回同一活动行。
class _DupCatalog implements FunctionOpenCatalogBase {
  _DupCatalog(this.activity);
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
      UnlockResult.fail('活动未开放');
}
