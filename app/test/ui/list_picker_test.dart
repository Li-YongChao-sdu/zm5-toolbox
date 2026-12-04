import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/ui/widgets/grow/list_picker.dart';

/// **列表选择器的多选 / 单选**（2026-11-08 翅膀对话框改版）。
///
/// 只钉写回的**形状**（这是任务侧唯一能依赖的契约）：
/// * 多选 → `config['series']` 是 `List<int>`，点第二次取消；
/// * 单选 → `config['series']` 仍是 int（称号 / 法宝 / 穿戴 / 镶嵌都靠它）。
void main() {
  Future<_PickerHostState> pump(
    WidgetTester tester, {
    required bool multi,
    Map<String, Object?> initial = const <String, Object?>{},
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: _PickerHost(multi: multi, initial: initial),
          ),
        ),
      ),
    );
    return tester.state<_PickerHostState>(find.byType(_PickerHost));
  }

  testWidgets('多选：点一行追加、再点一行变成两只，第二次点回取消', (tester) async {
    final host = await pump(tester, multi: true);
    expect(host.cfg['series'], isNull, reason: '一开始一个都没选');

    await tester.tap(find.text('燕之翼'));
    await tester.pumpAndSettle();
    expect(host.cfg['series'], <int>[150010001]);

    await tester.tap(find.text('青雀凝华'));
    await tester.pumpAndSettle();
    expect(
      host.cfg['series'],
      <int>[150010001, 150010002],
      reason: '多选要能累加，写回按列表顺序',
    );
    expect(find.text('已选 2/2'), findsOneWidget);

    await tester.tap(find.text('燕之翼'));
    await tester.pumpAndSettle();
    expect(host.cfg['series'], <int>[150010002], reason: '再点一下 = 取消选中');
  });

  testWidgets('单选：点第二行会替换第一行，写回仍是 int', (tester) async {
    final host = await pump(tester, multi: false);

    await tester.tap(find.text('燕之翼'));
    await tester.pumpAndSettle();
    expect(host.cfg['series'], 150010001);

    await tester.tap(find.text('青雀凝华'));
    await tester.pumpAndSettle();
    expect(
      host.cfg['series'],
      150010002,
      reason: '单选不能累加；写 int 才不会让称号 / 法宝的旧读取点崩',
    );
  });

  testWidgets('多选：老配置里是 int 也能回显成一个勾', (tester) async {
    final host = await pump(
      tester,
      multi: true,
      initial: <String, Object?>{'series': 150010002},
    );
    expect(find.text('已选 1/2'), findsOneWidget);

    // 再点「燕之翼」→ 两只都在（老的单选值没有被冲掉）。
    await tester.tap(find.text('燕之翼'));
    await tester.pumpAndSettle();
    expect(host.cfg['series'], <int>[150010001, 150010002]);
  });

  testWidgets('170 宽（翅膀弹窗缩窄一半后）不溢出', (tester) async {
    // 用户 2026-11-08 要求「翅膀的对话框全部缩窄 1/2」：原来 340~480，现在与法宝
    // 同档 170~240。这一条钉住最窄的情况 —— 多选框 + 名字 + 「未拥有」小标 + 计数
    // 全塞进 170 时不能撑出黄条（Row 里的名字用省略号收）。
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 170,
              child: _PickerHost(
                multi: true,
                initial: <String, Object?>{'series': 150010001},
              ),
            ),
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull, reason: '窄宽度下不许 RenderFlex 溢出');
    expect(find.text('已选 1/2'), findsOneWidget);
  });
}

/// 把选择器挂在一个能持有草稿的宿主上（回调是 `onChanged(json)`，
/// 直接改测试文件里的局部变量会被 testWidgets 的闭包生命周期坑到）。
class _PickerHost extends StatefulWidget {
  const _PickerHost({required this.multi, this.initial = const <String, Object?>{}});

  final bool multi;
  final Map<String, Object?> initial;

  @override
  State<_PickerHost> createState() => _PickerHostState();
}

class _PickerHostState extends State<_PickerHost> {
  late Map<String, Object?> cfg = <String, Object?>{...widget.initial};

  @override
  Widget build(BuildContext context) => ListPickerEditor(
    options: const <PickerOption>[
      PickerOption(value: 150010001, title: '燕之翼', note: '未拥有'),
      PickerOption(value: 150010002, title: '青雀凝华', note: '未拥有'),
    ],
    config: cfg,
    onChanged: (v) => setState(() => cfg = v),
    header: '翅膀',
    multi: widget.multi,
  );
}
