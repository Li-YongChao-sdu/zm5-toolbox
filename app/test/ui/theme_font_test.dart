import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/ui/theme.dart';
import 'package:zm5/ui/widgets/zm5_button.dart';

/// 全平台统一内嵌字体（用户 2026-11-09：Windows 上「材料处理」的「处」字明显变粗）。
///
/// 不用系统中文：Windows / Android / macOS 的系统字体不同，Windows 还会逐字回退。
/// 内嵌 Noto Sans SC 可变字体后，所有平台字形一致；组件主题的文字样式也必须显式
/// 挂上 `kAppFontFamily`（`TextStyle` 会替换默认样式，不挂就退回系统字体）。
void main() {
  test('内嵌字体文件存在', () {
    expect(File('assets/fonts/NotoSansSC-VF.ttf').existsSync(), isTrue);
  });

  test('主题给常用文字样式都挂上内嵌字体与回退链', () {
    final theme = buildTheme();
    for (final style in <TextStyle?>[
      theme.textTheme.labelLarge,
      theme.textTheme.bodyMedium,
      theme.textTheme.bodySmall,
      // 组件主题里的 TextStyle 是**替换**默认样式的，也必须显式指定字体。
      theme.dialogTheme.titleTextStyle,
      theme.dialogTheme.contentTextStyle,
      theme.popupMenuTheme.textStyle,
      theme.tabBarTheme.labelStyle,
      theme.appBarTheme.titleTextStyle,
      theme.tooltipTheme.textStyle,
    ]) {
      expect(style?.fontFamily, kAppFontFamily, reason: '每个会渲染中文的文字样式都要用内嵌字体');
      expect(
        style?.fontFamilyFallback,
        contains('Microsoft YaHei'),
        reason: '内嵌字体缺字时才走系统回退链',
      );
    }
  });

  testWidgets('Zm5Button 用内嵌字体，且普通按钮降到 400 字重', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: Scaffold(
          body: Zm5Button(label: '材料处理…', onPressed: () {}),
        ),
      ),
    );

    final style = DefaultTextStyle.of(tester.element(find.text('材料处理…'))).style;
    expect(style.fontFamily, kAppFontFamily);
    expect(style.fontFamilyFallback, contains('Microsoft YaHei'));
    expect(style.fontWeight, FontWeight.w400);
    expect(style.fontSize, Zm5Text.body);
  });
}
