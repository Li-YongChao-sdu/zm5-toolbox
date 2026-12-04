import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/core/logger.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/domain/bag.dart';
import 'package:zm5/domain/stock.dart';
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/tasks/grow/equip_grow.dart';
import 'package:zm5/tasks/service/daily_registry.dart';
import 'package:zm5/tasks/service/executability_engine.dart';
import 'package:zm5/tasks/task.dart';

/// **口径一致性契约测试**（2026-11-07）。
///
/// 只守一条不变式：**判定说行，执行就得行**。
///
/// 这是"两套口径"最灵敏的检测器 —— 以前装备洗练（现并入 `equip_grow`）的判定看「背包 + 仓库」，
/// 执行却用 `equResetShortageOf` 只看背包，于是「芯片绿色、跑起来说材料不足」
/// （用户 2026-11-07 报的）。只要有人再自己算一遍，下面这个
/// 「背包 0 / 仓库够」的场景立刻变红。
///
/// 新增消耗型任务时，照 `equip_grow` 这组补一份即可。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final engine = ExecutabilityEngine(FunctionOpenCatalog());

  const equipId = '110000001';
  const materialId = '101002001';

  final equipmentTable = <String, Object?>{
    equipId: <String, Object?>{'type': 'equipment', 'name': '甲'},
  };
  final equResetTable = <String, Object?>{
    equipId: <String, Object?>{
      'consume_subType': materialId,
      'consume_count': '2',
    },
  };

  Object? tables(String t) => switch (t) {
    'Equipment' => equipmentTable,
    'EquReset' => equResetTable,
    _ => null,
  };

  DailyContext dailyOf(Object? rawInfo, {bool warehouseOn = true}) =>
      DailyContext(
        slot: SlotInfo(
          index: 0,
          slotSettings: SlotSettings(bagWarehouse: warehouseOn),
        ),
        serverTime: DateTime(2026, 11, 7, 12),
        catalog: FunctionOpenCatalog(),
        questMap: const {},
        passedLevels: const {},
        monthCardData: null,
        liveness: 0,
        vipLevel: 0,
        spirit: 0,
        spiritKnown: true,
        inUnion: false,
        everyDay: const {},
        everyWeek: const {},
        shopBuy: null,
        tables: tables,
        panel: null,
        rawInfo: rawInfo,
        bagCount: (id) => bagItemCount(rawInfo, id),
        bagWarehouseEnabled: warehouseOn,
        stepParams: const <String, Object?>{'times': 1},
      );

  /// `bag` = 背包里的数量，`warehouse` = 仓库里的数量（同一件洗练材料）。
  Map<String, Object?> infoWith({int bag = 0, int warehouse = 0}) =>
      <String, Object?>{
        'p1': <String, Object?>{
          'equipments': <String, Object?>{
            'hat': <String, Object?>{'id': equipId, 'entityId': 'e1'},
          },
        },
        'bag': <String, Object?>{
          'item': <String, Object?>{
            'm': <String, Object?>{'id': materialId, 'count': bag},
          },
          kBucketWarehouse: <String, Object?>{
            'w': <String, Object?>{'id': materialId, 'count': warehouse},
          },
        },
      };

  group('装备养成 · 洗练：判定与执行同一口径', () {
    test('背包够 → 判定绿，执行不报不足', () async {
      final info = infoWith(bag: 4);
      final r = engine.evaluate(
        dailyTaskRegistry['equip_wash']!(),
        dailyOf(info),
      );
      expect(r.executable, isTrue, reason: r.reasons.join(';'));

      final out = await _runWash(info, warehouseOn: true);
      expect(out.message, isNot(contains('材料不足')));
      expect(out.moved, isEmpty, reason: '背包本来就有，不该搬仓库');
    });

    test('背包 0 / 仓库够 → 判定绿，执行先搬后洗（本次 bug 的回归）', () async {
      final info = infoWith(warehouse: 4);
      final r = engine.evaluate(
        dailyTaskRegistry['equip_wash']!(),
        dailyOf(info),
      );
      expect(
        r.executable,
        isTrue,
        reason: '仓库里的料算可执行（用户 2026-11-06 拍板）：${r.reasons.join(';')}',
      );

      final out = await _runWash(info, warehouseOn: true);
      expect(out.moved, isNotEmpty, reason: '应该从仓库把料取进背包');
      expect(
        out.message,
        isNot(contains('材料不足')),
        reason: '判定说能做，执行就不许说不足 —— 这正是 2026-11-07 报的 bug',
      );
    });

    test('都没有 → 判定红，执行也报不足（两边一起说）', () async {
      final info = infoWith();
      final r = engine.evaluate(
        dailyTaskRegistry['equip_wash']!(),
        dailyOf(info),
      );
      expect(r.executable, isFalse);
      expect(r.reasons.single, '洗练材料不足');

      final out = await _runWash(info, warehouseOn: true);
      expect(out.message, contains('材料不足'));
      expect(out.moved, isEmpty);
    });

    test('开关关着 → 仓库的料不算数，两边都只看背包', () async {
      final info = infoWith(warehouse: 4);
      final r = engine.evaluate(
        dailyTaskRegistry['equip_wash']!(),
        dailyOf(info, warehouseOn: false),
      );
      expect(
        r.executable,
        isFalse,
        reason: '开关关着时 Stock 自己退化成只看背包，判定不许比执行宽',
      );

      final out = await _runWash(info, warehouseOn: false);
      expect(out.message, contains('材料不足'));
      expect(out.moved, isEmpty, reason: '开关关着不许发仓库路由');
    });
  });
}

/// 跑一次装备养成的「洗练」步，收集"发过哪些仓库搬运包"和结果文案。
Future<({String message, List<String> moved})> _runWash(
  Map<String, Object?> info, {
  required bool warehouseOn,
}) async {
  final moved = <String>[];
  final ctx = TaskContext(
    onRequest: (route, body) async {
      if (route == kRouteWarehouseToBag) {
        final m = body is Map ? body : const <String, Object?>{};
        moved.add('${m['itemId']}×${m['count']}');
      }
      // `requestOk` 认的是 `code == 200`（官方成功码），不是 0。
      return <String, Object?>{'code': 200};
    },
    log: Logger()..minLevel = LogLevel.error,
    // 只做「洗练」这一步：穿戴 / 强化 / 进阶都关掉，专测判定与执行的口径。
    params: const <String, Object?>{
      'cfg': <String, Object?>{
        'steps': <String, Object?>{
          'wear': false,
          'strengthen': false,
          'advance': false,
          'wash': true,
        },
      },
    },
    tables: (t) => switch (t) {
      'Equipment' => <String, Object?>{
        '110000001': <String, Object?>{'type': 'equipment', 'name': '甲'},
      },
      'EquReset' => <String, Object?>{
        '110000001': <String, Object?>{
          'consume_subType': '101002001',
          'consume_count': '2',
        },
      },
      _ => null,
    },
    saveInfo: () => info,
    bagCount: (id) => bagItemCount(info, id),
    bagWarehouseEnabled: warehouseOn,
    spendScope: StockScope.bagAndWarehouse,
  );
  final r = await runEquipGrow(ctx);
  return (message: r.message, moved: moved);
}
