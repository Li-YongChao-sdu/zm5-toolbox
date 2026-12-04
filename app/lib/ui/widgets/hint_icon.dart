import 'package:flutter/material.dart';

import '../theme.dart';

/// 标题 / 标签右侧的**问号提示**（共用控件）。
///
/// 用户 2026-10-15：手机上点不到问号 —— 原写法是
/// `Tooltip(message, child: Icon(Icons.help_outline, size: 13))`：触屏上 `Tooltip`
/// **默认只认长按**，而图标只有 13dp、没有点击热区，手指点不中。
///
/// 这里统一成：`triggerMode: TooltipTriggerMode.tap`（点一下即弹出）+ **≥28dp 点击热区**
/// （`SizedBox` 居中包住 13dp 的图标，点击落在整块热区上）。
/// 桌面端鼠标悬停照旧能看（`Tooltip` 本身支持 hover，与 `triggerMode` 无关）。
class HintIcon extends StatelessWidget {
  const HintIcon(this.message, {super.key, this.size = 13, this.color});

  /// 提示全文（`TaskInfo.description` / 参数 hint 等）。
  final String message;

  /// 图标本身的边长；热区固定 [hitSize]，不随它变。
  final double size;

  /// 图标颜色；不给 = 主题的 muted（与旧写法一致）。
  final Color? color;

  /// 点击热区边长（dp）：小于 28 手指点不准。
  static const double hitSize = 28;

  @override
  Widget build(BuildContext context) => Tooltip(
        message: message,
        triggerMode: TooltipTriggerMode.tap,
        child: SizedBox(
          width: hitSize,
          height: hitSize,
          child: Center(
            child: Icon(
              Icons.help_outline,
              size: size,
              color: color ?? context.zc.muted,
            ),
          ),
        ),
      );
}
