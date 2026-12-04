import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../bootstrap.dart';
import '../../theme.dart';
import 'reminder_registry.dart';

/// 当前提醒的**签名**（`id` 按展示顺序拼接）：`null` = 没有提醒
/// （含未登录 / 未进档 → `remindersProvider` 返回 null）。
///
/// 只读现有提醒汇总（**不新增任何服务端读取**，P0；**不自建 Timer**，P4）。
final reminderSignatureProvider = Provider<String?>((ref) {
  final list = ref.watch(remindersProvider);
  if (list == null || list.isEmpty) return null;
  return list.map((r) => r.id).join(',');
});

/// 「提醒」导航项要不要亮小红点：**有提醒 且 与「本次会话已看过的签名」不同**。
///
/// 取舍（用户未明说，这里取更合理的一种）：**数据变化 → 重新亮**。
/// 例如用户看过 [时光能量] 后，又攒满了 [镇妖塔] → 签名变了 → 红点再次亮起，
/// 否则新出现的提醒会永远得不到提示。用户再次进提醒页后才会再次清掉。
///
/// 状态是**纯内存态**（见 [reminderSeenProvider]）：重启 / 退出登录后清除，
/// 有提醒会重新亮。
final reminderDotProvider = Provider<bool>((ref) {
  final sig = ref.watch(reminderSignatureProvider);
  if (sig == null) return false;
  return sig != ref.watch(reminderSeenProvider);
});

/// 导航项上的红点：有未读提醒时在图标右上角叠一个**静态小红点**。
///
/// 用户要求：**不做闪烁 / 脉冲** —— 红点亮着就表示「有提醒还没看」，仅此而已。
class ReminderNavDot extends ConsumerWidget {
  const ReminderNavDot({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(reminderDotProvider)) return child;
    return Badge(
      smallSize: 8,
      backgroundColor: context.zc.danger,
      child: child,
    );
  }
}
