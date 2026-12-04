import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/core/logger.dart';
import 'package:zm5/domain/bag.dart' show bagItemCount;
import 'package:zm5/domain/consumable_use.dart';
import 'package:zm5/tasks/consumable_use.dart';
import 'package:zm5/tasks/task.dart';

/// 「消耗品使用」的判据、候选、旧配置兼容与真跑发包。
///
/// 全部注入配置表与本地存档，不联网。
const String _batchId = '101001001';
const String _singleId = '101001002';
const String _recoverId = '101009001'; // 回元露那种：isUse == 0
const String _materialId = '101002001';

final Map<String, Object?> _props = <String, Object?>{
  _batchId: <String, Object?>{
    'name': '批量药',
    'id': 50500001,
    'isConsume': 1,
    'isUse': 1,
    'isBatch': 1,
  },
  _singleId: <String, Object?>{
    'name': '单件药',
    'id': 50500002,
    'isConsume': 1,
    'isUse': 1,
    'isBatch': 0,
  },
  _recoverId: <String, Object?>{
    'name': '一品回元露',
    'id': 50504553,
    'isConsume': 1,
    'isUse': 0,
    'isBatch': 0,
  },
  _materialId: <String, Object?>{
    'name': '草药',
    'id': 50500003,
    'isConsume': 0,
    'isUse': 1,
    'isBatch': 0,
  },
};

Map<String, Object?> _info({int batch = 3, int single = 2, int recover = 5}) =>
    <String, Object?>{
      'bag': <String, Object?>{
        'item': <Object?>[
          <String, Object?>{'id': _batchId, 'count': batch},
          <String, Object?>{'id': _singleId, 'count': single},
          <String, Object?>{'id': _recoverId, 'count': recover},
        ],
      },
    };

Future<(TaskResult, List<(String, Object?)>)> _run({
  required List<String> ids,
  Map<String, Object?>? info,
  Map<String, Object?>? propTable,
  int code = 200,
  List<Object?>? give,
}) async {
  final calls = <(String, Object?)>[];
  final bag = info ?? _info();
  final prop = propTable ?? _props;

  // 模拟服务端真的扣掉道具：不更新数量的话，多轮重新检测会一直看到旧库存。
  void take(String id, int n) {
    final holder = bag['bag'];
    if (holder is! Map) return;
    final items = holder['item'];
    if (items is! List) return;
    for (final e in items) {
      if (e is Map && '${e['id']}' == id) {
        final cur = (e['count'] as num?)?.toInt() ?? 0;
        e['count'] = (cur - n).clamp(0, cur);
        return;
      }
    }
  }

  final ctx = TaskContext(
    onRequest: (route, body) async {
      calls.add((route, body));
      if (code == 200) {
        final b = body is Map ? body : const <String, Object?>{};
        final id = '${b['id']}';
        if (route == 'scene.itemHandler.batchUseItem') {
          take(id, (b['count'] as num?)?.toInt() ?? 0);
        } else if (route == 'scene.itemHandler.useItem') {
          take(id, 1);
        }
      }
      return <String, Object?>{'code': code, 'give': ?give};
    },
    log: Logger()..minLevel = LogLevel.error,
    params: <String, Object?>{
      'ids': <String, Object?>{'ids': ids},
    },
    saveInfo: () => bag,
    bagCount: (id) => bagItemCount(bag, id),
    tables: (t) => t == 'Prop' ? prop : null,
    itemName: (id) {
      final row = prop[id];
      return row is Map ? '${row['name']}' : null;
    },
  );
  final res = await const ConsumableUseTask().run(ctx);
  return (res, calls);
}

