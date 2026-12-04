import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/tasks/dungeon_items.dart';
import 'package:zm5/tasks/task.dart';
import 'package:zm5/ui/theme.dart';
import 'package:zm5/ui/widgets/dungeon_item/editor.dart';
import 'package:zm5/ui/widgets/hint_icon.dart';

/// 刷图项编辑器：关卡表的**次数输入框**（用户 2026-11-03 七轮）。
///
/// 口径：没填 = 0，**框里默认就显示 0**；点进去（获得焦点）时这个 0 消失 ——
/// 不消失的话光标和 0 叠在一起（六轮曾把输入框留空来绕开，但那又不是「显示 0」）。
void main() {
  Object? tables(String name) => switch (name) {
    'Dungeon' => <String, Object?>{
      '1': <String, Object?>{
        'id': 1,
        'name': '碧玉径',
        'difficult': 0,
        'isShowList': 1,
        'dailyCountMax': 268435455,
        'needLevel': 1,
        'prevId': '-1',
        'nextId': 2,
      },
      // 精英两关：30010 今天还剩 1 次（上限 2、已用 1），30020 已经跑满（剩 0）。
      '30010': <String, Object?>{
        'id': 30010,
        'name': '碧玉径',
        'difficult': 1,
        'isShowList': 1,
        'dailyCountMax': 2,
        'needLevel': 1,
        'prevId': '-1',
        'nextId': -1,
      },
      '30020': <String, Object?>{
        'id': 30020,
        'name': '邀月廊',
        'difficult': 1,
        'isShowList': 1,
        'dailyCountMax': 2,
        'needLevel': 1,
        'prevId': '-1',
        'nextId': -1,
      },
      // 主线二：前置 1 已通关但**本关未通关**（首通）→ 十轮口径：可填次数。
      '2': <String, Object?>{
        'id': 2,
        'name': '碧玉径二',
        'difficult': 0,
        'isShowList': 1,
        'dailyCountMax': 268435455,
        'needLevel': 1,
        'prevId': '1',
        'nextId': 3,
      },
      // 主线三：前置 2 未通关 → 硬门槛不过 → 禁填。
      '3': <String, Object?>{
        'id': 3,
        'name': '碧玉径三',
        'difficult': 0,
        'isShowList': 1,
        'dailyCountMax': 268435455,
        'needLevel': 1,
        'prevId': '2',
        'nextId': -1,
      },
      // 噩梦一关（只为验证「剩余」列**不出现**）。
      '40010': <String, Object?>{
        'id': 40010,
        'name': '昆仑宫',
        'difficult': 2,
        'isShowList': 1,
        'dailyCountMax': 0,
        'needLevel': 1,
        'prevId': '-1',
        'nextId': -1,
      },
    },
    'DungeonRoute' => <String, Object?>{'levels': <String, Object?>{}},
    _ => null,
  };

  DailyContext ctx() => DailyContext(
    slot: SlotInfo(index: 0, roleLevel: 30),
    serverTime: DateTime(2026, 11, 3),
    catalog: FunctionOpenCatalog(),
    questMap: const <int, dynamic>{},
    passedLevels: const <int, int>{1: 1, 30010: 1, 30020: 1},
    dungeonDaily: const <int, int>{30010: 1, 30020: 2},
    monthCardData: null,
    liveness: 0,
    tables: tables,
  );

  Future<Map<String, Object?>> pump(
    WidgetTester tester, {
    Map<String, Object?> config = const <String, Object?>{'mode': 'custom'},
    String type = 'dungeon_main',
    double width = 360,
    bool forRun = false,
  }) async {
    var last = config;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: Scaffold(
          // 编辑器内部自带 ListView（关卡表）→ 外层必须给**有界高度**。
          body: Center(
            child: SizedBox(
              width: width,
              height: 320,
              child: DungeonItemEditor(
                ctx: ctx(),
                item: dungeonItemOf(type)!,
                config: config,
                forRun: forRun,
                onChanged: (m) => last = m,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    return last;
  }

  Finder timesFinder() => find.descendant(
    of: find.byKey(const ValueKey<String>('dungeon-item-times-1')),
    matching: find.byType(TextField),
  );

  TextField timesField(WidgetTester tester) =>
      tester.widget<TextField>(timesFinder());

  testWidgets('次数框默认显示 0', (tester) async {
    await pump(tester);
    expect(timesField(tester).controller!.text, '0');
  });

  testWidgets('点进输入框 → 0 消失（光标不再压着 0）', (tester) async {
    await pump(tester);
    await tester.tap(timesFinder());
    await tester.pump();
    expect(timesField(tester).controller!.text, '');
  });

  testWidgets('输入 3 能记下；清空后失焦回到 0', (tester) async {
    await pump(tester);
    await tester.tap(timesFinder());
    await tester.pump();
    await tester.enterText(timesFinder(), '3');
    await tester.pump();
    expect(timesField(tester).controller!.text, '3');

    // 清空 → 记 0；失焦后框里重新显示 0。
    await tester.enterText(timesFinder(), '');
    await tester.pump();
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump();
    expect(timesField(tester).controller!.text, '0');
  });

  // ------------------------------------- 解锁 ≠ 通关（十轮：首通也要能挑战）
  Finder times2Finder() => find.descendant(
    of: find.byKey(const ValueKey<String>('dungeon-item-times-2')),
    matching: find.byType(TextField),
  );

  testWidgets('已解锁但未通关的关能填次数（首通也是挑战，不再置灰）', (tester) async {
    await pump(tester);
    // 关 2：前置 1 已通关 → 解锁；本身未通关 → 照样可填。
    expect(times2Finder(), findsOneWidget);
    await tester.tap(times2Finder());
    await tester.pump();
    await tester.enterText(times2Finder(), '1');
    await tester.pump();
    expect(tester.widget<TextField>(times2Finder()).controller!.text, '1');
  });

  Finder times3Finder() => find.descendant(
    of: find.byKey(const ValueKey<String>('dungeon-item-times-3')),
    matching: find.byType(TextField),
  );

  testWidgets('前置未通关的关：配置 / 加入方案时照样能填（2026-11-04 放开）', (tester) async {
    await pump(tester);
    // 关 3：前置 2 未通关 → 硬门槛不过。排方案时前面的步骤可能先把地图打通，
    // 所以配置 / 编辑一律不锁（用户 2026-11-04）。
    expect(times3Finder(), findsOneWidget);
    await tester.tap(times3Finder());
    await tester.pump();
    await tester.enterText(times3Finder(), '1');
    await tester.pump();
    expect(tester.widget<TextField>(times3Finder()).controller!.text, '1');
  });

  testWidgets('本次运行仍禁填未解锁的关（硬门槛不过，显示 —）', (tester) async {
    await pump(tester, forRun: true);
    expect(times3Finder(), findsNothing);
    expect(find.text('—'), findsWidgets);
  });

  // ------------------------------------------------ 「剩余」列（八轮：仅精英）
  String remainOf(WidgetTester tester, int mid) => tester
      .widget<Text>(
        find.descendant(
          of: find.byKey(ValueKey<String>('dungeon-item-remain-$mid')),
          matching: find.byType(Text),
        ),
      )
      .data!;

  testWidgets('精英表格有「剩余」列：今日剩余几次一目了然', (tester) async {
    await pump(tester, type: 'dungeon_elite', width: 420);
    expect(find.text('剩余'), findsOneWidget);
    // 30010 上限 2、已用 1 → 剩 1；30020 已用满 → 0。
    expect(remainOf(tester, 30010), '1');
    expect(remainOf(tester, 30020), '0');
  });

  testWidgets('主线表格没有「剩余」列（只在精英出现）', (tester) async {
    await pump(tester);
    expect(find.text('剩余'), findsNothing);
    expect(find.byKey(const ValueKey<String>('dungeon-item-remain-1')), findsNothing);
  });

  testWidgets('噩梦表格也没有「剩余」列', (tester) async {
    await pump(tester, type: 'dungeon_nightmare', width: 420);
    expect(find.text('剩余'), findsNothing);
  });

  // ------------------------------------- 九宫塔：精英层是普通层行上的开关
  testWidgets('九宫塔不再单独列精英层；每层有「精英」开关；没有能量换次数', (tester) async {
    Object? nineTables(String name) => switch (name) {
      'Dungeon' => <String, Object?>{
        '100011': <String, Object?>{
          'id': 100011,
          'name': '九宫玄塔一层',
          'difficult': 3,
          'isShowList': 0,
          'dailyCountMax': 3,
          'needLevel': 1,
          'prevId': '-1',
          'mapURL': 'magic_1-',
        },
        '100021': <String, Object?>{
          'id': 100021,
          'name': '九宫玄塔二层',
          'difficult': 3,
          'isShowList': 0,
          'dailyCountMax': 3,
          'needLevel': 1,
          'prevId': '100011',
          'mapURL': 'magic_2-',
        },
        '100101': <String, Object?>{
          'id': 100101,
          'name': '精英九宫玄塔-第1层',
          'difficult': 3,
          'isShowList': 0,
          'dailyCountMax': 3,
          'needLevel': 1,
          'prevId': '100011',
          'mapURL': 'elite_magic_1',
        },
        '100102': <String, Object?>{
          'id': 100102,
          'name': '精英九宫玄塔-第2层',
          'difficult': 3,
          'isShowList': 0,
          'dailyCountMax': 3,
          'needLevel': 1,
          'prevId': '100021',
          'mapURL': 'elite_magic_2',
        },
      },
      'DungeonHelper' => <String, Object?>{
        '100011': <String, Object?>{
          'id': 100011,
          'type': 1,
          'order': 1,
          'shareDailyDungeonId': '100011;100021;100101;100102',
        },
        '100021': <String, Object?>{
          'id': 100021,
          'type': 1,
          'order': 2,
          'shareDailyDungeonId': '100011;100021;100101;100102',
        },
        '100101': <String, Object?>{
          'id': 100101,
          'type': 8,
          'order': 1,
          'shareDailyDungeonId': '100011;100021;100101;100102',
        },
        '100102': <String, Object?>{
          'id': 100102,
          'type': 8,
          'order': 2,
          'shareDailyDungeonId': '100011;100021;100101;100102',
        },
      },
      'DungeonRoute' => <String, Object?>{'levels': <String, Object?>{}},
      _ => null,
    };

    var last = <String, Object?>{
      'mode': 'custom',
    };
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 420,
              height: 320,
              child: DungeonItemEditor(
                ctx: DailyContext(
                  slot: SlotInfo(index: 0, roleLevel: 30),
                  serverTime: DateTime(2026, 11, 9),
                  catalog: FunctionOpenCatalog(),
                  questMap: const <int, dynamic>{},
                  passedLevels: const <int, int>{},
                  monthCardData: null,
                  liveness: 0,
                  tables: nineTables,
                ),
                item: dungeonItemOf('dungeon_nine_tower')!,
                config: last,
                forRun: false,
                onChanged: (m) => last = m,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 精英层不再单独列出。
    expect(
      find.byKey(const ValueKey<String>('dungeon-item-level-100101')),
      findsNothing,
    );
    // 普通层有「精英」开关，且没有「能量换次数」。
    expect(
      find.byKey(const ValueKey<String>('dungeon-item-elite-100011')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('dungeon-item-nine-energy')),
      findsNothing,
    );

    await tester.tap(
      find.byKey(const ValueKey<String>('dungeon-item-elite-100011')),
    );
    await tester.pumpAndSettle();
    final levels = (last['levels'] as Map).cast<String, Object?>();
    expect((levels['100011'] as Map)['elite'], isTrue);
  });

  testWidgets('模式设置弹窗按内容收窄（一行控件不再被固定宽度拉开）', (tester) async {
    await pump(tester);
    await tester.tap(
      find.byKey(const ValueKey<String>('dungeon-item-settings')),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('取消'), findsOneWidget);
    expect(find.text('保存'), findsOneWidget);
    // 行铺满正文，用行宽量弹窗内宽：240 起步、内容更窄时不再撑到 280+。
    final row = tester.getSize(
      find.byKey(const ValueKey<String>('dungeon-item-keep-equipment')),
    );
    expect(row.width, lessThan(260));
  });

  // 名字列自适应（用户 2026-11-12）：写死 148 时总会撞上刚好更长的那一关。
  DailyContext ctxWithNames(List<String> names) => DailyContext(
    slot: SlotInfo(index: 0, roleLevel: 30),
    serverTime: DateTime(2026, 11, 12),
    catalog: FunctionOpenCatalog(),
    questMap: const <int, dynamic>{},
    passedLevels: const <int, int>{},
    monthCardData: null,
    liveness: 0,
    tables: (name) => switch (name) {
      'Dungeon' => <String, Object?>{
        for (var i = 0; i < names.length; i++)
          '${i + 1}': <String, Object?>{
            'id': i + 1,
            'name': names[i],
            'difficult': 0,
            'isShowList': 1,
            'dailyCountMax': 268435455,
            'needLevel': 1,
            'prevId': i == 0 ? '-1' : '$i',
            'nextId': i == names.length - 1 ? -1 : i + 2,
          },
      },
      'DungeonRoute' => <String, Object?>{'levels': <String, Object?>{}},
      _ => null,
    },
  );

  testWidgets('弹窗宽度按最长关卡名自适应，且有上限', (tester) async {
    final item = dungeonItemOf('dungeon_main')!;
    final short = dungeonItemDialogWidth(ctxWithNames(<String>['碧玉径']), item);
    final long = dungeonItemDialogWidth(
      ctxWithNames(<String>['碧玉径', '九宫玄塔·天枢宫极道试炼']),
      item,
    );
    final huge = dungeonItemDialogWidth(
      ctxWithNames(<String>['碧玉径', '九' * 40]),
      item,
    );
    // 名字短 → 保持最小列宽（不再因为固定 148 而白白变宽或截断）。
    expect(short, 16 * 2 + 8 * 2 + 148 + 76);
    expect(long, greaterThan(short), reason: '长名字要把名字列撑开');
    expect(huge, lessThanOrEqualTo(short + (300 - 148)),
        reason: '再长也有上限，弹窗不能无限变宽');
  });

  // 材料处理的位置（用户 2026-11-12）：跟着设置簇走，别再顶到弹窗最右边。
  testWidgets('材料处理紧跟在问号右侧，间距略大于「齿轮 ↔ 问号」', (tester) async {
    await pump(tester, width: 560);
    final material = find.byKey(const ValueKey<String>('dungeon-item-material'));
    final settings = find.byKey(const ValueKey<String>('dungeon-item-settings'));
    expect(material, findsOneWidget);
    expect(settings, findsOneWidget);
    final matRect = tester.getRect(material);
    final setRect = tester.getRect(settings);
    expect((matRect.center.dy - setRect.center.dy).abs(), lessThan(4),
        reason: '和模式 / 齿轮在同一行');
    // 齿轮右边那一枚问号（同一行、且在齿轮右侧）。
    Rect? hintRect;
    for (final e in find.byType(HintIcon).evaluate()) {
      final r = tester.getRect(find.byWidget(e.widget));
      if ((r.center.dy - matRect.center.dy).abs() < 4 &&
          r.center.dx > setRect.center.dx) {
        hintRect = r;
        break;
      }
    }
    expect(hintRect, isNotNull, reason: '模式行应有问号');
    final gearToHint = hintRect!.left - setRect.right;
    final hintToMaterial = matRect.left - hintRect.right;
    expect(hintToMaterial, greaterThan(gearToHint),
        reason: '材料处理与提示按钮的间距要略大于齿轮与提示按钮');
    expect(hintToMaterial, lessThan(gearToHint + 12),
        reason: '只是「略大」，不能又拉开一大段');
    final editorWidth = tester.getSize(find.byType(DungeonItemEditor)).width;
    expect(matRect.right, lessThan(editorWidth - 100),
        reason: '紧跟左侧设置簇，不再用 Spacer 顶到最右');
  });
}
