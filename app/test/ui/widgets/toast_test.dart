import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/ui/widgets/toast.dart';

/// 顶部轻提示：新的顶掉旧的时，旧提示的定时器可能晚一步触发。
/// 回归 2026-11-09 建档时的 `OverlayEntry.remove` 空断言。
void main() {
  testWidgets('连续两条提示：旧提示的定时器晚触发也不会重复 remove', (tester) async {
    late BuildContext ctx;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (c) {
            ctx = c;
            return const Scaffold(body: SizedBox());
          },
        ),
      ),
    );

    showTopToast(ctx, '第一条', duration: const Duration(milliseconds: 30));
    await tester.pump();
    showTopToast(ctx, '第二条', duration: const Duration(milliseconds: 30));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 40));

    expect(tester.takeException(), isNull);
  });
}
