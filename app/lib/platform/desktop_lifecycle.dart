/// 桌面生命周期：托盘图标 / 关窗到托盘 / 开机自启。
///
/// **只在桌面启用**：手机（安卓 / iOS）上所有函数一律 no-op，设置页也不渲染
/// 对应开关（[PlatformCapability.isMobile]）。原因很简单 —— 手机没有系统托盘，
/// 也没有「开机自启」这种由程序自己写入的入口。
///
/// 分层：本文件是**唯一**碰 `window_manager` / `tray_manager` /
/// `launch_at_startup` 的地方（与 `window_chrome.dart` 同口径）。关闭窗口时
/// 「取消 / 最小化到托盘 / 退出」的选择**不在这里做**：由调用方传进来的
/// `onCloseRequested` 决定（关闭提示是 UI 层的事），这里只负责执行结果。
library;

import 'dart:async';
import 'dart:io' show File, Platform;

import 'package:flutter/foundation.dart'
    show VoidCallback, debugPrint, visibleForTesting;
import 'package:flutter/services.dart' show rootBundle;
import 'package:launch_at_startup/launch_at_startup.dart';
import 'package:path/path.dart' as p;
import 'package:tray_manager/tray_manager.dart';
import 'package:window_manager/window_manager.dart';

import '../core/exit.dart';
import 'capability.dart';

/// 托盘图标资源（构建时从 `windows/runner/resources/app_icon.ico` 复制而来）。
const String _trayIconAsset = 'assets/app_icon.ico';

/// 自启项在注册表里的名字（见 `launch_at_startup` 的 Windows 实现）。
const String _autoStartAppName = 'zm5';

/// 测试用：为 true 时把所有平台调用整体短路（默认 false）。
///
/// widget 测试跑在 Windows 上，`isMobile` 天然是 false —— 不短路的话，
/// 点一下「开机自启」就会往**真实注册表**写东西。测试里把它置 true 即可安全
/// 验证 UI 接线。
@visibleForTesting
bool debugDesktopLifecycleNoop = false;

/// 桌面生命周期是否生效：手机、或测试显式短路时都不生效。
bool get _enabled => !PlatformCapability.isMobile && !debugDesktopLifecycleNoop;

void Function(String message) _log = debugPrint;

Future<AppCloseAction> Function() _onCloseRequested = () async =>
    AppCloseAction.exit;
Future<void> Function() _onExit = () async {};
VoidCallback _onPauseAll = () {};

bool _initialized = false;
bool _autoStartConfigured = false;

/// 托盘是否真的建起来了（图标/菜单初始化失败时为 false）。
///
/// 关闭提示据此决定要不要给「最小化到托盘」——否则用户点了会藏到一个
/// 没有托盘图标的窗口里，找不回来。
bool get desktopTrayAvailable => _trayIcon != null;

/// 正在退出（托盘「退出」/ 窗口关闭选退出）：后续关窗事件一律忽略。
bool _quitting = false;

/// 窗口已经销毁过（[quitDesktop] 与关窗回调可能各调一次，只生效一次）。
bool _windowDestroyed = false;

/// 正在等 `onCloseRequested` 的结果：连点关闭按钮不重复弹提示。
bool _handlingClose = false;

String _dataDir = '';
TrayIcon? _trayIcon;
Menu? _trayMenu;
Image? _trayIconImage;

/// 菜单项 / 图标必须由 Dart 侧**一直持有**：nativeapi 的包装对象带 finalizer，
/// 对象被 GC 掉就会把原生句柄释放掉（菜单还挂在托盘上 → 点一下就可能踩空）。
/// 与 `tray_manager` 旧版实现自己保留 `_menu` / `_icon` 是同一个理由。
final List<MenuItem> _trayMenuItems = <MenuItem>[];

_DesktopWindowListener? _windowListener;

