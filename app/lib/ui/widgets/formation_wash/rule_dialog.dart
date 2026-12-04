import 'package:flutter/material.dart';

import '../../../domain/feather.dart';
import '../../../domain/formation_flag.dart';
import '../../../domain/wash.dart';
import '../../theme.dart';
import '../../tokens.dart';
import '../../window_size.dart';
import '../empty_state.dart';
import '../section_header.dart';
import '../tag.dart';
import '../wash/fields.dart';
import '../zm5_button.dart';
import '../zm5_checkbox.dart';
import '../zm5_icon_button.dart';

/// 阵法旗详情配置弹窗：当前词条 / 锁定 / 达标条件 / 品质区间。
///
/// 改动只保存在本弹窗的本地副本里；点「完成」才把新 [WashRule] 返回给主界面。
/// 点取消 / 点外面关掉 = 放弃本次修改。
Future<WashRule?> showFormationRuleDialog(
  BuildContext context, {
  required OwnedFormationFlag flag,
  required WashRule rule,
  required Object? flagTable,
  required Object? qualityTable,
}) => showDialog<WashRule>(
  context: context,
  builder: (c) => _FormationRuleDialog(
    flag: flag,
    initial: rule,
    flagTable: flagTable,
    qualityTable: qualityTable,
  ),
);

class _FormationRuleDialog extends StatefulWidget {
  const _FormationRuleDialog({
    required this.flag,
    required this.initial,
    required this.flagTable,
    required this.qualityTable,
  });

  final OwnedFormationFlag flag;
  final WashRule initial;
  final Object? flagTable;
  final Object? qualityTable;

  @override
  State<_FormationRuleDialog> createState() => _FormationRuleDialogState();
}

class _FormationRuleDialogState extends State<_FormationRuleDialog> {
  late WashRule _rule;

  @override
  void initState() {
    super.initState();
    _rule = widget.initial;
  }

  OwnedFormationFlag get f => widget.flag;
  Object? get _row => formationFlagRowOf(widget.flagTable, f.id);
  Map<String, ({int min, int max})> get _ranges =>
      washRangesOf(_row, vip: true);

  /// 只保留当前阵旗上真的有的锁定词条（换过词条后旧配置可能带已失效的）。
  List<String> _effectiveLocks() => <String>[
    for (final a in _rule.lock)
      if (f.attrs.containsKey(a)) a,
  ];

  void _toggleLock(String attr) {
    final lock = _effectiveLocks();
    var keep = _rule.keep;
    if (lock.contains(attr)) {
      lock.remove(attr);
    } else {
      if (lock.length >= f.attrs.length - 1) return;
      lock.add(attr);
      // 手动锁住一个正在当目标的词条 = 这个目标已经不需要再洗了。
      keep = <WashKeep>[
        for (final k in keep)
          if (k.attr != attr) k,
      ];
    }
    final lockedAll = f.attrs.isNotEmpty && f.attrs.keys.every(lock.contains);
    if (lockedAll) keep = const <WashKeep>[];
    setState(() => _rule = _rule.copyWith(lock: lock, keep: keep));
  }

  void _addKeep() {
    if (washLockedAll(f.attrs, _rule)) return;
    final used = <String>{
      for (final k in _rule.keep) k.attr,
      ..._effectiveLocks(),
    };
    final ranges = _ranges;
    String? attr;
    for (final a in kFeatherAttrs) {
      if (f.attrs.containsKey(a) && !used.contains(a) && ranges[a] != null) {
        attr = a;
        break;
      }
    }
    if (attr == null) {
      for (final a in kFeatherAttrs) {
        if (!used.contains(a) && ranges[a] != null) {
          attr = a;
          break;
        }
      }
    }
    if (attr == null) return;
    final range = ranges[attr] ?? (min: 0, max: 0);
    setState(
      () => _rule = _rule.copyWith(
        keep: <WashKeep>[
          ..._rule.keep,
          WashKeep(attr: attr!, min: range.min, max: range.max),
        ],
      ),
    );
  }

  void _updateKeep(int index, WashKeep keep) {
    final next = <WashKeep>[..._rule.keep];
    next[index] = keep;
    setState(() => _rule = _rule.copyWith(keep: next));
  }

  void _removeKeep(int index) {
    final next = <WashKeep>[..._rule.keep]..removeAt(index);
    setState(() => _rule = _rule.copyWith(keep: next));
  }

  void _changeAttr(int index, String attr) {
    final range = _ranges[attr] ?? (min: 0, max: 0);
    _updateKeep(index, WashKeep(attr: attr, min: range.min, max: range.max));
  }

