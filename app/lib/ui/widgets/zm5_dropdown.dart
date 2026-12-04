import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme.dart';

/// 下拉选项（值 + 显示文案）。
class Zm5Option<T> {
  const Zm5Option(this.value, this.label, {this.enabled = true, this.group});

  final T value;
  final String label;

  /// false = 置灰不可选（菜单里显示原因由调用方拼进 [label]）。
  final bool enabled;

  /// 非空且与上一项不同 → 菜单里这一项之前先画一条分组小标题。
  ///
  /// 用来替代原生 `DropdownButton` 的「分组项」写法（原来要往菜单里塞
  /// 假 value 的禁用项；现在把组名放在真正的选项上，菜单由控件统一排版）。
  final String? group;
}

/// 下拉菜单**底部动作项**（与「选值」并列，但不是选值 —— 触发回调、关菜单）。
///
/// 用于把「新建 / 重命名 / 删除」这类**管理当前对象**的动作收进下拉，
/// 让主工具条只留高频动作（见 `DailyListPane`）。[danger] 走危险色（删除）。
class Zm5SelectAction {
  const Zm5SelectAction(this.label, this.onTap, {this.danger = false});

  final String label;
  final VoidCallback onTap;
  final bool danger;
}

/// 下拉菜单**单个选项**的行尾动作（用户 2026-10-31：方案下拉的每一项要能直接
/// 重命名 / 删除 —— item 内容 + 行尾【重命名】【删除】图标）。
///
/// [value] 标明这条动作挂在哪个选项上；点图标**只执行动作、不选值**，
/// 且会先关掉菜单再回调（弹出的对话框要落在页面上，不能被菜单挡着）。
class Zm5ItemAction<T> {
  const Zm5ItemAction(
    this.value,
    this.icon,
    this.tooltip,
    this.onTap, {
    this.danger = false,
  });

  final T value;
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  /// true = 走危险色（删除）。
  final bool danger;
}

/// 行尾动作图标的占位宽（icon 16 + 上下左右 padding 4×2 + 前间距 2）。
const double _itemActionSlot = 26;

/// 勾选图标的字号（`Icon(size: ...)`）—— 菜单每一项左侧那一格。
const double _menuCheckIconSize = 15;

/// 菜单项左右内边距之和（`PopupMenuItem.padding` 的 `horizontal: 10` 两边）。
const double _menuPaddingX = 20;

/// 量完最长文案后再多留的余量：字形边缘 / 不同字体的侧边距，
/// 差这一点就会让最后一两个字被 `ellipsis` 抢走。
const double _menuSlack = 4;

/// **下拉弹出菜单按内容算宽度**（纯函数：不碰 `BuildContext`，可直接单测）。
///
/// 为什么要按内容量：选项文案长短能差一倍（镇妖塔只有「打不了的层」带战力门槛，
/// `第 3 层` vs `第 3 层（需战力 40w）`），固定 160~320 时短的那组会留一大片空白、
/// 长的那组被截成省略号（用户 2026-10-21）。
///
/// 算法：取 [labels] 里最宽的一行（用 [fontSize] 排版，与控件里 `Text` 同字号），
/// 加上「勾选图标 + 图标与文字间距（`Gaps.sm`）+ 左右内边距 + 余量」；
/// 结果夹在 `[110, screenWidth * 0.9]`，保证再长的文案也不会顶出屏幕。
///
/// **[fontFamily] 必须给 App 的内嵌字体**：不挂族名时量出来的是引擎默认字体
/// （缺中文时逐字回退），比实际渲染的 Noto Sans SC 窄一截 → 菜单比文字短，
/// 最后一两个字被省略号吃掉（用户 2026-11-12 报的「通到底显示不全」）。
double zm5MenuWidth(
  Iterable<String> labels, {
  required double fontSize,
  required double screenWidth,
  TextScaler textScaler = TextScaler.noScaling,
  TextDirection textDirection = TextDirection.ltr,
  String? fontFamily,
  List<String>? fontFamilyFallback,
}) {
  var widest = 0.0;
  for (final label in labels) {
    final tp = TextPainter(
      text: TextSpan(
        text: label,
        style: TextStyle(
          fontSize: fontSize,
          fontFamily: fontFamily,
          fontFamilyFallback: fontFamilyFallback,
        ),
      ),
      maxLines: 1,
      textDirection: textDirection,
      textScaler: textScaler,
    )..layout();
    widest = math.max(widest, tp.width);
  }
  final w = widest + _menuCheckIconSize + Gaps.sm + _menuPaddingX + _menuSlack;
  // 屏宽 * 0.9 可能比下界还小（极窄窗口 / 单测传小屏宽）—— 先兜住下界，
  // 否则 `clamp` 会因上下界颠倒抛 ArgumentError。
  final upper = math.max(110.0, screenWidth * 0.9);
  return w.clamp(110.0, upper);
}

