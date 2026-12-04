import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/domain/wash.dart';
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/tasks/daily_task.dart';
import 'package:zm5/ui/widgets/formation_wash/editor.dart';

/// 阵法洗练配置界面：
/// * 左栏按**阵法**分 tab：一个阵盘 = 一套阵法（4 件普通精魄 + 阴 / 阳阵眼），
///   不再按「普通精魄 / 阵眼」分（用户 2026-10-22）；
/// * `isWash == 0` 的阵旗不能加入；
/// * 右栏洗练顺序 + 两池免费次数；
/// * 行内「配置」打开详情弹窗；
/// * 窄屏列表 / 顺序可切换。
void main() {
  final Map<String, Object?> flagTable = <String, Object?>{
    '220030101': <String, Object?>{
      'id': 110015001,
      'name': '极金血魄',
      'part': '1',
      'pos': '101',
      // 存档条目只有 id；阵盘真名靠这张表的 `partName` 反查。
      'partName': '血魄·极金阵眼',
      'isWash': 1,
      'quality': 4,
      'attributeNum': 3,
      'atk': '10;120',
      'critical': '20;240',
    },
    '220030105': <String, Object?>{
      'id': 110015005,
      'name': '极金阵眼·阴',
      'part': '1',
      'pos': '501',
      'partName': '极金阵眼·阴',
      'isWash': 2,
      'quality': 4,
      'attributeNum': 6,
      'atk': '20;200',
      'critical': '40;300',
    },
    '220010101': <String, Object?>{
      'id': 110005001,
      'name': '极土血魄',
      'part': '1',
      'pos': '102',
      'partName': '血魄·极土阵眼',
      'isWash': 0,
      'quality': 2,
      'attributeNum': 1,
      'atk': '10;75',
    },
  };
  final Map<String, Object?> quality = <String, Object?>{
    'atk': <String, Object?>{
      'v1': 24,
      'v2': 60,
      'v3': 111,
      'v4': 180,
      'v5': 265,
      'v6': 403,
    },
    'critical': <String, Object?>{
      'v1': 49,
      'v2': 119,
      'v3': 222,
      'v4': 359,
      'v5': 531,
      'v6': 807,
    },
  };
  final Map<String, Object?> vip = <String, Object?>{
    '8': <String, Object?>{
      'id': 8,
      'formationResetNum': 3,
      'formation2ResetNum': 2,
    },
  };
  Object? Function(String) tables() =>
      (t) => switch (t) {
        'FormationFlag' => flagTable,
        'QualityColor' => quality,
        'VIP' => vip,
        _ => null,
      };

  Map<String, Object?> rawInfo() => <String, Object?>{
    'formation': <String, Object?>{
      '101': <String, Object?>{
        'entityId': 'e1',
        'id': '220030101',
        'part': '101',
        'atk': 10,
        'critical': 20,
      },
      '501': <String, Object?>{
        'entityId': 'e2',
        'id': '220030105',
        'part': '501',
        'atk': 30,
        'critical': 50,
      },
      '102': <String, Object?>{
        'entityId': 'e3',
        'id': '220010101',
        'part': '102',
        'atk': 10,
      },
    },
  };

  DailyContext ctx() => DailyContext(
    slot: SlotInfo(index: 0),
    serverTime: DateTime(2026, 10, 21, 12),
    catalog: FunctionOpenCatalog(),
    questMap: const <int, dynamic>{},
    passedLevels: null,
    monthCardData: null,
    liveness: 0,
    vipLevel: 8,
    everyDay: const <String, Object?>{},
    rawInfo: rawInfo(),
    tables: tables(),
  );

  Widget host(
    Map<String, Object?> config,
    ValueChanged<Map<String, Object?>> onChanged, {
    double width = 900,
    double height = 560,
  }) => MaterialApp(
    home: Scaffold(
      body: SizedBox(
        width: width,
        height: height,
        child: StatefulBuilder(
          builder: (context, setState) => FormationWashEditor(
            ctx: ctx(),
            config: config,
            onChanged: (v) => setState(() {
              config = v;
              onChanged(v);
            }),
          ),
        ),
      ),
    ),
  );

  testWidgets('桌面：按阵法分 tab → 加入顺序 → 打开配置弹窗', (tester) async {
    Map<String, Object?> config = <String, Object?>{};
    await tester.pumpWidget(host(config, (v) => config = v));

    expect(find.text('精魄列表'), findsOneWidget);
    expect(find.text('洗练顺序'), findsOneWidget);
    // 不再按「普通精魄 / 阵眼」分栏，改成按阵法（阵盘）分 tab。
    expect(find.text('普通精魄'), findsNothing);
    // 阵盘用配置表里的真名（`极金阵眼` → `极金阵盘`），不是「第N阵盘」。
    expect(find.text('极金阵盘 · 2'), findsOneWidget);
    expect(find.text('极土阵盘 · 1'), findsOneWidget);
    expect(find.textContaining('今日免费'), findsOneWidget);
    expect(find.textContaining('普通 3 次'), findsOneWidget);

    // 默认停在第一个阵法：同一栏里既有血魄，也有阵眼（阴 / 阳）。
    // 行内只写精魄名（名字已经带部件，不再拼「血魄 · 」前缀）。
    expect(find.text('极金血魄'), findsOneWidget);
    expect(find.text('极金阵眼·阴'), findsOneWidget);
    // 另一个阵法的精魄不显示。
    expect(
      find.byKey(const ValueKey<String>('formation-row-e3')),
      findsNothing,
    );
    expect(find.text('不能洗练'), findsNothing);

    // 同阵法里的普通精魄和阵眼直接加，不用来回切 tab。
    await tester.tap(find.byKey(const ValueKey<String>('formation-add-e1')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey<String>('formation-priority-e1')),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey<String>('formation-add-e2')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey<String>('formation-priority-e2')),
      findsOneWidget,
    );

    // 切到第 2 个阵法：那里的精魄 isWash == 0，列出但不可加入。
    await tester.tap(
      find.byKey(const ValueKey<String>('formation-tab-g2')),
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey<String>('formation-row-e3')),
      findsOneWidget,
    );
    expect(find.text('不能洗练'), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('formation-add-e3')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey<String>('formation-row-e1')),
      findsNothing,
    );
    // 回到第一个阵法，才能打开 e2 的配置弹窗。
    await tester.tap(
      find.byKey(const ValueKey<String>('formation-tab-g1')),
    );
    await tester.pumpAndSettle();

    final cfg = WashConfig.fromJson(config);
    expect(cfg.priority, <String>['e1', 'e2']);

    // 打开配置弹窗：能加条件、能勾锁定；问号提示不在对话框里（在任务行）。
    await tester.tap(find.byKey(const ValueKey<String>('formation-config-e2')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey<String>('formation-rule-hint')),
      findsNothing,
    );
    await tester.tap(
      find.byKey(const ValueKey<String>('formation-keep-add-empty')),
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey<String>('formation-keep-0')),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey<String>('formation-rule-done')));
    await tester.pumpAndSettle();

    final saved = WashConfig.fromJson(config);
    expect(saved.rules['e2']!.keep, hasLength(1));
  });

  testWidgets('窄屏：列表 / 洗练顺序可切换', (tester) async {
    Map<String, Object?> config = <String, Object?>{};
    await tester.pumpWidget(
      host(config, (v) => config = v, width: 400, height: 600),
    );

    expect(
      find.byKey(const ValueKey<String>('formation-tabs')),
      findsOneWidget,
    );
    expect(find.text('极金阵盘 · 2'), findsOneWidget);
    expect(find.text('从左边把要洗的精魄加进来'), findsNothing);

    await tester.tap(
      find.byKey(const ValueKey<String>('formation-tab-priority')),
    );
    await tester.pumpAndSettle();
    expect(find.text('从左边把要洗的精魄加进来'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('formation-tab-list')));
    await tester.pumpAndSettle();
    expect(find.text('极金血魄'), findsOneWidget);
  });
}
