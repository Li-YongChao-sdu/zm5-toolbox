import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/core/logger.dart';
import 'package:zm5/core/util.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/domain/bag.dart';
import 'package:zm5/domain/bag_manage.dart';
import 'package:zm5/domain/stock.dart';
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/tasks/bag_expand.dart';
import 'package:zm5/tasks/bag_sell_items.dart';
import 'package:zm5/tasks/service/gate.dart';
import 'package:zm5/tasks/service/rules/bag_manage.dart';
import 'package:zm5/tasks/task.dart';

/// 背包管理（开格 / 出售）的纯逻辑 + 任务 + 规则。
///
/// 全部注入配置表与本地存档，不联网。

const String _leather = '101026001';

/// `Prop` 表：出售清单的候选道具（含一个 `isSell == 0` 的不可出售项）。
final Map<String, Object?> _props = <String, Object?>{
  '101022013': <String, Object?>{'name': '血荆棘', 'isSell': 1},
  '101022014': <String, Object?>{'name': '锁定的东西'},
  '101022015': <String, Object?>{'name': '不可出售的道具', 'isSell': 0},
  '101022016': <String, Object?>{'name': '有提炼的道具'},
  '101000001': <String, Object?>{'name': '点券', 'isSell': 1, 'propType': 1000},
};

/// `Common` + `OpenPack`：背包从第 10 格、仓库从第 5 格开始配。
Map<String, Object?> _expandTables({
  required int packMax,
  required int whMax,
  int bagCost = 5,
  int whCost = 5,
  /// true = 额外造「上限 + 1」行（部分单测方便验证原函数）；
  /// false = 仿真实 `OpenPack`（只配到容量上限那一格）。
  bool extraSlot = true,
}) {
  final open = <String, Object?>{};
  for (var slot = 10; slot <= packMax + (extraSlot ? 1 : 0); slot++) {
    open['${2000 + slot}'] = <String, Object?>{
      'consume_subType': _leather,
      'consume_count': bagCost,
    };
  }
  for (var slot = 5; slot <= whMax + (extraSlot ? 1 : 0); slot++) {
    open['${5000 + slot}'] = <String, Object?>{
      'consume_subType': _leather,
      'consume_count': whCost,
    };
  }
  return <String, Object?>{
    'Common': <String, Object?>{
      '1': <String, Object?>{'packMaxNum': packMax, 'wareHouseMaxNum': whMax},
    },
    'OpenPack': open,
    'Prop': _props,
  };
}

Map<String, Object?> _bagInfo({
  int bagMax = 10,
  int whMax = 5,
  int leatherCount = 100,
}) =>
    <String, Object?>{
      'bag': <String, Object?>{
        'itemBagMax': bagMax,
        'itemWarehouseMax': whMax,
        'item': <String, Object?>{
          _leather: <String, Object?>{'id': _leather, 'count': leatherCount},
        },
      },
    };

DailyContext _daily({
  Object? rawInfo,
  Object? Function(String)? tables,
  int? Function(String)? bagCount,
  Map<String, Object?> stepParams = const <String, Object?>{},
  bool bagWarehouseEnabled = false,
}) =>
    DailyContext(
      slot: SlotInfo(index: 0),
      serverTime: DateTime(2026, 11, 3, 12),
      catalog: FunctionOpenCatalog(),
      questMap: const <int, dynamic>{},
      passedLevels: null,
      monthCardData: null,
      liveness: 0,
      rawInfo: rawInfo,
      tables: tables,
      bagCount: bagCount,
      stepParams: stepParams,
      bagWarehouseEnabled: bagWarehouseEnabled,
    );