void main() {
  group('consumableUseModeOf（唯一判据）', () {
    test('可批量 → batch；只能单件 → single', () {
      expect(
        consumableUseModeOf(_batchId, _props[_batchId]),
        ConsumableUseMode.batch,
      );
      expect(
        consumableUseModeOf(_singleId, _props[_singleId]),
        ConsumableUseMode.single,
      );
    });

    test('isUse == 0（回元露）/ 材料 → 不列', () {
      expect(consumableUseModeOf(_recoverId, _props[_recoverId]), isNull);
      expect(consumableUseModeOf(_materialId, _props[_materialId]), isNull);
    });

    test('isUse 字段缺失 → 不拦（不把读不到猜成不能用）', () {
      expect(
        consumableUseModeOf(_singleId, <String, Object?>{
          'isConsume': 1,
          'isBatch': 0,
        }),
        ConsumableUseMode.single,
      );
    });

    test('查不到配置行 → 不列', () {
      expect(consumableUseModeForId(_props, '999999999'), isNull);
    });
  });

  group('候选与旧配置', () {
    test('只列能直接使用的消耗品，用 9 位配置 id，按 id 升序', () {
      final all = usableConsumablePropsOf(_props);
      expect(all.map((p) => p.id), <String>[_batchId, _singleId]);
      expect(all.first.name, '批量药');
    });

    test('表读不到 → 空表', () {
      expect(usableConsumablePropsOf(null), isEmpty);
      expect(usableConsumablePropsOf(<String, Object?>{}), isEmpty);
    });

    test('旧 8 位 id 自动换成 9 位；已是 9 位的原样', () {
      expect(
        normalizeConsumableIds(<String, Object?>{
          'ids': <Object?>['50500001', _singleId],
        }, _props),
        <String>[_batchId, _singleId],
      );
    });

    test('8 位 id 被多行复用 → 不瞎挑，原样保留', () {
      final dup = <String, Object?>{
        ..._props,
        '101001003': <String, Object?>{
          'name': '甲',
          'id': 50500009,
          'isConsume': 1,
          'isUse': 1,
        },
        '101001004': <String, Object?>{
          'name': '乙',
          'id': 50500009,
          'isConsume': 1,
          'isUse': 1,
        },
      };
      expect(
        normalizeConsumableIds(<String, Object?>{
          'ids': <Object?>['50500009'],
        }, dup),
        <String>['50500009'],
      );
    });
  });

  group('ConsumableUseTask（真跑发包）', () {
    test('批量一条用完；单件逐条用完；不可用的跳过', () async {
      final (res, calls) = await _run(
        ids: <String>[_batchId, _singleId, _recoverId],
      );
      expect(res.ok, isTrue, reason: res.message);
      expect(calls, hasLength(3));
      expect(calls[0].$1, 'scene.itemHandler.batchUseItem');
      expect(calls[0].$2, <String, Object?>{'id': _batchId, 'count': 3});
      for (final c in calls.skip(1)) {
        expect(c.$1, 'scene.itemHandler.useItem');
        expect(
          c.$2,
          <String, Object?>{'index': 0, 'count': 1, 'id': _singleId},
        );
      }
      expect(res.message, '使用 2 种：批量药 ×3、单件药 ×2');
    });

    test('结果行带上开出来的东西（回包 give）', () async {
      final (res, _) = await _run(
        ids: <String>[_batchId],
        give: <Object?>[
          <String, Object?>{
            'type': 'item',
            'subType': '101003001',
            'count': 2,
          },
        ],
      );
      expect(res.ok, isTrue, reason: res.message);
      expect(res.message, '使用 1 种：批量药 ×3 · 获得 101003001×2');
    });

    test('旧 8 位清单也能跑（先归一化再发包）', () async {
      final (res, calls) = await _run(ids: <String>['50500001']);
      expect(res.ok, isTrue, reason: res.message);
      expect(calls, hasLength(1));
      expect(calls.single.$2, <String, Object?>{'id': _batchId, 'count': 3});
      expect(res.message, '使用 1 种：批量药 ×3');
    });

    test('不在背包 → 不发包且不报错', () async {
      final (res, calls) = await _run(
        ids: <String>[_batchId],
        info: <String, Object?>{
          'bag': <String, Object?>{'item': <Object?>[]},
        },
      );
      expect(res.ok, isTrue);
      expect(calls, isEmpty);
      expect(res.message, '没有要使用的消耗品');
    });

    test('用完一种后重新检测：清单里另一种是开出来的，也会接着用掉', () async {
      const boxId = '101001005';
      const sourceId = '101001006';
      final prop = <String, Object?>{
        ..._props,
        boxId: <String, Object?>{
          'name': '开出的药',
          'id': 50500005,
          'isConsume': 1,
          'isUse': 1,
          'isBatch': 1,
        },
        sourceId: <String, Object?>{
          'name': '开箱药',
          'id': 50500006,
          'isConsume': 1,
          'isUse': 1,
          'isBatch': 1,
        },
      };
      final items = <Object?>[
        <String, Object?>{'id': sourceId, 'count': 1},
      ];
      final bag = <String, Object?>{
        'bag': <String, Object?>{'item': items},
      };
      Object? entryOf(String id) =>
          items.cast<Map<Object?, Object?>>().firstWhere(
                (e) => '${e['id']}' == id,
              );
      final calls = <(String, Object?)>[];
      final ctx = TaskContext(
        onRequest: (route, body) async {
          calls.add((route, body));
          final b = body is Map ? body : const <String, Object?>{};
          final id = '${b['id']}';
          if (id == sourceId) {
            (entryOf(sourceId)! as Map<Object?, Object?>)['count'] = 0;
            items.add(<String, Object?>{'id': boxId, 'count': 2});
          } else if (id == boxId) {
            (entryOf(boxId)! as Map<Object?, Object?>)['count'] = 0;
          }
          return <String, Object?>{'code': 200};
        },
        log: Logger()..minLevel = LogLevel.error,
        params: <String, Object?>{
          'ids': <String, Object?>{
            'ids': <String>[boxId, sourceId],
          },
        },
        saveInfo: () => bag,
        bagCount: (id) => bagItemCount(bag, id),
        tables: (t) => t == 'Prop' ? prop : null,
        itemName: (id) => '${(prop[id] as Map?)?['name'] ?? id}',
      );
      final res = await const ConsumableUseTask().run(ctx);
      expect(res.ok, isTrue, reason: res.message);
      expect(calls, hasLength(2));
      expect(calls[0].$2, <String, Object?>{'id': sourceId, 'count': 1});
      expect(calls[1].$2, <String, Object?>{'id': boxId, 'count': 2});
      expect(res.message, '使用 2 种：开箱药 ×1、开出的药 ×2');
    });

    test('数量一直不减少（异常服务端）→ 20 轮后停手，不卡死', () async {
      final calls = <(String, Object?)>[];
      final bag = <String, Object?>{
        'bag': <String, Object?>{
          'item': <Object?>[
            <String, Object?>{'id': _batchId, 'count': 3},
          ],
        },
      };
      final ctx = TaskContext(
        onRequest: (route, body) async {
          calls.add((route, body));
          return <String, Object?>{'code': 200};
        },
        log: Logger()..minLevel = LogLevel.error,
        params: <String, Object?>{
          'ids': <String, Object?>{
            'ids': <String>[_batchId],
          },
        },
        saveInfo: () => bag,
        bagCount: (id) => bagItemCount(bag, id),
        tables: (t) => t == 'Prop' ? _props : null,
        itemName: (id) => '${(_props[id] as Map?)?['name'] ?? id}',
      );
      final res = await const ConsumableUseTask().run(ctx);
      expect(calls, hasLength(20));
      expect(res.ok, isTrue);
      expect(res.message, '使用 1 种：批量药 ×60');
    });

    test('空清单 → 提示还没选择', () async {
      final (res, calls) = await _run(ids: <String>[]);
      expect(res.ok, isFalse);
      expect(calls, isEmpty);
      expect(res.message, '还没有选择消耗品');
    });

    test('502 → 停止并提示去账号页解锁（两条路由都拦）', () async {
      final (a, callsA) = await _run(ids: <String>[_batchId], code: 502);
      expect(a.ok, isFalse);
      expect(a.message, '需要二级密码，请到账号页解锁');
      expect(callsA, hasLength(1));

      final (b, callsB) = await _run(ids: <String>[_singleId], code: 502);
      expect(b.ok, isFalse);
      expect(b.message, '需要二级密码，请到账号页解锁');
      expect(callsB, hasLength(1));
    });
  });
}
