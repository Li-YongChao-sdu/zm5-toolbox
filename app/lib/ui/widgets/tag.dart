import 'package:flutter/material.dart';

import '../theme.dart';

/// 小标签（徽章）：**全程序同一种**（文档：`docs/UI-STYLE.md` §列表 / 行 / 空状态）。
///
/// 形态：圆角 4 + 10.5px 字 + 内边距 6×1；底色 = 语义色 / 中性灰的 14%。
///
/// 以前四处各写一份 `Container(padding: …, decoration: BoxDecoration(
/// borderRadius: BorderRadius.circular(4), …), child: Text(fontSize: 10.5))`：
/// * 日常页方案步骤的「配置摘要」（默认 / 灵魂 / 档位…）
/// * 日常页的「已完成」
/// * 批量页的「方案名」
/// * 账号页的「默认 / 当前」
///
/// 与 [StatusBadge]（带同色描边的状态徽章）是一个家族：**尺寸口径相同**，
/// 只差那条描边 —— 状态徽章更醒目、用在「这个对象现在是什么状态」上。
class Zm5Tag extends StatelessWidget {
  const Zm5Tag(this.text, {super.key, this.color, this.bold = false});

  final String text;

  /// 语义色；不传 = 中性灰（`context.zc.muted`）。
  final Color? color;

  /// 加粗（「已完成」这类结果标签用）。
  final bool bold;

  @override
  Widget build(BuildContext context) {
    final c = color ?? context.zc.muted;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      decoration: BoxDecoration(
        color: c.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(Radii.chip),
      ),
      child: Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 10.5,
          color: c,
          fontWeight: bold ? FontWeight.w500 : null,
        ),
      ),
    );
  }
}
