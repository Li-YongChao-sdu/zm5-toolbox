part of 'pane.dart';

/// 「道具操作」：点道具弹菜单 / 多选 / 数量对话框 / 批量出售 / 一键互转。
///
/// 数据（多选 / 搜索）与动作（发包 + 写日志）在 [BagController]；
/// 这里只留**需要 `context` 的 UI**：跟随点击位置的小弹层、数量对话框、确认框。
extension _BagMenu on _BagPaneState {
  /// 点道具：多选模式 = 勾选（仓库道具不参与）；否则弹官方口径的菜单。
  void _tapItem(SlotInfo slot, _Entry x) {
    final ctrl = ref.read(bagControllerProvider.notifier);
    if (ref.read(bagControllerProvider).selectMode) {
      if (_selectable(x)) ctrl.toggleSelect(x);
      return;
    }
    unawaited(_openMenu(slot, x));
  }

  /// 弹菜单 —— 项**严格照官方**（`MenuManager.as:328-476`, `local=="backpack"`），
  /// 再剔掉我们没接路由的（穿戴/分解/续费，P0：不发没验证过的包）；
  /// 官方菜单为空（如时装）就**一项不画**（菜单直接不弹）。
  ///
  /// 形态：**跟随点击位置的小弹层**（宽 260、紧凑行高 34），不再是从底部滑出
  /// 的大面板（用户 2026-10-14：底部大面板丑、位置在下面）。
  Future<void> _openMenu(SlotInfo slot, _Entry x) async {
    final items =
        ref.read(bagControllerProvider.notifier).menuItemsFor(x.bucket, x.entry);
    if (items.isEmpty) {
      // 点下去没动静 → 用顶部轻提示解释一下（不弹底部 SnackBar）。
      showTopToast(context, '这件道具没有可执行的操作');
      return;
    }

    // 菜单高度估算 = 标题 + 分隔线 + 项数×行高（跟随弹层用来判断上下翻转）。
    const titleH = 32.0;
    final estimatedHeight = titleH + 1 + items.length * _kMenuItemRowH;
    // 没拿到按下点（罕见）→ 退到屏幕正中偏上，别贴底。
    final screen = MediaQuery.sizeOf(context);
    final tap = _tapPosition ?? Offset(screen.width / 2, screen.height / 3);

    final action = await showAnchoredPopup<baglib.BagAction>(
      context,
      globalPosition: tap,
      estimatedHeight: estimatedHeight,
      builder: (c) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 紧凑标题：道具名单行省略（不再占一整行大标题）。
          Padding(
            padding: const EdgeInsets.fromLTRB(Gaps.md, Gaps.sm, Gaps.md, Gaps.xs),
            child: Text(BagController.nameOf(x.entry),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                    fontSize: Zm5Text.body, fontWeight: FontWeight.w500)),
          ),
          const Divider(height: 1),
          for (final it in items)
            SizedBox(
              height: _kMenuItemRowH,
              child: ListTile(
                key: Key('bag-menu-${it.action.name}'),
                enabled: it.enabled,
                dense: true,
                visualDensity: VisualDensity.compact,
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: Gaps.md),
                leading: Icon(_iconOf(it.action), size: 18),
                title: Text(it.label,
                    style: const TextStyle(fontSize: Zm5Text.body)),
                onTap: it.enabled ? () => Navigator.pop(c, it.action) : null,
              ),
            ),
        ],
      ),
    );
    if (!mounted || action == null) return;

    // 官方 `SellItemCmd` / 「批量使用(19)」**都要先开数量面板**
    // （`sellCountPanel` + `McNumberBar`：默认满叠、范围 1..count）。
    // 用同款小对话框代替那个面板。
    final maxCount = asInt(x.entry['count'], orElse: 1);
    int? chosen;
    if (action == baglib.BagAction.batchUse) {
      chosen = await _askCount(
          '批量使用「${BagController.nameOf(x.entry)}」', maxCount);
      if (chosen == null) return;
    } else if (action == baglib.BagAction.sell) {
      chosen = await _askCount(
        '出售「${BagController.nameOf(x.entry)}」',
        maxCount,
        note: '出售后不可恢复',
        okLabel: '出售',
      );
      if (chosen == null) return;
    }
    if (!mounted) return;

    // 发包 + 写日志在控制器里；结果**只为日志留痕**，不再弹浮层（用户要求）。
    await ref.read(bagControllerProvider.notifier).runAction(
          widget.account.id,
          slot: slot.index,
          bucket: x.bucket,
          entry: x.entry,
          action: action,
          count: chosen,
        );
  }

  IconData _iconOf(baglib.BagAction a) => switch (a) {
        baglib.BagAction.use => Icons.play_circle_outline,
        baglib.BagAction.batchUse => Icons.playlist_add,
        baglib.BagAction.allUse => Icons.play_circle_filled_outlined,
        baglib.BagAction.sell => Icons.sell_outlined,
        baglib.BagAction.lock => Icons.lock_outline,
        baglib.BagAction.toWarehouse => Icons.move_to_inbox_outlined,
        baglib.BagAction.fromWarehouse => Icons.outbox_outlined,
      };

  /// 选数量小对话框 —— 官方「批量使用(19)」和「出售」**都**先开一个数量面板
  /// （`MenuManager` 的 19 / `SellItemCmd` 的 `sellCountPanel`；默认满值、范围 1..max）。
  /// 我们用一个通用小对话框代替那个面板：标题 + 一句提醒 + 数量输入 + 确定。
  /// 确定 → 返回 1..max 的整数；取消 / 关闭 → null。
  Future<int?> _askCount(
    String title,
    int max, {
    String? note,
    String okLabel = '使用',
  }) async {
    var text = '$max';
    final n = await showDialog<int>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(title),
        content: _CountField(
          initial: max,
          max: max,
          note: note,
          onChanged: (v) => text = v,
        ),
        actions: [
          Zm5Button(
            label: '取消',
            kind: Zm5ButtonKind.ghost,
            onPressed: () => Navigator.pop(c),
          ),
          Zm5Button(
            label: okLabel,
            kind: Zm5ButtonKind.primary,
            onPressed: () {
              final v = int.tryParse(text.trim()) ?? 0;
              Navigator.pop(c, v.clamp(1, max <= 0 ? 1 : max));
            },
          ),
        ],
      ),
    );
    return n;
  }

  /// 批量出售的**确认框**（需要 `context`）；发包与清空选择交给控制器。
  Future<void> _sellSelected(SlotInfo slot, BagState st) async {
    final picked = st.selected.values.toList(growable: false);
    if (picked.isEmpty) return;
    final ok = await confirm(context,
        title: '确认批量出售',
        message: '将出售选中的 ${picked.length} 件道具，出售后不可恢复。是否继续？',
        okLabel: '出售');
    if (!ok) return;
    await ref
        .read(bagControllerProvider.notifier)
        .sellSelected(widget.account.id, slot: slot.index);
  }

  Future<void> _sync(SlotInfo slot, int operateType) => ref
      .read(bagControllerProvider.notifier)
      .sync(widget.account.id, slot: slot.index, operateType: operateType);
}

/// 选数量对话框里的输入框 —— **控制器由本组件持有、在 [dispose] 释放**。
///
/// 不能像原来那样在 `showDialog` 返回后立刻 `dispose()`：弹层退场动画还在跑，
/// 输入框会重建并再次读控制器 → `A TextEditingController was used after being
/// disposed`（测试一 settle 就炸）。交给本组件，生命周期跟着弹层走。
class _CountField extends StatefulWidget {
  const _CountField({
    required this.initial,
    required this.max,
    required this.onChanged,
    this.note,
  });

  final int initial;
  final int max;
  final String? note;
  final ValueChanged<String> onChanged;

  @override
  State<_CountField> createState() => _CountFieldState();
}

class _CountFieldState extends State<_CountField> {
  late final TextEditingController _ctl =
      TextEditingController(text: '${widget.initial}');

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TextField(
        controller: _ctl,
        autofocus: true,
        keyboardType: TextInputType.number,
        onChanged: widget.onChanged,
        decoration: InputDecoration(
          labelText: '数量（最多 ${widget.max}）',
          helperText: widget.note,
        ),
      );
}
