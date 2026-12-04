import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/core/logger.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/domain/bag.dart' show kRouteWarehouseToBag;
import 'package:zm5/domain/stock.dart' show StockScope;
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/tasks/grow/pill_use.dart';
import 'package:zm5/tasks/service/gate.dart';
import 'package:zm5/tasks/service/rules/grow.dart';
import 'package:zm5/tasks/task.dart';

/// **服用丹药接背包-仓库算法**（2026-11-11）。
///
/// 与「道具出售 / 消耗品使用」同一套三步：
/// 1. 数量走 `ctx.stock.count`（背包 + 仓库，开关关着自动只看背包）；
/// 2. 发包前 `ctx.ensureInBag` 把仓库里的取到背包；
/// 3. 每轮重读镜像 —— 吃满（`p1.medical[9位表键] >= numMax`）就不再发。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const pillKey = '101008001'; // 9 位表键：服务端 medicalId + p1.medical 键
  const pillId = '50503937'; // 8 位（= Compose targetId，只在配置里用）
  const pill2Key = '101008002';
  const pill2Id = '50503938';

  final tables = <String, Object?>{
    'Medical': <String, Object?>{
      pillKey: <String, Object?>{
        'id': pillId,
        'name': '一品丹',
        'numMax': 2,
        'heartId': 10001,
        'heartLev': 5,
      },
      pill2Key: <String, Object?>{
        'id': pill2Id,
        'name': '二品丹',
        'numMax': 1,
        'heartId': 10001,
        'heartLev': 5,
      },
    },
    'Heart': <String, Object?>{
      '10001': <String, Object?>{'id': 10001, 'name': '热血', 'maxLevel': 5},
    },
    'Prop': <String, Object?>{
      pillKey: <String, Object?>{'id': pillId, 'name': '一品丹', 'isConsume': 1},
      pill2Key: <String, Object?>{'id': pill2Id, 'name': '二品丹', 'isConsume': 1},
    },
  };

  Map<String, int> bucketOf(Map bucket) => <String, int>{
    for (final e in bucket.entries)
      if (e.value is Map) '${e.key}': ((e.value as Map)['count'] as int?) ?? 0,
  };

  Map<String, Object?> mirror({
    Map<String, int> bag = const <String, int>{},
    Map<String, int> warehouse = const <String, int>{},
    Map<String, int> used = const <String, int>{},
    Map<String, int> hearts = const <String, int>{},
  }) => <String, Object?>{
    'bag': <String, Object?>{
      'item': <String, Object?>{
        for (final e in bag.entries)
          e.key: <String, Object?>{'id': e.key, 'count': e.value},
      },
      'warehouseItem': <String, Object?>{
        for (final e in warehouse.entries)
          e.key: <String, Object?>{'id': e.key, 'count': e.value},
      },
      'itemBagMax': 60,
      'itemWarehouseMax': 300,
    },
    'p1': <String, Object?>{
      'level': 90,
      if (used.isNotEmpty) 'medical': <String, Object?>{...used},
      if (hearts.isNotEmpty) 'heart': <String, Object?>{...hearts},
    },
    'p2': <String, Object?>{'level': 80, 'medical': <String, Object?>{}},
  };

  DailyContext ctxOf(Map<String, Object?> info, {bool warehouse = true}) =>
      DailyContext(
        slot: SlotInfo(
          index: 0,
          slotSettings: SlotSettings(bagWarehouse: warehouse),
        ),
        serverTime: DateTime(2026, 11, 11, 12),
        catalog: FunctionOpenCatalog(),
        questMap: const <int, dynamic>{},
        passedLevels: const <int, int>{},
        monthCardData: null,
        liveness: 0,
        tables: (k) => tables[k],
        rawInfo: info,
        bagWarehouseEnabled: warehouse,
        itemName: (id) {
          final row = (tables['Prop'] as Map)[id];
          return row is Map ? '${row['name']}' : null;
        },
      );

  final task = DailyTaskInfo.fromTaskInfo(
    const PillUseTask().info,
    rules: const <String>['pillUseGate'],
  );

  group('四态（背包 + 仓库同一口径）', () {
    test('只在仓库里 → 可服用', () {
      final o = PillUseGateRule().gate(
        ctxOf(mirror(warehouse: <String, int>{pillKey: 5})),
        task,
      )!;
      expect(o.verdict, Verdict.pass);
      expect(o.suffix, '1 种可吃');
    });

    test('背包和仓库都没有 → 不可执行', () {
      final o = PillUseGateRule().gate(
        ctxOf(mirror(bag: <String, int>{pillKey: 0})),
        task,
      )!;
      expect(o.verdict, Verdict.block);
      expect(o.reason, contains('没有丹药'));
    });

    test('开关关着 → 仓库不算，判不可执行', () {
      final o = PillUseGateRule().gate(
        ctxOf(mirror(warehouse: <String, int>{pillKey: 5}), warehouse: false),
        task,
      )!;
      expect(o.verdict, Verdict.block);
    });

    test('都吃满了 → 已完成', () {
      final o = PillUseGateRule().gate(
        ctxOf(
          mirror(
            bag: <String, int>{pillKey: 5, pill2Key: 5},
            used: <String, int>{pillKey: 2, pill2Key: 1},
          ),
        ),
        task,
      )!;
      expect(o.verdict, Verdict.done);
    });

    test('心法没满级 → 有丹药也判不可执行（官方本地就不让吃）', () {
      final o = PillUseGateRule().gate(
        ctxOf(
          mirror(
            bag: <String, int>{pillKey: 5},
            hearts: <String, int>{'10001': 4},
          ),
        ),
        task,
      )!;
      expect(o.verdict, Verdict.block);
      expect(o.reason, contains('心法'));
    });

    test('心法满级 → 可服用', () {
      final o = PillUseGateRule().gate(
        ctxOf(
          mirror(
            bag: <String, int>{pillKey: 5},
            hearts: <String, int>{'10001': 5},
          ),
        ),
        task,
      )!;
      expect(o.verdict, Verdict.pass);
      expect(o.suffix, '1 种可吃');
    });
  });

  group('真跑', () {
    /// 假服务端：`warehouseToBag` 按 id 搬；`useMedical` 每成功一颗就
    /// ① 扣背包 1 个 ② 像官方一样把 `p1.medical[9位表键]` +1（镜像下一轮就靠它停）。
    Future<
      ({
        List<String> routes,
        List<Map<String, Object?>> bodies,
        TaskResult result,
      })
    >
    run(Map<String, Object?> info, {bool warehouse = true}) async {
      final routes = <String>[];
      final bodies = <Map<String, Object?>>[];
      final maxOf = <String, int>{pillKey: 2, pill2Key: 1};
      int countOf(Map bucket, String id) =>
          ((bucket[id] as Map?)?['count'] as int?) ?? 0;
      void setCount(Map bucket, String id, int n) {
        if (n <= 0) {
          bucket.remove(id);
        } else {
          bucket[id] = <String, Object?>{'id': id, 'count': n};
        }
      }

      final ctx = TaskContext(
        onRequest: (route, body) async {
          routes.add(route);
          final b = body is Map
              ? body.cast<String, Object?>()
              : <String, Object?>{};
          bodies.add(b);
          final bag = info['bag'] as Map;
          final items = bag['item'] as Map;
          final wh = bag['warehouseItem'] as Map;
          switch (route) {
            case kRouteWarehouseToBag:
              final id = '${b['itemId'] ?? ''}';
              final n = b['count'] as int? ?? 0;
              final have = countOf(wh, id);
              if (n <= 0 || have < n) {
                return <String, Object?>{'code': 500};
              }
              setCount(wh, id, have - n);
              setCount(items, id, countOf(items, id) + n);
            case kPillUseRoute:
              final medicalId = '${b['medicalId'] ?? ''}';
              if (!maxOf.containsKey(medicalId) ||
                  countOf(items, medicalId) <= 0) {
                return <String, Object?>{'code': 500};
              }
              final role = info['p1'] as Map;
              final medical = (role['medical'] as Map?) ?? <String, Object?>{};
              role['medical'] = medical;
              final used = (medical[medicalId] as int?) ?? 0;
              if (used >= maxOf[medicalId]!) {
                return <String, Object?>{'code': 500};
              }
              medical[medicalId] = used + 1;
              setCount(items, medicalId, countOf(items, medicalId) - 1);
          }
          return <String, Object?>{'code': 200};
        },
        log: Logger()..minLevel = LogLevel.error,
        tables: (k) => tables[k],
        saveInfo: () => info,
        bagWarehouseEnabled: warehouse,
        spendScope: StockScope.bagAndWarehouse,
      );
      final result = await const PillUseTask().run(ctx);
      return (routes: routes, bodies: bodies, result: result);
    }

    test('丹药只在仓库 → 先取进背包，再吃到 numMax 就停', () async {
      final info = mirror(warehouse: <String, int>{pillKey: 5});
      final r = await run(info);

      expect(r.routes.first, kRouteWarehouseToBag, reason: 'useMedical 只认背包');
      expect(
        r.routes.where((x) => x == kPillUseRoute).length,
        2,
        reason: 'numMax = 2，镜像自增后必须停',
      );
      expect(
        bucketOf((info['bag'] as Map)['item'] as Map)[pillKey],
        3,
        reason: '仓库取 5 颗，吃 2 颗，背包还剩 3',
      );
    });

    test('丹药已在背包 → 不白搬（一条搬运都不发）', () async {
      final r = await run(mirror(bag: <String, int>{pillKey: 5}));
      expect(r.routes, isNot(contains(kRouteWarehouseToBag)));
      expect(r.routes.where((x) => x == kPillUseRoute).length, 2);
    });

    test('开关关着 → 不搬仓库，也不吃背包外的丹药', () async {
      final r = await run(
        mirror(warehouse: <String, int>{pillKey: 5}),
        warehouse: false,
      );
      expect(r.routes, isEmpty);
      expect(r.result.message, contains('都已吃满'));
    });

    test('一种吃满换下一种 → 请求带 9 位 medicalId（表键）', () async {
      final r = await run(mirror(bag: <String, int>{pillKey: 5, pill2Key: 3}));
      final ids = <String>[
        for (final b in r.bodies)
          if (b.containsKey('medicalId')) '${b['medicalId']}',
      ];
      expect(ids, <String>[pillKey, pillKey, pill2Key]);
      expect(
        r.bodies
            .where((b) => b.containsKey('medicalId'))
            .every((b) => !b.containsKey('index')),
        isTrue,
        reason: '官方 useMedical 只带 medicalId，不带 index',
      );
    });

    test('心法没满级 → 一个 useMedical 都不发，结果仍是成功', () async {
      // 用户 2026-11-11 报的「服用失败；心法不存在」：官方点击前先查
      // `hasFullHeartOne`，我们没查就发，服务端自然拒。现在本地先筛掉。
      final info = mirror(
        bag: <String, int>{pillKey: 5, pill2Key: 3},
        hearts: <String, int>{'10001': 4},
      );
      final r = await run(info);

      expect(r.routes, isEmpty, reason: '心法不够级，用户自己点也不会发包');
      expect(r.result.ok, isTrue, reason: '这不是失败，只是今天吃不了');
      expect(r.result.message, contains('心法没满级'));
    });

    test('心法满级 → 正常吃', () async {
      final r = await run(
        mirror(
          bag: <String, int>{pillKey: 5},
          hearts: <String, int>{'10001': 5},
        ),
      );
      expect(
        r.routes.where((x) => x == kPillUseRoute).length,
        2,
        reason: 'numMax = 2',
      );
    });
  });
}
