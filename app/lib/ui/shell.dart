import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey, SystemNavigator;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../bootstrap.dart';
import '../platform/capability.dart';
import '../platform/captcha_prompt.dart';
import '../platform/keep_alive.dart';
import '../platform/login_browser.dart';
import '../platform/silent_login.dart';
import '../services/session_registry.dart' show RegistryEvent;
import '../core/exit.dart';
import 'nav.dart';
import 'pages/accounts_page.dart';
import 'pages/background_page.dart';
import 'pages/bag_page.dart';
import 'pages/batch_page.dart';
import 'pages/daily_page.dart';
import 'pages/login_browser_page.dart';
import 'pages/multiplayer_page.dart';
import 'pages/reminders_page.dart';
import 'pages/settings_page.dart';
import 'pages/templates_page.dart';
import 'pages/toolbox_page.dart';
import 'tokens.dart';
import 'widgets/bag_pause_banner.dart';
import 'widgets/dialogs/autostart_dialog.dart';
import 'widgets/dialogs/captcha_dialog.dart';
import 'widgets/exit_dialogs.dart';
import 'widgets/log_panel.dart';
import 'widgets/reminders/reminder_dot.dart';
import 'widgets/system_inset.dart';
import 'widgets/workspace_status_bar.dart';
import 'window_size.dart';

class _Dest {
  const _Dest(
    this.icon,
    this.activeIcon,
    this.label, {
    this.dot = false,
    this.backgroundDot = false,
  });
  final IconData icon;
  final IconData activeIcon;
  final String label;

  /// 有未读提醒时，在这一项的图标上叠小红点（只有「提醒」项）。
  final bool dot;

  /// 后台有异常 / 暂停时，在这一项的图标上叠小红点（只有「后台」项）。
  /// **与提醒红点各走各的判据**，不共用。
  final bool backgroundDot;
}

/// 九页：账号 ▸ 提醒 ▸ 日常 ▸ 批量 ▸ 多人 ▸ 后台 ▸ 背包 ▸ 模板 ▸ 设置。
///
/// 其中「多人」当前**不给入口**（见 [kMultiplayerTabVisible]），实际显示八页。
const List<_Dest> _dests = <_Dest>[
  _Dest(Icons.people_outline, Icons.people, '账号'),
  _Dest(Icons.notifications_outlined, Icons.notifications, '提醒', dot: true),
  _Dest(Icons.checklist_outlined, Icons.checklist, '日常'),
  _Dest(Icons.rocket_launch_outlined, Icons.rocket_launch, '批量'),
  _Dest(Icons.groups_outlined, Icons.groups, '多人'),
  _Dest(Icons.schedule_outlined, Icons.schedule, '后台', backgroundDot: true),
  _Dest(Icons.backpack_outlined, Icons.backpack, '背包'),
  _Dest(Icons.dashboard_customize_outlined, Icons.dashboard_customize, '高级'),
  _Dest(Icons.settings_outlined, Icons.settings, '设置'),
  _Dest(Icons.build_outlined, Icons.build, '工具箱'),
];

/// 「多人」页**顶栏不给入口**（2026-11-02 用户拍板）：导航栏里不出现这项，
/// 页内也别处不再往它跳。页面代码与执行链路都还在，只是用户点不到。
///
/// 重新开放 = 这里改 `true`，同时把 `domain/multiplayer.dart` 的
/// `kMultiplayerEnabled` 一起改 `true`。
const bool kMultiplayerTabVisible = false;

/// 「多人」页在 [_dests] / `pages` 里的下标（两处必须同步改）。
const int _multiplayerIndex = 4;

/// 实际显示出来的 tab 下标（隐藏「多人」时，它后面那几页依次前移一位）。
List<int> _visibleTabIndices() => <int>[
      for (var i = 0; i < _dests.length; i++)
        if (kMultiplayerTabVisible || i != _multiplayerIndex) i,
    ];

