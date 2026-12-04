import 'package:flutter/material.dart';

import '../../../domain/feather.dart';
import '../../../domain/rune.dart';
import '../../../domain/wash.dart';
import '../../theme.dart';
import '../../tokens.dart';
import '../../window_size.dart';
import '../empty_state.dart';
import '../section_header.dart';
import '../tag.dart';
import '../wash/fields.dart';
import '../zm5_button.dart';
import '../zm5_icon_button.dart';

/// 灵符详情配置弹窗：当前词条 / 单条达标条件 / 品质区间。
///
/// 用户 2026-10-22 拍板：达标条件是**单条**「词条 > N」（不可叠加多条）——
/// 官方灵符两个词条之和有上限、两词条间有比例范围，一条「词条 > N」
/// 就足以确定洗练结果。符魂洗练**不支持锁定**（请求体没有 `lock`），
/// 所以这里没有勾选框。
/// 改动只保存在本弹窗的本地副本里；点「完成」才把新 [WashRule] 返回给主界面。
Future<WashRule?> showRuneRuleDialog(
  BuildContext context, {
  required OwnedRune rune,
  required WashRule rule,
  required Object? runeTable,
  required Object? qualityTable,
}) => showDialog<WashRule>(
  context: context,
  builder: (c) => _RuneRuleDialog(
    rune: rune,
    initial: rule,
    runeTable: runeTable,
    qualityTable: qualityTable,
  ),
);

class _RuneRuleDialog extends StatefulWidget {
  const _RuneRuleDialog({
    required this.rune,
    required this.initial,
    required this.runeTable,
    required this.qualityTable,
  });

  final OwnedRune rune;
  final WashRule initial;
  final Object? runeTable;
  final Object? qualityTable;

  @override
  State<_RuneRuleDialog> createState() => _RuneRuleDialogState();
}

class _RuneRuleDialogState extends State<_RuneRuleDialog> {
  late String _attr;
  late int _min;

  @override
  void initState() {
    super.initState();
    final rule = widget.initial;
    final keys = _attrKeys;
    if (rule.runeAttr.isNotEmpty) {
      _attr = rule.runeAttr;
      _min = rule.runeMin;
    } else {
      // 没配过：默认第一条可洗词条，门槛取它的当前值（「洗得比现在高」）。
      _attr = keys.isNotEmpty ? keys.first : '';
      _min = _attr.isEmpty ? 0 : widget.rune.attrValue(_attr);
    }
  }

  OwnedRune get r => widget.rune;
  Object? get _row => runeRowOf(widget.runeTable, r.id);

  List<String> get _attrKeys => runeAttrKeysOf(_row, r.attrs);

  ({int min, int max})? get _range => washRangeOf(_row, _attr);

  void _changeAttr(String attr) {
    setState(() {
      _attr = attr;
      // 换词条时门槛跟着换成它的当前值，免得还按旧词条的门槛洗。
      _min = r.attrValue(attr);
    });
  }