/// 初始化桌面生命周期（**在 `runApp` 之后调**，失败不阻塞启动）。
///
/// * [dataDir]：数据目录（托盘图标落到 `<dataDir>/tmp/tray.ico`）。
/// * [onCloseRequested]：用户点了窗口关闭按钮时问「怎么办」—— 返回
///   [AppCloseAction.cancel] 不关、[AppCloseAction.tray] 收进托盘、
///   [AppCloseAction.exit] 真退出。
/// * [onExit]：确定退出时的收尾（`AppRuntime.close()` 之类）；
///   `tray` 分支不会调它。
/// * [onPauseAll]：托盘菜单「暂停全部自动触发」的动作（`background.pauseAll`）。
/// * [log]：日志出口（默认 `debugPrint`）。
Future<void> initDesktopLifecycle({
  required String dataDir,
  required Future<AppCloseAction> Function() onCloseRequested,
  required Future<void> Function() onExit,
  required VoidCallback onPauseAll,
  void Function(String message)? log,
}) async {
  if (!_enabled) return;
  if (_initialized) return;
  _initialized = true;

  _log = log ?? debugPrint;
  _dataDir = dataDir;
  _onCloseRequested = onCloseRequested;
  _onExit = onExit;
  _onPauseAll = onPauseAll;

  try {
    await windowManager.ensureInitialized();
    // 关窗**不直接退**：先交给 Dart 决定（托盘 / 退出 / 取消）。
    await windowManager.setPreventClose(true);
    _windowListener = _DesktopWindowListener();
    windowManager.addListener(_windowListener!);
  } on Object catch (e) {
    _log('窗口管理初始化失败（关窗拦截不可用）：$e');
  }

  try {
    await _setupTray();
  } on Object catch (e) {
    _log('托盘初始化失败（程序照常运行）：$e');
  }
}

/// 写入 / 删除「开机自启」（当前 exe）。
///
/// **只改系统自启项**；`SettingsRepo.autoStart` 由调用方写（设置页 / main），
/// 避免这里再依赖 data 层。失败只记日志（绿色版被移动、权限受限等）。
Future<void> setAutoStart(bool enabled) async {
  if (!_enabled) return;
  try {
    if (!_autoStartConfigured) {
      launchAtStartup.setup(
        appName: _autoStartAppName,
        appPath: Platform.resolvedExecutable,
      );
      _autoStartConfigured = true;
    }
    if (enabled) {
      await launchAtStartup.enable();
    } else {
      await launchAtStartup.disable();
    }
  } on Object catch (e) {
    _log('开机自启${enabled ? '开启' : '关闭'}失败：$e');
  }
}

/// 记录「关闭窗口时最小化到托盘」偏好。
///
/// 这里**不做平台动作**：关窗拦截常开，「取消 / 托盘 / 退出」由
/// [initDesktopLifecycle] 的 `onCloseRequested` 决定（它会读同一个设置）。
/// 保留这个入口是让设置页不必直接碰平台层。
Future<void> setCloseToTray(bool enabled) async {
  if (!_enabled) return;
  // 无需平台侧动作：上面说的「偏好」由调用方写进 SettingsRepo，
  // 关窗时 `onCloseRequested` 直接读那份设置。
}

/// 把主窗口收进托盘（不退出）。
Future<void> hideToTray() async {
  if (!_enabled) return;
  try {
    await windowManager.hide();
  } on Object catch (e) {
    _log('最小化到托盘失败：$e');
  }
}

/// 从托盘（重新）显示主窗口。
Future<void> showMainWindow() async {
  if (!_enabled) return;
  try {
    if (await windowManager.isMinimized()) await windowManager.restore();
    await windowManager.show();
    await windowManager.focus();
  } on Object catch (e) {
    _log('显示主窗口失败：$e');
  }
}

/// 真正退出窗口（托盘菜单「退出」、以及 `onExit` 收尾都走它）。
///
/// 幂等：重复调用只销毁一次窗口。
Future<void> quitDesktop() async {
  if (!_enabled) return;
  _quitting = true;
  await _disposeTray();
  await _destroyWindow();
}

// ------------------------------------------------------------------
// 内部
// ------------------------------------------------------------------

