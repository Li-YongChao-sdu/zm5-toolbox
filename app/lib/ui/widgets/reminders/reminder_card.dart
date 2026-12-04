import 'package:flutter/material.dart';

import '../../../services/reminders.dart';
import '../../theme.dart';
import '../zm5_button.dart';

/// 一张提醒卡：**图标 + 一句话标题 + 一句话说明 +（可选）一个动作按钮**。
///
/// 所有提醒共用这一份形态（UI-STYLE §0.2：相似功能同形态、同位置）；
/// 各提醒只在自己的文件里给图标、接动作。
class ReminderCard extends StatelessWidget {
  const ReminderCard({
    super.key,
    required this.reminder,
    required this.icon,
    this.onAction,
    this.actionLabel = '',
  });

  final Reminder reminder;

  /// 卡左侧的图标。
  final IconData icon;

  /// 有动作时才给（null = 不显示按钮）。
  final VoidCallback? onAction;

  /// 动作按钮的文案（动作是业务语义，文案由该提醒自己定）。
  final String actionLabel;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(Gaps.md, Gaps.sm + 2, Gaps.md, Gaps.sm + 2),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 20, color: context.zc.warn),
            const SizedBox(width: Gaps.sm + 2),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    reminder.title,
                    style: const TextStyle(
                        fontSize: Zm5Text.body, fontWeight: FontWeight.w500),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    reminder.message,
                    style: TextStyle(fontSize: Zm5Text.bodySm, color: context.zc.muted),
                  ),
                ],
              ),
            ),
            if (onAction != null && actionLabel.isNotEmpty) ...[
              const SizedBox(width: Gaps.sm),
              Zm5Button(
                label: actionLabel,
                kind: Zm5ButtonKind.tonal,
                onPressed: onAction,
              ),
            ],
          ],
        ),
      ),
    );
  }
}
