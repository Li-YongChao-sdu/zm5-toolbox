import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/domain/spend_decl.dart';
import 'package:zm5/domain/stock.dart' show StockScope;
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/tasks/daily_task.dart';
import 'package:zm5/tasks/service/gate.dart';
import 'package:zm5/tasks/service/rules/grow.dart';
import 'package:zm5/tasks/task.dart' show TaskParam;

/// **翅膀解锁的四态：仓库要算进来，且不能拿别人的材料否决你**（2026-11-08）。
///
/// 用户报的第二例：跑通取料之后，芯片反而写「不可执行 · 激活材料不足」——
/// 他仓库里明明有燕之翼的激活道具（`101030001`）。
///
/// 两个可能的错处，这里一次钉死：
/// 1. **仓库没参与**：`DailyContext.stock` 的 `warehouseEnabled` 没接上存档开关
///    （关了 → `StockScope.bagAndWarehouse` 退化成只看背包）；
/// 2. **判错了对象**：规则按 `locked.first`（表里第一只没解锁的，金鹏之翼）
///    算材料，而用户选的是燕之翼 —— 四态不读配置（A31），所以只能判
///    「**任意一只**解锁得了」。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// 真表切片：12 只一级翅膀里的前几只 + 两个复用同 8 位 id 的 Prop 行。
  ///
  /// 顺序故意让「金鹏之翼」排在「燕之翼」前面（真表就是这个顺序），
  /// 这样"取第一只"必然取到金鹏，能不能判对就只取决于是否逐只试。
  final tables = <String, Object?>{
    'Wing': <String, Object?>{
      '150100001_1': <String, Object?>{
        'id': '150100001_1',
        'name': '金鹏之翼',
        'level': 1,
        'consume_type': 'item',
        'consume_subType': 50514959,
        'consume_count': 1,
      },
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
      '101030901': <String, Object?>{
        'id': 50514959,
        'name': '金鹏之翼',
        'isConsume': 0,
      },
    },
  };

  /// 存档镜像：[warehouseYan] 个燕之翼激活道具在仓库，背包永远空着。
  Map<String, Object?> mirror({int warehouseYan = 1}) => <String, Object?>{
    'bag': <String, Object?>{
      'item': <Object?>[],
      'warehouseItem': <Object?>[
        if (warehouseYan > 0)
          <String, Object?>{'id': '101030001', 'count': warehouseYan},
      ],
      'itemWarehouseMax': 300,
      'consumablesWarehouseMax': 300,
      // 一只翅膀都没有 → 12 只全"可解锁"，第一只是金鹏之翼。
      'wing': <Object?>[],
    },
    'p1': <String, Object?>{'equipments': <String, Object?>{}},
  };

  /// 与 UI 同一条构造链：槽位带 `bagWarehouse` 开关，库存走 `Stock.of`。
  DailyContext ctxOf(Map<String, Object?> info, {required bool bagWarehouse}) =>
      DailyContext(
        slot: SlotInfo(
          index: 4,
          slotSettings: SlotSettings(bagWarehouse: bagWarehouse),
        ),
        serverTime: DateTime(2026, 11, 8, 9, 40),
        catalog: FunctionOpenCatalog(),
        questMap: const <int, dynamic>{},
        passedLevels: const <int, int>{},
        monthCardData: null,
        liveness: 0,
        tables: (t) => tables[t],
        rawInfo: info,
        bagWarehouseEnabled: bagWarehouse,
      );

  final task = DailyTaskInfo(
    type: 'wing_unlock',
    title: '翅膀解锁',
    description: '',
    group: '操作',
    routes: const <String>['scene.wingHandler.upgrade'],
    params: const <TaskParam>[],
    executabilityRules: const <String>['wingUnlock'],
    spendScope: StockScope.bagAndWarehouse,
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

  test('仓库里有燕之翼的激活道具 → 可执行（金鹏之翼缺料不算数）', () {
    final o = WingUnlockRule().gate(
      ctxOf(mirror(), bagWarehouse: true),
      task,
    )!;
    expect(
      o.verdict,
      Verdict.pass,
      reason: '逐只试必须能命中燕之翼；只有一只不够就否决整条任务 = 老 bug',
    );
    expect(o.reason, isNot(contains('不足')));
    // 后缀点名「是哪只」：老文案「2 只可解锁」说的是"还没拥有的只数"，
    // 和这一步能干什么无关（用户 2026-11-08 指出）。
    expect(o.suffix, '燕之翼 可解锁');
  });

  test('两只材料都够 → 点第一只 + 只数，不排一串', () {
    final info = mirror();
    final bag = info['bag']! as Map<String, Object?>;
    bag['warehouseItem'] = <Object?>[
      <String, Object?>{'id': '101030001', 'count': 1},
      <String, Object?>{'id': '101030901', 'count': 1},
    ];
    final o = WingUnlockRule().gate(ctxOf(info, bagWarehouse: true), task)!;
    expect(o.verdict, Verdict.pass);
    expect(o.suffix, '金鹏之翼 等 2 只可解锁');
  });

  test('仓库里也没有 → 不可执行，理由指名是哪只不够', () {
    final o = WingUnlockRule().gate(
      ctxOf(mirror(warehouseYan: 0), bagWarehouse: true),
      task,
    )!;
    expect(o.verdict, Verdict.block);
    expect(o.reason, contains('激活材料不足'));
    expect(o.reason, contains('金鹏之翼'), reason: '要能对上账：缺的是这只的材料');
  });

  test('开关关着 → 仓库不参与计数（退回只看背包）', () {
    final o = WingUnlockRule().gate(
      ctxOf(mirror(), bagWarehouse: false),
      task,
    )!;
    expect(o.verdict, Verdict.block);
  });
}
