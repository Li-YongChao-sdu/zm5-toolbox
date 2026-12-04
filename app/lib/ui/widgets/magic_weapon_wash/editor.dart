import 'package:flutter/material.dart';

import '../../../domain/magic_weapon.dart';
import '../../../domain/wash.dart';
import '../../../tasks/task.dart';
import '../../theme.dart';
import '../../tokens.dart';
import '../empty_state.dart';
import '../wash_editor_shell.dart';
import '../zm5_button.dart';
import '../zm5_icon_button.dart';
import 'rule_dialog.dart';

/// 法宝洗练的专用配置正文（`TaskParamKind.custom` + `editor: 'magicWeaponWash'`）。
///
/// 用户 2026-10-21 口径：
/// * 只走免费次数；
/// * 目标两项（成长率 > N / 五行包含所选元素），至少选一项；
/// * 免费洗练会立即替换，没有保留 / 替换，结果不能回退；
/// * 按顺序逐件洗，达标就停，免费用完就停。
///
/// 用户 2026-10-22 口径：
/// * 五行可选数量按**品质**有上限（`MagicweaponEments[quality].num`）；
/// * 机制说明不写进对话框正文，统一收口到问号提示。
///
/// 布局照羽毛洗练：左边法宝列表、右边洗练顺序；窄屏双 tab。
class MagicWeaponWashEditor extends StatefulWidget {
  const MagicWeaponWashEditor({
    super.key,
    required this.ctx,
    required this.config,
    required this.onChanged,
  });

  final DailyContext ctx;
  final Map<String, Object?> config;
  final ValueChanged<Map<String, Object?>> onChanged;

  @override
  State<MagicWeaponWashEditor> createState() => _MagicWeaponWashEditorState();
}

class _MagicWeaponWashEditorState extends State<MagicWeaponWashEditor> {
  late WashConfig _config;
  Map<String, Object?>? _lastSent;

  @override
  void initState() {
    super.initState();
    _config = WashConfig.fromJson(widget.config);
  }

  @override
  void didUpdateWidget(covariant MagicWeaponWashEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    // 自己 emit 出去的 Map 不再回灌（否则会重置本地草稿）。
    if (!identical(widget.config, _lastSent)) {
      _config = WashConfig.fromJson(widget.config);
    }
  }

  List<OwnedMagicWeapon> get _weapons =>
      magicWeaponsOf(widget.ctx.rawInfo).weapons;

  bool get _known => magicWeaponsOf(widget.ctx.rawInfo).known;

  Map<String, OwnedMagicWeapon> get _byId => <String, OwnedMagicWeapon>{
    for (final w in _weapons) w.entityId: w,
  };

  Object? get _magicTable => widget.ctx.tables?.call('Magicweapon');
  Object? get _ementsTable => widget.ctx.tables?.call('MagicweaponEments');

  ({int min, int max})? _rangeOf(OwnedMagicWeapon w) =>
      growthRangeOf(magicWeaponRowOf(_magicTable, w.id));

  /// 这件法宝按品质最多可洗出的五行数量；null = 无上限（表读不到）。
  int? _capOf(OwnedMagicWeapon w) =>
      fiveElementCapOf(magicWeaponRowOf(_magicTable, w.id), _ementsTable);

  String _rowName(OwnedMagicWeapon w) {
    if (w.name.isNotEmpty) return w.name;
    final row = magicWeaponRowOf(_magicTable, w.id);
    final n = '${row?['name'] ?? ''}';
    return n.isNotEmpty ? n : w.id;
  }

  String _nameOf(String eid) {
    final w = _byId[eid];
    if (w != null) return _rowName(w);
    final n = _config.rules[eid]?.name ?? '';
    return n.isNotEmpty ? n : '已失效的法宝';
  }

  /// 机制说明放在**任务行标题旁的问号**（`TaskInfo.hint`），对话框里不写
  /// （用户 2026-10-22）。

  void _emit(WashConfig next) {
    setState(() => _config = next);
    final json = next.toJson();
    _lastSent = json;
    widget.onChanged(json);
  }

  void _add(OwnedMagicWeapon w) {
    if (_config.priority.contains(w.entityId)) return;
    final range = _rangeOf(w);
    final rule =
        _config.rules[w.entityId] ??
        WashRule(id: w.id, name: _rowName(w), growthMin: range?.min ?? 0);
    _emit(
      _config
          .copyWith(priority: <String>[..._config.priority, w.entityId])
          .withRule(w.entityId, rule),
    );
  }

