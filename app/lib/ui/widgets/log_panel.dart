import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../bootstrap.dart';
import '../theme.dart';
import 'log_view.dart';
import 'zm5_button.dart';

/// 收起态细条高度。
const double kLogPanelCollapsedHeight = 26;

/// 停靠的日志面板（**不是浮层**，用户 2026-10-30）：
/// * 收起 —— 26 高的一条细条，点击展开；
/// * 展开 —— 顶部有拖拽手柄可调高；
/// * 全屏 —— 日志占满主体（页面暂时隐藏）。
///
/// 三种状态都落盘（`SettingsRepo`，P4：权威源一处）。
///
/// 它由外壳放在**内容列**里（见 `shell.dart`）：页面在上、日志在下，页面自动让位，
/// 谁也不盖谁。以前它是 body 的一行、横跨整个窗口宽度，连左侧那列顶级 tab 的位置
/// 也一起吃掉；现在从**导航栏右边**起算，导航栏与状态栏都不受影响。
class LogPanel extends ConsumerWidget {
  const LogPanel({super.key, required this.full});

  /// 全屏模式（由外壳按 `logPanelProvider.full` 决定）。
  final bool full;

  /// 展开态高度上限：窗口高度扣掉状态栏后，**至少给页面留 280**；
  /// 同时不超过落盘上限。矮窗口下不会把页面挤没。
  static double maxHeightFor(double screenHeight) => math.min(
    LogPanelPrefs.maxHeight,
    math.max(LogPanelPrefs.minHeight, screenHeight - kStatusBarHeight - 280),
  );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rt = ref.watch(runtimeProvider);
    final lp = ref.watch(logPanelProvider);
    final prefs = ref.read(logPanelProvider.notifier);

    if (full) {
      return Column(
        children: [
          _fullBar(context, prefs),
          Expanded(
            child: LogView(logger: rt.log, onCollapse: prefs.toggle),
          ),
        ],
      );
    }

    if (!lp.open) return _collapsedBar(context, prefs);

    final maxH = maxHeightFor(MediaQuery.sizeOf(context).height);
    final height = lp.height
        .clamp(LogPanelPrefs.minHeight, math.max(LogPanelPrefs.minHeight, maxH))
        .toDouble();

    // 停靠形态：平贴、无阴影、无圆角、**也不画分隔线** —— 手柄上下各一条线
    // 看着像一条白杠夹着把手（用户 2026-10-30 让删掉），层次靠底色差就够了。
    return ColoredBox(
      key: const ValueKey<String>('log-panel'),
      color: Theme.of(context).colorScheme.surface,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _dragHandle(context, lp, prefs, maxHeight: maxH),
          SizedBox(
            height: height,
            child: LogView(
              logger: rt.log,
              // 停靠形态不画顶线（见上面注释）。
              topDivider: false,
              onFullscreen: () => prefs.setFull(true),
              onCollapse: prefs.toggle,
            ),
          ),
        ],
      ),
    );
  }

  /// 收起态：一条细条（只占内容区宽，左边「日志」、右边快捷键提示）。
  Widget _collapsedBar(BuildContext context, LogPanelPrefs prefs) {
    return Material(
      key: const ValueKey<String>('log-panel-collapsed'),
      color: Theme.of(context).colorScheme.surface,
      child: InkWell(
        onTap: prefs.toggle,
        child: Container(
          height: kLogPanelCollapsedHeight,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            border: Border(
              top: BorderSide(color: Theme.of(context).dividerColor),
            ),
          ),
          child: Row(
            children: [
              Icon(Icons.terminal, size: 15, color: context.zc.muted),
              const SizedBox(width: Gaps.sm),
              Text(
                '日志',
                style: TextStyle(
                  fontSize: Zm5Text.caption,
                  color: context.zc.muted,
                ),
              ),
              const Spacer(),
              Text(
                'Ctrl+` 展开',
                style: TextStyle(
                  fontSize: Zm5Text.micro,
                  color: context.zc.muted,
                ),
              ),
              const SizedBox(width: 6),
              Icon(Icons.keyboard_arrow_up, size: 18, color: context.zc.muted),
            ],
          ),
        ),
      ),
    );
  }

  Widget _dragHandle(
    BuildContext context,
    LogPanelState lp,
    LogPanelPrefs prefs, {
    required double maxHeight,
  }) {
    return MouseRegion(
      cursor: SystemMouseCursors.resizeUpDown,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onVerticalDragUpdate: (d) {
          final next = (lp.height - d.delta.dy)
              .clamp(LogPanelPrefs.minHeight, maxHeight)
              .toDouble();
          prefs.setHeight(next);
        },
        child: SizedBox(
          height: 10,
          child: Center(
            child: Container(
              width: 32,
              height: 2,
              decoration: BoxDecoration(
                color: Theme.of(context).dividerColor,
                borderRadius: BorderRadius.circular(1),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _fullBar(BuildContext context, LogPanelPrefs prefs) {
    return Material(
      color: Theme.of(context).appBarTheme.backgroundColor ??
          Theme.of(context).colorScheme.surface,
      child: SizedBox(
        height: 36,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(
            children: [
              Icon(Icons.terminal, size: 16, color: context.zc.muted),
              const SizedBox(width: Gaps.sm),
              const Text('日志（全屏）',
                  style: TextStyle(fontSize: Zm5Text.body, fontWeight: FontWeight.w500)),
              const Spacer(),
              Zm5Button(
                label: '退出全屏',
                icon: Icons.close_fullscreen,
                kind: Zm5ButtonKind.ghost,
                onPressed: () => prefs.setFull(false),
              ),
              const SizedBox(width: Gaps.xs),
              Zm5Button(
                label: '收起',
                icon: Icons.keyboard_arrow_down,
                kind: Zm5ButtonKind.ghost,
                onPressed: prefs.toggle,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
