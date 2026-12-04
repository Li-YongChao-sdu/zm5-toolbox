import 'dart:io' show Platform;

import 'package:flutter/services.dart' show MethodChannel;

/// 原生窗口 chrome 收口（A3：`Platform.isX` 只允许出现在 `platform/`）。
///
/// 目前只有一件事：把应用主题模式告诉 Windows runner，
/// 让**标题栏明暗跟随应用主题**（而不是只跟随系统）。
///
/// 原生侧：`windows/runner/flutter_window.cpp` 的 `MethodChannel("zm5/window")`
/// → `Win32Window::SetTitleBarMode`（`DWMWA_USE_IMMERSIVE_DARK_MODE`，Win10 1809+）。
/// 非 Windows 或原生未注册该 channel → 静默忽略（不阻塞 UI、不报错）。
const MethodChannel _channel = MethodChannel('zm5/window');

/// [mode] ∈ `system` / `light` / `dark`。
Future<void> applyWindowChrome(String mode) async {
  if (!Platform.isWindows) return;
  try {
    await _channel.invokeMethod<void>('setTitleBarMode', mode);
  } on Object {
    // 原生未实现（未来非 runner 宿主）——忽略即可。
  }
}
