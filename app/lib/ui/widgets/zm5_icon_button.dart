import 'package:flutter/material.dart';

/// 全程序**统一的行内小图标按钮**（文档：`docs/UI-STYLE.md` §图标按钮）。
///
/// 为什么是「一个函数」而不是一个 widget：调用方拿到的**里面仍是 `IconButton`**
/// —— 测试可以直接 `tester.widget<IconButton>(find.byKey(k))` 断言 `onPressed` /
/// `tooltip`；返回类型放宽成 `Widget` 只是外面多套了一层 `SizedBox`（见下）。
///
/// 统一的三件事（以前各页各写一套，尺寸 15/16/17/18、上下限 24/26/30/32 都有）：
/// * **尺寸**：`VisualDensity.compact` + `padding: EdgeInsets.zero`，并**钉死 26×26**
///   （M3 的 `IconButton` 默认最小边 40，只给 `constraints` 是**下限**、压不下去 ——
///   一行会被它撑到 40+，行高失控。所以外面套 `SizedBox` 把尺寸坐实，与
///   [UI-STYLE §图标按钮] 的「26×26」一致）；
/// * **图标尺寸**：默认 17（行内动作 16~17），可覆写成 15 用于输入框内的装饰图标；
/// * **tooltip 必填**：含义不直观的图标按钮必须给人话说明；**置灰时写清原因**
///   （如「未登录 —— 先在「账号」页登录」「最后一个存档不能删除」）。
Widget zm5IconButton({
  Key? key,
  required String tooltip,
  required IconData icon,
  VoidCallback? onPressed,
  double size = 17,
  Color? color,
}) =>
    SizedBox(
      width: 26,
      height: 26,
      child: IconButton(
        key: key,
        tooltip: tooltip,
        icon: Icon(icon, size: size, color: color),
        visualDensity: VisualDensity.compact,
        padding: EdgeInsets.zero,
        onPressed: onPressed,
      ),
    );
