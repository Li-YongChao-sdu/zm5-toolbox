import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/core/logger.dart';
import 'package:zm5/domain/stock.dart' show StockScope;
import 'package:zm5/tasks/grow/equip_grow.dart';
import 'package:zm5/tasks/task.dart';

/// **强化 / 进阶跑完各清各的低阶材料**（用户 2026-11-18 拍板）。
///
/// 口径：清理是任务收尾时扫**整个背包**的独立一步，与本次用了什么、
/// 掉了什么无关：
/// * 强化完 → 卖掉阶段低于「在穿装备下一级需求」的强化石；
/// * 进阶完 → 卖掉阶段低于「在穿装备下一阶需求」的进阶材料。
///
/// 判定复用「清理无用强化石 / 进阶材料」两个任务（`tasks/equip_ops.dart`），
/// 这里只钉「任务跑完真的发了卖包」这一件事。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final powerAttribute = <String, Object?>{
    '1': <String, Object?>{'atk': 1, 'hpMax': 1},
  };

  Map<String, Object?> propTable() => <String, Object?>{
    '101005001': <String, Object?>{
      'name': '万能强化石',
      'propType': 1005,
      'isSell': 1,
    },
    '101005002': <String, Object?>{'name': '赤血石', 'propType': 1005, 'isSell': 1},
    '101005003': <String, Object?>{'name': '橙玉石', 'propType': 1005, 'isSell': 1},
    '101005004': <String, Object?>{'name': '紫水晶', 'propType': 1005, 'isSell': 1},
    '101006010': <String, Object?>{'name': '一阶草', 'isSell': 1},
    '101006011': <String, Object?>{'name': '二阶草', 'isSell': 1},
    '101006012': <String, Object?>{'name': '三阶草', 'isSell': 1},
  };

  final exchangeTable = <String, Object?>{
    '101006010': <String, Object?>{'type': 5, 'level': 10},
    '101006011': <String, Object?>{'type': 5, 'level': 11},
    '101006012': <String, Object?>{'type': 5, 'level': 12},
  };

  /// 在穿剑：可强化（series 1），进阶表里没有它。
  final swordTables = <String, Object?>{
    'Equipment': <String, Object?>{
      'swordA': <String, Object?>{
        'name': '青锋剑',
        'type': 'equipment',
        'part': '1',
        'series': 1,
        'refineMax': 5,
        'roleConditions': 0,
      },
    },
    'EquRefine': <String, Object?>{
      '1001': <String, Object?>{
        'series': 1,
        'refineLev': 1,
        'consume_type': 'coin;item',
        'consume_subType': 'spirit;101005002+101005001',
        'consume_count': '50;3',
      },
      '1002': <String, Object?>{
        'series': 1,
        'refineLev': 2,
        'consume_type': 'coin;item',
        'consume_subType': 'spirit;101005003+101005001',
        'consume_count': '80;4',
      },
    },
    'Prop': propTable(),
    'PropExchange': exchangeTable,
    'PowerAttribute': powerAttribute,
  };

  /// 在穿玄铁铠：满强化（refineMax 0），下一阶进阶要二阶草。
  final armorTables = <String, Object?>{
    'Equipment': <String, Object?>{
      '1100001': <String, Object?>{
        'name': '玄铁铠',
        'type': 'equipment',
        'part': '3',
        'series': 3,
        'refineMax': 0,
        'isAdvance': 1,
        'roleConditions': 0,
      },
      '1100002': <String, Object?>{
        'name': '流金铠',
        'type': 'equipment',
        'part': '3',
        'series': 3,
        'refineMax': 0,
        'roleConditions': 0,
      },
    },
    'EquAdvance': <String, Object?>{
      '1100001': <String, Object?>{
        'id': '1100001',
        'targetId': 1100002,
        'consume_type': 'item',
        'consume_subType': '101006011',
        'consume_count': '2',
      },
    },
    'Prop': propTable(),
    'PropExchange': exchangeTable,
    'PowerAttribute': powerAttribute,
  };

  Map<String, Object?> mirror(
    String equipId, {
    required int level,
    required Map<String, Object?> items,
  }) =>
      <String, Object?>{
        'spirit': 0,
        'p1': <String, Object?>{
          'equipments': <String, Object?>{
            '1': <String, Object?>{
              'entityId': 'w1',
              'id': equipId,
              'level': level,
              'atk': 10,
            },
          },
        },
        'bag': <String, Object?>{'item': items, 'equip': <String, Object?>{}},
      };

  /// 真跑一条任务，记录发出的路由与卖包内容。
  Future<({List<String> routes, List<Map<String, Object?>> sells, TaskResult result})>
  run(
    Task task,
    Map<String, Object?> info,
    Map<String, Object?> tables,
  ) async {
    final routes = <String>[];
    final sells = <Map<String, Object?>>[];
    final ctx = TaskContext(
      onRequest: (route, body) async {
        routes.add(route);
        if (route == 'scene.itemHandler.sellObject' && body is Map) {
          sells.add(body.cast<String, Object?>());
        }
        return <String, Object?>{'code': 200};
      },
      log: Logger()..minLevel = LogLevel.error,
      tables: (t) => tables[t],
      saveInfo: () => info,
      bagWarehouseEnabled: false,
      spendScope: StockScope.bagAndWarehouse,
    );
    final r = await task.run(ctx);
    return (routes: routes, sells: sells, result: r);
  }

  test('强化跑完后自动卖掉低于需求阶段的强化石（不管本次掉了什么）', () async {
    // 在穿 1 级剑 → 下一级要二阶橙玉石；背包里只有一阶赤血石 ×5。
    final info = mirror(
      'swordA',
      level: 1,
      items: <String, Object?>{
        'a': <String, Object?>{'id': '101005002', 'count': 5},
      },
    );
    final r = await run(const EquipStrengthenTask(), info, swordTables);
    expect(r.sells.length, 1, reason: '强化完成后应发一条卖包');
    expect(r.sells.single['id'], '101005002');
    expect(r.sells.single['count'], 5);
    expect(r.result.message, contains('清石 5个'));
  });

  test('进阶跑完后自动卖掉低于需求阶段的进阶材料', () async {
    // 在穿玄铁铠 → 下一阶要二阶草；背包里只有一阶草 ×4。
    final info = mirror(
      '1100001',
      level: 0,
      items: <String, Object?>{
        'a': <String, Object?>{'id': '101006010', 'count': 4},
      },
    );
    final r = await run(const EquipAdvanceTask(), info, armorTables);
    expect(r.sells.length, 1, reason: '进阶收尾应发一条卖包');
    expect(r.sells.single['id'], '101006010');
    expect(r.sells.single['count'], 4);
    expect(r.result.message, contains('清材料 4个'));
  });
}
