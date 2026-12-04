import 'package:flutter/material.dart';

import '../../../services/reminders.dart';
import 'reminder_card.dart';

/// **养成周「留次数」** —— 卡片（无动作）。
const IconData kGrowthWeekIcon = Icons.calendar_month_outlined;

Widget buildGrowthWeekCard(
  Reminder r, {
  Key? key,
  VoidCallback? onAction,
}) =>
    ReminderCard(
      key: key,
      reminder: r,
      icon: kGrowthWeekIcon,
      onAction: onAction,
    );
