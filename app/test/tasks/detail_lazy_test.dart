import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/tasks/service/executability_engine.dart';
import 'package:zm5/tasks/task.dart';

/// 详情从「每次判定都算」改成「点开才算」：
/// `evaluate` 只问规则的 `hasDetail`，真正的 `fullDetail` 等读结果
/// `fullDetail` 时才调 —— 详情要扫配置表 / 拼奖励文案，界面刷新不该白算。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  DailyContext ctx() => DailyContext(
    slot: SlotInfo(index: 0),
    serverTime: DateTime(2026, 10, 24),
    catalog: FunctionOpenCatalog(),
    questMap: const <int, dynamic>{},
    passedLevels: const <int, int>{},
    monthCardData: null,
    liveness: 0,
  );

  DailyTaskInfo task(List<String> rules) => DailyTaskInfo(
    type: 'lazy_detail',
    title: '懒生成详情',
    description: '',
    group: '测试',
    routes: const <String>[],
    params: const <TaskParam>[],
    executabilityRules: rules,
  );

  test('判定阶段不生成详情；读 fullDetail 才生成一次', () {
    final engine = ExecutabilityEngine(FunctionOpenCatalog());
    final counting = _CountingDetailRule();
    engine.registerRuleForTest('counting', counting);

    final r = engine.evaluate(task(const <String>['counting']), ctx());
    expect(counting.detailCalls, 0, reason: 'evaluate 不该调 fullDetail');
    expect(r.hasDetail, isTrue, reason: '规则声明的 hasDetail 要带进结果');
    expect(counting.detailCalls, 0, reason: '只读 hasDetail 也不该生成详情');

    final detail = r.fullDetail;
    expect(detail, isNotNull);
    expect(counting.detailCalls, 1, reason: '第一次读 fullDetail 才生成');
  });

  test('多条规则声明详情 → 只用第一条（保持原语义）', () {
    final engine = ExecutabilityEngine(FunctionOpenCatalog());
    final first = _CountingDetailRule();
    final second = _CountingDetailRule();
    engine.registerRuleForTest('first', first);
    engine.registerRuleForTest('second', second);

    final r = engine.evaluate(task(const <String>['first', 'second']), ctx());
    expect(r.hasDetail, isTrue);
    expect(r.fullDetail, isNotNull);
    expect(first.detailCalls, 1, reason: '第一条声明详情的规则生效');
    expect(second.detailCalls, 0, reason: '后面的规则不生成详情');
  });

  test('没有规则声明详情 → hasDetail=false，fullDetail 为 null', () {
    final engine = ExecutabilityEngine(FunctionOpenCatalog());
    engine.registerRuleForTest('silent', _SilentRule());

    final r = engine.evaluate(task(const <String>['silent']), ctx());
    expect(r.hasDetail, isFalse);
    expect(r.fullDetail, isNull);
  });
}

/// 假规则：声明有详情，并给 `fullDetail` 调用计数。
class _CountingDetailRule extends ExecutabilityRule {
  int detailCalls = 0;

  @override
  bool hasDetail(DailyContext ctx, DailyTaskInfo task) => true;

  @override
  TaskDetail? fullDetail(DailyContext ctx, DailyTaskInfo task) {
    detailCalls++;
    return const TaskDetail(<DetailGroup>[
      DetailGroup('测试', <DetailRow>[DetailRow('行', '值')]),
    ]);
  }
}

/// 什么都不覆写的规则（没有详情）。
class _SilentRule extends ExecutabilityRule {}