  /// 点品质小条 = 门槛设到「这一档起点 − 1」（严格大于 → 至少落在这一档）。
  void _pickQualityMin(int min) {
    setState(() => _min = min - 1);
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
                // 内容少时按内容高度撑开（不再撑满弹窗最大高度留一大片空白）。
                shrinkWrap: true,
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
                '${r.slotLabel} · 词条 ${r.attrs.length} 条',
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
          key: const ValueKey<String>('rune-rule-close'),
          tooltip: '关闭（放弃本次修改）',
          icon: Icons.close,
          onPressed: () => Navigator.of(context).pop(),
        ),
      ],
    ),
  );

  String _nameOf() {
    if (r.name.isNotEmpty) return r.name;
    final name = '${runeRowOf(widget.runeTable, r.id)?['name'] ?? ''}';
    return name.isNotEmpty ? name : r.id;
  }

  List<Widget> _body(BuildContext context) {
    final attrs = <String>[
      for (final a in kFeatherAttrs)
        if (r.attrs[a] != null) a,
    ];
    return <Widget>[
      const SectionHeader('当前词条', rule: true),
      const SizedBox(height: Gaps.xs),
      if (attrs.isEmpty)
        const EmptyState(message: '没有读到当前词条', icon: Icons.info_outline)
      else
        for (var i = 0; i < attrs.length; i += 2)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Row(
              children: <Widget>[
                Expanded(child: _attrCell(context, attrs[i])),
                const SizedBox(width: Gaps.md),
                Expanded(
                  child: i + 1 < attrs.length
                      ? _attrCell(context, attrs[i + 1])
                      : const SizedBox.shrink(),
                ),
              ],
            ),
          ),
      const SizedBox(height: Gaps.md),
      const SectionHeader('达标条件（满足才替换）', rule: true),
      const SizedBox(height: Gaps.xs),
      if (_attrKeys.isEmpty)
        const EmptyState(
          message: '这根灵符没有可配置的词条',
          icon: Icons.info_outline,
        )
      else
        _keepCard(context),
    ];
  }

  Widget _attrCell(BuildContext context, String attr) {
    final value = r.attrValue(attr);
    final tier = qualityTierOf(widget.qualityTable, attr, value);
    return Row(
      key: ValueKey<String>('rune-attr-$attr'),
      children: <Widget>[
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

  /// 单条条件一行：词条下拉 + 「大于」 + 门槛；下面是品质快捷档。
  Widget _keepCard(BuildContext context) {
    final current = r.attrs[_attr];
    final range = _range;
    return Container(
      key: const ValueKey<String>('rune-keep-0'),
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
                  key: ValueKey<String>('rune-keep-0-attr-$_attr'),
                  value: _attr,
                  items: _attrKeys,
                  onChanged: _changeAttr,
                ),
              ),
              const SizedBox(width: Gaps.sm),
              const Text('大于', style: TextStyle(fontSize: Zm5Text.bodySm)),
              const SizedBox(width: Gaps.xs),
              SizedBox(
                width: 64,
                child: WashKeepIntField(
                  fieldKey: const ValueKey<String>('rune-keep-0-min'),
                  value: _min,
                  hint: '门槛',
                  onCommit: (v) => setState(() => _min = v),
                ),
              ),
              const SizedBox(width: Gaps.sm),
              Expanded(
                child: Text(
                  range == null ? '范围未知' : '范围 ${range.min}~${range.max}',
                  style: TextStyle(
                    fontSize: Zm5Text.captionSm,
                    color: context.zc.muted,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          _qualityBands(context, current),
        ],
      ),
    );
  }

  Widget _qualityBands(BuildContext context, int? current) {
    final bands = washQualityBandsOf(_row, _attr, widget.qualityTable);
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
            key: ValueKey<String>('rune-keep-0-q${band.tier}'),
            style: TextButton.styleFrom(
              visualDensity: VisualDensity.compact,
              minimumSize: const Size(0, 24),
              padding: const EdgeInsets.symmetric(horizontal: 5),
              foregroundColor: context.zc.quality(band.tier),
            ),
            // 严格大于：门槛 = 档位起点 − 1，效果就是「至少这一档」。
            onPressed: () => _pickQualityMin(band.min),
            child: Text(
              '${qualityTierName(band.tier)} ${band.min}~${band.max}',
              style: const TextStyle(fontSize: Zm5Text.captionSm),
            ),
          ),
        if (current != null)
          TextButton(
            key: const ValueKey<String>('rune-keep-0-current'),
            style: TextButton.styleFrom(
              visualDensity: VisualDensity.compact,
              minimumSize: const Size(0, 24),
              padding: const EdgeInsets.symmetric(horizontal: 5),
            ),
            onPressed: () => _pickQualityMin(current),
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
          key: const ValueKey<String>('rune-rule-cancel'),
          label: '取消',
          kind: Zm5ButtonKind.ghost,
          onPressed: () => Navigator.of(context).pop(),
        ),
        const SizedBox(width: Gaps.sm),
        Zm5Button(
          key: const ValueKey<String>('rune-rule-done'),
          label: '完成',
          kind: Zm5ButtonKind.primary,
          onPressed: _attrKeys.isEmpty
              ? null
              : () => Navigator.of(context).pop(
                  widget.initial.copyWith(
                    runeAttr: _attr,
                    runeMin: _min,
                    keep: const <WashKeep>[],
                  ),
                ),
        ),
      ],
    ),
  );
}
