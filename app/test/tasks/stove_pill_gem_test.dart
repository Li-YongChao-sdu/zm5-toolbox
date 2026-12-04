import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/core/logger.dart';
import 'package:zm5/core/util.dart';
import 'package:zm5/domain/bag.dart' show kBucketWarehouse;
import 'package:zm5/tasks/grow/stove_compose.dart';
import 'package:zm5/tasks/task.dart';

/// 炼丹炉「丹药合成 / 宝石合成」两个新模式（2026-11-10）。
void main() {
  const kNoLimit = 268435455;

  Map<String, Object?> pillRecipe(int id, String name, String targetId) =>
      <String, Object?>{
        'id': id,
        'labelType': 3,
        'name': name,
        'targetId': targetId,
        'targetType': 'item',
        'composeLevel': 1,
        'dungeonId': kNoLimit,
        'mifangId': kNoLimit,
        'composeEXP': 10,
        'consume_type': 'item',
        'consume_subType': '101',
        'consume_count': '1',
      };

  Map<String, Object?> medical(int id, int grade, int numMax) =>
      <String, Object?>{
        'id': '$id',
        'name': '丹药$id',
        'grade': grade,
        'numMax': numMax,
        'heartId': 10000 + id,
        'heartLev': 1,
        'attributeT1': 'hpMax',
        'attributeV1': 10,
      };

  Map<String, Object?> stoveTables({
    bool potion = false,
    bool exchange = false,
    bool herbBox = false,
    int numMax = 1,
  }) => <String, Object?>{
    'Compose': <String, Object?>{
      '3001': pillRecipe(3001, '一品丹', '501'),
      if (potion)
        '4001': <String, Object?>{
          'id': 4001,
          'labelType': 1,
          'name': '一品回元露',
          'targetId': '801',
          'targetType': 'item',
          'composeLevel': 1,
          'dungeonId': kNoLimit,
          'mifangId': kNoLimit,
          'composeEXP': 10,
          'consume_type': 'item',
          'consume_subType': '101',
          'consume_count': '2',
        },
      // 宝石：3 颗 1 级生命石 → 1 颗 2 级生命石。
      '5001': <String, Object?>{
        'id': 5001,
        'labelType': 4,
        'name': '2级生命石',
        'targetId': '101201002',
        'targetType': 'item',
        'composeLevel': 1,
        'dungeonId': kNoLimit,
        'mifangId': kNoLimit,
        'consume_type': 'item',
        'consume_subType': '101201001',
        'consume_count': '3',
      },
    },
    'Medical': <String, Object?>{
      '101000501': medical(501, 1, numMax),
    },
    'Prop': <String, Object?>{
      '801': <String, Object?>{'id': '801', 'name': '一品回元露'},
      if (herbBox)
        '50549014': <String, Object?>{
          'id': 50549014,
          'name': '一殿药材箱',
          'isUse': 1,
          'isBatch': 1,
          // 开出的是 1 品丹药的材料（101 与 3001 配方重叠 → 配到 1 品）。
          'attributeV1': '101;102',
        },
      '101201001': <String, Object?>{
        'id': '101201001',
        'name': '1级生命石',
        'nameType': '宝石',
        'propType': 1201,
        'quality': 1,
        'attributeV1': 'hpMax',
        'attributeV2': '10',
      },
      '101201002': <String, Object?>{
        'id': '101201002',
        'name': '2级生命石',
        'nameType': '宝石',
        'propType': 1201,
        'quality': 2,
        'attributeV1': 'hpMax',
        'attributeV2': '20',
      },
    },
    'PropExchange': exchange
        ? <String, Object?>{
            '101': <String, Object?>{'type': 1, 'level': 1},
            '102': <String, Object?>{'type': 1, 'level': 2},
          }
        : null,
  };

  Map<String, Object?> bagItem(Map<String, int> counts) => <String, Object?>{
    // 炉 5 级：所有测试配方都开放（否则会先卡「未解锁」）。
    'compose': <String, Object?>{'level': 5},
    'bag': <String, Object?>{
      'item': <String, Object?>{
        for (final e in counts.entries)
          e.key: <String, Object?>{'id': e.key, 'count': e.value},
      },
    },
  };

  int countOf(Map<String, Object?> info, String id) {
    final bag = info['bag'] as Map;
    final item = bag['item'] as Map;
    final row = item[id];
    return row is Map ? asInt(row['count'], orElse: 0) : 0;
  }

  void add(Map<String, Object?> info, String id, int n) {
    final bag = info['bag'] as Map;
    final item = bag['item'] as Map;
    final row = item[id];
    final cur = row is Map ? asInt(row['count'], orElse: 0) : 0;
    item[id] = <String, Object?>{'id': id, 'count': cur + n};
  }

  void consume(Map<String, Object?> info, String id, int n) {
    final bag = info['bag'] as Map;
    final item = bag['item'] as Map;
    final row = item[id];
    final cur = row is Map ? asInt(row['count'], orElse: 0) : 0;
    item[id] = <String, Object?>{'id': id, 'count': cur - n};
  }

  test('丹药合成：没吃满 → 合对应丹药，数量 = numMax - 已吃 - 背包已有', () async {
    final info = bagItem(<String, int>{'101': 10});
    info['p1'] = <String, Object?>{
      'medical': <String, Object?>{'101000501': 0},
    };
    final calls = <Map<String, Object?>>[];
    final ctx = TaskContext(
      onRequest: (route, body) async {
        final b = body is Map
            ? body.cast<String, Object?>()
            : const <String, Object?>{};
        calls.add(<String, Object?>{'route': route, ...b});
        if (route == 'scene.itemHandler.compose') {
          consume(info, '101', 1);
          add(info, '101000501', 1);
        }
        return <String, Object?>{'code': 200};
      },
      log: Logger()..minLevel = LogLevel.error,
      tables: (t) => stoveTables(numMax: 2)[t],
      saveInfo: () => info,
      params: <String, Object?>{
        'cfg': <String, Object?>{'scope': kStoveModePill},
      },
    );

    final r = await runStoveCompose(ctx);
    expect(r.ok, isTrue, reason: r.message);
    expect(calls.map((c) => c['route']).toList(),
        <String>['scene.itemHandler.compose', 'scene.itemHandler.compose']);
    expect(calls.map((c) => c['composeId']).toList(), <int>[3001, 3001]);
    expect(r.message, contains('合成 2次'));
  });

  test('丹药合成：默认先开对应品阶药材箱（一次 batchUseItem 开完）再合', () async {
    final info = bagItem(<String, int>{'101': 2, '50549014': 3});
    info['p1'] = <String, Object?>{
      'medical': <String, Object?>{'101000501': 0},
    };
    final calls = <Map<String, Object?>>[];
    final ctx = TaskContext(
      onRequest: (route, body) async {
        final b = body is Map
            ? body.cast<String, Object?>()
            : const <String, Object?>{};
        calls.add(<String, Object?>{'route': route, ...b});
        if (route == 'scene.itemHandler.batchUseItem') {
          consume(info, '50549014', asInt(b['count']));
          add(info, '101', 3);
        }
        if (route == 'scene.itemHandler.compose') {
          consume(info, '101', 1);
          add(info, '101000501', 1);
        }
        return <String, Object?>{'code': 200};
      },
      log: Logger()..minLevel = LogLevel.error,
      tables: (t) => stoveTables(herbBox: true, numMax: 2)[t],
      saveInfo: () => info,
      params: <String, Object?>{
        'cfg': <String, Object?>{'scope': kStoveModePill},
      },
    );

    final r = await runStoveCompose(ctx);
    expect(r.ok, isTrue, reason: r.message);
    expect(calls.first['route'], 'scene.itemHandler.batchUseItem');
    expect(calls.first['id'], '50549014');
    expect(calls.first['count'], 3, reason: '全部 3 个一次开完');
    expect(
      calls.where((c) => c['route'] == 'scene.itemHandler.compose').length,
      2,
    );
    expect(countOf(info, '50549014'), 0);
    expect(r.message, contains('开药材箱'));
  });

  test('丹药合成：关掉开药材箱 → 一个箱子都不开', () async {
    final info = bagItem(<String, int>{'101': 2, '50549014': 3});
    info['p1'] = <String, Object?>{
      'medical': <String, Object?>{'101000501': 0},
    };
    final calls = <Map<String, Object?>>[];
    final ctx = TaskContext(
      onRequest: (route, body) async {
        final b = body is Map
            ? body.cast<String, Object?>()
            : const <String, Object?>{};
        calls.add(<String, Object?>{'route': route, ...b});
        if (route == 'scene.itemHandler.compose') {
          consume(info, '101', 1);
          add(info, '101000501', 1);
        }
        return <String, Object?>{'code': 200};
      },
      log: Logger()..minLevel = LogLevel.error,
      tables: (t) => stoveTables(herbBox: true, numMax: 2)[t],
      saveInfo: () => info,
      params: <String, Object?>{
        'cfg': <String, Object?>{
          'scope': kStoveModePill,
          'options': <String, Object?>{'openHerbBox': false},
        },
      },
    );

    final r = await runStoveCompose(ctx);
    expect(r.ok, isTrue, reason: r.message);
    expect(calls.any((c) => c['route'] == 'scene.itemHandler.batchUseItem'),
        isFalse);
    expect(countOf(info, '50549014'), 3);
    expect(r.message, contains('合成 2次'));
  });

  test('丹药合成：背包 + 仓库合计算齐，仓库已有就不再重复合', () async {
    final info = bagItem(<String, int>{'101': 10});
    // 仓库里已有 1 颗（历史 bug：背包合出来的被仓库算法挪走，旧逻辑看不见又合一遍）。
    (info['bag'] as Map)[kBucketWarehouse] = <String, Object?>{
      '101000501': <String, Object?>{'id': '101000501', 'count': 1},
    };
    info['p1'] = <String, Object?>{
      'medical': <String, Object?>{'101000501': 0},
    };
    var calls = 0;
    final ctx = TaskContext(
      onRequest: (route, body) async {
        if (route == 'scene.itemHandler.compose') {
          calls++;
          consume(info, '101', 1);
        }
        return <String, Object?>{'code': 200};
      },
      log: Logger()..minLevel = LogLevel.error,
      tables: (t) => stoveTables(numMax: 2)[t],
      saveInfo: () => info,
      params: <String, Object?>{
        'cfg': <String, Object?>{'scope': kStoveModePill},
      },
    );

    final r = await runStoveCompose(ctx);
    expect(r.ok, isTrue, reason: r.message);
    expect(calls, 1, reason: '上限 2、仓库已有 1 → 只补 1 颗；旧逻辑会再合 2 颗');
    expect(r.message, contains('合成 1次'));
  });

  test('丹药合成：6 种心法全吃满 → 改合该品回元露', () async {
    final info = bagItem(<String, int>{'101': 6});
    info['p1'] = <String, Object?>{
      'medical': <String, Object?>{'101000501': 2},
    };
    final calls = <Map<String, Object?>>[];
    final ctx = TaskContext(
      onRequest: (route, body) async {
        final b = body is Map
            ? body.cast<String, Object?>()
            : const <String, Object?>{};
        calls.add(<String, Object?>{'route': route, ...b});
        if (route == 'scene.itemHandler.compose') consume(info, '101', 2);
        return <String, Object?>{'code': 200};
      },
      log: Logger()..minLevel = LogLevel.error,
      tables: (t) => stoveTables(potion: true, numMax: 2)[t],
      saveInfo: () => info,
      params: <String, Object?>{
        'cfg': <String, Object?>{'scope': kStoveModePill},
      },
    );

    final r = await runStoveCompose(ctx);
    expect(r.ok, isTrue, reason: r.message);
    expect(calls.map((c) => c['composeId']).toList(), <int>[4001, 4001, 4001]);
    expect(r.message, contains('合成 3次'));
  });

  test('丹药合成：材料不够时高换低（只换缺口，1:1）', () async {
    final info = bagItem(<String, int>{'102': 2});
    info['p1'] = <String, Object?>{
      'medical': <String, Object?>{'101000501': 0},
    };
    final calls = <Map<String, Object?>>[];
    final ctx = TaskContext(
      onRequest: (route, body) async {
        final b = body is Map
            ? body.cast<String, Object?>()
            : const <String, Object?>{};
        calls.add(<String, Object?>{'route': route, ...b});
        if (route == 'scene.itemHandler.propExchange') {
          consume(info, '${b['sId']}', asInt(b['num']));
          add(info, '${b['tId']}', asInt(b['num']));
        }
        if (route == 'scene.itemHandler.compose') consume(info, '101', 1);
        return <String, Object?>{'code': 200};
      },
      log: Logger()..minLevel = LogLevel.error,
      tables: (t) => stoveTables(exchange: true)[t],
      saveInfo: () => info,
      params: <String, Object?>{
        'cfg': <String, Object?>{'scope': kStoveModePill},
      },
    );

    final r = await runStoveCompose(ctx);
    expect(r.ok, isTrue, reason: r.message);
    expect(
      calls.map((c) => c['route']).toList(),
      <String>['scene.itemHandler.propExchange', 'scene.itemHandler.compose'],
    );
    expect(countOf(info, '102'), 1);
  });

  test('丹药合成：关掉高换低 → 材料不足就停', () async {
    final info = bagItem(<String, int>{'102': 2});
    info['p1'] = <String, Object?>{
      'medical': <String, Object?>{'101000501': 0},
    };
    var calls = 0;
    final ctx = TaskContext(
      onRequest: (route, body) async {
        calls++;
        return <String, Object?>{'code': 200};
      },
      log: Logger()..minLevel = LogLevel.error,
      tables: (t) => stoveTables(exchange: true)[t],
      saveInfo: () => info,
      params: <String, Object?>{
        'cfg': <String, Object?>{
          'scope': kStoveModePill,
          'options': <String, Object?>{'exchangeDown': false},
        },
      },
    );

    final r = await runStoveCompose(ctx);
    expect(calls, 0);
    expect(r.ok, isTrue, reason: r.message);
    expect(r.message, contains('材料不足'));
  });

  test('宝石合成：保留 1 颗时才合（合完战力不降）', () async {
    final info = bagItem(<String, int>{'101201001': 3});
    final calls = <Map<String, Object?>>[];
    final ctx = TaskContext(
      onRequest: (route, body) async {
        final b = body is Map
            ? body.cast<String, Object?>()
            : const <String, Object?>{};
        calls.add(<String, Object?>{'route': route, ...b});
        if (route == 'scene.itemHandler.compose') {
          consume(info, '101201001', 3);
          add(info, '101201002', 1);
        }
        return <String, Object?>{'code': 200};
      },
      log: Logger()..minLevel = LogLevel.error,
      tables: (t) => stoveTables()[t],
      saveInfo: () => info,
      params: <String, Object?>{
        'cfg': <String, Object?>{
          'scope': kStoveModeGem,
          'gemKeep': <String, Object?>{'hpMax': 1},
        },
      },
    );

    final r = await runStoveCompose(ctx);
    expect(r.ok, isTrue, reason: r.message);
    expect(calls.map((c) => c['composeId']).toList(), <int>[5001]);
    expect(r.message, contains('合成 1次'));
  });

  test('宝石合成：保留 4 颗时只有 3 颗 1 级 → 不合（会亏）', () async {
    final info = bagItem(<String, int>{'101201001': 3});
    var calls = 0;
    final ctx = TaskContext(
      onRequest: (route, body) async {
        calls++;
        return <String, Object?>{'code': 200};
      },
      log: Logger()..minLevel = LogLevel.error,
      tables: (t) => stoveTables()[t],
      saveInfo: () => info,
      params: <String, Object?>{
        'cfg': <String, Object?>{'scope': kStoveModeGem},
      },
    );

    final r = await runStoveCompose(ctx);
    expect(calls, 0);
    expect(r.ok, isTrue);
    expect(r.message, contains('没有值得合成的宝石'));
  });
}
