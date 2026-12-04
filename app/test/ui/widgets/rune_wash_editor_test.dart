import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/tasks/daily_task.dart';
import 'package:zm5/ui/widgets/rune_wash/editor.dart';

/// 符魂洗练配置界面：
/// * 左栏按法宝分 tab，只列该法宝上已镶嵌的灵符；
/// * 右栏洗练顺序可加 / 移除，行内「配置」打开详情弹窗；
/// * 详情弹窗没有锁定勾选，只有**单条**「词条 > N」达标条件
///   （用户 2026-10-22：不做可叠加的多条条件）。
void main() {
  final Map<String, Object?> runeTable = <String, Object?>{
    '2001': <String, Object?>{
      'id': 2001,
      'name': '火符',
      'quality': 2,
      'attributeNum': 2,
      'attributes': 'atk;hit',
      'atk': '10;65',
      'hit': '5;40',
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
    'hit': <String, Object?>{
      'v1': 9,
      'v2': 20,
      'v3': 40,
      'v4': 70,
      'v5': 100,
      'v6': 150,
    },
  };
  final Map<String, Object?> vip = <String, Object?>{
    '8': <String, Object?>{'id': 8, 'runeResetNum': 3},
  };
  final Map<String, Object?> powerAttribute = <String, Object?>{
    '1': <String, Object?>{'atk': 12, 'hit': 4},
  };
  Object? Function(String) tables() =>
      (t) => switch (t) {
        'Rune' => runeTable,
        'QualityColor' => quality,
        'VIP' => vip,
        'PowerAttribute' => powerAttribute,
        _ => null,
      };

  final Map<String, Object?> info = <String, Object?>{
    'p1': <String, Object?>{
      'equipments': <String, Object?>{
        'amulet': <String, Object?>{
          'entityId': 'm1',
          'id': '1001',
          'name': '乾坤袋',
          'inlay': <Object?, Object?>{
            0: <String, Object?>{
              'type': 'rune',
              'entityId': 'r1',
              'id': '2001',
              'name': '火符',
              'part': 0,
              'atk': 10,
              'hit': 5,
            },
          },
        },
      },
    },
    'p2': <String, Object?>{
      'equipments': <String, Object?>{
        'amulet': <String, Object?>{
          'entityId': 'm2',
          'id': '1002',
          'name': '阴阳镜',
          'inlay': <Object?, Object?>{
            1: <String, Object?>{
              'type': 'rune',
              'entityId': 'r2',
              'id': '2001',
              'name': '水符',
              'part': 1,
              'atk': 30,
              'hit': 8,
            },
          },
        },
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
    rawInfo: info,
    tables: tables(),
  );

  testWidgets('桌面：按法宝切 tab → 加灵符 → 打开配置弹窗加达标条件', (tester) async {
    Map<String, Object?> config = <String, Object?>{};
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 900,
            height: 560,
            child: StatefulBuilder(
              builder: (context, setState) => RuneWashEditor(
                ctx: ctx(),
                config: config,
                onChanged: (v) => setState(() => config = v),
              ),
            ),
          ),
        ),
      ),
    );

    expect(find.text('灵符列表'), findsOneWidget);
    expect(find.text('洗练顺序'), findsOneWidget);
    expect(find.textContaining('剩 3 次免费'), findsOneWidget);
    // 默认停在第一件法宝（乾坤袋），看不到阴阳镜上的水符。
    expect(find.textContaining('火符'), findsOneWidget);
    expect(find.textContaining('水符'), findsNothing);
    expect(find.textContaining('第1孔 · 火符'), findsOneWidget);

    // 切到第二件法宝。
    await tester.tap(find.byKey(const ValueKey<String>('rune-magic-p2:m2')));
    await tester.pumpAndSettle();
    expect(find.textContaining('水符'), findsOneWidget);
    expect(find.textContaining('火符'), findsNothing);

    // 回第一件法宝，把火符加进洗练顺序。
    await tester.tap(find.byKey(const ValueKey<String>('rune-magic-p1:m1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('rune-add-r1')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey<String>('rune-priority-r1')),
      findsOneWidget,
    );
    expect(find.text('未配置'), findsOneWidget);

    // 打开配置弹窗：当前词条没有锁定勾选；达标条件直接就是一行
    // 「词条 大于 N」（默认取攻击、门槛 = 当前值 10）。
    await tester.tap(find.byKey(const ValueKey<String>('rune-config-r1')));
    await tester.pumpAndSettle();
    expect(find.text('配置 · 火符'), findsOneWidget);
    expect(find.text('当前词条'), findsOneWidget);
    // 内容少时弹窗按内容收高，不再撑满 maxHeight（0.76 × 560 ≈ 425）留一大片空白。
    final scroll = find.descendant(
      of: find.byType(Dialog),
      matching: find.byType(ListView),
    );
    expect(tester.getSize(scroll).height, lessThan(330));
    expect(find.text('达标条件（满足才替换）'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('rune-lock-atk')), findsNothing);
    expect(find.byKey(const ValueKey<String>('rune-keep-0')), findsOneWidget);

    // 品质快捷档按 Rune 范围算；点「优秀」= 门槛设到 24 − 1（严格大于，
    // 效果是「至少优秀」）。
    expect(find.text('普通 10~23'), findsOneWidget);
    expect(find.text('优秀 24~59'), findsOneWidget);
    expect(find.text('精良 60~65'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey<String>('rune-keep-0-q1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('rune-rule-done')));
    await tester.pumpAndSettle();

    final rules = (config['rules'] as Map)['r1'] as Map;
    expect(rules['runeAttr'], 'atk');
    expect(rules['runeMin'], 23);
    expect(tester.takeException(), isNull);
  });

  testWidgets('窄屏 411dp：列表 / 顺序可切换，配置弹窗不溢出', (tester) async {
    await tester.binding.setSurfaceSize(const Size(411, 914));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    Map<String, Object?> config = <String, Object?>{
      'priority': <String>['r1'],
      'rules': <String, Object?>{
        'r1': <String, Object?>{
          'id': '2001',
          'name': '火符',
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
            builder: (context, setState) => RuneWashEditor(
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

    await tester.tap(find.byKey(const ValueKey<String>('rune-tab-priority')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey<String>('rune-priority-r1')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);

    // 旧配置（keep 区间）迁成单条条件：攻击 > 60，品质档照常显示。
    await tester.tap(find.byKey(const ValueKey<String>('rune-config-r1')));
    await tester.pumpAndSettle();
    expect(find.text('配置 · 火符'), findsOneWidget);
    expect(find.text('精良 60~65'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
