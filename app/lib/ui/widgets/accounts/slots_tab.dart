import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../bootstrap.dart';
import '../../../core/util.dart' show dateOf, dateTimeOf;
import '../../../domain/account.dart';
import '../../theme.dart';
import '../../window_size.dart';
import '../empty_state.dart';
import '../hint_icon.dart';
import '../status_badge.dart';
import '../tag.dart';
import '../zm5_button.dart';
import '../zm5_icon_button.dart';
import '../zm5_switch.dart';

/// 存档 Tab：档位表（空槽置底淡显），点整行 = 进入 / 切换该档。
///
/// **两种形态**（按分到的宽度分档，见 `window_size.dart`）：
/// * 宽屏（>= 600dp）：原来的 `DataTable`（现为 6 列：槽/标记/状态/角色/建档/操作）；
/// * 窄屏（< 600dp）：一行一个**存档卡片** —— 手机上 6 列必然把「操作」列挤出屏幕
///   （用户 2026-10-19 的截图），卡片把状态 / 角色 / 动作折成两行，右侧不再被裁。
///
/// 「当前档」= **当前账号会话里进入的档**（`currentSlotProvider` 唯一来源，P4/P5）；
/// 进入 / 建 / 删 / 设默认等动作由页面回调上抛。
class SlotsTab extends ConsumerWidget {
  const SlotsTab({
    super.key,
    required this.account,
    required this.busy,
    required this.locked,
    required this.onEnterSlot,
    required this.onToggleDefault,
    required this.onDeleteSlot,
    required this.onCreateSlot,
    required this.onSaveSlotSettings,
  });

  final Account account;

  /// 忙态 → 创建 / 进入等动作置灰。
  final bool busy;

  /// 执行中锁定：直接执行 / 账号方案执行正在跑时，切到别的档会打断任务，
  /// 「点整行进入 / 切换」这一手势禁用（当前档那一行本来就不切换，无影响）。
  final bool locked;

  final void Function(int index) onEnterSlot;
  final void Function(int index) onToggleDefault;
  final void Function(int index) onDeleteSlot;
  final void Function(int index) onCreateSlot;
  final void Function(int index, SlotSettings settings) onSaveSlotSettings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final a = account;
    // 还没读到任何存档（全是「未探测」）→ 整页一句提示，不铺一堆未探测行。
    if (!a.slots.any((s) => s.probed)) {
      return const EmptyState(message: '还没有读到存档', icon: Icons.login);
    }
    if (a.slots.isEmpty) {
      return const EmptyState(message: '还没有存档槽', icon: Icons.inbox_outlined);
    }
    // 空槽置底（拍板：存档 Tab 保留空槽但置底淡显）。
    final sorted = [...a.slots]
      ..sort((x, y) {
        final rx = x.occupied ? 0 : 1;
        final ry = y.occupied ? 0 : 1;
        if (rx != ry) return rx - ry;
        return x.index.compareTo(y.index);
      });
    final occupiedCount = a.slots.where((s) => s.occupied).length;
    final canDelete = occupiedCount > 1;
    // 「当前」= 这个档就是**当前账号会话里进入的档**（唯一来源见 `currentSlotProvider`）。
    final curAccountId = ref.watch(workspaceProvider).accountId;
    final curSlotIndex = ref.watch(currentSlotProvider)?.index;
    bool isCurOf(int index) => curAccountId == a.id && curSlotIndex == index;

