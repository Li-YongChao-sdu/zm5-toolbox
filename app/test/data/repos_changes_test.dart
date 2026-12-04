import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/bootstrap.dart';
import 'package:zm5/core/clock.dart';
import 'package:zm5/core/logger.dart';
import 'package:zm5/data/repos.dart';
import 'package:zm5/data/store.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/domain/job.dart';
import 'package:zm5/engine/events.dart';
import 'package:zm5/engine/gate.dart';
import 'package:zm5/services/account_service.dart';
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/services/run_service.dart';
import 'package:zm5/services/session_registry.dart';
import 'package:zm5/services/snapshot_service.dart';
import 'package:zm5/tasks/service/executability_engine.dart';

/// F1 收口：repos 是落盘数据的唯一权威源 —— 6 个写方法一处广播
/// （P4：状态由谁改通知就由谁发），UI（accountsProvider）单点订阅，
/// 取代散在各页面的 26 处手动 `refreshAccounts`。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tmp;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('zm5_repos_chg');
  });

  tearDown(() {
    try {
      tmp.deleteSync(recursive: true);
    } on Object {
      /* Windows 上偶发占用，忽略 */
    }
  });

  Future<(JsonStore, JsonRepos)> storeAndRepos() async {
    final store = JsonStore('${tmp.path}${Platform.pathSeparator}store.json');
    await store.load();
    return (store, JsonRepos(store));
  }

  Future<AppRuntime> runtimeOf(JsonStore store, JsonRepos repos) async {
    final log = Logger()..minLevel = LogLevel.error;
    final settings = SettingsRepo(store);
    final registry = SessionRegistry(
      connector: (a, {bool freshLogin = false}) async =>
          throw UnimplementedError('本测试不连网'),
      log: log,
    );
    final accounts = AccountService(repos: repos, log: log);
    final snapshots = SnapshotService();
    return AppRuntime(
      store: store,
      repos: repos,
      settings: settings,
      log: log,
      events: EngineEvents(),
      guard: GuardRules.empty,
      clock: const SystemClock(),
      accounts: accounts,
      snapshots: snapshots,
      runs: RunService(
        repos: repos,
        settings: settings,
        accounts: accounts,
        snapshots: snapshots,
        log: log,
        events: EngineEvents(),
        clock: const SystemClock(),
        guard: GuardRules.empty,
        registry: registry,
      ),
      registry: registry,
      dataDir: tmp.path,
      functionOpenCatalog: FunctionOpenCatalog(),
      executabilityEngine: ExecutabilityEngine(FunctionOpenCatalog()),
    );
  }

  test('repos.changes：写方法各广播一次', () async {
    final (_, repos) = await storeAndRepos();
    var n = 0;
    final sub = repos.changes.listen((_) => n++);

    await repos.putAccount(Account(id: 'a', label: '甲', username: 'u'));
    await repos.removeAccount('a');
    await pumpEventQueue();

    expect(n, 2, reason: 'put/remove × account 各一次');
    await sub.cancel();
    repos.dispose();
  });

  test('jobs：putJob/removeJob 落盘 + 广播', () async {
    final (_, repos) = await storeAndRepos();
    var n = 0;
    final sub = repos.changes.listen((_) => n++);

    final job = Job(id: 'j1', name: '一键方案 1', targets: [
      JobTarget(accountId: 'a', slot: 0, planId: 'p'),
    ]);
    await repos.putJob(job);
    expect(repos.jobs().single.name, '一键方案 1');
    expect(repos.job('j1')!.targets.single.planId, 'p');

    // 重开 store：确认真落盘、能从盘里读回。
    final store2 = JsonStore('${tmp.path}${Platform.pathSeparator}store.json');
    await store2.load();
    final repos2 = JsonRepos(store2);
    final j2 = repos2.job('j1')!;
    expect(j2.targets.single.slot, 0);
    expect(j2.trigger, JobTrigger.manual, reason: '一期触发恒为手动');

    await repos.putJob(Job(id: 'j1', name: '改名', targets: job.targets));
    expect(repos.job('j1')!.name, '改名', reason: '同 id = 覆盖更新');

    await repos.removeJob('j1');
    expect(repos.jobs(), isEmpty);
    await pumpEventQueue();
    expect(n, 3, reason: 'put ×2 + remove ×1');
    await sub.cancel();
    repos.dispose();
    repos2.dispose();
  });

  test('accountsProvider：repos 写 → 列表自动刷新（单点订阅）', () async {
    final (store, repos) = await storeAndRepos();
    final rt = await runtimeOf(store, repos);
    final c = ProviderContainer(
      overrides: [runtimeProvider.overrideWithValue(rt)],
    );
    addTearDown(c.dispose);

    expect(c.read(accountsProvider), isEmpty);

    await rt.accounts.put(Account(id: 'a1', label: '甲', username: 'u'));
    await pumpEventQueue();
    expect(c.read(accountsProvider).map((a) => a.id), ['a1']);

    await rt.accounts.remove('a1');
    await pumpEventQueue();
    expect(c.read(accountsProvider), isEmpty);

    repos.dispose();
  });

  test('账号表不再听存档内容变更：镜像改动走 mirrorRevisionProvider（一条变化一条路）',
      () async {
    final (store, repos) = await storeAndRepos();
    final rt = await runtimeOf(store, repos);
    final c = ProviderContainer(
      overrides: [runtimeProvider.overrideWithValue(rt)],
    );
    addTearDown(c.dispose);

    // 先建订阅 / 建表（`read` 会实例化它们并留着）。
    expect(c.read(mirrorRevisionProvider), 0);
    final list0 = c.read(accountsProvider);

    rt.registry.saveState('a1').enter(0, <String, Object?>{
      'code': 200,
      'info': <String, Object?>{'energy': 100},
    });
    await pumpEventQueue();

    expect(c.read(mirrorRevisionProvider), 1, reason: '存档镜像变了 → 版本号 +1');
    expect(identical(c.read(accountsProvider), list0), isTrue,
        reason: '存档内容变了**不**重建账号列表（过去每包一次 = 白反序列化全部账号）');

    repos.dispose();
  });

  // 用户 2026-11-11：「执行方案时 UI 卡顿」。执行期每 200ms 一条回包，每条都让
  // 日常页整页重算；这里把「只按 500ms 一帧收束、结束立刻补最后一帧」钉住。
  // 空闲期**不合并**（上一组用例钉着「进档后版本号马上 +1」）。
  test('执行期存档通知按 500ms 合并；执行结束立刻补最后一帧', () async {
    final (store, repos) = await storeAndRepos();
    final rt = await runtimeOf(store, repos);
    final c = ProviderContainer(
      overrides: [runtimeProvider.overrideWithValue(rt)],
    );
    addTearDown(c.dispose);

    expect(c.read(mirrorRevisionProvider), 0);
    final save = rt.registry.saveState('a1');

    // 空闲：立即 +1（不能为了省刷新把"进档 / 手动操作"也拖 500ms）。
    save.enter(0, <String, Object?>{
      'code': 200,
      'info': <String, Object?>{'energy': 100},
    });
    await pumpEventQueue();
    expect(c.read(mirrorRevisionProvider), 1);

    // 进入执行：第一条回包立刻刷一帧（前沿），窗口内的后续变化并进下一帧。
    rt.runs.trace.running = true;
    save.applyResponse('scene.itemHandler.compose', <String, Object?>{
      'code': 200,
      'compose': <String, Object?>{'level': 2},
    });
    await pumpEventQueue();
    expect(c.read(mirrorRevisionProvider), 2, reason: '前沿立刻刷一帧');

    for (var lv = 3; lv <= 5; lv++) {
      save.applyResponse('scene.itemHandler.compose', <String, Object?>{
        'code': 200,
        'compose': <String, Object?>{'level': lv},
      });
    }
    await pumpEventQueue();
    expect(c.read(mirrorRevisionProvider), 2,
        reason: '500ms 窗口内不许逐条重算（执行期卡顿的来源）');

    await Future<void>.delayed(const Duration(milliseconds: 600));
    expect(c.read(mirrorRevisionProvider), 3, reason: '窗口结束补一帧');

    // 再攒一条，直接结束执行 → 未到窗口也必须立刻补上最终状态。
    save.applyResponse('scene.itemHandler.compose', <String, Object?>{
      'code': 200,
      'compose': <String, Object?>{'level': 6},
    });
    await pumpEventQueue();
    expect(c.read(mirrorRevisionProvider), 3, reason: '仍在窗口内');
    rt.runs.trace.running = false;
    rt.runs.trace.ping(); // 让订阅方看到 running 变了
    expect(c.read(mirrorRevisionProvider), 4, reason: '执行结束立刻落到最终状态');

    repos.dispose();
  });
}
