import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/services/dungeon_catalog.dart';
import 'package:zm5/tasks/task.dart';
import 'package:zm5/ui/theme.dart';
import 'package:zm5/ui/widgets/dungeon_editor.dart';

/// 刷图编辑器 · 配置对话框的**初值口径**（2026-10-25 重构，用户拍板）。
///
/// 规则只有两条：
/// * **加入方案 / 立即执行** → 弹窗初值 = **这一关的默认值**（每次都是，不记上次）；
/// * **编辑已有步骤**（左栏「参数配置」）→ 落盘值（不走这个组件）。
///
/// 之前这里断言的是"再点同一行 + 仍是刚才的值"，那是把一次选择固化成默认值，
/// 用户明确否掉了 —— 现在反着测：第二次必须回到默认。
void main() {
  DungeonLevelRow row(int id, String name) => DungeonLevelRow(
    id: id,
    name: name,
    tierName: '普通',
    areaName: '瑶池仙境',
    band: 1,
    needLevel: 1,
    prevText: '—',
    dailyText: '—',
    disabledReason: '',
    hasStar: false,
  );

  DungeonCatalog catalog() {
    final normal = DungeonTier(name: '普通', difficult: 0);
    final area = DungeonAreaGroup(name: '瑶池仙境', bandFrom: 1, bandTo: 1);
    area.bands.add(
      DungeonBand(1)..levels.addAll(<DungeonLevelRow>[
        row(1, '碧玉径'),
        row(2, '邀月廊'),
      ]),
    );
    normal.areas.add(area);
    return DungeonCatalog(<DungeonTier>[normal]);
  }

  /// 默认值**按关卡不同**：1 号关 10 秒 / 2 号关 20 秒（模拟三星时间不同）。
  List<TaskParam> paramsOf(int mid) => <TaskParam>[
    const TaskParam(key: 'mid', label: '关卡', kind: TaskParamKind.int),
    const TaskParam(
      key: 'times',
      label: '刷图次数',
      kind: TaskParamKind.int,
      def: 1,
      min: 1,
      max: 999,
    ),
    TaskParam(
      key: 'clearSec',
      label: '刷图时间',
      kind: TaskParamKind.int,
      def: mid == 2 ? 20 : 10,
      min: 1,
      max: 600,
    ),
  ];

  Future<List<Map<String, Object?>>> pumpEditor(WidgetTester tester) async {
    final submits = <Map<String, Object?>>[];
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: buildLightTheme(),
          home: Scaffold(
            body: SizedBox(
              width: 900,
              height: 700,
              child: DungeonRunEditor(
                catalog: catalog(),
                submitKinds: const <DungeonEditorSubmit>[
                  DungeonEditorSubmit.add,
                ],
                onSubmit: (v, _) => submits.add(v),
                // 宿主按**这一关**现算 schema（真实实现见 `content.dart::dungeonEditor`
                // 的 `configFor`：只把 mid 放进 ctx，不放任何历史参数）。
                configFor: (mid) => (
                  info: TaskInfo(
                    type: 'dungeon_run',
                    title: '刷图',
                    description: '',
                    params: paramsOf(mid),
                  ),
                  ctx: null,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return submits;
  }

  TextFormField field(WidgetTester tester, String key) => tester.widget<TextFormField>(
    find.byKey(ValueKey<String>('field-$key')),
  );

  testWidgets('初值 = 这一关的默认值；改完确认后，再点同一行 + 又回到默认值', (tester) async {
    final submits = await pumpEditor(tester);

    // 第一次：点第 1 行的 + → 默认 10 秒。
    await tester.tap(find.byKey(const ValueKey<String>('dungeon-row-add-1')));
    await tester.pumpAndSettle();
    expect(field(tester, 'clearSec').initialValue, '10', reason: '首次打开是这一关的默认值');

    // 改成 200 → 加入方案。
    await tester.enterText(
      find.byKey(const ValueKey<String>('field-clearSec')),
      '200',
    );
    await tester.pump();
    await tester.tap(
      find.descendant(of: find.byType(Dialog), matching: find.text('加入方案')),
    );
    await tester.pumpAndSettle();

    expect(submits.single['mid'], 1);
    expect(submits.single['clearSec'], 200, reason: '提交的是刚配好的值');

    // 第二次：再点同一行 + → **回到默认 10**（不记忆上一次）。
    await tester.tap(find.byKey(const ValueKey<String>('dungeon-row-add-1')));
    await tester.pumpAndSettle();
    expect(
      field(tester, 'clearSec').initialValue,
      '10',
      reason: '「加入方案」永远从默认值起，不记上次填了什么',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('每个关卡的默认值各自不同（2 号关 20 秒，不是 1 号关的 10 秒）', (tester) async {
    await pumpEditor(tester);

    await tester.tap(find.byKey(const ValueKey<String>('dungeon-row-add-2')));
    await tester.pumpAndSettle();
    expect(field(tester, 'clearSec').initialValue, '20');
    expect(
      field(tester, 'times').initialValue,
      '1',
      reason: '次数也是这一关的默认（真实实现按今日剩余免费次数）',
    );
  });
}
