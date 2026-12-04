import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/platform/screen_orientation.dart';

/// 手机「启用横屏」的平台层：桌面（本仓库的 `flutter test` 跑在 Windows 上）
/// **不支持锁方向**，设置页靠这个判断是否渲染那一项。
void main() {
  test('桌面不支持锁方向', () {
    expect(supportsScreenOrientationLock, isFalse,
        reason: 'Windows 没有可旋转的物理屏幕');
  });

  test('桌面上调用 applyScreenOrientation 正常返回、不抛', () async {
    // 桌面直接 return：不该走 `SystemChrome`（真机上那是原生通道调用）。
    await expectLater(applyScreenOrientation(landscape: true), completes);
    await expectLater(applyScreenOrientation(landscape: false), completes);
  });
}
