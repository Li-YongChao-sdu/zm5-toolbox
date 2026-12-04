/// 设计 token（UI 美化的单一事实源）。
///
/// 只放数值 / 语义常量，不放业务。改风格先改这里。
/// 风格基调：整洁大方、略微圆角、纤细。
library;

import 'package:flutter/material.dart';

/// 语义图标（**同名同义，全程序只认这一套**）。
///
/// 用户 2026-11-09 拍板：凡是「配置 / 设置」意义的按钮统一用齿轮，
/// 凡「重命名」意义的按钮统一用笔 —— 不许各页各挑一个近义图标。
abstract final class Zm5Icons {
  /// 配置 / 设置（存档设置、任务参数、方案配置、触发设置…）。
  static const IconData settings = Icons.settings_outlined;

  /// 重命名（方案 / 模板 / 一键方案…）。
  static const IconData rename = Icons.edit_outlined;
}

/// 圆角。
abstract final class Radii {
  /// 卡片 / 面板。
  static const double card = 10;

  /// 输入框 / 按钮 / 小控件。
  static const double field = 8;

  /// 弹窗 / 对话框。
  static const double dialog = 12;

  /// 药丸（徽标 / chip）。
  static const double pill = 999;

  /// 小标签 / 小徽章（`Zm5Tag` / `StatusBadge`）。
  static const double chip = 4;
}

/// 间距。
abstract final class Gaps {
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 24;

  /// **并排图标按钮**之间的间距（行末那一小撮：增加/运行、参数配置/移除、
  /// 账号行的登录/编辑/删除…）。
  ///
  /// 为什么不在 4/8/12 那条刻度上：行内图标按钮只有 26 见方，紧挨着会糊成一片，
  /// 而 `xs`(4) 对用户又太挤（2026-10-14 要求「略微加大一点」）。图标组按控件
  /// 自己的尺寸算间距，不凑文字控件的刻度。
  static const double iconGroup = 6;
}

/// 底部状态栏高度（`WorkspaceStatusBar` 用它；日志停靠条的高度上限也要扣掉它）。
///
/// 一处定义、两处引用，避免「日志压住状态栏」或「上限算错一像素」（用户 2026-10-30）。
const double kStatusBarHeight = 22;

/// 行高（同类控件的统一高度 —— 别各页各写一个数）。
///
/// 文档：`docs/UI-STYLE.md` §列表 / 行 / 空状态。
abstract final class Rows {
  /// `Tab` 本体高度；标签行整行高 = 它 + 2px 指示条（[tabRow]）。
  static const double tab = 28;

  /// 标签行（`TabBar` / 档位条）与**搜索入口所在行**的统一高度。
  ///
  /// 展开的搜索入口（`search_entry.dart` 的 `kSearchEntryHeight` = 26）
  /// 压在这一行里 → 展开 / 收起**不顶高布局**（用户 2026-10-14 的硬要求）。
  static const double tabRow = tab + 2;

  /// 可折叠区标题（「高级」）那条带子：整行可点。
  ///
  /// 36 → 28（用户 2026-10-14：「高级所在的条太高了，需要缩小一些高度，否则会
  /// 显得突兀」）。它比 [tabRow] 还高时，一条 12.5px 的小标题被 8px 的空白包围着，
  /// 在密集的列表里很跳眼。刷图编辑器 / 设置页 / 背包共用同一条（`CollapsibleHeader`）。
  static const double collapseHeader = 28;
}

/// 紧凑密度（文档：`docs/UI-STYLE.md` §紧凑密度）。
///
/// 桌面整屏 1200+ dp，确认 / 选择类弹窗拉到半屏宽时左右全是空白，像没做完。
abstract final class Density {
  /// 对话框内容（`AlertDialog` 的 `content`）推荐宽度上限（dp）。
  ///
  /// 复杂编辑面（刷图编辑器那种整块工作台）不受此限 —— 它是工作台不是弹窗。
  static const double dialogContentMaxWidth = 420;

  /// 刷图编辑器塞进「参数配置」对话框时的尺寸（`daily_page._paramDialog`）。
  ///
  /// 用户 2026-10-14 连着两次嫌大：940×700 → 760×560 → **620×460**。
  /// 收小的前提是编辑器本身也收一档（`DungeonRunEditor.compact`：关卡行、表头
  /// 行、档位横排、字号都比铺满形态矮一档），否则 620 宽会把列挤扁。
  /// 它是工作台（要滚动看关卡），所以不受 [dialogContentMaxWidth] 约束。
  static const Size dungeonEditorDialog = Size(620, 460);
}

