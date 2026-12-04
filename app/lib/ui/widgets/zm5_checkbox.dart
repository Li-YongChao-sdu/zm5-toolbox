import 'package:flutter/material.dart';

import '../theme.dart';
import '../tokens.dart';

/// **全程序统一的多选框**（文档：`docs/UI-STYLE.md` §17）。
///
/// 为什么需要它：原生 `Checkbox` 默认 48 高点击区、方角、M3 默认灰，
/// 和本项目的细边框开关 / 输入框摆在一起像两套控件；十几处调用各写一遍
/// `visualDensity` / `materialTapTargetSize`，尺寸还漂。
///
/// 内部仍是 Flutter `Checkbox`（点击 / 键盘 / 语义 / 测试不变），只统一：
/// 圆角 4、细描边、选中用种子色 + 白勾、紧凑密度。
///
/// Key 一律传 [checkboxKey]（挂在内部 `Checkbox` 上）；测试按 Key 取
/// `Checkbox` 才能拿到值 / `onChanged`。
class Zm5Checkbox extends StatelessWidget {
  const Zm5Checkbox({
    super.key,
    this.checkboxKey,
    required this.value,
    this.tristate = false,
    this.onChanged,
  });

  /// 挂在内部 `Checkbox` 上的 Key（测试与既有代码按它找开关本体）。
  final Key? checkboxKey;

  final bool? value;

  /// 三态（null = 部分选中）；与原生 `Checkbox` 一致。
  final bool tristate;

  /// null = 置灰不可点。
  final ValueChanged<bool?>? onChanged;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Checkbox(
      key: checkboxKey,
      value: value,
      tristate: tristate,
      onChanged: onChanged,
      visualDensity: VisualDensity.compact,
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Radii.chip),
      ),
      side: BorderSide(
        color: Theme.of(context).dividerColor,
        width: 1.2,
      ),
      fillColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.disabled)) {
          return scheme.onSurface.withValues(alpha: 0.05);
        }
        if (states.contains(WidgetState.selected)) {
          return kSeedColor.withValues(alpha: 0.85);
        }
        return Colors.transparent;
      }),
      checkColor: Zm5Ink.onDark,
    );
  }
}

/// **多选框行**：整行可点，左边一枚 [Zm5Checkbox]，右边一段文案。
///
/// 用在「勾选清单」这类列表里（宝石类型、日志滚动到底、精英任务）。
/// 行高 28，与 `Zm5Switch` 所在行同一密度。
class Zm5CheckRow extends StatelessWidget {
  const Zm5CheckRow({
    super.key,
    this.checkboxKey,
    required this.value,
    required this.onChanged,
    required this.label,
    this.enabled = true,
    this.padding = EdgeInsets.zero,
    this.labelStyle,
  });

  final Key? checkboxKey;
  final bool value;

  /// null = 置灰不可点。
  final ValueChanged<bool>? onChanged;

  final String label;
  final bool enabled;
  final EdgeInsetsGeometry padding;
  final TextStyle? labelStyle;

  @override
  Widget build(BuildContext context) {
    final canTap = enabled && onChanged != null;
    return InkWell(
      onTap: canTap ? () => onChanged!(!value) : null,
      borderRadius: BorderRadius.circular(Radii.card),
      child: Padding(
        padding: padding,
        child: SizedBox(
          height: 28,
          child: Row(
            children: <Widget>[
              Zm5Checkbox(
                checkboxKey: checkboxKey,
                value: value,
                onChanged: canTap ? (v) => onChanged!(v ?? !value) : null,
              ),
              const SizedBox(width: Gaps.xs),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: (labelStyle ??
                          const TextStyle(fontSize: Zm5Text.bodySm))
                      .copyWith(
                    color: canTap ? null : context.zc.muted,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
