import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../bootstrap.dart';
import '../../services/reminders.dart';
import '../nav.dart';
import '../theme.dart';
import '../widgets/empty_state.dart';
import '../widgets/reminders/reminder_dot.dart';
import '../widgets/reminders/reminder_registry.dart';

/// 提醒页（第 2 个 tab）：把存档里**已经攒满、该去用掉或兑换**的几件事列成卡片，
/// 让用户一眼判断「今天还跑不跑」。
///
/// 数据只来自**当前会话的存档镜像**（§0.3，见 [remindersProvider]），
/// **不新增任何服务端读取**（P0）；刷新走账号列表那一条单点订阅（P4）。
///
/// **进这一页即视为「已看」**：清掉导航上的小红点（见 [reminderDotProvider]），
/// 本次会话不再亮；状态是纯内存态，重启 / 重新登录后会重新亮。
class RemindersPage extends ConsumerStatefulWidget {
  const RemindersPage({super.key});

  @override
  ConsumerState<RemindersPage> createState() => _RemindersPageState();
}

class _RemindersPageState extends ConsumerState<RemindersPage> {
  @override
  Widget build(BuildContext context) {
    final reminders = ref.watch(remindersProvider);

    // 进提醒页 = 已看：把当前签名记为已看。build 里不能直接改 provider 状态，
    // 放到下一帧；页面若已离开则不再标记（mounted 兜底）。
    final sig = ref.watch(reminderSignatureProvider);
    if (sig != null && sig != ref.watch(reminderSeenProvider)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        ref.read(reminderSeenProvider.notifier).markSeen(sig);
      });
    }

    // 未登录 / 未进档：给一张提示卡（口径同底部状态栏「去「存档」点一个档进入」）。
    if (reminders == null) {
      return const Card(
        child: EmptyState(
          message: '先登录并进入存档',
          icon: Icons.notifications_none,
        ),
      );
    }
    if (reminders.isEmpty) {
      return const Card(
        child: EmptyState(
          message: '暂无提醒',
          icon: Icons.notifications_none,
        ),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.all(Gaps.md),
      itemCount: reminders.length,
      separatorBuilder: (_, _) => const SizedBox(height: Gaps.sm),
      itemBuilder: (context, i) {
        final r = reminders[i];
        final build = kReminderCards[r.id];
        if (build == null) return const SizedBox.shrink();
        return build(r, onAction: _actionOf(ref, r));
      },
    );
  }

  /// 提醒动作 → 回调（目前只有「去背包」：时光能量兑换面板在背包页）。
  VoidCallback? _actionOf(WidgetRef ref, Reminder r) => switch (r.action) {
        ReminderAction.openBag => () =>
            ref.read(navIndexProvider.notifier).state = kBagPageIndex,
        ReminderAction.none => null,
      };
}