/// 字号（文字大小的单一事实源 —— 别再各处硬编码 `fontSize`）。
///
/// 只收高频的这 5 档（`fontSize:` 里出现次数远高于其它值）；一次性 / 低频的
/// 字面量（10.5 / 13.5 / 14 / 15 …）不在此列 —— 别为个别数硬凑 token（DEV §0 P3）。
/// 命名按**层级**，注释给出数值与典型落点；**同名必同值**。
abstract final class Zm5Text {
  /// 13 —— 正文 / 主内容（这档用得最多：卡片正文、列表主行、对话框正文）。
  static const double body = 13;

  /// 12.5 —— 次级正文（区块 / 分组小标题、分档行的说明、搜索框文字）。
  static const double bodySm = 12.5;

  /// 12 —— 次要文字 / 提示（列表行副标题、字段说明与 hint）。
  static const double caption = 12;

  /// 11.5 —— 弱化小字（次要说明、单位、可折叠区右侧的展开 / 收起）。
  static const double captionSm = 11.5;

  /// 11 —— 微型标签 / 极弱化注记。
  static const double micro = 11;
}

/// 语义色（**跟随主题明暗**）。
///
/// 由 `theme.dart` 作为 `ThemeExtension` 注入；调用处用 `context.zc.muted`
/// 取用。明暗各一套值：深色底上取更亮的调，保证小字对比度（≥ 4.5:1）。
///
/// 说明：早先「一套中间调同时适配明暗」的做法在深色下对比度不够
/// （用户反馈），故下沉为 `ThemeExtension`（P3 的例外，理由记于 DEV §20）。
@immutable
class Zm5Colors extends ThemeExtension<Zm5Colors> {
  const Zm5Colors({
    required this.ok,
    required this.fail,
    required this.warn,
    required this.info,
    required this.danger,
    required this.muted,
    required this.quality0,
    required this.quality1,
    required this.quality2,
    required this.quality3,
    required this.quality4,
    required this.quality5,
    required this.quality6,
  });

  final Color ok;
  final Color fail;
  final Color warn;
  final Color info;
  final Color danger;

  /// 次要文字 / 弱化图标。
  final Color muted;

  /// 词条品质色（0 普通 … 6 上古）。游戏里品质是**数值门槛**，不是玩法分类；
  /// 单独一套色板，避免把它们硬塞进 ok/fail/warn 造成歧义。
  final Color quality0;
  final Color quality1;
  final Color quality2;
  final Color quality3;
  final Color quality4;
  final Color quality5;
  final Color quality6;

  /// 按品质档取色；越界回落到 `muted`。
  Color quality(int tier) => switch (tier) {
        0 => quality0,
        1 => quality1,
        2 => quality2,
        3 => quality3,
        4 => quality4,
        5 => quality5,
        6 => quality6,
        _ => muted,
      };

  static const light = Zm5Colors(
    ok: Color(0xFF2E9E5B),
    fail: Color(0xFFD14343),
    warn: Color(0xFFB07714),
    info: Color(0xFF2F6FD0),
    danger: Color(0xFFC0392B),
    muted: Color(0xFF5B6472),
    quality0: Color(0xFF6B7280),
    quality1: Color(0xFF2E9E5B),
    quality2: Color(0xFF2F6FD0),
    quality3: Color(0xFF8E44AD),
    quality4: Color(0xFFB07714),
    quality5: Color(0xFFC0392B),
    quality6: Color(0xFFD35400),
  );

  static const dark = Zm5Colors(
    ok: Color(0xFF57CC7C),
    fail: Color(0xFFEC7A7A),
    warn: Color(0xFFE6B04A),
    info: Color(0xFF82B4F2),
    danger: Color(0xFFEC7A7A),
    muted: Color(0xFF9BA6B8),
    quality0: Color(0xFFADB5C2),
    quality1: Color(0xFF57CC7C),
    quality2: Color(0xFF82B4F2),
    quality3: Color(0xFFC08BE8),
    quality4: Color(0xFFE6B04A),
    quality5: Color(0xFFEC7A7A),
    quality6: Color(0xFFFFA05C),
  );

  @override
  Zm5Colors copyWith({
    Color? ok,
    Color? fail,
    Color? warn,
    Color? info,
    Color? danger,
    Color? muted,
    Color? quality0,
    Color? quality1,
    Color? quality2,
    Color? quality3,
    Color? quality4,
    Color? quality5,
    Color? quality6,
  }) =>
      Zm5Colors(
        ok: ok ?? this.ok,
        fail: fail ?? this.fail,
        warn: warn ?? this.warn,
        info: info ?? this.info,
        danger: danger ?? this.danger,
        muted: muted ?? this.muted,
        quality0: quality0 ?? this.quality0,
        quality1: quality1 ?? this.quality1,
        quality2: quality2 ?? this.quality2,
        quality3: quality3 ?? this.quality3,
        quality4: quality4 ?? this.quality4,
        quality5: quality5 ?? this.quality5,
        quality6: quality6 ?? this.quality6,
      );

