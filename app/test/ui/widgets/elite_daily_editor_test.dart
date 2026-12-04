import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/domain/elite_daily.dart';
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/tasks/task.dart';
import 'package:zm5/ui/theme.dart';
import 'package:zm5/ui/widgets/elite_daily/editor.dart';

/// 精英日常的「接取清单」配置界面（用户 2026-10-30 / 2026-11-11 对齐官方）：
/// * **只列现在接得下去的** —— 未通关 / 已接 不出现；**本关次数用尽仍出现**
///   （官方接任务不看次数，执行时再按剩余跳过）；
/// * **一列、无优先级**，勾哪条接哪条；
/// * **今日名额勾满就禁止继续勾**（其余行置灰）。
void main() {
  final Map<String, Object?> taskType = <String, Object?>{
    '3001': <String, Object?>{
      'id': 3001,
      'label': 2,
      'name': '精英护城弱水',
      'perDungeonId': 30040,
      'level': 1,
      'preTaskId': 1,
      'rewardId': 6801,
    },
    '3002': <String, Object?>{
      'id': 3002,
      'label': 2,
      'name': '精英玉英宫',
      'perDungeonId': 30050,
      'level': 1,
      'preTaskId': -1,
      'rewardId': 6802,
    },
    '3003': <String, Object?>{
      'id': 3003,
      'label': 2,
      'name': '精英天墉城',
      'perDungeonId': 30060,
      'level': 1,
      'preTaskId': -1,
      'rewardId': 6803,
    },
  };

  final Map<String, Object?> vip = <String, Object?>{
    '0': <String, Object?>{'id': 0, 'dailyTaskAccNum': 3},
  };

  final Map<String, Object?> dungeons = <String, Object?>{
    for (final mid in <int>[30040, 30050, 30060])
      '$mid': <String, Object?>{
        'id': mid,
        'name': '关$mid',
        'dailyCountMax': 2,
      },
  };

  final Map<String, Object?> rewards = <String, Object?>{
    '6801': <String, Object?>{'type': 'prop', 'subType': '1', 'count': '2'},
    '6802': <String, Object?>{'type': 'prop', 'subType': '1', 'count': '4'},
    '6803': <String, Object?>{'type': 'prop', 'subType': '1', 'count': '6'},
  };

  final Map<String, Object?> props = <String, Object?>{
    '1': <String, Object?>{'id': 1, 'name': '妖丹'},
  };

  Object? tables(String name) => switch (name) {
    'TaskType' => taskType,
    'VIP' => vip,
    'Dungeon' => dungeons,
    'Reward' => rewards,
    'Prop' => props,
    _ => null,
  };

  DailyContext ctx({
    Map<int, dynamic> questMap = const <int, dynamic>{},
    Map<int, int>? passedLevels = const <int, int>{
      30040: 1,
      30050: 1,
      30060: 1,
    },
    Map<int, int>? dungeonDaily,
    Map<String, Object?> everyDay = const <String, Object?>{},
  }) => DailyContext(
    slot: SlotInfo(index: 0),
    serverTime: DateTime(2026, 10, 30, 12),
    catalog: FunctionOpenCatalog(),
    questMap: questMap,
    passedLevels: passedLevels,
    dungeonDaily: dungeonDaily,
    monthCardData: null,
    liveness: 0,
    roleLevel: 10,
    vipLevel: 0,
    everyDay: everyDay,
    tables: tables,
  );

  /// 返回「最新配置」的取值器（每次改动都是新 map）。
  Future<Map<String, Object?> Function()> pump(
    WidgetTester tester, {
    required DailyContext daily,
    Map<String, Object?> config = const <String, Object?>{},
  }) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var current = config;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildLightTheme(),
        home: Scaffold(
          body: Center(
            child: SizedBox(
              // 与真实弹窗同宽（`param_dialog.dart` 给 eliteDaily 的 340~400）：
              // 名字只有四五个字，最窄这一档也不该溢出。
              width: 340,
              height: 380,
              child: StatefulBuilder(
                builder: (context, setState) => EliteDailyEditor(
                  ctx: daily,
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
    // `onChanged` 给的是**配置值**（`{'ids': [...]}`），`elitePickedIds` 认的是
    // 参数表（`{'config': {...}}`）—— 这里统一包一层。
    return () => current;
  }

  List<int> pickedOf(Map<String, Object?> cfg) =>
      elitePickedIds(<String, Object?>{kEliteConfigKey: cfg});

  testWidgets('未通关的不出现；本关次数用尽仍列出（官方接取不看次数）', (tester) async {
    await pump(
      tester,
      daily: ctx(
        // 30040 没通关 → 3001 不在候选；30050 今日次数用尽 → 3002 **照样列出**。
        passedLevels: const <int, int>{30050: 1, 30060: 1},
        dungeonDaily: const <int, int>{30050: 2},
      ),
    );
    // 行内只有名字（2026-10-30 用户口径：括号里的关卡名、奖励串、「本关剩 N 次」
    // 全去掉；「精英」前缀也不显示 —— 这个清单里全是精英任务）。
    expect(find.text('天墉城'), findsOneWidget);
    expect(find.text('玉英宫'), findsOneWidget, reason: '次数用尽也能先勾上');
    expect(find.textContaining('精英'), findsNothing);
    expect(find.textContaining('（关30060）'), findsNothing);
    expect(find.textContaining('妖丹'), findsNothing);
    expect(find.textContaining('本关剩'), findsNothing);
    expect(find.textContaining('护城弱水'), findsNothing);
    expect(find.byType(Checkbox), findsNWidgets(2));
  });

  test('eliteShortName：去掉「精英」前缀，其余名字原样', () {
    expect(eliteShortName('精英护城弱水'), '护城弱水');
    expect(eliteShortName(' 精英天墉城墙 '), '天墉城墙');
    expect(eliteShortName('护城弱水'), '护城弱水');
    expect(eliteShortName('精英'), '精英', reason: '剥完就空了 → 原样返回，不产出空标题');
    expect(eliteShortName(''), '');
  });

  testWidgets('勾选写回 {ids: [...]}：一列、按 id 降序、无优先级', (tester) async {
    final cfg = await pump(
      tester,
      // 3001 的前置已领 → 三条都能接，列表 3 行。
      daily: ctx(
        questMap: <int, dynamic>{
          1: <String, Object?>{'id': 1, 'status': 3},
        },
      ),
    );
    // 打开就是空清单（默认值）。
    expect(pickedOf(cfg()), isEmpty);

    // 列表从高到低：3003、3002、3001。
    await tester.tap(find.byType(Checkbox).at(1)); // 3002
    await tester.pumpAndSettle();
    expect(pickedOf(cfg()), <int>[3002]);

    await tester.tap(find.byType(Checkbox).at(2)); // 3001
    await tester.pumpAndSettle();
    // 顺序固定按 id 降序，与勾选先后无关。
    expect(pickedOf(cfg()), <int>[3002, 3001]);

    // 再点一次取消（3001）。
    await tester.tap(find.byType(Checkbox).at(2));
    await tester.pumpAndSettle();
    expect(pickedOf(cfg()), <int>[3002]);
  });

  testWidgets('名额勾满后其余行禁止勾选', (tester) async {
    // VIP0 每天 3 条，已接 2 条 → 只剩 1 个名额。
    final cfg = await pump(
      tester,
      daily: ctx(
        questMap: <int, dynamic>{
          1: <String, Object?>{'id': 1, 'status': 3},
        },
        everyDay: const <String, Object?>{'dailyQuestCnt': 2},
      ),
    );
    expect(find.textContaining('今日名额 2/3'), findsOneWidget);

    Checkbox box(int i) => tester.widget<Checkbox>(find.byType(Checkbox).at(i));
    expect(box(0).onChanged, isNotNull);
    expect(box(1).onChanged, isNotNull);

    await tester.tap(find.byType(Checkbox).first); // 列表首行 = 3003
    await tester.pumpAndSettle();
    expect(pickedOf(cfg()), <int>[3003]);
    // 名额已满：勾上的那条还能取消，其余两条置灰。
    expect(box(0).onChanged, isNotNull);
    expect(box(1).onChanged, isNull);
    expect(box(2).onChanged, isNull);
    expect(find.textContaining('名额已满'), findsOneWidget);
  });

  testWidgets('名额已用完 → 空状态，一个勾选框都没有', (tester) async {
    await pump(
      tester,
      daily: ctx(everyDay: const <String, Object?>{'dailyQuestCnt': 3}),
    );
    expect(find.byType(Checkbox), findsNothing);
    expect(find.text('今日名额已满，没有可接的任务'), findsOneWidget);
  });

  testWidgets('存档里的失效条目在打开时被剔除（不占名额、不显示）', (tester) async {
    // 3001 已接过（status 1）→ 不在候选里，清单里的 3001 应被清掉。
    final cfg = await pump(
      tester,
      daily: ctx(
        questMap: <int, dynamic>{
          3001: <String, Object?>{'id': 3001, 'status': 1},
        },
      ),
      // 编辑器拿到的是**参数值**本身（`{'ids': [...]}`），不是外层参数表。
      config: <String, Object?>{
        'ids': <int>[3001, 3002],
      },
    );
    expect(pickedOf(cfg()), <int>[3002]);
    expect(find.byType(Checkbox), findsNWidgets(2)); // 3002 / 3003
  });
}
