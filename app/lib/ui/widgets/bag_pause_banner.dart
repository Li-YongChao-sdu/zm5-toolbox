import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../bootstrap.dart';
import '../../services/bag_pause.dart';
import '../nav.dart' show kBagPageIndex, navIndexProvider;
import '../theme.dart';
import '../tokens.dart';
import 'zm5_button.dart';

/// **「背包已满」常驻横幅**（不是模态对话框）。
///
/// 为什么不能是 `showDialog`：模态会盖住整个界面，用户**点不到背包页**去卖东西，
/// 直接死锁。这条横幅只占顶部一行，不遮挡导航，用户可以照常切到「背包」页清理，
/// 清完回来点「继续」，任务从停下的那一轮接着跑。
///
/// 状态来自 `RunService.bagPause`（`Stream<BagPauseState?>`）：
/// 挂起时推一条，用户表态或超时后推 null（横幅自动消失）。
///
/// 没有挂起时不占任何高度（返回零尺寸盒子）。
class BagPauseBanner extends ConsumerWidget {
  const BagPauseBanner({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final center = ref.watch(runServiceProvider).bagPause;
    return StreamBuilder<BagPauseState?>(
      // 初次构建时控制器里可能已经有状态了（页面切走再切回来）→ 先垫上。
      initialData: center.current,
      stream: center.stream,
      builder: (context, snap) {
        final s = snap.data;
        return AnimatedSize(
          duration: const Duration(milliseconds: 150),
          curve: Curves.easeOut,
          alignment: Alignment.topCenter,
          child: s == null
              ? const SizedBox.shrink()
              : _Banner(
                  state: s,
                  center: center,
                  // 「去背包」= 直接切到背包页（那里能卖材料）。横幅本来就为这件事存在，
                  // 让用户自己找导航反而多一步。
                  onOpenBag: () =>
                      ref.read(navIndexProvider.notifier).state = kBagPageIndex,
                ),
        );
      },
    );
  }
}

class _Banner extends StatelessWidget {
  const _Banner({
    required this.state,
    required this.center,
    required this.onOpenBag,
  });

  final BagPauseState state;
  final BagPauseCenter center;

  /// 切到背包页（用户在那边卖材料 / 兑换）。
  final VoidCallback onOpenBag;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final zc = context.zc;
    return LayoutBuilder(
      builder: (context, c) {
        // 窄窗口（手机 / 分栏）按钮换到第二行，别把标题挤成一条竖线。
        final stacked = c.maxWidth < 560;
        final info = Row(
          children: <Widget>[
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: zc.warn.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(Radii.card),
              ),
              child: Icon(
                Icons.backpack_outlined,
                size: 20,
                color: zc.warn,
              ),
            ),
            const SizedBox(width: Gaps.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(
                    state.title,
                    style: TextStyle(
                      fontSize: Zm5Text.body,
                      fontWeight: FontWeight.w500,
                      color: zc.warn,
                    ),
                  ),
                  const SizedBox(height: 1),
                  Text(
                    state.detail,
                    style: TextStyle(
                      fontSize: Zm5Text.caption,
                      color: zc.muted,
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
        final actions = Wrap(
          spacing: Gaps.sm,
          runSpacing: Gaps.xs,
          alignment: WrapAlignment.end,
          children: <Widget>[
            Zm5Button(
              label: '去背包清理',
              kind: Zm5ButtonKind.secondary,
              onPressed: onOpenBag,
            ),
            Zm5Button(
              label: '放弃本次',
              kind: Zm5ButtonKind.ghost,
              onPressed: center.giveUp,
            ),
            Zm5Button(
              label: '继续',
              kind: Zm5ButtonKind.primary,
              onPressed: center.resume,
            ),
          ],
        );
        return Padding(
          padding: const EdgeInsets.fromLTRB(12, Gaps.sm, 12, Gaps.sm),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: Container(
                decoration: BoxDecoration(
                  color: scheme.surface,
                  borderRadius: BorderRadius.circular(Radii.card),
                  border: Border.all(
                    color: zc.warn.withValues(alpha: 0.38),
                  ),
                  boxShadow: <BoxShadow>[
                    BoxShadow(
                      color: Zm5Ink.shadow,
                      blurRadius: 12,
                      offset: const Offset(0, 3),
                    ),
                  ],
                ),
                padding: const EdgeInsets.fromLTRB(Gaps.md, 10, 10, 10),
                child: stacked
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          info,
                          const SizedBox(height: Gaps.sm),
                          actions,
                        ],
                      )
                    : Row(
                        children: <Widget>[
                          Expanded(child: info),
                          const SizedBox(width: Gaps.md),
                          actions,
                        ],
                      ),
              ),
            ),
          ),
        );
      },
    );
  }
}
