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
import 'package:zm5/domain/plan.dart';
import 'package:zm5/domain/schedule.dart';
import 'package:zm5/engine/events.dart';
import 'package:zm5/engine/gate.dart';
import 'package:zm5/services/account_service.dart';
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/services/run_service.dart';
import 'package:zm5/services/session_registry.dart';
import 'package:zm5/services/snapshot_service.dart';
import 'package:zm5/tasks/service/executability_engine.dart';
import 'package:zm5/ui/pages/background_page.dart';
import 'package:zm5/ui/theme.dart';

void main() {
  late Directory tmp;

  setUp(() => tmp = Directory.systemTemp.createTempSync('zm5_bg_page'));
  tearDown(() {
    try {
      tmp.deleteSync(recursive: true);
    } on Object {
      // Windows 偶发占用
    }
  });

  testWidgets('后台页只显示定时和队列，不再有「成员」', (tester) async {
    late AppRuntime rt;
    late Account account;
    late SlotPlan plan;
    await tester.runAsync(() async {
      final store = JsonStore('${tmp.path}${Platform.pathSeparator}store.json');
      await store.load();
      final log = Logger()..minLevel = LogLevel.error;
      final repos = JsonRepos(store);
      final settings = SettingsRepo(store);
      final events = EngineEvents();
      account = Account(
        id: 'A',
        label: '号A',
        username: 'u',
        password: 'p',
        uid: 1,
        token: '1|u|名|1|s',
        slots: <SlotInfo>[
          SlotInfo(
            index: 0,
            status: 1,
            roleName: '名',
            roleLevel: 10,
            plans: <SlotPlan>[
              Plan(
                id: 'p1',
                name: '方案一',
                steps: <PlanStep>[
                  PlanStep(taskType: 'mail', autoContinue: true),
                ],
                schedule: ScheduleConfig(times: <String>['08:00']),
              ),
            ],
          ),
        ],
      );
      plan = account.slots[0].plans[0];
      await repos.putAccount(account);
      final accounts = AccountService(
        repos: repos,
        log: log,
        snapshots: SnapshotService(),
      );
      final registry = SessionRegistry(
        connector: (a, {bool freshLogin = false}) async =>
            throw UnsupportedError('页面测试不联网'),
        log: log,
      );
      final runs = RunService(
        repos: repos,
        settings: settings,
        accounts: accounts,
        snapshots: SnapshotService(),
        log: log,
        events: events,
        clock: const SystemClock(),
        guard: GuardRules.empty,
        registry: registry,
      );
      final catalog = FunctionOpenCatalog();
      rt = AppRuntime(
        store: store,
        repos: repos,
        settings: settings,
        log: log,
        events: events,
        guard: GuardRules.empty,
        clock: const SystemClock(),
        accounts: accounts,
        snapshots: SnapshotService(),
        runs: runs,
        registry: registry,
        dataDir: tmp.path,
        functionOpenCatalog: catalog,
        executabilityEngine: ExecutabilityEngine(catalog),
      );
    });

    rt.runs.onStepSettled!(
      account: account,
      slot: 0,
      plan: plan,
      step: PlanStep(taskType: 'weekend_online'),
      completed: false,
      pending: true,
      blocked: false,
      skipped: true,
      ok: true,
      hasNextCheck: true,
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [runtimeProvider.overrideWithValue(rt)],
        child: MaterialApp(
          theme: buildTheme(),
          home: const Scaffold(body: BackgroundPage()),
        ),
      ),
    );
    await tester.pump();

    expect(find.textContaining('定时 1'), findsOneWidget);
    expect(find.textContaining('方案一'), findsOneWidget);
    expect(find.text('成员'), findsNothing);
    expect(find.text('后台队列'), findsOneWidget);
    // 时间显示到秒（秒级定时后「下次 08:00:00」才是完整信息）。
    expect(find.textContaining('下次 08:00:00'), findsWidgets);

    const scheduleKey = 'plan:A:0:p1';
    expect(
      find.byKey(const ValueKey<String>('bg-schedule-config-$scheduleKey')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('bg-schedule-delete-$scheduleKey')),
      findsOneWidget,
    );
    // 每行不再有暂停 / 立即运行。
    expect(
      find.byKey(const ValueKey<String>('bg-schedule-run-$scheduleKey')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey<String>('bg-schedule-toggle-$scheduleKey')),
      findsNothing,
    );

    // 关闭/退出确认与后台页同源：方案定时和队列都要算进去。
    final work = rt.exitGuard.forAccount(account);
    expect(work.backgroundJobs, contains('号A · 档0 · 方案一'));
    expect(work.backgroundJobs, contains('周末在线奖励'));
  });
}
