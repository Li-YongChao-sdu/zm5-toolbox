import 'package:flutter/material.dart';

import '../../../domain/account.dart';
import '../../../domain/job.dart';
import '../../../domain/plan.dart';
import '../../theme.dart';
import '../empty_state.dart';
import '../zm5_button.dart';
import '../zm5_checkbox.dart';

/// 配置对话框：扁平勾选已有方案（账号·档 ▸ 方案 两层）。
///
/// 只列「有可选方案」的存档：空槽、或方案清单全空的档直接隐藏。
class JobConfigDialog extends StatefulWidget {
  const JobConfigDialog({
    super.key,
    required this.accounts,
    required this.initial,
  });

  final List<Account> accounts;
  final List<JobTarget> initial;

  @override
  State<JobConfigDialog> createState() => _JobConfigDialogState();
}

class _JobConfigDialogState extends State<JobConfigDialog> {
  late final Set<(String, int, String)> _sel = {
    for (final t in widget.initial) (t.accountId, t.slot, t.planId),
  };

  bool _has(String a, int s, String p) => _sel.contains((a, s, p));

  void _toggle(String a, int s, String p, bool v) => setState(() {
    if (v) {
      _sel.add((a, s, p));
    } else {
      _sel.remove((a, s, p));
    }
  });

  void _setSlot(Account a, SlotInfo s, bool v) => setState(() {
    for (final p in s.plans) {
      if (v && p.steps.isEmpty) continue; // 空清单不参与
      final k = (a.id, s.index, p.id);
      if (v) {
        _sel.add(k);
      } else {
        _sel.remove(k);
      }
    }
  });

  bool? _slotChecked(Account a, SlotInfo s) {
    final runnable = s.plans.where((p) => p.steps.isNotEmpty).toList();
    if (runnable.isEmpty) return false;
    final n = runnable.where((p) => _has(a.id, s.index, p.id)).length;
    if (n == 0) return false;
    return n == runnable.length ? true : null;
  }

  @override
  Widget build(BuildContext context) {
    final occupied = <(Account, SlotInfo)>[
      for (final a in widget.accounts)
        for (final s in a.slots)
          // 只列「有可选方案」的存档：空槽、或方案清单全空的档，直接隐藏。
          if (s.status != 0 && s.plans.any((p) => p.steps.isNotEmpty)) (a, s),
    ];

    // 窄屏 / 矮屏收一档：固定 460 高在手机上会顶到按钮区；宽度由 AlertDialog 再夹。
    final screen = MediaQuery.sizeOf(context);
    final contentW = Density.dialogContentMaxWidth < screen.width - 96
        ? Density.dialogContentMaxWidth
        : screen.width - 96;
    final contentH = 460.0 < screen.height * 0.55 ? 460.0 : screen.height * 0.55;

    return AlertDialog(
      title: const Text('配置要跑哪些方案'),
      content: SizedBox(
        width: contentW,
        height: contentH,
        child: occupied.isEmpty
            ? const EmptyState(
                message: '还没有可用的存档',
                icon: Icons.inbox_outlined,
              )
            : ListView(
                // 显式清零：否则安卓下列表会再补一遍系统栏高度。
                padding: EdgeInsets.zero,
                children: [
                  for (final (a, s) in occupied) ...[
                    _groupHeader(a, s),
                    for (final p in s.plans.where((p) => p.steps.isNotEmpty))
                      _planTile(a, s, p),
                  ],
                ],
              ),
      ),
      actions: [
        Zm5Button(
          label: '取消',
          kind: Zm5ButtonKind.ghost,
          onPressed: () => Navigator.pop(context),
        ),
        Zm5Button(
          label: '保存（已选 ${_sel.length}）',
          kind: Zm5ButtonKind.primary,
          onPressed: () => Navigator.pop(context, _collect()),
        ),
      ],
    );
  }

  Widget _groupHeader(Account a, SlotInfo s) {
    final roles = s.rolesLabel;
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Row(
        children: [
          Zm5Checkbox(
            tristate: true,
            value: _slotChecked(a, s),
            onChanged: (v) => _setSlot(a, s, v == true),
          ),
          Flexible(
            child: Text(
              a.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500),
            ),
          ),
          const SizedBox(width: Gaps.sm),
          Text('档${s.index}', style: const TextStyle(fontSize: Zm5Text.body)),
          if (roles != '—') ...[
            const SizedBox(width: Gaps.sm),
            Flexible(
              child: Text(
                '$roles · Lv.${s.roleLevel}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: Zm5Text.caption, color: context.zc.muted),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _planTile(Account a, SlotInfo s, SlotPlan p) {
    return Padding(
      padding: const EdgeInsets.only(left: 28),
      child: InkWell(
        onTap: () => _toggle(a.id, s.index, p.id, !_has(a.id, s.index, p.id)),
        child: Row(
          children: [
            Zm5Checkbox(
              value: _has(a.id, s.index, p.id),
              onChanged: (v) => _toggle(a.id, s.index, p.id, v == true),
            ),
            Flexible(
              child: Text(
                p.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: Zm5Text.body),
              ),
            ),
            const SizedBox(width: 10),
            Text(
              '${p.steps.length} 项',
              style: TextStyle(fontSize: Zm5Text.captionSm, color: context.zc.muted),
            ),
          ],
        ),
      ),
    );
  }

  /// 按「账号 · 档 · 方案」顺序收集勾选（与展示顺序一致）。
  List<JobTarget> _collect() {
    final out = <JobTarget>[];
    for (final a in widget.accounts) {
      for (final s in a.slots) {
        if (s.status == 0) continue;
        for (final p in s.plans) {
          if (p.steps.isEmpty) continue;
          if (_has(a.id, s.index, p.id)) {
            out.add(JobTarget(accountId: a.id, slot: s.index, planId: p.id));
          }
        }
      }
    }
    return out;
  }
}
