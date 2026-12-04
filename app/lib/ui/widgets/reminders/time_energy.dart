import 'package:flutter/material.dart';

import '../../../services/reminders.dart';
import 'reminder_card.dart';

/// **时光能量即将溢出** —— 卡片：图标 + 文案 +「去背包兑换」按钮。
const IconData kTimeEnergyIcon = Icons.bolt;

Widget buildTimeEnergyCard(
  Reminder r, {
  Key? key,
  VoidCallback? onAction,
}) =>
    ReminderCard(
      key: key,
      reminder: r,
      icon: kTimeEnergyIcon,
      onAction: onAction,
      actionLabel: '去背包兑换',
    );