/// 宽屏判定改用 Material 3 窗口尺寸分档（见 `window_size.dart`）：
/// compact/medium（<840）用底部导航栏，expanded/large（>=840）用左侧 rail。
/// 原来的 `const double _wideBreakpoint = 900` 已删除，断点改用官方标准值。
///
/// 实测影响：本机手机竖屏 411dp 与横屏 914dp **行为都不变**
/// （914 在旧的 900 与新的 840 下都判宽屏）；唯一变化是 840~899dp 这一段，
/// 从底部导航变成左侧导航（840dp 放 rail + 内容本就宽裕，方向是更合理）。

/// 主外壳：响应式导航 + 内容 + 底部可拖拽日志面板（Ctrl+` 收起/展开）。
class Shell extends ConsumerStatefulWidget {
  const Shell({super.key});

  @override
  ConsumerState<Shell> createState() => _ShellState();
}

class _ShellState extends ConsumerState<Shell> {
  /// 手机返回键的关闭提示正在弹（防连按重复弹）。
  bool _closing = false;

  /// 在线态事件（这里只为了抓「首次登录成功」，去弹后台启动引导）。
  StreamSubscription<RegistryEvent>? _loginSub;

  /// 本次进程已处理过引导（防同一秒多条在线事件重复弹）。
  bool _autoStartHandled = false;

  @override
  void initState() {
    super.initState();
    final rt = ref.read(runtimeProvider);
    // 厂商冻结是手机后台掉线的根因：首次登录成功后提示一次去系统设置开启
    // 「后台启动」。厂商没有读取接口 → 只提示、不自检，每安装一次。
    _loginSub = rt.registry.events.listen(_maybePromptAutoStart);
    // 浏览器内核登录要 Navigator / 引擎：只有这里（外壳起来后）能挂。
    LoginBrowser.register(
      (u, p) => showLoginBrowserPage(
        username: u,
        password: p,
        dataDir: rt.dataDir,
        log: rt.log,
      ),
    );
    // P0 静默链：隐身 WebView 优先（无窗口），设置可关。
    LoginBrowser.registerSilent(
      (u, p) => silentWebViewLogin(u, p, dataDir: rt.dataDir, log: rt.log),
    );
    LoginBrowser.setSilentEnabled(rt.settings.silentBrowserLogin);
    // 限流 / 要验证码：直接开可见登录窗（不再询问——这两种情况都只能人工输入）。
    LoginBrowser.registerRateLimitAsk(
        (u, p, reason) => _openRateLimitWindow(rt, u, p, reason));
    // 没有浏览器登录窗口的平台（安卓）：自动识别失败时用图片 + 输入框兜底。
    if (!PlatformCapability.canBrowserLogin) {
      CaptchaPrompt.register((image, hint) {
        final nav = rootNavKey.currentState;
        if (nav == null) return Future<String?>.value();
        return showCaptchaPrompt(nav.context, image, hint);
      });
    }
    // 对齐官方客户端：启动不做登录、零校验，所有账号显示「未登录」，
    // 点「登录」才登录（「启动自动登录」已删除）。
  }

  @override
  void dispose() {
    _loginSub?.cancel();
    super.dispose();
  }

  /// 首次登录成功 → 弹一次「去系统设置允许后台启动」。
  ///
  /// 只在手机上、后台保活开着、且本次安装没提示过时弹。标记**先落盘再弹**：
  /// 弹窗期间进程被杀，下次也不会再打扰（设置页里的入口始终在）。
  Future<void> _maybePromptAutoStart(RegistryEvent e) async {
    if (!e.online || _autoStartHandled) return;
    _autoStartHandled = true;
    final rt = ref.read(runtimeProvider);
    if (!PlatformCapability.isAndroid || !rt.settings.onlineKeepAlive) return;
    if (rt.settings.autoStartGuideShown) return;
    rt.settings.autoStartGuideShown = true;
    await rt.settings.save();
    rt.log.debug('keepalive', '首次登录 → 提示开启后台启动');
    final brand = await KeepAliveBridge.manufacturer();
    if (!mounted) return;
    await showAutoStartGuide(context, manufacturer: brand);
  }

