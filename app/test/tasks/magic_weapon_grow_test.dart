import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/core/logger.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/tasks/grow/magic_weapon_grow.dart';
import 'package:zm5/tasks/service/gate.dart';
import 'package:zm5/tasks/service/rules/grow.dart';
import 'package:zm5/tasks/task.dart';

/// 法宝操作（一键养成）：
/// * 每个系列：没有就合成，有就循环升级，到 `levelMax` 且允许进阶就进阶；
/// * 材料按「物品 + 灵魂」判，高换低只换物品、不动灵魂；
/// * compose / upgrade / advance 的 body 与官方一致；
/// * 规则四态只读存档镜像 + 配置，不读运行状态。
void main() {
  // 四个系列：1 两仪伞（可进阶到二阶）、2 桃木剑（升级要吃灵魂）、
  // 3 玉净瓶（可升到最终形态）、4 照妖镜（只有基础形态）。
  final Map<String, Object?> magicTable = <String, Object?>{
    '130010001': <String, Object?>{
      'id': '130010001',
      'name': '两仪伞',
      'series': 1,
      'order': 1,
      'showOrder': 1,
      'isAdvance': 1,
      'hole': 3,
    },
    '130010002': <String, Object?>{
      'id': '130010002',
      'name': '二阶两仪伞',
      'series': 1,
      'order': 2,
      'showOrder': 1,
      'isAdvance': 1,
    },
    '130010003': <String, Object?>{
      'id': '130010003',
      'name': '三阶两仪伞',
      'series': 1,
      'order': 3,
      'showOrder': 1,
      'isAdvance': 0,
    },
    '130020001': <String, Object?>{
      'id': '130020001',
      'name': '桃木剑',
      'series': 2,
      'order': 1,
      'showOrder': 2,
      'isAdvance': 1,
    },
    '130020002': <String, Object?>{
      'id': '130020002',
      'name': '二阶桃木剑',
      'series': 2,
      'order': 2,
      'showOrder': 2,
      'isAdvance': 0,
    },
    '130030001': <String, Object?>{
      'id': '130030001',
      'name': '玉净瓶',
      'series': 3,
      'order': 1,
      'showOrder': 3,
      'isAdvance': 1,
    },
    '130030002': <String, Object?>{
      'id': '130030002',
      'name': '二阶玉净瓶',
      'series': 3,
      'order': 2,
      'showOrder': 3,
      'isAdvance': 0,
    },
    '130040001': <String, Object?>{
      'id': '130040001',
      'name': '照妖镜',
      'series': 4,
      'order': 1,
      'showOrder': 4,
      'isAdvance': 0,
    },
  };

  final Map<String, Object?> levelTable = <String, Object?>{
    // 合成：各基础形态的 `<表键>_0`。
    '130010001_0': <String, Object?>{
      'consume_type': 'item',
      'consume_subType': '101301004',
      'consume_count': '2',
    },
    '130020001_0': <String, Object?>{
      'consume_type': 'item',
      'consume_subType': '101301009',
      'consume_count': '2',
    },
    '130030001_0': <String, Object?>{
      'consume_type': 'item',
      'consume_subType': '101301013',
      'consume_count': '2',
    },
    '130040001_0': <String, Object?>{
      'consume_type': 'item',
      'consume_subType': '101301014',
      'consume_count': '2',
    },
    '130040001_1': <String, Object?>{
      'consume_type': 'item',
      'consume_subType': '101301001',
      'consume_count': '1',
    },
    // 升级：当前形态 + 当前等级。
    '130010001_1': <String, Object?>{
      'consume_type': 'item',
      'consume_subType': '101301001',
      'consume_count': '1',
    },
    '130010002_1': <String, Object?>{
      'consume_type': 'item',
      'consume_subType': '101301003',
      'consume_count': '1',
    },
    '130020001_1': <String, Object?>{
      'consume_type': 'coin',
      'consume_subType': 'spirit',
      'consume_count': '100',
    },
    // 最终形态 130030002 可一路升到 10 级（1..9 的配方）。
    for (var lv = 1; lv <= 9; lv++)
      '130030002_$lv': <String, Object?>{
        'consume_type': 'item',
        'consume_subType': '101301001',
        'consume_count': '1',
      },
  };

  final Map<String, Object?> advanceTable = <String, Object?>{
    '130010001': <String, Object?>{
      'consume_type': 'item',
      'consume_subType': '101301002',
      'consume_count': '3',
      'levelMax': 10,
      'newMagicweaponId': '65004946',
    },
    '130010002': <String, Object?>{
      'consume_type': 'item',
      'consume_subType': '101301005',
      'consume_count': '4',
      'levelMax': 10,
    },
    '130020001': <String, Object?>{
      'consume_type': 'item',
      'consume_subType': '101301009',
      'consume_count': '2',
      'levelMax': 10,
    },
  };

  final Map<String, Object?> exchangeTable = <String, Object?>{
    '101301001': <String, Object?>{'type': 7, 'level': 10},
    '101301010': <String, Object?>{'type': 7, 'level': 13},
  };

  Object? Function(String) tables({bool available = true}) => (table) {
    if (!available) return null;
    return switch (table) {
      'Magicweapon' => magicTable,
      'MagicweaponLev' => levelTable,
      'MagicweaponAdvance' => advanceTable,
      'PropExchange' => exchangeTable,
      _ => null,
    };
  };

  Map<String, Object?> weapon(
    String id, {
    int level = 1,
    String entityId = 'a1',
  }) => <String, Object?>{
    'entityId': entityId,
    'id': id,
    'level': level,
    'growthRate': 1,
    'fiveElements': <int>[1],
    'quality': 1,
  };

  Map<String, Object?> infoWith({
    Map<String, Object?>? p1,
    Map<String, Object?>? p2,
    List<Map<String, Object?>> bag = const <Map<String, Object?>>[],
    int spirit = 999,
  }) => <String, Object?>{
    'spirit': spirit,
    'p1': <String, Object?>{
      'equipments': <String, Object?>{'amulet': p1},
    },
    'p2': <String, Object?>{
      'equipments': <String, Object?>{'amulet': p2},
    },
    'bag': <String, Object?>{'magicWeapon': bag},
  };

  DailyContext daily({
    Object? info,
    Map<String, Object?>? cfg,
    int? Function(String itemId)? bagCount,
    int spirit = 999,
    bool available = true,
  }) => DailyContext(
    slot: SlotInfo(index: 0),
    serverTime: DateTime(2026, 11, 4, 12),
    catalog: FunctionOpenCatalog(),
    questMap: const <int, dynamic>{},
    passedLevels: const <int, int>{},
    monthCardData: null,
    liveness: 0,
    rawInfo: info ?? infoWith(),
    tables: tables(available: available),
    bagCount: bagCount,
    spirit: spirit,
    stepParamsByType: <String, Map<String, Object?>>{
      'magic_weapon_grow': <String, Object?>{
        'cfg': cfg ?? const <String, Object?>{},
      },
    },
  );

  group('执行：合成 → 升级 → 进阶', () {
    test('未拥有 → 先合成再升级（回包里的新法宝驱动下一轮）', () async {
      final info = infoWith();
      final server = _FakeServer(
        onCall: (route, body) {
          if (route == kMagicGrowComposeRoute) {
            return <String, Object?>{
              'code': 200,
              'give': <Object?>[
                <String, Object?>{
                  'type': 'amulet',
                  'data': weapon('130010001', level: 1, entityId: 'c1'),
                },
              ],
            };
          }
          if (route == kMagicGrowWearRoute) {
            // 模拟穿戴回包写回镜像：法宝进 amulet 槽，下一轮才能升级。
            (info['p1']! as Map)['equipments']!['amulet'] = weapon(
              '130010001',
              level: 1,
              entityId: 'c1',
            );
            return <String, Object?>{'code': 200};
          }
          if (route == kMagicGrowUpgradeRoute) {
            return <String, Object?>{
              'code': 200,
              'magicWeapon': weapon('130010001', level: 2, entityId: 'c1'),
            };
          }
          return <String, Object?>{'code': 200};
        },
      );
      final result = await runMagicGrow(
        _taskCtx(
          daily: daily(info: info),
          server: server,
          info: info,
          cfg: const <String, Object?>{
            'scope': kMagicScopePick,
            'lists': <String, Object?>{
              'series': <String>['130010001'],
            },
            'steps': <String, Object?>{'compose': true, 'rune': false},
          },
          bagCount: (id) => switch (id) {
            '101301004' => 2,
            '101301001' => 1,
            _ => 0,
          },
        ),
      );

      expect(result.ok, isTrue);
      expect(server.calls.length, 3);
      expect(server.calls[0].route, kMagicGrowComposeRoute);
      expect(server.calls[0].body, <String, Object?>{
        'magicWeaponId': '130010001',
        'index': 0,
      });
      expect(server.calls[1].route, kMagicGrowWearRoute);
      expect(server.calls[1].body, <String, Object?>{
        'entityId': 'c1',
        'type': 'amulet',
        'index': 0,
      });
      expect(server.calls.last.route, kMagicGrowUpgradeRoute);
      expect(server.calls.last.body, <String, Object?>{'entityId': 'c1'});
      expect(result.message, contains('合成 1次'));
      expect(result.message, contains('穿戴 1次'));
      expect(result.message, contains('升级 1次'));
    });

    test('合成任务单独跑：只合成，不顺手穿戴（2026-11-18 用户拍板）', () async {
      final info = infoWith();
      final server = _FakeServer(
        onCall: (route, body) {
          if (route == kMagicGrowComposeRoute) {
            return <String, Object?>{
              'code': 200,
              'give': <Object?>[
                <String, Object?>{
                  'type': 'amulet',
                  'data': weapon('130010001', level: 1, entityId: 'c1'),
                },
              ],
            };
          }
          return <String, Object?>{'code': 200};
        },
      );
      final result = await const MagicComposeTask().run(
        _taskCtx(
          daily: daily(info: info),
          server: server,
          info: info,
          cfg: const <String, Object?>{'series': 1},
          bagCount: (id) => switch (id) {
            '101301004' => 2,
            _ => 0,
          },
        ),
      );

      expect(result.ok, isTrue, reason: result.message);
      expect(server.calls.map((c) => c.route), <String>[
        kMagicGrowComposeRoute,
      ], reason: '合成只管合；穿戴是单独一条任务');
    });

    test('已拥有 level < 上限 → 连续升级到上限', () async {
      var level = 1;
      final server = _FakeServer(
        onCall: (route, body) {
          if (route == kMagicGrowUpgradeRoute) {
            level++;
            return <String, Object?>{
              'code': 200,
              'magicWeapon': weapon('130030002', level: level, entityId: 'a3'),
            };
          }
          return <String, Object?>{'code': 200};
        },
      );
      final info = infoWith(p1: weapon('130030002', level: 1, entityId: 'a3'));
      final result = await runMagicGrow(
        _taskCtx(
          daily: daily(info: info),
          server: server,
          info: info,
          cfg: const <String, Object?>{
            'scope': kMagicScopePick,
            'lists': <String, Object?>{
              'series': <String>['130030001'],
            },
            'steps': <String, Object?>{'compose': true, 'rune': false},
          },
          bagCount: (id) => id == '101301001' ? 9 : 0,
        ),
      );

      expect(result.ok, isTrue);
      expect(server.calls.length, 9);
      expect(
        server.calls.every((c) => c.route == kMagicGrowUpgradeRoute),
        isTrue,
      );
      expect(result.message, contains('升级 9次'));
    });

    test('到 levelMax → 进阶，进阶后继续升级', () async {
      final server = _FakeServer(
        onCall: (route, body) {
          if (route == kMagicGrowAdvanceRoute) {
            return <String, Object?>{
              'code': 200,
              'magicWeapon': weapon('130010002', level: 1, entityId: 'a1'),
            };
          }
          if (route == kMagicGrowUpgradeRoute) {
            return <String, Object?>{
              'code': 200,
              'magicWeapon': weapon('130010002', level: 2, entityId: 'a1'),
            };
          }
          return <String, Object?>{'code': 200};
        },
      );
      final info = infoWith(p1: weapon('130010001', level: 10, entityId: 'a1'));
      final result = await runMagicGrow(
        _taskCtx(
          daily: daily(info: info),
          server: server,
          info: info,
          cfg: const <String, Object?>{
            'scope': kMagicScopePick,
            'lists': <String, Object?>{
              'series': <String>['130010001'],
            },
            'steps': <String, Object?>{'compose': true, 'rune': false},
          },
          bagCount: (id) => switch (id) {
            '101301002' => 3,
            '101301003' => 1,
            _ => 0,
          },
        ),
      );

      expect(result.ok, isTrue);
      expect(server.calls.length, 2);
      expect(server.calls.first.route, kMagicGrowAdvanceRoute);
      expect(server.calls.first.body, <String, Object?>{'entityId': 'a1'});
      expect(server.calls.last.route, kMagicGrowUpgradeRoute);
      expect(server.calls.last.body, <String, Object?>{'entityId': 'a1'});
      expect(result.message, contains('进阶 1次'));
      expect(result.message, contains('升级 1次'));
    });

    test('材料不足 / 换不到 → 停在对应步骤，不发包', () async {
      // 合成步：未拥有、合成材料 0。
      final composeServer = _FakeServer();
      final empty = infoWith();
      final composeResult = await runMagicGrow(
        _taskCtx(
          daily: daily(info: empty),
          server: composeServer,
          info: empty,
          cfg: const <String, Object?>{
            'scope': kMagicScopePick,
            'lists': <String, Object?>{
              'series': <String>['130010001'],
            },
            'steps': <String, Object?>{'compose': true, 'rune': false},
          },
          bagCount: (_) => 0,
        ),
      );
      expect(composeServer.calls, isEmpty);
      expect(composeResult.message, contains('合成「两仪伞」材料不足'));

      // 升级步：已拥有、当前等级材料 0。
      final upgradeServer = _FakeServer();
      final upgradeInfo = infoWith(
        p1: weapon('130030002', level: 1, entityId: 'a3'),
      );
      final upgradeResult = await runMagicGrow(
        _taskCtx(
          daily: daily(info: upgradeInfo),
          server: upgradeServer,
          info: upgradeInfo,
          cfg: const <String, Object?>{
            'scope': kMagicScopePick,
            'lists': <String, Object?>{
              'series': <String>['130030001'],
            },
            'steps': <String, Object?>{'compose': true, 'rune': false},
          },
          bagCount: (_) => 0,
        ),
      );
      expect(upgradeServer.calls, isEmpty);
      expect(upgradeResult.message, contains('升级「玉净瓶」材料不足'));

      // 进阶步：满级但进阶材料 0。
      final advanceServer = _FakeServer();
      final advanceInfo = infoWith(
        p1: weapon('130010001', level: 10, entityId: 'a1'),
      );
      final advanceResult = await runMagicGrow(
        _taskCtx(
          daily: daily(info: advanceInfo),
          server: advanceServer,
          info: advanceInfo,
          cfg: const <String, Object?>{
            'scope': kMagicScopePick,
            'lists': <String, Object?>{
              'series': <String>['130010001'],
            },
            'steps': <String, Object?>{'compose': true, 'rune': false},
          },
          bagCount: (_) => 0,
        ),
      );
      expect(advanceServer.calls, isEmpty);
      expect(advanceResult.message, contains('进阶「两仪伞」材料不足'));

      // 勾了高换低但换不到（没有更高阶段同类材料）→ 也停住，不发兑换 / 升级包。
      final exchangeMissServer = _FakeServer();
      final exchangeMissInfo = infoWith(
        p1: weapon('130030002', level: 1, entityId: 'a3'),
      );
      final exchangeMissResult = await runMagicGrow(
        _taskCtx(
          daily: daily(info: exchangeMissInfo),
          server: exchangeMissServer,
          info: exchangeMissInfo,
          cfg: const <String, Object?>{
            'scope': kMagicScopePick,
            'lists': <String, Object?>{
              'series': <String>['130030001'],
            },
            'steps': <String, Object?>{'compose': true, 'rune': false},
            'options': <String, Object?>{'exchangeDown': true},
          },
          bagCount: (_) => 0,
        ),
      );
      expect(exchangeMissServer.calls, isEmpty);
      expect(exchangeMissResult.message, contains('升级「玉净瓶」材料不足'));
    });

    test('高换低只换物品：能换就换，灵魂不足不换', () async {
      // 物品不足、有更高阶段同类材料 → 先兑换再升级。
      final exchangeServer = _FakeServer(
        onCall: (route, body) {
          if (route == kMagicGrowUpgradeRoute) {
            return <String, Object?>{
              'code': 200,
              'magicWeapon': weapon('130040001', level: 2, entityId: 'a4'),
            };
          }
          return <String, Object?>{'code': 200};
        },
      );
      final exchangeInfo = infoWith(
        p1: weapon('130040001', level: 1, entityId: 'a4'),
      );
      final exchangeResult = await runMagicGrow(
        _taskCtx(
          daily: daily(info: exchangeInfo),
          server: exchangeServer,
          info: exchangeInfo,
          cfg: const <String, Object?>{
            'scope': kMagicScopePick,
            'lists': <String, Object?>{
              'series': <String>['130040001'],
            },
            'steps': <String, Object?>{'compose': true, 'rune': false},
            'options': <String, Object?>{'exchangeDown': true},
          },
          bagCount: (id) => switch (id) {
            '101301010' => 1,
            _ => 0,
          },
        ),
      );
      expect(exchangeServer.calls.length, 2);
      expect(exchangeServer.calls.first.route, kMagicGrowExchangeRoute);
      expect(exchangeServer.calls.first.body, <String, Object?>{
        'tId': 101301001,
        'sId': 101301010,
        'num': 1,
      });
      expect(exchangeServer.calls.last.route, kMagicGrowUpgradeRoute);
      expect(exchangeResult.message, contains('换材料 1个'));

      // 灵魂不足：即使有更高阶段物品也不兑换，直接停。
      final spiritServer = _FakeServer();
      final spiritInfo = infoWith(
        p1: weapon('130020001', level: 1, entityId: 'a2'),
        spirit: 0,
      );
      final spiritResult = await runMagicGrow(
        _taskCtx(
          daily: daily(info: spiritInfo, spirit: 0),
          server: spiritServer,
          info: spiritInfo,
          cfg: const <String, Object?>{
            'scope': kMagicScopePick,
            'lists': <String, Object?>{
              'series': <String>['130020001'],
            },
            'steps': <String, Object?>{'compose': true, 'rune': false},
            'options': <String, Object?>{'exchangeDown': true},
          },
          bagCount: (id) => switch (id) {
            '101301010' => 5,
            _ => 0,
          },
        ),
      );
      expect(spiritServer.calls, isEmpty);
      expect(spiritResult.message, contains('升级「桃木剑」材料不足'));
    });

    test('选中系列过滤：只操作勾选的系列', () async {
      final server = _FakeServer(
        onCall: (route, body) {
          if (route == kMagicGrowComposeRoute) {
            return <String, Object?>{
              'code': 200,
              'give': <Object?>[
                <String, Object?>{
                  'type': 'amulet',
                  'data': weapon('130020001', level: 1, entityId: 'c2'),
                },
              ],
            };
          }
          return <String, Object?>{'code': 200};
        },
      );
      final info = infoWith(spirit: 0);
      final result = await runMagicGrow(
        _taskCtx(
          daily: daily(info: info, spirit: 0),
          server: server,
          info: info,
          cfg: const <String, Object?>{
            'scope': kMagicScopePick,
            'lists': <String, Object?>{
              'series': <String>['130020001'],
            },
            'steps': <String, Object?>{'compose': true, 'rune': false},
          },
          bagCount: (id) => switch (id) {
            '101301009' => 2,
            _ => 0,
          },
        ),
      );

      expect(result.ok, isTrue);
      // 合成后接着穿戴（新流程：解锁→穿戴→升级→进阶）；只操作选中的系列。
      expect(server.calls.length, 2);
      expect(server.calls.first.route, kMagicGrowComposeRoute);
      expect(server.calls.first.body, <String, Object?>{
        'magicWeaponId': '130020001',
        'index': 0,
      });
      expect(server.calls.last.route, kMagicGrowWearRoute);
      expect(server.calls.last.body, <String, Object?>{
        'entityId': 'c2',
        'type': 'amulet',
        'index': 0,
      });
    });
  });

  group('法宝穿戴独立于养成等级', () {
    test('满阶背包法宝仍可穿戴，仅提交一次且核对角色槽', () async {
      final target = weapon('130030002', level: 10, entityId: 'bag-max');
      final info = infoWith(bag: [target]);
      final server = _FakeServer(
        onCall: (route, body) {
          if (route == kMagicGrowWearRoute) {
            ((info['p1'] as Map)['equipments'] as Map)['amulet'] = target;
          }
          return {'code': 200};
        },
      );
      final result = await const MagicWearTask().run(
        _taskCtx(
          daily: daily(info: info),
          server: server,
          info: info,
          cfg: {'series': 3},
          bagCount: (_) => 0,
        ),
      );
      expect(result.ok, isTrue, reason: result.message);
      expect(server.calls, hasLength(1));
      expect(server.calls.single.route, kMagicGrowWearRoute);
      expect(server.calls.single.body, {
        'entityId': 'bag-max',
        'type': 'amulet',
        'index': 0,
      });
    });

    test('已穿戴的满阶法宝如实提示，不重复提交', () async {
      final info = infoWith(p1: weapon('130030002', level: 10));
      final server = _FakeServer();
      final result = await const MagicWearTask().run(
        _taskCtx(
          daily: daily(info: info),
          server: server,
          info: info,
          cfg: {'series': 3},
          bagCount: (_) => 0,
        ),
      );
      expect(result.message, contains('已穿戴'));
      expect(server.calls, isEmpty);
    });

    test('满阶法宝待穿戴时可执行，不因满阶标为完成', () {
      final ctx = daily(info: infoWith(bag: [weapon('130030002', level: 10)]));
      final outcome = MagicWearRule().gate(
        ctx,
        DailyTaskInfo.fromTaskInfo(const MagicWearTask().info),
      )!;
      expect(outcome.verdict, Verdict.pass);
    });
  });

  group('可执行性规则（一步一条 · 只读存档）', () {
    final compose = MagicComposeRule();
    final levelup = MagicLevelupRule();
    final composeInfo = DailyTaskInfo.fromTaskInfo(MagicComposeTask().info);
    final levelInfo = DailyTaskInfo.fromTaskInfo(MagicLevelupTask().info);

    int? composeBag(String id) => switch (id) {
      '101301004' => 2,
      '101301009' => 2,
      '101301013' => 2,
      '101301014' => 2,
      _ => 0,
    };

    test('表缺 → 判不了（unknown），不是"能跑"也不是"不行"', () {
      final o = compose.gate(daily(available: false), composeInfo)!;
      expect(o.verdict, Verdict.unknown);
      expect(o.reason, isNotEmpty);
    });

    test('有没拥有的系列且材料够 → 可执行；配置怎么给，四态都不变', () {
      final bare = compose.gate(daily(bagCount: composeBag), composeInfo)!;
      final withCfg = compose.gate(
        daily(
          bagCount: composeBag,
          cfg: const <String, Object?>{
            'scope': kMagicScopeAll,
            'steps': <String, Object?>{'compose': false},
          },
        ),
        composeInfo,
      )!;
      expect(bare.verdict, Verdict.pass);
      // **四态与配置无关**（用户 2026-11-07 拍板）：配置只能改变 run 做什么。
      expect(withCfg.verdict, bare.verdict);
      expect(withCfg.suffix, bare.suffix);
    });

    test('材料不够 → 不可执行 · 材料不足', () {
      final o = compose.gate(daily(bagCount: (_) => 0), composeInfo)!;
      expect(o.verdict, Verdict.block);
      expect(o.reason, '材料不足');
    });

    test('全部满阶 → 已完成', () {
      final info = infoWith(
        p1: weapon('130010003', level: 10, entityId: 'a1'),
        p2: weapon('130020002', level: 10, entityId: 'a2'),
        bag: <Map<String, Object?>>[
          weapon('130030002', level: 10, entityId: 'a3'),
          weapon('130040001', level: 10, entityId: 'a4'),
        ],
      );
      final o = compose.gate(daily(info: info), composeInfo)!;
      expect(o.verdict, Verdict.done);
    });

    test('系列在升级状态 → 升级进阶任务可执行；没法宝时不可执行', () {
      final info = infoWith(p1: weapon('130010001', level: 1, entityId: 'a1'));
      final o = levelup.gate(daily(info: info, bagCount: (_) => 9), levelInfo)!;
      expect(o.verdict, Verdict.pass);
      expect(o.suffix, contains('可升级'));

      final bare = levelup.gate(daily(), levelInfo)!;
      expect(bare.verdict, Verdict.block);
      expect(bare.reason, '法宝还没合成');
    });
  });

  group('符魂：只服务当前法宝 + 按类别选魂', () {
    Map<String, Object?> rune(
      String entityId,
      int part,
      String attr,
      int value,
    ) => <String, Object?>{
      'type': 'rune',
      'entityId': entityId,
      'id': 'rune_$entityId',
      'part': part,
      attr: value,
    };

    test('每个孔只收同类符魂；最高战力优先，可从别的法宝拆', () async {
      final r0low = rune('r0low', 0, 'hit', 10);
      final r0high = rune('r0high', 0, 'hit', 50);
      final r1 = rune('r1', 1, 'critical', 20);
      final r2bag = rune('r2bag', 2, 'lucky', 10);
      final r2w2 = rune('r2w2', 2, 'lucky', 200);
      final runeById = <String, Map<String, Object?>>{
        for (final r in <Map<String, Object?>>[r0low, r0high, r1, r2bag, r2w2])
          '${r['entityId']}': r,
      };

      final w1 = <String, Object?>{
        'entityId': 'w1',
        'id': '130010001',
        'level': 1,
        'series': 1,
        'name': '两仪伞',
        'inlay': <String, Object?>{},
      };
      final w2 = <String, Object?>{
        'entityId': 'w2',
        'id': '130020001',
        'level': 1,
        'series': 2,
        'name': '桃木剑',
        'inlay': <String, Object?>{'2': r2w2},
      };
      final info = <String, Object?>{
        'spirit': 999,
        'p1': <String, Object?>{
          'equipments': <String, Object?>{'amulet': w1},
        },
        'p2': <String, Object?>{
          'equipments': <String, Object?>{'amulet': w2},
        },
        'bag': <String, Object?>{
          'magicWeapon': <String, Object?>{},
          'rune': <String, Object?>{
            'r0low': r0low,
            'r0high': r0high,
            'r1': r1,
            'r2bag': r2bag,
          },
        },
      };

      Map<String, Object?> weaponOf(String entityId) =>
          entityId == 'w1' ? w1 : w2;

      void removeRune(String entityId) {
        final bagRune = (info['bag']! as Map)['rune']! as Map;
        bagRune.removeWhere(
          (_, v) => v is Map && '${v['entityId']}' == entityId,
        );
        for (final w in <Map<String, Object?>>[w1, w2]) {
          (w['inlay']! as Map).removeWhere(
            (_, v) => v is Map && '${v['entityId']}' == entityId,
          );
        }
      }

      final server = _FakeServer(
        onCall: (route, body) {
          final b = body! as Map;
          if (route == kMagicGrowInlayRoute) {
            final runeId = '${b['runeEntityId']}';
            removeRune(runeId);
            final target = weaponOf('${b['entityId']}');
            (target['inlay']! as Map)['${b['i']}'] = runeById[runeId];
          } else if (route == kMagicGrowUninlayRoute) {
            final target = weaponOf('${b['entityId']}');
            (target['inlay']! as Map).remove('${b['i']}');
          }
          return <String, Object?>{'code': 200};
        },
      );

      final result = await const MagicRuneTask().run(
        _taskCtx(
          daily: daily(info: info),
          server: server,
          info: info,
          cfg: const <String, Object?>{},
          bagCount: (_) => 0,
        ),
      );

      expect(result.ok, isTrue);
      expect(result.message, contains('符魂 3个'));
      expect(server.calls.map((c) => c.route).toList(), <String>[
        kMagicGrowInlayRoute,
        kMagicGrowInlayRoute,
        kMagicGrowUninlayRoute,
        kMagicGrowInlayRoute,
      ]);
      // 孔 0 装同类里战力最高的（不是类别 1/2 的符魂）。
      expect(server.calls[0].body, <String, Object?>{
        'entityId': 'w1',
        'runeEntityId': 'r0high',
        'i': 0,
      });
      // 孔 2 从 p2 的法宝上拆下来再装。
      expect(server.calls[2].body, <String, Object?>{'entityId': 'w2', 'i': 2});
      expect(server.calls[3].body, <String, Object?>{
        'entityId': 'w1',
        'runeEntityId': 'r2w2',
        'i': 2,
      });
    });

    test('没穿戴法宝 → 直接提示，不发包', () async {
      final info = infoWith();
      final server = _FakeServer();
      final result = await const MagicRuneTask().run(
        _taskCtx(
          daily: daily(info: info),
          server: server,
          info: info,
          cfg: const <String, Object?>{},
          bagCount: (_) => 0,
        ),
      );
      expect(result.ok, isTrue);
      expect(result.message, contains('还没有穿戴法宝'));
      expect(server.calls, isEmpty);
    });
  });
}

TaskContext _taskCtx({
  required DailyContext daily,
  required _FakeServer server,
  required Object? info,
  required Map<String, Object?> cfg,
  required int? Function(String itemId) bagCount,
}) => TaskContext(
  onRequest: server.call,
  log: Logger()..minLevel = LogLevel.error,
  daily: daily,
  tables: (table) => switch (table) {
    'Magicweapon' => daily.tables?.call('Magicweapon'),
    'MagicweaponLev' => daily.tables?.call('MagicweaponLev'),
    'MagicweaponAdvance' => daily.tables?.call('MagicweaponAdvance'),
    'PropExchange' => daily.tables?.call('PropExchange'),
    _ => null,
  },
  bagCount: bagCount,
  saveInfo: () => info,
  params: <String, Object?>{'cfg': cfg},
);

class _FakeServer {
  _FakeServer({this.onCall});

  final List<({String route, Object? body})> calls =
      <({String route, Object? body})>[];
  final Object? Function(String route, Object? body)? onCall;

  Future<Object?> call(String route, Object? body) async {
    calls.add((route: route, body: body));
    return onCall?.call(route, body) ?? <String, Object?>{'code': 200};
  }
}