/// 托盘图标从 asset 读取 → 写 `<dataDir>/tmp/tray.ico` → 交给 nativeapi。
///
/// 必须落一个真实文件：`tray_manager` 的图标加载走系统图像解码（Windows 是
/// GDI+），只认路径 / base64，读不了 Flutter 的 asset bundle。
Future<void> _setupTray() async {
  final iconPath = await _materializeTrayIcon();

  final icon = TrayIcon.create();
  if (icon == null) throw StateError('无法创建托盘图标');

  final image = Image.fromFile(iconPath);
  if (image == null) throw StateError('无法加载托盘图标：$iconPath');
  icon.icon = image;
  icon.setTooltip('zm5日常助手');
  _trayIconImage = image;

  final menu = Menu.create();
  if (menu == null) throw StateError('无法创建托盘菜单');

  final showItem = MenuItem.createWithLabelAndType(
    '显示主窗口',
    MenuItemType.normal,
  );
  showItem?.addListener((event) {
    if (event is MenuItemClickedEvent) unawaited(showMainWindow());
  });
  if (showItem != null) _trayMenuItems.add(showItem);
  menu.addItem(showItem);

  final pauseItem = MenuItem.createWithLabelAndType(
    '暂停全部自动触发',
    MenuItemType.normal,
  );
  pauseItem?.addListener((event) {
    if (event is MenuItemClickedEvent) _onPauseAll();
  });
  if (pauseItem != null) _trayMenuItems.add(pauseItem);
  menu.addItem(pauseItem);

  menu.addSeparator();

  final quitItem = MenuItem.createWithLabelAndType('退出', MenuItemType.normal);
  quitItem?.addListener((event) {
    if (event is MenuItemClickedEvent) unawaited(_exitFromTray());
  });
  if (quitItem != null) _trayMenuItems.add(quitItem);
  menu.addItem(quitItem);

  icon.setContextMenu(menu);

  // 单击托盘图标 = 显示主窗口（Windows 习惯；右键才出菜单）。
  icon.addListener((event) {
    if (event is TrayIconClickedEvent) unawaited(showMainWindow());
  });
  icon.setVisible(true);

  _trayMenu = menu;
  _trayIcon = icon;
}

Future<String> _materializeTrayIcon() async {
  final data = await rootBundle.load(_trayIconAsset);
  final path = p.join(_dataDir, 'tmp', 'tray.ico');
  final file = File(path);
  await file.parent.create(recursive: true);
  await file.writeAsBytes(data.buffer.asUint8List(), flush: true);
  return path;
}

/// 托盘菜单「退出」：先把窗口叫回来再走同一个关闭确认，避免弹窗藏在隐藏窗口后面。
Future<void> _exitFromTray() async {
  if (_quitting || _handlingClose) return;
  await showMainWindow();
  await _handleWindowClose();
}

Future<void> _disposeTray() async {
  final menu = _trayMenu;
  final icon = _trayIcon;
  final image = _trayIconImage;
  final items = List<MenuItem>.of(_trayMenuItems);
  _trayMenu = null;
  _trayIcon = null;
  _trayIconImage = null;
  _trayMenuItems.clear();
  try {
    // 先摘托盘图标，再释放菜单（反过来的话原生侧还有引用）。
    icon?.dispose();
  } on Object catch (e) {
    _log('释放托盘图标失败：$e');
  }
  try {
    menu?.dispose();
  } on Object catch (e) {
    _log('释放托盘菜单失败：$e');
  }
  for (final item in items) {
    try {
      item.dispose();
    } on Object catch (e) {
      _log('释放托盘菜单项失败：$e');
    }
  }
  try {
    image?.dispose();
  } on Object catch (e) {
    _log('释放托盘图标资源失败：$e');
  }
}

Future<void> _destroyWindow() async {
  if (_windowDestroyed) return;
  _windowDestroyed = true;
  try {
    // 先放开关窗拦截，否则销毁流程可能又被 onWindowClose 拦回。
    await windowManager.setPreventClose(false);
  } on Object {
    /* 原生未就绪就算了，下一步照样尝试销毁 */
  }
  try {
    await windowManager.destroy();
  } on Object catch (e) {
    _log('销毁窗口失败：$e');
  }
}

Future<void> _handleWindowClose() async {
  if (_quitting || _handlingClose) return;
  _handlingClose = true;
  try {
    final action = await _onCloseRequested();
    switch (action) {
      case AppCloseAction.cancel:
        return;
      case AppCloseAction.tray:
        await windowManager.hide();
        return;
      case AppCloseAction.exit:
        _quitting = true;
        try {
          await _onExit();
        } on Object catch (e) {
          _log('退出收尾失败：$e');
        }
        await _destroyWindow();
    }
  } on Object catch (e) {
    _log('处理关闭请求失败（保持窗口打开）：$e');
  } finally {
    _handlingClose = false;
  }
}

class _DesktopWindowListener extends WindowListener {
  @override
  void onWindowClose() {
    unawaited(_handleWindowClose());
  }
}