  @override
  Widget build(BuildContext context) {
    final index = ref.watch(navIndexProvider);
    // 「多人」不显示时，已保存的下标可能正好指向它（或被隐藏页后面的页面前移）
    // → 用可见表换算：tabPos 给导航栏，pageIndex 给内容区。
    final visibleTabs = _visibleTabIndices();
    var tabPos = visibleTabs.indexOf(index);
    if (tabPos < 0) tabPos = 0;
    final pageIndex = visibleTabs[tabPos];
    final lp = ref.watch(logPanelProvider);
    final logPrefs = ref.read(logPanelProvider.notifier);
    final rt = ref.read(runtimeProvider);
    // 后台红点只看「异常签名是否已看过」；`BackgroundService` 是 ChangeNotifier，
    // 下面的 ListenableBuilder 负责在状态变化时重建（不能用 ref.watch）。
    final bgSeen = ref.watch(backgroundSeenProvider);
    // 按 Material 3 窗口尺寸分档决定导航形态（不要按竖屏/横屏分档）；
    // 例外：「启用横屏」打开 = 用户**显式要横屏布局** —— 物理宽度不足 840
    // 的小屏手机也抬到 medium 断点判（`window_size.dart`，用户 2026-10-23）。
    final wide = useNavRail(
      MediaQuery.sizeOf(context).width,
      forcedLandscape: ref.watch(landscapeProvider),
    );

    const pages = <Widget>[
      AccountsPage(),
      RemindersPage(),
      DailyPage(),
      BatchPage(),
      MultiplayerPage(),
      BackgroundPage(),
      BagPage(),
      TemplatesPage(),
      SettingsPage(),
      ToolboxPage(),
    ];

    final shell = ListenableBuilder(
      listenable: rt.background,
      builder: (context, _) {
        final bg = rt.background;
        final bgDot =
            bg.issueSignature.isNotEmpty && bg.issueSignature != bgSeen;

        // 手机横屏时高度只有 411dp，带文字的导航项放不下 → RenderFlex 纵向溢出。
        // `NavigationRail` 自带 scrollable 会修好它，但滚动容器里高度无界，
        // `groupAlignment` 就失效了（桌面端会变形），所以**只在矮窗口启用**。
        final rail = LayoutBuilder(
          builder: (context, c) => NavigationRail(
            selectedIndex: tabPos,
            onDestinationSelected: (p) => _select(visibleTabs[p]),
            labelType: NavigationRailLabelType.all,
            groupAlignment: -0.8,
            scrollable: c.maxHeight < 400,
            destinations: [
              for (final i in visibleTabs)
                NavigationRailDestination(
                  icon: _destIcon(_dests[i], active: false, bgDot: bgDot),
                  selectedIcon: _destIcon(_dests[i], active: true, bgDot: bgDot),
                  label: Text(_dests[i].label),
                ),
            ],
          ),
        );

        // **日志停靠在内容区底部**（用户 2026-10-30）：页面在上、日志在下，
        // 各占一块、谁也不盖谁 —— 不是浮层（所以没有 Stack / Positioned / 阴影）。
        //
        // 关键：停靠条挂在**内容列**里，不是挂在整个窗口上。以前它是 body 的一行、
        // 横跨整个宽度，连左侧那列顶级 tab 的位置也一起吃了；现在它从**导航栏右边**
        // 起算，左边导航、底部状态栏都不受影响。
        final content = Column(
          children: [
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(Gaps.xs),
                child: pages[pageIndex],
              ),
            ),
            // 收起 = 26 高的一条细条；展开 = 可拖拽调高的日志面板。
            const LogPanel(full: false),
          ],
        );

        final pageArea = wide
            ? Row(
                children: [
                  SizedBox(width: 72, child: rail),
                  const VerticalDivider(width: 1, thickness: 1),
                  Expanded(child: content),
                ],
              )
            : content;

        return CallbackShortcuts(
          bindings: <ShortcutActivator, VoidCallback>{
            const SingleActivator(LogicalKeyboardKey.backquote, control: true):
                logPrefs.toggle,
          },
          child: Focus(
            autofocus: true,
            child: Scaffold(
              // 安卓 edge-to-edge：状态栏 / 手势条区域要让出来，否则顶部那行
              // （如全屏日志的「退出全屏 / 收起」）被系统栏压住、点击也被系统吃掉。
              // 桌面端 insets 全 0，这两个包裹都是直通的，布局一字不变。
              bottomNavigationBar: wide
                  ? null
                  : SystemInset(
                      top: false,
                      child: NavigationBar(
                        selectedIndex: tabPos,
                        // **选中项以外的 tab 也常驻文字**（用户 2026-10-30）：
                        // 只有图标的导航项必须靠记忆认，尤其竖版多个入口。
                        // 栏高 / 点击区域不变，只是每项下面多一行两字标签。
                        labelBehavior:
                            NavigationDestinationLabelBehavior.alwaysShow,
                        onDestinationSelected: (p) => _select(visibleTabs[p]),
                        destinations: [
                          for (final i in visibleTabs)
                            NavigationDestination(
                              icon: _destIcon(_dests[i],
                                  active: false, bgDot: bgDot),
                              selectedIcon: _destIcon(_dests[i],
                                  active: true, bgDot: bgDot),
                              label: _dests[i].label,
                            ),
                        ],
                      ),
                    ),
              body: SystemInset(
                child: Column(
                  children: [
                    // 「背包已满」常驻横幅（非模态）：任务挂起时出现，
                    // 用户去背包页清完点「继续」，任务接着跑。
                    const BagPauseBanner(),
                    // 全屏日志：日志占满主体（页面暂时隐藏），与以前一致。
                    Expanded(
                      child: lp.full ? const LogPanel(full: true) : pageArea,
                    ),
                    const WorkspaceStatusBar(),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
    return PopScope<Object?>(
      // 手机系统返回键 = 「关闭程序」：先提示再退。
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        unawaited(_handleBack());
      },
      child: shell,
    );
  }

  /// 手机返回键的「关闭程序」：弹提示 → 用户选退出才断开连接并退出。
  /// 桌面窗口关闭由平台层 / 托盘处理，不在这里重复拦截。
  Future<void> _handleBack() async {
    if (_closing) return;
    _closing = true;
    try {
      final rt = ref.read(runtimeProvider);
      final action = await requestAppExit(rt);
      if (action != AppCloseAction.exit || !mounted) return;
      try {
        await rt.close();
      } on Object {
        /* 退出路径：收尾失败不挡退出 */
      }
      await SystemNavigator.pop();
    } finally {
      _closing = false;
    }
  }

  /// 切页：进「后台」时把当前异常签名记为已看（清红点）。
  void _select(int i) {
    if (i == kBackgroundPageIndex) {
      final sig = ref.read(runtimeProvider).background.issueSignature;
      if (ref.read(backgroundSeenProvider) != sig) {
        ref.read(backgroundSeenProvider.notifier).state = sig;
      }
    }
    ref.read(navIndexProvider.notifier).state = i;
  }

  /// 导航项图标：提醒与后台**各用各的红点**（不混在一起）：
  /// 「提醒」项走 `ReminderNavDot`；「后台」项只在 [bgDot] 为真时叠一个小红点。
  Widget _destIcon(_Dest d, {required bool active, required bool bgDot}) {
    final icon = Icon(active ? d.activeIcon : d.icon);
    if (d.dot) return ReminderNavDot(child: icon);
    if (d.backgroundDot && bgDot) {
      return Badge(
        smallSize: 8,
        backgroundColor: context.zc.danger,
        child: icon,
      );
    }
    return icon;
  }
}

/// 限流 / 要验证码：**直接**开可见登录窗（返回 `null` = 窗口起不来 / 组件缺失）。
///
/// 依据（用户 2026-10-29 拍板）：这两种情况都只能靠人工在窗口里输，
/// 多一个「要不要开窗口」的确认纯属多一次点击。
Future<LoginWindowResult?> _openRateLimitWindow(
  AppRuntime rt,
  String u,
  String p,
  LoginAskReason reason,
) {
  rt.log.debug(
    'login',
    '${reason == LoginAskReason.verification ? '需要验证码' : '被限流'} → 直接开可见登录窗',
  );
  return showLoginBrowserPage(
    username: u,
    password: p,
    dataDir: rt.dataDir,
    log: rt.log,
  );
}
