import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/tasks/service/rules/memo_rule.dart';
import 'package:zm5/tasks/task.dart';

/// [MemoStatusRule]：一次判定内同一个 ctx + 同一个 task 只算一遍状态。
class _CountingRule extends MemoStatusRule {
  _CountingRule(this.result);

  final RuleStatus result;
  int calls = 0;

  @override
  RuleStatus statusOf(DailyContext ctx, DailyTaskInfo task) {
    calls++;
    return result;
  }
}

void main() {
  DailyContext daily() => DailyContext(
    slot: SlotInfo(index: 0),
    serverTime: DateTime(2026, 10, 21, 12),
    catalog: FunctionOpenCatalog(),
    questMap: const <int, dynamic>{},
    passedLevels: null,
    monthCardData: null,
    liveness: 0,
  );

  const taskA = DailyTaskInfo(
    type: 'a',
    title: '任务 A',
    description: '',
    group: '其他',
    routes: <String>[],
    params: <TaskParam>[],
    executabilityRules: <String>[],
  );
  const taskB = DailyTaskInfo(
    type: 'b',
    title: '任务 B',
    description: '',
    group: '其他',
    routes: <String>[],
    params: <TaskParam>[],
    executabilityRules: <String>[],
  );

  test('同一 ctx + 同一 task：三个方法只算 1 次', () {
    final rule = _CountingRule((
      known: true,
      completed: false,
      blocked: '不可执行原因',
      inline: '剩 3 次免费',
    ));
    final ctx = daily();

    // 顺序与引擎一致：isCompleted → check → inlineDetail。
    expect(rule.isCompleted(ctx, taskA), isFalse);
    expect(rule.check(ctx, taskA), '不可执行原因');
    expect(rule.inlineDetail(ctx, taskA), '剩 3 次免费');
    expect(rule.calls, 1);
  });

  test('换 task 会重算；再换回原 task 也重算（缓存只认最近一组）', () {
    final rule = _CountingRule((
      known: true,
      completed: true,
      blocked: null,
      inline: '全部达标',
    ));
    final ctx = daily();

    expect(rule.isCompleted(ctx, taskA), isTrue);
    expect(rule.isCompleted(ctx, taskB), isTrue);
    expect(rule.calls, 2);
    expect(rule.status(ctx, taskA).inline, '全部达标');
    expect(rule.calls, 3);
  });

  test('换 ctx 会重算', () {
    final rule = _CountingRule((
      known: true,
      completed: true,
      blocked: null,
      inline: '全部达标',
    ));
    final first = daily();
    final second = daily();

    expect(rule.isCompleted(first, taskA), isTrue);
    expect(rule.isCompleted(second, taskA), isTrue);
    expect(rule.calls, 2);
  });

  test('known == false：check / inlineDetail 返回 null，且不误报已完成', () {
    final rule = _CountingRule((
      known: false,
      completed: true,
      blocked: '不该出现的原因',
      inline: '不该出现的后缀',
    ));
    final ctx = daily();

    expect(rule.isCompleted(ctx, taskA), isFalse);
    expect(rule.check(ctx, taskA), isNull);
    expect(rule.inlineDetail(ctx, taskA), isNull);
    expect(rule.calls, 1);
  });
}
