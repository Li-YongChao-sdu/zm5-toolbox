import 'package:flutter/material.dart';

import '../../theme.dart';
import '../../window_size.dart';
import '../zm5_button.dart';

/// 删除存档的「四字确认」弹层 —— **控制器归它自己**（`initState` 建、`dispose` 释放）。
///
/// 为什么不做成 `showDialog` + 外部 `TextEditingController`：`showDialog` 返回时弹层
/// 退场动画还在跑，输入框会重建并再读一次控制器 → `A TextEditingController was used
/// after being disposed`（安卓必现崩溃 / 桌面偶发），且外部那份**从来没人释放**。
/// 交给弹层自己的生命周期，两个问题一起消掉。
class ConfirmDeleteDialog extends StatefulWidget {
  const ConfirmDeleteDialog({super.key});

  @override
  State<ConfirmDeleteDialog> createState() => _ConfirmDeleteDialogState();
}

class _ConfirmDeleteDialogState extends State<ConfirmDeleteDialog> {
  final TextEditingController _ctl = TextEditingController();
  var _typed = '';

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('删除存档'),
        // 手机键盘弹出后内容会被顶出屏幕：标题 + 内容整体可滚，按钮固定。
        scrollable: MediaQuery.sizeOf(context).width < kCompactMaxWidth,
        content: SizedBox(
          width: Density.dialogContentMaxWidth,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                '如果你确定要删除此档，请在输入框内输入“确认删除”四个字',
                style: TextStyle(fontSize: Zm5Text.body),
              ),
              const SizedBox(height: Gaps.md),
              TextField(
                controller: _ctl,
                autofocus: true,
                decoration: const InputDecoration(
                  hintText: '确认删除',
                  isDense: true,
                  border: OutlineInputBorder(),
                ),
                onChanged: (v) => setState(() => _typed = v),
              ),
            ],
          ),
        ),
        actions: [
          Zm5Button(
            label: '取消',
            kind: Zm5ButtonKind.ghost,
            onPressed: () => Navigator.pop(context, false),
          ),
          Zm5Button(
            label: '删除',
            kind: Zm5ButtonKind.danger,
            onPressed: _typed == '确认删除'
                ? () => Navigator.pop(context, true)
                : null,
          ),
        ],
      );
}