/// 统一的**紧凑右键菜单项**（行高 34，替代默认 48）。
/// 与 `showMenu` 搭配：外层的颜色 / 圆角 / 高度由 `popupMenuTheme` 提供。
PopupMenuItem<T> zm5MenuItem<T>({
  required T value,
  required String label,
  Color? danger,
}) =>
    PopupMenuItem<T>(
      value: value,
      height: 34,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Text(
        label,
        style: TextStyle(
          fontSize: Zm5Text.body,
          color: danger,
        ),
      ),
    );

/// 紧凑下拉选择器。
///
/// 原生 `DropdownButton` / `DropdownButtonFormField` 在本版 Flutter 里
/// **强制 `itemHeight >= 48`**（有断言），菜单行又高又丑、无法收窄；
/// 这里改用 `PopupMenuButton` —— 行高 34、圆角、跟随主题、可选细边框。
///
/// 行为与原生一致：点开菜单 → 选中回调 `onChanged`。
class Zm5Select<T> extends StatelessWidget {
  const Zm5Select({
    super.key,
    required this.value,
    required this.items,
    required this.onChanged,
    this.hint = '请选择',
    this.iconSize = 18,
    this.fontSize = 13,
    this.bordered = true,
    this.expand = false,
    this.minWidth = 140,
    this.maxWidth = 320,
    this.fitContent = false,
    this.emptyHint,
    this.footerActions = const [],
    this.itemActions = const [],
  });

  final T? value;
  final List<Zm5Option<T>> items;
  final ValueChanged<T> onChanged;
  final String hint;
  final double iconSize;
  final double fontSize;

  /// `items` 为空时的占位文案（不给就用 [hint]）。
  ///
  /// 空列表**不再弹菜单**：`PopupMenuButton` 空菜单点下去只是一片空白 / 菜单根本
  /// 拉不出来，用户会以为控件坏了。这里直接画一个不可点的灰框，把原因写在里面
  /// （如「无可选种子」）——用户 2026-10-27 反馈。
  final String? emptyHint;

  /// 菜单底部的「管理动作」项（与选值并列、但不选值）：新建 / 重命名 / 删除等。
  /// 渲染在一条分隔线之下；每项 `value` 为 null + 自带 `onTap`，点完关菜单、
  /// 不会触发 [onChanged]（选值逻辑）。
  final List<Zm5SelectAction> footerActions;

  /// 每个选项的**行尾动作**（重命名 / 删除图标，见 [Zm5ItemAction]）。
  ///
  /// 只影响**弹出菜单**：菜单按行尾图标数自动加宽；触发框宽度不变
  /// （用户 2026-10-31：不增加下拉框的宽度，但可以增加弹出框的宽度）。
  final List<Zm5ItemAction<T>> itemActions;

  /// `true` = 自带细边框字段（独立控件）；`false` = 裸样式（嵌进工具条 / InputDecorator）。
  final bool bordered;

  /// `true` = 触发器吃满可用宽度（放进表单 / `InputDecorator` 时用）；
  /// 默认 false = 按内容收窄。
  final bool expand;
  final double minWidth;
  final double maxWidth;

