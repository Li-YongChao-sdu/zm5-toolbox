import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../bootstrap.dart';
import '../../core/util.dart';
import '../../domain/account.dart';
import '../window_size.dart';
import 'toast.dart';
import 'zm5_button.dart';

/// 添加 / 编辑账号（账号页与日常页共用）——保存落盘后经 `repos.changes`
/// 自动刷新账号列表（F1 单点订阅，见 `AccountsNotifier`）。
Future<void> showAccountEditor(
  BuildContext context,
  WidgetRef ref, {
  Account? existing,
}) async {
  final res = await showDialog<(String, String, String, String)>(
    context: context,
    builder: (c) => _AccountEditorDialog(existing: existing),
  );
  if (res == null) return;
  final (label, username, password, secondPassword) = res;
  // 对话框里已经拦住空账号（用户 2026-10-30：以前在这里静默 `return`，
  // 界面什么都不发生，用户以为加上了）。这里只留一层兜底提示，绝不静默。
  if (username.isEmpty) {
    if (context.mounted) {
      showTopToast(context, '4399 账号不能为空，账号未保存', danger: true);
    }
    return;
  }

  final rt = ref.read(runtimeProvider);
  final a =
      existing ?? Account(id: genId('acc'), label: label, username: username);
  a
    ..label = label
    ..username = username
    ..password = password
    ..secondPassword = secondPassword;
  await rt.accounts.put(a);
}

/// 对话框本体 —— **controller 由这里持有并在自己的 `dispose()` 里销毁**。
///
/// 为什么不能在 `await showDialog(...)` 返回后立刻 `dispose()`：
/// 那个 Future 在**点按钮那一刻**就完成，而对话框的关闭过渡还要播约 150ms。
/// 这期间 `TextField` 仍挂在树上并持有这些 controller，提前销毁会触发
/// ①`TextEditingController was used after being disposed`
/// ②`_dependents.isEmpty: is not true`
/// ③`Tried to build dirty widget in the wrong build scope`
/// ③ 一出 element tree 就废了，App 表现为卡死/白屏，只能强杀。
/// 安卓上必现（软键盘收起引起 MediaQuery 变化 → 整树重建）；桌面端只是
/// 少了一条重建路径，并非没有这个洞。
class _AccountEditorDialog extends StatefulWidget {
  const _AccountEditorDialog({this.existing});

  final Account? existing;

  @override
  State<_AccountEditorDialog> createState() => _AccountEditorDialogState();
}

class _AccountEditorDialogState extends State<_AccountEditorDialog> {
  late final labelCtl =
      TextEditingController(text: widget.existing?.label ?? '');
  late final userCtl =
      TextEditingController(text: widget.existing?.username ?? '');
  late final passCtl =
      TextEditingController(text: widget.existing?.password ?? '');
  late final secondCtl =
      TextEditingController(text: widget.existing?.secondPassword ?? '');

  /// 空账号的红字（null = 不报错）——点「保存」时才出现，改了立刻清掉。
  String? _userError;

  @override
  void dispose() {
    labelCtl.dispose();
    userCtl.dispose();
    passCtl.dispose();
    secondCtl.dispose();
    super.dispose();
  }

  /// 「保存」：**校验在对话框里做**，不通过就不关、就地报错。
  ///
  /// 用户 2026-10-30：以前点保存先关窗、外面再静默 `return`，空账号时
  /// 界面上一点反应都没有，误以为加上了。现在：
  /// * 4399 账号为空 → 输入框下红字，对话框留着；
  /// * 显示名留空 → 自动用账号名（不再拦，也不必让用户重填）。
  void _save() {
    final user = userCtl.text.trim();
    if (user.isEmpty) {
      setState(() => _userError = '请填写 4399 账号');
      return;
    }
    final label = labelCtl.text.trim();
    Navigator.pop(
      context,
      (label.isEmpty ? user : label, user, passCtl.text, secondCtl.text),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.existing == null ? '添加账号' : '编辑账号'),
      // 手机上键盘一弹、四行输入框就可能顶出屏幕：标题 + 内容整体可滚，
      // 按钮固定（桌面窗口够高，保持原来的不可滚形态）。
      scrollable: MediaQuery.sizeOf(context).width < kCompactMaxWidth,
      content: SizedBox(
        width: 380,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: labelCtl,
              decoration: const InputDecoration(labelText: '显示名'),
            ),
            const SizedBox(height: 10),
            TextField(
              key: const Key('account-editor-username'),
              controller: userCtl,
              autofocus: widget.existing == null,
              onChanged: (_) {
                if (_userError != null) setState(() => _userError = null);
              },
              decoration: InputDecoration(
                labelText: '4399 账号',
                errorText: _userError,
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: passCtl,
              obscureText: true,
              decoration: const InputDecoration(
                labelText: '4399 密码',
                helperText: '只存在本机数据目录，日志一律脱敏',
              ),
            ),
            const SizedBox(height: 10),
            // 二级密码 = **游戏内**的二级密码（不是 4399 密码）：出售道具 /
            // 使用物品 / 一键开启这三条路由服务端要它（官方 RequestProxy.as:97），
            // 缺了就回 502。可选 —— 没填就是没填。
            TextField(
              key: const Key('account-editor-second-password'),
              controller: secondCtl,
              obscureText: true,
              decoration: const InputDecoration(
                labelText: '游戏二级密码（可选）',
                helperText: '出售/使用道具要它；不填就没有解锁按钮',
              ),
            ),
          ],
        ),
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
          onPressed: _save,
        ),
      ],
    );
  }
}
