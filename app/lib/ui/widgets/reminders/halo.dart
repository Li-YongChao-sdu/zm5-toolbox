import 'package:flutter/material.dart';

import '../../../services/reminders.dart';
import 'reminder_card.dart';

/// **十绝阵次数已满** —— 卡片（无动作）。
const IconData kHaloIcon = Icons.local_florist_outlined;

Widget buildHaloCard(
  Reminder r, {
  Key? key,
  VoidCallback? onAction,
}) =>
    ReminderCard(
      key: key,
      reminder: r,
      icon: kHaloIcon,
      onAction: onAction,
    );
