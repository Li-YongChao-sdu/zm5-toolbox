import 'dart:async';

import 'package:flutter/material.dart';

import '../theme.dart';
import '../tokens.dart';

/// **顶部轻提示**：替代 `ScaffoldMessenger.showSnackBar`。
///
/// 为什么放上面：底部的 SnackBar 会**盖住日志面板**（用户反馈）；挪到顶部后
/// 不遮任何东西，2.2 秒自动消失，可点掉。
///
/// 形态：圆角卡片 + 语义色小圆点/图标 + 13px 文字，从顶部下滑淡入。
void showTopToast(
  BuildContext context,
  String message, {
  bool danger = false,
  Duration duration = const Duration(milliseconds: 2200),
}) {
  final overlay = Overlay.maybeOf(context, rootOverlay: true);
  if (overlay == null || message.isEmpty) return;
  _ToastHost.show(overlay, message, danger: danger, duration: duration);
}

/// 同时只留一条：新的顶掉旧的（避免叠一堆）。
class _ToastHost {
  static OverlayEntry? _entry;

  static void show(
    OverlayState overlay,
    String message, {
    required bool danger,
    required Duration duration,
  }) {
    // 旧提示可能已经被它自己的定时器 / 点击移除了；`remove()` 只能调一次
    // （第二次会撞 `_overlay == null` 的空断言），所以先看 `mounted`。
    final old = _entry;
    _entry = null;
    if (old != null && old.mounted) old.remove();

    late final OverlayEntry entry;
    entry = OverlayEntry(
      builder: (c) => _Toast(
        message: message,
        danger: danger,
        duration: duration,
        onDismiss: () {
          // 新提示顶掉旧提示后，旧提示的定时器仍可能晚一步触发 —— 这里必须幂等。
          if (entry.mounted) entry.remove();
          if (identical(_entry, entry)) _entry = null;
        },
      ),
    );
    _entry = entry;
    overlay.insert(entry);
  }
}

class _Toast extends StatefulWidget {
  const _Toast({
    required this.message,
    required this.danger,
    required this.duration,
    required this.onDismiss,
  });

  final String message;
  final bool danger;
  final Duration duration;
  final VoidCallback onDismiss;

  @override
  State<_Toast> createState() => _ToastState();
}

class _ToastState extends State<_Toast> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 180),
  )..forward();

  /// **定时器由 widget 自己持有**：这样 widget 被移除（切页 / 树销毁）时
  /// `dispose` 会取消它 —— 否则测试里会留一个 pending Timer，真机上也可能
  /// 在页面已走后还去动已移除的 overlay。
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer(widget.duration, () {
      if (mounted) widget.onDismiss();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = widget.danger ? context.zc.danger : context.zc.ok;
    return Positioned(
      top: MediaQuery.paddingOf(context).top + 10,
      left: 0,
      right: 0,
      child: GestureDetector(
        // 点一下即消失（文档承诺「可点掉」）。
        onTap: widget.onDismiss,
        child: FadeTransition(
          opacity: CurvedAnimation(parent: _c, curve: Curves.easeOut),
          child: SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(0, -0.6),
              end: Offset.zero,
            ).animate(CurvedAnimation(parent: _c, curve: Curves.easeOut)),
            child: Center(
              child: Material(
                color: Colors.transparent,
                child: Container(
                  constraints: const BoxConstraints(maxWidth: 520),
                  margin: const EdgeInsets.symmetric(horizontal: Gaps.lg),
                  padding:
                      const EdgeInsets.symmetric(horizontal: Gaps.md, vertical: Gaps.sm),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.surface,
                    borderRadius: BorderRadius.circular(Radii.pill),
                    border: Border.all(color: Theme.of(context).dividerColor),
                    boxShadow: <BoxShadow>[
                      BoxShadow(
                        color: Zm5Ink.shadow,
                        blurRadius: 12,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        widget.danger ? Icons.error_outline : Icons.check_circle_outline,
                        size: 15,
                        color: color,
                      ),
                      const SizedBox(width: Gaps.sm),
                      Flexible(
                        child: Text(
                          widget.message,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: Zm5Text.body),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
