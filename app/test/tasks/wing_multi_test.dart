import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/core/clock.dart';
import 'package:zm5/core/logger.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/domain/bag.dart' show kRouteWarehouseToBag;
import 'package:zm5/domain/plan.dart';
import 'package:zm5/domain/run.dart';
import 'package:zm5/domain/spend_decl.dart';
import 'package:zm5/domain/stock.dart' show StockScope;
import 'package:zm5/domain/wing.dart' show applyWingUpdate, wingLevelOf;
import 'package:zm5/engine/events.dart';
import 'package:zm5/engine/gate.dart';
import 'package:zm5/engine/pipeline.dart';
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/tasks/grow/wing_grow.dart';
import 'package:zm5/tasks/task.dart';

/// **多选 / 单选的行为边界**（2026-11-08 用户拍板）。
///
/// * 解锁、进阶**多选**：`cfg['series']` 是 `List<int>`，逐只取料 + 逐只发包；
/// * 穿戴、镶嵌**单选**：同样能读到 List，但只认第一只（穿只能穿一只、
///   羽毛只镶身上那只）；
/// * 老方案里的 `cfg['series']` 是 int —— 两种都要能跑（老方案的回归在
///   `wing_ops_test.dart` 里，那边用的就是 int）。
///
/// 用两只翅膀（燕之翼 / 青雀凝华），激活料故意一只放仓库、一只放背包：
/// 只要实现"只取一次料"或"只处理第一只"，这里的断言立刻红。
///
/// 表是**自造的最小切片**：青雀凝华的激活料给成「羽枝」，不跟燕之翼抢同一件
/// 道具（真表里 50515057 那种 8 位 id 被多行复用的情况由 `resolveArchiveId`
/// 按名字唯一化，另有 `spend_decl_test` 守着）。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// 两只翅膀各三级；`_2` / `_3` 的材料互不相同（不互相抢料）。
  final tables = <String, Object?>{
    'WingId': <String, Object?>{
      '150010001': <String, Object?>{'order': 1, 'name': '燕之翼'},
      '150010002': <String, Object?>{'order': 2, 'name': '青雀凝华'},
    },
    'Wing': <String, Object?>{
      '150010001_1': <String, Object?>{
        'id': '150010001_1',
        'name': '燕之翼',
        'level': 1,
        'hole': 2,
        'consume_type': 'item',
        'consume_subType': 50515057,
        'consume_count': 1,
      },
      '150010001_2': <String, Object?>{
        'id': '150010001_2',
        'name': '燕之翼',
        'level': 2,
        'hole': 2,
        'consume_type': 'item',
        'consume_subType': 50515002,
        'consume_count': 1,
      },
      '150010001_3': <String, Object?>{
        'id': '150010001_3',
        'name': '燕之翼',
        'level': 3,
        'hole': 3,
        'consume_type': 'item',
        'consume_subType': 50515003,
        'consume_count': 1,
      },
      '150010002_1': <String, Object?>{
        'id': '150010002_1',
        'name': '青雀凝华',
        'level': 1,
        'hole': 2,
        'consume_type': 'item',
        'consume_subType': 50515002,
        'consume_count': 1,
      },
      '150010002_2': <String, Object?>{
        'id': '150010002_2',
        'name': '青雀凝华',
        'level': 2,
        'hole': 2,
        'consume_type': 'item',
        'consume_subType': 50515009,
        'consume_count': 1,
      },
      '150010002_3': <String, Object?>{
        'id': '150010002_3',
        'name': '青雀凝华',
        'level': 3,
        'hole': 3,
        'consume_type': 'item',
        'consume_subType': 50515010,
        'consume_count': 1,
      },
    },
    'Prop': <String, Object?>{
      '101030001': <String, Object?>{'id': 50515057, 'name': '燕之翼', 'isConsume': 0},
      '101030002': <String, Object?>{'id': 50515002, 'name': '羽枝', 'isConsume': 0},
      '101030003': <String, Object?>{'id': 50515003, 'name': '雀羽', 'isConsume': 0},
      '101030009': <String, Object?>{'id': 50515009, 'name': '青雀羽', 'isConsume': 0},
      '101030010': <String, Object?>{'id': 50515010, 'name': '青雀灵羽', 'isConsume': 0},
    },
  };

  /// 存档镜像：两只翅膀都**没解锁**；燕之翼的激活料在仓库，青雀凝华的在背包。
  Map<String, Object?> mirror({bool secondMaterial = true}) => <String, Object?>{
    'bag': <String, Object?>{
      'item': <String, Object?>{
        if (secondMaterial)
          '101030002': <String, Object?>{'id': '101030002', 'count': 1, 'isConsume': 0},
      },
      'warehouseItem': <String, Object?>{
        '101030001': <String, Object?>{'id': '101030001', 'count': 1, 'isConsume': 0},
      },
      'wing': <String, Object?>{},
      'feather': <String, Object?>{},
      'itemBagMax': 48,
      'consumablesBagMax': 25,
      'itemWarehouseMax': 300,
      'consumablesWarehouseMax': 300,
    },
    'p1': <String, Object?>{'equipments': <String, Object?>{}},
  };

  Account account() => Account(
    id: 'a1',
    label: '号1',
    username: 'u',
    slots: <SlotInfo>[
      SlotInfo(index: 0, slotSettings: SlotSettings(bagWarehouse: true)),
    ],
  );

  final ctx = DailyContext(
    slot: SlotInfo(index: 0),
    serverTime: DateTime(2026, 11, 8, 15),
    catalog: FunctionOpenCatalog(),
    questMap: <int, dynamic>{},
    passedLevels: null,
    monthCardData: null,
    liveness: 0,
    tables: (t) => tables[t],
  );

  setUp(() {
    activeSpendCatalog = const SpendCatalog(<String, SpendRule>{
      'scene.wingHandler.upgrade': SpendRule(
        table: 'Wing',
        row: r'${arg.cfg.series}_${item.level + 1}',
        scope: StockScope.bagAndWarehouse,
      ),
    });
  });

  tearDown(() => activeSpendCatalog = SpendCatalog.empty);

  Future<Run> run({
    required String taskType,
    required Task task,
    required Object? series,
    required Map<String, Object?> info,
    required Future<Object?> Function(String route, Object? body) send,
  }) => runPlan(
    account: account(),
    plan: Plan(
      id: 'p',
      name: 'P',
      steps: <PlanStep>[
        PlanStep(
          taskType: taskType,
          params: <String, Object?>{
            'cfg': <String, Object?>{'series': series, 'name': '燕之翼'},
          },
        ),
      ],
    ),
    gate: RequestGate(
      send: send,
      log: Logger()..minLevel = LogLevel.error,
      clock: FakeClock(DateTime(2026, 11, 8, 15)),
      dailyLimit: 100,
      minIntervalMs: 0,
    ),
    log: Logger()..minLevel = LogLevel.error,
    events: EngineEvents(),
    clock: FakeClock(DateTime(2026, 11, 8, 15)),
    runId: 'run-1',
    lookup: (type) => type == taskType ? task : null,
    executabilityEngine: _PassEngine(),
    contextOf: (_) => ctx,
    configOf: (t) => tables[t],
    saveInfoOf: () => info,
  );

  test('解锁多选：两只都解锁，各自的料各取各的（仓库 / 背包都算）', () async {
    final info = mirror();
    final sent = <(String, Object?)>[];
    await run(
      taskType: 'wing_unlock',
      task: const WingUnlockTask(),
      series: <int>[150010001, 150010002],
      info: info,
      send: (route, body) async {
        sent.add((route, body));
        return <String, Object?>{'code': 200};
      },
    );

    expect(
      sent.map((e) => e.$1).toList(),
      <String>[kRouteWarehouseToBag, kWingGrowUpgradeRoute, kWingGrowUpgradeRoute],
      reason: '燕之翼的料在仓库（要先取），青雀凝华的料在背包（直接用）',
    );
    expect(
      sent
          .where((e) => e.$1 == kWingGrowUpgradeRoute)
          .map((e) => '${(e.$2! as Map)['wingId']}'),
      <String>['150010001', '150010002'],
      reason: '按选择顺序逐只发包，少一只就是"只处理了第一只"',
    );
  });

  test('解锁多选：某只材料不够 → 其余照做，日志点名不足', () async {
    final info = mirror(secondMaterial: false);
    final sent = <String>[];
    final r = await run(
      taskType: 'wing_unlock',
      task: const WingUnlockTask(),
      series: <int>[150010001, 150010002],
      info: info,
      send: (route, body) async {
        sent.add(route);
        return <String, Object?>{'code': 200};
      },
    );

    expect(
      sent.where((s) => s == kWingGrowUpgradeRoute).length,
      1,
      reason: '只有一只的料够，就只发一只；不够的那只不许裸发',
    );
    final msg = r.steps.first.message;
    expect(msg, contains('解锁 1只'));
    expect(msg, contains('激活材料不足'));
  });

  test('进阶多选：两只都往上走（每只各自取料）', () async {
    final info = <String, Object?>{
      'bag': <String, Object?>{
        'item': <String, Object?>{
          '101030002': <String, Object?>{'id': '101030002', 'count': 1},
          '101030009': <String, Object?>{'id': '101030009', 'count': 1},
        },
        'warehouseItem': <String, Object?>{},
        'wing': <String, Object?>{
          'w2': <String, Object?>{'id': '150010002', 'entityId': 'w2', 'level': 1},
        },
        'feather': <String, Object?>{},
        'itemBagMax': 48,
        'consumablesBagMax': 25,
        'itemWarehouseMax': 300,
        'consumablesWarehouseMax': 300,
      },
      'p1': <String, Object?>{
        'equipments': <String, Object?>{
          'wing': <String, Object?>{'id': '150010001', 'entityId': 'w1', 'level': 1},
        },
      },
    };

    final sent = <(String, Object?)>[];
    final r = await run(
      taskType: 'wing_advance',
      task: const WingAdvanceTask(),
      series: <int>[150010001, 150010002],
      info: info,
      send: (route, body) async {
        sent.add((route, body));
        if (route == kWingGrowUpgradeRoute) {
          // 真实链路里 `save_state/core.dart::_mergeResponse` 就是把回包的
          // 新等级写回镜像（这里照做，否则 `_advance` 会一直按 1 级取料）。
          final id = '${(body! as Map)['wingId']}';
          applyWingUpdate(info, <String, Object?>{
            'id': id,
            'entityId': id == '150010001' ? 'w1' : 'w2',
            'level': wingLevelOf(info, id) + 1,
          });
        }
        return <String, Object?>{'code': 200};
      },
    );

    final advanced = sent
        .where((e) => e.$1 == kWingGrowUpgradeRoute)
        .map((e) => '${(e.$2! as Map)['wingId']}')
        .toList();
    expect(
      advanced,
      <String>['150010001', '150010002'],
      reason: '两只都要进阶；只动第一只说明多选没接进执行体',
    );
    expect(r.steps.first.message, contains('进阶 2次'));
  });

  test('多选报错点名正确的那只（不能拿第一只的名字冒充）', () async {
    // 只有燕之翼已拥有；青雀凝华没解锁，而 `cfg['name']` 存的是「燕之翼」。
    final info = <String, Object?>{
      'bag': <String, Object?>{
        'item': <String, Object?>{},
        'warehouseItem': <String, Object?>{},
        'wing': <String, Object?>{},
        'feather': <String, Object?>{},
        'itemBagMax': 48,
        'consumablesBagMax': 25,
        'itemWarehouseMax': 300,
        'consumablesWarehouseMax': 300,
      },
      'p1': <String, Object?>{
        'equipments': <String, Object?>{
          'wing': <String, Object?>{'id': '150010001', 'entityId': 'w1', 'level': 1},
        },
      },
    };

    final r = await run(
      taskType: 'wing_advance',
      task: const WingAdvanceTask(),
      series: <int>[150010001, 150010002],
      info: info,
      send: (route, body) async => <String, Object?>{'code': 200},
    );

    final msg = r.steps.first.message;
    expect(
      msg,
      contains('青雀凝华'),
      reason: '点名要按翅膀 id 查表，不能拿 cfg["name"]（第一只）糊上去',
    );
  });

  test('穿戴单选：选了多只也只穿第一只（穿只能穿一只）', () async {
    final info = <String, Object?>{
      'bag': <String, Object?>{
        'item': <String, Object?>{},
        'warehouseItem': <String, Object?>{},
        'wing': <String, Object?>{
          'w1': <String, Object?>{'id': '150010001', 'entityId': 'w1', 'level': 1},
          'w2': <String, Object?>{'id': '150010002', 'entityId': 'w2', 'level': 1},
        },
        'feather': <String, Object?>{},
        'itemBagMax': 48,
        'consumablesBagMax': 25,
        'itemWarehouseMax': 300,
        'consumablesWarehouseMax': 300,
      },
      'p1': <String, Object?>{'equipments': <String, Object?>{}},
    };

    final sent = <(String, Object?)>[];
    await run(
      taskType: 'wing_wear',
      task: const WingWearTask(),
      series: <int>[150010001, 150010002],
      info: info,
      send: (route, body) async {
        sent.add((route, body));
        return <String, Object?>{'code': 200};
      },
    );

    final putOn = sent.where((e) => e.$1 == kWingGrowPutOnRoute).toList();
    expect(putOn.length, 1, reason: '穿戴是单选口径，多值只认第一只');
    expect('${(putOn.single.$2! as Map)['entityId']}', 'w1');
  });

  test('镶嵌单选：选了多只也只镶第一只（羽毛只镶身上那只）', () async {
    final info = <String, Object?>{
      'bag': <String, Object?>{
        'item': <String, Object?>{},
        'warehouseItem': <String, Object?>{},
        'wing': <String, Object?>{
          'w2': <String, Object?>{'id': '150010002', 'entityId': 'w2', 'level': 1},
        },
        'feather': <String, Object?>{
          'f1': <String, Object?>{'entityId': 'f1', 'id': '160000001', 'atk': 10},
          'f2': <String, Object?>{'entityId': 'f2', 'id': '160000001', 'atk': 20},
        },
        'itemBagMax': 48,
        'consumablesBagMax': 25,
        'itemWarehouseMax': 300,
        'consumablesWarehouseMax': 300,
      },
      'p1': <String, Object?>{
        'equipments': <String, Object?>{
          'wing': <String, Object?>{'id': '150010001', 'entityId': 'w1', 'level': 1},
        },
      },
    };

    final sent = <(String, Object?)>[];
    await run(
      taskType: 'wing_feather_inlay',
      task: const WingFeatherInlayTask(),
      series: <int>[150010001, 150010002],
      info: info,
      send: (route, body) async {
        sent.add((route, body));
        if (route == kWingGrowInlayRoute) {
          final b = body! as Map;
          final worn = (((info['p1'] as Map)['equipments']) as Map)['wing'] as Map;
          final inlay = (worn['inlay'] as Map?) ?? <String, Object?>{};
          inlay['${b['i']}'] = <String, Object?>{
            'entityId': '${b['featherEntityId']}',
            'id': '160000001',
          };
          worn['inlay'] = inlay;
          ((info['bag'] as Map)['feather'] as Map).remove('${b['featherEntityId']}');
          return <String, Object?>{'code': 200, 'wing': worn};
        }
        return <String, Object?>{'code': 200};
      },
    );

    final inlays = sent.where((e) => e.$1 == kWingGrowInlayRoute).toList();
    expect(inlays, isNotEmpty, reason: '第一只有空孔 + 背包有羽毛，应该镶上');
    expect(
      inlays.map((e) => '${(e.$2! as Map)['entityId']}').toSet(),
      <String>{'w1'},
      reason: '镶嵌是单选口径：不许跑到第二只（w2）上去',
    );
    expect(
      sent.map((e) => e.$1),
      isNot(contains(kWingGrowPutOnRoute)),
      reason: '第一只本来就穿着，不该再穿一次',
    );
  });
}

/// 一律「可执行」的假判定引擎（本文件只关心执行，不关心四态）。
class _PassEngine implements ExecutabilityEngineBase {
  @override
  ExecutabilityResult evaluate(DailyTaskInfo task, DailyContext ctx) =>
      const ExecutabilityResult(executable: true, reasons: <String>[]);
}