  void _remove(String eid) => _emit(_config.withoutRule(eid));

  void _clear() => _emit(
    _config.copyWith(
      priority: const <String>[],
      rules: const <String, WashRule>{},
    ),
  );

  void _reorderItem(int oldIndex, int newIndex) {
    if (oldIndex < 0 || oldIndex >= _config.priority.length) return;
    if (newIndex < 0 || newIndex >= _config.priority.length) return;
    final list = <String>[..._config.priority];
    final value = list.removeAt(oldIndex);
    list.insert(newIndex, value);
    _emit(_config.copyWith(priority: list));
  }

  Future<void> _openRule(OwnedMagicWeapon w) async {
    final range = _rangeOf(w);
    final raw =
        _config.rules[w.entityId] ??
        WashRule(id: w.id, name: _rowName(w), growthMin: range?.min ?? 0);
    final next = await showMagicWeaponWashRuleDialog(
      context,
      weapon: w,
      rule: raw,
      magicTable: _magicTable,
      ementsTable: _ementsTable,
    );
    if (next == null || !mounted) return;
    _emit(_config.withRule(w.entityId, next));
  }

  /// 配置本身是否永远不可能成立（与校验同一口径的轻量版）。
  String? _problemOf(OwnedMagicWeapon w, WashRule? rule) {
    if (rule == null) return null;
    if (!rule.checkGrowth && !rule.checkFive) return '未勾选目标';
    if (rule.checkFive) {
      if (rule.fiveElements.isEmpty) return '未选五行';
      final cap = _capOf(w);
      if (cap != null && rule.fiveElements.length > cap) {
        return '五行超出品质上限（最多 $cap 个）';
      }
    }
    if (rule.checkGrowth) {
      final r = _rangeOf(w);
      if (r == null) return '缺少成长率范围';
      if (rule.growthMin < r.min || rule.growthMin > r.max) {
        return '成长率超出范围';
      }
    }
    return null;
  }

  ({String label, Color color}) _statusOf(
    BuildContext context,
    OwnedMagicWeapon w,
    WashRule? rule,
  ) {
    if (rule == null) {
      return (label: '未配置', color: context.zc.muted);
    }
    if (_problemOf(w, rule) != null) {
      return (label: '配置有误', color: context.zc.danger);
    }
    if (magicTargetsMet(w, rule)) {
      return (label: '已达标', color: context.zc.ok);
    }
    return (label: '未达标', color: context.zc.warn);
  }

  @override
  Widget build(BuildContext context) => WashEditorShell(
    keyPrefix: 'magic',
    listLabel: '法宝列表',
    listBuilder: () => _catalogPane(context),
    priorityBuilder: () => _priorityPane(context),
  );

  // ------------------------------------------------------------------
  // 左栏：法宝列表
  // ------------------------------------------------------------------

