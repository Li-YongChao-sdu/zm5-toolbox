import 'package:flutter/material.dart';

import '../../../services/reminders.dart';
import 'reminder_card.dart';

/// **世界 boss 次数已满** —— 卡片（无动作）。
const IconData kWorldBossIcon = Icons.public_outlined;

Widget buildWorldBossCard(
  Reminder r, {
  Key? key,
  VoidCallback? onAction,
}) =>
    ReminderCard(
      key: key,
      reminder: r,
      icon: kWorldBossIcon,
      onAction: onAction,
    );
