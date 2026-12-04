import 'package:flutter/material.dart';

import '../../../domain/magic_weapon.dart';
import '../../../domain/wash.dart';
import '../../theme.dart';
import '../../tokens.dart';
import '../../window_size.dart';
import '../section_header.dart';
import '../zm5_button.dart';
import '../zm5_checkbox.dart';
import '../zm5_icon_button.dart';

/// 法宝详情配置弹窗：当前成长率 / 五行 + 两个可选目标。
///
/// 改动只保存在本弹窗的本地副本里；点「完成」才把新 [WashRule] 返回给主界面。
/// 点取消 / 点外面关掉 = 放弃本次修改。
///
/// 免费洗练**没有保留 / 替换**：回包就是已经生效的新法宝 —— 这句机制说明
/// 放在**任务行标题旁的问号**里（`TaskInfo.hint`），对话框正文不写
/// （用户 2026-10-22）。
///
/// 五行可选数量按**品质**有上限（`MagicweaponEments[quality].num`，
/// 用户 2026-10-22）：选满后未选中的元素置灰，超配的旧配置打开时裁剪。
Future<WashRule?> showMagicWeaponWashRuleDialog(
  BuildContext context, {
  required OwnedMagicWeapon weapon,
  required WashRule rule,
  required Object? magicTable,
  required Object? ementsTable,
}) => showDialog<WashRule>(
  context: context,
  builder: (c) => _MagicWeaponWashRuleDialog(
    weapon: weapon,
    initial: rule,
    magicTable: magicTable,
    ementsTable: ementsTable,
  ),
);

class _MagicWeaponWashRuleDialog extends StatefulWidget {
  const _MagicWeaponWashRuleDialog({
    required this.weapon,
    required this.initial,
    required this.magicTable,
    required this.ementsTable,
  });

  final OwnedMagicWeapon weapon;
  final WashRule initial;
  final Object? magicTable;
  final Object? ementsTable;

  @override
  State<_MagicWeaponWashRuleDialog> createState() =>
      _MagicWeaponWashRuleDialogState();
}

