import 'package:flutter/material.dart';

import '../theme.dart';

/// 按钮的层级（文档：`docs/UI-STYLE.md` §按钮层级与动作顺序）。
enum Zm5ButtonKind {
  /// 主操作：实心种子色 + 白字（对话框「确定 / 运行」、页面「就它了」）。
  primary,

  /// 次操作：透明底 + 细分隔色描边，和输入框 / 下拉框同形（「材料处理…」这类入口）。
  secondary,

  /// 轻强调：淡种子色底 + 种子色字（原 `FilledButton.tonal` 的位置：应用到范围等）。
  tonal,

  /// 纯文字动作：无底无框、弱化字色（「取消」、行内次要动作）。
  ghost,

  /// 破坏性主操作：实心危险色 + 白字（删除 / 出售确认）。
  danger,

  /// 破坏性次操作：透明底 + 危险色描边 / 文字（表格里的「铲除」等）。
  dangerOutline,
}

/// **全程序统一的紧凑按钮**（文档：`docs/UI-STYLE.md` §5）。
///
/// 为什么不用 Material 默认按钮：M3 的 `FilledButton` / `TextButton` 默认
/// 最小高度 40、左右内边距 24、胶囊圆角；和本项目「纤细紧凑」的字段
/// （32 高 / 8 圆角 / 细分隔色描边）摆在一起像两套 UI。
///
/// 统一口径（改风格改这里，不要就地覆写调用处）：
/// * **高 30**（`Rows.tabRow`，与标签行 / 搜索行同高）；
/// * 圆角 `Radii.field`（8），与输入框 / 下拉框一致；
/// * 字号 `Zm5Text.body`（13），左右内边距 12；
/// * 前置图标 15（与输入框里的装饰图标同档），图标与文字间距 5。
///
/// 内部仍是 `TextButton`：点击涟漪、键盘焦点、禁用态、语义都由 Flutter
/// 提供，调用处拿到的也是标准按钮（测试可以照常按文字 / Key 找）。
class Zm5Button extends StatelessWidget {
  const Zm5Button({
    super.key,
    this.label,
    this.child,
    this.onPressed,
    this.kind = Zm5ButtonKind.secondary,
    this.icon,
    this.height = 30,
  }) : assert(label != null || child != null, 'label 与 child 至少给一个');

  /// 按钮文字（单行，超宽省略）。
  final String? label;

  /// 自定义内容（如加载圈）；给了就用它替代 [label] + [icon]。
  final Widget? child;

  /// null = 置灰（禁用）。原因请放在按钮旁的文字或 `Tooltip` 里，别只给灰按钮。
  final VoidCallback? onPressed;

  final Zm5ButtonKind kind;

  /// 前置图标（`size: 15`）；不给则只有文字。
  final IconData? icon;

