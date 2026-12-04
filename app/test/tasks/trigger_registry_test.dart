import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/tasks/task.dart';
import 'package:zm5/tasks/trigger.dart';
import 'package:zm5/tasks/trigger_registry.dart';

/// 触发 / 只读读取注册表：
/// * 调度器只按 `taskType` 查表 → 表里的内容就是「哪些任务能后台自动继续」；
/// * 只有**需要问服务器才知道状态**的任务才登记 `TaskProbe`（红线②：不凭空多读）。

class _NoopTrigger implements TaskTrigger {
  const _NoopTrigger();

  @override
  DateTime? nextAt(DailyContext ctx) => null;

  @override
  Set<TriggerSignal> wakeOn(DailyContext ctx) => const <TriggerSignal>{};
}

class _NoopProbe implements TaskProbe {
  const _NoopProbe();

  @override
  Set<String> get readRoutes => const <String>{};

  @override
  Future<ProbeResult> read(ProbeContext ctx) async => const ProbeResult();
}

DailyContext _ctx() => DailyContext(
  slot: SlotInfo(index: 0),
  serverTime: DateTime(2026, 10, 24),
  catalog: FunctionOpenCatalog(),
  questMap: const <int, dynamic>{},
  passedLevels: const <int, int>{},
  monthCardData: null,
  liveness: 0,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(resetTriggerRegistryForTest);

  test('只登记两个已接入后台的任务', () {
    expect(triggerOf('holiday_welfare'), isNotNull);
    expect(triggerOf('white_dragon'), isNotNull);
    // 其它日常任务**故意不登记**：它们的行为保持不变（退回引擎的 nextCheckAt）。
    expect(triggerOf('dungeon_run'), isNull);
    expect(triggerOf('mail'), isNull);
    expect(triggerOf('不存在的任务'), isNull);
  });

  test('两个任务的信号声明：都听任务结算 / 存档变化 / 活动刷新 / 登录', () {
    const common = <TriggerSignal>{
      TriggerSignal.taskSettled,
      TriggerSignal.saveChanged,
      TriggerSignal.activityChanged,
      TriggerSignal.loginChanged,
    };
    final ctx = _ctx();
    expect(triggerOf('white_dragon')!.wakeOn(ctx), common);
    // 盛典还会听「回到前台」：累计在线型任务在休眠期间也会走完。
    expect(
      triggerOf('holiday_welfare')!.wakeOn(ctx),
      <TriggerSignal>{...common, TriggerSignal.appResumed},
    );
  });

  test('两个任务都不登记 probe（状态在存档镜像里，不额外读服务端）', () {
    expect(probeOf('holiday_welfare'), isNull);
    expect(probeOf('white_dragon'), isNull);
  });

  test('测试登记：可临时加一条，复原后回到内置表', () {
    registerTriggerForTest('mail', const _NoopTrigger());
    registerProbeForTest('mail', const _NoopProbe());
    expect(triggerOf('mail'), isNotNull);
    expect(probeOf('mail'), isNotNull);

    resetTriggerRegistryForTest();
    expect(triggerOf('mail'), isNull);
    expect(probeOf('mail'), isNull);
    expect(triggerOf('white_dragon'), isNotNull, reason: '内置的那两条不受影响');
  });
}
