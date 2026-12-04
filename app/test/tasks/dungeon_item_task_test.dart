import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/core/logger.dart';
import 'package:zm5/domain/account.dart' show SlotInfoRef;
import 'package:zm5/domain/dungeon_bag.dart' show BagCells;
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/tasks/dungeon_defaults.dart';
import 'package:zm5/tasks/dungeon_item_config.dart';
import 'package:zm5/tasks/dungeon_item_task.dart';
import 'package:zm5/tasks/dungeon_items.dart';
import 'package:zm5/tasks/dungeon_run.dart';
import 'package:zm5/tasks/task.dart';

/// 刷图项的**执行细节来源**：刷图设置（默认值模板）优先，缺项回落关卡默认值。
///
/// 用户 2026-11-03 七轮报的 bug：「刷图设置选了『开了』，一张图还是刷了两分钟」。
/// 根因不在这一层 —— `RunService` 构造时没注入 `TemplateService`，
/// `TaskContext.dungeonDefaults` 恒为 null，于是每次都回落到关卡表默认时长。
/// 这组测试钉住「设置一旦给到 ctx，就必须落到每轮参数上」这条缝。
void main() {
  Object? tables(String name) => switch (name) {
    'Dungeon' => <String, Object?>{
      '1': <String, Object?>{
        'id': 1,
        'name': '碧玉径',
        'difficult': 0,
        'isShowList': 1,
        'dailyCountMax': 268435455,
        'needLevel': 1,
        'prevId': '-1',
        'nextId': -1,
      },
    },
    'DungeonRoute' => <String, Object?>{'levels': <String, Object?>{}},
    'Feather' => <String, Object?>{
      '9001': <String, Object?>{'id': 9001, 'quality': 1},
      '9002': <String, Object?>{'id': 9002, 'quality': 5},
      '9003': <String, Object?>{'id': 9003, 'quality': 2},
      '9004': <String, Object?>{'id': 9004, 'quality': 4},
      '9005': <String, Object?>{'id': 9005, 'quality': 6},
    },
    _ => null,
  };

  TaskContext ctx({
    Map<String, Object?> Function(String category, String level)? defaults,
    Map<String, Object?> params = const <String, Object?>{},
    Map<String, Object?>? saveInfo,
    BagCells? Function()? bagFree,
    Future<Object?> Function(String route, Object? body)? onRequest,
  }) => TaskContext(
    onRequest: onRequest ??
        (route, body) async => <String, Object?>{'code': 200},
    log: Logger()..minLevel = LogLevel.error,
    params: params,
    saveInfo: saveInfo == null ? null : () => saveInfo,
    bagFree: bagFree,
    daily: DailyContext(
      slot: const _FakeSlot(),
      serverTime: DateTime(2026, 11, 3),
      catalog: const _NoCatalog(),
      questMap: const <int, dynamic>{},
      passedLevels: const <int, int>{1: 1},
      monthCardData: null,
      liveness: 0,
      tables: tables,
    ),    tables: tables,
    dungeonDefaults: defaults,
  );

  test('刷图设置给了「每轮 3 秒」→ 执行参数就是 3 秒（不再是关卡默认 144）', () {
    final c = ctx(
      defaults: (category, level) => category == 'dungeon_normal' && level == '1'
          ? const <String, Object?>{'clearSec': 3, 'jitterSec': 1}
          : const <String, Object?>{},
    );
    final item = dungeonItemOf('dungeon_main')!;
    final settings = dungeonItemLevelSettings(
      c,
      item,
      const DungeonItemCfg(),
      1,
    );
    expect(settings['clearSec'], 3);
    final opts = dungeonRoundOptsOf(
      settings,
      const DungeonLevelDefaults.fallback(),
    );
    expect(opts.clearSec, 3);
    expect(opts.jitterSec, 1);
  });

  test('没有刷图设置 → 回落到该关默认值（不炸、不猜）', () {
    final c = ctx();
    final settings = dungeonItemLevelSettings(
      c,
      dungeonItemOf('dungeon_main')!,
      const DungeonItemCfg(),
      1,
    );
    expect(settings, isEmpty);
    final opts = dungeonRoundOptsOf(
      settings,
      const DungeonLevelDefaults.fallback(),
    );
    expect(opts.clearSec, 60, reason: 'fallback 档 60±10');
  });

  test('天树王开了「自动出售低级羽毛」：紫及以下的散装羽毛全分解，锁定和高品质不动', () async {
    final bag = <String, Object?>{
      'feather': <String, Object?>{
        'a_weak': <String, Object?>{'entityId': 'a_weak', 'id': 9001},
        'b_purple': <String, Object?>{'entityId': 'b_purple', 'id': 9004},
        'c_strong': <String, Object?>{'entityId': 'c_strong', 'id': 9002},
        'd_locked': <String, Object?>{
          'entityId': 'd_locked',
          'id': 9003,
          'lock': 1,
        },
      },
    };
    final discarded = <String>[];
    final c = ctx(
      params: <String, Object?>{
        kDungeonItemCfgKey: <String, Object?>{
          'mode': 'custom',
          'sellWeakFeathers': true,
        },
      },
      saveInfo: <String, Object?>{'bag': bag},
      onRequest: (route, body) async {
        if (route == 'scene.wingHandler.discard') {
          final eid = '${(body as Map)['entityId']}';
          discarded.add(eid);
          (bag['feather'] as Map).remove(eid);
          return <String, Object?>{'code': 200, 'featherEntityId': eid};
        }
        return <String, Object?>{'code': 200};
      },
    );
    final r = await DungeonItemTask(dungeonItemOf('dungeon_tree_king')!).run(c);
    expect(discarded.toSet(), <String>{'a_weak', 'b_purple'},
        reason: '品质 5/6 和锁定的都不动');
    expect(r.ok, isTrue);
    expect(r.message, contains('分解羽毛 2 根'));
  });

  test('天树王没开开关：一根都不分解', () async {
    final bag = <String, Object?>{
      'featherBagMax': 1,
      'feather': <String, Object?>{
        'weak': <String, Object?>{'entityId': 'weak', 'id': 9001, 'hit': 10},
      },
    };
    final routes = <String>[];
    final c = ctx(
      params: <String, Object?>{
        kDungeonItemCfgKey: <String, Object?>{'mode': 'custom'},
      },
      saveInfo: <String, Object?>{'bag': bag},
      bagFree: () => const BagCells(feather: 0),
      onRequest: (route, body) async {
        routes.add(route);
        return <String, Object?>{'code': 200};
      },
    );
    await DungeonItemTask(dungeonItemOf('dungeon_tree_king')!).run(c);
    expect(routes, isEmpty);
  });

  test('天树王开了开关但只有高品质羽毛：一个包都不发', () async {
    final bag = <String, Object?>{
      'feather': <String, Object?>{
        'gold': <String, Object?>{'entityId': 'gold', 'id': 9002},
        'red': <String, Object?>{'entityId': 'red', 'id': 9005},
      },
    };
    final routes = <String>[];
    final c = ctx(
      params: <String, Object?>{
        kDungeonItemCfgKey: <String, Object?>{
          'mode': 'custom',
          'sellWeakFeathers': true,
        },
      },
      saveInfo: <String, Object?>{'bag': bag},
      onRequest: (route, body) async {
        routes.add(route);
        return <String, Object?>{'code': 200};
      },
    );
    await DungeonItemTask(dungeonItemOf('dungeon_tree_king')!).run(c);
    expect(routes, isEmpty);
  });
}

/// 最小槽位桩（`DailyContext.slot` 只需要 roleLevel）。
class _FakeSlot implements SlotInfoRef {
  const _FakeSlot();

  @override
  int get roleLevel => 30;
}

/// 最小门控桩（这一层不判活动 / 功能解锁）。
class _NoCatalog implements FunctionOpenCatalogBase {
  const _NoCatalog();

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}
