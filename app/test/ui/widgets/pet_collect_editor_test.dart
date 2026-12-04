import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/domain/pet_collect.dart';
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/services/pet_collect_ops.dart';
import 'package:zm5/tasks/daily_task.dart';
import 'package:zm5/ui/theme.dart';
import 'package:zm5/ui/widgets/pet_collect/editor.dart';
import 'package:zm5/ui/widgets/zm5_button.dart';

/// 灵宠采集配置界面（用户 2026-10-23）：
/// * 横向 3 个采集位，每框内宠物 / 时间 / 材料三个下拉框竖向排布；
/// * 标题直接写当前情况（`采集位1·采集9个·剩余90分钟`），不再另起状态行；
/// * 位下方一个按钮：采集 / 召回 / 领取 / 再次采集（官方文案）；
/// * 三位宠物互斥、采集中置灰；
/// * VIP `collectGear` 过滤时间档；
/// * 材料下拉 = N 行（大地图）× 3 列（布 / 矿 / 木），只列已解锁，擅长列标 ★。
void main() {
  final now = DateTime(2026, 10, 23, 12).millisecondsSinceEpoch;
  final Map<String, Object?> collect = <String, Object?>{
    // 地图 1：只有木（官方表里这张图只有 1 个材料）。
    '101002000': <String, Object?>{
      'id': 50501000,
      'name': '止血草',
      'propType': 1002,
      'propTypeName': '木',
      'dungeonId': 1,
      'order': 101,
      'basisCollect': '3;6;12',
      'levelBonus': '1_48,0;49_54,1;55_999,2',
      'levelBonusName': '弱;中;强',
    },
    // 地图 4：布 / 矿 / 木各一（order 连续，布 → 矿 → 木）。
    '101004001': <String, Object?>{
      'id': 50501401,
      'name': '绞云丝',
      'propType': 1004,
      'propTypeName': '布',
      'dungeonId': 4,
      'order': 98,
      'basisCollect': '3;6;12',
      'levelBonus': '1_48,0',
      'levelBonusName': '弱',
    },
    '101003001': <String, Object?>{
      'id': 50501301,
      'name': '阴风岩',
      'propType': 1003,
      'propTypeName': '矿',
      'dungeonId': 4,
      'order': 99,
      'basisCollect': '3;6;12',
      'levelBonus': '1_48,0',
      'levelBonusName': '弱',
    },
    '101002001': <String, Object?>{
      'id': 50501201,
      'name': '嗜血藻',
      'propType': 1002,
      'propTypeName': '木',
      'dungeonId': 4,
      'order': 100,
      'basisCollect': '3;6;12',
      'levelBonus': '1_48,0;49_54,1;55_999,2',
      'levelBonusName': '弱;中;强',
    },
    // 未解锁地图（不应出现在下拉里）。
    '101003999': <String, Object?>{
      'id': 50501599,
      'name': '未开图矿',
      'propType': 1003,
      'propTypeName': '矿',
      'dungeonId': 99,
      'order': 4,
      'basisCollect': '3;6;12',
      'levelBonus': '1_48,0',
      'levelBonusName': '弱',
    },
  };
  final Map<String, Object?> dungeons = <String, Object?>{
    '1': <String, Object?>{'name': '汤谷'},
    '4': <String, Object?>{'name': '幽林'},
    '99': <String, Object?>{'name': '未开图'},
  };
  final Map<String, Object?> pets = <String, Object?>{
    '170121101': <String, Object?>{'id': 170121101, 'name': '天马', 'collectGood': 1002},
  };
  final Map<String, Object?> vip = <String, Object?>{
    '0': <String, Object?>{'collectGear': 0},
    '3': <String, Object?>{'collectGear': 2},
  };

  Object? Function(String) tables() => (t) => switch (t) {
        'Collect' => collect,
        'Dungeon' => dungeons,
        'Pet' => pets,
        'VIP' => vip,
        _ => null,
      };

  Map<String, Object?> info({Map<String, Object?>? collectData}) =>
      <String, Object?>{
        'bag': <String, Object?>{
          'pet': <String, Object?>{
            'e1': <String, Object?>{
              'id': '170121101',
              'name': '天马',
              'level': 37,
            },
          },
        },
        'collectData': collectData ?? const <String, Object?>{},
      };

  Map<String, Object?> slot({
    required String pet,
    required int finishTime,
    int reward = 0,
    int gear = 0,
    int collectId = 101002001,
    int outputCount = 9,
  }) =>
      <String, Object?>{
        'collectId': collectId,
        'petEntityId': pet,
        'gear': gear,
        'finishTime': finishTime,
        'reward': reward,
        'outputCount': outputCount,
      };

  DailyContext ctx({int vipLevel = 0, Map<String, Object?>? collectData}) =>
      DailyContext(
        slot: SlotInfo(index: 0),
        serverTime: DateTime(2026, 10, 23, 12),
        catalog: FunctionOpenCatalog(),
        questMap: const <int, dynamic>{},
        passedLevels: const <int, int>{1: 1, 4: 1},
        monthCardData: null,
        liveness: 0,
        vipLevel: vipLevel,
        rawInfo: info(collectData: collectData),
        tables: tables(),
      );

  /// 假操作服务：记录发出去的 (route, body)，读镜像用传入的 [snapshot]。
  ({List<(String, Object?)> sent, PetCollectOps ops}) fakeOps(
    Object? Function() snapshot,
  ) {
    final sent = <(String, Object?)>[];
    final ops = PetCollectOps(
      send: (route, body) async {
        sent.add((route, body));
        return <String, Object?>{'code': 200};
      },
      snapshot: snapshot,
    );
    return (sent: sent, ops: ops);
  }

  Future<Map<String, Object?>> pump(
    WidgetTester tester, {
    Map<String, Object?> config = const <String, Object?>{'rows': <Object?>[]},
    int vipLevel = 0,
    Map<String, Object?>? collectData,
    PetCollectOps? ops,
    Listenable? refresh,
  }) async {
    var current = config;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildLightTheme(),
        home: Scaffold(
          body: Center(
            child: SizedBox(
              // 与参数弹窗的紧凑宽度一致（560~620）。
              width: 620,
              child: StatefulBuilder(
                builder: (context, setState) => SingleChildScrollView(
                  child: PetCollectEditor(
                    ctx: ctx(vipLevel: vipLevel, collectData: collectData),
                    config: current,
                    onChanged: (v) => setState(() => current = v),
                    ops: ops,
                    refresh: refresh,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    return current;
  }

  Zm5Button buttonOf(WidgetTester tester, int index) => tester.widget<Zm5Button>(
        find.byKey(ValueKey<String>('pet-collect-action-$index')),
      );

  testWidgets('横向 3 个采集位，每框内 3 个字段竖向排布', (tester) async {
    await pump(tester);
    final centers = <Offset>[];
    for (var i = 0; i < 3; i++) {
      final box = find.byKey(ValueKey<String>('pet-collect-slot-$i'));
      expect(box, findsOneWidget);
      centers.add(tester.getCenter(box));
      final pet = find.byKey(ValueKey<String>('pet-collect-row-$i-pet'));
      final gear = find.byKey(ValueKey<String>('pet-collect-row-$i-gear'));
      final material = find.byKey(ValueKey<String>('pet-collect-row-$i-material'));
      expect(pet, findsOneWidget);
      expect(gear, findsOneWidget);
      expect(material, findsOneWidget);
      expect(tester.getTopLeft(pet).dy, lessThan(tester.getTopLeft(gear).dy));
      expect(tester.getTopLeft(gear).dy, lessThan(tester.getTopLeft(material).dy));
      // 按钮在字段下方。
      final action = find.byKey(ValueKey<String>('pet-collect-action-$i'));
      expect(action, findsOneWidget);
      expect(tester.getTopLeft(material).dy, lessThan(tester.getTopLeft(action).dy));
    }
    expect(centers[0].dx, lessThan(centers[1].dx));
    expect(centers[1].dx, lessThan(centers[2].dx));
    expect((centers[0].dy - centers[1].dy).abs(), lessThan(1));
    // 三个框等宽等高、上下边缘对齐。
    final rects = <Rect>[
      for (var i = 0; i < 3; i++)
        tester.getRect(find.byKey(ValueKey<String>('pet-collect-slot-$i'))),
    ];
    expect(rects[0].height, rects[1].height);
    expect(rects[1].height, rects[2].height);
    expect(rects[0].width, closeTo(rects[1].width, 0.01));
    expect(rects[1].width, closeTo(rects[2].width, 0.01));
    expect((rects[0].top - rects[1].top).abs(), lessThan(0.01));
    expect((rects[0].bottom - rects[2].bottom).abs(), lessThan(0.01));
  });

  testWidgets('VIP0 只有 3 小时档', (tester) async {
    await pump(tester);
    await tester.tap(
      find.byKey(const ValueKey<String>('pet-collect-row-0-gear')),
    );
    await tester.pumpAndSettle();
    expect(find.text('6 小时'), findsNothing);
    expect(find.text('12 小时'), findsNothing);
  });

  testWidgets('VIP3 三档全开', (tester) async {
    await pump(tester, vipLevel: 3);
    await tester.tap(
      find.byKey(const ValueKey<String>('pet-collect-row-0-gear')),
    );
    await tester.pumpAndSettle();
    expect(find.text('6 小时'), findsOneWidget);
    expect(find.text('12 小时'), findsOneWidget);
  });

  testWidgets('材料每行一张地图、每列一种类型；只列已解锁；擅长列标 ★', (tester) async {
    await pump(
      tester,
      config: <String, Object?>{
        'rows': <Object?>[
          <String, Object?>{'pet': 'e1', 'gear': 0, 'collectId': 0},
        ],
      },
    );
    await tester.tap(
      find.byKey(const ValueKey<String>('pet-collect-row-0-material')),
    );
    await tester.pumpAndSettle();

    // 列头：布 / 矿 / 木（天马 collectGood=1002，木列标 ★）。
    expect(find.text('布'), findsOneWidget);
    expect(find.text('矿'), findsOneWidget);
    expect(find.text('木 ★'), findsOneWidget);
    // 行：官方 order 升序 → 幽林（order 98~100）在汤谷（101）前面。
    expect(find.text('幽林'), findsOneWidget);
    expect(find.text('汤谷'), findsOneWidget);
    // 地图 4 的三个材料在同一行、按 布 → 矿 → 木 从左到右。
    final firstY = tester.getTopLeft(find.text('绞云丝')).dy;
    expect(tester.getTopLeft(find.text('阴风岩')).dy, firstY);
    expect(tester.getTopLeft(find.text('嗜血藻')).dy, firstY);
    expect(
      tester.getTopLeft(find.text('绞云丝')).dx,
      lessThan(tester.getTopLeft(find.text('阴风岩')).dx),
    );
    expect(
      tester.getTopLeft(find.text('阴风岩')).dx,
      lessThan(tester.getTopLeft(find.text('嗜血藻')).dx),
    );
    // 地图 1 只有木 → 下一行的「木」列，与上一行木材料对齐；其余列留空。
    expect(
      tester.getTopLeft(find.text('止血草')).dy,
      greaterThan(firstY),
    );
    expect(
      tester.getTopLeft(find.text('止血草')).dx,
      tester.getTopLeft(find.text('嗜血藻')).dx,
    );
    // 未通关地图的材料不出现。
    expect(find.text('未开图矿'), findsNothing);
    // 列头在地图行上方。
    expect(
      tester.getTopLeft(find.text('木 ★')).dy,
      lessThan(firstY),
    );
  });

  testWidgets('选中材料后写回配置，并在框内显示', (tester) async {
    await pump(
      tester,
      config: <String, Object?>{
        'rows': <Object?>[
          <String, Object?>{'pet': 'e1', 'gear': 0, 'collectId': 0},
        ],
      },
    );
    await tester.tap(
      find.byKey(const ValueKey<String>('pet-collect-row-0-material')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('绞云丝'));
    await tester.pumpAndSettle();

    expect(find.text('绞云丝'), findsOneWidget);
  });

  testWidgets('采集中：标题写「采集位1·采集9个·剩余2分钟」，按钮是「召回」', (tester) async {
    await pump(
      tester,
      collectData: <String, Object?>{
        '0': slot(pet: 'e1', finishTime: now + 120000),
      },
    );
    await tester.pumpAndSettle();

    expect(find.text('采集位1·采集9个·剩余2分钟'), findsOneWidget);
    expect(find.text('天马 Lv.37 · 采集中'), findsOneWidget);
    expect(find.text('★ 嗜血藻'), findsOneWidget);
    expect(find.text('召回'), findsOneWidget);
    // 空位是两个「采集」按钮。
    expect(find.text('采集'), findsNWidgets(2));
  });

  testWidgets('到点可领取：标题写「可领取」，按钮是「领取」', (tester) async {
    await pump(
      tester,
      collectData: <String, Object?>{
        '0': slot(pet: 'e1', finishTime: now - 1000),
      },
    );
    await tester.pumpAndSettle();

    expect(find.text('采集位1·采集9个·可领取'), findsOneWidget);
    expect(find.text('领取'), findsOneWidget);
  });

  testWidgets('已领取：标题写「已领取」，按钮是「再次采集」', (tester) async {
    final live = info(
      collectData: <String, Object?>{
        '0': slot(pet: 'e1', finishTime: now - 1000, reward: 1),
      },
    );
    await pump(
      tester,
      collectData: live['collectData'] as Map<String, Object?>?,
      ops: fakeOps(() => live).ops,
    );
    await tester.pumpAndSettle();

    expect(find.text('采集位1·采集9个·已领取'), findsOneWidget);
    expect(find.text('再次采集'), findsOneWidget);
    expect(buttonOf(tester, 0).onPressed, isNotNull);
  });

  testWidgets('配置好了但还没开始 →「采集位1·采集6个·未开始」，按钮可用', (tester) async {
    await pump(
      tester,
      config: <String, Object?>{
        'rows': <Object?>[
          <String, Object?>{
            'pos': 0,
            'pet': 'e1',
            'gear': 0,
            'collectId': 101002001,
          },
        ],
      },
      ops: fakeOps(info).ops,
    );
    await tester.pumpAndSettle();

    expect(find.text('采集位1·采集6个·未开始'), findsOneWidget);
    expect(buttonOf(tester, 0).onPressed, isNotNull);
  });

  testWidgets('选好宠物后自动带上最长时长和最新材料（优先擅长类型）', (tester) async {
    await pump(tester, vipLevel: 3, ops: fakeOps(info).ops);
    await tester.tap(
      find.byKey(const ValueKey<String>('pet-collect-row-0-pet')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('天马 Lv.37'));
    await tester.pumpAndSettle();

    // 时间 = VIP3 允许的最长档（12 小时）。
    expect(find.text('12 小时'), findsOneWidget);
    // 材料 = 最新一张图（幽林）里宠物擅长的木材料。
    expect(find.text('★ 嗜血藻'), findsOneWidget);
    // 产量 = (1 + 0 + 擅长 1) × 12。
    expect(find.text('采集位1·采集24个·未开始'), findsOneWidget);
    expect(buttonOf(tester, 0).onPressed, isNotNull);
    // 底部说明已删除。
    expect(find.textContaining('材料按已通关地图解锁'), findsNothing);
  });

  testWidgets('半填的一行不再提示「没选完」，按钮置灰', (tester) async {
    await pump(
      tester,
      config: <String, Object?>{
        'rows': <Object?>[
          <String, Object?>{'pos': 0, 'pet': 'e1', 'gear': 0, 'collectId': 0},
        ],
      },
      ops: fakeOps(info).ops,
    );
    await tester.pumpAndSettle();

    expect(find.text('采集位1'), findsOneWidget);
    expect(find.textContaining('没选完'), findsNothing);
    expect(buttonOf(tester, 0).onPressed, isNull);
  });

  testWidgets('点「召回」只发 resetCollect，成功后标题按新镜像刷新', (tester) async {
    var live = info(
      collectData: <String, Object?>{
        '0': slot(pet: 'e1', finishTime: now + 120000),
      },
    );
    final sent = <(String, Object?)>[];
    final ops = PetCollectOps(
      send: (route, body) async {
        sent.add((route, body));
        live = info(); // 召回成功 → 这一位空了
        return <String, Object?>{
          'code': 200,
          'collectData': <String, Object?>{'0': null},
        };
      },
      snapshot: () => live,
    );
    await pump(
      tester,
      collectData: live['collectData'] as Map<String, Object?>?,
      ops: ops,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('pet-collect-action-0')));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 3)); // 让顶部提示自己消失

    expect(sent, hasLength(1));
    expect(sent.single.$1, kPetCollectRecallRoute);
    expect((sent.single.$2 as Map)['pos'], 0);
    // 刷新后：位空了 → 用刚才那一行配置显示「未开始」，按钮回到「采集」。
    expect(find.text('采集位1·采集6个·未开始'), findsOneWidget);
    expect(buttonOf(tester, 0).onPressed, isNotNull);
  });

  testWidgets('打开期间到点：按钮还写「召回」，点下去改成领取（不丢奖励）', (tester) async {
    var clockMs = now;
    final live = info(
      collectData: <String, Object?>{
        '0': slot(pet: 'e1', finishTime: now + 60000),
      },
    );
    final sent = <(String, Object?)>[];
    final ops = PetCollectOps(
      send: (route, body) async {
        sent.add((route, body));
        return <String, Object?>{'code': 200};
      },
      snapshot: () => live,
      clock: () => DateTime.fromMillisecondsSinceEpoch(clockMs),
    );
    await pump(
      tester,
      collectData: live['collectData'] as Map<String, Object?>?,
      ops: ops,
    );
    await tester.pumpAndSettle();
    expect(find.text('召回'), findsOneWidget);

    // 对话框一直开着，时间过了 2 分钟（不做逐秒倒计时，按钮文案还是旧的）。
    clockMs = now + 120000;
    await tester.tap(find.byKey(const ValueKey<String>('pet-collect-action-0')));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 3));

    expect(sent.single.$1, kPetCollectClaimRoute);
  });

  testWidgets('跟随全局每分钟刷新：到点后按钮变「领取」', (tester) async {
    var clockMs = now;
    final live = info(
      collectData: <String, Object?>{
        '0': slot(pet: 'e1', finishTime: now + 120000),
      },
    );
    final refresh = ChangeNotifier();
    final ops = PetCollectOps(
      send: (route, body) async => <String, Object?>{'code': 200},
      snapshot: () => live,
      clock: () => DateTime.fromMillisecondsSinceEpoch(clockMs),
    );
    await pump(
      tester,
      collectData: live['collectData'] as Map<String, Object?>?,
      ops: ops,
      refresh: refresh,
    );
    await tester.pumpAndSettle();
    expect(find.text('召回'), findsOneWidget);

    // 时间过了 3 分钟；全局每分钟刷新到来 → 按钮跟着翻成「领取」。
    clockMs = now + 180000;
    refresh.notifyListeners();
    await tester.pump();

    expect(find.text('领取'), findsOneWidget);
    refresh.dispose();
  });

  testWidgets('点「领取」发免费档 getCollectReward', (tester) async {
    final live = info(
      collectData: <String, Object?>{
        '0': slot(pet: 'e1', finishTime: now - 1000),
      },
    );
    final fake = fakeOps(() => live);
    await pump(
      tester,
      collectData: live['collectData'] as Map<String, Object?>?,
      ops: fake.ops,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('pet-collect-action-0')));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 3));

    expect(fake.sent, hasLength(1));
    expect(fake.sent.single.$1, kPetCollectClaimRoute);
    final body = fake.sent.single.$2 as Map;
    expect(body['pos'], 0);
    expect(body['double'], 0);
    expect(body['must'], 0);
  });

  testWidgets('点「采集」按这一位配置发 collect', (tester) async {
    final fake = fakeOps(info);
    await pump(
      tester,
      config: <String, Object?>{
        'rows': <Object?>[
          <String, Object?>{
            'pos': 0,
            'pet': 'e1',
            'gear': 1,
            'collectId': 101002001,
          },
        ],
      },
      vipLevel: 3,
      ops: fake.ops,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('pet-collect-action-0')));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 3));

    expect(fake.sent, hasLength(1));
    expect(fake.sent.single.$1, kPetCollectRoute);
    final body = fake.sent.single.$2 as Map;
    expect(body['pos'], 0);
    expect(body['collectId'], 101002001);
    expect(body['entityId'], 'e1');
    expect(body['gear'], 1);
  });

  testWidgets('三行宠物互斥：选过的宠物不再出现在别的位', (tester) async {
    await pump(tester);
    await tester.tap(
      find.byKey(const ValueKey<String>('pet-collect-row-0-pet')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('天马 Lv.37'));
    await tester.pumpAndSettle();

    await tester.tap(
      find.byKey(const ValueKey<String>('pet-collect-row-1-pet')),
    );
    await tester.pumpAndSettle();
    // 第 0 位的字段仍显示它；第 1 位的菜单里不该再有第二个。
    expect(find.text('天马 Lv.37'), findsOneWidget);
  });

  testWidgets('正在采集的宠物置灰并注明「采集中」', (tester) async {
    await pump(
      tester,
      collectData: <String, Object?>{
        '0': <String, Object?>{
          'collectId': 101002001,
          'petEntityId': 'e1',
          'reward': 0,
          'finishTime': 1,
        },
      },
    );
    await tester.tap(
      find.byKey(const ValueKey<String>('pet-collect-row-0-pet')),
    );
    await tester.pumpAndSettle();
    // 字段里已预填（1 个）+ 菜单里置灰的一项（1 个）。
    expect(find.text('天马 Lv.37 · 采集中'), findsNWidgets(2));
  });
}