  /// true = 弹出菜单宽度**按内容自适应**（量最长选项，见 [zm5MenuWidth]）；
  /// 忽略 [minWidth] / [maxWidth]。默认 false = 沿用固定宽度区间。
  final bool fitContent;

  String get _label {
    if (value == null) return hint;
    for (final o in items) {
      if (o.value == value) return o.label;
    }
    return hint;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    // 空列表：不建 `PopupMenuButton`（点开只有一片空白），直接给一张灰框说明。
    if (items.isEmpty) return _emptyField(context, scheme);
    // 行尾动作占的额外宽度：按「单个选项最多挂几个动作」算，菜单整体加宽 ——
    // 触发框不吃这份宽度（_field 自己按内容排，不读这些约束）。
    var maxActions = 0;
    for (final o in items) {
      var n = 0;
      for (final a in itemActions) {
        if (a.value == o.value) n++;
      }
      maxActions = math.max(maxActions, n);
    }
    final extra = maxActions * _itemActionSlot;
    final constraints = fitContent
        ? _fitConstraints(context, extra)
        : BoxConstraints(
            minWidth: minWidth + extra, maxWidth: maxWidth + extra);
    return PopupMenuButton<T>(
      tooltip: '',
      position: PopupMenuPosition.under,
      offset: const Offset(0, 4),
      color: scheme.surface,
      elevation: 2,
      constraints: constraints,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Radii.field),
        side: BorderSide(color: Theme.of(context).dividerColor),
      ),
      onSelected: onChanged,
      itemBuilder: (context) {
        final entries = <PopupMenuEntry<T>>[];
        String? lastGroup;
        for (final o in items) {
          // 分组小标题：只画在每组第一项之前（与原生下拉的分组项同一个观感）。
          final g = o.group;
          if (g != null && g.isNotEmpty && g != lastGroup) {
            entries.add(
              PopupMenuItem<T>(
                enabled: false,
                height: 28,
                padding: EdgeInsets.zero,
                child: Padding(
                  padding: const EdgeInsets.only(
                    left: 10 + _menuCheckIconSize + Gaps.sm,
                    right: 10,
                  ),
                  child: Text(
                    g,
                    style: TextStyle(
                      fontSize: Zm5Text.micro,
                      fontWeight: FontWeight.w500,
                      color: context.zc.muted,
                    ),
                  ),
                ),
              ),
            );
            lastGroup = g;
          }
          entries.add(
            PopupMenuItem<T>(
              value: o.value,
              enabled: o.enabled,
              height: 34,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Row(
                children: [
                  Icon(
                    Icons.check,
                    size: 15,
                    color: o.value == value
                        ? context.zc.info
                        : Colors.transparent,
                  ),
                  const SizedBox(width: Gaps.sm),
                  Expanded(
                    child: Text(
                      o.label,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: fontSize,
                        color: o.enabled ? null : context.zc.muted,
                      ),
                    ),
                  ),
                  // 行尾动作（重命名 / 删除…）：内层 InkWell 拿到手势，
                  // 点图标只执行动作、不选值（不触发外层的 onSelected）。
                  for (final a in itemActions)
                    if (a.value == o.value) _ItemActionIcon(action: a),
                ],
              ),
            ),
          );
        }
        // 底部「管理动作」：分隔线 + 非选值项（value 为 null + 自带 onTap，
        // 点完关菜单，不触发 onSelected/onChanged）。
        if (footerActions.isNotEmpty) {
          entries.add(const PopupMenuDivider(height: 1));
          for (final a in footerActions) {
            entries.add(
              PopupMenuItem<T>(
                value: null,
                height: 34,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                onTap: a.onTap,
                child: Text(
                  a.label,
                  style: TextStyle(
                    fontSize: fontSize,
                    color: a.danger ? context.zc.danger : null,
                  ),
                ),
              ),
            );
          }
        }
        return entries;
      },
      child: _field(context, scheme),
    );
  }

  /// 按内容算菜单宽度（量**全部**选项，不只是当前值；跟随系统字号缩放）。
  /// [extra] = 行尾动作图标占的额外宽度。
  BoxConstraints _fitConstraints(BuildContext context, double extra) {
    final w = zm5MenuWidth(
      items.map((o) => o.label),
      fontSize: fontSize,
      screenWidth: MediaQuery.sizeOf(context).width,
      textScaler: MediaQuery.textScalerOf(context),
      textDirection: Directionality.of(context),
      // 与真实渲染同一套字体，否则中文被量窄（见 zm5MenuWidth 的说明）。
      fontFamily: kAppFontFamily,
      fontFamilyFallback: kCjkFontFallback,
    );
    return BoxConstraints.tightFor(width: w + extra);
  }

  /// 没有任何选项时的占位框：**不可点**（没有展开箭头），文案弱化。
  Widget _emptyField(BuildContext context, ColorScheme scheme) {
    final text = Text(
      emptyHint ?? hint,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(fontSize: fontSize, color: context.zc.muted),
    );
    if (!bordered) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 6),
        child: text,
      );
    }
    return Container(
      width: expand ? double.infinity : null,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      constraints: const BoxConstraints(minHeight: 32),
      alignment: Alignment.centerLeft,
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(Radii.field),
        border: Border.all(color: Theme.of(context).dividerColor),
      ),
      child: text,
    );
  }

  Widget _field(BuildContext context, ColorScheme scheme) {
    var selectedEnabled = true;
    for (final o in items) {
      if (o.value == value) {
        selectedEnabled = o.enabled;
        break;
      }
    }
    final row = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: Text(
            _label,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: fontSize,
              color: selectedEnabled ? scheme.onSurface : context.zc.muted,
            ),
          ),
        ),
        const SizedBox(width: Gaps.xs),
        Icon(Icons.expand_more, size: iconSize, color: context.zc.muted),
      ],
    );
    if (!bordered) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 6),
        child: row,
      );
    }
    return Container(
      width: expand ? double.infinity : null,
      padding: const EdgeInsets.only(left: 10, right: 6),
      constraints: const BoxConstraints(minHeight: 32),
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(Radii.field),
        border: Border.all(color: Theme.of(context).dividerColor),
      ),
      child: row,
    );
  }
}

