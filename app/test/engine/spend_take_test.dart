import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/core/clock.dart';
import 'package:zm5/core/logger.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/domain/bag.dart' show kRouteWarehouseToBag;
import 'package:zm5/domain/plan.dart';
import 'package:zm5/domain/run.dart';
import 'package:zm5/domain/spend_decl.dart';
import 'package:zm5/domain/stock.dart' show StockScope;
import 'package:zm5/engine/events.dart';
import 'package:zm5/engine/gate.dart';
import 'package:zm5/engine/pipeline.dart';
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/tasks/daily_task.dart';
import 'package:zm5/tasks/grow/wing_grow.dart';
import 'package:zm5/tasks/task.dart';

/// **取料回归**（2026-11-08，用户报「燕之翼在仓库里却解锁失败」）。
///
/// 这一条钉的是「声明 → 取料 → 跑任务」的**整条链**，而不是任何单件：
/// * 用**真的** `WingUnlockTask`；
/// * 用**真的** Wing / Prop 表行（`150010001_1` 的 `consume_subType=50515057`）；
/// * 材料**只放在仓库**，背包一个都没有。
///
/// 老实现（`wing_grow._unlock` 直接发 upgrade、全项目没人读 `consume_*`）
/// 会让这里只剩一条 `upgrade`，服务端回「道具数量不足」—— 正是线上那条
/// `[engine] 翅膀解锁 · 翅膀已到顶（解锁失败）`。
///
/// **取料的发起方**（2026-11-08 解锁改多选时收口）：解锁声明成
/// `SpendSpec.runtime()`，由 `_unlock` 逐只调 `ensureItemNeeds`（与
/// `wing_advance` 完全同构）—— 多选时每只的消耗行都不同，引擎跑前那一次
/// （`arg.cfg.series` 只有一个值）表达不了。所以这里断言的是**线上行为**：
/// 先 `warehouseToBag`、再 `upgrade`，顺序反了就是那个 bug；材料真不够时
/// 一个业务包都不发。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// 真表的最小切片：燕之翼那一行 + 两个共用 8 位 id 的 Prop 行。
  ///
  /// `50515057` 同时是「燕之翼」`101030001` 与「青雀凝华」`101030129` 的行内 id
  /// —— 换算必须按名字唯一化，取"第一个"就会查错。
  final tables = <String, Object?>{
    'Wing': <String, Object?>{
      '150010001_1': <String, Object?>{
        'id': '150010001_1',
        'name': '燕之翼',
        'level': 1,
        'consume_type': 'item',
        'consume_subType': 50515057,
        'consume_count': 1,
      },
    },
    'Prop': <String, Object?>{
      '101030001': <String, Object?>{
        'id': 50515057,
        'name': '燕之翼',
        'isConsume': 0,
      },
      '101030129': <String, Object?>{
        'id': 50515057,
        'name': '青雀凝华',
        'isConsume': 0,
      },
    },
  };

  /// 存档镜像：[warehouse] 个燕之翼放在仓库，背包永远是空的。
  Map<String, Object?> mirror({int warehouse = 1}) => <String, Object?>{
    'bag': <String, Object?>{
      'item': <Object?>[],
      'warehouseItem': <Object?>[
        if (warehouse > 0)
          <String, Object?>{'id': '101030001', 'count': warehouse},
      ],
      'itemBagMax': 48,
      'consumablesBagMax': 25,
      'itemWarehouseMax': 300,
      'consumablesWarehouseMax': 300,
      'wing': <Object?>[],
    },
    'p1': <String, Object?>{
      'equipments': <String, Object?>{},
    },
  };

  Account account({required bool bagWarehouse}) => Account(
    id: 'a1',
    label: '号1',
    username: 'u',
    slots: <SlotInfo>[
      SlotInfo(
        index: 0,
        slotSettings: SlotSettings(bagWarehouse: bagWarehouse),
      ),
    ],
  );

  DailyContext ctx0() => DailyContext(
    slot: SlotInfo(index: 0),
    serverTime: DateTime(2026, 11, 8, 9),
    catalog: FunctionOpenCatalog(),
    questMap: <int, dynamic>{},
    passedLevels: null,
    monthCardData: null,
    liveness: 0,
    tables: (t) => tables[t],
  );

  final plan = Plan(
    id: 'p',
    name: 'P',
    steps: <PlanStep>[
      PlanStep(
        taskType: 'wing_unlock',
        // 步骤参数就是选择器存下来的那份：`cfg.series` 是翅膀 id。
        params: <String, Object?>{
          'cfg': <String, Object?>{'series': 150010001, 'name': '燕之翼'},
        },
      ),
    ],
  );

  setUp(() {
    // 真实声明表里那条规则（`assets/routes/spend.json` 的同一个模板）。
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
    required List<String> sent,
    required Map<String, Object?> info,
    bool bagWarehouse = true,
  }) => runPlan(
    account: account(bagWarehouse: bagWarehouse),
    plan: plan,
    gate: RequestGate(
      send: (route, body) async {
        sent.add(route);
        return <String, Object?>{'code': 200};
      },
      log: Logger()..minLevel = LogLevel.error,
      clock: FakeClock(DateTime(2026, 11, 8, 9)),
      dailyLimit: 100,
      minIntervalMs: 0,
    ),
    log: Logger()..minLevel = LogLevel.error,
    events: EngineEvents(),
    clock: FakeClock(DateTime(2026, 11, 8, 9)),
    runId: 'run-1',
    lookup: (type) =>
        type == 'wing_unlock' ? const WingUnlockTask() : null,
    executabilityEngine: _PassEngine(),
    contextOf: (_) => ctx0(),
    configOf: (t) => tables[t],
    saveInfoOf: () => info,
  );

  test('材料只在仓库 → 先 warehouseToBag 取出来，再发 upgrade', () async {
    final sent = <String>[];
    final r = await run(sent: sent, info: mirror());

    expect(
      sent,
      <String>[kRouteWarehouseToBag, kWingGrowUpgradeRoute],
      reason: '必须先把燕之翼取到背包，再解锁；顺序反了就是线上那个 bug',
    );
    expect(r.steps.first.message, isNot(contains('跳过')));
  });

  test('背包和仓库都没有 → 一个业务包都不发，日志说「激活材料不足」', () async {
    final sent = <String>[];
    final r = await run(sent: sent, info: mirror(warehouse: 0));

    expect(sent, isEmpty, reason: '确实不够时不许裸发 upgrade 赌服务端');
    // 四态规则（`WingUnlockRule`）本来就会把这一步拦成「不可执行 / 跳过」；
    // 这里用假判定引擎强制放行，走的是 run 内的兜底 —— 它也必须干净停下，
    // 而不是把"不够"丢给服务端换一句「道具数量不足」。
    expect(r.steps.first.message, contains('激活材料不足'));
  });

  test('开关关着 → 不取料（行为与老版本一致，也不假装够）', () async {
    final sent = <String>[];
    await run(sent: sent, info: mirror(), bagWarehouse: false);

    expect(sent, isNot(contains(kRouteWarehouseToBag)));
    expect(sent, contains(kWingGrowUpgradeRoute));
  });
}

/// 一律「可执行」的假判定引擎（本文件只关心取料，不关心四态）。
class _PassEngine implements ExecutabilityEngineBase {
  @override
  ExecutabilityResult evaluate(DailyTaskInfo task, DailyContext ctx) =>
      const ExecutabilityResult(executable: true, reasons: <String>[]);
}
