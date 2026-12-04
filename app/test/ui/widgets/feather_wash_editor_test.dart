import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/domain/feather.dart';
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/tasks/daily_task.dart';
import 'package:zm5/ui/widgets/feather_wash/editor.dart';
import 'package:zm5/ui/widgets/hint_icon.dart';

/// 羽毛洗练配置界面：
/// * 左栏只列已镶嵌羽毛，词条全显示（不折叠 +N）；
/// * 右栏洗练顺序可拖拽，行内「配置」打开详情弹窗；
/// * 详情弹窗里能看到每个词条的实际品质区间；
/// * 窄屏不溢出，列表 / 顺序可切换。
void main() {
  final Map<String, Object?> featherTable = <String, Object?>{
    '160000002': <String, Object?>{
      'id': 80000002,
      'name': '蓝凫之羽',
      'quality': 2,
      'attributeNum': 2,
      'atk': '10;65',
      'critical': '20;129',
      'hpMax': '100;647',
    },
    '160000003': <String, Object?>{
      'id': 80000003,
      'name': '紫燕之羽',
      'quality': 3,
      'attributeNum': 3,
      'atk': '26;120',
      'critical': '53;240',
      'hpMax': '263;1200',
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
    'hpMax': <String, Object?>{
      'v1': 242,
      'v2': 593,
      'v3': 1107,
      'v4': 1795,
      'v5': 2652,
      'v6': 4029,
    },
  };
  final Map<String, Object?> vip = <String, Object?>{
    '8': <String, Object?>{
      'id': 8,
      'featherResetNum': 3,
      'isFeatherResetKeep': 1,
    },
  };
  final Map<String, Object?> powerAttribute = <String, Object?>{
    '1': <String, Object?>{'hpMax': 1, 'mpMax': 2, 'atk': 12, 'critical': 6},
  };
  Object? Function(String) tables() =>
      (t) => switch (t) {
        'Feather' => featherTable,
        'QualityColor' => quality,
        'VIP' => vip,
        'PowerAttribute' => powerAttribute,
        _ => null,
      };

  final feather = OwnedFeather(
    entityId: 'e1',
    id: '160000002',
    name: '蓝凫之羽',
    quality: 2,
    attributeNum: 2,
    attrs: <String, int>{'atk': 10, 'critical': 20},
    role: 'p1',
    pos: 0,
    wingKey: 'p1:w1',
    wingLabel: '角色1 · 蓝凫之翼',
    wingIndex: 0,
  );
  final feather2 = OwnedFeather(
    entityId: 'e2',
    id: '160000003',
    name: '紫燕之羽',
    quality: 3,
    attributeNum: 3,
    attrs: <String, int>{'atk': 26, 'critical': 53, 'hpMax': 263},
    role: 'p2',
    pos: 1,
    wingKey: 'p2:w2',
    wingLabel: '角色2 · 紫燕之翼',
    wingIndex: 1,
  );

  DailyContext ctx({List<OwnedFeather>? feathers}) => DailyContext(
    slot: SlotInfo(index: 0),
    serverTime: DateTime(2026, 10, 21, 12),
    catalog: FunctionOpenCatalog(),
    questMap: const <int, dynamic>{},
    passedLevels: null,
    monthCardData: null,
    liveness: 0,
    vipLevel: 8,
    everyDay: const <String, Object?>{},
    feathers: feathers ?? <OwnedFeather>[feather, feather2],
    feathersKnown: true,
    tables: tables(),
  );

  /// 点翅膀 tab：紧凑 tab 条一行放不下时标签会被裁在滚动区外，
  /// 先滚到可见再点（真实用户就是点箭头 / 拖动）。
  Future<void> tapWing(WidgetTester tester, String key) async {
    final f = find.byKey(ValueKey<String>('feather-wing-$key'));
    await tester.ensureVisible(f);
    await tester.pumpAndSettle();
    await tester.tap(f);
    await tester.pumpAndSettle();
  }

  testWidgets('桌面：词条全显示 → 加两根 → 拖拽 → 配置品质区间/锁定', (tester) async {
    Map<String, Object?> config = <String, Object?>{};
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 900,
            height: 560,
            child: StatefulBuilder(
              builder: (context, setState) => FeatherWashEditor(
                ctx: ctx(),
                config: config,
                onChanged: (v) => setState(() => config = v),
              ),
            ),
          ),
        ),
      ),
    );

    expect(find.text('羽毛列表'), findsOneWidget);
    expect(find.text('洗练顺序'), findsOneWidget);
    expect(find.text('全部羽毛'), findsNothing);
    expect(find.text('今日免费 3/3'), findsNothing, reason: '顶部状态条已移除');
    expect(find.textContaining('蓝凫之羽'), findsOneWidget);
    expect(find.textContaining('紫燕之羽'), findsNothing, reason: '默认停在 p1 翅膀');
    expect(find.textContaining('战力 +240'), findsOneWidget);

    // 左栏词条全显示：紫燕之羽有 3 条，不能只显示前 2 条。
    expect(find.text('攻击 '), findsWidgets);
    expect(find.text('暴击 '), findsWidgets);

    // 左栏翅膀 tab：p1 / p2 都能切，切到 p2 才能看到紫燕之羽。
    expect(
      find.byKey(const ValueKey<String>('feather-wing-p1:w1')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('feather-wing-p2:w2')),
      findsOneWidget,
    );
    await tapWing(tester, 'p2:w2');
    expect(find.textContaining('紫燕之羽'), findsOneWidget);
    expect(find.text('生命 '), findsOneWidget);

    await tapWing(tester, 'p1:w1');
    await tester.tap(find.byKey(const ValueKey<String>('feather-add-e1')));
    await tester.pumpAndSettle();
    await tapWing(tester, 'p2:w2');
    await tester.tap(find.byKey(const ValueKey<String>('feather-add-e2')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey<String>('feather-priority-e1')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('feather-priority-e2')),
      findsOneWidget,
    );
    // 右栏同样显示完整词条：紫燕之羽的「生命」在左右各出现一次。
    expect(find.text('生命 '), findsNWidgets(2));

    // 拖拽手柄存在；直接触发排序回调，避开手势抖动。
    expect(
      find.byKey(const ValueKey<String>('feather-drag-e1')),
      findsOneWidget,
    );
    final list = tester.widget<ReorderableListView>(
      find.byType(ReorderableListView),
    );
    list.onReorderItem!(1, 0);
    await tester.pumpAndSettle();
    expect((config['priority'] as List).cast<String>(), <String>['e2', 'e1']);

    // 点配置按钮打开详情弹窗。
    await tester.tap(find.byKey(const ValueKey<String>('feather-config-e1')));
    await tester.pumpAndSettle();
    expect(find.text('配置 · 蓝凫之羽'), findsOneWidget);
    // 问号提示不在对话框里（已挪到任务行标题旁，用户 2026-10-22）。
    expect(
      find.byKey(const ValueKey<String>('feather-rule-hint')),
      findsNothing,
    );
    expect(find.text('当前词条（勾选 = 锁定）'), findsOneWidget);

    // 加一条达标条件；默认选中当前已有的攻击，品质区间随条件显示。
    await tester.tap(
      find.byKey(const ValueKey<String>('feather-keep-add-empty')),
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey<String>('feather-keep-0')),
      findsOneWidget,
    );
    // 攻击 10~65 + 门槛 24/60/111... → 普通 10~23、优秀 24~59、精良 60~65。
    expect(find.text('普通 10~23'), findsOneWidget);
    expect(find.text('优秀 24~59'), findsOneWidget);
    expect(find.text('精良 60~65'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey<String>('feather-keep-0-q1')));
    await tester.pumpAndSettle();

    // 锁定暴击（不要锁正在当保留条件的攻击），然后完成。
    await tester.tap(
      find.byKey(const ValueKey<String>('feather-lock-critical')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('feather-rule-done')));
    await tester.pumpAndSettle();

    final rules = (config['rules'] as Map)['e1'] as Map;
    expect(rules['lock'], <String>['critical']);
    final keep = (rules['keep'] as List).single as Map;
    expect(keep['min'], 24);
    expect(keep['max'], 65);
  });

  testWidgets('全自动模式：只读预览（只列角色1翅膀、目标词条/档位），隐藏自定义面板', (
    tester,
  ) async {
    Map<String, Object?> config = <String, Object?>{'mode': 'auto'};
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 900,
            height: 560,
            child: StatefulBuilder(
              builder: (context, setState) => FeatherWashEditor(
                ctx: ctx(),
                config: config,
                onChanged: (v) => setState(() => config = v),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 只读预览：没有左列表 / 右洗练顺序。
    expect(find.text('羽毛列表'), findsNothing);
    expect(find.text('洗练顺序'), findsNothing);
    expect(find.byKey(const ValueKey<String>('feather-mode')), findsOneWidget);
    // 只列角色1的蓝凫之羽，角色2的紫燕之羽不出现。
    expect(find.textContaining('1. 蓝凫之羽'), findsOneWidget);
    expect(find.textContaining('紫燕之羽'), findsNothing);
    expect(find.textContaining('目标：'), findsOneWidget);
    expect(find.textContaining('攻击 '), findsWidgets);
    expect(find.textContaining('暴击 '), findsWidgets);
    // 全自动模式右侧有说明按钮。
    expect(find.byType(HintIcon), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('窄屏 411dp：列表/顺序可切换，配置弹窗不溢出', (tester) async {
    await tester.binding.setSurfaceSize(const Size(411, 914));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    Map<String, Object?> config = <String, Object?>{
      'priority': <String>['e1'],
      'rules': <String, Object?>{
        'e1': <String, Object?>{
          'id': '160000002',
          'name': '蓝凫之羽',
          'lock': <String?>[],
          'keep': <Object?>[
            <String, Object?>{'attr': 'atk', 'min': 60, 'max': 65},
          ],
        },
      },
    };
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => FeatherWashEditor(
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

    await tester.tap(
      find.byKey(const ValueKey<String>('feather-tab-priority')),
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey<String>('feather-priority-e1')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);

    await tester.tap(find.byKey(const ValueKey<String>('feather-config-e1')));
    await tester.pumpAndSettle();
    expect(find.text('配置 · 蓝凫之羽'), findsOneWidget);
    expect(find.text('精良 60~65'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
