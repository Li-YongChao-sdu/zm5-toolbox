import 'package:flutter/material.dart';

import '../zm5_button.dart';

/// 「新建 / 重命名方案」对话框 —— **controller 由这里持有并在自己的 `dispose()` 里销毁**。
///
/// 与账号页的 `_AccountEditorDialog` 同一个坑：`await showDialog(...)` 的
/// Future 在点按钮那一刻就完成，而关闭过渡还要播约 150ms。这期间
/// `TextField` 仍挂在树上并持有 controller，若在外面立刻 `dispose()` 就会
/// 触发 ①`TextEditingController was used after being disposed`
/// ②`_dependents.isEmpty: is not true`
/// ③`Tried to build dirty widget in the wrong build scope` —— ③ 一出
/// element tree 就废了，App 表现为卡死/白屏，只能强杀。
/// 安卓上必现（软键盘收起引起 MediaQuery 变化 → 整树重建）；桌面端只是
/// 少了一条重建路径，并非没有这个洞。
class NewPlanDialog extends StatefulWidget {
  const NewPlanDialog({
    super.key,
    this.title = '新建方案',
    this.initial = '',
    this.okLabel = '创建',
    this.labelText = '方案名',
    this.hintText = '例如：开局号 / 养成型 / 打金号',
  });

  /// 标题（新建 = 「新建方案」；重命名 = 「重命名方案」）。
  final String title;

  /// 初始方案名（重命名时预填当前名）。
  final String initial;

  /// 确认按钮文案（新建 = 「创建」；重命名 = 「保存」）。
  final String okLabel;

  /// 输入框标签（模板命名时换成「模板名」）。
  final String labelText;

  /// 输入框提示。
  final String hintText;

  @override
  State<NewPlanDialog> createState() => _NewPlanDialogState();
}

class _NewPlanDialogState extends State<NewPlanDialog> {
  late final TextEditingController ctl =
      TextEditingController(text: widget.initial);

  @override
  void dispose() {
    ctl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.title),
        content: TextField(
          controller: ctl,
          autofocus: true,
          maxLength: 24,
          decoration: InputDecoration(
            labelText: widget.labelText,
            hintText: widget.hintText,
          ),
        ),
        actions: [
          Zm5Button(
            label: '取消',
            kind: Zm5ButtonKind.ghost,
            onPressed: () => Navigator.pop(context),
          ),
          Zm5Button(
            label: widget.okLabel,
            kind: Zm5ButtonKind.primary,
            onPressed: () => Navigator.pop(context, ctl.text.trim()),
          ),
        ],
      );
}
