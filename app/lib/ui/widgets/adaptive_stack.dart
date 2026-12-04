import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../bootstrap.dart';
import '../window_size.dart';

/// Material 3 **supporting pane**（支撑面板）布局 —— 本项目用于「日常页」。
///
/// 与 [AdaptiveSplit] 的区别正好是官方的两种规范：
/// - list-detail：窄屏下详情**推入导航**，一次只显示一个。
/// - supporting pane：支撑面板是**和工作区并列、都要看**的，窄屏下官方要求
///   **重排到内容下方**，不是丢弃、也不是覆盖。
///
/// 日常页左栏是「当前方案的步骤清单」、右栏是「任务分类与列表」，两者需要
/// 同时可见（一边勾步骤一边看任务），所以走堆叠而不是主从。
///
/// **比例保持不变**：宽屏是横排 2:3，窄屏是竖排 2:3，只是换了轴。
class AdaptiveStack extends ConsumerWidget {
  const AdaptiveStack({
    super.key,
    required this.list,
    required this.detail,
    this.listFlex = 2,
    this.detailFlex = 3,
  });

  /// 上/左：清单（窄屏时在上）。
  final Widget list;

  /// 下/右：任务区（窄屏时在下）。
  final Widget detail;

  final int listFlex;
  final int detailFlex;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // 「启用横屏」打开 → 判档宽度抬到 medium 断点（横屏布局意图，见 window_size）。
    final forcedLandscape = ref.watch(landscapeProvider);
    return LayoutBuilder(
      builder: (context, c) {
        if (useTwoPane(c.maxWidth, forcedLandscape: forcedLandscape)) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(flex: listFlex, child: list),
              const VerticalDivider(width: 1, thickness: 1),
              Expanded(flex: detailFlex, child: detail),
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(flex: listFlex, child: list),
            const Divider(height: 1),
            Expanded(flex: detailFlex, child: detail),
          ],
        );
      },
    );
  }
}