Future<(TaskResult, List<(String, Object?)>)> _runExpand({
  required Map<String, Object?> info,
  required Map<String, Object?> tables,
  int bagCost = 5,
  int whCost = 5,
}) async {
  final calls = <(String, Object?)>[];
  final ctx = TaskContext(
    onRequest: (route, body) async {
      calls.add((route, body));
      final type = asInt(body is Map ? body['type'] : null);
      final bag = info['bag'] as Map;
      final item = (bag['item'] as Map)[_leather] as Map;
      if (type == 2) {
        bag['itemBagMax'] = asInt(bag['itemBagMax']) + 1;
        item['count'] = asInt(item['count']) - bagCost;
      } else if (type == 5) {
        bag['itemWarehouseMax'] = asInt(bag['itemWarehouseMax']) + 1;
        item['count'] = asInt(item['count']) - whCost;
      }
      return <String, Object?>{'code': 200};
    },
    log: Logger()..minLevel = LogLevel.error,
    saveInfo: () => info,
    bagCount: (id) => bagItemCount(info, id),
    tables: (t) => tables[t],
  );
  final res = await const BagExpandTask().run(ctx);
  return (res, calls);
}

Future<(TaskResult, List<(String, Object?)>)> _runSell({
  required List<String> ids,
  required Object? bag,
  Object? warehouse,
  bool warehouseEnabled = false,
  int code = 200,
}) async {
  final calls = <(String, Object?)>[];
  final info = <String, Object?>{
    'bag': <String, Object?>{
      'item': bag,
      'warehouseItem': ?warehouse,
    },
  };
  Object? tablesOf(String t) => t == 'Prop' ? _props : null;
  final ctx = TaskContext(
    onRequest: (route, body) async {
      calls.add((route, body));
      if (route == 'scene.recordHandler.warehouseToBag' && body is Map) {
        final bagMap = info['bag'] as Map;
        final items = bagMap['item'] as Map;
        final wh = bagMap['warehouseItem'] as Map;
        final id = '${body['itemId']}';
        final n = asInt(body['count']);
        final src = wh[id] as Map?;
        final have = asInt(src?['count']);
        final moved = n < have ? n : have;
        if (moved > 0) {
          final dst = items[id] as Map?;
          if (dst == null) {
            items[id] = <String, Object?>{'id': id, 'count': moved};
          } else {
            dst['count'] = asInt(dst['count']) + moved;
          }
          src!['count'] = have - moved;
          if (asInt(src['count']) <= 0) wh.remove(id);
        }
      }
      return <String, Object?>{'code': code};
    },
    log: Logger()..minLevel = LogLevel.error,
    params: <String, Object?>{
      'ids': <String, Object?>{'ids': ids},
    },
    saveInfo: () => info,
    bagCount: (id) => bagItemCount(info, id),
    bagWarehouseEnabled: warehouseEnabled,
    daily: _daily(
      rawInfo: info,
      tables: tablesOf,
      bagCount: (id) => bagItemCount(info, id),
      bagWarehouseEnabled: warehouseEnabled,
    ),
    tables: tablesOf,
  );
  final res = await const BagSellItemsTask().run(ctx);
  return (res, calls);
}

