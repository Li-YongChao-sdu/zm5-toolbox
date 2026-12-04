import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/domain/feather.dart';
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/tasks/daily_task.dart';
import 'package:zm5/tasks/feather_wash.dart';
import 'package:zm5/tasks/task.dart';
import 'package:zm5/ui/theme.dart';
import 'package:zm5/ui/widgets/daily/step_list.dart';
import 'package:zm5/ui/widgets/dialogs/param_dialog.dart';

/// 羽毛洗练的配置弹窗：走通用参数弹窗外壳，正文换成专用编辑器；
/// 点「加入」返回 `{config: {...}}`。
void main() {
  final featherTable = <String, Object?>{
    '160000002': <String, Object?>{
      'id': 80000002,
      'name': '蓝凫之羽',
      'quality': 2,
      'attributeNum': 2,
      'atk': '10;65',
      'critical': '20;129',
    },
  };
  final quality = <String, Object?>{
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
  final vip = <String, Object?>{
    '8': <String, Object?>{
      'id': 8,
      'featherResetNum': 3,
      'isFeatherResetKeep': 1,
    },
  };
  Object? Function(String) tables() =>
      (t) => switch (t) {
        'Feather' => featherTable,
        'QualityColor' => quality,
        'VIP' => vip,
        _ => null,
      };

  final ctx = DailyContext(
    slot: SlotInfo(index: 0),
    serverTime: DateTime(2026, 10, 21, 12),
    catalog: FunctionOpenCatalog(),
    questMap: const <int, dynamic>{},
    passedLevels: null,
    monthCardData: null,
    liveness: 0,
    vipLevel: 8,
    everyDay: const <String, Object?>{},
    feathers: <OwnedFeather>[
      const OwnedFeather(
        entityId: 'e1',
        id: '160000002',
        name: '蓝凫之羽',
        quality: 2,
        attributeNum: 2,
        attrs: <String, int>{'atk': 10, 'critical': 20},
        role: 'p1',
        pos: 0,
      ),
    ],
    feathersKnown: true,
    tables: tables(),
  );

  testWidgets('打开专用编辑器 → 点加入 → 返回 config', (tester) async {
    Map<String, Object?>? result;
    final base = const FeatherWashTask().info;
    final info = resolveTaskInfo(base, ctx);
    final initial = <String, Object?>{
      'config': <String, Object?>{
        'priority': <String>['e1'],
        'rules': <String, Object?>{
          'e1': <String, Object?>{
            'id': '160000002',
            'name': '蓝凫之羽',
            'lock': <String?>[],
            'keep': <Object?>[
              <String, Object?>{'attr': 'atk', 'min': 10, 'max': 65},
            ],
          },
        },
      },
    };

    await tester.pumpWidget(
      MaterialApp(
        theme: buildDarkTheme(),
        home: Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: FilledButton(
                onPressed: () async {
                  result = await showParamDialog(
                    context,
                    info: info,
                    mode: ParamDialogMode.add,
                    ctx: ctx,
                    current: initial,
                  );
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.text('羽毛洗练 · 加入方案'), findsOneWidget);
    expect(find.text('洗练顺序'), findsOneWidget);
    expect(find.textContaining('蓝凫之羽'), findsWidgets);

    await tester.tap(find.text('加入'));
    await tester.pumpAndSettle();

    expect(result, isNotNull);
    final cfg = FeatherWashConfig.fromJson(result!['config']);
    expect(cfg.priority, <String>['e1']);
    expect(cfg.rules['e1']!.keep.single.max, 65);
  });
}
