import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/core/exit.dart';
import 'package:zm5/data/repos.dart';
import 'package:zm5/data/store.dart';
import 'package:zm5/platform/capability.dart';
import 'package:zm5/platform/desktop_lifecycle.dart';

/// 桌面生命周期（托盘 / 关窗拦截 / 开机自启）的平台收口。
///
/// 真托盘 / 真注册表不在单测里碰：这里只钉三件事 ——
/// 能力开关（桌面 ⇄ 手机）、设置默认值、以及**手机端所有入口都是 no-op**。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(() {
    PlatformCapability.debugIsMobileOverride = null;
    debugDesktopLifecycleNoop = false;
  });

  test('PlatformCapability.isDesktop = !isMobile', () {
    PlatformCapability.debugIsMobileOverride = false;
    expect(PlatformCapability.isDesktop, isTrue);
    expect(PlatformCapability.isMobile, isFalse);

    PlatformCapability.debugIsMobileOverride = true;
    expect(PlatformCapability.isDesktop, isFalse);
    expect(PlatformCapability.isMobile, isTrue);
  });

  test('设置默认值：关窗到托盘 = 开、开机自启 = 关；写入后能落盘回来', () async {
    final tmp = Directory.systemTemp.createTempSync('zm5_desktop_settings');
    addTearDown(() {
      try {
        tmp.deleteSync(recursive: true);
      } on Object {
        /* Windows 上偶发占用，忽略 */
      }
    });

    final store = JsonStore('${tmp.path}${Platform.pathSeparator}store.json');
    await store.load();
    final settings = SettingsRepo(store);

    expect(settings.closeToTray, isTrue, reason: '桌面默认：点关闭先收进托盘');
    expect(settings.autoStart, isFalse, reason: '默认不偷偷开机自启');

    settings
      ..closeToTray = false
      ..autoStart = true;
    await settings.save();

    // 同一份文件再读一遍：值是真的落盘了，不是只在内存 overlay 里。
    final reloaded = JsonStore(
      '${tmp.path}${Platform.pathSeparator}store.json',
    );
    await reloaded.load();
    final again = SettingsRepo(reloaded);
    expect(again.closeToTray, isFalse);
    expect(again.autoStart, isTrue);
  });

  test('手机端：所有入口都是 no-op（不碰平台通道、不抛）', () async {
    PlatformCapability.debugIsMobileOverride = true;
    final calls = <MethodCall>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('window_manager'), (
      call,
    ) async {
      calls.add(call);
      return null;
    });
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(const MethodChannel('window_manager'), null),
    );

    var exited = 0;
    await initDesktopLifecycle(
      dataDir: Directory.systemTemp.path,
      onCloseRequested: () async => AppCloseAction.tray,
      onExit: () async => exited++,
      onPauseAll: () {},
    );
    await setAutoStart(true);
    await setCloseToTray(false);
    await hideToTray();
    await showMainWindow();
    await quitDesktop();

    expect(calls, isEmpty, reason: '手机上不该调 window_manager（没有托盘/窗口拦截）');
    expect(exited, 0, reason: 'no-op 不能触发退出收尾');
  });

  test('桌面但测试短路：init / 自启 / 退出都不发平台调用，也不抛', () async {
    PlatformCapability.debugIsMobileOverride = false;
    debugDesktopLifecycleNoop = true;

    final calls = <MethodCall>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('window_manager'), (
      call,
    ) async {
      calls.add(call);
      return null;
    });
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(const MethodChannel('window_manager'), null),
    );

    await initDesktopLifecycle(
      dataDir: Directory.systemTemp.path,
      onCloseRequested: () async => AppCloseAction.exit,
      onExit: () async {},
      onPauseAll: () {},
    );
    await setAutoStart(true);
    await quitDesktop();

    expect(calls, isEmpty, reason: 'debugDesktopLifecycleNoop 为 true = 整体短路');
  });
}
