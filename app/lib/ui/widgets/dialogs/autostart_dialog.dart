import 'package:flutter/material.dart';

import '../../../platform/autostart_guide.dart';
import '../../../platform/keep_alive.dart';
import '../../theme.dart';
import '../../tokens.dart';
import '../../window_size.dart';
import '../zm5_button.dart';

/// 首次手机登录后的一次性提示：去系统设置允许「后台启动」。
///
/// 为什么只提示一次：厂商没有读取接口，App 查不到开没开；反复弹只会变成骚扰。
/// 用户点「以后再说」也不再弹 —— 设置页「手机后台」里始终有这一行入口。
Future<void> showAutoStartGuide(
  BuildContext context, {
  required String manufacturer,
}) async {
  final path = autoStartMenuPath(autoStartVendorOf(manufacturer));
  final go = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      scrollable: MediaQuery.sizeOf(c).width < kCompactMaxWidth,
      title: const Text('让后台不再被系统冻结'),
      content: SizedBox(
        width: Density.dialogContentMaxWidth,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              '切到后台或锁屏后，系统可能把本应用冻结、断开网络。'
              '到系统设置里允许它后台启动，就不会再掉线：',
              style: TextStyle(fontSize: Zm5Text.body),
            ),
            const SizedBox(height: Gaps.sm),
            Text(
              path,
              style: TextStyle(fontSize: Zm5Text.caption, color: c.zc.muted),
            ),
          ],
        ),
      ),
      actions: [
        Zm5Button(
          label: '以后再说',
          kind: Zm5ButtonKind.ghost,
          onPressed: () => Navigator.pop(c, false),
        ),
        Zm5Button(
          label: '去开启',
          kind: Zm5ButtonKind.primary,
          onPressed: () => Navigator.pop(c, true),
        ),
      ],
    ),
  );
  if (go == true) await KeepAliveBridge.openAutoStartSettings();
}
