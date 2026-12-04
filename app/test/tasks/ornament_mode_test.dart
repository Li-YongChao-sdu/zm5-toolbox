import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/core/logger.dart';
import 'package:zm5/domain/account.dart' show SlotInfoRef;
import 'package:zm5/domain/function_open.dart';
import 'package:zm5/domain/ornament_keep.dart';
import 'package:zm5/tasks/dungeon_item_config.dart';
import 'package:zm5/tasks/dungeon_item_task.dart';
import 'package:zm5/tasks/dungeon_items.dart';
import 'package:zm5/tasks/task.dart';

/// 刷饰品模式（任务⑨）：选关 / 单图限制 / 饰品清理 / 开关序列化。
void main() {
  Object? tables(String name) => switch (name) {
    'Dungeon' => <String, Object?>{
      '1': <String, Object?>{
        'id': 1,
        'name': '隐藏关一',
        'difficult': 0,
        'isShowList': 1,
        'dailyCountMax': 268435455,
        'needLevel': 1,
        'nextId': 2,
      },
      '2': <String, Object?>{
        'id': 2,
        'name': '普通关二',
        'difficult': 0,
        'isShowList': 1,
        'dailyCountMax': 268435455,
        'needLevel': 1,
        'nextId': -1,
      },
    },
    // 关 1 有额外分支（隐藏图），关 2 没有。
    'DungeonRoute' => <String, Object?>{
      'levels': <String, Object?>{
        '1': <String, Object?>{'extra': <int>[11]},
        '2': <String, Object?>{},
      },
    },
    'Equipment' => <String, Object?>{
      '110500001': <String, Object?>{
        'id': '110500001',
        'part': 'ornament',
        'series': 93,
      },
      '110400005': <String, Object?>{
        'id': '110400005',
        'part': 'ornament',
        'series': 93,
      },
      '110500002': <String, Object?>{
        'id': '110500002',
        'part': 'ornament',
        'series': 94,
      },
      // 武器：series 故意也取 93，验证不同部位不会和饰品 series 93 混组。
      '210100001': <String, Object?>{
        'id': '210100001',
        'part': 'weapon',
        'series': 93,
      },
      '210100002': <String, Object?>{
        'id': '210100002',
        'part': 'weapon',
        'series': 93,
      },
      // 称号：即使进背包也不参与清理。
      '310000001': <String, Object?>{
        'id': '310000001',
        'part': 'title',
        'series': 93,
      },
    },
    'PowerAttribute' => <String, Object?>{
      '1': <String, Object?>{'hpMax': 1},
    },
    _ => null,
  };

  DailyContext ctx({Object? rawInfo}) => DailyContext(
    slot: const _FakeSlot(),
    serverTime: DateTime(2026, 11, 5),
    catalog: const _NoCatalog(),
    questMap: const <int, dynamic>{},
    passedLevels: const <int, int>{},
    monthCardData: null,
    liveness: 0,
    tables: tables,
    stepParams: const <String, Object?>{},
    rawInfo: rawInfo,
  );

  DungeonItemCfg cfgOf(Map<String, Object?> levels) =>
      DungeonItemCfg.fromRaw(<String, Object?>{
        'mode': 'ornament',
        'levels': levels,
      });

  test('主线模式列表含刷饰品', () {
    expect(
      dungeonItemOf('dungeon_main')!.modes,
      contains(DungeonItemMode.ornament),
    );
  });

  group('dungeonItemTargets 刷饰品', () {
    test('只选有隐藏图的关、走隐藏支线、单图', () {
      final plan = dungeonItemTargets(
        ctx(),
        dungeonItemOf('dungeon_main')!,
        cfgOf(<String, Object?>{
          '1': <String, Object?>{'times': 3},
        }),
        forRun: false,
      );
      final t = plan.targets.single;
      expect(t.mid, 1);
      expect(t.times, 3);
      expect(t.hidden, isTrue, reason: '刷饰品强制走隐藏支线');
    });

    test('普通关（无隐藏图）被过滤，给一句原因', () {
      final plan = dungeonItemTargets(
        ctx(),
        dungeonItemOf('dungeon_main')!,
        cfgOf(<String, Object?>{
          '2': <String, Object?>{'times': 3},
        }),
        forRun: false,
      );
      expect(plan.isEmpty, isTrue);
      expect(plan.note, contains('隐藏图'));
    });
  });

  group('validate 单图限制', () {
    test('两个关都填次数 → 拒绝', () {
      final msg = validateDungeonItemCfg(
        ctx(),
        dungeonItemOf('dungeon_main')!,
        cfgOf(<String, Object?>{
          '1': <String, Object?>{'times': 1},
          '2': <String, Object?>{'times': 1},
        }),
        forRun: false,
      );
      expect(msg, contains('一个图'));
    });

    test('选无隐藏图的关 → 拒绝', () {
      final msg = validateDungeonItemCfg(
        ctx(),
        dungeonItemOf('dungeon_main')!,
        cfgOf(<String, Object?>{
          '2': <String, Object?>{'times': 1},
        }),
        forRun: false,
      );
      expect(msg, contains('隐藏图'));
    });

    test('单个隐藏图关合法', () {
      expect(
        validateDungeonItemCfg(
          ctx(),
          dungeonItemOf('dungeon_main')!,
          cfgOf(<String, Object?>{
            '1': <String, Object?>{'times': 3},
          }),
          forRun: false,
        ),
        isNull,
      );
    });
  });

  group('ornamentCleanupPlan 只留最高战力', () {
    Object? infoWithBag() => <String, Object?>{
      'bag': <String, Object?>{
        'equip': <Object?>[
          <String, Object?>{'id': '110500001', 'entityId': 'e1', 'hpMax': 100},
          <String, Object?>{'id': '110400005', 'entityId': 'e2', 'hpMax': 50},
          <String, Object?>{'id': '110500002', 'entityId': 'e3', 'hpMax': 200},
          // 武器组（同 series 93 但 part 不同，独立成组）：e4 留、e5 卖。
          <String, Object?>{'id': '210100001', 'entityId': 'e4', 'hpMax': 500},
          <String, Object?>{'id': '210100002', 'entityId': 'e5', 'hpMax': 5},
          // 称号不清理。
          <String, Object?>{'id': '310000001', 'entityId': 'e6', 'hpMax': 999},
        ],
      },
    };

    test('同部位同 series 组内只留最高，跨 series / 跨部位不比较', () {
      final plan = ornamentCleanupPlan(infoWithBag(), tables);
      // 饰品组：e1(100) 留、e2(50) 卖；e3 是另一 series 单条不卖。
      // 武器组（part 不同独立成组）：e4(500) 留、e5(5) 卖；称号 e6 不卖。
      expect(plan.sellEntityIds, <String>['e2', 'e5']);
    });

    test('装备纳入、按部位复合分组，称号不清理', () {
      final plan = ornamentCleanupPlan(infoWithBag(), tables);
      // 饰品组卖 e2；武器组（part 不同独立成组）卖 e5；称号 e6 不卖。
      expect(plan.sellEntityIds, containsAll(<String>['e2', 'e5']));
      expect(plan.sellEntityIds, isNot(contains('e6')));
      expect(plan.sellEntityIds, hasLength(2));
    });

    test('keepBestEquipment 开关序列化往返', () {
      final cfg = DungeonItemCfg.fromRaw(<String, Object?>{
        'mode': 'ornament',
        'keepBestEquipment': true,
      });
      expect(cfg.keepBestEquipment, isTrue);
      final back = DungeonItemCfg.fromRaw(cfg.toMap());
      expect(back.keepBestEquipment, isTrue);
    });

    test('旧字段 keepBestOrnament 仍能读出（兼容老方案）', () {
      final cfg = DungeonItemCfg.fromRaw(<String, Object?>{
        'mode': 'ornament',
        'keepBestOrnament': true,
      });
      expect(cfg.keepBestEquipment, isTrue);
    });

    test('Equipment 表缺 → 空计划（不猜）', () {
      final plan = ornamentCleanupPlan(
        infoWithBag(),
        (_) => null,
      );
      expect(plan.isEmpty, isTrue);
    });

    test('onlyPart=ornament → 只卖饰品，顺手刷到的武器不动', () {
      final plan = ornamentCleanupPlan(
        infoWithBag(),
        tables,
        onlyPart: 'ornament',
      );
      expect(plan.sellEntityIds, <String>['e2']);
    });

    test('锁定的饰品不卖', () {
      final info = <String, Object?>{
        'bag': <String, Object?>{
          'equip': <Object?>[
            {'id': '110500001', 'entityId': 'e1', 'hpMax': 100},
            {'id': '110500001', 'entityId': 'e2', 'hpMax': 50, 'lock': 1},
          ],
        },
      };
      final plan = ornamentCleanupPlan(
        info,
        tables,
        onlyPart: 'ornament',
      );
      expect(plan.isEmpty, isTrue);
    });
  });

  group('刷饰品每局自动清包', () {
    test('只卖背包里同种类更弱的饰品（不发开关）', () async {
      final calls = <(String, Object?)>[];
      final info = <String, Object?>{
        'bag': <String, Object?>{
          'equip': <Object?>[
            {'id': '110500001', 'entityId': 'e1', 'hpMax': 100},
            {'id': '110500001', 'entityId': 'e2', 'hpMax': 50},
            // 单件的另一 series 不卖。
            {'id': '110500002', 'entityId': 'e3', 'hpMax': 1},
            // 武器不参与刷饰品清理。
            {'id': '210100001', 'entityId': 'e4', 'hpMax': 1},
            {'id': '210100002', 'entityId': 'e5', 'hpMax': 2},
          ],
        },
      };
      final c = TaskContext(
        onRequest: (route, body) async {
          calls.add((route, body));
          return <String, Object?>{'code': 200};
        },
        log: Logger()..minLevel = LogLevel.error,
        tables: tables,
        saveInfo: () => info,
      );
      final sold = await sellWeakOrnaments(c);
      expect(sold, 1);
      expect(calls, hasLength(1));
      expect(calls.single.$1, 'scene.itemHandler.sellObject');
      expect(calls.single.$2, <String, Object?>{
        'count': 1,
        'type': 'equipment',
        'id': 'e2',
      });
    });

    test('服务端拒绝出售 → 不计入已卖', () async {
      final info = <String, Object?>{
        'bag': <String, Object?>{
          'equip': <Object?>[
            {'id': '110500001', 'entityId': 'e1', 'hpMax': 100},
            {'id': '110500001', 'entityId': 'e2', 'hpMax': 50},
          ],
        },
      };
      final c = TaskContext(
        onRequest: (route, body) async =>
            <String, Object?>{'code': 201, 'error': '背包操作失败'},
        log: Logger()..minLevel = LogLevel.error,
        tables: tables,
        saveInfo: () => info,
      );
      expect(await sellWeakOrnaments(c), 0);
    });
  });
}

class _FakeSlot implements SlotInfoRef {
  const _FakeSlot();
  @override
  int get roleLevel => 30;
}

class _NoCatalog implements FunctionOpenCatalogBase {
  const _NoCatalog();
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}
