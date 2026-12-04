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
import 'package:zm5/engine/events.dart';
import 'package:zm5/engine/gate.dart';
import 'package:zm5/services/account_service.dart';
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/services/reminders.dart';
import 'package:zm5/services/run_service.dart';
import 'package:zm5/services/session_registry.dart';
import 'package:zm5/services/snapshot_service.dart';
import 'package:zm5/tasks/service/executability_engine.dart';
import 'package:zm5/ui/shell.dart';
import 'package:zm5/ui/theme.dart';
import 'package:zm5/ui/widgets/reminders/reminder_dot.dart';
import 'package:zm5/ui/widgets/reminders/reminder_registry.dart';

/// 「提醒」导航红点：有提醒→亮 / 进提醒页→灭 / 数据变化→再亮；
/// 红点为**静态**（不做闪烁）；411dp 窄屏不溢出。
///
/// 状态是**纯内存态**（`reminderSeenProvider`，不落盘）——重启 / 退出登录后
/// 从 null 起算，有提醒会重新亮。

/// 测试用提醒列表 / 存档槽的可变源（用来模拟「数据变化」「退出登录」）。
final _testReminders = StateProvider<List<Reminder>?>((ref) => null);
final _testSlot = StateProvider<SlotInfo?>((ref) => null);

Reminder _r(String id) => Reminder(id: id, title: '标题$id', message: '说明$id');