    return LayoutBuilder(
      builder: (context, c) {
        // 手机竖屏（<600dp）走卡片行；桌面 / 平板保持原表格。
        if (c.maxWidth < kCompactMaxWidth) {
          return _compactList(
            context,
            a,
            sorted,
            canDelete: canDelete,
            isCurOf: isCurOf,
          );
        }
        final muted = TextStyle(color: context.zc.muted);
        return SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _hint(context),
              DataTable(
                // 不加复选框列（勾选歧义）；点整行 = 进入/切换该档。
                showCheckboxColumn: false,
                columns: const [
                  DataColumn(label: Text('槽')),
                  DataColumn(label: Text('标记')),
                  DataColumn(label: Text('状态')),
                  DataColumn(label: Text('角色')),
                  DataColumn(label: Text('建档')),
                  DataColumn(label: Text('操作')),
                ],
                rows: [
                  for (final s in sorted)
                    DataRow(
                      selected: isCurOf(s.index),
                      onSelectChanged: (s.occupied && !locked)
                          ? (_) => onEnterSlot(s.index)
                          : null,
                      cells: [
                        DataCell(
                          Text('档${s.index}', style: s.occupied ? null : muted),
                        ),
                        DataCell(
                          _marks(context, a, s, isCur: isCurOf(s.index)),
                        ),
                        DataCell(
                          _statusBadge(context, s),
                        ),
                        DataCell(
                          Text(_rolesText(s), style: s.occupied ? null : muted),
                        ),
                        DataCell(
                          Text(
                            s.createdAt != null
                                ? dateTimeOf(s.createdAt!)
                                : '—',
                            style: s.occupied ? null : muted,
                          ),
                        ),
                        DataCell(_actions(context, a, s, canDelete: canDelete)),
                      ],
                    ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  // ------------------------------------------------------------------
  // 窄屏：卡片行
  // ------------------------------------------------------------------

  Widget _compactList(
    BuildContext context,
    Account a,
    List<SlotInfo> sorted, {
    required bool canDelete,
    required bool Function(int index) isCurOf,
  }) => ListView.builder(
    key: const ValueKey<String>('slots-compact-list'),
    // 显式清零：安卓 edge-to-edge 下，ListView 不写 padding 会**自动**
    // 再补一遍状态栏 / 手势条高度（见 docs/ANDROID-UI.md）。
    padding: EdgeInsets.zero,
    itemCount: sorted.length + 1,
    itemBuilder: (context, i) {
      if (i == 0) return _hint(context);
      final s = sorted[i - 1];
      return _slotCard(
        context,
        a,
        s,
        canDelete: canDelete,
        isCur: isCurOf(s.index),
      );
    },
  );

  Widget _hint(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 10, 16, 2),
    child: Text(
      '点一个档即进入 / 切换；☆ = 登录后自动进入的默认档',
      style: TextStyle(fontSize: Zm5Text.captionSm, color: context.zc.muted),
    ),
  );

  Widget _slotCard(
    BuildContext context,
    Account a,
    SlotInfo s, {
    required bool canDelete,
    required bool isCur,
  }) {
    final occupied = s.occupied;
    final roles = _rolesText(s);
    final sub = occupied
        ? '$roles · 建档 ${s.createdAt != null ? dateTimeOf(s.createdAt!) : '—'}'
        : (s.banned
              ? _bannedText(s)
              : (s.probed ? '空槽：点右侧 ＋ 创建存档' : '未探测'));
    // 执行中锁定：非当前档这一行不可点选切换（当前档那一行本来就不切换）。
    final enterDisabled = occupied && locked && !isCur;
    final card = Column(
      children: [
        InkWell(
          key: ValueKey<String>('slot-row-${s.index}'),
          onTap: (occupied && !locked) ? () => onEnterSlot(s.index) : null,
          child: Container(
            padding: const EdgeInsets.fromLTRB(9, 7, 6, 7),
            decoration: BoxDecoration(
              // 当前档淡蓝底 + 左侧竖条（与任务行 / 关卡行同一套视觉）。
              color: isCur ? context.zc.info.withValues(alpha: 0.08) : null,
              border: Border(
                left: BorderSide(
                  width: 3,
                  color: isCur ? context.zc.info : Colors.transparent,
                ),
              ),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text(
                            '档${s.index}',
                            style: TextStyle(
                              fontSize: Zm5Text.body,
                              fontWeight: FontWeight.w500,
                              color: occupied ? null : context.zc.muted,
                            ),
                          ),
                          const SizedBox(width: 6),
                          _statusBadge(context, s),
                          const SizedBox(width: Gaps.xs),
                          Flexible(child: _marks(context, a, s, isCur: isCur)),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        sub,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: Zm5Text.captionSm,
                          color: context.zc.muted,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: Gaps.xs),
                _actions(context, a, s, canDelete: canDelete),
              ],
            ),
          ),
        ),
        const Divider(height: 1),
      ],
    );
    // 锁定时给个解释：为什么这一行点不进去（UI-STYLE §4「置灰必须说明原因」）。
    if (enterDisabled) {
      return Tooltip(message: '执行中，无法切换存档', child: card);
    }
    return card;
  }

  // ------------------------------------------------------------------
  // 共用：状态 / 标记 / 动作（表格与卡片同一口径）
  // ------------------------------------------------------------------

  String _statusText(SlotInfo s) => switch (s.status) {
    1 => '有存档',
    0 => '空',
    3 => '已封号',
    _ => '未探测',
  };

  Color _statusColor(BuildContext context, SlotInfo s) => switch (s.status) {
    1 => context.zc.ok,
    0 => context.zc.muted,
    3 => context.zc.danger,
    _ => context.zc.warn,
  };

  /// 封号时间文案：永久 / 封号至 yyyy-MM-dd。
  String? _bannedTail(SlotInfo s) {
    if (!s.banned) return null;
    if (s.permanentBan) return '永久封号';
    final t = s.blockTime;
    return t == null ? '已封号' : '封号至 ${dateOf(t)}';
  }

  String _bannedText(SlotInfo s) =>
      s.permanentBan ? '已封号（永久）' : (s.blockTime == null ? '已封号' : _bannedTail(s)!);

  /// 状态徽章；封号时挂 Tooltip 写清「永久 / 封号至某日」。
  Widget _statusBadge(BuildContext context, SlotInfo s) {
    final badge = StatusBadge(
      text: _statusText(s),
      color: _statusColor(context, s),
    );
    final tail = _bannedTail(s);
    return tail == null ? badge : Tooltip(message: tail, child: badge);
  }

  Widget _marks(
    BuildContext context,
    Account a,
    SlotInfo s, {
    required bool isCur,
  }) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      if (a.defaultSlot == s.index) _tag('默认', context.zc.info),
      if (isCur) _tag('当前', context.zc.ok),
    ],
  );