  /// 按钮高度（默认 30，即 `Rows.tabRow`）。
  final double height;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final zc = context.zc;
    // 按钮文字基于主题的 labelLarge 再改字号 / 字重 —— 不要直接 new 一个
    // 裸 TextStyle：`ButtonStyle.textStyle` 会**替换** Material 的默认文字样式，
    // 裸样式会丢掉 fontFamilyFallback，Windows 上中文就退回系统逐字回退
    // （用户 2026-11-09：「材料处理」的「处」明显比其它字粗）。
    final baseText =
        Theme.of(context).textTheme.labelLarge ?? const TextStyle();
    // 实心档的底色；描边 / 文字档为 null（底色透明）。
    final fill = switch (kind) {
      Zm5ButtonKind.primary => kSeedColor,
      Zm5ButtonKind.danger => zc.danger,
      Zm5ButtonKind.tonal => scheme.primary,
      Zm5ButtonKind.secondary ||
      Zm5ButtonKind.ghost ||
      Zm5ButtonKind.dangerOutline => null,
    };
    // 只有主操作 / 危险操作走「薄玻璃」实心底；tonal 是淡色底，不套渐变。
    final solid = kind == Zm5ButtonKind.primary || kind == Zm5ButtonKind.danger;
    final style = ButtonStyle(
      // 高度由外层 SizedBox 坐实（M3 的 visualDensity 会把 minimumSize 再压 8，
      // 只给 minimumSize 得到的是 22 而不是 30）。
      minimumSize: const WidgetStatePropertyAll(Size(48, 0)),
      padding: const WidgetStatePropertyAll(
        EdgeInsets.symmetric(horizontal: 12),
      ),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      visualDensity: VisualDensity.compact,
      animationDuration: const Duration(milliseconds: 120),
      shape: WidgetStatePropertyAll(
        RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Radii.field),
        ),
      ),
      // 实心档的底由按钮**下方**的半透明渐变现（见 [_glassSurface]）；
      // 这里保持透明，水波涟漪才能透到渐变上。
      backgroundColor: WidgetStateProperty.resolveWith((states) {
        if (solid) return Colors.transparent;
        final disabled = states.contains(WidgetState.disabled);
        if (kind == Zm5ButtonKind.tonal) {
          return scheme.primary.withValues(alpha: disabled ? 0.06 : 0.14);
        }
        if (kind == Zm5ButtonKind.secondary) {
          // 次操作：一层几乎看不出的半透明底，像薄玻璃而不是实心块。
          return scheme.onSurface.withValues(alpha: disabled ? 0.025 : 0.04);
        }
        return Colors.transparent;
      }),
      foregroundColor: WidgetStateProperty.resolveWith((states) {
        final disabled = states.contains(WidgetState.disabled);
        if (solid) {
          return disabled
              ? Zm5Ink.onDark.withValues(alpha: 0.7)
              : Zm5Ink.onDark;
        }
        if (disabled) return zc.muted.withValues(alpha: 0.6);
        if (kind == Zm5ButtonKind.tonal) return scheme.primary;
        if (kind == Zm5ButtonKind.dangerOutline) return zc.danger;
        return kind == Zm5ButtonKind.ghost ? zc.muted : scheme.onSurface;
      }),
      // 次操作：一条细细的半透明框，和下拉框 / 输入框同一个形状语言。
      side: WidgetStateProperty.resolveWith((states) {
        if (kind == Zm5ButtonKind.tonal) {
          return BorderSide(
            color: scheme.primary.withValues(
              alpha: states.contains(WidgetState.disabled) ? 0.12 : 0.28,
            ),
          );
        }
        if (kind == Zm5ButtonKind.dangerOutline) {
          return BorderSide(
            color: zc.danger.withValues(
              alpha: states.contains(WidgetState.disabled) ? 0.18 : 0.45,
            ),
          );
        }
        if (kind != Zm5ButtonKind.secondary) return BorderSide.none;
        if (states.contains(WidgetState.focused)) {
          return const BorderSide(color: kSeedColor);
        }
        return BorderSide(
          color: Theme.of(context).dividerColor.withValues(alpha: 0.9),
        );
      }),
      overlayColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.disabled)) return null;
        final tint = solid
            ? Zm5Ink.onDark
            : kind == Zm5ButtonKind.tonal
            ? scheme.primary
            : kind == Zm5ButtonKind.dangerOutline
            ? zc.danger
            : scheme.onSurface;
        if (states.contains(WidgetState.pressed)) {
          return tint.withValues(alpha: 0.16);
        }
        if (states.contains(WidgetState.hovered) ||
            states.contains(WidgetState.focused)) {
          return tint.withValues(alpha: 0.08);
        }
        return null;
      }),
      textStyle: WidgetStatePropertyAll(
        baseText.copyWith(
          // 极端兜底：主题没给回退链时，按钮也保证中文走同一条链。
          fontFamilyFallback: baseText.fontFamilyFallback ?? kCjkFontFallback,
          fontSize: Zm5Text.body,
          fontWeight: kind == Zm5ButtonKind.primary
              ? FontWeight.w500
              : FontWeight.w400,
          height: 1.1,
        ),
      ),
    );
    final content =
        child ??
        Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            if (icon != null) ...<Widget>[
              Icon(icon, size: 15),
              const SizedBox(width: 5),
            ],
            Text(label!, maxLines: 1, overflow: TextOverflow.ellipsis),
          ],
        );
    final button = TextButton(
      style: style,
      onPressed: onPressed,
      child: content,
    );
    return SizedBox(
      height: height,
      child: solid ? _glassSurface(fill!, button) : button,
    );
  }

  /// 实心档的「薄玻璃」底：**上浅下深**的半透明渐变 + 一圈很淡的同色光晕。
  ///
  /// 为什么不用纯色：纯色实心块在深色底上像一块贴纸；半透明让背景微微透出来，
  /// 渐变只差 10% 亮度，够有质感又不会抢文字。禁用时整体压到很淡。
  Widget _glassSurface(Color base, Widget button) {
    final enabled = onPressed != null;
    final top = Color.alphaBlend(
      Zm5Ink.onDark.withValues(alpha: 0.16),
      base,
    ).withValues(alpha: enabled ? 0.88 : 0.26);
    final bottom = base.withValues(alpha: enabled ? 0.78 : 0.20);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(Radii.field),
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: <Color>[top, bottom],
        ),
        boxShadow: enabled
            ? <BoxShadow>[
                BoxShadow(
                  color: base.withValues(alpha: 0.16),
                  blurRadius: 10,
                  offset: const Offset(0, 2),
                ),
              ]
            : null,
      ),
      child: button,
    );
  }
}