void main() {
  group('判据（provider 级）', () {
    ProviderContainer make() {
      final c = ProviderContainer(overrides: [
        remindersProvider.overrideWith((ref) => ref.watch(_testReminders)),
        currentSlotProvider.overrideWith((ref) => ref.watch(_testSlot)),
      ]);
      addTearDown(c.dispose);
      return c;
    }

    test('有提醒→亮；进提醒页（标记已看）→灭；数据变化→再亮', () {
      final c = make();
      expect(c.read(reminderDotProvider), isFalse, reason: '没提醒不亮');

      c.read(_testReminders.notifier).state = [_r('a')];
      expect(c.read(reminderDotProvider), isTrue, reason: '有提醒就亮');

      c.read(reminderSeenProvider.notifier).markSeen('a');
      expect(c.read(reminderDotProvider), isFalse, reason: '进过提醒页 → 本次会话灭');

      c.read(_testReminders.notifier).state = [_r('a'), _r('b')];
      expect(c.read(reminderDotProvider), isTrue,
          reason: '数据变化（又攒满一类）→ 重新亮，否则新提醒永远没提示');
    });

    test('存档上下文清空（退出登录）→ 已看重置 → 重新进档后重新亮', () {
      final c = make();
      c.read(_testSlot.notifier).state =
          SlotInfo(index: 0, status: 1, roleName: '悟空', roleLevel: 30);
      c.read(_testReminders.notifier).state = [_r('a')];
      c.read(reminderSeenProvider.notifier).markSeen('a');
      expect(c.read(reminderDotProvider), isFalse);

      // 退出登录：存档上下文清空 → 自动清掉「已看」。
      c.read(_testSlot.notifier).state = null;
      expect(c.read(reminderSeenProvider), isNull, reason: '退出登录后「已看」被清空');

      // 重新进档（同一份提醒）→ 重新亮。
      c.read(_testSlot.notifier).state =
          SlotInfo(index: 0, status: 1, roleName: '悟空', roleLevel: 30);
      expect(c.read(reminderDotProvider), isTrue, reason: '重新登录后要重新亮');
    });
  });

  group('红点控件', () {
    Future<void> pumpDot(
      WidgetTester tester, {
      required bool dot,
    }) async {
      final mq = MediaQueryData.fromView(tester.view);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [reminderDotProvider.overrideWithValue(dot)],
          child: MaterialApp(
            theme: buildTheme(),
            home: MediaQuery(
              data: mq,
              child: const Scaffold(
                body: Center(
                  child: ReminderNavDot(child: Icon(Icons.notifications)),
                ),
              ),
            ),
          ),
        ),
      );
    }

    testWidgets('有未读提醒 → 图标上叠一个小红点，无则没有', (tester) async {
      await pumpDot(tester, dot: true);
      expect(find.byType(Badge), findsOneWidget);
      expect(tester.widget<Badge>(find.byType(Badge)).smallSize, 8);

      await pumpDot(tester, dot: false);
      expect(find.byType(Badge), findsNothing);
    });

    testWidgets('红点是静态的：颜色不随时间变化（不做闪烁）', (tester) async {
      await pumpDot(tester, dot: true);
      final c1 = tester.widget<Badge>(find.byType(Badge)).backgroundColor;
      await tester.pump(const Duration(milliseconds: 500));
      final c2 = tester.widget<Badge>(find.byType(Badge)).backgroundColor;
      expect(c1, c2, reason: '用户要求：红点不闪烁，亮着只表示「有提醒还没看」');
    });
  });

  group('外壳（导航）', () {
    late Directory tmp;
    setUp(() => tmp = Directory.systemTemp.createTempSync('zm5_reminder_dot'));
    tearDown(() {
      try {
        tmp.deleteSync(recursive: true);
      } on Object {
        /* Windows 上偶发占用 */
      }
    });

    final tables = <String, Object?>{
      'Common': {
        '1': {'timeEnergyMax': 12, 'demonTowerChallengeNumMax': 5},
      },
      'DungeonTreasureShare': {
        '1400100': {'challengeNumMax': 10},
      },
      'WorldBossHelper': {
        '1': {'challengeNumMax': 5},
      },
    };

    Future<AppRuntime> buildRuntime(WidgetTester tester) async {
      late AppRuntime rt;
      await tester.runAsync(() async {
        final store = JsonStore('${tmp.path}${Platform.pathSeparator}s.json');
        await store.load();
        final log = Logger()..minLevel = LogLevel.error;
        final repos = JsonRepos(store);
        final settings = SettingsRepo(store);
        final events = EngineEvents();
        await repos.putAccount(Account(
          id: 'a1',
          label: '账号a1',
          username: 'u1',
          password: 'p',
          uid: 1,
          token: '1|u|名|1|s',
          slots: [SlotInfo(index: 0, status: 1, roleName: '悟空', roleLevel: 30)],
        ));
        final accountSvc = AccountService(
          repos: repos,
          log: log,
          snapshots: SnapshotService(),
        );
        final registry = SessionRegistry(
          connector: (Account a, {bool freshLogin = false}) =>
              throw StateError('红点测试不碰网络'),
          log: log,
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
          runs: RunService(
            repos: repos,
            settings: settings,
            accounts: accountSvc,
            snapshots: SnapshotService(),
            log: log,
            events: events,
            clock: const SystemClock(),
            guard: GuardRules.empty,
            registry: registry,
          ),
          registry: registry,
          dataDir: tmp.path,
          functionOpenCatalog: FunctionOpenCatalog(),
          executabilityEngine: ExecutabilityEngine(FunctionOpenCatalog()),
        );
      });
      return rt;
    }

    /// 泵外壳并把工作区指到 a1 / 槽 0（有提醒：时光能量即将溢出）。
    Future<void> pumpShell(
      WidgetTester tester,
      AppRuntime rt, {
      Size size = const Size(1440, 900),
    }) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = size;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            runtimeProvider.overrideWithValue(rt),
            remindersTableProvider.overrideWithValue(
                (String name) => tables[name]),
          ],
          child: MaterialApp(theme: buildTheme(), home: const Shell()),
        ),
      );
      final c = ProviderScope.containerOf(tester.element(find.byType(Shell)),
          listen: false);
      rt.registry.saveState('a1').enter(0, {
        'info': {'energy': 11},
      });
      c.read(workspaceProvider.notifier).setAccount('a1');
      await tester.pump();
    }

    testWidgets('有提醒 → 「提醒」项亮红点；点进提醒页 → 红点取消', (tester) async {
      final rt = await buildRuntime(tester);
      await pumpShell(tester, rt);

      expect(find.byType(Badge), findsWidgets,
          reason: '有未读提醒 → 「提醒」导航项应亮红点');

      // 点进提醒页 → 视为已看 → 红点取消（postFrame 标记 + 下一帧重建）。
      await tester.tap(find.text('提醒'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.byType(Badge), findsNothing, reason: '进提醒页后红点取消');
      expect(find.text('时光能量即将溢出'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('411×914 窄屏（底部导航）红点不溢出', (tester) async {
      final rt = await buildRuntime(tester);
      await pumpShell(tester, rt, size: const Size(411, 914));

      expect(find.byType(NavigationBar), findsOneWidget);
      expect(find.byType(Badge), findsWidgets);
      expect(tester.takeException(), isNull,
          reason: '411dp 下导航红点不应有布局溢出');
    });
  });
}
