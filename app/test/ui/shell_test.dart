import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/bootstrap.dart';
import 'package:zm5/core/app_version.dart';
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
import 'package:zm5/ui/pages/accounts_page.dart';
import 'package:zm5/ui/shell.dart';
import 'package:zm5/ui/theme.dart';
import 'package:zm5/ui/widgets/log_panel.dart';

/// P-B 外壳：rail = 账号 / 提醒 / 日常 / 批量 / 后台 / 背包 / 高级 / 设置
/// （「多人」页在代码里，但顶栏不给入口）。
///
/// 注意：`testWidgets` 跑在 FakeAsync 区里，真实文件 IO 必须用
/// `tester.runAsync` 包裹，否则 `store.load()` 永远不返回。
void main() {
  late Directory tmp;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('zm5_shell');
  });

  tearDown(() {
    try {
      tmp.deleteSync(recursive: true);
    } on Object {
      /* Windows 上偶发占用，忽略 */
    }
  });

  Future<AppRuntime> buildRuntime(WidgetTester tester) async {
    late AppRuntime rt;
    await tester.runAsync(() async {
      final store = JsonStore('${tmp.path}${Platform.pathSeparator}store.json');
      await store.load();
      final log = Logger()..minLevel = LogLevel.error;
      final repos = JsonRepos(store);
      final settings = SettingsRepo(store);
      final events = EngineEvents();
      final accounts = AccountService(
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
        accounts: accounts,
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
        accounts: accounts,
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
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [runtimeProvider.overrideWithValue(rt)],
        child: MaterialApp(theme: buildTheme(), home: const Shell()),
      ),
    );
    await tester.pump(const Duration(milliseconds: 50));
  }

  testWidgets('设置页：掉落领取并发可改（默认 256）且落盘（在「高级」折叠区里）', (tester) async {
    final rt = await buildRuntime(tester);
    await pumpShell(tester, rt);
    await tester.tap(find.text('设置'));
    await tester.pump(const Duration(milliseconds: 50));

    expect(rt.settings.dropClaimConcurrency, 256, reason: '默认 256');
    expect(find.text('掉落领取并发'), findsNothing, reason: '技术项已挪进「高级」区，默认收起时看不到');

    // 展开「高级」→ 才看得到这一项。
    // 「高级」可能落在首屏之外（ListView 懒构建），先滚到可见再点。
    final toggle = find.byKey(
      const ValueKey<String>('settings-advanced-toggle'),
    );
    await tester.dragUntilVisible(
      toggle,
      find.byType(ListView),
      const Offset(0, -200),
    );
    await tester.pumpAndSettle();
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(find.text('掉落领取并发'), findsOneWidget);

    await tester.enterText(find.byKey(const ValueKey('掉落领取并发-256')), '24');
    await tester.pump(const Duration(milliseconds: 50));
    expect(rt.settings.dropClaimConcurrency, 24, reason: '改了就写进设置');
  });

  testWidgets('底部状态栏右下角显示**程序版本**（不是游戏配置版本）', (tester) async {
    final rt = await buildRuntime(tester);
    await pumpShell(tester, rt);

    expect(
      find.text('v$kAppVersion'),
      findsOneWidget,
      reason: '用户要知道自己装的是哪个版本 —— 小字标签 + 程序版本号',
    );

    // 游戏配置版本仍在设置页（不要删），状态栏里不再重复出现。
    final gi = rt.gameInfo.displayVersion;
    if (gi.isNotEmpty && gi != 'v$kAppVersion') {
      expect(
        find.text(gi),
        findsNothing,
        reason: '状态栏不再显示游戏配置版本（已挪到设置页「配置更新」）',
      );
    }
  });

  testWidgets('rail 九页含工具箱；多人入口不给', (
    tester,
  ) async {
    final rt = await buildRuntime(tester);
    await pumpShell(tester, rt);

    // 宽屏（1440）→ 左侧 rail。
    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);

    final rail = tester.widget<NavigationRail>(find.byType(NavigationRail));
    expect(
      rail.destinations
          .map((d) => (d.label as Text).data)
          .toList(growable: false),
      <String>['账号', '提醒', '日常', '批量', '后台', '背包', '高级', '设置', '工具箱'],
    );

    // 带文字 rail：直接按标签断言/点击。
    expect(find.text('账号'), findsOneWidget);
    expect(find.text('提醒'), findsOneWidget);
    expect(find.text('日常'), findsOneWidget);
    expect(find.text('背包'), findsOneWidget);
    expect(find.text('批量'), findsOneWidget);
    // 「多人」页仍在代码里，但顶栏不给入口（用户 2026-11-02）。
    expect(find.text('多人'), findsNothing);
    expect(find.text('后台'), findsOneWidget);
    expect(find.text('高级'), findsOneWidget);
    expect(find.text('设置'), findsOneWidget);
    // 旧页名彻底消失。
    expect(find.text('主面板'), findsNothing);
    expect(find.text('功能'), findsNothing);
    expect(find.text('记录'), findsNothing);

    // 初始页 = 账号页（空态有专属文案）。
    expect(find.text('还没有账号'), findsWidgets);

    // 切到「批量（一键）」页：无账号时显示空态 + 去账号页入口。
    await tester.tap(find.text('批量'));
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('一键日常'), findsNothing, reason: '无账号时只显示空态');
    expect(find.text('还没有一键方案'), findsNothing, reason: '无账号时是账号空态，不是方案空态');

    // 空态里有去账号页的入口。
    expect(find.text('去添加账号'), findsOneWidget);

    // 切到日常页：清单三栏入口（空账号提示）。
    await tester.tap(find.text('日常'));
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('一键日常'), findsNothing);
    expect(find.text('还没有账号'), findsOneWidget);

    // 切到设置页：首屏有「执行」组；「登录」组在折线以下（ListView 懒构建），
    // 向上滚到可见再断言。
    await tester.tap(find.text('设置'));
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('危险步骤跑前二次确认'), findsOneWidget);
    await tester.drag(find.text('危险步骤跑前二次确认'), const Offset(0, -800));
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('隐身浏览器登录（推荐）'), findsOneWidget);
    expect(
      find.text('干跑（只记日志，不发包）'),
      findsNothing,
      reason: '干跑已删（假回包 = 伪造服务端状态，见 ARCHIVE #54）',
    );
    expect(
      find.text('启动自动登录'),
      findsNothing,
      reason: '「启动自动登录」已删除 —— 对齐官方：启动不做登录，点「登录」才登录',
    );
    // 「测试登录」文案已全改「登录」。
    expect(find.text('测试登录'), findsNothing);
  });

  testWidgets('窄屏（<900）改用底部导航栏，rail 隐藏', (tester) async {
    final rt = await buildRuntime(tester);
    tester.view.physicalSize = const Size(600, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [runtimeProvider.overrideWithValue(rt)],
        child: MaterialApp(theme: buildTheme(), home: const Shell()),
      ),
    );
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.byType(NavigationRail), findsNothing);
  });

  testWidgets('窄屏底部导航：八个 tab 的文字**常驻**（不只选中项）', (tester) async {
    final rt = await buildRuntime(tester);
    tester.view.physicalSize = const Size(600, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [runtimeProvider.overrideWithValue(rt)],
        child: MaterialApp(theme: buildTheme(), home: const Shell()),
      ),
    );
    await tester.pump(const Duration(milliseconds: 50));

    final bar = tester.widget<NavigationBar>(find.byType(NavigationBar));
    expect(
      bar.labelBehavior,
      NavigationDestinationLabelBehavior.alwaysShow,
      reason: '竖版 8 个入口只有图标认不出来 —— 文字常驻（用户 2026-10-30）',
    );
    // 未选中的「设置 / 高级」也得有文字（以前只有图标）。
    expect(find.text('设置'), findsOneWidget);
    expect(find.text('高级'), findsOneWidget);
  });

  testWidgets('日志**停靠**在内容区底部：不占左侧顶级 tab、不压状态栏、页面让位不重叠', (tester) async {
    final rt = await buildRuntime(tester);
    await pumpShell(tester, rt); // 1440 × 900 → 左侧 rail

    final panel = tester.getRect(find.byKey(const ValueKey<String>('log-panel')));
    // 左边界 = 导航栏 72 + 分隔线 1：**左侧那列顶级 tab 不再被日志占掉**
    // （用户 2026-10-30：原来是占满整个下方，现在不遮挡左侧导航）。
    expect(panel.left, 73, reason: '从导航栏右边起算，不遮挡左侧顶级 tab');
    expect(panel.right, 1440, reason: '右边界贴窗口');
    expect(panel.bottom, 900 - kStatusBarHeight, reason: '紧贴状态栏上沿，不压状态栏');

    // 停靠 = 页面在上、日志在下：页面**让位**而不是被盖住。
    final page = tester.getRect(find.byType(AccountsPage));
    expect(
      page.bottom,
      lessThanOrEqualTo(panel.top),
      reason: '页面底边在日志顶边之上 —— 是停靠，不是浮层',
    );
    expect(
      panel.top,
      greaterThan(500),
      reason: '日志在下方（展开高默认 220），页面仍占上面大半',
    );

    // 收起 → 一条细条，仍然贴底、仍然只占内容区宽。
    await tester.tap(find.byTooltip('收起日志 (Ctrl+`)'));
    await tester.pump(const Duration(milliseconds: 50));
    final bar = tester.getRect(
      find.byKey(const ValueKey<String>('log-panel-collapsed')),
    );
    expect(bar.height, kLogPanelCollapsedHeight);
    expect(bar.left, 73);
    expect(bar.right, 1440);
    expect(bar.bottom, 900 - kStatusBarHeight);
  });
}
