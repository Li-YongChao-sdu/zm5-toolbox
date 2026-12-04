import 'package:flutter/material.dart';

import '../../../services/reminders.dart';
import 'reminder_card.dart';

/// **蛮荒次数已满** —— 卡片（无动作）。
const IconData kDungeonTreasureIcon = Icons.inventory_2_outlined;

Widget buildDungeonTreasureCard(
  Reminder r, {
  Key? key,
  VoidCallback? onAction,
}) =>
    ReminderCard(
      key: key,
      reminder: r,
      icon: kDungeonTreasureIcon,
      onAction: onAction,
    );