  /// 行内动作（与旧表格的图标、tooltip、置灰文案保持一致）。
  Widget _actions(
    BuildContext context,
    Account a,
    SlotInfo s, {
    required bool canDelete,
  }) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      if (s.occupied)
        zm5IconButton(
          tooltip: a.defaultSlot == s.index ? '取消默认存档' : '设为默认存档（登录后自动进入）',
          icon: a.defaultSlot == s.index ? Icons.star : Icons.star_border,
          color: a.defaultSlot == s.index ? context.zc.warn : null,
          onPressed: () => onToggleDefault(s.index),
        ),
      if (s.occupied) ...[
        const SizedBox(width: Gaps.iconGroup),
        zm5IconButton(
          tooltip: '存档设置',
          icon: Zm5Icons.settings,
          onPressed: () => _openSlotSettings(context, s),
        ),
      ],
      if (s.occupied) ...[
        const SizedBox(width: Gaps.iconGroup),
        zm5IconButton(
          tooltip: canDelete ? '删除该档' : '最后一个存档不能删除',
          icon: Icons.delete_outline,
          onPressed: canDelete ? () => onDeleteSlot(s.index) : null,
        ),
      ],
      if (s.status == 0) ...[
        const SizedBox(width: Gaps.iconGroup),
        zm5IconButton(
          tooltip: '创建存档',
          icon: Icons.add_circle_outline,
          onPressed: busy ? null : () => onCreateSlot(s.index),
        ),
      ],
    ],
  );
  /// 打开存档设置弹层：背包-仓库算法 + 装备-宝石算法。
  Future<void> _openSlotSettings(BuildContext context, SlotInfo s) async {
    var bagWarehouse = s.slotSettings.bagWarehouse;
    var gemAlgo = s.slotSettings.gemAlgo;
    final saved = await showDialog<SlotSettings>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, setState) => AlertDialog(
          title: Text('档${s.index} 设置'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Zm5SwitchTile(
                title: Row(
                  children: [
                    const Text('背包-仓库算法'),
                    const SizedBox(width: Gaps.xs),
                    HintIcon(
                      '用材料前自动取仓库，背包满自动入库',
                      key: const ValueKey<String>('bag-warehouse-hint'),
                    ),
                  ],
                ),
                value: bagWarehouse,
                onChanged: (v) => setState(() => bagWarehouse = v),
              ),
              Zm5SwitchTile(
                title: Row(
                  children: [
                    const Text('装备-宝石算法'),
                    const SizedBox(width: Gaps.xs),
                    HintIcon(
                      '统计全身宝石（含 1p/2p、宠物装备、背包仓库）；'
                      '宝石镶嵌会把剩余宝石继续镶到有空孔的装备上',
                      key: const ValueKey<String>('gem-algo-hint'),
                    ),
                  ],
                ),
                value: gemAlgo,
                onChanged: (v) => setState(() => gemAlgo = v),
              ),
            ],
          ),
          actions: [
            Zm5Button(
              label: '取消',
              kind: Zm5ButtonKind.ghost,
              onPressed: () => Navigator.of(c).pop(),
            ),
            Zm5Button(
              label: '保存',
              kind: Zm5ButtonKind.primary,
              onPressed: () => Navigator.of(c).pop(
                SlotSettings(
                  bagWarehouse: bagWarehouse,
                  gemAlgo: gemAlgo,
                ),
              ),
            ),
          ],
        ),
      ),
    );
    if (saved != null) onSaveSlotSettings(s.index, saved);
  }
}

/// 小徽章（默认 / 当前）。
Widget _tag(String text, Color color) => Padding(
  padding: const EdgeInsets.only(right: Gaps.xs),
  child: Zm5Tag(text, color: color),
);

/// 槽内角色文案（p1+p2）：`瑶瑶 Lv.60、二郎神 Lv.50`，只列非空。
String _rolesText(SlotInfo s) {
  final parts = <String>[
    if (s.roleName.isNotEmpty) '${s.roleName} Lv.${s.roleLevel}',
    if (s.roleName2.isNotEmpty) '${s.roleName2} Lv.${s.roleLevel2}',
  ];
  if (parts.isNotEmpty) return parts.join('、');
  return s.occupied ? '角色未知' : '—';
}
