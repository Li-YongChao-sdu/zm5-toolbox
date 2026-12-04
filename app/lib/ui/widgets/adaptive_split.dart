import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../bootstrap.dart';
import '../tokens.dart';
import '../window_size.dart';
import 'zm5_icon_button.dart';

/// Material 3 **list-detail** 布局（本项目用于「账号页」「批量页」）。
///
/// 规范：<https://m3.material.io/foundations/layout/applying-layout/window-size-classes>
/// - **expanded 及以上**（`>= 840`）：列表与详情**两栏并排**。
/// - **compact / medium**（`< 840`）：**一次只显示一个**。列表点进详情后，
///   系统返回键（以及顶栏的返回按钮）退回列表 —— 这是手机的标准做法，
///   也避免了 411dp 下两栏并排各自被挤爆。
///
/// 为什么按宽度分档而不是竖屏/横屏：Flutter 官方明确劝阻用
/// `OrientationBuilder` / `orientationOf` 组织布局（设备方向并不等于可用空间）。
/// 按宽度分档还有个附带好处：**旋转手机自动切换**，横屏落 expanded 直接就是
/// 桌面双栏，不需要写任何方向判断。
///
/// **受控组件**：窄屏当前显示哪个由 [showDetail] 决定，返回动作由 [onBack]
/// 上抛。页面自己持有「是否进了详情」的状态（本项目各页面本来就有选中态，
/// 复用即可），不引入额外的 InheritedWidget。
class AdaptiveSplit extends ConsumerWidget {
  const AdaptiveSplit({
    super.key,
    required this.list,
    required this.detail,
    required this.showDetail,
    required this.onBack,
    required this.detailTitle,
    this.twoPaneListWidth = 320,
  });

  /// 左栏：列表（宽屏时在左侧，窄屏时独占全屏）。
  final Widget list;

  /// 右栏：详情（宽屏时在右侧，窄屏时独占全屏）。
  final Widget detail;

  /// 窄屏下是否显示详情。**宽屏时忽略此参数**（永远两栏都在）。
  final bool showDetail;

  /// 窄屏顶栏返回按钮被点击时回调。
  final VoidCallback onBack;

  /// 窄屏详情顶栏的标题（一般是当前选中项的名字）。
  final String detailTitle;

  /// 宽屏两栏时列表栏的固定宽度。默认 320 —— 桌面端原本就是这个值，保持不变。
  final double twoPaneListWidth;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // 用 LayoutBuilder 而不是 MediaQuery.sizeOf：这里要判断的是
    // 「分配给这一块的宽度」，不是整个窗口宽度（官方对二者的区分）。
    // 「启用横屏」打开 → 判档宽度抬到 medium 断点（横屏布局意图，见 window_size）。
    final forcedLandscape = ref.watch(landscapeProvider);
    return LayoutBuilder(
      builder: (context, c) {
        if (useTwoPane(c.maxWidth, forcedLandscape: forcedLandscape)) {
          return _twoPane();
        }
        return showDetail ? _compactDetail() : list;
      },
    );
  }

  Widget _twoPane() => Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 列表栏在宽屏保持**固定宽度**（桌面端原本就是这个值，不能变），
          // 剩下的全给详情栏。
          SizedBox(width: twoPaneListWidth, child: list),
          const VerticalDivider(width: 1, thickness: 1),
          Expanded(child: detail),
        ],
      );

  Widget _compactDetail() => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _CompactTopBar(title: detailTitle, onBack: onBack),
          Expanded(child: detail),
        ],
      );
}

/// 窄屏详情页顶栏：返回 + 标题。
class _CompactTopBar extends StatelessWidget {
  const _CompactTopBar({required this.title, required this.onBack});

  final String title;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Theme.of(context).colorScheme.surface,
      child: SizedBox(
        height: 44,
        child: Row(
          children: [
            zm5IconButton(
              icon: Icons.arrow_back,
              tooltip: '返回列表',
              onPressed: onBack,
            ),
            const SizedBox(width: 2),
            Expanded(
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                  color: Theme.of(context).colorScheme.onSurface,
                ),
              ),
            ),
            const SizedBox(width: Gaps.sm),
          ],
        ),
      ),
    );
  }
}