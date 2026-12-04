/// Material 3 窗口尺寸分档（window size classes）。
///
/// 官方规范：<https://m3.material.io/foundations/layout/applying-layout/window-size-classes>
///
/// **为什么按宽度分档、绝不按方向（竖屏/横屏）分档** —— Flutter 官方明确劝阻：
/// > Do not use `MediaQuery.orientationOf` or `OrientationBuilder` near the top
/// > of the widget tree to switch layouts. Device orientation does not
/// > accurately reflect the available app window space.
///
/// 实际空间才是唯一可信的依据。按宽度分档还有个好处：**横竖屏自动各得其所**。
/// 本项目实测的手机竖屏 411dp 落 compact（单栏 + 底部导航），转横屏 914dp 落
/// expanded（桌面双栏 + 左侧导航），旋转一下就自动切换，无需写任何方向判断。
///
/// 断点值取官方标准，不是自定的：600 / 840 / 1200。
library;

import 'dart:math' as math;

/// Material 3 的四档窗口尺寸。
enum WindowSizeClass {
  /// < 600
  compact,

  /// 600 ~ 840
  medium,

  /// 840 ~ 1200
  expanded,

  /// >= 1200
  large,
}

/// Material 3 断点（dp）。
const double kCompactMaxWidth = 600;
const double kMediumMaxWidth = 840;
const double kExpandedMaxWidth = 1200;

/// **「启用横屏」打开时的判档宽度下限**（用户 2026-10-23 报的 bug）。
///
/// 小屏手机横屏的物理宽度常见 640~780dp，落不到 medium（840）断点 ——
/// 但用户打开「启用横屏」要的是**横屏布局**（左侧导航 + 双栏），不是只想
/// 转个方向。所以强制横屏时把判档宽度抬到 medium 断点：rail 与两栏的
/// 分界都在这条线上，转一下布局立刻各得其所。
///
/// **为什么这是覆盖官方「别按方向分档」劝阻的合理例外**：这里判的不是
/// 「方向」，而是**用户的显式意图**（设置开关）—— 物理宽度仍然说了算
/// （没开开关时本函数原样返回）。桌面端开关不显示、恒为 false，不受影响。
double effectiveLayoutWidthOf(double width, {bool forcedLandscape = false}) =>
    forcedLandscape ? math.max(width, kMediumMaxWidth) : width;

/// 宽度 → 尺寸档。
WindowSizeClass windowSizeClassOf(double width, {bool forcedLandscape = false}) {
  final w = effectiveLayoutWidthOf(width, forcedLandscape: forcedLandscape);
  if (w < kCompactMaxWidth) return WindowSizeClass.compact;
  if (w < kMediumMaxWidth) return WindowSizeClass.medium;
  if (w < kExpandedMaxWidth) return WindowSizeClass.expanded;
  return WindowSizeClass.large;
}

/// 导航放左侧还是底部。Material 3：compact/medium 用底部导航栏，
/// expanded/large 用左侧导航栏。
bool useNavRail(double width, {bool forcedLandscape = false}) =>
    windowSizeClassOf(width, forcedLandscape: forcedLandscape) ==
        WindowSizeClass.expanded ||
    windowSizeClassOf(width, forcedLandscape: forcedLandscape) ==
        WindowSizeClass.large;

/// 「列表 + 详情」是否并排两栏。Material 3 list-detail 规范：默认在 expanded
/// 断点处分界 —— 之下单栏（点进详情用导航推入，系统返回键退回列表），
/// 之上两栏并排。
bool useTwoPane(double width, {bool forcedLandscape = false}) =>
    effectiveLayoutWidthOf(width, forcedLandscape: forcedLandscape) >=
    kMediumMaxWidth;