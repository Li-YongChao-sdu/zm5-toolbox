import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../bootstrap.dart';
import '../../domain/account.dart';
import '../../services/time_energy.dart';
import '../theme.dart';
import 'empty_state.dart';
import 'toast.dart';
import 'zm5_button.dart';

/// 「时光能量」服务（P4：UI 只经这个 provider 取，测试可 override 注入）。
final timeEnergyServiceProvider = Provider<TimeEnergyService>((ref) {
  final rt = ref.watch(runtimeProvider);
  return TimeEnergyService(
    registry: rt.registry,
    repos: rt.repos,
    tables: rt.gameInfo.table,
    log: rt.log,
    clock: rt.clock,
  );
});

/// 面板数据的查询键（账号 × 存档槽）。
typedef TimeEnergyKey = ({String accountId, int slot});

/// 面板数据 —— 会话镜像一变就**重算**（P4：权威源一处发通知，这里一处收）：
/// 时光能量的余额/已兑换次数都在镜像里，镜像改动经 [mirrorRevisionProvider] 通知。
final timeEnergyBoardProvider =
    Provider.family<TimeEnergyBoard?, TimeEnergyKey>((ref, key) {
  ref.watch(mirrorRevisionProvider);
  return ref
      .watch(timeEnergyServiceProvider)
      .board(key.accountId, slotIndex: key.slot);
});

/// 「时光能量」面板（背包页顶层 tab）：显示能量余额 + 可见兑换项 + 一键兑换。
///
/// 可见项由 `TimeEnergyService.board` 按官方 `TimeEnergyView.as:80-86` 过滤
/// （无关卡门槛或已通关，且等级达门槛）——这里只读 [TimeEnergyBoard.items]。
///
/// 这不是日常任务，是「时光之舟」的兑换界面（官方 `modules/timeBoat`）。
class TimeEnergyPane extends ConsumerStatefulWidget {
  const TimeEnergyPane({
    super.key,
    required this.account,
    required this.slotIndex,
  });

  final Account account;
  final int slotIndex;

  @override
  ConsumerState<TimeEnergyPane> createState() => _TimeEnergyPaneState();
}

class _TimeEnergyPaneState extends ConsumerState<TimeEnergyPane> {
  /// 正在兑换的 `energyId`（禁用按钮，防连点）。
  final Set<int> _busy = <int>{};

  @override
  Widget build(BuildContext context) {
    final board = ref.watch(timeEnergyBoardProvider(
      (accountId: widget.account.id, slot: widget.slotIndex),
    ));
    if (board == null) {
      return const EmptyState(
        message: '该存档未读取 —— 去「账号」页重新选择该档',
        icon: Icons.bolt_outlined,
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _header(board),
        const Divider(height: 1),
        Expanded(
          child: board.items.isEmpty
              ? const EmptyState(
                  message: '暂无兑换项',
                  icon: Icons.bolt_outlined,
                )
              : _list(board),
        ),
      ],
    );
  }

  /// 顶部：能量余额 + 上限 + （离线提示）。
  Widget _header(TimeEnergyBoard board) {
    final max = board.energyMax;
    return Padding(
      padding: const EdgeInsets.fromLTRB(Gaps.md, Gaps.sm, Gaps.md, Gaps.sm),
      child: Row(
        children: [
          const Icon(Icons.bolt_outlined, size: 18),
          const SizedBox(width: Gaps.xs + 2),
          Text(
            max > 0 ? '时光能量 ${board.energy} / $max' : '时光能量 ${board.energy}',
            style: const TextStyle(fontSize: Zm5Text.body, fontWeight: FontWeight.w500),
          ),
          if (!board.online) ...[
            const SizedBox(width: Gaps.sm),
            Text(
              '未登录 —— 先在「账号」页登录',
              style: TextStyle(fontSize: Zm5Text.caption, color: context.zc.muted),
            ),
          ],
        ],
      ),
    );
  }

  Widget _list(TimeEnergyBoard board) {
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 12),
      itemCount: board.items.length,
      separatorBuilder: (context, index) => const SizedBox(height: 6),
      itemBuilder: (context, i) => _row(board.items[i]),
    );
  }

  Widget _row(TimeEnergyItem item) {
    final busy = _busy.contains(item.energyId);
    final enabled = item.canExchange && !busy;
    // 芯片文案：数据 + 目标状态；不可兑换时把原因一并写清（置灰行的解释）。
    final parts = <String>[
      '每次消耗 ${item.cost}',
      '周剩余 ${item.weeklyRemain}/${item.weeklyMax}',
      item.targetLabel,
      if (item.blockReason != null) item.blockReason!,
    ];
    final subtitle = parts.join(' · ');
    return Card(
      margin: EdgeInsets.zero,
      child: ListTile(
        key: ValueKey<String>('time-energy-item-${item.energyId}'),
        title: Text(
          item.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: Zm5Text.body, fontWeight: FontWeight.w500),
        ),
        subtitle: Text(
          subtitle,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: Zm5Text.captionSm, color: context.zc.muted),
        ),
        trailing: Tooltip(
          // 置灰写清原因（UI-STYLE：不直观的禁用必须给人话）。
          message: item.blockReason ?? '兑换 1 次',
          child: Zm5Button(
            key: ValueKey<String>('time-energy-buy-${item.energyId}'),
            label: busy ? null : '兑换',
            kind: Zm5ButtonKind.tonal,
            onPressed: enabled ? () => _exchange(item) : null,
            child: busy
                ? const SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : null,
          ),
        ),
      ),
    );
  }

  /// 兑换 1 次：服务层写日志；这里只给一次顶部轻提示（不弹底部浮层）。
  Future<void> _exchange(TimeEnergyItem item) async {
    setState(() => _busy.add(item.energyId));
    final r = await ref.read(timeEnergyServiceProvider).exchange(
          widget.account.id,
          slotIndex: widget.slotIndex,
          energyId: item.energyId,
        );
    if (!mounted) return;
    setState(() => _busy.remove(item.energyId));
    showTopToast(context, r.message, danger: !r.ok);
  }
}
