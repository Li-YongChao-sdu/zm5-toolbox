import 'package:flutter/material.dart';

import '../zm5_button.dart';

/// 改名对话框：`TextEditingController` 由对话框**自己**持有并在 `dispose` 销毁。
///
/// 不能在 `await showDialog` 返回后立刻 `dispose()` 一个外部创建的 controller ——
/// 安卓上对话框退场重建会用到它，必现卡死/白屏（`account_editor.dart` 同款坑）。
class NameDialog extends StatefulWidget {
  const NameDialog({
    super.key,
    required this.title,
    required this.initial,
  });

  final String title;
  final String initial;

  @override
  State<NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<NameDialog> {
  late final TextEditingController _ctl =
      TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        controller: _ctl,
        autofocus: true,
        decoration: const InputDecoration(labelText: '名称'),
      ),
      actions: [
        Zm5Button(
          label: '取消',
          kind: Zm5ButtonKind.ghost,
          onPressed: () => Navigator.pop(context),
        ),
        Zm5Button(
          label: '保存',
          kind: Zm5ButtonKind.primary,
          onPressed: () => Navigator.pop(context, _ctl.text.trim()),
        ),
      ],
    );
  }
}
