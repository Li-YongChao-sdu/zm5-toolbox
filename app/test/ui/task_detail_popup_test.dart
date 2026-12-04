import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/tasks/task.dart';
import 'package:zm5/ui/pages/daily_page.dart';
import 'package:zm5/ui/theme.dart';

/// 日常页详情弹层（状态芯片右侧 ⓘ）：**内容超长时可下滑查看**，且样式（padding /
/// 字号 / 行距 / 配色）与短内容时**完全一致**。
void main() {
  Widget host(TaskDetail detail) => MaterialApp(
        theme: buildTheme(),
        home: Builder(
          builder: (c) => Center(
            child: ElevatedButton(
              onPressed: () =>
                  showTaskDetailPopup(c, const Offset(200, 200), detail),
              child: const Text('open'),
            ),
          ),
        ),
      );

  Future<void> openHost(WidgetTester tester, TaskDetail detail) async {
    await tester.pumpWidget(host(detail));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  testWidgets('短内容：滚动区按内容收高（不撑满上限）', (tester) async {
    const detail = TaskDetail(
      <DetailGroup>[
        DetailGroup('日档位', <DetailRow>[
          DetailRow('30 点', '已领', DetailTone.done),
          DetailRow('60 点', '可领', DetailTone.claimable),
        ]),
      ],
      summary: '日 60 点',
    );
    await openHost(tester, detail);

    final sv = find.byType(SingleChildScrollView);
    expect(sv, findsOneWidget);
    expect(tester.getSize(sv).height, lessThan(320.0),
        reason: '内容不长就按内容收高，不留一大片空白');
    expect(find.text('日 60 点'), findsOneWidget);
  });

  testWidgets('长内容（如盛典）：内部滚动区封顶 320，能下滑查看全部', (tester) async {
    final rows = <DetailRow>[
      for (var i = 1; i <= 25; i++) DetailRow('任务$i', '可领', DetailTone.claimable),
    ];
    final detail = TaskDetail(
      <DetailGroup>[DetailGroup('盛典任务', rows)],
      summary: '已领 0/25',
    );
    await openHost(tester, detail);

    final sv = find.byType(SingleChildScrollView);
    expect(sv, findsOneWidget);
    final h = tester.getSize(sv).height;
    expect(h, lessThanOrEqualTo(320.0), reason: '封顶，不把浮层顶出屏幕');
    expect(h, greaterThan(300.0), reason: '内容超长时滚动区撑到上限');

    // 列表尾部的行仍在树里（SingleChildScrollView 不懒构建）→ 下滑能看到。
    expect(find.text('任务25'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('宽度自适应：内容很短按下限 300', (tester) async {
    const short = TaskDetail(
      <DetailGroup>[
        DetailGroup('档', <DetailRow>[DetailRow('1', '已领', DetailTone.done)]),
      ],
      summary: '摘要',
    );
    await openHost(tester, short);
    final sv = tester.getSize(find.byType(SingleChildScrollView));
    expect(sv.width + 24, 300, reason: '内容短 → 宽度下限（左右各 12 内边距）');
  });

  testWidgets('宽度自适应：超长内容封顶令牌 420', (tester) async {
    final longLabel = List<String>.filled(30, '秋枫兑奖券×20').join('、');
    final long = TaskDetail(
      <DetailGroup>[
        DetailGroup('等级奖励', <DetailRow>[
          DetailRow(longLabel, '未购至尊特权', DetailTone.plain),
        ]),
      ],
      summary: '2026秋枫盛典 · 积分 350 / 等级 4',
    );
    await openHost(tester, long);
    final sv = tester.getSize(find.byType(SingleChildScrollView));
    expect(sv.width + 24, 420, reason: '封顶走令牌，不许硬编码 ≥430');
    expect(tester.takeException(), isNull);
  });

  testWidgets('样式不变：外层 padding=12、正文/标签字号=12、summary 字号=12', (tester) async {
    const detail = TaskDetail(
      <DetailGroup>[
        DetailGroup('日档位', <DetailRow>[
          DetailRow('30 点', '已领', DetailTone.done),
        ]),
      ],
      summary: '摘要',
    );
    await openHost(tester, detail);

    final pad = tester.widget<Padding>(
      find
          .ancestor(
            of: find.byType(SingleChildScrollView),
            matching: find.byType(Padding),
          )
          .first,
    );
    expect(pad.padding, const EdgeInsets.all(12),
        reason: '外层 padding 完全不变');

    expect(tester.widget<Text>(find.text('30 点')).style!.fontSize, 12);
    expect(tester.widget<Text>(find.text('已领')).style!.fontSize, 12);
    expect(tester.widget<Text>(find.text('日档位')).style!.fontSize, 12);
    expect(tester.widget<Text>(find.text('摘要')).style!.fontSize, 12);

    // tone 着色仍然生效（done = info 色）。
    final zc = Theme.of(tester.element(find.text('日档位'))).extension<Zm5Colors>()!;
    expect(tester.widget<Text>(find.text('已领')).style!.color, zc.info);
  });

  testWidgets('可复制行：右侧有复制按钮，点了把兑换码写进剪贴板', (tester) async {
    final copied = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied.add('${(call.arguments as Map)['text']}');
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null),
    );

    const detail = TaskDetail(
      <DetailGroup>[
        DetailGroup('赠送码', <DetailRow>[
          DetailRow('柴犬汪', 'ABC123', DetailTone.plain, 'ABC123'),
        ]),
      ],
    );
    await openHost(tester, detail);
    expect(find.byIcon(Icons.copy), findsOneWidget);
    await tester.tap(find.byIcon(Icons.copy));
    await tester.pump();
    expect(copied, <String>['ABC123']);
    await tester.pump(const Duration(seconds: 3));
  });

  // ----- 详情弹层表格（文档：UI-STYLE §13，唯一实现在 task_detail_popup.dart） -----

  testWidgets('表格：6 列表头 + 10 行，全部单元格文本都能渲染', (tester) async {
    final columns = <String>[for (var c = 1; c <= 6; c++) '列$c'];
    final rows = <List<String>>[
      for (var r = 1; r <= 10; r++)
        <String>[for (var c = 1; c <= 6; c++) 'R${r}C$c'],
    ];
    final tones = <List<DetailTone>>[
      for (var r = 1; r <= 10; r++)
        <DetailTone>[
          for (var c = 1; c <= 6; c++)
            c == 1 ? DetailTone.done : DetailTone.plain,
        ],
    ];
    final detail = TaskDetail(
      <DetailGroup>[
        DetailGroup('奖励表', <DetailRow>[],
            table: DetailTable(rows: rows, columns: columns, tones: tones)),
      ],
    );
    await openHost(tester, detail);

    for (final c in columns) {
      expect(find.text(c), findsOneWidget);
    }
    for (final row in rows) {
      for (final cell in row) {
        expect(find.text(cell), findsOneWidget);
      }
    }

    final zc = Theme.of(tester.element(find.text('奖励表')))
        .extension<Zm5Colors>()!;
    final head = tester.widget<Text>(find.text('列1'));
    expect(head.style!.fontSize, 12);
    expect(head.style!.fontWeight, FontWeight.w500);
    expect(head.style!.color, zc.muted);
    expect(tester.widget<Text>(find.text('R1C1')).style!.fontSize, 11.5);
    expect(tester.widget<Text>(find.text('R1C1')).style!.color, zc.info,
        reason: 'tones 首列 done → info 色');
    expect(tester.widget<Text>(find.text('R1C2')).style!.color, zc.muted,
        reason: 'tones 其余 plain → muted 色');
    expect(
      tester.getSize(find.byType(SingleChildScrollView)).width + 24,
      lessThanOrEqualTo(420.0),
      reason: '宽屏表格不超 Density.dialogContentMaxWidth',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('表格：无表头 2 列、末行只有 1 格（奇数格）也能渲染', (tester) async {
    const table = DetailTable(rows: <List<String>>[
      <String>['1 品', '血荆棘×2'],
      <String>['2 品', '灵魂+500'],
      <String>['尾行'],
    ]);
    const detail = TaskDetail(
      <DetailGroup>[DetailGroup('掉落', <DetailRow>[], table: table)],
    );
    await openHost(tester, detail);

    expect(find.text('1 品'), findsOneWidget);
    expect(find.text('血荆棘×2'), findsOneWidget);
    expect(find.text('2 品'), findsOneWidget);
    expect(find.text('灵魂+500'), findsOneWidget);
    expect(find.text('尾行'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('回归：只有 rows 的老 DetailGroup 行为不变（table 默认 null）', (tester) async {
    const detail = TaskDetail(
      <DetailGroup>[
        DetailGroup('日档位', <DetailRow>[
          DetailRow('30 点', '已领', DetailTone.done),
          DetailRow('60 点', '可领', DetailTone.claimable),
        ]),
      ],
      summary: '日 60 点',
    );
    expect(detail.groups.first.table, isNull,
        reason: 'DetailGroup(title, rows) 位置构造仍可用、默认无表格');
    await openHost(tester, detail);

    expect(find.text('日档位'), findsOneWidget);
    expect(find.text('30 点'), findsOneWidget);
    expect(find.text('已领'), findsOneWidget);
    expect(find.text('60 点'), findsOneWidget);
    expect(find.text('可领'), findsOneWidget);
    expect(find.text('日 60 点'), findsOneWidget);
    expect(tester.widget<Text>(find.text('30 点')).style!.fontSize, 12);
    final zc = Theme.of(tester.element(find.text('日档位')))
        .extension<Zm5Colors>()!;
    expect(tester.widget<Text>(find.text('已领')).style!.color, zc.info);
    expect(tester.takeException(), isNull);
  });

  testWidgets('411×914 窄屏：7 列 × 10 行表格不溢出（无 RenderFlex overflowed）',
      (tester) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(411, 914);
    addTearDown(tester.view.reset);

    final columns = <String>[for (var c = 1; c <= 7; c++) '列$c'];
    final rows = <List<String>>[
      for (var r = 1; r <= 10; r++)
        <String>[for (var c = 1; c <= 7; c++) 'R${r}C$c'],
    ];
    final detail = TaskDetail(
      <DetailGroup>[
        DetailGroup('窄屏表', <DetailRow>[],
            table: DetailTable(rows: rows, columns: columns)),
      ],
    );
    await openHost(tester, detail);

    expect(find.text('列7'), findsOneWidget);
    expect(find.text('R10C7'), findsOneWidget);
    expect(
      tester.getSize(find.byType(SingleChildScrollView)).width + 24,
      lessThanOrEqualTo(411 - 16),
      reason: '弹层宽度按屏宽收窄，不溢出 411dp',
    );
    expect(tester.takeException(), isNull,
        reason: '411dp 竖屏下 7 列表格不许 RenderFlex overflowed');
  });
}
