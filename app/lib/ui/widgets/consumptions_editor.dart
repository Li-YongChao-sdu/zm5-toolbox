import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../services/props_catalog.dart';
import '../../tasks/task.dart';
import '../theme.dart';
import '../tokens.dart';
import '../window_size.dart';
import 'hint_icon.dart';
import 'zm5_button.dart';
import 'zm5_icon_button.dart';

/// 道具消耗列表：可「增加消耗」，每条设 道具 / 数量 / 消耗时间(%) / 消耗时间抖动(%)。
///
/// **数量抖动已删**（2026-10-25）：道具用完就进 CD，"用几个"是确定值，抖数量没有意义
/// （还会把"最坏用量"算大 → 明明够却判道具不足）。
///
/// 候选道具由调用方给（通常是 `TaskParam.consumableOptionsFor(values)` 现算的），
/// 这样同一任务切换难度/关卡时，下拉里的合法道具会跟着变：
/// * 合法清单一律为空 → 「增加消耗」置灰；
/// * 已配好的行**不删**：当前道具在这一关不合法的，仍显示但置灰并标「本关用不上」，
///   切回可用关卡时自动恢复（用户 2026-10-18 拍板）。
class ConsumptionsEditor extends StatelessWidget {
  /// 道具 / 关卡 / 数字统一控件高度，避免下拉和输入框上下错位。
  static const double _controlHeight = 32;

  const ConsumptionsEditor({
    super.key,
    required this.param,
    required this.value,
    required this.onChanged,
    this.options,
    this.targets = const <ConsumptionTarget>[],
  });

  final TaskParam param;
  final Object? value;
  final ValueChanged<List<Map<String, Object?>>> onChanged;

  /// 这一关能选的道具；null = 用 `param.consumableOptions` / 默认清单。
  final List<String>? options;

  /// 这一关能选的「使用位置」；空 = 不显示位置下拉。
  final List<ConsumptionTarget> targets;

  List<String> get _ids =>
      options ?? param.consumableOptions ?? const <String>[];

  List<Map<String, Object?>> get _list {
    final v = value;
    if (v is! List) return <Map<String, Object?>>[];
    return <Map<String, Object?>>[
      for (final e in v) if (e is Map) Map<String, Object?>.from(e),
    ];
  }

  void _update(int i, String key, Object? val) {
    final l = _list;
    l[i] = <String, Object?>{...l[i], key: val};
    onChanged(l);
  }

