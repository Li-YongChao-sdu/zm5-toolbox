import 'package:flutter/material.dart';

import 'tokens.dart';

export 'tokens.dart';

/// 全平台统一使用**内嵌字体**（`assets/fonts/NotoSansSC-VF.ttf`，族名 `Zm5Sans`）。
///
/// 不用系统字体：Windows / Android / macOS 的系统中文各不相同，而且 Windows
/// 会逐字回退，出现「处」比同词其它字粗（用户 2026-11-09）。内嵌一份可变字体后，
/// 三个平台的字形与字重完全一致。
const String kAppFontFamily = 'Zm5Sans';

/// **中文回退字体链**（内嵌字体缺字时才用，如生僻字 / emoji）。
///
/// 内嵌的 Noto Sans SC 已覆盖常用与大部分生僻汉字；这里只做最后兜底，
/// 不再依赖系统逐字回退来决定主字形。
const List<String> kCjkFontFallback = <String>[
  'Microsoft YaHei',
  'Microsoft YaHei UI',
  '微软雅黑',
  'PingFang SC',
  'Noto Sans CJK SC',
  'Noto Sans SC',
  'sans-serif',
];

/// 给主题里的**组件文字样式**统一挂上内嵌字体 + 回退链。
///
/// `ThemeData.fontFamily` 只作用于 `textTheme` / `primaryTextTheme`；
/// 组件主题（AppBar / Tab / Dialog / 菜单 / Tooltip…）里的 `TextStyle` 是
/// **替换**默认文字样式的，不挂这一条就会退回系统字体。
///
/// `fontWeight` 兜底为 400：内嵌可变字体的默认轴是 100（Thin），
/// 没有显式字重的样式必须补上 400，否则会渲染成极细字。
TextStyle _font(TextStyle style) => style.copyWith(
  fontFamily: kAppFontFamily,
  fontFamilyFallback: kCjkFontFallback,
  fontWeight: style.fontWeight ?? FontWeight.w400,
);

/// 主题：浅色 / 深色两套，由 `ui/tokens.dart` 的 token 生成。
///
/// [buildTheme] 默认深色（保持既有调用与测试兼容）；App 用
/// [buildLightTheme] / [buildDarkTheme] + `themeMode`。
ThemeData buildTheme({Brightness brightness = Brightness.dark}) =>
    brightness == Brightness.light ? buildLightTheme() : buildDarkTheme();

ThemeData buildDarkTheme() => _build(_Palette.dark);

ThemeData buildLightTheme() => _build(_Palette.light);

/// 一套主题的表面色。
class _Palette {
  const _Palette({
    required this.brightness,
    required this.scaffold,
    required this.surface,
    required this.appBar,
    required this.field,
    required this.border,
    required this.text,
    required this.subtext,
  });

  final Brightness brightness;
  final Color scaffold;
  final Color surface;
  final Color appBar;
  final Color field;
  final Color border;
  final Color text;
  final Color subtext;

  static const dark = _Palette(
    brightness: Brightness.dark,
    scaffold: Color(0xFF15181E),
    surface: Color(0xFF1C212A),
    appBar: Color(0xFF1B1F27),
    field: Color(0xFF12151B),
    border: Color(0xFF2A3140),
    text: Color(0xFFE6E9EF),
    subtext: Color(0xFF9AA3B2),
  );

  static const light = _Palette(
    brightness: Brightness.light,
    scaffold: Color(0xFFF4F5F7),
    surface: Color(0xFFFFFFFF),
    appBar: Color(0xFFFFFFFF),
    field: Color(0xFFF7F8FA),
    border: Color(0xFFE3E7ED),
    text: Color(0xFF1F2430),
    subtext: Color(0xFF5B6472),
  );
}

