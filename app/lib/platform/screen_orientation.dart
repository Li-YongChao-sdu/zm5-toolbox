import 'dart:io' show Platform;

import 'package:flutter/services.dart' show DeviceOrientation, SystemChrome;

/// 屏幕方向收口（A3：`Platform.isX` 只允许出现在 `platform/`）。
///
/// 只有手机有「可旋转的屏幕」：桌面窗口由用户自己拉，锁方向没有意义，
/// 所以桌面直接跳过（设置页也用 [supportsScreenOrientationLock] 决定是否显示该项）。
///
/// 原生侧不需要额外配置：`AndroidManifest.xml` 的 `configChanges` 已含
/// `orientation|screenSize`，**不要**再写 `screenOrientation` —— 那是静态锁，
/// 会把这里的开关顶掉（用户 2026-10-22 报的「手机上要能固定横屏」）。
bool get supportsScreenOrientationLock => Platform.isAndroid || Platform.isIOS;

/// 固定横屏（[landscape] = true）或交回系统自动旋转（false）。
///
/// 恢复自动旋转用 `DeviceOrientation.values`（四向全放开）：传空列表在部分
/// 平台仍会停在当前方向，等于「锁死」，用户会以为开关坏了。
Future<void> applyScreenOrientation({required bool landscape}) async {
  if (!supportsScreenOrientationLock) return;
  await SystemChrome.setPreferredOrientations(
    landscape
        ? const <DeviceOrientation>[
            DeviceOrientation.landscapeLeft,
            DeviceOrientation.landscapeRight,
          ]
        : DeviceOrientation.values,
  );
}
