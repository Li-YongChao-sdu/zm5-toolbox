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
import 'package:zm5/domain/ticket.dart';
import 'package:zm5/engine/events.dart';
import 'package:zm5/engine/gate.dart';
import 'package:zm5/platform/capability.dart';
import 'package:zm5/platform/desktop_lifecycle.dart';
import 'package:zm5/services/account_service.dart';
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/services/run_service.dart';
import 'package:zm5/services/session_registry.dart';
import 'package:zm5/services/snapshot_service.dart';
import 'package:zm5/tasks/service/executability_engine.dart';
import 'package:zm5/ui/pages/changelog_page.dart';
import 'package:zm5/ui/pages/settings_page.dart';
import 'package:zm5/ui/theme.dart';
import 'package:zm5/ui/widgets/hint_icon.dart';
import 'package:zm5/ui/widgets/zm5_switch.dart';

/// 设置页：开关（左右拖动条）拖动 / 点击后必须**立即生效并停在原位**。
///
/// 曾经的 bug：本页是纯 ConsumerWidget，改设置只写 SettingsRepo（不通知 UI），
/// 开关的 `value` 永远读旧值 → 拖动完弹回原位、看着像「改不了」。
void main() {
  late Directory tmp;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('zm5_settings');
    // 防止任何用例误点「开机自启」—— 那会把**真实注册表**写脏。
    // （真托盘 / 真注册表不在 widget 测试的验证范围里。）
    debugDesktopLifecycleNoop = true;
  });

  tearDown(() {
    debugDesktopLifecycleNoop = false;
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

  Future<void> pumpSettings(
    WidgetTester tester,
    AppRuntime rt, {
    Size size = const Size(1440, 900),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [runtimeProvider.overrideWithValue(rt)],
        child: MaterialApp(
          theme: buildTheme(),
          home: const SettingsPage(),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 50));
  }

  Finder switchOf(String title) => find.descendant(
        of: find.widgetWithText(Zm5SwitchTile, title),
        matching: find.byType(Switch),
      );

  /// 「高级」折叠带：整行都是点击区。
  Finder advancedToggle() =>
      find.byKey(const ValueKey<String>('settings-advanced-toggle'));

  /// 展开「高级」区（默认是收起的）。
  Future<void> expandAdvanced(WidgetTester tester) async {
    await tester.ensureVisible(advancedToggle());
    await tester.tap(advancedToggle());
    await tester.pumpAndSettle();
  }

  /// 数值输入框的 key 是「标题-当前值」（`settings_page.dart` 的 `_num`）。
  Finder numField(String title, int value) =>
      find.byKey(ValueKey<String>('$title-$value'));

  /// 数值框当前是否可编辑（`_num` 的 `enabled`）。
  bool numEnabled(WidgetTester tester, String title, int value) =>
      tester
          .widget<TextField>(find.descendant(
            of: numField(title, value),
            matching: find.byType(TextField),
          ))
          .enabled ??
      true;

  testWidgets('点开关：立即打开并停住（不再读旧值）', (tester) async {
    final rt = await buildRuntime(tester);
    await pumpSettings(tester, rt);

    // 用「隐身浏览器登录」（默认开）当样本 —— 干跑开关已删（没用的口子）。
    expect(rt.settings.silentBrowserLogin, isTrue);
    final sw = switchOf('隐身浏览器登录（推荐）');
    await tester.ensureVisible(sw);
    await tester.tap(sw);
    await tester.pumpAndSettle();

    expect(rt.settings.silentBrowserLogin, isFalse);
    // 开关自身也必须是「关」——旧值不再回弹。
    expect(tester.widget<Switch>(sw).value, isFalse);
  });

  testWidgets('左右拖动开关：拖到哪停哪（拖完不弹回原位）', (tester) async {
    final rt = await buildRuntime(tester);
    await pumpSettings(tester, rt);

    // 「危险步骤跑前二次确认」默认开 → 往左拖应该关掉。
    expect(rt.settings.confirmDanger, isTrue);
    final sw = switchOf('危险步骤跑前二次确认');
    await tester.ensureVisible(sw);
    await tester.drag(sw, const Offset(-80, 0));
    await tester.pumpAndSettle();

    expect(rt.settings.confirmDanger, isFalse);
    expect(tester.widget<Switch>(sw).value, isFalse);
  });

  testWidgets('开发者专用 / 无用设置项不再暴露给用户', (tester) async {
    final rt = await buildRuntime(tester);
    await pumpSettings(tester, rt);

    // 页面顶部不滚就能看到的死开关：只在设置页自己读写，`lib/` 里没有运行时
    // 消费者（置灰与可执行性判定走 ExecutabilityEngine）。
    expect(find.text('显示不可用的日常任务'), findsNothing,
        reason: '无运行时消费者的死开关 —— 显示得像功能却不产生任何效果');

    // 整页滚到底（这三个当年排在「执行」组末尾，不滚看不到）。
    final list = find.byType(Scrollable).first;
    await tester.fling(list, const Offset(0, -3000), 2000);
    await tester.pumpAndSettle();

    // 先证明真的滚到了底部（否则下面的 findsNothing 可能只是「没渲染」）。
    expect(find.text('执行参数摘要'), findsOneWidget);

    expect(find.text('gate 地址覆盖'), findsNothing, reason: '纯排障入口，不该给用户');
    expect(find.text('日志级别'), findsNothing, reason: '日志级别固定 debug，无需开关');
    expect(find.text('连接失败时重连 1 次'), findsNothing,
        reason: 'DEV.md §0.1：重试类能力现在不做，不留代码位');
    expect(find.text('重连开'), findsNothing);
    expect(find.textContaining('重连'), findsNothing,
        reason: '「执行参数摘要」里也不该再提重连');
  });

  testWidgets('长说明改成标题旁的问号提示（subtitle 只留动态数据）', (tester) async {
    final rt = await buildRuntime(tester);
    await pumpSettings(tester, rt);

    const hint = '日常清单里命中危险路由（点券 / 不可逆）时，跑之前弹一次总确认框';
    final tile = find.widgetWithText(Zm5SwitchTile, '危险步骤跑前二次确认');
    await tester.ensureVisible(tile);

    // 说明文字搬到 Tooltip；问号图标就在标题这一行里。
    expect(
      find.descendant(of: tile, matching: find.byTooltip(hint)),
      findsOneWidget,
      reason: '说明应该挂在问号图标的 Tooltip 上',
    );
    expect(
      find.descendant(of: tile, matching: find.byIcon(Icons.help_outline)),
      findsOneWidget,
    );
    expect(
      find.descendant(of: tile, matching: find.text(hint)),
      findsNothing,
      reason: '说明不该再占一整行 subtitle，只留动态数据',
    );
    // 控件本身照旧可用。
    expect(switchOf('危险步骤跑前二次确认'), findsOneWidget);
  });

  testWidgets('「关于」区：更新日志入口能打开更新日志页', (tester) async {
    final rt = await buildRuntime(tester);
    await pumpSettings(tester, rt);

    // 追加了「进图时长」分区后，页面变长：「关于」已在首屏之外，先滚到底。
    final list = find.byType(Scrollable).first;
    await tester.fling(list, const Offset(0, -3000), 2000);
    await tester.pumpAndSettle();

    final entry = find.text('更新日志');
    await tester.ensureVisible(entry);
    expect(find.text('当前版本 v$kAppVersion'), findsOneWidget,
        reason: '副标题显示当前程序版本（动态数据）');
    await tester.tap(entry);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.byType(ChangelogPage), findsOneWidget);
  });

  testWidgets('「关于」区：删掉「开发约定」，其它项保留', (tester) async {
    final rt = await buildRuntime(tester);
    await pumpSettings(tester, rt);

    final list = find.byType(Scrollable).first;
    await tester.fling(list, const Offset(0, -3000), 2000);
    await tester.pumpAndSettle();
    expect(find.text('执行参数摘要'), findsOneWidget,
        reason: '确认真的滚到了「关于」区');

    // 保留项。
    expect(find.text('更新日志'), findsOneWidget);
    expect(find.text('数据与隐私'), findsOneWidget);

    // 删掉的：给用户看 P0/P1/P2/P3 这类内部约定，用户看不懂也不需要。
    expect(find.text('开发约定'), findsNothing);
    expect(find.textContaining('docs/DEV.md'), findsNothing);
    expect(find.textContaining('P0'), findsNothing);
  });

  // ------------------------------------------------- A：禁止使用点券 = 开关
  // （用户 2026-10-26 定稿：开关一眼看出启没启用；上限默认 0；两行都不带提示。）

  testWidgets('禁止使用点券：默认开（上限置灰 0）；关掉后可填上限、要落盘',
      (tester) async {
    final rt = await buildRuntime(tester);
    await pumpSettings(tester, rt);

    expect(rt.settings.spendMode, SpendMode.freeOnly, reason: '默认禁止使用点券');
    expect(rt.settings.dailyTicketLimit, 0, reason: '上限默认 0');
    final sw = switchOf('禁止使用点券');
    await tester.ensureVisible(sw);
    expect(tester.widget<Switch>(sw).value, isTrue, reason: '开关一眼看出「已启用」');
    expect(numEnabled(tester, '点券使用上限', 0), isFalse,
        reason: '禁止时上限不生效 → 置灰');
    // 两行都不带问号提示（用户 2026-10-26：删掉）。
    expect(
      find.descendant(
        of: find.widgetWithText(ListTile, '点券使用上限'),
        matching: find.byIcon(Icons.help_outline),
      ),
      findsNothing,
    );

    // 关掉 = 允许使用 → 上限可编辑、要落盘。
    await tester.tap(sw);
    await tester.pumpAndSettle();
    expect(rt.settings.spendMode, SpendMode.dailyBudget);
    expect(tester.widget<Switch>(switchOf('禁止使用点券')).value, isFalse);
    expect(numEnabled(tester, '点券使用上限', 0), isTrue);
    await tester.enterText(numField('点券使用上限', 0), '3000');
    await tester.pump(const Duration(milliseconds: 50));
    expect(rt.settings.dailyTicketLimit, 3000, reason: '数值改了要落盘');

    // 开回去 → 禁止，上限重新置灰（值保留）。
    await tester.tap(switchOf('禁止使用点券'));
    await tester.pumpAndSettle();
    expect(rt.settings.spendMode, SpendMode.freeOnly);
    expect(numEnabled(tester, '点券使用上限', 3000), isFalse);
  });

  testWidgets('执行参数摘要：点券行跟着策略说「禁止」', (tester) async {
    final rt = await buildRuntime(tester);
    await pumpSettings(tester, rt);

    final summary = find.textContaining('执行参数摘要').first;
    await tester.ensureVisible(summary);
    // 摘要挂在同一 ListTile 的 subtitle 上。
    final tile = tester.widget<ListTile>(
      find.ancestor(of: summary, matching: find.byType(ListTile)).first,
    );
    expect((tile.subtitle! as Text).data, contains('点券禁止'));
    expect((tile.subtitle! as Text).data, isNot(contains('点券上限')),
        reason: '禁止下不该出现「点券上限」（那会暗示预算已生效）');
  });

  testWidgets('高级：默认收起（两项都看不到）；展开后出现且能改、能落盘', (tester) async {
    final rt = await buildRuntime(tester);
    await pumpSettings(tester, rt);

    expect(find.text('高级'), findsOneWidget, reason: '折叠区要有清晰标题');
    expect(find.text('单请求最小间隔（毫秒）'), findsNothing,
        reason: '技术项默认折叠，主干区不再占地方');
    expect(find.text('掉落领取并发'), findsNothing);

    await expandAdvanced(tester);
    expect(find.text('单请求最小间隔（毫秒）'), findsOneWidget);
    expect(find.text('掉落领取并发'), findsOneWidget);

    // 展开后照旧能改、能落盘。
    await tester.enterText(numField('掉落领取并发', 256), '24');
    await tester.pump(const Duration(milliseconds: 50));
    expect(rt.settings.dropClaimConcurrency, 24);
    expect(rt.settings.minIntervalMs, 200, reason: '没动的那项不许被顺手写');

    await tester.enterText(numField('单请求最小间隔（毫秒）', 200), '0');
    await tester.pump(const Duration(milliseconds: 50));
    expect(rt.settings.minIntervalMs, 0);
  });

  // --------------------------------------------------------------- C：改名

  testWidgets('改名：每日请求上限（「今日消息上限」消失，摘要同步口径）', (tester) async {
    final rt = await buildRuntime(tester);
    await pumpSettings(tester, rt);

    expect(find.text('每日请求上限'), findsOneWidget);
    expect(find.text('今日消息上限'), findsNothing);
    expect(rt.settings.dailyLimit, 100000, reason: '设置键与语义不变');

    final list = find.byType(Scrollable).first;
    await tester.fling(list, const Offset(0, -3000), 2000);
    await tester.pumpAndSettle();
    expect(find.text('执行参数摘要'), findsOneWidget, reason: '确认真的滚到底了');
    expect(find.textContaining('每日请求 100000'), findsOneWidget,
        reason: '摘要也用「每日请求」口径');
    expect(find.textContaining('今日上限'), findsNothing,
        reason: '旧口径彻底不出现');
  });

  // --------------------------------------------------- 数值项：上限与夹持

  testWidgets('每日请求上限：能填到一亿，切页回来不回退', (tester) async {
    final rt = await buildRuntime(tester);
    await pumpSettings(tester, rt);

    // 默认值 100000 —— 它是**默认值**，不是允许填写的上限。
    expect(rt.settings.dailyLimit, 100000);
    await tester.enterText(
      numField('每日请求上限', 100000),
      '$kDailyLimitMax',
    );
    await tester.pump(const Duration(milliseconds: 50));
    expect(rt.settings.dailyLimit, kDailyLimitMax,
        reason: '2026-11-09：上限曾写死 100000，输入大数被静默夹回');

    // 切到别的页面再切回来（整页重建）：读的必须是刚存下的值。
    await tester.pumpWidget(const SizedBox());
    await pumpSettings(tester, rt);
    expect(
      find.byKey(ValueKey<String>('每日请求上限-$kDailyLimitMax')),
      findsOneWidget,
      reason: '回来还得显示刚填的一亿（曾经变回 100000）',
    );
    expect(rt.settings.dailyLimit, kDailyLimitMax);
  });

  testWidgets('数值越界：打字途中不静默落盘，提交才夹回并显示', (tester) async {
    final rt = await buildRuntime(tester);
    await pumpSettings(tester, rt);
    await expandAdvanced(tester);

    // 「掉落领取并发」范围 1~256：填 999 时**不能**把 256 悄悄存进去
    // （输入框还显示 999 → 用户以为设成功，切页回来才发现「变回去」）。
    await tester.enterText(numField('掉落领取并发', 256), '999');
    await tester.pump(const Duration(milliseconds: 50));
    expect(rt.settings.dropClaimConcurrency, 256, reason: '越界值不落盘');

    // 回车提交：夹回上限并重建，露出真实生效值。
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump(const Duration(milliseconds: 50));
    expect(rt.settings.dropClaimConcurrency, 256);
    expect(
      find.byKey(const ValueKey<String>('掉落领取并发-256')),
      findsOneWidget,
      reason: '提交后输入框要显示夹回后的值',
    );
  });

  testWidgets('数值项自带取值范围提示（不用猜上限）', (tester) async {
    final rt = await buildRuntime(tester);
    await pumpSettings(tester, rt);

    // 范围写在问号提示里：`可填 <min> ~ <max>`。
    final icon = find.descendant(
      of: find.widgetWithText(ListTile, '每日请求上限'),
      matching: find.byType(HintIcon),
    );
    expect(icon, findsOneWidget);
    expect(
      tester.widget<HintIcon>(icon).message,
      contains('可填 100 ~ $kDailyLimitMax'),
    );
  });

  // --------------------------------------------------- D：进图时长区已移除

  testWidgets('设置页不再有「进图时长」区（四档已挪进各任务参数弹窗）', (tester) async {
    final rt = await buildRuntime(tester);
    await pumpSettings(tester, rt);
    expect(find.text('进图时长'), findsNothing,
        reason: '2026-10-17：改成各任务自己的参数，设置页该区删除');
  });

  // ------------------------------------------------------------- 窄屏

  testWidgets('窄屏 411dp：点券两档 + 展开「高级」都不溢出', (tester) async {
    final rt = await buildRuntime(tester);
    await pumpSettings(tester, rt, size: const Size(411, 914));

    expect(find.text('禁止使用点券'), findsOneWidget);
    expect(find.text('点券使用上限'), findsOneWidget);
    await expandAdvanced(tester);
    expect(find.text('单请求最小间隔（毫秒）'), findsOneWidget);
    expect(find.text('掉落领取并发'), findsOneWidget);
    expect(tester.takeException(), isNull, reason: '窄屏展开高级区不该溢出');
  });

  // --------------------------------------------------------- 启用横屏

  testWidgets('手机端：外观里有「启用横屏」，点一下立即落盘', (tester) async {
    // 测试跑在 Windows 上，用 override 模拟手机（真机恒为 null，不影响运行）。
    PlatformCapability.debugIsMobileOverride = true;
    addTearDown(() => PlatformCapability.debugIsMobileOverride = null);

    final rt = await buildRuntime(tester);
    await pumpSettings(tester, rt);

    expect(rt.settings.landscape, isFalse, reason: '默认跟随系统自动旋转');
    final sw = switchOf('启用横屏');
    await tester.ensureVisible(sw);
    await tester.tap(sw);
    await tester.pumpAndSettle();

    expect(rt.settings.landscape, isTrue, reason: '点开要落盘');
    expect(tester.widget<Switch>(switchOf('启用横屏')).value, isTrue,
        reason: '开关自己也要停在「开」（不能弹回）');
    expect(tester.takeException(), isNull);
  });

  testWidgets('桌面：不渲染「启用横屏」（锁方向对桌面没意义）', (tester) async {
    PlatformCapability.debugIsMobileOverride = false;
    addTearDown(() => PlatformCapability.debugIsMobileOverride = null);

    final rt = await buildRuntime(tester);
    await pumpSettings(tester, rt);

    expect(find.text('启用横屏'), findsNothing,
        reason: '桌面上没有可旋转的屏幕，摆在设置里只会让人以为没生效');
    expect(find.text('主题模式'), findsOneWidget, reason: '「外观」区本身仍在');
  });

  // ------------------------------------------------ 启动与关闭（仅桌面）

  testWidgets('桌面：出现「启动与关闭」两项（关窗到托盘 / 开机自启）', (tester) async {
    PlatformCapability.debugIsMobileOverride = false;
    addTearDown(() => PlatformCapability.debugIsMobileOverride = null);

    final rt = await buildRuntime(tester);
    await pumpSettings(tester, rt);

    expect(find.text('启动与关闭'), findsOneWidget);
    expect(find.text('关闭窗口时最小化到托盘'), findsOneWidget);
    expect(find.text('开机自启'), findsOneWidget);

    // 「关窗到托盘」默认开；点一下要落盘、开关停在原位（不弹回）。
    expect(rt.settings.closeToTray, isTrue);
    final sw = switchOf('关闭窗口时最小化到托盘');
    await tester.ensureVisible(sw);
    await tester.tap(sw);
    await tester.pumpAndSettle();
    expect(rt.settings.closeToTray, isFalse);
    expect(tester.widget<Switch>(switchOf('关闭窗口时最小化到托盘')).value, isFalse);

    // 开机自启默认关。
    expect(rt.settings.autoStart, isFalse);
    expect(tester.widget<Switch>(switchOf('开机自启')).value, isFalse);
  });

  testWidgets('手机端：不渲染「启动与关闭」（手机没有托盘 / 开机自启）', (tester) async {
    PlatformCapability.debugIsMobileOverride = true;
    addTearDown(() => PlatformCapability.debugIsMobileOverride = null);

    final rt = await buildRuntime(tester);
    await pumpSettings(tester, rt);

    expect(find.text('启动与关闭'), findsNothing);
    expect(find.text('关闭窗口时最小化到托盘'), findsNothing);
    expect(find.text('开机自启'), findsNothing,
        reason: '手机上没有可写入的开机自启入口，摆个点了没反应的开关只会误导');
    expect(find.text('主题模式'), findsOneWidget, reason: '「外观」区本身仍在');
  });
}
