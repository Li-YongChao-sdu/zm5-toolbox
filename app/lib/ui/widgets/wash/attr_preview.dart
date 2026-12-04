import 'package:flutter/material.dart';

import '../../../domain/wash_attrs.dart';
import '../../theme.dart';
import '../../tokens.dart';

/// 洗练对象的词条紧凑预览（羽毛 / 灵符 / 阵旗共用）。
///
/// * 左栏：每行最多 [perRow] 条（默认 3），超过就换第二行；
/// * 右栏：`singleLine = true`，所有词条排一行，宽度不够时横向滚动。
///
/// 只收 `Map<String, int>`：四种洗练对象的 `attrs` 都是这形状，没必要各写一份。
class WashAttrPreview extends StatelessWidget {
  const WashAttrPreview({
    super.key,
    required this.attrs,
    required this.qualityTable,
    this.perRow = 3,
    this.singleLine = false,
    this.emptyText = '没有读到词条',
  });

  final Map<String, int> attrs;
  final Object? qualityTable;
  final int perRow;
  final bool singleLine;
  final String emptyText;

  @override
  Widget build(BuildContext context) {
    final present = <String>[
      for (final a in kFeatherAttrs)
        if (attrs[a] != null) a,
    ];
    if (present.isEmpty) {
      return Text(
        emptyText,
        style: TextStyle(fontSize: Zm5Text.captionSm, color: context.zc.muted),
      );
    }
    if (singleLine) {
      return SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            for (var i = 0; i < present.length; i++) ...<Widget>[
              if (i > 0)
                Text(
                  ' · ',
                  style: TextStyle(
                    fontSize: Zm5Text.captionSm,
                    color: context.zc.muted,
                  ),
                ),
              _item(context, present[i]),
            ],
          ],
        ),
      );
    }
    final rows = <Widget>[];
    for (var i = 0; i < present.length; i += perRow) {
      final end = (i + perRow).clamp(0, present.length);
      rows.add(
        Row(
          children: <Widget>[
            for (var j = i; j < end; j++)
              Expanded(child: _item(context, present[j])),
            for (var j = end; j < i + perRow; j++)
              const Expanded(child: SizedBox.shrink()),
          ],
        ),
      );
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: rows);
  }

  Widget _item(BuildContext context, String attr) {
    final value = attrs[attr] ?? 0;
    final tier = qualityTierOf(qualityTable, attr, value);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Text(
          '${featherAttrName(attr)} ',
          style: TextStyle(fontSize: Zm5Text.caption, color: context.zc.muted),
        ),
        Text(
          '$value',
          style: TextStyle(
            fontSize: Zm5Text.body,
            fontWeight: FontWeight.w500,
            color: tier == null ? null : context.zc.quality(tier),
          ),
        ),
      ],
    );
  }
}
