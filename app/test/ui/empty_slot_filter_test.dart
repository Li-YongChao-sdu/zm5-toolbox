import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/bootstrap.dart';
import 'package:zm5/core/clock.dart';
import 'package:zm5/core/logger.dart';
import 'package:zm5/data/repos.dart';
import 'package:zm5/data/store.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/domain/job.dart';
import 'package:zm5/domain/plan.dart';
import 'package:zm5/engine/events.dart';
import 'package:zm5/engine/gate.dart';
import 'package:zm5/services/account_service.dart';
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/services/run_service.dart';
import 'package:zm5/services/session_registry.dart';
import 'package:zm5/services/snapshot_service.dart';
import 'package:zm5/tasks/service/executability_engine.dart';
import 'package:zm5/ui/shell.dart';
import 'package:zm5/ui/theme.dart';

/// 「除存档管理外不显示空白存档」：日常页清单、一键页目标列表都过滤 status==0。
///
/// `testWidgets` 跑在 FakeAsync 区，真实文件 IO 必须包 `tester.runAsync`。
void main() {
  late Directory tmp;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('zm5_filter');
  });

  tearDown(() {
    try {
      tmp.deleteSync(recursive: true);
    } on Object {
      /* Windows 上偶发占用，忽略 */
    }
  });

  Future<AppRuntime> buildRuntime(WidgetTester tester,
      {List<Account> accounts = const []}) async {
    late AppRuntime rt;
    await tester.runAsync(() async {
      final store =
          JsonStore('${tmp.path}${Platform.pathSeparator}store.json');
      await store.load();
      final log = Logger()..minLevel = LogLevel.error;
      final repos = JsonRepos(store);
      final settings = SettingsRepo(store);
      final events = EngineEvents();
      for (final a in accounts) {
        await repos.putAccount(a);
      }
      // 一键页需要一份一键方案才显示内容；带上两个目标（档0 有存档、档1 空槽）
      // 验证：只展示有存档的目标，且选择由 Job 驱动。
      await repos.putJob(Job(id: 'job1', name: '一键方案 1', targets: [
        JobTarget(accountId: 'acc1', slot: 0, planId: 'plan:default'),
        JobTarget(accountId: 'acc1', slot: 1, planId: 'plan:default'),
      ]));
      final accountSvc = AccountService(
        repos: repos,
        log: log,
        snapshots: SnapshotService(),
      );
      final registry = SessionRegistry(
        connector: (Account a, {bool freshLogin = false}) async =>
            throw StateError('widget test 不碰网络'),
        log: log,
      );
      final runs = RunService(
        repos: repos,
        settings: settings,
        accounts: accountSvc,
        snapshots: SnapshotService(),
        log: log,
        events: events,
        clock: const SystemClock(),
        guard: GuardRules.empty,
        registry: registry,
      );
      rt = AppRuntime(
        store: store,
        repos: repos,
        settings: settings,
        log: log,
        events: events,
        guard: GuardRules.empty,
        clock: const SystemClock(),
        accounts: accountSvc,
        snapshots: SnapshotService(),
        runs: runs,
        registry: registry,
        dataDir: tmp.path,
        functionOpenCatalog: FunctionOpenCatalog(),
        executabilityEngine: ExecutabilityEngine(FunctionOpenCatalog()),
      );
    });
    return rt;
  }

  Future<void> pumpShell(WidgetTester tester, AppRuntime rt) async {
    // 贴近真实窗口（默认 800 宽会让右列标题行溢出 —— 既有小窗问题，
    // B 阶段重做右列时一并收口，这里不断言布局）。
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [runtimeProvider.overrideWithValue(rt)],
        child: MaterialApp(
          theme: buildTheme(),
          home: const Shell(),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 50));
  }

  Account mixed() => Account(
        id: 'acc1',
        label: '主号',
        username: 'u',
        password: 'p',
        uid: 1,
        token: '1|u|名|1|s',
        slots: [
          SlotInfo(
            index: 0,
            status: 1,
            roleName: '悟空',
            roleLevel: 30,
            plans: [
              SlotPlan(id: 'plan:default', name: '默认方案', steps: [
                PlanStep(taskType: 'daily:sign'),
              ]),
            ],
          ),
          SlotInfo(index: 1, status: 0),
        ],
      );

  testWidgets('一键页只展示有存档的目标（空槽不进）', (tester) async {
    final rt = await buildRuntime(tester, accounts: [mixed()]);
    await pumpShell(tester, rt);

    await tester.tap(find.text('批量'));
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('档0'), findsOneWidget);
    expect(find.text('档1'), findsNothing, reason: '空槽不进目标列表');
    expect(find.text('空槽'), findsNothing);

    // 三个操作在一键方案 item 上（不在左栏底部/右栏表头）。
    expect(find.byTooltip('配置…'), findsOneWidget);
    expect(find.byTooltip('重命名'), findsOneWidget);
    expect(find.byTooltip('删除'), findsOneWidget);
  });
}