class _MagicWeaponWashRuleDialogState
    extends State<_MagicWeaponWashRuleDialog> {
  late WashRule _rule;
  late final TextEditingController _growthCtl = TextEditingController(
    text: '${widget.initial.growthMin}',
  );

  @override
  void initState() {
    super.initState();
    // 打开时先把超过品质上限的旧五行配置裁剪掉（洗不出来的目标留着没用）。
    final cap = _cap;
    var rule = widget.initial;
    if (cap != null && rule.fiveElements.length > cap) {
      rule = rule.copyWith(
        fiveElements: rule.fiveElements.take(cap).toList(growable: false),
      );
    }
    _rule = rule;
  }

  @override
  void dispose() {
    _growthCtl.dispose();
    super.dispose();
  }

  OwnedMagicWeapon get w => widget.weapon;

  ({int min, int max})? get _range =>
      growthRangeOf(magicWeaponRowOf(widget.magicTable, w.id));

  /// 这件法宝按品质最多可洗出的五行数量；null = 无上限（表读不到）。
  int? get _cap =>
      fiveElementCapOf(magicWeaponRowOf(widget.magicTable, w.id), widget.ementsTable);

  String get _name => w.name.isNotEmpty
      ? w.name
      : (magicWeaponRowOf(widget.magicTable, w.id)?['name']?.toString() ??
            w.id);

  String get _currentGrowth {
    final r = _range;
    return r == null
        ? '当前成长率 ${w.growthRate}（范围未知）'
        : '当前成长率 ${w.growthRate}（${r.min}~${r.max}）';
  }

  String get _currentFive {
    final cap = _cap;
    final note = cap == null ? '' : '（最多可洗出 $cap 个）';
    return '当前五行：${w.fiveText}$note';
  }

  /// 保存前的人话校验；null = 可以保存。
  String? get _error {
    if (!_rule.checkGrowth && !_rule.checkFive) {
      return '至少勾选成长率或五行其中一项';
    }
    if (_rule.checkFive && _rule.fiveElements.isEmpty) {
      return '勾选五行后至少选择一个元素';
    }
    final cap = _cap;
    if (_rule.checkFive && cap != null && _rule.fiveElements.length > cap) {
      return '五行最多选 $cap 个（品质上限）';
    }
    final r = _range;
    if (_rule.checkGrowth &&
        r != null &&
        (_rule.growthMin < r.min || _rule.growthMin > r.max)) {
      return '成长率要在 ${r.min}~${r.max} 之间';
    }
    return null;
  }

  void _toggleGrowth(bool? on) {
    final next = on ?? false;
    var growthMin = _rule.growthMin;
    final r = _range;
    if (next && r != null && (growthMin < r.min || growthMin > r.max)) {
      growthMin = r.min;
      _growthCtl.text = '$growthMin';
    }
    setState(
      () => _rule = _rule.copyWith(checkGrowth: next, growthMin: growthMin),
    );
  }

  void _setGrowth(String text) {
    final n = int.tryParse(text.trim());
    if (n == null) return;
    setState(() => _rule = _rule.copyWith(growthMin: n));
  }

  void _toggleFive(bool? on) {
    setState(() => _rule = _rule.copyWith(checkFive: on ?? false));
  }

  void _toggleElement(int element) {
    final set = <int>{..._rule.fiveElements};
    if (!set.remove(element)) set.add(element);
    final sorted = set.toList()..sort();
    setState(() => _rule = _rule.copyWith(fiveElements: sorted));
  }

  void _commitGrowth() {
    final n = int.tryParse(_growthCtl.text.trim());
    if (n == null) {
      _growthCtl.text = '${_rule.growthMin}';
      return;
    }
    if (n != _rule.growthMin) {
      setState(() => _rule = _rule.copyWith(growthMin: n));
    }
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
          maxWidth: compact ? size.width - 24 : 520,
          maxHeight: size.height * (compact ? 0.88 : 0.78),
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
                  Gaps.sm,
                  Gaps.md,
                  Gaps.sm,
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
          // 等级直接跟在法宝名后面，不再单独占一行小字（用户 2026-10-22）。
          child: Text(
            '配置 · $_name Lv.${w.level}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
        zm5IconButton(
          key: const ValueKey<String>('magic-rule-close'),
          tooltip: '关闭（放弃本次修改）',
          icon: Icons.close,
          onPressed: () => Navigator.of(context).pop(),
        ),
      ],
    ),
  );

  List<Widget> _body(BuildContext context) {
    final range = _range;
    return <Widget>[
      SectionHeader('当前属性', rule: true),
      const SizedBox(height: Gaps.xs),
      Text(_currentGrowth, style: const TextStyle(fontSize: Zm5Text.bodySm)),
      const SizedBox(height: 2),
      Text(_currentFive, style: const TextStyle(fontSize: Zm5Text.bodySm)),
      const SizedBox(height: Gaps.md),
      SectionHeader('达标条件（勾选的才判断）', rule: true),
      const SizedBox(height: Gaps.xs),
      // 成长率：勾选后才判断，严格大于输入值。
      Row(
        children: <Widget>[
          Zm5Checkbox(
            checkboxKey: const ValueKey<String>('magic-growth-check'),
            value: _rule.checkGrowth,
            onChanged: _toggleGrowth,
          ),
          const SizedBox(width: 2),
          const Text('成长率 >', style: TextStyle(fontSize: Zm5Text.bodySm)),
          const SizedBox(width: Gaps.xs),
          SizedBox(
            width: 76,
            child: TextField(
              key: const ValueKey<String>('magic-growth-min'),
              controller: _growthCtl,
              enabled: _rule.checkGrowth,
              keyboardType: TextInputType.number,
              style: const TextStyle(fontSize: Zm5Text.bodySm),
              decoration: InputDecoration(
                isDense: true,
                hintText: range == null ? '门槛' : '${range.min}~${range.max}',
                filled: true,
                fillColor: Theme.of(context).colorScheme.surface,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 6,
                  vertical: 7,
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(Radii.field),
                ),
              ),
              onChanged: _setGrowth,
              onSubmitted: (_) => _commitGrowth(),
              onEditingComplete: _commitGrowth,
              onTapOutside: (_) => _commitGrowth(),
            ),
          ),
          const SizedBox(width: Gaps.xs),
          Expanded(
            child: Text(
              range == null ? '范围未知' : '${range.min}~${range.max}',
              style: TextStyle(
                fontSize: Zm5Text.captionSm,
                color: context.zc.muted,
              ),
            ),
          ),
        ],
      ),
      const SizedBox(height: Gaps.sm),
      // 五行：勾选后才判断，可多选，但不超过品质上限。
      Row(
        children: <Widget>[
          Zm5Checkbox(
            checkboxKey: const ValueKey<String>('magic-five-check'),
            value: _rule.checkFive,
            onChanged: _toggleFive,
          ),
          const SizedBox(width: 2),
          const Text('五行包含', style: TextStyle(fontSize: Zm5Text.bodySm)),
          const SizedBox(width: Gaps.xs),
          Expanded(
            child: Text(
              _cap == null ? '可多选，全部包含才算达标' : '最多选 $_cap 个，全部包含才算达标',
              style: TextStyle(
                fontSize: Zm5Text.captionSm,
                color: context.zc.muted,
              ),
            ),
          ),
        ],
      ),
      const SizedBox(height: Gaps.xs),
      Wrap(
        spacing: Gaps.xs,
        runSpacing: Gaps.xs,
        children: <Widget>[
          for (var i = 1; i <= 5; i++)
            FilterChip(
              key: ValueKey<String>('magic-five-$i'),
              label: Text(kFiveElementNames[i]),
              selected: _rule.fiveElements.contains(i),
              // 选满品质上限后，未选中的置灰（已选的还能点掉）。
              onSelected: _rule.checkFive && (_cap == null || !_atCap(i))
                  ? (_) => _toggleElement(i)
                  : null,
            ),
        ],
      ),
      if (_error != null) ...<Widget>[
        const SizedBox(height: Gaps.sm),
        Text(
          _error!,
          style: TextStyle(fontSize: Zm5Text.caption, color: context.zc.danger),
        ),
      ],
    ];
  }

  /// 再勾第 [element] 个会不会超过品质上限（已选中的不拦，允许取消）。
  bool _atCap(int element) {
    final cap = _cap;
    if (cap == null) return false;
    if (_rule.fiveElements.contains(element)) return false;
    return _rule.fiveElements.length >= cap;
  }

  Widget _footer(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(Gaps.md, Gaps.xs, Gaps.md, Gaps.sm),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.end,
      children: <Widget>[
        Zm5Button(
          key: const ValueKey<String>('magic-rule-cancel'),
          label: '取消',
          kind: Zm5ButtonKind.ghost,
          onPressed: () => Navigator.of(context).pop(),
        ),
        const SizedBox(width: Gaps.sm),
        Zm5Button(
          key: const ValueKey<String>('magic-rule-done'),
          label: '完成',
          kind: Zm5ButtonKind.primary,
          onPressed: _error == null
              ? () {
                  _commitGrowth();
                  Navigator.of(context).pop(_rule);
                }
              : null,
        ),
      ],
    ),
  );
}
