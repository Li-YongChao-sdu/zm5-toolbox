import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/domain/mechanics/stove_catalog.dart';
import 'package:zm5/domain/spend_plan.dart';
import 'package:zm5/domain/stock.dart';

/// 回归：丹药多材料字段用逗号分隔（官方 `Compose` 表），早期 `_split` 只按分号，
/// 把整串当成一个材料，导致材料不足的配方被误判为可做、服务端回 code=500。
void main() {
  final table = <String, Object?>{
    'pillComma': <String, Object?>{
      'id': 3001,
      'labelType': 3,
      'name': '一品热血丹',
      'targetId': '505001',
      'targetType': 'item',
      'composeLevel': 1,
      'dungeonId': kNoLimit,
      'mifangId': kNoLimit,
      'composeExp': 10,
      'consume_type': 'item',
      'consume_subType': '101025003,101025001,101002004',
      'consume_count': '1,1,4',
    },
    'pillSemicolon': <String, Object?>{
      'id': 3007,
      'labelType': 3,
      'name': '二品热血丹',
      'targetId': '505007',
      'targetType': 'item',
      'composeLevel': 2,
      'dungeonId': kNoLimit,
      'mifangId': kNoLimit,
      'composeExp': 20,
      'consume_type': 'item;item;item',
      'consume_subType': '101025007;101025005;101002005',
      'consume_count': '2;2;6',
    },
    'featherSingle': <String, Object?>{
      'id': 15,
      'labelType': 1,
      'name': '紫燕之羽',
      'targetId': '801',
      'targetType': 'feather',
      'composeLevel': 3,
      'dungeonId': kNoLimit,
      'mifangId': kNoLimit,
      'composeExp': 120,
      'consume_type': 'item',
      'consume_subType': '101006401',
      'consume_count': '6',
    },
  };

  Map<String, Object?> infoWith(Map<String, int> counts) => <String, Object?>{
        'compose': <String, Object?>{'level': 5},
        'bag': <String, Object?>{
          'item': <String, Object?>{
            for (final e in counts.entries)
              e.key: <String, Object?>{'count': e.value},
          },
        },
      };

  test('逗号 / 分号多材料都正确拆成多条，数量对齐', () {
    final stove = StoveCatalog.fromTable(table);

    final comma = stove.byId(3001)!;
    expect(comma.materials.length, 3);
    expect(comma.materials.map((m) => m.id),
        ['101025003', '101025001', '101002004']);
    expect(comma.materials.map((m) => m.count), [1, 1, 4]);

    final semi = stove.byId(3007)!;
    expect(semi.materials.length, 3);
    expect(semi.materials.map((m) => m.count), [2, 2, 6]);

    expect(stove.byId(15)!.materials.length, 1);
    expect(stove.byId(15)!.materials.single.count, 6);
  });

  test('材料够才判可做，缺一种就排除', () {
    final stove = StoveCatalog.fromTable(table);
    final recipe = stove.byId(3001)!;
    // 「够不够」只有一份答案：`planSpend`（`hasEnoughMaterials` 已删）。
    bool canMake(Map<String, Object?> info) => planSpend(
      Stock.of(info),
      SpendRequest(items: composeNeedsOf(recipe), scope: StockScope.bag),
    ).affordable;

    final enough = infoWith(<String, int>{
      '101025003': 1,
      '101025001': 2,
      '101002004': 4,
    });
    expect(canMake(enough), isTrue);

    final short = infoWith(<String, int>{
      '101025003': 1,
      '101025001': 1,
      '101002004': 3, // 需要 4，只有 3
    });
    expect(canMake(short), isFalse);
  });

  test('「无要求」哨兵：真值 -1 与旧写法 268435455 都放行', () {
    Map<String, Object?> row(int id, Object? dungeonId, Object? mifangId) =>
        <String, Object?>{
          'id': id,
          'labelType': 3,
          'name': '测试 $id',
          'targetId': '505999',
          'targetType': 'item',
          'composeLevel': 1,
          'dungeonId': dungeonId,
          'mifangId': mifangId,
          'composeExp': 1,
          'consume_type': 'item',
          'consume_subType': '101002000',
          'consume_count': '1',
        };
    final stove = StoveCatalog.fromTable(<String, Object?>{
      'trueSentinel': row(1, -1, -1),
      'oldSentinel': row(2, kNoLimit, kNoLimit),
      'needsSecret': row(3, -1, 9001),
    });

    expect(stove.byId(1)!.isOpen(stoveLevel: 1, cleared: (_) => false), isTrue);
    expect(stove.byId(2)!.isOpen(stoveLevel: 1, cleared: (_) => false), isTrue);
    expect(
      stove.byId(3)!.isOpen(stoveLevel: 1, cleared: (_) => true),
      isFalse,
      reason: '需要秘方的配方自动流程不碰',
    );
  });
}
