import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/tasks/daily_task.dart';
import 'package:zm5/ui/widgets/magic_weapon_wash/editor.dart';

/// 法宝洗练配置界面：列表 → 加入顺序 → 打开配置勾成长率 / 五行。
///
/// 五行可选数量按品质有上限（`MagicweaponEments[quality].num`）：
/// fixture 里品质 2 / 3 → 最多 2 个；机制说明收口到问号提示，
/// 对话框正文不放「不能回退」大警告（用户 2026-10-22）。
void main() {
  final Map<String, Object?> magicTable = <String, Object?>{
    '210000001': <String, Object?>{
      'id': 210000001,
      'name': '紫金葫芦',
      'growthRate': '32;65',
      'quality': 2,
    },
    '210000002': <String, Object?>{
      'id': 210000002,
      'name': '玉净瓶',
      'growthRate': '40;80',
      'quality': 3,
    },
  };
  final Map<String, Object?> ements = <String, Object?>{
    '1': <String, Object?>{'id': 1, 'num': 2},
    '2': <String, Object?>{'id': 2, 'num': 2},
    '3': <String, Object?>{'id': 3, 'num': 2},
    '5': <String, Object?>{'id': 5, 'num': 3},
  };
  final Map<String, Object?> vip = <String, Object?>{
    '4': <String, Object?>{'id': 4, 'amuletResetNum': 5},
  };
  Object? Function(String) tables() =>
      (t) => switch (t) {
        'Magicweapon' => magicTable,
        'MagicweaponEments' => ements,
        'VIP' => vip,
        _ => null,
      };

  Map<String, Object?> rawInfo() => <String, Object?>{
    'p1': <String, Object?>{
      'equipments': <String, Object?>{
        'amulet': <String, Object?>{
          'entityId': 'a1',
          'id': '210000001',
          'name': '紫金葫芦',
          'level': 3,
          'growthRate': 85,
          'fiveElements': <int>[2],
          'quality': 2,
        },
      },
    },
    'p2': <String, Object?>{
      'equipments': <String, Object?>{
        'amulet': <String, Object?>{
          'entityId': 'a2',
          'id': '210000002',
          'name': '玉净瓶',
          'level': 5,
          'growthRate': 42,
          'fiveElements': '3,4',
          'quality': 3,
        },
      },
    },
    'bag': <String, Object?>{'magicWeapon': null},
  };

  DailyContext ctx() => DailyContext(
    slot: SlotInfo(index: 0),
    serverTime: DateTime(2026, 10, 21, 12),
    catalog: FunctionOpenCatalog(),
    questMap: const <int, dynamic>{},
    passedLevels: null,
    monthCardData: null,
    liveness: 0,
    vipLevel: 4,
    everyDay: const <String, Object?>{},
    rawInfo: rawInfo(),
    tables: tables(),
  );

  testWidgets('桌面：列表 → 加一件 → 配置勾成长率', (tester) async {
    Map<String, Object?> config = <String, Object?>{};
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 900,
            height: 560,
            child: StatefulBuilder(
              builder: (context, setState) => MagicWeaponWashEditor(
                ctx: ctx(),
                config: config,
                onChanged: (v) => setState(() => config = v),
              ),
            ),
          ),
        ),
      ),
    );

    expect(find.text('法宝列表'), findsOneWidget);
    expect(find.text('洗练顺序'), findsOneWidget);
    // 列表行只写「名字 · 等级」，不再带「角色1 / 角色2 / 背包」（用户 2026-10-22）。
    expect(find.text('紫金葫芦 · Lv.3'), findsOneWidget);
    expect(find.text('玉净瓶 · Lv.5'), findsOneWidget);
    expect(find.textContaining('角色1 ·'), findsNothing);
    expect(find.textContaining('背包 ·'), findsNothing);
    expect(find.textContaining('紫金葫芦'), findsOneWidget);
    expect(find.textContaining('玉净瓶'), findsOneWidget);
    expect(find.text('成长率 85 · 五行：青龙'), findsOneWidget);
    expect(find.text('成长率 42 · 五行：玄武/朱雀'), findsOneWidget);

    // 加一件 → 右栏出现洗练顺序行。
    await tester.tap(find.byKey(const ValueKey<String>('magic-add-a1')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey<String>('magic-priority-a1')),
      findsOneWidget,
    );

    // 打开配置：等级跟在法宝名后面，对话框里不再放问号提示
    // （机制说明在任务行标题旁，用户 2026-10-22）。
    await tester.tap(find.byKey(const ValueKey<String>('magic-config-a1')));
    await tester.pumpAndSettle();
    expect(find.text('配置 · 紫金葫芦 Lv.3'), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('magic-rule-hint')),
      findsNothing,
    );
    expect(find.text('当前成长率 85（32~65）'), findsOneWidget);
    expect(find.textContaining('当前五行：青龙'), findsOneWidget);
    expect(find.textContaining('最多可洗出 2 个'), findsOneWidget);

    // 勾成长率并填 50。
    await tester.tap(find.byKey(const ValueKey<String>('magic-growth-check')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey<String>('magic-growth-min')),
      '50',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('magic-rule-done')));
    await tester.pumpAndSettle();

    final rules = (config['rules'] as Map)['a1'] as Map;
    expect(rules['checkGrowth'], isTrue);
    expect(rules['growthMin'], 50);
  });

  testWidgets('配置勾五行：未选元素报错，选完可保存', (tester) async {
    Map<String, Object?> config = <String, Object?>{
      'priority': <String>['a2'],
      'rules': <String, Object?>{
        'a2': <String, Object?>{
          'id': '210000002',
          'name': '玉净瓶',
          'checkGrowth': false,
          'growthMin': 40,
          'checkFive': false,
          'fiveElements': <int>[],
        },
      },
    };
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 900,
            height: 560,
            child: StatefulBuilder(
              builder: (context, setState) => MagicWeaponWashEditor(
                ctx: ctx(),
                config: config,
                onChanged: (v) => setState(() => config = v),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.byKey(const ValueKey<String>('magic-config-a2')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('magic-five-check')));
    await tester.pumpAndSettle();
    expect(find.text('勾选五行后至少选择一个元素'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('magic-five-3')));
    await tester.pumpAndSettle();
    expect(find.text('勾选五行后至少选择一个元素'), findsNothing);
    await tester.tap(find.byKey(const ValueKey<String>('magic-rule-done')));
    await tester.pumpAndSettle();

    final rules = (config['rules'] as Map)['a2'] as Map;
    expect(rules['checkFive'], isTrue);
    expect(rules['fiveElements'], <int>[3]);
  });

  testWidgets('五行按品质上限：选满置灰、超配旧配置打开时裁剪', (tester) async {
    // 旧配置选了 3 个五行，超出品质 3 的上限（2 个）→ 打开时裁成 2 个。
    Map<String, Object?> config = <String, Object?>{
      'priority': <String>['a2'],
      'rules': <String, Object?>{
        'a2': <String, Object?>{
          'id': '210000002',
          'name': '玉净瓶',
          'checkGrowth': false,
          'growthMin': 40,
          'checkFive': true,
          'fiveElements': <int>[1, 2, 3],
        },
      },
    };
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 900,
            height: 560,
            child: StatefulBuilder(
              builder: (context, setState) => MagicWeaponWashEditor(
                ctx: ctx(),
                config: config,
                onChanged: (v) => setState(() => config = v),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.byKey(const ValueKey<String>('magic-config-a2')));
    await tester.pumpAndSettle();
    // 裁剪后只剩前 2 个，不再报「超出上限」。
    expect(find.text('五行最多选 2 个（品质上限）'), findsNothing);
    final chip4 = tester.widget<FilterChip>(
      find.byKey(const ValueKey<String>('magic-five-4')),
    );
    expect(chip4.onSelected, isNull, reason: '选满品质上限后未选中的置灰');
    // 已选的还能点掉。
    final chip1 = tester.widget<FilterChip>(
      find.byKey(const ValueKey<String>('magic-five-1')),
    );
    expect(chip1.onSelected, isNotNull);

    await tester.tap(find.byKey(const ValueKey<String>('magic-rule-done')));
    await tester.pumpAndSettle();
    final rules = (config['rules'] as Map)['a2'] as Map;
    expect(rules['fiveElements'], <int>[1, 2]);
  });

  testWidgets('窄屏：列表 / 顺序可切换，不溢出', (tester) async {
    await tester.binding.setSurfaceSize(const Size(411, 914));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    Map<String, Object?> config = <String, Object?>{
      'priority': <String>['a1'],
      'rules': <String, Object?>{
        'a1': <String, Object?>{
          'id': '210000001',
          'name': '紫金葫芦',
          'checkGrowth': true,
          'growthMin': 50,
        },
      },
    };
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => MagicWeaponWashEditor(
              ctx: ctx(),
              config: config,
              onChanged: (v) => setState(() => config = v),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(
      find.byKey(const ValueKey<String>('magic-tab-priority')),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const ValueKey<String>('magic-tab-priority')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey<String>('magic-priority-a1')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });
}
