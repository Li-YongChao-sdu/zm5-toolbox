import 'package:flutter/material.dart';

import '../../theme.dart';
import '../../tokens.dart';

// ---------------------------------------------------------------------------
// 跟随点击位置的小弹层（道具操作菜单用；替代从底部滑出的大面板）
// ---------------------------------------------------------------------------

/// 小弹层的固定宽度（用户口径：240~280 之间取一个）。
const double kAnchoredPopupWidth = 260;

/// 在点击位置附近弹出的小浮层菜单（showMenu 风格，**不**从底部滑出）。
///
/// - 位置：优先在点击点**下方**弹出，下方放不下就翻到**上方**；左右贴边夹紧，
///   保证不顶出屏幕。[globalPosition] 是指针按下的全局坐标（`Listener` 取）。
/// - 尺寸：宽固定 [width]（默认 [kAnchoredPopupWidth]）；上下翻转靠调用方估的
///   [estimatedHeight]（标题 + 各菜单项高度之和）。
/// - 关闭：点浮层外部即关（透明 barrier，等同原生右键菜单）；选中项由调用方
///   `Navigator.pop(c, value)` 返回。
///
/// 为什么不用 `OverlayEntry`：UI-2 规定轻提示之外不许自建浮层 —— 这里走的是
/// `showGeneralDialog` 的 barrier，与 `confirm()` / `showParamDialog()` 同一条路。
Future<T?> showAnchoredPopup<T>(
  BuildContext context, {
  required Offset globalPosition,
  required double estimatedHeight,
  required WidgetBuilder builder,
  double width = kAnchoredPopupWidth,
}) {
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: true,
    barrierLabel: '菜单',
    barrierColor: Colors.transparent,
    transitionDuration: const Duration(milliseconds: 120),
    pageBuilder: (c, _, _) => _AnchoredPopupPanel(
      tap: globalPosition,
      estimatedHeight: estimatedHeight,
      width: width,
      child: Builder(builder: builder),
    ),
    transitionBuilder: (c, anim, _, child) => FadeTransition(
      opacity: CurvedAnimation(parent: anim, curve: Curves.easeOut),
      child: child,
    ),
  );
}

/// 跟随点击位置的面板：Stack 里一个 Positioned 的小卡片。
///
/// 空区域不吸收指针（没有背景 / GestureDetector）→ 点外面落到 barrier 上关闭。
class _AnchoredPopupPanel extends StatelessWidget {
  const _AnchoredPopupPanel({
    required this.tap,
    required this.estimatedHeight,
    required this.width,
    required this.child,
  });

  final Offset tap;
  final double estimatedHeight;
  final double width;
  final Widget child;

  static const double _margin = 8;
  static const double _gap = 6;

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);

    // 横向：菜单左边对齐指针，右边贴边时往左收。
    var left = tap.dx;
    if (left + width > size.width - _margin) {
      left = size.width - _margin - width;
    }
    if (left < _margin) left = _margin;

    // 纵向：默认在指针下方；下方放不下就翻到上方；仍超界就贴顶。
    var top = tap.dy + _gap;
    if (top + estimatedHeight > size.height - _margin) {
      top = tap.dy - estimatedHeight - _gap;
    }
    if (top < _margin) top = _margin;

    return Stack(
      children: [
        Positioned(
          left: left,
          top: top,
          child: Material(
            color: Theme.of(context).colorScheme.surface,
            surfaceTintColor: Colors.transparent,
            elevation: 8,
            borderRadius: BorderRadius.circular(Radii.dialog),
            clipBehavior: Clip.antiAlias,
            shadowColor: Zm5Ink.shadow,
            child: SizedBox(width: width, child: child),
          ),
        ),
      ],
    );
  }
}
