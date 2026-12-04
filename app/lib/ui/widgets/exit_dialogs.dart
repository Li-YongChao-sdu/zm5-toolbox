import 'package:flutter/material.dart';

import '../../bootstrap.dart';
import '../../core/exit.dart';
import '../../domain/account.dart';
import '../../services/background_service.dart';
import '../nav.dart';
import '../theme.dart';
import '../window_size.dart';
import 'zm5_button.dart';

/// 关闭程序 / 退出登录前的提示（**总是**给用户一次反悔机会）。
///
/// 2026-11-09 起只提示**后台任务**（`AppRuntime.exitGuard` 只读后台状态），
/// 不再列当前方案里的「未完成任务」。这里只负责弹窗与返回值；不自己判断业务。
Future<AppCloseAction> requestAppExit(
  AppRuntime rt, {
  bool canTray = false,
}) async {
  final ctx = rootNavKey.currentContext;
  // 还没有界面（启动早期 / 无窗口）时没有可提示的对象，直接放行。
  if (ctx == null) return AppCloseAction.exit;

  final work = rt.exitGuard.forClose();
  final hasBackground = work.backgroundJobs.isNotEmpty;

  final action = await showDialog<AppCloseAction>(
    context: ctx,
    builder: (c) => AlertDialog(
      // 手机：清单较长时整体可滚，按钮固定。
      scrollable: MediaQuery.sizeOf(c).width < kCompactMaxWidth,
      title: const Text('关闭程序'),
      content: SizedBox(
        width: Density.dialogContentMaxWidth,
        child: hasBackground
            ? Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    '有后台任务正在执行：',
                    style: TextStyle(fontSize: Zm5Text.body),
                  ),
                  const SizedBox(height: Gaps.sm),
                  Text(
                    work.summary,
                    style: const TextStyle(fontSize: Zm5Text.body),
                  ),
                ],
              )
            : const Text('确定关闭程序？', style: TextStyle(fontSize: Zm5Text.body)),
      ),
      actions: [
        Zm5Button(
          key: const ValueKey<String>('exit-dialog-cancel'),
          label: '取消',
          kind: Zm5ButtonKind.ghost,
          onPressed: () => Navigator.pop(c, AppCloseAction.cancel),
        ),
        if (hasBackground && canTray)
          Zm5Button(
            key: const ValueKey<String>('exit-dialog-tray'),
            label: '最小化到托盘',
            kind: Zm5ButtonKind.ghost,
            onPressed: () => Navigator.pop(c, AppCloseAction.tray),
          ),
        Zm5Button(
          key: const ValueKey<String>('exit-dialog-exit'),
          label: '确定',
          kind: Zm5ButtonKind.danger,
          onPressed: () => Navigator.pop(c, AppCloseAction.exit),
        ),
      ],
    ),
  );
  return action ?? AppCloseAction.cancel;
}

/// 分类型列出该存档的后台任务：`• 定时：…` / `• 候领：…` / `• 循环：…`。
List<Widget> _slotTaskLines(SlotBackgroundTasks tasks) => <Widget>[
  for (final line in tasks.lines)
    Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Text(
        '• $line',
        style: const TextStyle(fontSize: Zm5Text.bodySm),
      ),
    ),
];

/// 退出登录前的提示：**当前存档有后台任务（定时 / 候领 / 循环）**才打扰用户，
/// 否则直接放行。2026-11-09 起不再列方案里的「未完成任务」。
///
/// 「档N 存在后台任务」是**按当前进入的存档**统计的（`backgroundTasksForSlot`）：
/// 退出账号后该档的后台任务会暂停。
Future<bool> confirmLogout(
  BuildContext context,
  AppRuntime rt,
  Account account,
) async {
  final slot = rt.registry.enteredSlot(account.id);
  final bg = slot == null
      ? const SlotBackgroundTasks()
      : rt.background.backgroundTasksForSlot(account.id, slot);
  // 该存档没有后台任务 → 不打扰，直接放行。
  if (bg.isEmpty) return true;

  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      scrollable: MediaQuery.sizeOf(c).width < kCompactMaxWidth,
      title: Text('档$slot 存在后台任务'),
      content: SizedBox(
        width: Density.dialogContentMaxWidth,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '档$slot 存在 ${bg.total} 个后台任务：',
              style: const TextStyle(fontSize: Zm5Text.body),
            ),
            const SizedBox(height: Gaps.xs),
            ..._slotTaskLines(bg),
            const SizedBox(height: Gaps.sm),
            Text(
              '退出账号后，这些后台任务会暂停。',
              style: TextStyle(
                fontSize: Zm5Text.bodySm,
                color: context.zc.muted,
              ),
            ),
          ],
        ),
      ),
      actions: [
        Zm5Button(
          key: const ValueKey<String>('logout-dialog-cancel'),
          label: '取消',
          kind: Zm5ButtonKind.ghost,
          onPressed: () => Navigator.pop(c, false),
        ),
        Zm5Button(
          key: const ValueKey<String>('logout-dialog-ok'),
          label: '退出登录',
          kind: Zm5ButtonKind.danger,
          onPressed: () => Navigator.pop(c, true),
        ),
      ],
    ),
  );
  return ok ?? false;
}

/// 切换存档前的提示：**当前档**有后台任务时，告知切走后这些任务会暂停。
///
/// 由调用方在「从当前档切到别的档」时先查 `backgroundTasksForSlot`，非空才弹。
Future<bool> confirmLeaveSlot(
  BuildContext context, {
  required int slot,
  required SlotBackgroundTasks tasks,
}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      scrollable: MediaQuery.sizeOf(c).width < kCompactMaxWidth,
      title: Text('档$slot 存在后台任务'),
      content: SizedBox(
        width: Density.dialogContentMaxWidth,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '档$slot 存在 ${tasks.total} 个后台任务：',
              style: const TextStyle(fontSize: Zm5Text.body),
            ),
            const SizedBox(height: Gaps.xs),
            ..._slotTaskLines(tasks),
            const SizedBox(height: Gaps.sm),
            Text(
              '切换到其他存档后，这些后台任务会暂停（只在对应存档激活时执行）。',
              style: TextStyle(
                fontSize: Zm5Text.bodySm,
                color: context.zc.muted,
              ),
            ),
          ],
        ),
      ),
      actions: [
        Zm5Button(
          label: '取消',
          kind: Zm5ButtonKind.ghost,
          onPressed: () => Navigator.pop(c, false),
        ),
        Zm5Button(
          label: '切换存档',
          kind: Zm5ButtonKind.primary,
          onPressed: () => Navigator.pop(c, true),
        ),
      ],
    ),
  );
  return ok ?? false;
}
