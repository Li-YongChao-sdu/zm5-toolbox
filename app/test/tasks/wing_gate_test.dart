import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/domain/spend_decl.dart';
import 'package:zm5/domain/stock.dart' show StockScope;
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/tasks/daily_task.dart';
import 'package:zm5/tasks/service/gate.dart';
import 'package:zm5/tasks/service/rules/grow.dart';
import 'package:zm5/tasks/task.dart' show TaskParam;

/// **翅膀进阶 / 羽毛镶嵌的四态：不许再说"能干"然后干不了**（2026-11-08）。
///
/// 用户报的两例（同一次运行）：
/// * 进阶芯片写「可进阶」，跑起来第一句 `取料失败：材料不足：羽枝 需 40，现有 30`；
/// * 镶嵌芯片写「可镶嵌」，跑完只有 `羽毛镶嵌 · 未镶嵌（0ms）`。
///
/// 成因是同一个：两条规则都**只数「有没有已拥有的翅膀」**，把「有这个玩法」
/// 当成了「现在能干」。这里把判定改成与 run 同源，并用真表切片钉住：
/// * 进阶的材料行 = `Wing` 表 `id_(当前等级+1)`（与 `_nextLevelNeeds` 同一份）；
/// * 镶嵌的「有没有得镶」= `nextFeatherInlayStep`（与 `_inlayFeathers` 同一个函数）。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// 真表切片：燕之翼 1/2 级（`_2` 要 40 个羽枝），孔数 3 / 4。
  final tables = <String, Object?>{
    'Wing': <String, Object?>{
      '150010001_1': <String, Object?>{
        'id': '150010001_1',
        'name': '燕之翼',
        'level': 1,
        'hole': 3,
        'consume_type': 'item',
        'consume_subType': 50515057,
        'consume_count': 1,
      },
      '150010001_2': <String, Object?>{
        'id': '150010001_2',
        'name': '二阶燕之翼',
        'level': 2,
        'hole': 4,
        'consume_type': 'item',
        'consume_subType': 50526002,
        'consume_count': 40,
      },
    },
    'Prop': <String, Object?>{
      '101030001': <String, Object?>{
        'id': 50515057,
        'name': '燕之翼',
        'isConsume': 0,
      },
      '101026002': <String, Object?>{
        'id': 50526002,
        'name': '羽枝',
        'isConsume': 0,
      },
    },
  };

  /// 存档：燕之翼 [level] 级**穿在身上**，背包里 [feathers] 根羽毛（atk 即战力）。
  Map<String, Object?> mirror({
    int level = 1,
    int branch = 30,
    Map<int, int> inlay = const <int, int>{},
    Map<String, int> feathers = const <String, int>{},
  }) => <String, Object?>{
    'bag': <String, Object?>{
      'item': <String, Object?>{
        if (branch > 0)
          '101026002': <String, Object?>{
            'id': '101026002',
            'count': branch,
            'isConsume': 0,
          },
      },
      'warehouseItem': <String, Object?>{},
      'wing': <String, Object?>{},
      // 真存档形态：Map（entityId → 条目）。
      'feather': <String, Object?>{
        for (final e in feathers.entries)
          e.key: <String, Object?>{
            'entityId': e.key,
            'id': '160000001',
            'atk': e.value,
          },
      },
      'itemBagMax': 48,
      'itemWarehouseMax': 300,
    },
    'p1': <String, Object?>{
      'equipments': <String, Object?>{
        'wing': <String, Object?>{
          'id': '150010001',
          'entityId': 'w1',
          'level': level,
          'inlay': <String, Object?>{
            for (final e in inlay.entries)
              '${e.key}': <String, Object?>{
                'entityId': 'in${e.key}',
                'id': '160000001',
                'atk': e.value,
              },
          },
        },
      },
    },
  };

  DailyContext ctxOf(Map<String, Object?> info) => DailyContext(
    slot: SlotInfo(
      index: 4,
      slotSettings: SlotSettings(bagWarehouse: true),
    ),
    serverTime: DateTime(2026, 11, 8, 12, 55),
    catalog: FunctionOpenCatalog(),
    questMap: const <int, dynamic>{},
    passedLevels: const <int, int>{},
    monthCardData: null,
    liveness: 0,
    tables: (t) => tables[t],
    rawInfo: info,
    bagWarehouseEnabled: true,
    // 生产链路是 `PropsCatalog` 给名字；这里用同一张 Prop 表顶上，
    // 否则缺口那句只剩裸 id（`羽枝` 变 `道具 101026002`）。
    itemName: (id) {
      final prop = tables['Prop'];
      final row = prop is Map ? prop[id] : null;
      return row is Map ? '${row['name']}' : null;
    },
  );

  DailyTaskInfo task(String type, List<String> rules) => DailyTaskInfo(
    type: type,
    title: '翅膀',
    description: '',
    group: '操作',
    routes: const <String>['scene.wingHandler.upgrade'],
    params: const <TaskParam>[],
    executabilityRules: rules,
    spendScope: StockScope.bagAndWarehouse,
  );

  final advanceTask = task('wing_advance', const <String>['wingAdvance']);
  final inlayTask = task('wing_feather_inlay', const <String>['wingFeatherInlay']);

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

  group('翅膀进阶', () {
    test('材料不够 → 不可执行，理由说清差多少（不再写「可进阶」）', () {
      final o = WingAdvanceRule().gate(ctxOf(mirror(branch: 30)), advanceTask)!;
      expect(o.verdict, Verdict.block);
      expect(o.reason, contains('进阶材料不足'));
      expect(o.reason, contains('羽枝'));
      expect(o.reason, contains('需 40'));
      expect(o.reason, contains('现有 30'));
      expect(o.reason, contains('燕之翼'), reason: '要能对上账：缺的是哪只的材料');
    });

    test('材料够 → 可执行，后缀点名是哪只', () {
      final o = WingAdvanceRule().gate(ctxOf(mirror(branch: 40)), advanceTask)!;
      expect(o.verdict, Verdict.pass);
      expect(o.suffix, '燕之翼 可进阶');
    });

    test('到满阶 → 已完成（不是「材料不足」，也不是「读不出来」）', () {
      // 表里最高 2 级；翅膀已经 2 级 → 没有下一行材料可算。
      final o = WingAdvanceRule().gate(
        ctxOf(mirror(level: 2, branch: 0)),
        advanceTask,
      )!;
      expect(o.verdict, Verdict.done);
      expect(o.suffix, '已满阶');
    });
  });

  group('羽毛镶嵌', () {
    test('背包有羽毛 + 有空孔 → 可镶嵌，后缀点名是哪只', () {
      final info = mirror(
        inlay: const <int, int>{0: 10},
        feathers: const <String, int>{'f1': 20},
      );
      final o = WingInlayRule().gate(ctxOf(info), inlayTask)!;
      expect(o.verdict, Verdict.pass);
      expect(o.suffix, '燕之翼 可镶嵌');
    });

    test('孔都比背包那根强 → 已完成「已是最优羽毛」（不再假报可镶嵌）', () {
      final info = mirror(
        inlay: const <int, int>{0: 99, 1: 99, 2: 99},
        feathers: const <String, int>{'f1': 5},
      );
      final o = WingInlayRule().gate(ctxOf(info), inlayTask)!;
      expect(o.verdict, Verdict.done);
      expect(o.suffix, '已是最优羽毛');
    });

    test('一根羽毛都没有（背包 / 其他翅膀）→ 不可执行并说明', () {
      final o = WingInlayRule().gate(ctxOf(mirror()), inlayTask)!;
      expect(o.verdict, Verdict.block);
      expect(o.reason, contains('没有可镶嵌的羽毛'));
    });

    test('孔里那根更弱 → 可镶嵌（要换更强的）', () {
      final info = mirror(
        inlay: const <int, int>{0: 99, 1: 1, 2: 99},
        feathers: const <String, int>{'f1': 50},
      );
      final o = WingInlayRule().gate(ctxOf(info), inlayTask)!;
      expect(o.verdict, Verdict.pass);
    });
  });
}
