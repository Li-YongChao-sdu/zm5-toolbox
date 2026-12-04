import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/domain/run.dart';

/// 「执行按钮此刻该长什么样」的**唯一实现**（`RunControl`）。
///
/// 四处执行入口（方案头 / 任务行 / 关卡行 / 档位任务行）都问它，
/// 所以这张四态矩阵是它们共同的行为契约。
void main() {
  const directDungeon = RunOrigin(
    level: RunLevel.direct,
    accountId: 'a1',
    slot: 0,
    taskType: 'dungeon_run',
    mid: 30060,
  );
  const planRun = RunOrigin(
    level: RunLevel.accountPlan,
    accountId: 'a1',
    slot: 0,
    planId: 'plan-1',
  );
  /// 一键页「一键日常」：总方案级，记着一键方案 id（左栏每一行靠它对号）。
  const jobRun = RunOrigin(
    level: RunLevel.totalPlan,
    jobId: 'job-1',
    accountId: 'a1',
    slot: 0,
    planId: 'plan-1',
  );

  group('RunControl', () {
    test('空闲：所有按钮都是 ▶，没有可停止的执行', () {
      const c = RunControl.idle;
      expect(c.faceOf(planId: 'plan-1'), RunButtonFace.run);
      expect(c.faceOf(taskType: 'dungeon_run'), RunButtonFace.run);
      expect(c.faceOf(mid: 30060), RunButtonFace.run);
      expect(c.stoppable, isFalse);
    });

    test('直接执行刷图：任务行与那一关都是 ⏹，别的行灰', () {
      const c = RunControl(running: true, origin: directDungeon);
      // 同一个任务可能在任务行与关卡行两处显示 ⏹（指向同一次执行）。
      expect(c.faceOf(taskType: 'dungeon_run'), RunButtonFace.stop);
      expect(c.faceOf(mid: 30060), RunButtonFace.stop);
      // 别的关卡 / 别的任务 / 方案头 = 灰。
      expect(c.faceOf(mid: 30061), RunButtonFace.disabled);
      expect(c.faceOf(taskType: 'arena'), RunButtonFace.disabled);
      expect(c.faceOf(planId: 'plan-1'), RunButtonFace.disabled);
      expect(c.stoppable, isTrue);
    });

    test('方案执行：方案头 ⏹，任务行全灰（没点过停止）', () {
      const c = RunControl(running: true, origin: planRun);
      expect(c.faceOf(planId: 'plan-1'), RunButtonFace.stop);
      expect(c.faceOf(planId: 'plan-2'), RunButtonFace.disabled);
      expect(c.faceOf(taskType: 'dungeon_run'), RunButtonFace.disabled);
      expect(c.faceOf(mid: 30060), RunButtonFace.disabled);
    });

    test('已点停止：⏹ 变灰、不可重复点（stopping）', () {
      const c = RunControl(running: true, stopping: true, origin: planRun);
      expect(c.faceOf(planId: 'plan-1'), RunButtonFace.stopping);
      // 停止了也仍然「允许停」—— 只是按钮已经点过了（不影响后续判定）。
      expect(c.stoppable, isTrue);
    });

    test('后台自动跑：只置灰、不给停止（要停请到「后台」页停用条目）', () {
      const c = RunControl(
        running: true,
        origin: RunOrigin(
          level: RunLevel.accountPlan,
          interactive: false,
          planId: 'plan-1',
        ),
      );
      expect(c.faceOf(planId: 'plan-1'), RunButtonFace.disabled);
      expect(c.stoppable, isFalse);
      expect(c.disabledTooltip, contains('后台'));
    });

    test('运行中但没有发起方（老调用）：一律灰，原因说「有执行在进行」', () {
      const c = RunControl(running: true);
      expect(c.faceOf(planId: 'plan-1'), RunButtonFace.disabled);
      expect(c.faceOf(), RunButtonFace.disabled);
      expect(c.disabledTooltip, '有执行在进行');
    });

    test('一键页左栏：这一份方案在跑 → ⏹，其余行灰（按 jobId 对号，不看 planId）',
        () {
      const c = RunControl(running: true, origin: jobRun);
      // 一键执行横跨多个方案，`origin.planId` 只是第一个目标那一个 —— 行按钮
      // 一律按 `jobId` 认自己（拿 planId 认会在多目标方案里张冠李戴）。
      expect(c.faceOf(jobId: 'job-1'), RunButtonFace.stop);
      expect(c.faceOf(jobId: 'job-2'), RunButtonFace.disabled);
      // 别的页面（日常页）在跑 → 一键页所有行都灰。
      const other = RunControl(running: true, origin: planRun);
      expect(other.faceOf(jobId: 'job-1'), RunButtonFace.disabled);
      expect(other.faceOf(jobId: 'job-2'), RunButtonFace.disabled);
    });

    test('一键页：已点停止 → ⏹ 灰；后台定时那一趟 → 灰且不给停', () {
      const stopping = RunControl(running: true, stopping: true, origin: jobRun);
      expect(stopping.faceOf(jobId: 'job-1'), RunButtonFace.stopping);
      const bg = RunControl(
        running: true,
        origin: RunOrigin(level: RunLevel.totalPlan, interactive: false, jobId: 'job-1'),
      );
      expect(bg.faceOf(jobId: 'job-1'), RunButtonFace.disabled);
      expect(bg.disabledTooltip, contains('后台'));
    });

    test('执行中锁定：直接执行 / 账号方案执行跑起来 → 锁切账号/存档；其余不锁', () {
      // 直接执行 + 用户亲手点的 → 锁（切账号 / 切存档会打断正在跑的任务）。
      const c = RunControl(running: true, origin: directDungeon);
      expect(c.locksWorkspace, isTrue);
      const plan = RunControl(running: true, origin: planRun);
      expect(plan.locksWorkspace, isTrue);
      // 已点停止但还没真停（任务仍在收尾）→ **仍锁着**，等真停才解锁。
      const stopping = RunControl(running: true, stopping: true, origin: planRun);
      expect(stopping.locksWorkspace, isTrue);
      const idle = RunControl(running: false);
      expect(idle.locksWorkspace, isFalse);
      // 一键日常自身就跨账号·档地跑，切档是它自己的节奏 → 不锁。
      const job = RunControl(running: true, origin: jobRun);
      expect(job.locksWorkspace, isFalse);
      // 后台自动跑（定时任务）→ 不锁，停靠「后台」页的停用条目。
      const bg = RunControl(
        running: true,
        origin: RunOrigin(level: RunLevel.direct, interactive: false),
      );
      expect(bg.locksWorkspace, isFalse);
    });
  });
}
