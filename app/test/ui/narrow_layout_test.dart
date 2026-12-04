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
import 'package:zm5/services/run_service.dart';
import 'package:zm5/services/session_registry.dart';
import 'package:zm5/services/snapshot_service.dart';
import 'package:zm5/tasks/service/executability_engine.dart';
import 'package:zm5/ui/shell.dart';
import 'package:zm5/ui/theme.dart';

/// 手机竖屏基准：**411 x 914 dp**（1080x2400 @ 420dpi）。
///
/// 这一组用例直接对着三个用户可见症状：
/// - `RenderFlex overflowed`（横向挤爆）
/// - 点不到控件
/// - 横竖屏切换后布局坏掉
void main() {
  late Directory tmp;

  setUp(() => tmp = Directory.systemTemp.createTempSync('zm5_narrow'));
  tearDown(() {
    try {
      tmp.deleteSync(recursive: true);
    } on Object {
      /* Windows 上偶发占用 */
    }
  });

  Future<AppRuntime> buildRuntime(
    WidgetTester tester, {
    List<Account> accounts = const [],
  }) async {
    late AppRuntime rt;
    await tester.runAsync(() async {
      final store = JsonStore('${tmp.path}${Platform.pathSeparator}s.json');
      await store.load();
      final log = Logger()..minLevel = LogLevel.error;
      final repos = JsonRepos(store);
      final settings = SettingsRepo(store);
      final events = EngineEvents();
      for (final a in accounts) {
        await repos.putAccount(a);
      }
      final accountSvc = AccountService(
        repos: repos,
        log: log,
        snapshots: SnapshotService(),
      );
      final registry = SessionRegistry(
        connector: (Account a, {bool freshLogin = false}) =>
            throw StateError('窄屏测试不碰网络'),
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

  Future<void> pumpAt(
    WidgetTester tester,
    AppRuntime rt, {
    Size size = const Size(411, 914),
  }) async {
    // 改**视口本身**：只改 MediaQuery 或套 SizedBox 都无效（会被父约束压回
    // 默认 800x600），而 LayoutBuilder 读的是父级 BoxConstraints。
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [runtimeProvider.overrideWithValue(rt)],
        child: MaterialApp(theme: buildTheme(), home: const Shell()),
      ),
    );
    await tester.pump(const Duration(milliseconds: 50));
  }

  Account acc(String id) => Account(
    id: id,
    label: '账号$id',
    username: 'u$id',
    password: 'p',
    uid: int.parse(id.substring(1)),
    token: '$id|u|name|1|s',
    slots: [SlotInfo(index: 0, status: 1, roleName: '悟空', roleLevel: 30)],
  );

  testWidgets('411x914：七个页面都渲染且无溢出', (tester) async {
    final rt = await buildRuntime(tester, accounts: [acc('a1')]);
    await pumpAt(tester, rt);

    for (final page in ['账号', '提醒', '日常', '批量', '后台', '背包', '设置']) {
      await tester.tap(find.text(page));
      await tester.pumpAndSettle();
      expect(
        tester.takeException(),
        isNull,
        reason: '「$page」页在 411dp 宽下不应有布局溢出',
      );
    }
  });

  testWidgets('411x914：账号页窄屏点账号才进详情（详情不与列表同屏）', (tester) async {
    final rt = await buildRuntime(tester, accounts: [acc('a1')]);
    await pumpAt(tester, rt);

    expect(find.text('账号a1'), findsOneWidget);
    expect(
      find.byIcon(Icons.arrow_back),
      findsNothing,
      reason: '默认停在列表，不该有窄屏详情顶栏',
    );

    await tester.tap(find.text('账号a1'));
    await tester.pumpAndSettle();

    expect(
      find.byIcon(Icons.arrow_back),
      findsOneWidget,
      reason: '窄屏详情必须有返回按钮',
    );
    expect(find.byKey(const ValueKey<String>('accounts-add')), findsNothing,
        reason: '进详情后列表那一整块不应还在同屏');
  });

  testWidgets('411x914：详情态点返回回到列表', (tester) async {
    final rt = await buildRuntime(tester, accounts: [acc('a1')]);
    await pumpAt(tester, rt);

    await tester.tap(find.text('账号a1'));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.arrow_back), findsOneWidget);

    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pumpAndSettle();

    expect(find.byIcon(Icons.arrow_back), findsNothing);
    expect(find.byKey(const ValueKey<String>('accounts-add')), findsOneWidget,
        reason: '回到列表态');
  });

  testWidgets('411x914：存档 Tab 用卡片行，右侧操作按钮不被裁', (tester) async {
    final rt = await buildRuntime(
      tester,
      accounts: [
        Account(
          id: 'a1',
          label: '账号a1',
          username: 'u1',
          password: 'p',
          uid: 1,
          token: '1|u|名|1|s',
          slots: [
            SlotInfo(index: 0, status: 1, roleName: '沙悟净', roleLevel: 31),
            SlotInfo(index: 1, status: 0),
          ],
        ),
      ],
    );
    await pumpAt(tester, rt);
    await tester.tap(find.text('账号a1'));
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey<String>('slots-compact-list')),
      findsOneWidget,
      reason: '411dp 应该走卡片行，不再用 6 列表格',
    );
    expect(find.byType(DataTable), findsNothing);
    final star = find.byTooltip('设为默认存档（登录后自动进入）');
    expect(star, findsOneWidget);
    expect(
      tester.getTopRight(star).dx,
      lessThanOrEqualTo(411),
      reason: '最右侧的操作图标必须完整落在屏幕内（用户截图里被裁了）',
    );
    expect(find.byTooltip('创建存档'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('411x914 → 914x411（旋转）：自动变两栏，窄屏返回按钮消失', (tester) async {
    final rt = await buildRuntime(tester, accounts: [acc('a1')]);
    await pumpAt(tester, rt);

    await tester.tap(find.text('账号a1'));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.arrow_back), findsOneWidget);

    // 转横屏。按宽度分档的好处：自动走两栏，不需要任何方向判断。
    tester.view.physicalSize = const Size(914, 411);
    await tester.pumpAndSettle();

    expect(
      find.byIcon(Icons.arrow_back),
      findsNothing,
      reason: '宽屏两栏并排，不需要窄屏那个返回顶栏',
    );
    expect(find.text('账号a1'), findsOneWidget, reason: '列表仍在');
    expect(tester.takeException(), isNull);
  });
}
