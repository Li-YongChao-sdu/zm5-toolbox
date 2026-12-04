import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../bootstrap.dart';
import '../../../services/arena_season_reward.dart';
import '../dialogs.dart';
import '../toast.dart';
import '../zm5_button.dart';

/// 手动入口，独立于报名任务和方案调度。
class ArenaSeasonRewardButton extends ConsumerWidget {
  const ArenaSeasonRewardButton({super.key, required this.kind});

  final ArenaRewardKind kind;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final account = ref.watch(currentAccountProvider);
    final slot = ref.watch(currentSlotProvider);
    if (account == null || slot == null) {
      return const Zm5Button(label: '上届领奖');
    }
    final runtime = ref.read(runtimeProvider);
    return ListenableBuilder(
      listenable: runtime.toolbox,
      builder: (context, _) => Zm5Button(
        label: '上届领奖',
        onPressed: runtime.toolboxBusy || runtime.runs.running
            ? null
            : () async {
                final accepted = await confirm(
                  context,
                  title: '${kind.label}上届领奖',
                  message: '${account.label} · 档 ${slot.index}',
                  danger: false,
                );
                if (!context.mounted || !accepted) return;
                if (ref.read(currentAccountProvider)?.id != account.id ||
                    ref.read(currentSlotProvider)?.index != slot.index) {
                  showTopToast(context, '当前存档已变化，请重新确认', danger: true);
                  return;
                }
                try {
                  final result = await runtime.toolbox.execute(
                    account.id,
                    slot.index,
                    (active) => runtime.arenaSeasonRewards.claim(
                      active,
                      account.id,
                      slot.index,
                      kind,
                    ),
                    requireEntered: true,
                  );
                  runtime.log.info(
                    'arena-reward',
                    '${account.label} · 档 ${slot.index} · $result',
                  );
                  if (context.mounted) showTopToast(context, result);
                } on Object catch (error) {
                  final message = error is StateError
                      ? error.message
                      : '$error';
                  runtime.log.warn('arena-reward', '${kind.label} · $message');
                  if (context.mounted) {
                    showTopToast(context, message, danger: true);
                  }
                }
              },
      ),
    );
  }
}
