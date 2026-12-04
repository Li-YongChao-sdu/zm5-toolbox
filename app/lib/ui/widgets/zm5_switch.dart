import 'package:flutter/material.dart';

import '../theme.dart';
import '../tokens.dart';

/// 开关的视觉尺寸（M3 原生轨道约 52×32，按比例缩到 42×26）。
const double kZm5SwitchWidth = 42;
const double kZm5SwitchHeight = 26;

/// **全程序统一的自定义开关**（文档：`docs/UI-STYLE.md` §14）。
///
/// 为什么不直接用原生 `Switch`：M3 原生开关轨道 52×32、点击区 48 高，
/// 放在本项目 30~34 高的紧凑行里会把行撑高；默认配色也和「薄玻璃」按钮
/// 不是一套。这里保留 `Switch` 本体（点击、键盘、语义、测试都照常），
/// 只换配色并用 [FittedBox] 等比缩到 42×26。
///
/// 配色：关 = 半透明灰轨道 + 细描边；开 = 半透明种子色轨道 + 白拇指；
/// 与 `Zm5Button.primary` 的「薄玻璃」同源，不额外加阴影 / 动画。
class Zm5Switch extends StatelessWidget {
  const Zm5Switch({
    super.key,
    this.switchKey,
    required this.value,
    required this.onChanged,
    this.width = kZm5SwitchWidth,
    this.height = kZm5SwitchHeight,
  });

  /// 挂在内部 `Switch` 上的 Key。
  ///
  /// 为什么不用 `key:`：测试与既有代码按 Key 找的是 `Switch` 本体
  /// （`tester.widget<Switch>(find.byKey(...))`），Key 挂在外层会找不到。
  final Key? switchKey;

  final bool value;

  /// null = 置灰不可点。
  final ValueChanged<bool>? onChanged;

  final double width;
  final double height;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final zc = context.zc;
    return SizedBox(
      width: width,
      height: height,
      child: FittedBox(
        fit: BoxFit.contain,
        child: Switch(
          key: switchKey,
          value: value,
          onChanged: onChanged,
          materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
          thumbColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.disabled)) {
              return zc.muted.withValues(alpha: 0.45);
            }
            if (states.contains(WidgetState.selected)) {
              return Zm5Ink.onDark;
            }
            return zc.muted;
          }),
          trackColor: WidgetStateProperty.resolveWith((states) {
            final selected = states.contains(WidgetState.selected);
            if (states.contains(WidgetState.disabled)) {
              return selected
                  ? kSeedColor.withValues(alpha: 0.22)
                  : scheme.onSurface.withValues(alpha: 0.05);
            }
            return selected
                ? kSeedColor.withValues(alpha: 0.85)
                : scheme.onSurface.withValues(alpha: 0.10);
          }),
          trackOutlineColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.selected)) {
              return kSeedColor.withValues(alpha: 0.45);
            }
            return Theme.of(context).dividerColor.withValues(alpha: 0.9);
          }),
        ),
      ),
    );
  }
}

/// **纤细开关**（文案直接显示在开关里，用户 2026-11-11）。
///
/// 原生 [Zm5Switch] 只画轨道、不带字，短标签开关（扫荡 / 隐藏关 / 高换低…）
/// 还要在旁边再占一段文字。这里做成和 `Zm5Select` 同款的细边框小方块：
/// 高 24、字在中间；选中 = 强调色边框 + 淡底，未选 / 不可点 = 灰字灰框。
class Zm5SlimToggle extends StatelessWidget {
  const Zm5SlimToggle({
    super.key,
    this.switchKey,
    required this.value,
    required this.label,
    this.tooltip,
    this.onChanged,
    this.padHorizontal = 4,
  });

  /// 挂在实际可点控件上的 Key（测试与既有代码按它找开关本体）。
  final Key? switchKey;

  final bool value;
  final String label;

  /// 悬停说明（不可点时就写原因）。
  final String? tooltip;

  /// null = 置灰不可点。
  final VoidCallback? onChanged;

  final double padHorizontal;

  @override
  Widget build(BuildContext context) {
    final zc = context.zc;
    final enabled = onChanged != null;
    final on = value && enabled;
    final button = InkWell(
      key: switchKey,
      onTap: onChanged,
      borderRadius: BorderRadius.circular(Radii.chip),
      child: Container(
        height: 24,
        padding: EdgeInsets.symmetric(horizontal: padHorizontal),
        decoration: BoxDecoration(
          color: on ? zc.info.withValues(alpha: 0.16) : null,
          borderRadius: BorderRadius.circular(Radii.chip),
          border: Border.all(
            color: on
                ? zc.info.withValues(alpha: 0.6)
                : Theme.of(context).dividerColor,
          ),
        ),
        // 文字垂直居中并保持「贴着字的窄方块」：Center 带 widthFactor
        // 才不会在 Row / Column(stretch) 里被拉成一条全宽按钮。
        child: Center(
          widthFactor: 1,
          heightFactor: 1,
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: Zm5Text.captionSm,
              height: 1.1,
              color: !enabled
                  ? zc.muted.withValues(alpha: 0.6)
                  : (on ? zc.info : zc.muted),
              fontWeight: on ? FontWeight.w500 : null,
            ),
          ),
        ),
      ),
    );
    if (tooltip == null) return button;
    return Tooltip(message: tooltip!, child: button);
  }
}

/// **紧凑开关行**：左边标题 / 说明，右边 [Zm5Switch]，整行可点。
///
/// 替代 `SwitchListTile`：原生 tile 内容区高 48~64，和本项目的紧凑行不搭；
/// 这里用 `ListTile(dense: true)` + 自定义开关，排版由调用方给
/// [contentPadding] / [title] / [subtitle]，行为与 `SwitchListTile` 一致
/// （点行 = 切换）。
class Zm5SwitchTile extends StatelessWidget {
  const Zm5SwitchTile({
    super.key,
    required this.value,
    required this.onChanged,
    required this.title,
    this.subtitle,
    this.contentPadding = EdgeInsets.zero,
    this.switchKey,
  });

  final bool value;
  final ValueChanged<bool>? onChanged;
  final Widget title;
  final Widget? subtitle;
  final EdgeInsetsGeometry contentPadding;
  final Key? switchKey;

  @override
  Widget build(BuildContext context) => ListTile(
    dense: true,
    contentPadding: contentPadding,
    title: title,
    subtitle: subtitle,
    trailing: Zm5Switch(
      switchKey: switchKey,
      value: value,
      onChanged: onChanged,
    ),
    onTap: onChanged == null ? null : () => onChanged!(!value),
  );
}
