import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../tokens.dart';
import '../zm5_button.dart';

/// 自动识别失败、又没有浏览器登录窗口时的手动兜底（安卓等）。
Future<String?> showCaptchaPrompt(
  BuildContext context,
  Uint8List image,
  String? hint,
) {
  final controller = TextEditingController();
  return showDialog<String>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text('需要验证码'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (hint != null && hint.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: Gaps.sm),
              child: Text(hint,
                  style: const TextStyle(fontSize: Zm5Text.caption)),
            ),
          Center(
            child: Image.memory(
              image,
              height: 64,
              fit: BoxFit.contain,
              filterQuality: FilterQuality.none,
            ),
          ),
          const SizedBox(height: Gaps.sm),
          TextField(
            controller: controller,
            autofocus: true,
            maxLength: 6,
            textCapitalization: TextCapitalization.none,
            decoration: const InputDecoration(
              labelText: '验证码',
              counterText: '',
            ),
            onSubmitted: (value) => Navigator.pop(dialogContext, value),
          ),
        ],
      ),
      actions: [
        Zm5Button(
          label: '取消',
          kind: Zm5ButtonKind.ghost,
          onPressed: () => Navigator.pop(dialogContext),
        ),
        Zm5Button(
          label: '确定',
          kind: Zm5ButtonKind.primary,
          onPressed: () => Navigator.pop(dialogContext, controller.text),
        ),
      ],
    ),
  ).whenComplete(controller.dispose);
}
