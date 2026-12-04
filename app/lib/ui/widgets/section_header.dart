import 'package:flutter/material.dart';

import '../theme.dart';

/// 区块**小标题**（分组用）：小号灰字 + 字重，全程序同一种
/// （文档：`docs/UI-STYLE.md` §区块标题 / 分组）。
///
/// 以前四处各写一套（11 / 11.5 / 12px、有的带细线有的不带），现在只有这一处：
/// * 日常页「分类」小标题 —— `daily_page.dart`
/// * 关卡表「大地图」小标题 —— `dungeon_editor.dart`
/// * 设置页「关于 / 高级…」分段标题 —— `settings_page.dart`
/// * 参数弹窗里的「高级」分组（[rule] = true，右侧补一条细线）—— `dialogs.dart`
class SectionHeader extends StatelessWidget {
  const SectionHeader(this.text, {super.key, this.trailing, this.rule = false});

  final String text;

  /// 标题右侧的补充信息（如关区「已通 3/10」）。
  final Widget? trailing;

  /// 右侧再补一条填满剩余宽度的细线（对话框里的分组用）。
  final bool rule;

  @override
  Widget build(BuildContext context) => Row(
        children: [
          Text(
            text,
            style: TextStyle(
              fontSize: Zm5Text.caption,
              fontWeight: FontWeight.w500,
              color: context.zc.muted,
            ),
          ),
          if (trailing != null) ...[
            const SizedBox(width: Gaps.sm),
            trailing!,
          ],
          if (rule) ...[
            const SizedBox(width: Gaps.sm),
            Expanded(
              child: Divider(color: Theme.of(context).dividerColor, height: 1),
            ),
          ],
        ],
      );
}

/// **可折叠区标题**（「高级」这类）：整行都是点击区，右侧常驻「展开 / 收起」。
///
/// 用户 2026-10-14：原来是一行 12px 小字，手机上几乎点不准 —— 现在整条加高
/// 成一条带子，刷图编辑器与设置页共用同一条（高度 / 字号 / 内边距一致）。
///
/// 调用方自己管展开状态与 `key`（测试靠 key 点它，如 `advanced-toggle`）。
class CollapsibleHeader extends StatelessWidget {
  const CollapsibleHeader({
    super.key,
    required this.title,
    required this.expanded,
    required this.onToggle,
    this.height = Rows.collapseHeader,
  });

  final String title;
  final bool expanded;
  final VoidCallback onToggle;
  final double height;

  @override
  Widget build(BuildContext context) => Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onToggle,
          child: SizedBox(
            height: height,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: Gaps.md),
              child: Row(
                children: [
                  Icon(
                    expanded ? Icons.expand_more : Icons.chevron_right,
                    size: 18,
                    color: context.zc.muted,
                  ),
                  const SizedBox(width: Gaps.xs),
                  Text(
                    title,
                    style: TextStyle(fontSize: Zm5Text.bodySm, color: context.zc.muted),
                  ),
                  const Spacer(),
                  Text(
                    expanded ? '收起' : '展开',
                    style: TextStyle(fontSize: Zm5Text.captionSm, color: context.zc.muted),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
}
