import 'package:flutter/material.dart';

import '../../../services/reminders.dart';
import 'reminder_card.dart';

/// **镇妖塔次数已满** —— 卡片（无动作）。
const IconData kDemonTowerIcon = Icons.location_city_outlined;

Widget buildDemonTowerCard(
  Reminder r, {
  Key? key,
  VoidCallback? onAction,
}) =>
    ReminderCard(
      key: key,
      reminder: r,
      icon: kDemonTowerIcon,
      onAction: onAction,
    );
