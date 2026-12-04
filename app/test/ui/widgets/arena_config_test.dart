import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/tasks/arena.dart';
import 'package:zm5/tasks/task.dart';
import 'package:zm5/ui/theme.dart';
import 'package:zm5/ui/widgets/consumptions_editor.dart';
import 'package:zm5/ui/widgets/daily/step_list.dart';
import 'package:zm5/ui/widgets/dialogs.dart';

/// 竞技场 / 斗宠也走统一配置对话框；高级项只看结算路由有没有字段。
///
/// `endArenaBattle` / `petArenaHandler.endArenaBattle` 的官方 body 只有
/// `{targetId, win}` → 没有道具 / 法宝 / Boss卡 / 战绩字段，所以这些项不该出现。
void main() {
  DailyContext ctx() => DailyContext(
        slot: SlotInfo(index: 0),
        serverTime: DateTime(2026, 10, 12, 12),
        catalog: FunctionOpenCatalog(),
        questMap: const {},
        passedLevels: const {},
        monthCardData: null,
        liveness: 0,
        tables: (t) => t == 'Challenge'
            ? <String, Object?>{
                '1': <String, Object?>{
                  'id': 1,
                  'jjcChallengeNum': '10;5;5;5;5;10;10',
                },
              }
            : null,
      );

  Future<void> open(WidgetTester tester) async {
    final c = ctx();
    final info = resolveTaskInfo(ArenaTask().info, c);
    await tester.pumpWidget(MaterialApp(
      theme: buildLightTheme(),
      home: Builder(
        builder: (context) => Center(
          child: TextButton(
            onPressed: () => showParamDialog(
              context,
              info: info,
              ctx: c,
              mode: ParamDialogMode.add,
            ),
            child: const Text('打开'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
  }

  testWidgets('竞技场：任务弹窗只有次数；时间/抖动/法宝/道具/Boss卡都不出现',
      (tester) async {
    await open(tester);

    expect(find.text('竞技场 · 加入方案'), findsOneWidget);
    // 任务弹窗只留「刷几次」，时间/抖动等执行细节移到「高级 → 刷图设置」。
    expect(find.byKey(const ValueKey<String>('field-times')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('field-clearSec')), findsNothing);
    expect(find.byKey(const ValueKey<String>('field-jitterSec')), findsNothing);

    // `endArenaBattle` 没有这些字段 → 不声明、不显示。
    expect(find.byType(ConsumptionsEditor), findsNothing);
    expect(find.byKey(const ValueKey<String>('field-useMagicWeaponCnt')),
        findsNothing);
    expect(find.byKey(const ValueKey<String>('field-useBossCardCnt')),
        findsNothing);
    // 没有可见的高级项，高级区开关也不出现。
    expect(find.byKey(const ValueKey<String>('advanced-toggle')), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
