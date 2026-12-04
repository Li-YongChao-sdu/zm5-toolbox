import 'package:flutter/material.dart';

import '../../theme.dart';
import '../../tokens.dart';

/// 「一键」页底部条：**只做状态展示** —— 触发说明 + 本次执行进度。
///
/// 原来这里还有「停止 / 一键日常」两个大按钮（2026-10-30 用户点定删掉）：
/// 执行与停止挪到**左栏每一份方案的行上**（那一行 ▶ 变 ⏹），底部条只留
/// 「这份方案什么时候会跑、现在跑到哪」，不再承担任何操作。
class BatchFooter extends StatelessWidget {
  const BatchFooter({
    super.key,
    required this.running,
    required this.progress,
    this.stopping = false,
    this.triggerLabel = '直接执行',
    this.onTriggerTap,
  });

  /// 有执行在进行（全局真源 `RunControl.running`，含其它页面 / 后台）。
  final bool running;

  /// 已点过「停止」（本次执行在收尾）。
  final bool stopping;

  /// 运行进度文案（空 = 只有转圈）。
  final String progress;

  /// 当前一键方案的触发摘要（`直接执行` / `每天 08:00`）。
  final String triggerLabel;

  /// 点摘要打开「触发设置…」；null = 不可点（保持纯展示）。
  final VoidCallback? onTriggerTap;

  /// 可点的触发摘要；点击 = 打开触发设置对话框（不在底部条里编辑）。
  Widget _triggerSummary(BuildContext context) {
    final text = Text(
      '触发：$triggerLabel',
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(fontSize: Zm5Text.caption, color: context.zc.muted),
    );
    if (onTriggerTap == null) return text;
    return Tooltip(
      message: '触发设置…（直接执行 / 定时执行）',
      child: InkWell(
        key: const ValueKey<String>('batch-trigger'),
        onTap: onTriggerTap,
        borderRadius: BorderRadius.circular(Radii.field),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: Gaps.xs),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              text,
              const SizedBox(width: Gaps.xs),
              Icon(Zm5Icons.settings, size: 13, color: context.zc.muted),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: LayoutBuilder(
          builder: (ctx, c) {
            final w = c.maxWidth < 300 ? 300.0 : c.maxWidth;
            return SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: SizedBox(
                width: w,
                child: Row(
                  children: [
                    _triggerSummary(context),
                    // 执行 / 停止都在左栏行上：这里只报进度。
                    if (running) ...[
                      const Spacer(),
                      const SizedBox(
                        width: 13,
                        height: 13,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                      const SizedBox(width: Gaps.sm),
                      Text(
                        stopping ? '正在停止…' : (progress.isEmpty ? '运行中…' : progress),
                        style: TextStyle(
                          fontSize: Zm5Text.caption,
                          color: stopping
                              ? context.zc.muted
                              : context.zc.info,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
