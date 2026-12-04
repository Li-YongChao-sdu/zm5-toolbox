import 'package:flutter/material.dart';

/// 把系统栏（状态栏 / 手势条）占的地方让出来。
///
/// **为什么需要**：安卓在 targetSdk 较高时强制 edge-to-edge，App 的窗口默认
/// 画到系统状态栏**底下**。我们没让出这块区域，于是顶部那一行（例如全屏日志的
/// 「退出全屏 / 收起」工具条）被状态栏压住，而且**点它的时候事件被系统状态栏
/// 吃掉**，表现为「按钮点不到、内容没反应」。桌面端没有系统栏，所以这个问题
/// 只在安卓暴露，Windows 上从来没出现过。
///
/// 为什么用 `viewPaddingOf` 而不是 `paddingOf`：后者含软键盘 inset，键盘一弹
/// 就会把整个布局顶变形；我们只想让**系统栏**那两条固定区域，软键盘交给
/// `android:windowSoftInputMode="adjustResize"` 处理。
///
/// **桌面端行为一字不变**：insets 全为 0 时直接返回 [child]，连多余的
/// `Padding` 都不包，保证 Windows 布局零影响。
class SystemInset extends StatelessWidget {
  const SystemInset({
    super.key,
    required this.child,
    this.top = true,
    this.bottom = false,
  });

  final Widget child;

  /// 让出顶部（状态栏）高度。
  final bool top;

  /// 让出底部（手势条 / 导航条）高度。
  final bool bottom;

  @override
  Widget build(BuildContext context) {
    final vp = MediaQuery.viewPaddingOf(context);
    final insets = EdgeInsets.only(
      top: top ? vp.top : 0,
      bottom: bottom ? vp.bottom : 0,
    );
    if (insets == EdgeInsets.zero) return child;
    return Padding(padding: insets, child: child);
  }
}
