import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/core/logger.dart';
import 'package:zm5/core/util.dart';
import 'package:zm5/tasks/stove_level_three.dart';
import 'package:zm5/tasks/task.dart';

/// 冲到三级炉：**批量炼制**（`scene.itemHandler.composeAll {composeId, count}`）。
///
/// 官方一键合成的 `count` = 当前材料能做的最大次数（瓶颈材料的最小商，
/// `AllUseView.as:65-71`）；这里钉住每段只发**一次**批量包，不再逐次 `compose`。
void main() {
  Object? tables(String name) => switch (name) {
    'Compose' => <String, Object?>{
      '2': <String, Object?>{
        'id': 2,
        'labelType': 1,
        'name': '二品回元露',
        'composeLevel': 1,
        'composeExp': 10,
        'dungeonId': 268435455,
        'mifangId': 268435455,
        'consume_type': 'item',
        'consume_subType': '101',
        'consume_count': '2',
      },
      '3': <String, Object?>{
        'id': 3,
        'labelType': 1,
        'name': '三品回元露',
        'composeLevel': 2,
        'composeExp': 10,
        'dungeonId': 268435455,
        'mifangId': 268435455,
        'consume_type': 'item',
        'consume_subType': '102',
        'consume_count': '1',
      },
    },
    'ComposeLevel' => <String, Object?>{
      '2': <String, Object?>{'exp': 20},
      '3': <String, Object?>{'exp': 40},
    },
    'Prop' => <String, Object?>{
      '101': <String, Object?>{'id': '101', 'name': '材料甲'},
      '102': <String, Object?>{'id': '102', 'name': '材料乙'},
    },
    _ => null,
  };

  test('两段预算各发一次 composeAll，count = 需要的次数', () async {
    final info = <String, Object?>{
      'compose': <String, Object?>{'level': 1, 'exp': 0},
      'bag': <String, Object?>{
        'item': <String, Object?>{
          '101': <String, Object?>{'id': 101, 'count': 20},
          '102': <String, Object?>{'id': 102, 'count': 20},
        },
      },
    };

    var level = 1;
    var exp = 0;

    void addExp(int n) {
      exp += n;
      if (level == 1 && exp >= 20) level = 2;
      if (level == 2 && exp >= 40) level = 3;
      info['compose'] = <String, Object?>{'level': level, 'exp': exp};
    }

    void consume(String id, int n) {
      final bag = (info['bag'] as Map)['item'] as Map;
      final row = bag[id] as Map;
      row['count'] = asInt(row['count']) - n;
    }

    final calls = <Map<String, Object?>>[];
    final ctx = TaskContext(
      onRequest: (route, body) async {
        final b = body is Map ? body.cast<String, Object?>() : const <String, Object?>{};
        calls.add(<String, Object?>{'route': route, ...b});
        if (route != 'scene.itemHandler.composeAll') {
          return <String, Object?>{'code': 200};
        }
        final id = asInt(b['composeId']);
        final count = asInt(b['count']);
        if (id == 2) {
          consume('101', count * 2);
          addExp(10 * count);
        } else if (id == 3) {
          consume('102', count);
          addExp(10 * count);
        }
        return <String, Object?>{'code': 200};
      },
      log: Logger()..minLevel = LogLevel.error,
      tables: tables,
      saveInfo: () => info,
    );

    final result = await const StoveLevelThreeTask(exchangeOverride: false)
        .run(ctx);

    expect(result.ok, isTrue, reason: result.message);
    expect(
      calls.map((c) => c['route']).toList(),
      <String>[
        'scene.itemHandler.composeAll',
        'scene.itemHandler.composeAll',
      ],
      reason: '每段一次批量包，不再逐次发 compose',
    );
    expect(calls.map((c) => c['count']).toList(), <int>[2, 2]);
    expect(calls.map((c) => c['composeId']).toList(), <int>[2, 3]);
    expect(level, 3);
    expect(result.message, contains('合成 4 次'));
  });

  test('材料只够一部分：count 收缩到实际可做次数，且不超段需求', () async {
    final info = <String, Object?>{
      'compose': <String, Object?>{'level': 1, 'exp': 0},
      'bag': <String, Object?>{
        'item': <String, Object?>{
          // 二品要 2 个/次：5 个只够 2 次。
          '101': <String, Object?>{'id': 101, 'count': 5},
          '102': <String, Object?>{'id': 102, 'count': 20},
        },
      },
    };
    final calls = <Map<String, Object?>>[];
    final ctx = TaskContext(
      onRequest: (route, body) async {
        final b = body is Map ? body.cast<String, Object?>() : const <String, Object?>{};
        calls.add(<String, Object?>{'route': route, ...b});
        return <String, Object?>{'code': 200};
      },
      log: Logger()..minLevel = LogLevel.error,
      tables: tables,
      saveInfo: () => info,
    );

    final result = await const StoveLevelThreeTask(exchangeOverride: false)
        .run(ctx);

    expect(result.ok, isTrue, reason: result.message);
    expect(calls, hasLength(1), reason: '第一段没炼够 → 不再发第二段');
    expect(calls.single['count'], 2);
  });
}
