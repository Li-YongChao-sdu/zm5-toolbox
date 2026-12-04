import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/domain/fairy_trial.dart';
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/tasks/daily_task.dart';
import 'package:zm5/tasks/fairy_trial.dart';
import 'package:zm5/ui/theme.dart';
import 'package:zm5/ui/widgets/daily/step_list.dart';
import 'package:zm5/ui/widgets/dialogs/param_dialog.dart';
import 'package:zm5/ui/widgets/fairy_trial/editor.dart';
import 'package:zm5/ui/window_size.dart';

/// 幻兽试炼的奖励偏好编辑器（用户 2026-10-27）：
/// * 两栏（优先级 / 不要的），各占固定高度、各滚各的 —— 不再把弹窗顶穿；
/// * 每一行都带 **S/A/B/C 徽章**（等级来自 `FairySend.level`）；
/// * 拖拽 / 上下移改顺序，`×` 挪到「不要的」，点一下加回来；
/// * 窄屏改成上下两段，同样不溢出。
void main() {
  final Map<String, Object?> props = <String, Object?>{
    '101098001': <String, Object?>{'name': '一级宝石盒'},
    '101035001': <String, Object?>{'name': '妖元'},
    '101035002': <String, Object?>{'name': '幻之精华'},
    '101042005': <String, Object?>{'name': '天清气'},
    '101042006': <String, Object?>{'name': '地浊气'},
    '101042001': <String, Object?>{'name': '土灵参'},
    '101042002': <String, Object?>{'name': '火灵参'},
    '101042003': <String, Object?>{'name': '风灵参'},
    '101042004': <String, Object?>{'name': '水灵参'},
  };
  final Map<String, Object?> fairySend = <String, Object?>{
    '1001': <String, Object?>{
      'id': 1001,
      'name': 'S任务',
      'level': 4,
      'cd': 240,
      'rewardId': '8001',
      'condition_1': '190040001_1',
      'condition_2': '1',
    },
    '1002': <String, Object?>{
      'id': 1002,
      'name': 'A任务',
      'level': 3,
      'cd': 120,
      'rewardId': '8002;8003',
      'condition_1': '190040001_1',
      'condition_2': '1',
    },
    '1003': <String, Object?>{
      'id': 1003,
      'name': 'B任务',
      'level': 2,
      'cd': 60,
      'rewardId': '8004;8005',
      'condition_1': '190040001_1',
      'condition_2': '1',
    },
    '1004': <String, Object?>{
      'id': 1004,
      'name': 'C任务',
      'level': 1,
      'cd': 30,
      'rewardId': '8006;8007;8008;8009',
      'condition_1': '190040001_1',
      'condition_2': '1',
    },
  };
  final Map<String, Object?> rewards = <String, Object?>{
    '8001': <String, Object?>{'subType': '101098001,101037001'},
    '8002': <String, Object?>{'subType': '101035001,101037001'},
    '8003': <String, Object?>{'subType': '101035002,101037001'},
    '8004': <String, Object?>{'subType': '101042005,101012001'},
    '8005': <String, Object?>{'subType': '101042006,101012001'},
    '8006': <String, Object?>{'subType': '101042001,101012001'},
    '8007': <String, Object?>{'subType': '101042002,101012001'},
    '8008': <String, Object?>{'subType': '101042003,101012001'},
    '8009': <String, Object?>{'subType': '101042004,101012001'},
  };

  Object? Function(String) tables() =>
      (t) => switch (t) {
        'Prop' => props,
        'FairySend' => fairySend,
        'Reward' => rewards,
        _ => null,
      };

  DailyContext ctx() => DailyContext(
    slot: SlotInfo(index: 0),
    serverTime: DateTime(2026, 10, 27, 12),
    catalog: FunctionOpenCatalog(),
    questMap: const <int, dynamic>{},
    passedLevels: const <int, int>{1: 1},
    monthCardData: null,
    liveness: 0,
    vipLevel: 0,
    rawInfo: const <String, Object?>{},
    tables: tables(),
  );

  /// 返回一个「最新配置」的取值器：编辑器每次改动都换一份新 map，
  /// 直接持有 map 会拿到打开那一刻的旧值。
  Future<Map<String, Object?> Function()> pump(
    WidgetTester tester, {
    required Size screen,
    double height = 380,
  }) async {
    tester.view.physicalSize = screen;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var current = <String, Object?>{};
    await tester.pumpWidget(
      MaterialApp(
        theme: buildLightTheme(),
        home: Scaffold(
          body: Center(
            child: SizedBox(
              // 和参数弹窗里真正分到的那块一样：宽 680~860，高约 380。
              width: screen.width < kCompactMaxWidth ? screen.width - 24 : 700,
              height: height,
              child: StatefulBuilder(
                builder: (context, setState) => FairyTrialEditor(
                  ctx: ctx(),
                  config: current,
                  onChanged: (v) => setState(() => current = v),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return () => current;
  }

  testWidgets('两栏 + S/A/B/C 徽章：9 项全在优先级里，不溢出', (tester) async {
    final cfg = await pump(tester, screen: const Size(1280, 800));

    expect(find.text('优先级'), findsOneWidget);
    expect(find.text('不要的'), findsOneWidget);
    expect(find.text('9 项'), findsOneWidget);
    // 打开就把默认清单写回对话框（不点任何东西也不会「没配过」）。
    expect(fairyTrialOrderOf(cfg()), kFairyTrialDefaultOrder);
    // 徽章：表头几行的 S / A / B 一眼可见（C 在后面，列表是懒加载的）。
    expect(find.text('S'), findsOneWidget);
    expect(find.text('A'), findsNWidgets(2));
    expect(find.text('B'), findsNWidgets(2));
    expect(find.text('C'), findsWidgets);
    expect(find.text('一级宝石盒'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('点「不要」挪到右栏，再点一下加回队尾', (tester) async {
    await pump(tester, screen: const Size(1280, 800));
    await tester.tap(
      find.byKey(const ValueKey<String>('fairy-drop-101042001')),
    );
    await tester.pumpAndSettle();
    expect(find.text('8 项'), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('fairy-off-101042001')),
      findsOneWidget,
    );
    expect(find.text('C'), findsWidgets);
    await tester.tap(
      find.byKey(const ValueKey<String>('fairy-restore-101042001')),
    );
    await tester.pumpAndSettle();
    expect(find.text('9 项'), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('fairy-off-101042001')),
      findsNothing,
    );
  });

  testWidgets('拖拽排序：把妖元拖到第 1 位', (tester) async {
    final cfg = await pump(tester, screen: const Size(1280, 800));
    final list = tester.widget<ReorderableListView>(
      find.byType(ReorderableListView),
    );
    list.onReorderItem!(1, 0);
    await tester.pumpAndSettle();
    expect(fairyTrialOrderOf(cfg()).first, '101035001');
  });

  testWidgets('窄屏（411dp）：上下两段，同样不溢出', (tester) async {
    await pump(tester, screen: const Size(411, 914), height: 420);
    expect(find.text('优先级'), findsOneWidget);
    expect(find.text('不要的'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('可用高度很小时两栏一起收，不顶穿弹窗', (tester) async {
    await pump(tester, screen: const Size(1280, 800), height: 200);
    expect(tester.takeException(), isNull);
  });

  testWidgets('真的弹进参数框（1080×700）：两栏 + 后台开关 + 按钮都在，不溢出', (tester) async {
    tester.view.physicalSize = const Size(1080, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final daily = ctx();
    final info = resolveTaskInfo(const FairyTrialTask().info, daily);
    final auto = ValueNotifier<bool>(true);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildLightTheme(),
        home: Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: TextButton(
                onPressed: () => showParamDialog(
                  context,
                  info: info,
                  mode: ParamDialogMode.run,
                  ctx: daily,
                  autoContinue: auto,
                ),
                child: const Text('打开'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();

    expect(find.text('幻兽试炼 · 本次运行'), findsOneWidget);
    expect(find.text('优先级'), findsOneWidget);
    expect(find.text('不要的'), findsOneWidget);
    expect(find.text('后台'), findsOneWidget);
    expect(find.text('取消'), findsOneWidget);
    expect(find.text('运行'), findsOneWidget);
    // 上一版就是这里溢出的：9 行竖排把按钮顶出对话框。
    expect(tester.takeException(), isNull);
  });
}
