import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/domain/garden.dart';
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/services/garden_ops.dart';
import 'package:zm5/tasks/daily_task.dart';
import 'package:zm5/ui/theme.dart';
import 'package:zm5/ui/widgets/garden/editor.dart';
import 'package:zm5/ui/widgets/zm5_switch.dart';

/// 药园配置界面（用户 2026-10-27 / 2026-11-12）：
/// * 2×2 四宫格，格子标题 = `地块N` + 当前情况（`经验瑶草 · 还剩90分` / `可收` / `空地`）；
/// * 每个坑位一个种子下拉 + 按状态给按钮（种植 / 收获 / 铲除 / 浇琼浆）；
/// * 未开垦的坑位只显示「需 N 级联盟」，**没有按钮**；
/// * 一个种子都没有时**不给下拉框**，直接写「无可选种子」；
/// * 正文上方是策略开关区：**一行两枚细开关**（琼浆浇灌 / 仅收菜，文案在框里）；
///   默认 仅收菜开 / 琼浆关；「后台」在弹窗底部，与仅收菜双向互斥；
/// * 打开时先用 ops 读一次药园。
void main() {
  final now = DateTime(2026, 10, 27, 12).millisecondsSinceEpoch;

  final plants = <String, Object?>{
    '180000001': <String, Object?>{
      'id': 90000001,
      'name': '经验瑶草',
      'seedPropId': 50516521,
      'fruiCount': 5,
      'fertilizePropId': 50512979,
      'fertilizePropNum': 2,
      'order': 1,
    },
    '180000002': <String, Object?>{
      'id': 90000002,
      'name': '去灵花',
      'seedPropId': 50516522,
      'fruiCount': 5,
      'fertilizePropId': 50512979,
      'fertilizePropNum': 2,
      'order': 2,
    },
  };
  final lands = <String, Object?>{
    '1': <String, Object?>{'unionLev': '2'},
    '2': <String, Object?>{'unionLev': '4'},
    '3': <String, Object?>{'unionLev': '6'},
    '4': <String, Object?>{'unionLev': '8'},
  };

  /// 真实种子道具 id（101033000 + order；表里的 505 段 id 是废弃的）。
  final props = <String, Object?>{
    '101033001': <String, Object?>{'name': '经验瑶草种子'},
    '101033002': <String, Object?>{'name': '去灵花种子'},
    '101026003': <String, Object?>{'name': '琼浆'},
  };

  Object? Function(String) tables() => (t) => switch (t) {
    'GardenPlant' => plants,
    'GardenLand' => lands,
    'Prop' => props,
    _ => null,
  };

  Map<String, Object?> soil({
    int plantId = 180000001,
    int? finishTime,
    int pickNum = 0,
    int fertilizeNum = 0,
  }) => <String, Object?>{
    'plantId': plantId,
    'finishTime': finishTime ?? now - 1000,
    'needTime': 7200000,
    'pickNum': pickNum,
    'fertilizeNum': fertilizeNum,
  };

  Map<String, Object?> info({
    int soilCnt = 1,
    Map<String, Object?>? soils,
  }) => <String, Object?>{
    'garden': <String, Object?>{
      'uid': 4242,
      'soilCnt': soilCnt,
      'serverTime': now,
      'soil': soils ?? const <String, Object?>{},
    },
  };

  DailyContext ctx(
    Map<String, Object?> raw, {
    Map<String, int>? bag,
  }) => DailyContext(
    slot: SlotInfo(index: 0),
    serverTime: DateTime(2026, 10, 27, 12),
    catalog: FunctionOpenCatalog(),
    questMap: const <int, dynamic>{},
    passedLevels: const <int, int>{},
    monthCardData: null,
    liveness: 0,
    rawInfo: raw,
    tables: tables(),
    bagCount: (id) => switch (id) {
      '101033001' => bag?['seed1'] ?? 12,
      '101033002' => bag?['seed2'] ?? 3,
      '101026003' => bag?['pulp'] ?? 9,
      _ => 0,
    },
  );

  ({List<(String, Object?)> sent, GardenOps ops}) fakeOps(Object? raw) {
    final sent = <(String, Object?)>[];
    final ops = GardenOps(
      send: (route, body) async {
        sent.add((route, body));
        return <String, Object?>{'code': 200};
      },
      snapshot: () => raw,
    );
    return (sent: sent, ops: ops);
  }

  /// 挂起编辑器并返回**可读的最新配置**（`onChanged` 每次换一个新 Map，
  /// 所以用列表装一层，直接返回 Map 会拿到打开那一刻的旧引用）。
  Future<List<Map<String, Object?>>> pump(
    WidgetTester tester, {
    required Map<String, Object?> raw,
    Map<String, Object?> config = const <String, Object?>{},
    GardenOps? ops,
    Map<String, int>? bag,
    ValueNotifier<bool>? background,
  }) async {
    final holder = <Map<String, Object?>>[config];
    await tester.pumpWidget(
      MaterialApp(
        theme: buildLightTheme(),
        home: Scaffold(
          body: Center(
            child: SizedBox(
              // 与参数弹窗给药园的宽度一致（600~660，测试取中间值）。
              width: 620,
              child: StatefulBuilder(
                builder: (context, setState) => SingleChildScrollView(
                  child: GardenEditor(
                    ctx: ctx(raw, bag: bag),
                    config: holder.last,
                    onChanged: (v) => setState(() => holder.add(v)),
                    ops: ops,
                    background: background,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return holder;
  }

  testWidgets('4 个坑位都在，标题写当前情况；默认 1 块地，其余显示需几级联盟', (tester) async {
    await pump(
      tester,
      raw: info(
        soilCnt: 1,
        soils: <String, Object?>{'0': soil(finishTime: now + 90 * 60000)},
      ),
    );
    expect(find.textContaining('经验瑶草 · 还剩90分'), findsOneWidget);
    expect(find.text('地块2'), findsOneWidget);
    expect(find.text('未开垦'), findsNWidgets(3));
    // 不再写「不会自动开垦」（用户 2026-10-27），只留等级要求。
    expect(find.textContaining('不会自动开垦'), findsNothing);
    expect(find.text('需 4 级联盟'), findsOneWidget);
    expect(find.text('需 6 级联盟'), findsOneWidget);
  });

  testWidgets('一个种子都没有：不弹下拉，直接写「无可选种子」', (tester) async {
    await pump(
      tester,
      raw: info(soils: const <String, Object?>{}),
      bag: const <String, int>{'seed1': 0, 'seed2': 0},
    );
    expect(find.text('无可选种子'), findsOneWidget);
    // 点下去也不该冒出菜单（原来是空下拉框，点开一片空白）。
    await tester.tap(find.byKey(const ValueKey<String>('garden-row-0-seed')));
    await tester.pumpAndSettle();
    expect(find.byType(PopupMenuItem<int>), findsNothing);
  });

  testWidgets('空地可种：选好种子后「种植」发 sow', (tester) async {
    final raw = info(soils: const <String, Object?>{});
    final fake = fakeOps(raw);
    await pump(
      tester,
      raw: raw,
      config: <String, Object?>{
        'rows': <Object?>[
          <String, Object?>{'pos': 0, 'plantId': 180000001},
        ],
      },
      ops: fake.ops,
    );
    // 打开时会先读一次药园。
    expect(fake.sent.first.$1, kGardenInfoRoute);

    await tester.tap(find.byKey(const ValueKey<String>('garden-action-0')));
    await tester.pumpAndSettle();

    final sow = fake.sent.last;
    expect(sow.$1, kGardenSowRoute);
    expect(sow.$2, <String, Object?>{
      'plantId': 180000001,
      'soilIndex': 0,
      'type': 0,
    });
  });

  testWidgets('到点且琼浆满：「收获」发 pick', (tester) async {
    final raw = info(soils: <String, Object?>{'0': soil(fertilizeNum: 4)});
    final fake = fakeOps(raw);
    await pump(tester, raw: raw, ops: fake.ops);

    expect(find.text('收获'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey<String>('garden-action-0')));
    await tester.pumpAndSettle();

    expect(fake.sent.last.$1, kGardenPickRoute);
    expect((fake.sent.last.$2! as Map)['targetId'], 4242);
  });

  testWidgets('等盟友的地块：「浇琼浆」+「铲除」，铲除要二次确认', (tester) async {
    final raw = info(soils: <String, Object?>{'0': soil(fertilizeNum: 1)});
    final fake = fakeOps(raw);
    await pump(tester, raw: raw, ops: fake.ops);

    expect(find.textContaining('经验瑶草 · 琼浆剩3次'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('garden-uproot-0')), findsOneWidget);

    // 浇琼浆：一条包。
    await tester.tap(find.byKey(const ValueKey<String>('garden-action-0')));
    await tester.pumpAndSettle();
    expect(fake.sent.last.$1, kGardenPulpRoute);

    // 铲除：先弹确认，取消则一个包都不发。
    final before = fake.sent.length;
    await tester.tap(find.byKey(const ValueKey<String>('garden-uproot-0')));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.textContaining('地块 1'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(fake.sent.length, before);
  });

  testWidgets('开关「琼浆浇灌」写回 params.garden.pulp', (tester) async {
    final raw = info(soils: const <String, Object?>{});
    final cfg = await pump(
      tester,
      raw: raw,
      config: <String, Object?>{
        'rows': <Object?>[
          <String, Object?>{'pos': 0, 'plantId': 180000002},
        ],
      },
    );
    expect(gardenPulpFirstOf(cfg.last), isFalse);
    // 打开时已经 emit 过一次（把「四个坑位 + 开关」写回对话框）。
    expect(gardenConfigOf(cfg.last)[0].plantId, 180000002);

    await tester.tap(find.byKey(const ValueKey<String>('garden-pulp')));
    await tester.pumpAndSettle();

    expect(gardenPulpFirstOf(cfg.last), isTrue);
    // 四个坑位的配置没被冲掉。
    expect(gardenConfigOf(cfg.last)[0].plantId, 180000002);
  });

  testWidgets('没有配置的空地：种植按钮点不动（不发包）', (tester) async {
    final raw = info(soils: const <String, Object?>{});
    final fake = fakeOps(raw);
    await pump(tester, raw: raw, ops: fake.ops);

    final before = fake.sent.length;
    await tester.tap(find.byKey(const ValueKey<String>('garden-action-0')));
    await tester.pumpAndSettle();
    expect(fake.sent.length, before);
  });

  bool slimOn(WidgetTester tester, String key) => tester
      .widget<Zm5SlimToggle>(
        find.ancestor(
          of: find.byKey(ValueKey<String>(key)),
          matching: find.byType(Zm5SlimToggle),
        ),
      )
      .value;

  testWidgets('策略开关：仅收菜默认开、琼浆默认关，都是一枚细开关', (tester) async {
    // 只 pump 一次：同一 tester 里再 pumpWidget 会复用同一个 State（initState
    // 不再跑、也不会再 emit），holder 里就拿不到带默认开关的配置。
    final cfg = await pump(tester, raw: info());
    expect(slimOn(tester, 'garden-only-harvest'), isTrue);
    expect(slimOn(tester, 'garden-pulp'), isFalse);
    expect(find.text('琼浆浇灌'), findsOneWidget);
    expect(find.text('仅收菜'), findsOneWidget);
    // 「后台」不在正文里了（在弹窗底部按钮栏）。
    expect(find.text('后台循环'), findsNothing);
    expect(find.byKey(const ValueKey<String>('garden-bg')), findsNothing);
    // 打开时已 emit 过一次，配置里带上默认的仅收菜。
    expect(gardenOnlyHarvestOf(cfg.last), isTrue);
  });

  testWidgets('底部的后台与仅收菜双向互斥', (tester) async {
    final bg = ValueNotifier<bool>(false);
    final cfg = await pump(tester, raw: info(), background: bg);

    // 关掉仅收菜。
    await tester.tap(find.byKey(const ValueKey<String>('garden-only-harvest')));
    await tester.pumpAndSettle();
    expect(gardenOnlyHarvestOf(cfg.last), isFalse);

    // 开后台（底部开关）→ 仅收菜保持关。
    bg.value = true;
    await tester.pumpAndSettle();
    expect(gardenOnlyHarvestOf(cfg.last), isFalse);

    // 再开仅收菜 → 后台被自动关掉（双向互斥的另一头）。
    await tester.tap(find.byKey(const ValueKey<String>('garden-only-harvest')));
    await tester.pumpAndSettle();
    expect(gardenOnlyHarvestOf(cfg.last), isTrue);
    expect(bg.value, isFalse);

    // 底部再开后台 → 仅收菜被自动关掉。
    bg.value = true;
    await tester.pumpAndSettle();
    expect(gardenOnlyHarvestOf(cfg.last), isFalse);
    expect(bg.value, isTrue);
  });
}
