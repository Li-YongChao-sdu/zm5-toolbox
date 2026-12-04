import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/core/clock.dart';
import 'package:zm5/engine/events.dart';
import 'package:zm5/services/run_trace.dart';

/// 执行进度（任务框点亮）的数据源：事件 → 逐方案 / 逐步骤状态。
void main() {
  test('planStart → stepStart → stepFinish → accountFinish 组装进度', () {
    final t = RunTrace();
    t.onEvent(const EngineEvent(RunPhase.runStart));
    expect(t.running, isTrue);

    t.onEvent(
      const EngineEvent(
        RunPhase.planStart,
        accountId: 'a1',
        slot: 0,
        planId: 'p1',
        planName: '日常',
        stepCount: 3,
      ),
    );
    final p = t.planOf('a1', 0, 'p1')!;
    expect(p.planName, '日常');
    expect(p.stepCount, 3);
    expect(p.summary, '运行中');

    t.onEvent(
      const EngineEvent(
        RunPhase.stepStart,
        accountId: 'a1',
        slot: 0,
        planId: 'p1',
        stepIndex: 0,
        stepCount: 3,
        title: '联盟贡献',
      ),
    );
    expect(p.statusOf(0), StepStatus.running);
    expect(p.currentTitle, '联盟贡献');
    expect(p.summary, contains('联盟贡献'));

    t.onEvent(
      const EngineEvent(
        RunPhase.stepFinish,
        accountId: 'a1',
        slot: 0,
        planId: 'p1',
        stepIndex: 0,
        title: '联盟贡献',
      ),
    );
    expect(p.statusOf(0), StepStatus.done);

    // 不可执行 = 跳过（视为成功），失败 = failed。
    t.onEvent(
      const EngineEvent(
        RunPhase.stepFinish,
        accountId: 'a1',
        slot: 0,
        planId: 'p1',
        stepIndex: 1,
        title: '师徒学艺',
        skipped: true,
      ),
    );
    expect(p.statusOf(1), StepStatus.skipped);
    t.onEvent(
      const EngineEvent(
        RunPhase.stepFinish,
        accountId: 'a1',
        slot: 0,
        planId: 'p1',
        stepIndex: 2,
        title: 'Boss',
        ok: false,
        message: '失败',
      ),
    );
    expect(p.statusOf(2), StepStatus.failed);
    expect(p.doneCount, 2, reason: '完成 + 跳过都算「已了结」');
    expect(p.failCount, 1);

    t.onEvent(
      const EngineEvent(
        RunPhase.accountFinish,
        accountId: 'a1',
        slot: 0,
        planId: 'p1',
      ),
    );
    expect(p.finished, isTrue);
    expect(p.summary, '已完成 2/3 · 1 项失败');

    t.onEvent(const EngineEvent(RunPhase.runFinish));
    expect(t.running, isFalse);
  });

  test('连接失败（一条步骤都没报）→ aborted', () {
    final t = RunTrace();
    t.onEvent(
      const EngineEvent(
        RunPhase.planStart,
        accountId: 'a1',
        slot: 1,
        planId: 'p',
        planName: '日常',
        stepCount: 2,
      ),
    );
    t.onEvent(
      const EngineEvent(
        RunPhase.accountFinish,
        accountId: 'a1',
        slot: 1,
        planId: 'p',
        ok: false,
        message: 'Connection timed out',
      ),
    );
    final p = t.planOf('a1', 1, 'p')!;
    expect(p.aborted, isTrue);
    expect(p.summary, contains('连接失败'));
    expect(t.plansOfSlot('a1', 1), hasLength(1));
    expect(t.plansOfSlot('a1', 0), isEmpty);
  });

  test('runStart 不清空历史（只重置本次涉及的计划）', () {
    final t = RunTrace();
    t.onEvent(
      const EngineEvent(
        RunPhase.planStart,
        accountId: 'a1',
        slot: 0,
        planId: 'p',
        stepCount: 1,
      ),
    );
    t.onEvent(
      const EngineEvent(
        RunPhase.accountFinish,
        accountId: 'a1',
        slot: 0,
        planId: 'p',
      ),
    );
    expect(t.planOf('a1', 0, 'p')!.finished, isTrue);

    // 第二次执行（比如日常单跑另一个方案）：旧结果必须保留。
    t.onEvent(const EngineEvent(RunPhase.runStart));
    expect(t.planOf('a1', 0, 'p'), isNotNull, reason: '不清空：批量结果不该被日常单跑抹掉');
    t.onEvent(
      const EngineEvent(
        RunPhase.planStart,
        accountId: 'a1',
        slot: 1,
        planId: 'q',
        stepCount: 2,
      ),
    );
    expect(t.planOf('a1', 0, 'p'), isNotNull);
    expect(t.planOf('a1', 1, 'q'), isNotNull);

    // 同一个方案再跑 → 只重置它自己。
    t.onEvent(
      const EngineEvent(
        RunPhase.planStart,
        accountId: 'a1',
        slot: 0,
        planId: 'p',
        stepCount: 1,
      ),
    );
    expect(t.planOf('a1', 0, 'p')!.finished, isFalse);
  });

  test('时间标签：跑完带 HH:mm', () {
    final t = RunTrace();
    t.onEvent(
      const EngineEvent(
        RunPhase.planStart,
        accountId: 'a',
        slot: 0,
        planId: 'p',
        stepCount: 1,
      ),
    );
    final p = t.planOf('a', 0, 'p')!;
    expect(p.at, isNotNull);
    expect(p.timeLabel, matches(RegExp(r'^\d{2}:\d{2}$')));
  });

  test('注入时钟：planStart 的 at / timeLabel 用假时间', () {
    final clock = FakeClock(DateTime(2026, 10, 24, 9, 5));
    final t = RunTrace(clock: clock);
    t.onEvent(
      const EngineEvent(
        RunPhase.planStart,
        accountId: 'a',
        slot: 0,
        planId: 'p',
        stepCount: 1,
      ),
    );
    final p = t.planOf('a', 0, 'p')!;
    expect(p.at, DateTime(2026, 10, 24, 9, 5));
    expect(p.timeLabel, '09:05');
  });

  group('reorder 拖拽：状态跟随步骤走，不串台', () {
    PlanTrace trace() => PlanTrace(
      accountId: 'a',
      slot: 0,
      planId: 'p',
      planName: '日常',
      stepCount: 3,
    );

    test('整组状态按 removeAt/insert 移动', () {
      final p = trace();
      p.steps[0] = StepStatus.done;
      p.steps[1] = StepStatus.failed;
      p.steps[2] = StepStatus.skipped;
      p.reorder(0, 2);
      expect(p.statusOf(0), StepStatus.failed);
      expect(p.statusOf(1), StepStatus.skipped);
      expect(p.statusOf(2), StepStatus.done);
    });

    test('红色跟着原任务走，新位置不残留红色', () {
      final p = trace();
      p.steps[1] = StepStatus.failed;
      p.reorder(0, 1);
      expect(p.statusOf(0), StepStatus.failed, reason: '原第 1 步的红色挪到第 0 位');
      expect(p.statusOf(1), StepStatus.pending);
      expect(p.statusOf(2), StepStatus.pending);
    });

    test('currentIndex 按同一映射换算', () {
      final p = trace();
      p.steps[0] = StepStatus.running;
      p.currentIndex = 0;
      p.reorder(0, 2);
      expect(p.currentIndex, 2);
    });

    test('oldIndex == newIndex 时不动', () {
      final p = trace();
      p.steps[1] = StepStatus.failed;
      p.reorder(1, 1);
      expect(p.statusOf(1), StepStatus.failed);
    });

    test('执行中加过步：按当前长度换算，不再 RangeError', () {
      final p = trace();
      // 开跑时 3 步，之后用户又加了 2 步。
      p.syncLength(5);
      p.steps[4] = StepStatus.done;
      expect(() => p.reorder(4, 0, length: 5), returnsNormally);
      expect(p.statusOf(0), StepStatus.done);
      expect(p.stepCount, 5);
    });

    test('下标越界一律 no-op，不抛异常', () {
      final p = trace();
      p.steps[1] = StepStatus.failed;
      expect(() => p.reorder(-1, 0, length: 3), returnsNormally);
      expect(() => p.reorder(0, 3, length: 3), returnsNormally);
      expect(() => p.reorder(5, 0, length: 3), returnsNormally);
      expect(p.statusOf(1), StepStatus.failed);
      expect(p.stepCount, 3);
    });

    test('映射后的在跑位置越界 → 归零，不留幽灵下标', () {
      final p = trace();
      p.currentIndex = 1;
      p.currentTitle = '联盟贡献';
      p.syncLength(1);
      expect(p.currentIndex, -1);
      expect(p.currentTitle, '');
    });

    test('removeAt：状态左移，在跑位置跟着走', () {
      final p = trace();
      p.steps[0] = StepStatus.done;
      p.steps[1] = StepStatus.failed;
      p.steps[2] = StepStatus.skipped;
      p.currentIndex = 2;
      p.removeAt(1);
      expect(p.statusOf(0), StepStatus.done);
      expect(p.statusOf(1), StepStatus.skipped);
      expect(p.stepCount, 2);
      expect(p.currentIndex, 1);
    });

    test('clearAll：长度与状态都归零', () {
      final p = trace();
      p.steps[0] = StepStatus.done;
      p.currentIndex = 0;
      p.clearAll();
      expect(p.stepCount, 0);
      expect(p.steps, isEmpty);
      expect(p.currentIndex, -1);
    });

    test('syncLength 丢掉越界位置的状态', () {
      final p = trace();
      p.steps[2] = StepStatus.done;
      p.syncLength(2);
      expect(p.stepCount, 2);
      expect(p.steps.containsKey(2), isFalse);
    });
  });

  test('syncPlanLength / clearPlan 按账号 + 方案命中（不用档号）', () {
    final t = RunTrace();
    t.onEvent(
      const EngineEvent(
        RunPhase.planStart,
        accountId: 'a',
        slot: 1,
        planId: 'p',
        stepCount: 3,
      ),
    );
    t.syncPlanLength('a', 'p', 4);
    expect(t.planOf('a', 1, 'p')!.stepCount, 4);
    t.clearPlan('a', 'p');
    expect(t.planOf('a', 1, 'p')!.stepCount, 0);
  });
}
