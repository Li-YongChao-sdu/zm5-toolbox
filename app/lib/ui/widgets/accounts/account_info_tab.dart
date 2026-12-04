import 'package:flutter/material.dart';

import '../../../domain/account.dart';
import '../../theme.dart';

/// 账号信息 Tab：键值行（显示名 / 4399 账号 / 脱敏密码 / 二级密码状态…）。
///
/// 纯展示：二级密码语义态由页面算好传入（页面持有会话内存态来源）。
class AccountInfoTab extends StatelessWidget {
  const AccountInfoTab({
    super.key,
    required this.account,
    required this.hasSecondPassword,
    required this.secondUnlocked,
  });

  final Account account;

  /// 服务端是否说该账号设了二级密码（未设显示「未设置」）。
  final bool hasSecondPassword;

  /// 二级密码是否已解锁。
  final bool secondUnlocked;

  @override
  Widget build(BuildContext context) {
    final a = account;
    final rows = <(String, String)>[
      ('显示名', a.label),
      ('4399 账号', a.username),
      ('4399 密码', a.password.isEmpty ? '—' : '••••••••'),
      ('游戏二级密码', a.secondPassword.isEmpty ? '—' : '••••••••'),
      ('二级密码状态', hasSecondPassword ? (secondUnlocked ? '已解锁' : '上锁') : '未设置'),
      ('uid', '${a.uid ?? '—'}'),
      ('角色', a.roleName.isEmpty ? '—' : a.roleName),
      ('凭据状态', a.loginState.label),
      ('上次登录', a.lastLoginAt == null ? '—' : _ts(a.lastLoginAt!)),
      ('登录消息', a.loginMessage.isEmpty ? '—' : a.loginMessage),
      ('上次执行', a.lastRunAt == null ? '—' : _ts(a.lastRunAt!)),
      ('存档槽数', '${a.slots.length}'),
    ];
    return ListView(
      padding: const EdgeInsets.all(Gaps.lg),
      children: [
        for (final (k, v) in rows)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              children: [
                SizedBox(
                    width: 110,
                    child: Text(k,
                        style: TextStyle(
                            fontSize: Zm5Text.bodySm, color: context.zc.muted))),
                Expanded(
                    child: SelectableText(v,
                        style: const TextStyle(fontSize: Zm5Text.body))),
              ],
            ),
          ),
        const SizedBox(height: Gaps.sm),
        Text('凭据只存本机数据目录，日志一律脱敏。',
            style: TextStyle(fontSize: Zm5Text.captionSm, color: context.zc.muted)),
      ],
    );
  }
}

String _ts(DateTime t) =>
    '${t.year}-${t.month.toString().padLeft(2, '0')}-'
    '${t.day.toString().padLeft(2, '0')} '
    '${t.hour.toString().padLeft(2, '0')}:'
    '${t.minute.toString().padLeft(2, '0')}';
