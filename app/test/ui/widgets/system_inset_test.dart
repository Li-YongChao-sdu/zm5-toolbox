import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/ui/widgets/system_inset.dart';

/// 小标记，用来测量它在屏幕上的实际位置。
class _Marker extends StatelessWidget {
  const _Marker(this.tag);

  final String tag;

  @override
  Widget build(BuildContext context) =>
      SizedBox(height: 40, child: Text(tag, textDirection: TextDirection.ltr));
}

Future<void> pumpWith(
  WidgetTester tester, {
  required EdgeInsets viewPadding,
  required Widget child,
}) async {
  await tester.pumpWidget(
    MediaQuery(
      data: MediaQueryData(viewPadding: viewPadding),
      child: MaterialApp(
        home: Scaffold(body: child),
      ),
    ),
  );
}

/// 取出 SystemInset 实际生成的那个 Padding 的 inset。
/// 只在 SystemInset 内部找，避免抓到 Scaffold 自己的 Padding；没有就返回 null
/// （桌面端直通时本来就不该有这层 Padding）。
EdgeInsetsGeometry? paddingOf(WidgetTester tester) {
  final f = find.descendant(
    of: find.byType(SystemInset),
    matching: find.byType(Padding),
  );
  // 注意先 evaluate 再 .first —— 空集合上 .first 会先抛 "Bad state: No element"。
  if (f.evaluate().isEmpty) return null;
  return tester.widget<Padding>(f.first).padding;
}

void main() {
  testWidgets('有系统状态栏时，内容被推到状态栏下面（不再被压住 / 点不到）', (tester) async {
    await pumpWith(
      tester,
      // 安卓 edge-to-edge：状态栏 + 手势条都在，App 默认画到它们底下。
      viewPadding: const EdgeInsets.only(top: 28, bottom: 16),
      child: const SystemInset(child: _Marker('TOP')),
    );

    expect(
      tester.getTopLeft(find.text('TOP')).dy,
      28,
      reason: '内容必须让出状态栏高度，否则顶部那行会被系统栏压住，点击也被系统吃掉',
    );
  });

  testWidgets('bottom: true 时只让出底部，不牵动顶部', (tester) async {
    await pumpWith(
      tester,
      viewPadding: const EdgeInsets.only(top: 28, bottom: 16),
      child: const SystemInset(top: false, bottom: true, child: _Marker('BOTTOM')),
    );

    expect(tester.getTopLeft(find.text('BOTTOM')).dy, 0,
        reason: '不能把顶部也缩下去');
    expect(paddingOf(tester), const EdgeInsets.only(bottom: 16));
  });

  testWidgets('桌面端（无系统栏）行为一字不变 —— insets 全 0 时是直通的', (tester) async {
    await pumpWith(
      tester,
      viewPadding: EdgeInsets.zero,
      child: const SystemInset(child: _Marker('DESKTOP')),
    );

    expect(tester.getTopLeft(find.text('DESKTOP')).dy, 0,
        reason: 'Windows 上没有任何系统栏，不能因为加了这个控件就把内容顶下去');
    expect(paddingOf(tester), isNull,
        reason: '没有 inset 时不应该包一层多余的 Padding');
  });

  testWidgets('只有底部 inset 时（无状态栏的桌面/平板）顶部仍为 0', (tester) async {
    await pumpWith(
      tester,
      viewPadding: const EdgeInsets.only(bottom: 24),
      // 默认只处理顶部：底部交给「导航栏」那一处单独处理，不在这里动。
      child: const SystemInset(child: _Marker('BAR')),
    );

    expect(tester.getTopLeft(find.text('BAR')).dy, 0);
    expect(paddingOf(tester), isNull,
        reason: '默认不处理底部，所以只有底部 inset 时等于直通');
  });
}