void main() {
  group('bagExpandPlanOf（开格选择）', () {
    test('背包便宜 → 选材料背包', () {
      final info = _bagInfo();
      final tables = _expandTables(packMax: 20, whMax: 20, bagCost: 5, whCost: 6);
      final plan = bagExpandPlanOf(
        info,
        (t) => tables[t],
        Stock.of(info),
      );
      expect(plan.canOpen, isTrue);
      expect(plan.choice?.type, 2);
      expect(plan.choice?.nextSlot, 11);
    });

    test('仓库便宜 → 选材料仓库', () {
      final info = _bagInfo();
      final tables = _expandTables(packMax: 20, whMax: 20, bagCost: 6, whCost: 5);
      final plan = bagExpandPlanOf(
        info,
        (t) => tables[t],
        Stock.of(info),
      );
      expect(plan.canOpen, isTrue);
      expect(plan.choice?.type, 5);
      expect(plan.choice?.nextSlot, 6);
    });

    test('同价 → 材料背包优先', () {
      final info = _bagInfo();
      final tables = _expandTables(packMax: 20, whMax: 20);
      final plan = bagExpandPlanOf(
        info,
        (t) => tables[t],
        Stock.of(info),
      );
      expect(plan.choice?.type, 2);
    });

    test('两边满 → 开不了，原因是两边都开满了', () {
      final info = _bagInfo(bagMax: 10, whMax: 5);
      final tables = _expandTables(packMax: 10, whMax: 5);
      final plan = bagExpandPlanOf(
        info,
        (t) => tables[t],
        Stock.of(info),
      );
      expect(plan.canOpen, isFalse);
      expect(plan.reason, '两边都开满了');
    });

    test('仙织革不足 → 报最便宜一格的缺口', () {
      final info = _bagInfo(leatherCount: 4);
      final tables = _expandTables(packMax: 20, whMax: 20, bagCost: 5, whCost: 8);
      final plan = bagExpandPlanOf(
        info,
        (t) => tables[t],
        Stock.of(info),
      );
      expect(plan.canOpen, isFalse);
      expect(plan.reason, '材料不足：仙织革 需 5，现有 4');
      expect(plan.isShort, isTrue);
    });

    test('真实 OpenPack 没有 cap+1 行：一边满仍能开另一边', () {
      final info = _bagInfo(bagMax: 10, whMax: 5);
      final tables = _expandTables(packMax: 10, whMax: 8, extraSlot: false);
      final base = bagExpandPlanOf(
        info,
        (t) => tables[t],
        Stock.of(info),
      );
      expect(base.canOpen, isTrue);
      expect(base.bag?.full, isTrue);
      expect(base.choice?.type, 5);
      final live = bagExpandPlanOfLive(
        info,
        (t) => tables[t],
        Stock.of(info),
      );
      expect(live.canOpen, isTrue);
      expect(live.bag?.full, isTrue);
      expect(live.choice?.type, 5);
    });

    test('真实 OpenPack 两边满 → 补丁版报两边都开满了', () {
      final info = _bagInfo(bagMax: 10, whMax: 5);
      final tables = _expandTables(packMax: 10, whMax: 5, extraSlot: false);
      final plan = bagExpandPlanOfLive(
        info,
        (t) => tables[t],
        Stock.of(info),
      );
      expect(plan.canOpen, isFalse);
      expect(plan.reason, '两边都开满了');
    });
  });

  group('BagExpandTask（全部用完）', () {
    test('仓库已满 → 只发 type 2 开材料背包', () async {
      final info = _bagInfo(bagMax: 10, whMax: 8);
      final tables = _expandTables(packMax: 12, whMax: 8);
      final (res, calls) = await _runExpand(info: info, tables: tables);
      expect(res.ok, isTrue, reason: res.message);
      expect(
        calls.map((c) => (c.$2 as Map)['type']).toList(),
        <int>[2, 2],
      );
      expect(res.message, contains('材料背包开到 12 格'));
    });

    test('材料背包已满（真实配置无 cap+1 行）→ 仍发 type 5 开材料仓库', () async {
      final info = _bagInfo(bagMax: 12, whMax: 5);
      final tables = _expandTables(packMax: 12, whMax: 8, extraSlot: false);
      final (res, calls) = await _runExpand(info: info, tables: tables);
      expect(res.ok, isTrue, reason: res.message);
      expect(
        calls.map((c) => (c.$2 as Map)['type']).toList(),
        <int>[5, 5, 5],
      );
      expect(res.message, contains('材料仓库开到 8 格'));
    });

    test('仙织革不够最便宜的一格 → 一格都不发', () async {
      final info = _bagInfo(leatherCount: 4);
      final tables = _expandTables(packMax: 20, whMax: 20, bagCost: 5, whCost: 8);
      final (res, calls) = await _runExpand(info: info, tables: tables);
      expect(calls, isEmpty);
      expect(res.ok, isTrue);
      expect(res.message, '材料不足：仙织革 需 5，现有 4');
    });
  });

  group('allSellablePropsOf / bagSellRowsOf', () {
    test('只列可出售道具，isSell == 0 的直接不出现', () {
      final all = allSellablePropsOf(_props);
      expect(all.any((p) => p.id == '101022013'), isTrue);
      expect(all.any((p) => p.id == '101022014'), isTrue);
      expect(all.any((p) => p.id == '101022015'), isFalse);
      // 货币（点券 / 灵魂…）isSell 也是 1，但不进背包 → 不出现在出售清单。
      expect(all.any((p) => p.id == '101000001'), isFalse);
      expect(all, hasLength(3));
    });

    test('按编号升序（不按名字；9 位 / 11 位混排也按数值）', () {
      final shuffled = <String, Object?>{
        '101022099': <String, Object?>{'name': '甲'},
        '10102200001': <String, Object?>{'name': '丙'},
        '101022013': <String, Object?>{'name': '乙'},
      };
      expect(
        allSellablePropsOf(shuffled).map((p) => p.id).toList(),
        <String>['101022013', '101022099', '10102200001'],
      );
    });

    test('锁定 / 不可卖 / 有提炼经验 → 不可出售并给出原因', () {
      final rows = bagSellRowsOf(
        <String, Object?>{
          'bag': <String, Object?>{
            'item': <Object?>[
              <String, Object?>{'id': '101022013', 'count': 5},
              <String, Object?>{'id': '101022014', 'count': 3, 'lock': 1},
              <String, Object?>{'id': '101022015', 'count': 4},
              <String, Object?>{
                'id': '101022016',
                'count': 2,
                'extract': <String, Object?>{'level': 1, 'exp': 0},
              },
            ],
          },
        },
        _props,
        const <String>['101022013', '101022014', '101022015', '101022016'],
      );
      expect(rows[0].sellable, isTrue);
      expect(rows[0].count, 5);
      expect(rows[1].sellable, isFalse);
      expect(rows[1].skipReason, '已锁定');
      expect(rows[2].sellable, isFalse);
      expect(rows[2].skipReason, '配置标记不可出售');
      expect(rows[3].sellable, isFalse);
      expect(rows[3].skipReason, '有提炼经验');
    });

    test('不在背包 → count 0（不报错）', () {
      final rows = bagSellRowsOf(
        <String, Object?>{'bag': <String, Object?>{'item': <Object?>[]}},
        _props,
        const <String>['101022013'],
      );
      expect(rows.single.count, 0);
    });

    test('开背包-仓库：数量合计，背包 / 仓库分开保留', () {
      final rows = bagSellRowsOf(
        <String, Object?>{
          'bag': <String, Object?>{
            'item': <Object?>[
              <String, Object?>{'id': '101022013', 'count': 2},
            ],
            'warehouseItem': <String, Object?>{
              'w': <String, Object?>{'id': '101022013', 'count': 3},
            },
          },
        },
        _props,
        const <String>['101022013'],
        includeWarehouse: true,
      );
      expect(rows.single.count, 5);
      expect(rows.single.bagCount, 2);
      expect(rows.single.warehouseCount, 3);
      expect(rows.single.warehouseChecked, isTrue);
    });
  });

  group('BagSellItemsTask', () {
    test('锁定 / 不可卖 / 提炼的跳过，只卖可卖的那一种', () async {
      final bag = <Object?>[
        <String, Object?>{'id': '101022013', 'count': 5},
        <String, Object?>{'id': '101022014', 'count': 3, 'lock': 1},
        <String, Object?>{'id': '101022015', 'count': 4},
        <String, Object?>{
          'id': '101022016',
          'count': 2,
          'extract': <String, Object?>{'level': 1, 'exp': 0},
        },
      ];
      final (res, calls) = await _runSell(
        ids: const <String>[
          '101022013',
          '101022014',
          '101022015',
          '101022016',
        ],
        bag: bag,
      );
      expect(res.ok, isTrue, reason: res.message);
      expect(calls, hasLength(1));
      expect(
        calls.single.$2,
        <String, Object?>{
          'count': 5,
          'type': 'item',
          'id': '101022013',
        },
      );
      expect(res.message, '出售 1 种：血荆棘 ×5');
    });

    test('清单里都不在背包 → 成功且不发包', () async {
      final (res, calls) = await _runSell(
        ids: const <String>['101022013'],
        bag: <Object?>[],
      );
      expect(res.ok, isTrue);
      expect(calls, isEmpty);
      expect(res.message, '没有要出售的');
    });

    test('空清单 → 失败提示还没有选择道具', () async {
      final (res, calls) = await _runSell(
        ids: const <String>[],
        bag: <Object?>[],
      );
      expect(res.ok, isFalse);
      expect(calls, isEmpty);
      expect(res.message, '还没有选择道具');
    });

    test('502 → 停止并提示去账号页解锁', () async {
      final (res, calls) = await _runSell(
        ids: const <String>['101022013'],
        bag: <Object?>[
          <String, Object?>{'id': '101022013', 'count': 5},
        ],
        code: 502,
      );
      expect(res.ok, isFalse);
      expect(calls, hasLength(1));
      expect(res.message, '需要二级密码，请到账号页解锁');
    });

    test('背包-仓库：仓库里的先取到背包再卖', () async {
      final (res, calls) = await _runSell(
        ids: const <String>['101022013'],
        bag: <String, Object?>{},
        warehouse: <String, Object?>{
          '101022013': <String, Object?>{'id': '101022013', 'count': 3},
        },
        warehouseEnabled: true,
      );
      expect(res.ok, isTrue, reason: res.message);
      expect(
        calls.map((c) => c.$1).toList(),
        <String>[
          'scene.recordHandler.warehouseToBag',
          'scene.itemHandler.sellObject',
        ],
      );
      expect((calls.last.$2 as Map)['count'], 3);
      expect(res.message, contains('出售 1 种'));
    });
  });

  group('规则四态', () {
    final expandTask = DailyTaskInfo.fromTaskInfo(
      const BagExpandTask().info,
      rules: const <String>['bagExpand'],
    );
    final sellTask = DailyTaskInfo.fromTaskInfo(
      const BagSellItemsTask().info,
      rules: const <String>['bagSell'],
    );
    final expandRule = BagExpandRule();
    final sellRule = BagSellRule();

    DailyContext expandCtx({
      int bagMax = 10,
      int whMax = 5,
      int leatherCount = 100,
      int packMax = 20,
      int whMaxCap = 20,
      int bagCost = 5,
      int whCost = 6,
    }) {
      final info = _bagInfo(
        bagMax: bagMax,
        whMax: whMax,
        leatherCount: leatherCount,
      );
      final tables = _expandTables(
        packMax: packMax,
        whMax: whMaxCap,
        bagCost: bagCost,
        whCost: whCost,
      );
      return _daily(
        rawInfo: info,
        tables: (t) => tables[t],
        bagCount: (id) => bagItemCount(info, id),
      );
    }

    DailyContext sellCtx(
      List<String> ids,
      List<Object?> bag, {
      Map<String, Object?>? warehouse,
      bool warehouseEnabled = false,
    }) {
      final info = <String, Object?>{
        'bag': <String, Object?>{
          'item': bag,
          'warehouseItem': ?warehouse,
        },
      };
      return _daily(
        rawInfo: info,
        tables: (t) => t == 'Prop' ? _props : null,
        bagCount: (id) => bagItemCount(info, id),
        bagWarehouseEnabled: warehouseEnabled,
        stepParams: <String, Object?>{
          'ids': <String, Object?>{'ids': ids},
        },
      );
    }

    test('扩容：可执行 / 已完成 / 不可执行 / 判不了（一次求值）', () {
      final ready = expandRule.gate(expandCtx(), expandTask)!;
      expect(ready.verdict, Verdict.pass);
      expect(ready.suffix, '背包第 11 格');

      final done = expandRule
          .gate(expandCtx(bagMax: 10, whMax: 5, packMax: 10, whMaxCap: 5),
              expandTask)!;
      expect(done.verdict, Verdict.done);
      expect(done.suffix, '两边都开满了');

      final blocked = expandRule
          .gate(expandCtx(leatherCount: 4, bagCost: 5, whCost: 8), expandTask)!;
      expect(blocked.verdict, Verdict.block);
      expect(blocked.reason, '仙织革不足');

      final unknown =
          expandRule.gate(_daily(rawInfo: null, tables: null, bagCount: null),
              expandTask)!;
      expect(unknown.verdict, Verdict.unknown);
      expect(unknown.reason, '未进档，读不到背包');
    });

    test('扩容详情：有 ⓘ ⇔ fullDetail 非空', () {
      final contexts = <DailyContext>[
        expandCtx(),
        expandCtx(bagMax: 10, whMax: 5, packMax: 10, whMaxCap: 5),
        expandCtx(leatherCount: 4, bagCost: 5, whCost: 8),
        _daily(rawInfo: null, tables: null, bagCount: null),
      ];
      for (final ctx in contexts) {
        final detail = expandRule.fullDetail(ctx, expandTask);
        final outcome = expandRule.gate(ctx, expandTask)!;
        expect(outcome.hasDetail, detail != null);
      }
    });

    test('出售：可执行 / 已完成 / 不可执行（空清单 / 全部不可卖）', () {
      final ready = sellCtx(const <String>['101022013'], <Object?>[
        <String, Object?>{'id': '101022013', 'count': 5},
      ]);
      expect(sellRule.check(ready, sellTask), isNull);
      expect(sellRule.isCompleted(ready, sellTask), isFalse);
      expect(sellRule.inlineDetail(ready, sellTask), '1 种待出售');

      final done = sellCtx(const <String>['101022099'], <Object?>[]);
      expect(sellRule.isCompleted(done, sellTask), isTrue);
      expect(sellRule.check(done, sellTask), isNull);

      final empty = sellCtx(const <String>[], <Object?>[]);
      // **清单为空（还没配置）→ 规则不表态**（用户 2026-11-07 拍板：四态不读配置）；
      // 配置对不对由 run 的日志回执。
      expect(sellRule.check(empty, sellTask), isNull);
      expect(sellRule.isCompleted(empty, sellTask), isFalse);
      expect(sellRule.inlineDetail(empty, sellTask), isNull);

      final noSell = sellCtx(const <String>['101022014'], <Object?>[
        <String, Object?>{'id': '101022014', 'count': 3, 'lock': 1},
      ]);
      expect(sellRule.check(noSell, sellTask), '选中的道具不能出售');
      expect(sellRule.isCompleted(noSell, sellTask), isFalse);
    });

    test('出售：仓库里有 → 可执行，详情写「背包 / 仓库」', () {
      final ctx = sellCtx(
        const <String>['101022013'],
        <Object?>[],
        warehouse: <String, Object?>{
          'w': <String, Object?>{'id': '101022013', 'count': 3},
        },
        warehouseEnabled: true,
      );
      expect(sellRule.check(ctx, sellTask), isNull);
      expect(sellRule.isCompleted(ctx, sellTask), isFalse);
      expect(sellRule.inlineDetail(ctx, sellTask), '1 种待出售');
      final detail = sellRule.fullDetail(ctx, sellTask)!;
      expect(detail.groups.single.rows.single.value, '背包 0 / 仓库 3');
    });

    test('出售详情 hasDetail 与 fullDetail 等价', () {
      final contexts = <DailyContext>[
        sellCtx(const <String>['101022013'], <Object?>[
          <String, Object?>{'id': '101022013', 'count': 5},
        ]),
        sellCtx(const <String>['101022099'], <Object?>[]),
        sellCtx(const <String>[], <Object?>[]),
        sellCtx(const <String>['101022014'], <Object?>[
          <String, Object?>{'id': '101022014', 'count': 3, 'lock': 1},
        ]),
      ];
      for (final ctx in contexts) {
        expect(
          sellRule.hasDetail(ctx, sellTask),
          sellRule.fullDetail(ctx, sellTask) != null,
        );
      }
    });
  });

  // 用户 2026-11-04 报「领了不少仙织革，开格仍提示不足」：真实 `OpenPack` 写 8 位
  // 真道具 id（50508945），而背包条目存 9 位配置 id（101018001）—— 不换算就恒为 0。
  group('背包格子成本：8 位道具 id ↔ 9 位配置 id', () {
    // 真实 `OpenPack.consume_subType = 50508945`（8 位），背包条目 id = 9 位表键。
    const propTable = <String, Object?>{
      _leather: <String, Object?>{'id': 50508945, 'name': '仙织革'},
    };

    test('bagItemIdAlternate：8 位 ↔ 9 位双向换算', () {
      expect(bagItemIdAlternate(propTable, '50508945'), _leather);
      expect(bagItemIdAlternate(propTable, _leather), '50508945');
      expect(bagItemIdAlternate(null, '50508945'), isNull);
    });

    test('背包里是 9 位 id、配置写 8 位 → 仍能数到（不再报不足）', () {
      final info = _bagInfo(leatherCount: 3);
      final n = bagItemCountAny(
        info,
        propTable,
        '50508945',
        (id) => bagItemCount(info, id),
      );
      expect(n, 3);
    });

    test('两种编号都没有 → 0；背包桶认不出 → null（判不了）', () {
      final empty = _bagInfo(leatherCount: 0);
      expect(
        bagItemCountAny(empty, propTable, '50508945',
            (id) => bagItemCount(empty, id)),
        0,
      );
      expect(
        bagItemCountAny(const <String, Object?>{}, propTable, '50508945',
            (id) => bagItemCount(const <String, Object?>{}, id)),
        isNull,
      );
    });

    test('开格计划：8 位成本 id 也能按 9 位背包数量判「够不够」', () {
      // 仿真实配置：OpenPack 写 8 位 id，背包条目是 9 位表键。
      const eight = '50508945';
      final open = <String, Object?>{};
      for (var slot = 10; slot <= 21; slot++) {
        open['${2000 + slot}'] = <String, Object?>{
          'consume_subType': eight,
          'consume_count': 5,
        };
      }
      for (var slot = 8; slot <= 11; slot++) {
        open['${5000 + slot}'] = <String, Object?>{
          'consume_subType': eight,
          'consume_count': 5,
        };
      }
      final tables = <String, Object?>{
        'Common': <String, Object?>{
          '1': <String, Object?>{'packMaxNum': 20, 'wareHouseMaxNum': 10},
        },
        'OpenPack': open,
        'Prop': propTable,
      };
      final info = _bagInfo(bagMax: 10, whMax: 8, leatherCount: 6);
      final plan = bagExpandPlanOf(
        info,
        (t) => tables[t],
        Stock.of(info),
      );
      expect(plan.canOpen, isTrue, reason: '仙织革有 6 个，最便宜的一格够');
      expect(plan.owned, 6);
    });
  });
}

/// 测试用：按「8/9 位都认」的规则查数量（与生产 `bagItemCountAny` 同口径）。
int? bagCountAnyProbe(
  Object? info,
  Object? propTable,
  String id,
) =>
    bagItemCountAny(info, propTable, id, (x) => bagItemCount(info, x));
