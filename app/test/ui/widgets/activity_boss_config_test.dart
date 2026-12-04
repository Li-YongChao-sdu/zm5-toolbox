import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/tasks/activity_boss.dart';
import 'package:zm5/tasks/task.dart';
import 'package:zm5/ui/theme.dart';
import 'package:zm5/ui/widgets/daily/step_list.dart';
import 'package:zm5/ui/widgets/dialogs.dart';

/// 活动 boss 的配置对话框（用户 2026-11-03 二轮精简）：
/// 只留「刷图次数 + 挑战噩梦」—— 时长 / 抖动 / 战绩 / 道具消耗这些
/// 「怎么跑」的执行细节已在「刷图设置」（默认值模板）里，弹窗不再重复；
/// 运行时由引擎用启用模板补全（`pipeline.dart::taskStepParamsWithDefaults`）。
///
/// 2026-11-03 起按刷图设置分类（`activity_boss`）判，新增的「挑战GM」自动沿用同一份
/// 白名单 —— 这里对它也跑一遍，防再次漏配。
void main() {
  Object? Function(String) tables() => (t) => switch (t) {
        'DungeonHelper' => <String, Object?>{
            '500107': <String, Object?>{
              'id': 500107,
              'type': 7,
              'shareDailyDungeonId': '500107;500108',
            },
            '500112': <String, Object?>{
              'id': 500112,
              'type': 12,
              'shareDailyDungeonId': '500112;500113',
            },
          },
        'Dungeon' => <String, Object?>{
            '500107': <String, Object?>{
              'id': 500107,
              'name': '魔龙（普通）',
              'difficult': 3,
              'closeType': 3,
              'dailyCountMax': 2,
              'powerMin2': 268435455,
              // 普通关：属性固定 → 没有道具栏；法宝也关；不能带 Boss 卡。
              'fixedAttribute': 1,
              'closeMagicWeapon': 1,
              'canTakeMonsterCard': 0,
            },
            '500108': <String, Object?>{
              'id': 500108,
              'name': '魔龙（噩梦）',
              'difficult': 3,
              'closeType': 3,
              'dailyCountMax': 2,
              'powerMin2': 268435455,
              'fixedAttribute': 0,
              'closeMagicWeapon': 0,
              'canTakeMonsterCard': 1,
            },
            // 挑战GM（2026-11-03）：普通关禁法宝、噩梦关可用；每日 3 次。
            '500112': <String, Object?>{
              'id': 500112,
              'name': '挑战GM（普通）',
              'difficult': 3,
              'closeType': 3,
              'dailyCountMax': 3,
              'powerMin2': -1,
              'fixedAttribute': 1,
              'closeMagicWeapon': 1,
              'canTakeMonsterCard': 0,
            },
            '500113': <String, Object?>{
              'id': 500113,
              'name': '挑战GM（噩梦）',
              'difficult': 3,
              'closeType': 3,
              'dailyCountMax': 3,
              'powerMin2': 517000,
              'fixedAttribute': 0,
              'closeMagicWeapon': 0,
              'canTakeMonsterCard': 1,
            },
          },
        'DungeonRoute' => <String, Object?>{'levels': <String, Object?>{}},
        'DungeonGrade' => <String, Object?>{},
        'Sweep' => <String, Object?>{},
        _ => null,
      };

  DailyContext ctx() => DailyContext(
        slot: SlotInfo(index: 0, roleLevel: 100),
        serverTime: DateTime(2026, 10, 18),
        catalog: FunctionOpenCatalog(),
        questMap: const {},
        passedLevels: const {},
        dungeonDaily: const {},
        monthCardData: null,
        liveness: 0,
        tables: tables(),
        bagCount: (_) => 0,
      );

  Future<void> open(
    WidgetTester tester,
    DailyContext c, {
    TaskInfo? task,
  }) async {
    final info = task ??
        const ActivityBossTask(
          type: 'challenge_mo_long',
          title: '挑战魔龙',
          helperType: 7,
          functionOpenName: 'moLong',
        ).info;
    final resolved = resolveTaskInfo(info, c);
    await tester.pumpWidget(MaterialApp(
      theme: buildLightTheme(),
      home: Builder(
        builder: (context) => Center(
          child: TextButton(
            onPressed: () => showParamDialog(
              context,
              info: resolved,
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

  testWidgets('弹窗只留次数 + 噩梦开关：执行细节不再重复出现', (tester) async {
    await open(tester, ctx());
    // 只剩这两个字段：没有高级区、没有法宝 / 道具消耗。
    expect(find.byKey(const ValueKey<String>('switch-nightmare')), findsOneWidget);
    // 次数文案与其它打图任务统一为「次数」（用户 2026-11-12）。
    expect(find.text('次数'), findsOneWidget);
    // 开关用「文字在框内」的简洁版本：框里写「噩梦」，不再是一枚原生拨动开关。
    expect(find.text('噩梦'), findsOneWidget);
    expect(find.byType(Switch), findsNothing);
    expect(find.byKey(const ValueKey<String>('advanced-toggle')), findsNothing);
    expect(find.text('法宝使用次数'), findsNothing);
    expect(find.text('道具消耗'), findsNothing);
  });

  testWidgets('次数和噩梦排成一行：左边次数、右边噩梦，两半均匀', (tester) async {
    await open(tester, ctx());
    final times = tester.getCenter(
      find.byKey(const ValueKey<String>('int-times')),
    );
    final nightmare = tester.getCenter(
      find.byKey(const ValueKey<String>('switch-nightmare')),
    );
    expect((times.dy - nightmare.dy).abs(), lessThan(4),
        reason: '两项同一行（用户 2026-11-12：两行太松散）');
    expect(nightmare.dx, greaterThan(times.dx),
        reason: '左边次数、右边挑战噩梦');
  });

  testWidgets('挑战GM 同样只留次数 + 噩梦（按分类判，不再逐个类型点名单）',
      (tester) async {
    await open(
      tester,
      ctx(),
      task: const ActivityBossTask(
        type: 'challenge_gm',
        title: '挑战GM',
        helperType: 12,
        functionOpenName: 'fightGm',
      ).info,
    );
    expect(find.byKey(const ValueKey<String>('switch-nightmare')), findsOneWidget);
    expect(find.text('次数'), findsOneWidget);
    // 漏配过的那几个键一个都不能冒出来。
    expect(find.text('刷图时间'), findsNothing);
    expect(find.text('刷图间隔'), findsNothing);
    expect(find.byKey(const ValueKey<String>('advanced-toggle')), findsNothing);
  });

  testWidgets('411x914 窄屏：自适应宽度不溢出', (tester) async {
    tester.view.physicalSize = const Size(411, 914);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await open(tester, ctx());
    expect(tester.takeException(), isNull);
  });

  testWidgets('提交只带次数 + 噩梦：执行细节不固化进步骤（运行时吃模板）',
      (tester) async {
    final c = ctx();
    Map<String, Object?>? got;
    final info = const ActivityBossTask(
      type: 'challenge_mo_long',
      title: '挑战魔龙',
      helperType: 7,
      functionOpenName: 'moLong',
    ).info;
    final resolved = resolveTaskInfo(info, c);
    await tester.pumpWidget(MaterialApp(
      theme: buildLightTheme(),
      home: Builder(
        builder: (context) => Center(
          child: TextButton(
            onPressed: () async {
              got = await showParamDialog(
                context,
                info: resolved,
                ctx: c,
                mode: ParamDialogMode.add,
              );
            },
            child: const Text('打开'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();

    // 不切开关，直接提交：默认就是噩梦（用户 2026-10-30）。
    await tester.tap(find.text('加入'));
    await tester.pumpAndSettle();

    expect(got?['nightmare'], isTrue, reason: '默认值来自任务 schema（def: true）');
    expect(got?.containsKey('times'), isTrue);
    // 精简的核心断言：执行细节不再被默认值固化进步骤参数。
    expect(got?.containsKey('clearSec'), isFalse,
        reason: '时长以「刷图设置」为准，运行时补全');
    expect(got?.containsKey('useMagicWeaponCnt'), isFalse);
    expect(got?.containsKey('consumptions'), isFalse);
  });
}
