import 'package:flutter/material.dart';

import '../../../domain/account.dart';
import '../../theme.dart';
import '../../tokens.dart';
import '../status_badge.dart';
import '../zm5_icon_button.dart';

/// 账号列表里的一行：显示名 + 4399 账号 + 在线状态徽章 + 行内动作
/// （登录 / 退出、二级密码解锁、编辑、删除）。
///
/// 纯展示 + 回调上抛：在线态、二级密码态由页面算好传入（页面的会话内存态来源），
/// 行自己不做任何业务判断。
class AccountRow extends StatelessWidget {
  const AccountRow({
    super.key,
    required this.account,
    required this.selected,
    required this.online,
    required this.hasSecondPassword,
    required this.secondUnlocked,
    required this.busy,
    required this.locked,
    required this.onTap,
    required this.onLogin,
    required this.onLogout,
    required this.onEdit,
    required this.onRemove,
    required this.onToggleSecondPassword,
  });

  final Account account;

  /// 是否为当前选中账号（选中底色）。
  final bool selected;

  /// 是否在线（决定徽章文案与登录 / 退出按钮）。
  final bool online;

  /// 服务端是否说该账号设了二级密码（决定解锁定按钮出现与否）。
  final bool hasSecondPassword;

  /// 二级密码是否已解锁（按钮图标 / 配色）。
  final bool secondUnlocked;

  /// 忙态（登录中 / 执行中）→ 登录 / 退出按钮置灰。
  final bool busy;

  /// 执行中锁定：直接执行 / 账号方案执行正在跑时，切到**别的**账号会打断任务，
  /// 这一行的「点选即切换」应禁用（当前账号那一行不锁，仍可展开详情）。
  final bool locked;

  final VoidCallback onTap;
  final VoidCallback onLogin;
  final VoidCallback onLogout;
  final VoidCallback onEdit;
  final VoidCallback onRemove;
  final VoidCallback onToggleSecondPassword;

  /// 状态徽章只回答「现在连没连上」：**绿色只给在线**。
  ///
  /// 凭据态 `ok` 在掉线后仍然有效，但连接已经没了 —— 继续显示绿色「已登录」会让
  /// 用户点进存档看到空列表时以为存档丢了（用户反馈）。凭据细节去账号信息页看。
  Widget _statusBadge(BuildContext context) {
    if (online) {
      return StatusBadge(text: '在线', color: context.zc.ok);
    }
    final (String text, Color color, String? tip) =
        switch (account.loginState) {
      LoginState.loggingIn => ('登录中', context.zc.info, null),
      LoginState.failed => (
          '登录失败',
          context.zc.fail,
          account.loginMessage.isEmpty ? null : account.loginMessage,
        ),
      LoginState.ok => ('离线', context.zc.muted, '连接已断开，点右侧登录重连'),
      LoginState.none => ('未登录', context.zc.muted, null),
    };
    final badge = StatusBadge(text: text, color: color);
    return tip == null ? badge : Tooltip(message: tip, child: badge);
  }

  @override
  Widget build(BuildContext context) {
    // 执行中锁定：非当前账号这一行不可点选切换（当前账号那一行仍可展开详情）。
    final disabled = locked && !selected;
    final row = InkWell(
      // 窄屏：点一下既选中、又进详情（list-detail 的标准手势）；
      // 宽屏：只选中，两栏并排所以不需要「进入」这一步。
      onTap: disabled ? null : onTap,
      child: Container(
        color: selected ? context.zc.info.withValues(alpha: 0.14) : null,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        child: SizedBox(
          height: 44,
          child: Row(children: [
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(account.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 13.5, fontWeight: FontWeight.w500)),
                  Text(
                    account.username,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style:
                        TextStyle(fontSize: Zm5Text.micro, color: context.zc.muted),
                  ),
                ],
              ),
            ),
            _statusBadge(context),
            const SizedBox(width: Gaps.xs),
            // 账号操作放在列表项上（右上角不再有按钮）。并排图标按钮的
            // 间距统一走 `Gaps.iconGroup`（不各写各的数字）。
            zm5IconButton(
              tooltip: online ? '退出登录' : '登录',
              icon: online ? Icons.logout : Icons.login,
              // 绿色只留给「在线」徽章：退出图标保持中性，避免多出一个绿色状态。
              onPressed: busy ? null : (online ? onLogout : onLogin),
            ),
            if (hasSecondPassword) ...[
              const SizedBox(width: Gaps.iconGroup),
              zm5IconButton(
                key: ValueKey<String>('account-second-pwd-${account.id}'),
                tooltip:
                    secondUnlocked ? '二级密码：已解锁（点上锁）' : '二级密码：上锁（点解锁）',
                icon: secondUnlocked ? Icons.lock_open : Icons.lock_outline,
                // 解锁是「就绪」而非「在线」，用蓝色区分，不和在线抢绿色。
                color: secondUnlocked ? context.zc.info : context.zc.muted,
                onPressed: onToggleSecondPassword,
              ),
            ],
            const SizedBox(width: Gaps.iconGroup),
            zm5IconButton(
              tooltip: '编辑',
              icon: Zm5Icons.rename,
              onPressed: onEdit,
            ),
            const SizedBox(width: Gaps.iconGroup),
            zm5IconButton(
              tooltip: '删除',
              icon: Icons.delete_outline,
              color: context.zc.danger,
              onPressed: onRemove,
            ),
          ]),
        ),
      ),
    );
    // 锁定时给个解释：为什么这一行点不动（UI-STYLE §4「置灰必须说明原因」）。
    if (disabled) {
      return Tooltip(message: '执行中，无法切换到其他账号', child: row);
    }
    return row;
  }
}