  /// 点品质小条 = 把下限设到这一档的起点；上限不够大时拉回这件阵旗的上限。
  void _pickQualityMin(int index, WashKeep keep, int min) {
    final range = _ranges[keep.attr];
    final max = keep.max < min ? (range?.max ?? keep.max) : keep.max;
    _updateKeep(index, keep.copyWith(min: min, max: max));
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final compact = size.width < kCompactMaxWidth;
    return Dialog(
      insetPadding: EdgeInsets.symmetric(
        horizontal: compact ? 12 : 24,
        vertical: compact ? 12 : 24,
      ),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: compact ? size.width - 24 : 500,
          maxHeight: size.height * (compact ? 0.88 : 0.76),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            _header(context),
            const Divider(height: 1),
            Flexible(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(
                  Gaps.md,
                  Gaps.xs,
                  Gaps.md,
                  Gaps.xs,
                ),
                children: _body(context),
              ),
            ),
            const Divider(height: 1),
            _footer(context),
          ],
        ),
      ),
    );
  }

  Widget _header(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(Gaps.md, Gaps.sm, Gaps.xs, Gaps.xs),
    child: Row(
      children: <Widget>[
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(
                '配置 · ${_nameOf()}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(height: 1),
              Text(
                '${f.formationLabel} · ${f.slotLabel} · 词条 ${f.attrs.length} 条',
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
        zm5IconButton(
          key: const ValueKey<String>('formation-rule-close'),
          tooltip: '关闭（放弃本次修改）',
          icon: Icons.close,
          onPressed: () => Navigator.of(context).pop(),
        ),
      ],
    ),
  );

  String _nameOf() {
    if (f.name.isNotEmpty) return f.name;
    final name = '${formationFlagRowOf(widget.flagTable, f.id)?['name'] ?? ''}';
    return name.isNotEmpty ? name : f.id;
  }

  List<Widget> _body(BuildContext context) {
    final locks = _effectiveLocks();
    final attrs = <String>[
      for (final a in kFeatherAttrs)
        if (f.attrs[a] != null) a,
    ];
    final done = washLockedAll(f.attrs, _rule);
    return <Widget>[
      SectionHeader('当前词条（勾选 = 锁定）', rule: true),
      const SizedBox(height: Gaps.xs),
      if (attrs.isEmpty)
        const EmptyState(message: '没有读到当前词条', icon: Icons.info_outline)
      else
        for (var i = 0; i < attrs.length; i += 2)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Row(
              children: <Widget>[
                Expanded(child: _attrCell(context, attrs[i], locks)),
                const SizedBox(width: Gaps.md),
                Expanded(
                  child: i + 1 < attrs.length
                      ? _attrCell(context, attrs[i + 1], locks)
                      : const SizedBox.shrink(),
                ),
              ],
            ),
          ),
      const SizedBox(height: Gaps.md),
      SectionHeader('达标条件（全部满足才停）', rule: true),
      const SizedBox(height: Gaps.xs),
      if (done)
        const EmptyState(
          message: '词条已全部锁定，洗练完成',
          icon: Icons.check_circle_outline,
        )
      else if (_rule.keep.isEmpty)
        EmptyState(
          message: '至少添加一条保留条件',
          icon: Icons.checklist,
          action: Zm5Button(
            key: const ValueKey<String>('formation-keep-add-empty'),
            label: '添加条件',
            kind: Zm5ButtonKind.ghost,
            onPressed: _addKeep,
          ),
        )
      else ...<Widget>[
        for (var i = 0; i < _rule.keep.length; i++)
          _keepCard(context, i, locks),
        Align(
          alignment: Alignment.centerLeft,
          child: Zm5Button(
            key: const ValueKey<String>('formation-keep-add'),
            label: '添加条件',
            icon: Icons.add,
            kind: Zm5ButtonKind.ghost,
            onPressed: _addKeep,
          ),
        ),
      ],
    ];
  }

  Widget _attrCell(BuildContext context, String attr, List<String> locks) {
    final value = f.attrValue(attr);
    final tier = qualityTierOf(widget.qualityTable, attr, value);
    final locked = locks.contains(attr);
    final canLock = f.attrs.length > 1;
    final limitReached = !locked && locks.length >= f.attrs.length - 1;
    return Row(
      key: ValueKey<String>('formation-attr-$attr'),
      children: <Widget>[
        SizedBox(
          width: 30,
          child: Tooltip(
            message: !canLock
                ? '只有一条词条，不能锁'
                : (limitReached ? '至少要留 1 条参与洗练' : '锁定后这个词条不重洗'),
            child: Zm5Checkbox(
              checkboxKey: ValueKey<String>('formation-lock-$attr'),
              value: locked,
              onChanged: !canLock || limitReached
                  ? null
                  : (_) => _toggleLock(attr),
            ),
          ),
        ),
        SizedBox(
          width: 46,
          child: Text(
            featherAttrName(attr),
            style: const TextStyle(fontSize: Zm5Text.bodySm),
          ),
        ),
        SizedBox(
          width: 54,
          child: Text(
            '$value',
            style: TextStyle(
              fontSize: Zm5Text.bodySm,
              fontWeight: FontWeight.w500,
              color: tier == null ? null : context.zc.quality(tier),
            ),
          ),
        ),
        if (tier != null)
          Flexible(
            child: Align(
              alignment: Alignment.centerLeft,
              child: Zm5Tag(
                qualityTierName(tier),
                color: context.zc.quality(tier),
              ),
            ),
          ),
      ],
    );
  }

  Widget _keepCard(BuildContext context, int index, List<String> locks) {
    final keep = _rule.keep[index];
    final current = f.attrs[keep.attr];
    final ranges = _ranges;
    final used = <String>{
      for (var i = 0; i < _rule.keep.length; i++)
        if (i != index) _rule.keep[i].attr,
      ...locks,
    };
    final attrs = <String>[
      for (final a in kFeatherAttrs)
        if (a == keep.attr || (!used.contains(a) && ranges[a] != null)) a,
    ];
    return Container(
      key: ValueKey<String>('formation-keep-$index'),
      margin: const EdgeInsets.only(bottom: Gaps.xs),
      padding: const EdgeInsets.fromLTRB(Gaps.sm, 6, Gaps.xs, 6),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(Radii.card),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              SizedBox(
                width: 78,
                child: WashAttrDropdown(
                  key: ValueKey<String>(
                    'formation-keep-$index-attr-${keep.attr}',
                  ),
                  value: keep.attr,
                  items: attrs,
                  onChanged: (a) => _changeAttr(index, a),
                ),
              ),
              const SizedBox(width: Gaps.sm),
              SizedBox(
                width: 64,
                child: WashKeepIntField(
                  fieldKey: ValueKey<String>('formation-keep-$index-min'),
                  value: keep.min,
                  hint: '最小',
                  onCommit: (v) => _updateKeep(index, keep.copyWith(min: v)),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 3),
                child: Text('~', style: TextStyle(color: context.zc.muted)),
              ),
              SizedBox(
                width: 64,
                child: WashKeepIntField(
                  fieldKey: ValueKey<String>('formation-keep-$index-max'),
                  value: keep.max,
                  hint: '最大',
                  onCommit: (v) => _updateKeep(index, keep.copyWith(max: v)),
                ),
              ),
              const Spacer(),
              zm5IconButton(
                key: ValueKey<String>('formation-keep-$index-remove'),
                tooltip: '删除这条保留条件',
                icon: Icons.delete_outline,
                size: 16,
                onPressed: () => _removeKeep(index),
              ),
            ],
          ),
          const SizedBox(height: 2),
          _qualityBands(context, index, keep, current),
        ],
      ),
    );
  }

  Widget _qualityBands(
    BuildContext context,
    int index,
    WashKeep keep,
    int? current,
  ) {
    final bands = washQualityBandsOf(
      _row,
      keep.attr,
      widget.qualityTable,
      vip: true,
    );
    if (bands.isEmpty) {
      return Text(
        '品质范围未知（先更新配置表）',
        style: TextStyle(fontSize: Zm5Text.captionSm, color: context.zc.muted),
      );
    }
    return Wrap(
      spacing: 2,
      runSpacing: 1,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: <Widget>[
        Text(
          '品质范围',
          style: TextStyle(
            fontSize: Zm5Text.captionSm,
            color: context.zc.muted,
          ),
        ),
        for (final band in bands)
          TextButton(
            key: ValueKey<String>('formation-keep-$index-q${band.tier}'),
            style: TextButton.styleFrom(
              visualDensity: VisualDensity.compact,
              minimumSize: const Size(0, 24),
              padding: const EdgeInsets.symmetric(horizontal: 5),
              foregroundColor: context.zc.quality(band.tier),
            ),
            onPressed: () => _pickQualityMin(index, keep, band.min),
            child: Text(
              '${qualityTierName(band.tier)} ${band.min}~${band.max}',
              style: const TextStyle(fontSize: Zm5Text.captionSm),
            ),
          ),
        if (current != null)
          TextButton(
            key: ValueKey<String>('formation-keep-$index-current'),
            style: TextButton.styleFrom(
              visualDensity: VisualDensity.compact,
              minimumSize: const Size(0, 24),
              padding: const EdgeInsets.symmetric(horizontal: 5),
            ),
            onPressed: () => _pickQualityMin(index, keep, current),
            child: const Text(
              '不低于当前',
              style: TextStyle(fontSize: Zm5Text.captionSm),
            ),
          ),
      ],
    );
  }

  Widget _footer(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(Gaps.md, Gaps.xs, Gaps.md, Gaps.sm),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.end,
      children: <Widget>[
        Zm5Button(
          key: const ValueKey<String>('formation-rule-cancel'),
          label: '取消',
          kind: Zm5ButtonKind.ghost,
          onPressed: () => Navigator.of(context).pop(),
        ),
        const SizedBox(width: Gaps.sm),
        Zm5Button(
          key: const ValueKey<String>('formation-rule-done'),
          label: '完成',
          kind: Zm5ButtonKind.primary,
          onPressed: () => Navigator.of(context).pop(_rule),
        ),
      ],
    ),
  );
}