  @override
  Widget build(BuildContext context) {
    final list = _list;
    final ids = _ids;
    // 手机（<600dp）改**两行**：第一行「道具 / 使用关卡 / 删除」，第二行四个数字
    // 各带小标签。原来的单行在 347dp 里给两个下拉只剩 ~34dp（用户 2026-10-19）。
    final narrow = MediaQuery.sizeOf(context).width < kCompactMaxWidth;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(param.label, style: const TextStyle(fontSize: Zm5Text.body)),
            // 「道具消耗」这块的作用 + 各字段含义（`TaskParam.hint`）；空则不挂。
            if (param.hint.isNotEmpty) ...[
              const SizedBox(width: Gaps.xs),
              HintIcon(param.hint),
            ],
            const Spacer(),
            // 这一关一件能配的都没有 → 置灰「增加消耗」（用户 2026-10-18）。
            Zm5Button(
              key: const ValueKey<String>('consumptions-add'),
              label: '增加消耗',
              icon: Icons.add,
              kind: Zm5ButtonKind.ghost,
              onPressed: ids.isEmpty
                  ? null
                  : () {
                      final l = _list;
                      l.add(<String, Object?>{
                        'itemId': ids.first,
                        'target': targets.isEmpty ? '' : targets.first.key,
                        'count': 1,
                        'atPct': 80,
                        'atJitterPct': 10,
                      });
                      onChanged(l);
                    },
            ),
          ],
        ),
        if (ids.isEmpty)
          Text('这一关没有可配的道具',
              style: TextStyle(fontSize: Zm5Text.caption, color: context.zc.muted)),
        if (list.isEmpty)
          Text('未设置道具消耗',
              style: TextStyle(fontSize: Zm5Text.caption, color: context.zc.muted))
        else if (!narrow)
          _headerRow(context),
        for (var i = 0; i < list.length; i++)
          narrow
              ? _narrowRow(context, list, i, ids)
              : _row(context, list, i, ids),
      ],
    );
  }

  /// 一行表头：标签只出现一次，所有输入框同高、同基线。
  Widget _headerRow(BuildContext context) {
    final hasTarget = targets.isNotEmpty;
    final numWidth = hasTarget ? 62.0 : 74.0;
    final style = TextStyle(fontSize: Zm5Text.micro, color: context.zc.muted);
    return Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 2),
      child: Row(
        children: <Widget>[
          Expanded(flex: 3, child: Text('道具', style: style)),
          if (hasTarget) ...<Widget>[
            const SizedBox(width: 5),
            Expanded(
              flex: 3,
              child: Tooltip(
                message: '这张图/这一关要使用的道具关卡',
                child: Text('使用关卡', style: style),
              ),
            ),
          ],
          for (final label in const <String>['数量', '时间%', '时间抖动'])
            SizedBox(
              width: numWidth,
              child: Tooltip(
                message: switch (label) {
                  '数量' => '每次触发使用几个',
                  '时间%' => '在当前这张图的百分之几时触发',
                  '时间抖动' => '触发时间上下浮动：80% ± 10% = 72%~88%',
                  _ => label,
                },
                child: Padding(
                  padding: const EdgeInsets.only(left: 4),
                  child: Text(label, style: style, maxLines: 1),
                ),
              ),
            ),
          // 和行尾删除按钮占同宽（`zm5IconButton` 固定 26×26），表头数字列才对得齐。
          const SizedBox(width: 26),
        ],
      ),
    );
  }

  /// **窄屏（手机）的一行**：上下两排 —— 第一排道具 / 使用关卡 / 删除，
  /// 第二排四个数字（各带小标签）。避免两个下拉被挤成细条（用户 2026-10-19）。
  Widget _narrowRow(BuildContext context, List<Map<String, Object?>> list, int i,
      List<String> ids) {
    final c = list[i];
    final itemId = '${c['itemId'] ?? ''}';
    final legal = ids.contains(itemId);
    final shownIds = <String>[
      if (itemId.isNotEmpty && !legal) itemId,
      ...ids,
    ];
    final target = '${c['target'] ?? ''}';
    final hasTarget = targets.isNotEmpty;

    Widget numBox(String label, Object? v, ValueChanged<int> onChange, Key key) =>
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 10.5, color: context.zc.muted),
              ),
              const SizedBox(height: 2),
              _num(context, v, onChange, width: null, key: key),
            ],
          ),
        );

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(child: _itemSelect(context, i, itemId, shownIds, ids)),
              if (hasTarget) ...<Widget>[
                const SizedBox(width: 5),
                Expanded(
                  child: SizedBox(
                    height: _controlHeight,
                    child: _targetButton(context, i, target, targets),
                  ),
                ),
              ],
              const SizedBox(width: 2),
              _deleteButton(i),
            ],
          ),
          const SizedBox(height: 4),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              numBox('数量', c['count'], (v) => _update(i, 'count', v),
                  ValueKey<String>('consumption-count-$i')),
              const SizedBox(width: 6),
              numBox('时间%', c['atPct'], (v) => _update(i, 'atPct', v),
                  ValueKey<String>('consumption-atPct-$i')),
              const SizedBox(width: 6),
              numBox('时间抖动', c['atJitterPct'],
                  (v) => _update(i, 'atJitterPct', v),
                  ValueKey<String>('consumption-atJitter-$i')),

            ],
          ),
        ],
      ),
    );
  }

  /// 道具选择框（宽/窄两种排法共用）。
  Widget _itemSelect(BuildContext context, int i, String itemId,
      List<String> shownIds, List<String> legalIds) {
    final itemLegal = legalIds.contains(itemId);
    final itemLabel = itemId.isEmpty
        ? '请选择道具'
        : '${PropsCatalog.instance.nameOf(itemId) ?? itemId}'
            '${itemLegal ? '' : ' · 本关用不上'}';
    return _controlBox(
      context,
      key: ValueKey<String>('consumption-item-$i'),
      child: Text(
        itemLabel,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontSize: Zm5Text.caption),
      ),
      onTap: () => _pickItem(context, i, itemId, shownIds, legalIds),
    );
  }

  /// 行尾删除按钮（宽 26，和表头占位对齐）。
  Widget _deleteButton(int i) => SizedBox(
        width: 26,
        child: zm5IconButton(
          tooltip: '删除',
          icon: Icons.close,
          size: 16,
          onPressed: () {
            final l = _list..removeAt(i);
            onChanged(l);
          },
        ),
      );

  Widget _row(BuildContext context, List<Map<String, Object?>> list, int i,
      List<String> ids) {
    final c = list[i];
    final itemId = '${c['itemId'] ?? ''}';
    final legal = ids.contains(itemId);
    // 已配的道具当前不合法（例如普通 boss 的回元露）：仍放进下拉，但置灰并说明；
    // 切回噩梦时同一行自动恢复可选 —— 不悄悄改用户的值。
    final shownIds = <String>[
      if (itemId.isNotEmpty && !legal) itemId,
      ...ids,
    ];
    final itemSelect = _itemSelect(context, i, itemId, shownIds, ids);
    final numbers = <Widget>[
      _num(context, c['count'], (v) => _update(i, 'count', v),
          key: ValueKey<String>('consumption-count-$i')),
      _num(context, c['atPct'], (v) => _update(i, 'atPct', v),
          key: ValueKey<String>('consumption-atPct-$i')),
      _num(context, c['atJitterPct'], (v) => _update(i, 'atJitterPct', v),
          key: ValueKey<String>('consumption-atJitter-$i')),
    ];
    final del = _deleteButton(i);
    final target = '${c['target'] ?? ''}';
    // 多图任务：位置做成短标签按钮，点开后才显示完整关卡列表。
    // 单图任务也保留一列「本关」，避免道具下拉独占整行显得过宽。
    if (targets.isEmpty) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              flex: 3,
              child: SizedBox(height: _controlHeight, child: itemSelect),
            ),
            ...numbers,
            del,
          ],
        ),
      );
    }
    final compactNumbers = <Widget>[
      _num(context, c['count'], (v) => _update(i, 'count', v),
          width: 62, key: ValueKey<String>('consumption-count-$i')),
      _num(context, c['atPct'], (v) => _update(i, 'atPct', v),
          width: 62, key: ValueKey<String>('consumption-atPct-$i')),
      _num(context, c['atJitterPct'], (v) => _update(i, 'atJitterPct', v),
          width: 62, key: ValueKey<String>('consumption-atJitter-$i')),
    ];
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: <Widget>[
          Expanded(
            flex: 3,
            child: SizedBox(height: _controlHeight, child: itemSelect),
          ),
          const SizedBox(width: 5),
          Expanded(
            flex: 3,
            child: SizedBox(
              height: _controlHeight,
              child: _targetButton(context, i, target, targets),
            ),
          ),
          ...compactNumbers,
          del,
        ],
      ),
    );
  }

  /// 所有下拉/选择控件共用同一个外壳，保证高度、边框和文字基线完全一致。
  Widget _controlBox(
    BuildContext context, {
    required Widget child,
    required VoidCallback onTap,
    Key? key,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      height: _controlHeight,
      child: Material(
        color: scheme.surface,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Radii.field),
          side: BorderSide(color: Theme.of(context).dividerColor),
        ),
        child: InkWell(
          key: key,
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.only(left: 10, right: 6),
            child: Row(
              children: <Widget>[
                Expanded(child: child),
                const SizedBox(width: 4),
                Icon(Icons.expand_more, size: 18, color: context.zc.muted),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _pickItem(
    BuildContext context,
    int i,
    String current,
    List<String> shownIds,
    List<String> legalIds,
  ) async {
    final selected = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('选择道具'),
        content: SizedBox(
          width: 420,
          // 矮屏收一档：固定 320 高在键盘弹出 / 小屏上会顶到按钮。
          height: math.min(320, MediaQuery.sizeOf(context).height * 0.45),
          child: ListView.builder(
            itemCount: shownIds.length,
            itemBuilder: (c, index) {
              final id = shownIds[index];
              final enabled = legalIds.contains(id);
              final on = id == current;
              return ListTile(
                key: ValueKey<String>('consumption-item-option-$id'),
                dense: true,
                enabled: enabled,
                leading: Icon(
                  on ? Icons.radio_button_checked : Icons.radio_button_off,
                  size: 18,
                ),
                title: Text(
                  '${PropsCatalog.instance.nameOf(id) ?? id}'
                  '${enabled ? '' : ' · 本关用不上'}',
                  style: const TextStyle(fontSize: Zm5Text.bodySm),
                ),
                onTap: enabled ? () => Navigator.of(c).pop(id) : null,
              );
            },
          ),
        ),
        actions: <Widget>[
          Zm5Button(
            label: '取消',
            kind: Zm5ButtonKind.ghost,
            onPressed: () => Navigator.of(c).pop(),
          ),
        ],
      ),
    );
    if (selected != null) _update(i, 'itemId', selected);
  }

  Widget _targetButton(
    BuildContext context,
    int i,
    String target,
    List<ConsumptionTarget> targets,
  ) {
    final selected = _targetOf(targets, target);
    final text = selected == null
        ? (target.isEmpty ? '选择关卡' : '位置无效')
        : _shortTargetLabel(selected);
    return Tooltip(
      message: selected?.label ?? '选择使用关卡',
      child: _controlBox(
        context,
        key: ValueKey<String>('consumption-target-$i'),
        onTap: () => _pickTarget(context, i, target, targets),
        child: Text(
          text,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: Zm5Text.caption),
        ),
      ),
    );
  }

  Future<void> _pickTarget(
    BuildContext context,
    int i,
    String current,
    List<ConsumptionTarget> targets,
  ) async {
    final selected = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('选择使用关卡'),
        content: SizedBox(
          width: Density.dialogContentMaxWidth,
          height: math.min(360, MediaQuery.sizeOf(context).height * 0.45),
          child: ListView.builder(
            itemCount: targets.length,
            itemBuilder: (c, index) {
              final t = targets[index];
              final on = t.key == current;
              return ListTile(
                key: ValueKey<String>('consumption-target-option-${t.key}'),
                dense: true,
                leading: Icon(
                  on ? Icons.radio_button_checked : Icons.radio_button_off,
                  size: 18,
                ),
                title: Text(t.label,
                    style: const TextStyle(fontSize: Zm5Text.bodySm)),
                onTap: () => Navigator.of(c).pop(t.key),
              );
            },
          ),
        ),
        actions: <Widget>[
          Zm5Button(
            label: '取消',
            kind: Zm5ButtonKind.ghost,
            onPressed: () => Navigator.of(c).pop(),
          ),
        ],
      ),
    );
    if (selected != null) _update(i, 'target', selected);
  }

  ConsumptionTarget? _targetOf(List<ConsumptionTarget> targets, String key) {
    for (final t in targets) {
      if (t.key == key) return t;
    }
    return null;
  }

  /// 主行只显示短标签；完整名称在 Tooltip / 选择弹窗里。
  String _shortTargetLabel(ConsumptionTarget t) {
    final parts = t.label.split(' · ');
    if (parts.length <= 1) return t.label;
    final last = parts.last;
    if (last == '固定BOSS' || last == '随机') {
      return '${parts.first} · $last';
    }
    if (t.label.contains('结算')) return '${parts.first} · 结算';
    return parts.first;
  }

  /// 一个小数字输入框（`数量 / 时间% / 时间抖动 / 数量抖动`）。
  ///
  /// 用户 2026-10-15：原来的 10px 小字标签看不清 —— 标签放大到 12、输入框字号 13，
  /// 宽度同步放宽到 74（4 个字 + `%` 的标签才不挤）。
  Widget _num(
    BuildContext context,
    Object? v,
    ValueChanged<int> onChanged, {
    double? width = 74,
    Key? key,
  }) {
    final scheme = Theme.of(context).colorScheme;
    // 输入框自己不画边框：外层容器和道具/关卡选择框使用同一套 32px 边框，
    // 否则 TextField 的 InputDecoration 实际绘制高度会比外层矮一截。
    final field = Container(
      height: _controlHeight,
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(Radii.field),
        border: Border.all(color: Theme.of(context).dividerColor),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 8),
      alignment: Alignment.centerLeft,
      child: TextFormField(
        initialValue: '${v ?? 0}',
        keyboardType: TextInputType.number,
        style: const TextStyle(fontSize: Zm5Text.bodySm),
        decoration: const InputDecoration(
          isDense: true,
          border: InputBorder.none,
          enabledBorder: InputBorder.none,
          focusedBorder: InputBorder.none,
          contentPadding: EdgeInsets.zero,
        ),
        onChanged: (s) => onChanged(int.tryParse(s.trim()) ?? 0),
      ),
    );
    final boxed = width == null ? field : SizedBox(width: width, child: field);
    return key == null ? boxed : KeyedSubtree(key: key, child: boxed);
  }
}
