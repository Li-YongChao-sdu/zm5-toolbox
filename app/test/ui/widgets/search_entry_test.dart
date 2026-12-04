import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/ui/widgets/search_entry.dart';

/// 共用搜索入口 —— 钉住**形态**（docs/UI-STYLE.md §搜索入口）：
/// 收起态只有小图标、点开就地展开、叉号常驻、展开不顶高所在行、失焦无词收起。
///
/// 这三条行为以前在 `daily_page` / `bag_pane` / `dungeon_editor` 里各写一份，
/// 且三份并不一致（叉号行为、高度、失焦收起都不同）。现在收进本控件。
void main() {
  late GlobalKey<_HostState> host;

  setUp(() => host = GlobalKey<_HostState>());

  Future<void> pumpHost(WidgetTester tester) async {
    await tester.pumpWidget(_Host(key: host));
    await tester.pumpAndSettle();
  }

  Finder toggle() => find.byKey(const ValueKey<String>('demo-search-toggle'));
  Finder field() => find.byKey(const ValueKey<String>('demo-search'));
  Finder clear() => find.byKey(const ValueKey<String>('demo-search-clear'));

  testWidgets('收起态只有小图标；点开就地展开输入框', (tester) async {
    await pumpHost(tester);
    expect(toggle(), findsOneWidget);
    expect(field(), findsNothing);

    await tester.tap(toggle());
    await tester.pumpAndSettle();

    expect(field(), findsOneWidget);
    expect(toggle(), findsNothing);
  });

  testWidgets('展开 / 收起都不改变所在行的高度（不顶高布局）', (tester) async {
    await pumpHost(tester);
    final row = find.byKey(const ValueKey<String>('demo-row'));
    final h0 = tester.getSize(row).height;

    await tester.tap(toggle());
    await tester.pumpAndSettle();
    expect(tester.getSize(row).height, h0, reason: '输入框必须压进这一行里');

    await tester.tap(clear());
    await tester.pumpAndSettle();
    expect(tester.getSize(row).height, h0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('叉号常驻：刚展开（还没打字）就有；点了清空关键词并收起', (tester) async {
    await pumpHost(tester);
    await tester.tap(toggle());
    await tester.pumpAndSettle();
    expect(clear(), findsOneWidget, reason: '没叉号就关不掉搜索入口');

    await tester.enterText(field(), '联盟');
    await tester.pumpAndSettle();
    expect(host.currentState!.changes.last, '联盟');

    await tester.tap(clear());
    await tester.pumpAndSettle();

    expect(host.currentState!.controller.text, isEmpty);
    expect(host.currentState!.changes.last, '', reason: '点叉 = 关键词清空');
    expect(field(), findsNothing, reason: '点叉同时收起入口');
    expect(toggle(), findsOneWidget);
  });

  testWidgets('失焦且没词 → 自动收起；有词则保持展开', (tester) async {
    await pumpHost(tester);
    await tester.tap(toggle());
    await tester.pumpAndSettle();

    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    expect(field(), findsNothing, reason: '空词失焦要还回空间');

    await tester.tap(toggle());
    await tester.pumpAndSettle();
    await tester.enterText(field(), '联盟');
    await tester.pumpAndSettle();

    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    expect(field(), findsOneWidget, reason: '有词时保持展开，免得点结果那一刻列表先没了');
  });

  testWidgets('调用方把 open 收回去（跳转 / 换档位）→ 输入框消失且不再占焦点', (tester) async {
    await pumpHost(tester);
    await tester.tap(toggle());
    await tester.pumpAndSettle();

    final node = tester.widget<EditableText>(find.byType(EditableText)).focusNode;
    expect(node.hasPrimaryFocus, isTrue, reason: '展开就应就地拿到焦点');

    host.currentState!.collapse();
    await tester.pumpAndSettle();

    expect(field(), findsNothing);
    expect(node.hasPrimaryFocus, isFalse,
        reason: '收起后不应还占着焦点（安卓上就是软键盘留在屏幕上）');
  });
}

/// 最小宿主：像真实调用方那样**自己持有** open / controller（结果浮层要按 open 判断）。
class _Host extends StatefulWidget {
  const _Host({super.key});

  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  final controller = TextEditingController();
  final changes = <String>[];
  var open = false;

  void collapse() => setState(() => open = false);

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
        home: Scaffold(
          body: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                key: const ValueKey<String>('demo-row'),
                height: 30,
                child: Row(
                  children: [
                    const Expanded(child: SizedBox()),
                    SearchEntry(
                      keyPrefix: 'demo',
                      hint: '搜索日常',
                      controller: controller,
                      open: open,
                      onOpenChanged: (v) => setState(() => open = v),
                      onChanged: changes.add,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
}
