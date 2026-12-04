import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/tasks/service/executability_engine.dart';
import 'package:zm5/tasks/task.dart';
import 'package:zm5/ui/widgets/daily/content.dart';

/// 右侧任务库的取数缓存：key 没变就复用同一份快照，变了才重算 ——
/// 搜索框每敲一个字都不该重跑 `allDailyTaskInfos` / `buildDungeonCatalog` 这些重活。
void main() {
  DailyContext ctx() => DailyContext(
    slot: SlotInfo(index: 0, roleLevel: 30),
    serverTime: DateTime(2026, 10, 24),
    catalog: FunctionOpenCatalog(),
    questMap: const <int, dynamic>{},
    passedLevels: const <int, int>{},
    monthCardData: null,
    liveness: 0,
  );

  test('key 不变 → builder 只跑一次，复用同一份快照', () {
    final cache = DailyTaskLibraryCache();
    var calls = 0;
    DailyTaskLibrarySnapshot build() {
      calls++;
      return DailyTaskLibrarySnapshot(
        infos: const <DailyTaskInfo>[],
        ctx: ctx(),
        engine: ExecutabilityEngine(FunctionOpenCatalog()),
      );
    }

    DailyTaskLibrarySnapshot resolve({
      String accountId = 'acc1',
      int slotIndex = 0,
      int slotStatus = 1,
      String planId = 'plan1',
      int mirrorRevision = 0,
      int catalogRevision = 0,
      bool taskCatalog = true,
      bool hasStudent = false,
      bool hasWebLogin = false,
    }) => cache.resolve(
      accountId: accountId,
      slotIndex: slotIndex,
      slotStatus: slotStatus,
      planId: planId,
      mirrorRevision: mirrorRevision,
      catalogRevision: catalogRevision,
      taskCatalog: taskCatalog,
      hasStudent: hasStudent,
      hasWebLogin: hasWebLogin,
      build: build,
    );

    final first = resolve();
    expect(calls, 1);
    // 同一个 key 再取多少次都不重算（搜索词不进 key）。
    expect(resolve(), same(first));
    expect(resolve(), same(first));
    expect(calls, 1);

    // key 的**每一段**变了都要重算一次。
    resolve(accountId: 'acc2');
    expect(calls, 2);
    resolve(accountId: 'acc2', slotIndex: 1);
    expect(calls, 3);
    resolve(accountId: 'acc2', slotIndex: 1, slotStatus: 0);
    expect(calls, 4);
    resolve(accountId: 'acc2', slotIndex: 1, slotStatus: 0, planId: 'plan2');
    expect(calls, 5);
    resolve(
      accountId: 'acc2',
      slotIndex: 1,
      slotStatus: 0,
      planId: 'plan2',
      mirrorRevision: 1,
    );
    expect(calls, 6);
    resolve(
      accountId: 'acc2',
      slotIndex: 1,
      slotStatus: 0,
      planId: 'plan2',
      mirrorRevision: 1,
      catalogRevision: 1,
    );
    expect(calls, 7);
    resolve(
      accountId: 'acc2',
      slotIndex: 1,
      slotStatus: 0,
      planId: 'plan2',
      mirrorRevision: 1,
      catalogRevision: 1,
      taskCatalog: false,
    );
    expect(calls, 8);

    // 账号元数据的两个判据也进 key：徒弟关系 / 网页登录态变了要重算。
    resolve(
      accountId: 'acc2',
      slotIndex: 1,
      slotStatus: 0,
      planId: 'plan2',
      mirrorRevision: 1,
      catalogRevision: 1,
      taskCatalog: false,
      hasStudent: true,
    );
    expect(calls, 9);
    final last = resolve(
      accountId: 'acc2',
      slotIndex: 1,
      slotStatus: 0,
      planId: 'plan2',
      mirrorRevision: 1,
      catalogRevision: 1,
      taskCatalog: false,
      hasStudent: true,
      hasWebLogin: true,
    );
    expect(calls, 10);

    // 换回来之后，新 key 同样只认一次。
    expect(
      resolve(
        accountId: 'acc2',
        slotIndex: 1,
        slotStatus: 0,
        planId: 'plan2',
        mirrorRevision: 1,
        catalogRevision: 1,
        taskCatalog: false,
        hasStudent: true,
        hasWebLogin: true,
      ),
      same(last),
    );
    expect(calls, 10);
  });

  test('key 回到旧值也算变了（缓存只认最近一份）', () {
    final cache = DailyTaskLibraryCache();
    var calls = 0;
    DailyTaskLibrarySnapshot build() {
      calls++;
      return DailyTaskLibrarySnapshot(
        infos: const <DailyTaskInfo>[],
        ctx: ctx(),
        engine: ExecutabilityEngine(FunctionOpenCatalog()),
      );
    }

    DailyTaskLibrarySnapshot resolve(int mirrorRevision) => cache.resolve(
      accountId: 'acc1',
      slotIndex: 0,
      slotStatus: 1,
      planId: 'plan1',
      mirrorRevision: mirrorRevision,
      catalogRevision: 0,
      taskCatalog: true,
      build: build,
    );

    resolve(0);
    resolve(1);
    resolve(0);
    expect(calls, 3, reason: 'A→B→A 也要重算，缓存只保留最近一份');
  });

  test('reset 之后同一 key 也要重算（运行时整体被换掉）', () {
    final cache = DailyTaskLibraryCache();
    var calls = 0;
    DailyTaskLibrarySnapshot build() {
      calls++;
      return DailyTaskLibrarySnapshot(
        infos: const <DailyTaskInfo>[],
        ctx: ctx(),
        engine: ExecutabilityEngine(FunctionOpenCatalog()),
      );
    }

    DailyTaskLibrarySnapshot resolve() => cache.resolve(
      accountId: 'acc1',
      slotIndex: 0,
      slotStatus: 1,
      planId: 'plan1',
      mirrorRevision: 0,
      catalogRevision: 0,
      taskCatalog: true,
      build: build,
    );

    resolve();
    resolve();
    expect(calls, 1);
    cache.reset();
    resolve();
    expect(calls, 2, reason: '旧快照里的上下文 / 引擎属于旧运行时，必须丢弃');
  });

  test('stateRevision 变化也重算：本地记录 / run 状态不在 mirrorRevision 里', () {
    final cache = DailyTaskLibraryCache();
    var calls = 0;
    DailyTaskLibrarySnapshot build() {
      calls++;
      return DailyTaskLibrarySnapshot(
        infos: const <DailyTaskInfo>[],
        ctx: ctx(),
        engine: ExecutabilityEngine(FunctionOpenCatalog()),
      );
    }

    DailyTaskLibrarySnapshot resolve(String stateRevision) => cache.resolve(
      accountId: 'acc1',
      slotIndex: 0,
      slotStatus: 1,
      planId: 'plan1',
      mirrorRevision: 0,
      catalogRevision: 0,
      stateRevision: stateRevision,
      taskCatalog: true,
      build: build,
    );

    resolve('0|0|0');
    resolve('0|0|1');
    resolve('0|1|1');
    resolve('1|1|1');
    expect(calls, 4, reason: '任何一个状态源变化都必须重算任务库');
  });

  test('执行期冻结版本号：跑起来后镜像再变也不换 key，跑完才跟上', () {
    final freeze = DailyTaskLibraryFreeze();
    var mirror = 0;
    var catalog = 0;
    var state = '0';
    var running = false;

    ({int mirror, int catalog, String state}) tick() {
      final v = freeze.apply(
        running: running,
        mirrorRevision: mirror,
        catalogRevision: catalog,
        stateRevision: state,
      );
      return (mirror: v.mirror, catalog: v.catalog, state: v.state);
    }

    // 空闲：版本号原样透传。
    expect(tick(), (mirror: 0, catalog: 0, state: '0'));
    mirror = 1;
    state = '1';
    expect(tick(), (mirror: 1, catalog: 0, state: '1'));

    // 开跑：第一次构建记下当时版本，之后镜像/状态再变都沿用这一份。
    running = true;
    mirror = 2;
    state = '2';
    expect(tick(), (mirror: 2, catalog: 0, state: '2'));
    mirror = 9;
    catalog = 5;
    state = '9';
    expect(
      tick(),
      (mirror: 2, catalog: 0, state: '2'),
      reason: '执行期每包都推镜像版本，右栏不该跟着重算',
    );

    // 跑完：立刻回到最新版本（页面订阅了 trace，这次重建会带上新 key）。
    running = false;
    expect(tick(), (mirror: 9, catalog: 5, state: '9'));

    // 再开跑：重新捕获，不会沿用上一轮的旧版本。
    running = true;
    mirror = 10;
    expect(tick().mirror, 10);
  });

  test('冻结状态在运行时被换掉后作废（reset）', () {
    final freeze = DailyTaskLibraryFreeze();
    final frozen = freeze.apply(
      running: true,
      mirrorRevision: 3,
      catalogRevision: 4,
      stateRevision: 'x',
    );
    expect(frozen.mirror, 3);
    freeze.reset();
    // reset 后仍处于 running：按新版本重新捕获。
    final again = freeze.apply(
      running: true,
      mirrorRevision: 7,
      catalogRevision: 8,
      stateRevision: 'y',
    );
    expect(again.mirror, 7);
    expect(again.catalog, 8);
    expect(again.state, 'y');
  });
}
