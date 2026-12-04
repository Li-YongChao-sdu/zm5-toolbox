import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/services/panel_facts.dart';
import 'package:zm5/tasks/daily_task.dart';
import 'package:zm5/tasks/service/completed_rules.dart';

/// 「已完成」判据表（取代硬编码 switch）。
DailyContext ctx({
  Map<String, dynamic> everyDay = const {},
  Map<String, dynamic> everyWeek = const {},
  Object? leagueDevote,
  Map<int, dynamic> questMap = const {},
  PanelFacts? panel,
}) => DailyContext(
  slot: SlotInfo(index: 0),
  serverTime: DateTime(2026, 1, 1),
  catalog: FunctionOpenCatalog(),
  questMap: questMap,
  passedLevels: null,
  monthCardData: null,
  liveness: 0,
  everyDay: everyDay,
  everyWeek: everyWeek,
  leagueDevote: leagueDevote,
  panel: panel,
);

void main() {
  test('联盟捐献：周计数里任一 ≥1 即已完成', () {
    expect(
      isDailyCompleted(ctx(everyWeek: {'devote': {'1': 1}}), 'union_devote'),
      isTrue,
    );
    expect(
      isDailyCompleted(ctx(everyWeek: {'devote': {'1': 0}}), 'union_devote'),
      isFalse,
    );
    // 旧的 leagueDevote / everyDay 兼容路径
    expect(isDailyCompleted(ctx(leagueDevote: {'a': 2}), 'union_devote'), isTrue);
  });

  test('师徒学艺 / 授课：每日计数 ≥1', () {
    expect(
      isDailyCompleted(ctx(everyDay: {'personFreeLearnNum': 1}), 'apprentice_data'),
      isTrue,
    );
    expect(
      isDailyCompleted(ctx(everyDay: {'personPayLearnNum': 1}), 'apprentice_data'),
      isTrue,
    );
    expect(
      isDailyCompleted(ctx(everyDay: {'personFreeLearnNum': 0}), 'apprentice_data'),
      isFalse,
    );
    // 师徒授课「今天上过没上过」= 官方 `EveryDaySetting.giveLessonCnt`
    // （`TSManager.as:399` / `TeacherVo.remainTeachingNum`）。
    expect(
      isDailyCompleted(ctx(everyDay: {'giveLessonCnt': 1}), 'apprentice_lesson'),
      isTrue,
    );
    // `teachFreeNum` 属**教师节**玩法，不能当授课判据（用了会永远判「没做过」）。
    expect(
      isDailyCompleted(ctx(everyDay: {'teachFreeNum': 1}), 'apprentice_lesson'),
      isFalse,
    );
  });

  test('邮件：不再是「已完成」判据（改为门槛规则「不可执行：无邮件可领」）', () {
    final none = PanelFacts()..mail = {'mails': <Object?>[]};
    expect(isDailyCompleted(ctx(panel: none), 'mail'), isFalse);
  });

  test('quest 状态 3 = 已领', () {
    expect(
      isDailyCompleted(ctx(questMap: {1001: {'status': 3}}), 'quest_commit'),
      isTrue,
    );
    expect(
      isDailyCompleted(ctx(questMap: {1001: {'status': 2}}), 'quest_commit'),
      isFalse,
    );
    // 服务端可能把数字发成字符串：`"3"` 也按已领算。
    expect(
      isDailyCompleted(ctx(questMap: {1001: {'status': '3'}}), 'quest_commit'),
      isTrue,
    );
    expect(
      isDailyCompleted(ctx(questMap: {1001: {'status': '2'}}), 'quest_commit'),
      isFalse,
    );
  });

  test('没登记的 type → 未完成', () {
    expect(isDailyCompleted(ctx(), 'no_such_type'), isFalse);
  });

  group('判据口径（matchesCompletedCheck）', () {
    test('缺键 = 判不了 → **不算命中**（不能拿 asInt(null)=0 当命中）', () {
      // `isZero` 判据在字段根本没下发时，旧实现会判成「命中 = 已完成」。
      expect(
        matchesCompletedCheck(
          ctx(),
          const CompletedCheck(CheckScope.everyDay, 'neverSent', op: CheckOp.isZero),
        ),
        isFalse,
        reason: '字段没下发 = 判不了，不是「已完成」',
      );
    });

    test('键在且为 0 → isZero 命中；为 1 → 不命中', () {
      expect(
        matchesCompletedCheck(
          ctx(everyDay: {'n': 0}),
          const CompletedCheck(CheckScope.everyDay, 'n', op: CheckOp.isZero),
        ),
        isTrue,
      );
      expect(
        matchesCompletedCheck(
          ctx(everyDay: {'n': 1}),
          const CompletedCheck(CheckScope.everyDay, 'n', op: CheckOp.isZero),
        ),
        isFalse,
      );
    });

    test('字典值也遵守 op：`{a:0,b:0}` 是「全 0」→ isZero 命中', () {
      expect(
        matchesCompletedCheck(
          ctx(everyWeek: {'d': {'a': 0, 'b': 0}}),
          const CompletedCheck(CheckScope.everyWeek, 'd', op: CheckOp.isZero),
        ),
        isTrue,
      );
      expect(
        matchesCompletedCheck(
          ctx(everyWeek: {'d': {'a': 0, 'b': 3}}),
          const CompletedCheck(CheckScope.everyWeek, 'd', op: CheckOp.isZero),
        ),
        isFalse,
      );
    });
  });
}
