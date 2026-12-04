import 'package:flutter/material.dart';

import '../../core/logger.dart';
import '../../domain/account.dart';
import '../theme.dart';

/// 状态徽章（账号状态 / 步骤成败）。
///
/// 与小标签 `Zm5Tag` 是**同一家族的两种**：尺寸口径一致（圆角 `Radii.chip`、
/// 10.5px 字、内边距 6×1），状态徽章多一条同色描边、更醒目 ——
/// 用在「这个对象现在是什么状态」上（在线 / 有存档 / 未探测）。
class StatusBadge extends StatelessWidget {
  const StatusBadge({super.key, required this.text, required this.color});

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.15),
          borderRadius: BorderRadius.circular(Radii.chip),
          border: Border.all(color: color.withValues(alpha: 0.5)),
        ),
        child: Text(
          text,
          style: TextStyle(fontSize: 10.5, color: color),
        ),
      );
}

/// 凭据登录态颜色（登录态徽章）。
Color loginStateColor(BuildContext context, LoginState s) => switch (s) {
      LoginState.none => context.zc.muted,
      LoginState.loggingIn => context.zc.info,
      LoginState.ok => context.zc.ok,
      LoginState.failed => context.zc.fail,
    };

/// 日志级别对应的颜色。
Color logLevelColor(BuildContext context, LogLevel l) => switch (l) {
      LogLevel.debug => context.zc.muted,
      LogLevel.info => context.zc.info,
      LogLevel.warn => context.zc.warn,
      LogLevel.error => context.zc.fail,
    };

/// 执行记录里一行的结果徽章由 `StatusBadge` 直接构造（无独立子类）。
