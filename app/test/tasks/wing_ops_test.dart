import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/core/clock.dart';
import 'package:zm5/core/logger.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/domain/bag.dart'
    show kRouteWarehouseToBag, kRouteBagToWarehouse;
import 'package:zm5/domain/dungeon_bag.dart' show BagCells;
import 'package:zm5/domain/plan.dart';
import 'package:zm5/domain/run.dart';
import 'package:zm5/domain/spend_decl.dart';
import 'package:zm5/domain/stock.dart' show StockScope;
import 'package:zm5/domain/wing.dart';
import 'package:zm5/engine/events.dart';
import 'package:zm5/engine/gate.dart';
import 'package:zm5/engine/pipeline.dart';
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/tasks/grow/wing_grow.dart';
import 'package:zm5/tasks/task.dart';

/// **翅膀三个任务的真跑回归**（2026-11-08）。
///
/// 用户报：穿戴 / 进阶必须重登账号才正常，羽毛镶嵌重登也不干活。根因不在任务
/// 本身，而在「回包没写回镜像」—— 这里用**真的**任务 + 真的表，把三条链跑一遍：
/// * 进阶：每升一级先按 `Wing` 表取料（仓库里的也算），材料用完**干净停下**，
///   不裸发让服务端报「道具数量不足」；
/// * 镶嵌：`bag.feather` 按真存档的 **Map** 形态给，能从背包里挑出羽毛；
/// * 穿戴：已经穿着的翅膀**不再发第二次 putOnEquip**（否则服务端「翅膀不存在!」）。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// 燕之翼三级：`_2` 要 A、`_3` 要 B、`_4` 要 C（C 故意不给）。
  final tables = <String, Object?>{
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
        'hole': 2,
        'consume_type': 'item',
        'consume_subType': 50515003,
        'consume_count': 1,
      },
      '150010001_4': <String, Object?>{
        'id': '150010001_4',
        'name': '燕之翼',
        'level': 4,
        'hole': 3,
        'consume_type': 'item',
        'consume_subType': 50515004,
        'consume_count': 1,
      },
      // 单孔翅膀（跨翅膀搬羽毛的回归用）。
      '150010003_1': <String, Object?>{
        'id': '150010003_1',
        'name': '单孔翼',
        'level': 1,
        'hole': 1,
        'consume_type': 'item',
        'consume_subType': 50515005,
        'consume_count': 1,
      },
    },
    'Prop': <String, Object?>{
      '101030001': <String, Object?>{'id': 50515057, 'name': '燕之翼', 'isConsume': 0},
      '101030002': <String, Object?>{'id': 50515002, 'name': '羽枝', 'isConsume': 0},
      '101030003': <String, Object?>{'id': 50515003, 'name': '雀羽', 'isConsume': 0},
      '101030004': <String, Object?>{'id': 50515004, 'name': '灵羽', 'isConsume': 0},
    },
  };

  /// 存档：燕之翼 [level] 级**穿在身上**；A 只放在仓库、B 在背包、C 没有。
  Map<String, Object?> mirror({bool withFeathers = false, int level = 1}) =>
      <String, Object?>{
    'bag': <String, Object?>{
      'item': <String, Object?>{
        '101030003': <String, Object?>{'id': '101030003', 'count': 1, 'isConsume': 0},
      },
      'warehouseItem': <String, Object?>{
        '101030002': <String, Object?>{'id': '101030002', 'count': 1, 'isConsume': 0},
      },
      'wing': <String, Object?>{},
      'feather': <String, Object?>{
        if (withFeathers) ...<String, Object?>{
          'f1': <String, Object?>{'entityId': 'f1', 'id': '160000001', 'atk': 10},
          'f2': <String, Object?>{'entityId': 'f2', 'id': '160000001', 'atk': 20},
        },
      },
      'itemBagMax': 48,
      'consumablesBagMax': 25,
      'itemWarehouseMax': 300,
      'consumablesWarehouseMax': 300,
    },
    'p1': <String, Object?>{
      'equipments': <String, Object?>{
        'wing': <String, Object?>{
          'id': '150010001',
          'entityId': 'w1',
          'level': level,
        },
      },
    },
  };

  /// 目标翅膀（角色1）孔 0 是弱羽毛，角色2 翅膀孔 0 是强羽毛 →
  /// 要「拆角色2 → 拆角色1原孔 → 镶角色1」三步。
  Map<String, Object?> crossWingInfo() => <String, Object?>{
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
        'wing': <String, Object?>{
          'id': '150010003',
          'entityId': 'w1',
          'level': 1,
          'inlay': <String, Object?>{
            '0': <String, Object?>{
              'entityId': 'weak',
              'id': '160000001',
              'atk': 10,
            },
          },
        },
      },
    },
    'p2': <String, Object?>{
      'equipments': <String, Object?>{
        'wing': <String, Object?>{
          'id': '150010003',
          'entityId': 'w2',
          'level': 1,
          'inlay': <String, Object?>{
            '0': <String, Object?>{
              'entityId': 'strong',
              'id': '160000001',
              'atk': 99,
            },
          },
        },
      },
    },
  };

  Account account() => Account(
    id: 'a1',
    label: '号1',
    username: 'u',
    slots: <SlotInfo>[
      // 「背包-仓库算法」开着的存档（用户那个档就是开着的）：
      // 关着时 `ensureItemNeeds` 直接放行，仓库里的材料根本不会去取。
      SlotInfo(index: 0, slotSettings: SlotSettings(bagWarehouse: true)),
    ],
  );

  final ctx = DailyContext(
    slot: SlotInfo(index: 0),
    serverTime: DateTime(2026, 11, 8, 12),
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
    required PlanStep step,
    required Map<String, Object?> info,
    required Future<Object?> Function(String route, Object? body) send,
    BagCells? Function()? bagFreeOf,
  }) => runPlan(
    account: account(),
    plan: Plan(
      id: 'p',
      name: 'P',
      steps: <PlanStep>[
        step,
      ],
    ),
    gate: RequestGate(
      send: send,
      log: Logger()..minLevel = LogLevel.error,
      clock: FakeClock(DateTime(2026, 11, 8, 12)),
      dailyLimit: 100,
      minIntervalMs: 0,
    ),
    log: Logger()..minLevel = LogLevel.error,
    events: EngineEvents(),
    clock: FakeClock(DateTime(2026, 11, 8, 12)),
    runId: 'run-1',
    lookup: (type) => type == taskType ? task : null,
    executabilityEngine: _PassEngine(),
    contextOf: (_) => ctx,
    configOf: (t) => tables[t],
    saveInfoOf: () => info,
    bagFreeOf: bagFreeOf,
  );

  /// 翅膀进阶的步骤参数（选择器存下来的那份）。
  PlanStep wingStep(String taskType) => PlanStep(
    taskType: taskType,
    params: <String, Object?>{
      'cfg': <String, Object?>{'series': 150010001, 'name': '燕之翼'},
    },
  );

  test('进阶：每级先取料（仓库也算），材料用完干净停下，不裸发', () async {
    final sent = <String>[];
    final info = mirror();
    final r = await run(
      taskType: 'wing_advance',
      task: const WingAdvanceTask(),
      step: wingStep('wing_advance'),
      info: info,
      send: (route, body) async {
        sent.add(route);
        if (route == kWingGrowUpgradeRoute) {
          // 服务端把 level +1 写回；线路上的合并我们在这里模拟（同 core.dart）。
          final lvl = wingLevelOf(info, '150010001');
          applyWingUpdate(info, <String, Object?>{
            'id': '150010001',
            'entityId': 'w1',
            'level': lvl + 1,
          });
          return <String, Object?>{'code': 200};
        }
        return <String, Object?>{'code': 200};
      },
    );

    expect(
      sent,
      <String>[
        kRouteWarehouseToBag, // 1 级 → 2 级要的「羽枝」只在仓库
        kWingGrowUpgradeRoute, // 升到 2
        kWingGrowUpgradeRoute, // 2 → 3 要的「雀羽」本来就在背包
      ],
      reason: '每级都要先把料备齐再发包；仓库里的料也得取',
    );
    expect(
      sent.where((s) => s == kRouteBagToWarehouse),
      isEmpty,
      reason: '进阶不该往仓库里存东西',
    );
    final msg = r.steps.first.message;
    expect(msg, contains('进阶 2次'));
    expect(msg, contains('材料用完'), reason: '材料不够要明说，不能裸发给服务端报错');
  });

  test('进阶：一级材料都不够 → 一个 upgrade 都不发', () async {
    final sent = <String>[];
    final info = mirror();
    // 拿走仓库里的羽枝，也拿走背包里的雀羽 → 1 级都升不了。
    ((info['bag'] as Map)['warehouseItem'] as Map).clear();
    ((info['bag'] as Map)['item'] as Map).clear();

    final r = await run(
      taskType: 'wing_advance',
      task: const WingAdvanceTask(),
      step: wingStep('wing_advance'),
      info: info,
      send: (route, body) async {
        sent.add(route);
        return <String, Object?>{'code': 200};
      },
    );
    expect(sent, isNot(contains(kWingGrowUpgradeRoute)));
    expect(r.steps.first.message, contains('材料不足'));
  });

  test('镶嵌：bag.feather 是 Map（真存档形态）也能挑出羽毛，且不重穿已穿的翅膀', () async {
    final sent = <(String, Object?)>[];
    final info = mirror(withFeathers: true);

    Future<Object?> send(String route, Object? body) async {
      sent.add((route, body));
      if (route == kWingGrowInlayRoute) {
        final b = body! as Map;
        final worn = (((info['p1'] as Map)['equipments']) as Map)['wing'] as Map;
        final inlay = (worn['inlay'] as Map?) ?? <String, Object?>{};
        final fid = '${b['featherEntityId']}';
        inlay['${b['i']}'] = <String, Object?>{
          'entityId': fid,
          'id': '160000001',
          'atk': fid == 'f2' ? 20 : 10,
        };
        worn['inlay'] = inlay;
        ((info['bag'] as Map)['feather'] as Map).remove(fid);
        return <String, Object?>{'code': 200, 'wing': worn};
      }
      return <String, Object?>{'code': 200};
    }

    await run(
      taskType: 'wing_feather_inlay',
      task: const WingFeatherInlayTask(),
      step: wingStep('wing_feather_inlay'),
      info: info,
      send: send,
    );

    expect(
      sent.map((e) => e.$1),
      isNot(contains(kWingGrowPutOnRoute)),
      reason: '翅膀已经穿着，再发一次 putOnEquip 服务端就回「翅膀不存在!」',
    );
    final inlays = sent
        .where((e) => e.$1 == kWingGrowInlayRoute)
        .map((e) => e.$2! as Map)
        .toList();
    expect(inlays.length, 2, reason: '两个孔都要镶');
    expect(inlays[0]['featherEntityId'], 'f2', reason: '先镶战力最高的');
    expect(inlays[0]['i'], 0);
    expect(inlays[1]['featherEntityId'], 'f1');
    expect(inlays[1]['i'], 1);
  });

  test('镶嵌：目标固定为角色1翅膀；更强羽毛在别的翅膀上时先拆再镶', () async {
    final sent = <(String, Object?)>[];
    final info = crossWingInfo();

    Map<String, Object?> wingByEid(String eid) {
      final p1 = (((info['p1'] as Map)['equipments']) as Map)['wing'] as Map;
      if ('${p1['entityId']}' == eid) return p1.cast<String, Object?>();
      final p2 = (((info['p2'] as Map)['equipments']) as Map)['wing'] as Map;
      return p2.cast<String, Object?>();
    }

    Future<Object?> send(String route, Object? body) async {
      sent.add((route, body));
      final b = body! as Map;
      if (route == kWingGrowUninlayRoute) {
        final wing = wingByEid('${b['entityId']}');
        final inlay = wing['inlay'] as Map;
        final node = inlay.remove('${b['i']}');
        if (node is Map) {
          ((info['bag'] as Map)['feather'] as Map)['${node['entityId']}'] = node;
        }
        return <String, Object?>{'code': 200, 'wing': wing, 'feather': node};
      }
      if (route == kWingGrowInlayRoute) {
        final wing = wingByEid('${b['entityId']}');
        final bag = (info['bag'] as Map)['feather'] as Map;
        final node =
            bag.remove('${b['featherEntityId']}') ??
            <String, Object?>{
              'entityId': '${b['featherEntityId']}',
              'id': '160000001',
            };
        (wing['inlay'] as Map)['${b['i']}'] = node;
        return <String, Object?>{'code': 200, 'wing': wing};
      }
      return <String, Object?>{'code': 200};
    }

    await run(
      taskType: 'wing_feather_inlay',
      task: const WingFeatherInlayTask(),
      step: wingStep('wing_feather_inlay'),
      info: info,
      send: send,
    );

    expect(
      sent.map((e) => e.$1),
      <String>[
        kWingGrowUninlayRoute, // 先从角色2翅膀拆下最强
        kWingGrowUninlayRoute, // 再腾出角色1目标孔（原有更弱的）
        kWingGrowInlayRoute, // 最后镶到角色1
      ],
    );
    expect((sent[0].$2! as Map)['entityId'], 'w2');
    expect((sent[0].$2! as Map)['i'], 0);
    expect((sent[1].$2! as Map)['entityId'], 'w1');
    expect((sent[2].$2! as Map)['entityId'], 'w1');
    expect((sent[2].$2! as Map)['featherEntityId'], 'strong');
    expect((sent[2].$2! as Map)['i'], 0);
  });

  test('镶嵌：羽毛背包没有空位 → 一个包都不发，按正常结束报一句', () async {
    // 用户 2026-11-11：背包满时日志报「腾出羽毛孔失败…；失败 1 项」。
    // 拆下来的羽毛要先回背包，只有 1 格却要拆两根 → 干脆不拆，也别报失败。
    final sent = <String>[];
    final r = await run(
      taskType: 'wing_feather_inlay',
      task: const WingFeatherInlayTask(),
      step: wingStep('wing_feather_inlay'),
      info: crossWingInfo(),
      bagFreeOf: () => const BagCells(feather: 1),
      send: (route, body) async {
        sent.add(route);
        return <String, Object?>{'code': 200};
      },
    );

    expect(sent, isEmpty, reason: '拆了没处放，发了也是白挨拒');
    expect(r.steps.first.ok, isTrue, reason: '背包满不是任务失败');
    expect(r.steps.first.message, contains('羽毛背包满了'));
    expect(r.steps.first.message, isNot(contains('失败')));
  });

  test('镶嵌：拆羽毛被「背包满」拒 → 吞掉那次失败，结果仍是成功', () async {
    // 空格读不出来（bagFree 为 null）时预检放行，只能靠回包兜底。
    final sent = <String>[];
    final r = await run(
      taskType: 'wing_feather_inlay',
      task: const WingFeatherInlayTask(),
      step: wingStep('wing_feather_inlay'),
      info: crossWingInfo(),
      send: (route, body) async {
        sent.add(route);
        if (route == kWingGrowUninlayRoute) {
          return <String, Object?>{'code': 201};
        }
        return <String, Object?>{'code': 200};
      },
    );

    expect(
      sent,
      <String>[kWingGrowUninlayRoute],
      reason: '第一拆被拒就停，别再拿次数去赌',
    );
    expect(r.steps.first.ok, isTrue, reason: '「暂时不换」不是失败');
    expect(r.steps.first.message, contains('羽毛背包满了'));
    expect(r.steps.first.message, isNot(contains('失败')));
  });

  test('镶嵌：孔里那根都更强 → 一个包都不发，但要说清原因', () async {
    // 用户 2026-11-08 报的「提示可镶嵌，日志只说未镶嵌」：老实现四个静默
    // `break`（孔数读不出 / 没羽毛 / 每孔都更好 / 没做成）都只留一句
    // 「未镶嵌（0ms）」，看不出是没事可做还是坏了。
    final sent = <String>[];
    final info = mirror(withFeathers: true);
    final wing =
        (((info['p1'] as Map)['equipments']) as Map)['wing'] as Map;
    wing['inlay'] = <String, Object?>{
      '0': <String, Object?>{'entityId': 'x1', 'id': '160000001', 'atk': 99},
      '1': <String, Object?>{'entityId': 'x2', 'id': '160000001', 'atk': 99},
    };

    final r = await run(
      taskType: 'wing_feather_inlay',
      task: const WingFeatherInlayTask(),
      step: wingStep('wing_feather_inlay'),
      info: info,
      send: (route, body) async {
        sent.add(route);
        return <String, Object?>{'code': 200};
      },
    );

    expect(
      sent,
      isEmpty,
      reason: '孔里都更强，拆下来再镶回去是白折腾（老实现会乒乓）',
    );
    expect(r.steps.first.message, contains('没有更强'));
  });

  test('进阶：到满阶 → 一个包都不发，说「已到满阶」而不是「材料读不出来」', () async {
    final sent = <String>[];
    // 本文件的表最高 4 级（`_1`…`_4`）；4 级的下一行不存在。
    final info = mirror(level: 4);

    final r = await run(
      taskType: 'wing_advance',
      task: const WingAdvanceTask(),
      step: wingStep('wing_advance'),
      info: info,
      send: (route, body) async {
        sent.add(route);
        return <String, Object?>{'code': 200};
      },
    );

    expect(sent, isEmpty, reason: '满阶了还发包只会换来服务端拒绝');
    expect(r.steps.first.message, contains('满阶'));
  });
}

/// 一律「可执行」的假判定引擎（本文件只关心执行，不关心四态）。
class _PassEngine implements ExecutabilityEngineBase {
  @override
  ExecutabilityResult evaluate(DailyTaskInfo task, DailyContext ctx) =>
      const ExecutabilityResult(executable: true, reasons: <String>[]);
}
