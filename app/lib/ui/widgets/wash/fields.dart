import 'package:flutter/material.dart';

import '../../../domain/wash_attrs.dart';
import '../../theme.dart';
import '../../tokens.dart';

/// 洗练弹窗的两个「叶子控件」（羽毛 / 灵符 / 阵旗共用，各弹窗的状态机保持独立）。
///
/// 只收字符串 / 数值，不认识羽毛、灵符这些对象 —— 弹窗自己把范围与词条整理好再传进来。
class WashAttrDropdown extends StatelessWidget {
  const WashAttrDropdown({
    super.key,
    required this.value,
    required this.items,
    required this.onChanged,
  });

  final String value;
  final List<String> items;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) => PopupMenuButton<String>(
    tooltip: '',
    padding: EdgeInsets.zero,
    position: PopupMenuPosition.under,
    offset: const Offset(0, 2),
    color: Theme.of(context).colorScheme.surfaceContainerHighest,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(Radii.card),
    ),
    constraints: const BoxConstraints(minWidth: 92, maxWidth: 150),
    onSelected: onChanged,
    itemBuilder: (context) => <PopupMenuEntry<String>>[
      for (final a in items)
        PopupMenuItem<String>(
          value: a,
          height: 30,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: Text(
            featherAttrName(a),
            style: const TextStyle(fontSize: Zm5Text.bodySm),
          ),
        ),
    ],
    child: Container(
      height: 30,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(Radii.field),
        border: Border.all(color: Theme.of(context).dividerColor),
      ),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Text(
              featherAttrName(value),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: Zm5Text.bodySm),
            ),
          ),
          Icon(Icons.keyboard_arrow_down, size: 18, color: context.zc.muted),
        ],
      ),
    ),
  );
}

/// 保留条件的数值输入框：打字时不重建（不丢光标），点完 / 失焦才提交；
/// 品质快捷按钮从外面改值时，`didUpdateWidget` 把新值同步进输入框。
class WashKeepIntField extends StatefulWidget {
  const WashKeepIntField({
    super.key,
    required this.fieldKey,
    required this.value,
    required this.hint,
    required this.onCommit,
  });

  final Key fieldKey;
  final int value;
  final String hint;
  final ValueChanged<int> onCommit;

  @override
  State<WashKeepIntField> createState() => _WashKeepIntFieldState();
}

class _WashKeepIntFieldState extends State<WashKeepIntField> {
  late final TextEditingController _ctl = TextEditingController(
    text: '${widget.value}',
  );

  @override
  void didUpdateWidget(covariant WashKeepIntField oldWidget) {
    super.didUpdateWidget(oldWidget);
    final text = '${widget.value}';
    if (oldWidget.value != widget.value && _ctl.text != text) {
      _ctl.text = text;
    }
  }

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  void _commit() {
    final n = int.tryParse(_ctl.text.trim());
    if (n == null) {
      _ctl.text = '${widget.value}';
      return;
    }
    widget.onCommit(n);
  }

  @override
  Widget build(BuildContext context) => TextFormField(
    key: widget.fieldKey,
    controller: _ctl,
    keyboardType: TextInputType.number,
    style: const TextStyle(fontSize: Zm5Text.body),
    decoration: InputDecoration(
      isDense: true,
      hintText: widget.hint,
      filled: true,
      fillColor: Theme.of(context).colorScheme.surface,
      contentPadding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(Radii.field),
        borderSide: BorderSide(color: Theme.of(context).dividerColor),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(Radii.field),
        borderSide: BorderSide(color: Theme.of(context).dividerColor),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(Radii.field),
        borderSide: BorderSide(color: Theme.of(context).colorScheme.primary),
      ),
    ),
    onFieldSubmitted: (_) => _commit(),
    onEditingComplete: _commit,
    onTapOutside: (_) => _commit(),
  );
}