/// 弹出菜单选项行尾的动作图标：先关菜单、再执行动作（对话框要落在页面上）。
class _ItemActionIcon<T> extends StatelessWidget {
  const _ItemActionIcon({required this.action});

  final Zm5ItemAction<T> action;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: action.tooltip,
      child: InkWell(
        onTap: () {
          // 先把弹出菜单这个路由关掉，再上抛动作 —— 后续的对话框 / 重命名
          // 弹窗要落在页面上，不能被菜单挡着。
          Navigator.of(context).pop();
          action.onTap();
        },
        borderRadius: BorderRadius.circular(4),
        child: Padding(
          padding: const EdgeInsets.all(4),
          child: Icon(
            action.icon,
            size: 16,
            color: action.danger ? context.zc.danger : context.zc.muted,
          ),
        ),
      ),
    );
  }
}

/// 表单样式的紧凑下拉（替代 `DropdownButtonFormField`，带 label / helper）。
class Zm5SelectFormField<T> extends StatelessWidget {
  const Zm5SelectFormField({
    super.key,
    required this.value,
    required this.items,
    required this.onChanged,
    this.labelText,
    this.helperText,
    this.minWidth = 160,
    this.maxWidth = 420,
  });

  final T? value;
  final List<Zm5Option<T>> items;
  final ValueChanged<T> onChanged;
  final String? labelText;
  final String? helperText;
  final double minWidth;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    return InputDecorator(
      decoration: InputDecoration(
        labelText: labelText,
        helperText: helperText,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      ),
      child: Zm5Select<T>(
        value: value,
        items: items,
        onChanged: onChanged,
        bordered: false,
        expand: true,
        minWidth: minWidth,
        maxWidth: maxWidth,
      ),
    );
  }
}