ThemeData _build(_Palette p) {
  final scheme = ColorScheme.fromSeed(
    seedColor: kSeedColor,
    brightness: p.brightness,
  ).copyWith(surface: p.surface);

  final border = BorderSide(color: p.border);

  return ThemeData(
    useMaterial3: true,
    brightness: p.brightness,
    colorScheme: scheme,
    // 全平台统一的内嵌字体 + 缺字兜底链（见 [kAppFontFamily]）。
    fontFamily: kAppFontFamily,
    fontFamilyFallback: kCjkFontFallback,
    scaffoldBackgroundColor: p.scaffold,
    // 语义色跟随明暗（深色底用更亮的调，保证对比度）。
    extensions: <ThemeExtension<dynamic>>[
      p.brightness == Brightness.dark ? Zm5Colors.dark : Zm5Colors.light,
    ],
    // 偏紧凑：横向更窄、纵向也收紧（用户反馈「再紧一档」）。
    visualDensity: const VisualDensity(horizontal: -2, vertical: -2),
    splashFactory: InkSparkle.splashFactory,
    appBarTheme: AppBarTheme(
      backgroundColor: p.appBar,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: _font(
        TextStyle(fontSize: 15, fontWeight: FontWeight.w500, color: p.text),
      ),
      iconTheme: IconThemeData(color: p.subtext, size: 20),
    ),
    cardTheme: CardThemeData(
      color: p.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Radii.card),
        side: border,
      ),
    ),
    dividerTheme: DividerThemeData(color: p.border, thickness: 1, space: 1),
    inputDecorationTheme: InputDecorationTheme(
      isDense: true,
      filled: true,
      fillColor: p.field,
      hintStyle: _font(TextStyle(color: p.subtext, fontSize: Zm5Text.bodySm)),
      contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(Radii.field),
        borderSide: border,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(Radii.field),
        borderSide: border,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(Radii.field),
        borderSide: const BorderSide(color: kSeedColor, width: 1.4),
      ),
    ),
    dataTableTheme: DataTableThemeData(
      headingRowColor: WidgetStatePropertyAll(p.field),
      dividerThickness: 1,
      headingRowHeight: 34,
      dataRowMinHeight: 32,
      dataRowMaxHeight: 40,
      horizontalMargin: 16,
      columnSpacing: 24,
      headingTextStyle: _font(
        TextStyle(
          color: p.subtext,
          fontSize: Zm5Text.caption,
          fontWeight: FontWeight.w500,
        ),
      ),
      dataTextStyle: _font(TextStyle(color: p.text, fontSize: Zm5Text.body)),
    ),
    tabBarTheme: TabBarThemeData(
      indicatorColor: kSeedColor,
      labelColor: p.text,
      unselectedLabelColor: p.subtext,
      dividerColor: p.border,
      labelStyle: _font(
        const TextStyle(fontSize: Zm5Text.body, fontWeight: FontWeight.w500),
      ),
      unselectedLabelStyle: _font(const TextStyle(fontSize: Zm5Text.body)),
    ),
    navigationRailTheme: NavigationRailThemeData(
      backgroundColor: p.appBar,
      indicatorColor: kSeedColor.withValues(
        alpha: p.brightness == Brightness.dark ? 0.22 : 0.14,
      ),
      // 图标颜色显式跟随明暗（否则 M3 默认色在深色下可能过暗）。
      selectedIconTheme: const IconThemeData(size: 22, color: kSeedColor),
      unselectedIconTheme: IconThemeData(size: 22, color: p.subtext),
      selectedLabelTextStyle: _font(
        TextStyle(
          fontSize: Zm5Text.captionSm,
          color: p.text,
          fontWeight: FontWeight.w500,
        ),
      ),
      unselectedLabelTextStyle: _font(
        TextStyle(fontSize: Zm5Text.captionSm, color: p.subtext),
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: p.appBar,
      surfaceTintColor: Colors.transparent,
      height: 60,
      indicatorColor: kSeedColor.withValues(
        alpha: p.brightness == Brightness.dark ? 0.22 : 0.14,
      ),
      labelTextStyle: WidgetStatePropertyAll(
        _font(TextStyle(fontSize: Zm5Text.captionSm, color: p.subtext)),
      ),
    ),
    listTileTheme: ListTileThemeData(
      dense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12),
      iconColor: p.subtext,
      textColor: p.text,
    ),
    chipTheme: ChipThemeData(
      side: border,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Radii.field),
      ),
      labelStyle: _font(TextStyle(fontSize: Zm5Text.bodySm, color: p.text)),
      labelPadding: const EdgeInsets.symmetric(horizontal: 2),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 0),
      backgroundColor: p.field,
      selectedColor: kSeedColor.withValues(alpha: 0.16),
    ),
    // 按钮不再走 Material 默认主题：全程序统一用 `ui/widgets/zm5_button.dart`
    // 的 `Zm5Button`（docs/UI-STYLE.md §5.1，UI-12 守着裸按钮）。
    dialogTheme: DialogThemeData(
      backgroundColor: p.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Radii.dialog),
      ),
      // 弹层标题 / 正文的口径（与 `dialogs.dart` 的三段式外壳一致）：
      // 不设的话 `AlertDialog` 用 M3 默认 `titleLarge`（22px）——
      // 同一个程序里两种弹窗标题大小，很像两套 UI（见 docs/UI-STYLE.md §6）。
      titleTextStyle: _font(
        TextStyle(fontSize: 15, fontWeight: FontWeight.w500, color: p.text),
      ),
      contentTextStyle: _font(TextStyle(fontSize: Zm5Text.body, color: p.text)),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: p.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 2,
      textStyle: _font(TextStyle(fontSize: Zm5Text.body, color: p.text)),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Radii.field),
      ),
    ),
    // 没有 `snackBarTheme`：全程序**禁用底部 SnackBar**（会盖住日志面板），
    // 点击反馈一律走顶部轻提示 `ui/widgets/toast.dart`；
    // `test/arch/ui_style_test.dart` UI-1 守着这条（见 docs/UI-STYLE.md §瞬态反馈）。
    tooltipTheme: TooltipThemeData(
      decoration: BoxDecoration(
        color: p.brightness == Brightness.dark
            ? const Color(0xFF2A3140)
            : const Color(0xFF2B303A),
        borderRadius: BorderRadius.circular(Radii.field),
      ),
      textStyle: _font(
        const TextStyle(fontSize: Zm5Text.caption, color: Zm5Ink.onDark),
      ),
    ),
  );
}
