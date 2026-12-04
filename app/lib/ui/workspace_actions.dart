import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../bootstrap.dart';
import '../domain/account.dart';
import 'tokens.dart';
import 'widgets/dialogs.dart';
import 'widgets/toast.dart';
import 'widgets/zm5_button.dart';

/// 登录（P5）：上线长连接 + 读存档列表。**不再弹「选择存档」**。
///
/// 若该账号设了**默认存档**（`Account.defaultSlot`）且该档占用 → 登录后自动
/// 进入该档；否则只把它设为当前账号、不选档，由用户在「账号」页「存档」Tab
/// 点一个档进入（点击即切换）。
///
/// 返回是否登录成功 —— 调用方（账号页）据此决定要不要自动跳到「存档」Tab。
Future<bool> loginAccount(
    BuildContext context, WidgetRef ref, Account a) async {
  final rt = ref.read(runtimeProvider);
  if (rt.toolboxBusy) {
    showTopToast(context, '工具任务执行中，请先停止任务再重新登录');
    return false;
  }
  try {
    final session = await rt.registry.login(a, freshLogin: true);
    await rt.accounts.login(a,
        settings: rt.settings, freshLogin: true, reuse: session);
    if (!context.mounted) return true;

    // 登录后从仓库取最新账号（含刚读到的存档槽）。
    final fresh = rt.repos.account(a.id) ?? a;
    ref.read(workspaceProvider.notifier).setAccount(a.id);

    final idx = fresh.defaultSlot;
    final slot = idx == null ? null : fresh.slotOrNull(idx);
    if (slot != null && slot.occupied && !rt.toolboxBusy) {
      await rt.accounts.enterSlot(a, slot.index,
          session: session,
          save: rt.registry.saveState(a.id),
          tables: rt.gameInfo.table);
      // 进入的档由会话镜像（`SaveState.slot`）记着 —— **不再**写全局工作区。
    } else {
      // 无默认档（或默认档已空）→ 不自动选档；提示去「存档」点一个档。
      if (!context.mounted) return true;
      showTopToast(context, '已登录 —— 在「存档」里点一个档进入');
    }
    return true;
  } on Object catch (e) {
    // 登录链已经在 `AccountLoginFlow.connect` 打进一条结束摘要；这里只负责弹窗。
    if (!context.mounted) return false;
    final f = friendlyAuthError(e);
    await showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(f.title),
        content: SelectableText(f.body, style: const TextStyle(fontSize: Zm5Text.body)),
        actions: [
          Zm5Button(
            label: '好',
            kind: Zm5ButtonKind.primary,
            onPressed: () => Navigator.pop(c),
          ),
        ],
      ),
    );
    return false;
  }
}
