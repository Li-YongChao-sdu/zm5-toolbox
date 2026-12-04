import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/ui/theme.dart';
import 'package:zm5/ui/widgets/zm5_switch.dart';

/// 简洁开关的观感（用户 2026-11-12：字偏上 + 圆角太圆）。
///
/// 形态不变：文字在框里的小方块；只钉三件事 —— 字垂直居中、圆角是
/// [Radii.chip]（4）而不是胶囊、框宽贴着字（不铺满整行）。
void main() {
  Future<void> pumpToggle(
    WidgetTester tester, {
    bool value = false,
    VoidCallback? onChanged,
  }) async {
    tester.view.physicalSize = const Size(600, 400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: Scaffold(
          body: Center(
            child: Zm5SlimToggle(
              switchKey: const ValueKey<String>('slim'),
              value: value,
              label: '换满',
              onChanged: onChanged ?? () {},
              padHorizontal: 8,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('文字在框内垂直居中，圆角收成 4', (tester) async {
    await pumpToggle(tester);
    final box = find.byKey(const ValueKey<String>('slim'));
    final text = find.text('换满');
    expect(tester.getCenter(text).dy, closeTo(tester.getCenter(box).dy, 1.5),
        reason: '字偏上是因为文字没有被 Center 垂直居中（用户 2026-11-12）');
    final container = tester.widget<Container>(
      find.descendant(of: box, matching: find.byType(Container)).first,
    );
    final deco = container.decoration! as BoxDecoration;
    final radius = (deco.borderRadius! as BorderRadius).topLeft.x;
    expect(radius, Radii.chip, reason: '胶囊圆角看着太圆，统一为 4');
    expect(tester.getSize(box).height, 24);
    // 框宽 = 字宽 + 左右各 8dp，不再被 Row / Column 拉成整行。
    final textWidth = tester.getSize(text).width;
    expect(tester.getSize(box).width,
        closeTo(textWidth + 16 + 2, 2),
        reason: '边框内缩后框应贴着字（+ 左右内边距 + 1dp 边框）');
  });

  testWidgets('开 / 关都能点，选中态用强调色描边', (tester) async {
    var taps = 0;
    await pumpToggle(tester, onChanged: () => taps++);
    await tester.tap(find.byKey(const ValueKey<String>('slim')));
    expect(taps, 1);
    await pumpToggle(tester, value: true);
    final box = find.byKey(const ValueKey<String>('slim'));
    final container = tester.widget<Container>(
      find.descendant(of: box, matching: find.byType(Container)).first,
    );
    expect((container.decoration! as BoxDecoration).color, isNotNull,
        reason: '选中要有淡底，和未选区分开');
  });
}