  Widget _catalogPane(BuildContext context) {
    final weapons = _weapons;
    final rows = <Widget>[
      if (!_known)
        const Padding(
          padding: EdgeInsets.symmetric(vertical: Gaps.md),
          child: EmptyState(message: '读取不到法宝信息', icon: Icons.error_outline),
        )
      else if (weapons.isEmpty)
        const Padding(
          padding: EdgeInsets.symmetric(vertical: Gaps.md),
          child: EmptyState(
            message: '没有法宝；角色装备和背包里都没有',
            icon: Icons.filter_alt_off_outlined,
          ),
        )
      else
        for (final w in weapons) _catalogRow(context, w),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 8, Gaps.xs),
          child: Row(
            children: <Widget>[
              const Text(
                '法宝列表',
                style: TextStyle(
                  fontSize: Zm5Text.bodySm,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(width: 6),
              Text(
                '${weapons.length} 件',
                style: TextStyle(
                  fontSize: Zm5Text.captionSm,
                  color: context.zc.muted,
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.only(left: 4, right: 8, bottom: Gaps.sm),
            children: rows,
          ),
        ),
      ],
    );
  }

  Widget _catalogRow(BuildContext context, OwnedMagicWeapon w) {
    final inPriority = _config.priority.contains(w.entityId);
    final title = '${_rowName(w)} · Lv.${w.level}';
    return InkWell(
      key: ValueKey<String>('magic-row-${w.entityId}'),
      onTap: inPriority ? null : () => _add(w),
      borderRadius: BorderRadius.circular(Radii.card),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 7),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: Zm5Text.body),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '成长率 ${w.growthRate} · 五行：${w.fiveText}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: Zm5Text.caption,
                      color: context.zc.muted,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: Gaps.sm),
            if (inPriority)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Icon(Icons.check, size: 18, color: context.zc.ok),
              )
            else
              zm5IconButton(
                key: ValueKey<String>('magic-add-${w.entityId}'),
                tooltip: '加入洗练顺序',
                icon: Icons.add_circle_outline,
                onPressed: () => _add(w),
              ),
          ],
        ),
      ),
    );
  }

  // ------------------------------------------------------------------
  // 右栏：洗练顺序
  // ------------------------------------------------------------------

  Widget _priorityPane(BuildContext context) {
    final chosen = _config.priority;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 0, 4, Gaps.xs),
          child: Row(
            children: <Widget>[
              const Text(
                '洗练顺序',
                style: TextStyle(
                  fontSize: Zm5Text.bodySm,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(width: 4),
              Text(
                '${chosen.length} 件',
                style: TextStyle(
                  fontSize: Zm5Text.captionSm,
                  color: context.zc.muted,
                ),
              ),
              const Spacer(),
              if (chosen.isNotEmpty)
                Zm5Button(
                  key: const ValueKey<String>('magic-priority-clear'),
                  label: '清空',
                  kind: Zm5ButtonKind.ghost,
                  onPressed: _clear,
                ),
            ],
          ),
        ),
        Expanded(
          child: chosen.isEmpty
              ? const EmptyState(
                  message: '从左边把要洗的法宝加进来',
                  icon: Icons.playlist_add,
                )
              : ReorderableListView.builder(
                  buildDefaultDragHandles: false,
                  padding: const EdgeInsets.only(
                    left: 4,
                    right: 8,
                    bottom: Gaps.sm,
                  ),
                  itemCount: chosen.length,
                  onReorderItem: _reorderItem,
                  itemBuilder: (context, i) {
                    final eid = chosen[i];
                    return KeyedSubtree(
                      key: ValueKey<String>('magic-priority-$eid'),
                      child: _priorityRow(context, i, eid),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _priorityRow(BuildContext context, int index, String eid) {
    final w = _byId[eid];
    final rule = _config.rules[eid];
    final name = w == null ? _nameOf(eid) : _rowName(w);
    final range = w == null ? null : _rangeOf(w);
    final status = w == null
        ? (label: '已失效', color: context.zc.muted)
        : _statusOf(context, w, rule);
    final subtitle = w == null
        ? '不在角色装备或背包里'
        : '成长率 ${w.growthRate}'
              '${range == null ? '' : '（${range.min}~${range.max}）'}'
              ' · 五行：${w.fiveText}';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          ReorderableDragStartListener(
            key: ValueKey<String>('magic-drag-$eid'),
            index: index,
            child: SizedBox(
              width: 24,
              height: 32,
              child: Icon(
                Icons.drag_indicator,
                size: 18,
                color: context.zc.muted,
              ),
            ),
          ),
          const SizedBox(width: 2),
          SizedBox(
            width: 20,
            child: Padding(
              padding: const EdgeInsets.only(top: 5),
              child: Text(
                '${index + 1}',
                style: TextStyle(
                  fontSize: Zm5Text.caption,
                  color: context.zc.muted,
                ),
              ),
            ),
          ),
          const SizedBox(width: 4),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Flexible(
                      child: Text(
                        w == null
                            ? name
                            : '$name · Lv.${w.level}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: Zm5Text.body),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Container(
                      width: 6,
                      height: 6,
                      decoration: BoxDecoration(
                        color: status.color,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 4),
                    Text(
                      status.label,
                      style: TextStyle(
                        fontSize: Zm5Text.captionSm,
                        color: status.color,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: Zm5Text.caption,
                    color: context.zc.muted,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          if (w != null)
            zm5IconButton(
              key: ValueKey<String>('magic-config-$eid'),
              tooltip: '配置成长率和五行目标',
              icon: Zm5Icons.settings,
              onPressed: () => _openRule(w),
            ),
          if (w != null) const SizedBox(width: Gaps.iconGroup),
          zm5IconButton(
            key: ValueKey<String>('magic-remove-$eid'),
            tooltip: '从洗练顺序移除',
            icon: Icons.remove_circle_outline,
            color: context.zc.danger,
            onPressed: () => _remove(eid),
          ),
        ],
      ),
    );
  }
}
