import 'package:flutter/material.dart';

import '../../../domain/magic_weapon_ops.dart';
import '../../../tasks/task.dart';
import '../../tokens.dart';
import '../empty_state.dart';
import '../section_header.dart';
import '../tag.dart';
import '../zm5_switch.dart';

/// 「法宝操作」的专用配置正文（`TaskParamKind.custom` + `editor: 'magicWeaponOps'`）。
///
/// 一张列表：每个**法宝系列**一行（名字用基础形态），左边勾选框，右边当前状态
/// （未解锁 / Lv N / 可进阶 / 满阶）。勾选即代表「自动合成 → 升级 → 进阶」，
/// 不再让用户选动作。顶部保留「高换低」开关。
///
/// 勾选结果写回 `config['ids']`（基础形态表键）。**默认全部不勾选**；
/// 「全选 / 清空」把清单写成全集 / 空集，点一行勾选即代表这个系列做一键养成。
class MagicWeaponOpsEditor extends StatefulWidget {
  const MagicWeaponOpsEditor({
    super.key,
    required this.ctx,
    required this.config,
    required this.onChanged,
  });

  final DailyContext ctx;
  final Map<String, Object?> config;
  final ValueChanged<Map<String, Object?>> onChanged;

  @override
  State<MagicWeaponOpsEditor> createState() => _MagicWeaponOpsEditorState();
}

class _MagicWeaponOpsEditorState extends State<MagicWeaponOpsEditor> {
  String _picked = '';
  late bool _exchangeDown;
  Map<String, Object?>? _lastSent;

  @override
  void initState() {
    super.initState();
    _loadSelection(widget.config);
    // 打开就把勾选清单写回对话框：点确定 / 直接运行都沿用这份。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _emit();
    });
  }

  @override
  void didUpdateWidget(covariant MagicWeaponOpsEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    // 自己 emit 出去的 Map 不再回灌（否则会重置本地草稿）。
    if (!identical(widget.config, _lastSent)) {
      _loadSelection(widget.config);
    }
  }

  void _loadSelection(Map<String, Object?> config) {
    _exchangeDown = config['exchangeDown'] == true;
    final valid = <String>{for (final s in _states) s.baseKey};
    final rawId = '${config['id'] ?? ''}'.trim();
    // 没有 id 键 / 无效 = 首次默认不选（用户 2026-11-04 口径）。
    _picked = valid.contains(rawId) ? rawId : '';
  }

  void _emit() {
    final json = <String, Object?>{
      ...widget.config,
      'id': _picked,
      'exchangeDown': _exchangeDown,
    };
    _lastSent = json;
    widget.onChanged(json);
  }

  void _toggle(MagicWeaponSeriesState s) {
    setState(() {
      // 单选：点已选的取消，点别的替换。
      _picked = _picked == s.baseKey ? '' : s.baseKey;
    });
    _emit();
  }

  void _setExchangeDown(bool value) {
    setState(() => _exchangeDown = value);
    _emit();
  }

  Object? get _magicTable => widget.ctx.tables?.call('Magicweapon');
  Object? get _levelTable => widget.ctx.tables?.call('MagicweaponLev');
  Object? get _advanceTable => widget.ctx.tables?.call('MagicweaponAdvance');

  bool get _known =>
      _magicTable != null && _levelTable != null && _advanceTable != null;

  List<MagicWeaponSeriesState> get _states {
    if (!_known) return const <MagicWeaponSeriesState>[];
    return magicWeaponSeriesStatesOf(
      magicTable: _magicTable,
      levelTable: _levelTable,
      advanceTable: _advanceTable,
      info: widget.ctx.rawInfo,
      stock: widget.ctx.stock,
      exchangeDown: _exchangeDown,
      exchangeIndex: _exchangeDown
          ? magicWeaponOpsExchangeIndexOf(widget.ctx.tables)
          : null,
    );
  }

  @override
  Widget build(BuildContext context) {
    final states = _states;
    final zc = context.zc;
    return SingleChildScrollView(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Row(
            children: <Widget>[
              const Spacer(),
              Zm5SlimToggle(
                switchKey: const ValueKey<String>(
                  'magic-weapon-ops-exchange-down',
                ),
                value: _exchangeDown,
                label: '高换低',
                tooltip: '材料不够时，把同类型更高阶材料换成所需低阶材料',
                onChanged: () => _setExchangeDown(!_exchangeDown),
                padHorizontal: 8,
              ),
            ],
          ),
          const SizedBox(height: Gaps.sm),
          if (!_known)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: Gaps.md),
              child: EmptyState(
                message: '法宝配置表未加载，无法判断法宝状态',
                icon: Icons.info_outline,
              ),
            )
          else if (states.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: Gaps.md),
              child: EmptyState(
                message: '没有可操作的法宝系列',
                icon: Icons.check_circle_outline,
              ),
            )
          else ...<Widget>[
            SectionHeader(
              '法宝系列',
              trailing: Text(
                '${states.length} 个',
                style: TextStyle(
                  fontSize: Zm5Text.captionSm,
                  color: zc.muted,
                ),
              ),
            ),
            const SizedBox(height: Gaps.xs),
            RadioGroup<String>(
              groupValue: _picked,
              onChanged: (value) {
                if (value == null) return;
                final picked = states.where((s) => s.baseKey == value);
                if (picked.isNotEmpty) _toggle(picked.first);
              },
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  for (final s in states) _row(context, s),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _row(BuildContext context, MagicWeaponSeriesState s) {
    final zc = context.zc;
    final label = s.owned ? s.statusLabel : '未解锁';
    return InkWell(
      key: ValueKey<String>('magic-weapon-ops-${s.baseKey}'),
      onTap: () => _toggle(s),
      borderRadius: BorderRadius.circular(Radii.card),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Gaps.xs, vertical: 3),
        child: Row(
          children: <Widget>[
            Radio<String>(
              value: s.baseKey,
              visualDensity: VisualDensity.compact,
              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            const SizedBox(width: Gaps.xs),
            Expanded(
              child: Text(
                s.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: Zm5Text.bodySm),
              ),
            ),
            const SizedBox(width: Gaps.sm),
            Zm5Tag(label, color: _colorOf(s, zc)),
          ],
        ),
      ),
    );
  }

  Color _colorOf(MagicWeaponSeriesState s, Zm5Colors zc) {
    if (!s.owned) return zc.muted;
    return switch (s.kind) {
      MagicWeaponSeriesKind.locked => zc.muted,
      MagicWeaponSeriesKind.wearReady => zc.info,
      MagicWeaponSeriesKind.leveling => zc.info,
      MagicWeaponSeriesKind.advanceReady => zc.warn,
      MagicWeaponSeriesKind.insufficient => zc.fail,
      MagicWeaponSeriesKind.maxed => zc.ok,
    };
  }
}
