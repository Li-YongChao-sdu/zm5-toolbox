import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/tasks/card_house.dart';
import 'package:zm5/tasks/task.dart';
import 'package:zm5/ui/theme.dart';
import 'package:zm5/ui/widgets/daily/step_list.dart';
import 'package:zm5/ui/widgets/dialogs.dart';
import 'package:zm5/ui/widgets/hint_icon.dart';

/// 藏宝洞 / 镇妖塔这类副本弹窗里的**时光能量兑换行**（用户 2026-11-12）。
///
/// 形态：`时光能量兑换次数 ? [框] [换满]` 一行；411dp 竖屏也要放得下。
/// 任务侧读 `exchangeFull`（隐藏键），所以「加入方案」的结果里必须带上它。
void main() {
  Object? Function(String) tables() => (t) => switch (t) {
    'Common' => <String, Object?>{
      '1': <String, Object?>{
        'cardChallengeMaxNum': 5,
        'cardChallengeTicket': 100,
        'timeEnergyMax': 12,
      },
    },
    // 藏宝洞（type=1）能用时光能量换次数。
    'TimeEnergy' => <String, Object?>{
      '7': <String, Object?>{
        'id': 7,
        'name': '藏宝洞挑战次数',
        'type': 1,
        'order': 1,
        'consume_count': 1,
        'weekChangeNum': 20,
        'showLevel': 1,
        'showDungeonId': -1,
      },
    },
    _ => null,
  };

  DailyContext ctx() => DailyContext(
    slot: SlotInfo(index: 0, roleLevel: 100),
    serverTime: DateTime(2026, 11, 12),
    catalog: FunctionOpenCatalog(),
    questMap: const {},
    passedLevels: const {},
    monthCardData: null,
    liveness: 0,
    tables: tables(),
    everyDay: const <String, Object?>{},
  );

  Future<void> open(
    WidgetTester tester, {
    required void Function(Map<String, Object?>?) onResult,
  }) async {
    tester.view.physicalSize = const Size(411, 914);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final c = ctx();
    final info = resolveTaskInfo(const CardHouseTask().info, c);
    await tester.pumpWidget(MaterialApp(
      theme: buildLightTheme(),
      home: Builder(
        builder: (context) => Center(
          child: TextButton(
            onPressed: () async {
              onResult(
                await showParamDialog(
                  context,
                  info: info,
                  ctx: c,
                  mode: ParamDialogMode.add,
                ),
              );
            },
            child: const Text('打开'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
  }

  testWidgets('411dp：兑换行一行放下，问号紧贴标签', (tester) async {
    await open(tester, onResult: (_) {});
    expect(find.text('时光能量兑换次数'), findsOneWidget);
    final field = find.byKey(const ValueKey<String>('field-exchangeTimes'));
    final full = find.byKey(const ValueKey<String>('switch-exchangeFull'));
    expect(field, findsOneWidget);
    expect(full, findsOneWidget);
    expect(
      (tester.getCenter(field).dy - tester.getCenter(full).dy).abs(),
      lessThan(2),
      reason: '次数框和换满在同一行',
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey<String>('label-exchangeTimes')),
        matching: find.byType(HintIcon),
      ),
      findsOneWidget,
      reason: '问号在 label 块里，不是单独悬在右边',
    );
    expect(tester.takeException(), isNull, reason: '窄屏不许溢出');
  });

  testWidgets('开「换满」后加入方案：隐藏键 exchangeFull 一起存', (tester) async {
    Map<String, Object?>? result;
    await open(tester, onResult: (r) => result = r);
    await tester.tap(find.byKey(const ValueKey<String>('switch-exchangeFull')));
    await tester.pump();
    await tester.tap(find.text('加入'));
    await tester.pumpAndSettle();
    expect(result, isNotNull);
    expect(result!['exchangeFull'], isTrue,
        reason: '「换满」没有自己的行，值由兑换行的开关写进方案');
    expect(result!['exchangeTimes'], 0);
  });
}
