import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show visibleForTesting;

/// 平台能力查询 —— **全项目唯一的 `Platform.isX` 出口**（架构测试 A3）。
///
/// 其它任何地方要问「这个功能在这台机器上能不能用」，一律走这里。
class PlatformCapability {
  PlatformCapability._();

  /// 浏览器内核登录（Windows = WebView2）。
  static bool get canBrowserLogin => Platform.isWindows;

  /// 手机端（安卓 / iOS）—— 设置页据此决定是否显示「启用横屏」这类只对手机有意义的项。
  ///
  /// 先看 [debugIsMobileOverride]：widget 测试跑在 Windows 上，没有它就没法验
  /// 「手机上才出现」的分支（真机 / 桌面上它恒为 null，不影响运行）。
  static bool get isMobile =>
      debugIsMobileOverride ?? (Platform.isAndroid || Platform.isIOS);

  /// 桌面端（Windows / macOS / Linux）= 手机的反面。
  ///
  /// 托盘 / 开机自启 / 关窗拦截这类能力只在桌面存在，设置页按这个开关决定
  /// 要不要渲染对应开关（**不要渲染点了没反应的开关**）。
  static bool get isDesktop => !isMobile;

  /// 安卓 —— **前台服务保活**只在这里有（iOS 没有等价能力，只能靠回前台重连）。
  ///
  /// 与 [isMobile] 一样先看 [debugIsMobileOverride]：widget 测试里用它模拟「这是手机」。
  static bool get isAndroid => debugIsMobileOverride ?? Platform.isAndroid;

  /// 测试用：模拟「这是不是手机」。`null`（默认）= 按真实平台判。
  @visibleForTesting
  static bool? debugIsMobileOverride;

  /// 启动时定位到哪一页（0 起）。开发用：`ZM5_START_PAGE=1` 直接开第 2 页。
  static int startPageIndex() =>
      int.tryParse(Platform.environment['ZM5_START_PAGE'] ?? '') ?? 0;
}