  @override
  Zm5Colors lerp(ThemeExtension<Zm5Colors>? other, double t) {
    if (other is! Zm5Colors) return this;
    return Zm5Colors(
      ok: Color.lerp(ok, other.ok, t)!,
      fail: Color.lerp(fail, other.fail, t)!,
      warn: Color.lerp(warn, other.warn, t)!,
      info: Color.lerp(info, other.info, t)!,
      danger: Color.lerp(danger, other.danger, t)!,
      muted: Color.lerp(muted, other.muted, t)!,
      quality0: Color.lerp(quality0, other.quality0, t)!,
      quality1: Color.lerp(quality1, other.quality1, t)!,
      quality2: Color.lerp(quality2, other.quality2, t)!,
      quality3: Color.lerp(quality3, other.quality3, t)!,
      quality4: Color.lerp(quality4, other.quality4, t)!,
      quality5: Color.lerp(quality5, other.quality5, t)!,
      quality6: Color.lerp(quality6, other.quality6, t)!,
    );
  }
}

/// **与明暗无关的固定色**（用在「无论如何都是深色底」的浮层上）。
///
/// 为什么不走 `Zm5Colors`：tooltip 的底色是固定的深灰（明暗两套都一样），
/// 危险按钮底色是 `zc.danger`（自定义红，`ColorScheme.onError` 在深色下会变暗
/// 反而看不清）。这两处的文字只能是白 —— 属于「极值色」而不是「语义色」。
abstract final class Zm5Ink {
  /// 始终落在深色底上的文字。
  static const Color onDark = Color(0xFFFFFFFF);

  /// 浮层阴影（轻提示 / 卡片投影）。
  static const Color shadow = Color(0x1A000000);

  /// 启动期兜底错误页的底色（`main.dart` 的 `_ErrorBox`）。
  ///
  /// 为什么固定不跟主题：它是 `ErrorWidget.builder` 的兜底 —— 任何 widget
  /// build 抛异常都走到这里，**此时连主题本身都可能没建起来**；若再依赖
  /// `Theme.of(context)` 取色，错误页会跟着一起挂（那就真剩一块灰）。固定深底
  /// + 亮红字，保证「无论如何都看得见」。
  static const Color fatalBg = Color(0xFF2A1518);

  /// 启动期兜底错误页的文字（亮红，压在 [fatalBg] 深底上）。
  static const Color fatalText = Color(0xFFFF8A80);
}

/// 日志面板配色的**明暗两套**（`ui/widgets/log_view.dart` 专用）。
///
/// 为什么收成独立令牌、而不走 `Zm5Colors` / `ColorScheme`：控制台式日志区刻意
/// **与主题表面对比**（近黑底 + 冷灰字），深浅两套值都固定 —— 若借主题色，日志
/// 底色会随外观设置漂移、和面板外的表面糊成一片，控制台那种「独立分区」的观感
/// 就没了（用户把日志当核心界面看，见 DEV.md P1）。`err` 另给一套固定红，是因为
/// `zm5` 的语义色 `zc.fail` 用在这里会和行首级别标签撞色。
@immutable
class LogPalette {
  const LogPalette({
    required this.bg,
    required this.clock,
    required this.tag,
    required this.msg,
    required this.err,
  });

  /// 面板底色。
  final Color bg;

  /// 时间戳（最强弱化）。
  final Color clock;

  /// 来源标签（弱化）。
  final Color tag;

  /// 常规正文。
  final Color msg;

  /// 错误行正文（`LogLevel.error`）。
  final Color err;

  static const dark = LogPalette(
    bg: Color(0xFF0F1216),
    clock: Color(0xFF5A6272),
    tag: Color(0xFF8A93A5),
    msg: Color(0xFFD7DCE5),
    err: Color(0xFFFFB4B4),
  );

  static const light = LogPalette(
    bg: Color(0xFFFBFBFC),
    clock: Color(0xFF9AA3B2),
    tag: Color(0xFF6B7280),
    msg: Color(0xFF2B303A),
    err: Color(0xFFB3261E),
  );
}

/// 语义色快捷取用：`context.zc.muted`。
extension Zm5ColorsX on BuildContext {
  Zm5Colors get zc =>
      Theme.of(this).extension<Zm5Colors>() ?? Zm5Colors.light;
}

/// 主题种子色。
const Color kSeedColor = Color(0xFF3A7BD5);
