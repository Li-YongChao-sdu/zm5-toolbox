import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/core/logger.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/domain/dungeon_bag.dart' show BagCells;
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/tasks/demon_tower.dart';
import 'package:zm5/tasks/service/rules/demon_tower.dart';
import 'package:zm5/tasks/task.dart';
import 'package:zm5/ui/widgets/zm5_dropdown.dart';

/// 镇妖塔：一轮 5 图 / 轮数 / 模式时长 / 六面。
void main() {
  Object? Function(String) tables() => (t) => switch (t) {
        'DemonTowerChallenge' => <String, Object?>{
            '1': <String, Object?>{
              'id': 1,
              'needPower': 200000,
              'towerId_0': '100001,200001,300001,500001',
              'towerId_4': 800001,
              // 一轮 5 座 × 2 根 = 10 格；轮边界闸要用。
              'towerDropId': '9001,9001,9001,9001,9001',
            },
            '2': <String, Object?>{
              'id': 2,
              'needPower': 300000,
              'towerId_0': '100001,200001,300001,500001',
              'towerId_4': 800001,
            },
            '3': <String, Object?>{
              'id': 3,
              'needPower': 400000,
              'towerId_0': '100001,200001,300001,500001',
              'towerId_4': 800001,
            },
          },
        'DungeonTower' => <String, Object?>{
            '100001': <String, Object?>{
              'id': 100001,
              'dungeonID': 1000101,
              'countdown': 60,
              'mode': '生存战',
            },
            '200001': <String, Object?>{
              'id': 200001,
              'dungeonID': 1000201,
              'countdown': 55,
              'mode': '限时战',
            },
            '200003': <String, Object?>{
              'id': 200003,
              'dungeonID': 1000203,
              'countdown': 55,
              'mode': '限时战',
            },
            '300001': <String, Object?>{
              'id': 300001,
              'dungeonID': 1000301,
              'countdown': 50,
              'mode': '追击战',
            },
            '500001': <String, Object?>{
              'id': 500001,
              'dungeonID': 1000501,
              'countdown': 30,
              'mode': '守卫战',
            },
            '800001': <String, Object?>{
              'id': 800001,
              'dungeonID': 1000801,
              'countdown': 90,
              'mode': '妖王战',
            },
          },
        'DemonTowerBoss' => <String, Object?>{
            'towerIds': <Object?>[100001, 200003, 800001],
          },
        'Drop' => <String, Object?>{
            '9001': <String, Object?>{
              'id': 9001,
              'runeId': '900501',
              'runeMaxNum': 2,
            },
          },
        // 进度行要写地图名（`Dungeon.name`）；只给两张，剩下的故意查不到，
        // 用来钉「查不到就退回 `塔 <tid>`」。
        'Dungeon' => <String, Object?>{
            '1000101': <String, Object?>{'id': 1000101, 'name': '雷-机关-40'},
            '1000801': <String, Object?>{'id': 1000801, 'name': '妖王殿'},
          },
        'Common' => <String, Object?>{
            '1': <String, Object?>{'demonTowerChallengeNumMax': 5},
          },
        _ => null,
      };

  DailyContext ctx({
    int power = 300000,
    int count = 5,
    int? Function(String)? bagCount,
    Object? demonTower = const <String, Object?>{
      'count': 5,
      'cur': <String, Object?>{'layer': 1, 'index': -1},
      'bestRecord': <String, Object?>{'layer': 1, 'index': -1},
    },
  }) =>
      DailyContext(
        slot: SlotInfo(index: 0, roleLevel: 100),
        serverTime: DateTime(2026, 10, 18),
        catalog: FunctionOpenCatalog(),
        questMap: const {},
        passedLevels: const {},
        monthCardData: null,
        liveness: 0,
        power: power,
        demonTowerCount: count,
        demonTower: demonTower,
        tables: tables(),
        bagCount: bagCount,
      );

  final info = DailyTaskInfo.fromTaskInfo(
    const DemonTowerTask().info,
    rules: const <String>['demonTower'],
  );

  // 一轮固定 5 张；测试里用 5 个不同模式覆盖时长规则。
  const towerIds = <Object?>[100001, 200003, 300001, 500001, 800001];

  group('配置读取', () {
    test('当前层 / 战力门槛 / 每座塔倒计时 / 模式', () {
      expect(demonTowerLayerOf(ctx().demonTower), 1);
      expect(demonTowerLayerOf(null), 0);
      expect(demonTowerLayerOf(const <String, Object?>{}), 0);
      expect(demonTowerNeedPower(tables(), 1), 200000);
      expect(demonTowerNeedPower(tables(), 9), 0);
      expect(demonTowerCountdownOf(tables(), 200001), 55);
      expect(demonTowerCountdownOf(tables(), 999999), 0);
      expect(demonTowerModeOf(tables(), 200001), '限时战');
      expect(demonTowerDungeonIdOf(tables(), 800001), 1000801);
      expect(demonTowerPossibleTowerIds(tables(), 1),
          <Object?>[100001, 200001, 300001, 500001, 800001]);
      expect(demonTowerBossIds(tables()), <int>{100001, 200003, 800001});
      expect(
        demonTowerConsumptionTargets(tables(), 1).map((t) => t.key),
        containsAll(<String>['100001', '200001', '300001', '500001', '800001']),
      );
    });

    test('目标层 = 战力够 ∩ 已解锁 里的最高层（2026-11-08 真服更正）', () {
      // 服务端 `switchToLayer` 卡「不能大于历史最高层」，回
      // `500 无法切换到该层,大于历史最高层`。11-07 只按战力选层是错的。
      const low = <String, Object?>{
        'count': 5,
        'cur': <String, Object?>{'layer': 1, 'index': -1},
        'bestRecord': <String, Object?>{'layer': 1, 'index': -1},
      };
      const high = <String, Object?>{
        'count': 5,
        'cur': <String, Object?>{'layer': 3, 'index': 4},
        'bestRecord': <String, Object?>{'layer': 3, 'index': 4},
      };
      expect(demonTowerTargetLayer(tables(), 900000, low), 1,
          reason: '战力够第 3 层也只发已解锁的第 1 层');
      expect(demonTowerTargetLayer(tables(), 500000, high), 3);
      expect(demonTowerTargetLayer(tables(), 300000, high), 2,
          reason: '解锁到 3 层但战力只够 2 层 → 取 2');
      expect(demonTowerTargetLayer(tables(), 150000, high), 0);
      expect(demonTowerAllowedLayers(tables(), 900000, high), <int>[1, 2, 3]);
      expect(demonTowerAllowedLayers(tables(), 300000, low), <int>[1]);
      expect(demonTowerLowestNeedPower(tables()), 200000);
    });

    test('一趟内逐层往上爬：通关一局 +1，到战力天花板就一直刷', () {
      // 用户 2026-11-08 的例子：1 层 20w、2 层 30w、3 层 40w；账号 35w 战力、
      // 从没打过塔（只解锁 1 层）、剩 5 次 → 正确行为是 1,2,2,2,2。
      const fresh = <String, Object?>{
        'count': 5,
        'cur': <String, Object?>{'layer': 1, 'index': -1},
        'bestRecord': <String, Object?>{'layer': 1, 'index': -1},
      };
      const power = 350000;
      expect(demonTowerPowerCapLayer(tables(), power), 2);
      expect(demonTowerTargetLayer(tables(), power, fresh), 1);
      expect(
        <int>[
          for (var done = 0; done < 5; done++)
            demonTowerLayerForRound(tables(), power, fresh, done),
        ],
        <int>[1, 2, 2, 2, 2],
        reason: '第 1 局打 1 层通关 → 解锁 2 层；2 层是战力上限，之后一直刷 2 层',
      );
      expect(demonTowerPlannedLayers(tables(), power, fresh), <int>[1, 2]);
      // 已到顶的号（解锁 3 层 + 战力够 3 层）不爬，全程 3 层。
      const top = <String, Object?>{
        'cur': <String, Object?>{'layer': 3, 'index': 4},
        'bestRecord': <String, Object?>{'layer': 3, 'index': 4},
      };
      expect(demonTowerLayerForRound(tables(), 900000, top, 0), 3);
      expect(demonTowerLayerForRound(tables(), 900000, top, 4), 3);
      // 运行期上限下调（切下一层被拒）→ 之后一直刷退回的那一层。
      expect(demonTowerLayerForRound(tables(), power, fresh, 3, cap: 1), 1);
    });

    test('历史最高层：cur / bestRecord 取大，读不到按 1', () {
      expect(demonTowerMaxUnlockedLayer(null), 1);
      expect(demonTowerMaxUnlockedLayer(const <String, Object?>{}), 1);
      expect(
        demonTowerMaxUnlockedLayer(const <String, Object?>{
          'cur': <String, Object?>{'layer': 2},
          'bestRecord': <String, Object?>{'layer': 3},
        }),
        3,
      );
      expect(
        demonTowerMaxUnlockedLayer(const <String, Object?>{
          'cur': <String, Object?>{'layer': 5},
        }),
        5,
      );
    });

    test('参数：次数 / 四项模式时间 / 刷图间隔；没有旧的 clearSec', () {
      final ps = demonTowerParams(ctx(power: 300000));
      // 2026-11-07 用户拍板：取消层数选择；层号由程序自动定（起始层 → 逐局往上爬）。
      expect(ps.map((p) => p.key), isNot(contains('layer')));
      // 次数文案与其它打图任务统一为「次数」（用户 2026-11-12）。
      expect(ps.firstWhere((p) => p.key == 'times').label, '次数');
      final limited = ps.firstWhere((p) => p.key == 'limitedSec');
      final chase = ps.firstWhere((p) => p.key == 'chaseSec');
      final mirror = ps.firstWhere((p) => p.key == 'mirrorSec');
      final finalBoss = ps.firstWhere((p) => p.key == 'finalBossSec');
      expect(limited.label, '限时战时间');
      expect(chase.label, '追击战时间');
      expect(mirror.label, '镜像战时间');
      expect(finalBoss.label, '妖王战时间');
      expect(<Object?>[limited.def, chase.def, mirror.def, finalBoss.def],
          <Object?>[10, 10, 10, 20],
          reason: '限时/追击/镜像默认 10 秒，最终 boss 默认 20 秒');
      // 不再用 0 当「按房间倒计时」的哨兵，也不再有混用中间/最终 boss 的 bossSec。
      expect(<int>[limited.min, chase.min, mirror.min, finalBoss.min],
          <int>[1, 1, 1, 1]);
      expect(ps.map((p) => p.key), isNot(contains('bossSec')));
      final iv = ps.firstWhere((p) => p.key == 'intervalSec');
      expect(iv.label, '刷图间隔');
      expect(iv.def, 1);
      expect(ps.map((p) => p.key), isNot(contains('clearSec')));
      expect(ps.map((p) => p.key), isNot(contains('jitterSec')));
      // 法宝默认 1±0（用户 2026-10-23 拍板）；镇妖塔没有 Boss 卡次数项。
      expect(ps.firstWhere((p) => p.key == 'useMagicWeaponCnt').def, 1);
      expect(ps.firstWhere((p) => p.key == 'useMagicWeaponCntJitter').def, 0);
      expect(ps.map((p) => p.key), isNot(contains('useBossCardCnt')));
      expect(ps.map((p) => p.key), isNot(contains('useBossCardCntJitter')));
      // 道具消耗整行铺满，固定放高级区最后（与其它打图任务一致）。
      expect(ps.where((p) => p.advanced).last.key, 'consumptions');

      // 提示文案一律静态：不拼层号、不拼战力（账号数据只放「可执行」后缀）。
      final timesHint = ps.firstWhere((p) => p.key == 'times').hint;
      expect(timesHint, contains('固定打当前能挑战的最高层'));
      expect(timesHint, isNot(contains('第')));
      expect(
        demonTowerParams(ctx(power: 0))
            .firstWhere((p) => p.key == 'times')
            .hint,
        timesHint,
        reason: '换存档 / 战力不足，提示文案也不该变',
      );
    });

    test('道具候选始终保留还魂丹（复活线，不看道具栏）', () {
      const revive = '101001001';
      int? bag(String id) => id == revive ? 3 : 0;
      final normal = ctx(bagCount: bag);
      expect(demonTowerConsumableOptions(normal), contains(revive));
      // 目标层暂时算不出来（战力不足）也不能把通用复活药藏掉。
      final noLayer = ctx(power: 0, bagCount: bag);
      expect(demonTowerConsumableOptions(noLayer), contains(revive));
    });

    test('模式时长：限时/追击/镜像/妖王各用各的；生存/机关/守卫用倒计时', () {
      final p = <String, Object?>{
        'limitedSec': 7,
        'chaseSec': 9,
        'mirrorSec': 11,
        'finalBossSec': 8,
      };
      // 200001 / 200003 都是限时战（中间 boss）→ 都吃 limitedSec。
      expect(
          demonTowerStageSeconds(p,
              tables: tables(), towerId: 200001, mode: '限时战'),
          7);
      expect(
          demonTowerStageSeconds(p,
              tables: tables(), towerId: 200003, mode: '限时战'),
          7,
          reason: '中间 boss 不再单独吃掉最终 boss 的时间');
      expect(
          demonTowerStageSeconds(p,
              tables: tables(), towerId: 300001, mode: '追击战'),
          9);
      expect(
          demonTowerStageSeconds(p,
              tables: tables(), towerId: 700001, mode: '镜像战'),
          11);
      // 最终 boss 单独一项：不受 limited/chase/mirror 影响。
      expect(
          demonTowerStageSeconds(p,
              tables: tables(), towerId: 800001, mode: '妖王战'),
          8);
      // 倒计时走完才算赢的三类：一律用表里的 countdown。
      expect(
          demonTowerStageSeconds(p,
              tables: tables(), towerId: 100001, mode: '生存战'),
          60);
      expect(
          demonTowerStageSeconds(p,
              tables: tables(), towerId: 300001, mode: '机关战'),
          50);
      expect(
          demonTowerStageSeconds(p,
              tables: tables(), towerId: 500001, mode: '守卫战'),
          30);
    });

    test('四项时间缺省或旧方案里的 0 → 用默认 10/10/10/20，不回落到倒计时', () {
      for (final p in <Map<String, Object?>>[
        const <String, Object?>{},
        const <String, Object?>{
          'limitedSec': 0,
          'chaseSec': 0,
          'mirrorSec': 0,
          'finalBossSec': 0,
        },
      ]) {
        expect(
            demonTowerStageSeconds(p,
                tables: tables(), towerId: 200001, mode: '限时战'),
            10);
        expect(
            demonTowerStageSeconds(p,
                tables: tables(), towerId: 300001, mode: '追击战'),
            10);
        expect(
            demonTowerStageSeconds(p,
                tables: tables(), towerId: 700001, mode: '镜像战'),
            10);
        expect(
            demonTowerStageSeconds(p,
                tables: tables(), towerId: 800001, mode: '妖王战'),
            20);
      }
    });
  });

  group('刷图行写明在打哪张图', () {
    test('demonTowerStageLabel：地图名 + 模式；地图名查不到退回「塔 id」', () {
      expect(demonTowerStageLabel(tables(), 100001), '雷-机关-40 生存战');
      // 300001 的 dungeonID 1000301 不在 Dungeon 表里 → 退回塔 id，别编名字。
      expect(demonTowerStageLabel(tables(), 300001), '塔 300001 追击战');
      expect(demonTowerStageLabel(tables(), 999999), '塔 999999');
    });

    test('demonTowerStagePhase：逐字拼「轮 · 座 · 阶段」，done 末尾补「完成」', () {
      expect(
        demonTowerStagePhase(
          roundIndex: 0,
          stageIndex: 1,
          stage: '雷-机关-40 生存战',
        ),
        '第 1 轮 · 第 2/5 座 · 雷-机关-40 生存战',
      );
      expect(
        demonTowerStagePhase(
          roundIndex: 0,
          stageIndex: 1,
          stage: '雷-机关-40 生存战',
          done: true,
        ),
        '第 1 轮 · 第 2/5 座 · 雷-机关-40 生存战 · 完成',
      );
    });

    test('下拉菜单宽度量最长文案：文案长 → 更宽，且夹在 [110, 屏宽*0.9]', () {
      final shortRows = zm5MenuWidth(
        const <String>['第 1 层'],
        fontSize: 13,
        screenWidth: 1400,
      );
      final longRows = zm5MenuWidth(
        const <String>['第 1 层', '第 3 层（需战力 40w）'],
        fontSize: 13,
        screenWidth: 1400,
      );
      expect(longRows, greaterThan(shortRows));
      expect(shortRows, greaterThanOrEqualTo(110));
      expect(
        zm5MenuWidth(
          <String>['第 1 层（需战力 1234.5w）' * 20],
          fontSize: 13,
          screenWidth: 500,
        ),
        450,
        reason: '超过屏宽 90% 时封顶，不许顶出屏幕',
      );
    });
  });

  group('六面（DemonTowerRule）', () {
    test('次数还有 + 战力够 → 可执行 · 后缀写实际会打的那层（简洁）', () {
      final rule = DemonTowerRule();
      final r = ctx(power: 300000);
      expect(rule.check(r, info), isNull);
      expect(rule.inlineDetail(r, info), '第 1 层 · 剩余 5 次',
          reason: '战力 30w 够第 2 层，但存档只解锁到第 1 层 → 后缀显示真实目标层');
      expect(rule.isCompleted(r, info), isFalse);
    });

    test('存档解锁到第 3 层 → 后缀跟着写第 3 层', () {
      final rule = DemonTowerRule();
      final r = ctx(
        power: 900000,
        demonTower: const <String, Object?>{
          'count': 5,
          'cur': <String, Object?>{'layer': 3, 'index': 4},
          'bestRecord': <String, Object?>{'layer': 3, 'index': 4},
        },
      );
      expect(rule.inlineDetail(r, info), '第 3 层 · 剩余 5 次');
    });

    test('战力不足 → 不可执行 ·「战力不足（需 20w）」', () {
      final rule = DemonTowerRule();
      expect(rule.check(ctx(power: 41525), info), '战力不足（需 20w）');
    });

    test('次数用尽 → 已完成', () {
      final rule = DemonTowerRule();
      expect(rule.isCompleted(ctx(count: 0), info), isTrue);
    });

    test('存档没有 demonTower → 不表态', () {
      final rule = DemonTowerRule();
      final r = ctx(demonTower: null, count: 0);
      expect(rule.check(r, info), isNull);
      expect(rule.isCompleted(r, info), isFalse);
      expect(rule.inlineDetail(r, info), isNull);
    });
  });

  group('执行（run）', () {
    test('每轮 5 张；两轮各 begin/end 5 次；每轮重新取一次塔', () async {
      final calls = <(String, Object?)>[];
      var switches = 0;
      final res = await const DemonTowerTask().run(TaskContext(
        onRequest: (route, body) async {
          calls.add((route, body));
          if (route.endsWith('switchToLayer')) {
            switches++;
            return <String, Object?>{
              'code': 200,
              'demonTower': <String, Object?>{
                // 第一轮开始剩 2 轮；第二轮开始只剩 1 轮 —— 不能因为 r>=count 提前停。
                'count': switches == 1 ? 2 : 1,
                'cur': <String, Object?>{
                  'layer': 1,
                  'towerIds': towerIds,
                },
              },
            };
          }
          return <String, Object?>{'code': 200};
        },
        sleep: (d) async {},
        log: Logger()..minLevel = LogLevel.error,
        tables: tables(),
        params: const <String, Object?>{'times': 2},
        daily: ctx(count: 2),
      ));
      expect(res.ok, isTrue);
      expect(res.message, contains('2/2 轮'));
      expect(res.message, contains('10 张'));
      expect(calls.where((c) => c.$1.endsWith('switchToLayer')), hasLength(2),
          reason: '每一轮都重新取，不沿用上一轮');
      expect(calls.where((c) => c.$1.endsWith('beginChallenge')),
          hasLength(10));
      expect(calls.where((c) => c.$1.endsWith('endChallenge')), hasLength(10));
      expect(calls.first.$1, endsWith('switchToLayer'));
      expect(calls.first.$2, <String, Object?>{'layer': 1},
          reason: '战力 30w 够第 2 层，但存档只解锁到第 1 层 → 只发第 1 层（不许跳层）');
    });

    test('出售弱符魂：每轮跑完卖背包里比法宝背包弱的，锁定的不动', () async {
      Map<String, Object?> rune(
        String entityId,
        String attr,
        int value, {
        int lock = 0,
      }) => <String, Object?>{
        'type': 'rune',
        'entityId': entityId,
        'id': 'rune_$entityId',
        'part': 0,
        attr: value,
        'lock': lock,
      };
      final info = <String, Object?>{
        'bag': <String, Object?>{
          'magicWeapon': <String, Object?>{
            'w1': <String, Object?>{
              'entityId': 'w1',
              'inlay': <String, Object?>{'0': rune('worn', 'hit', 100)},
            },
          },
          'rune': <String, Object?>{
            'weak': rune('weak', 'hit', 10),
            'locked': rune('locked', 'hit', 1, lock: 1),
            'strong': rune('strong', 'hit', 200),
          },
        },
      };
      final calls = <(String, Object?)>[];
      final res = await const DemonTowerTask().run(TaskContext(
        onRequest: (route, body) async {
          calls.add((route, body));
          if (route.endsWith('switchToLayer')) {
            return <String, Object?>{
              'code': 200,
              'demonTower': <String, Object?>{
                'count': 1,
                'cur': <String, Object?>{'layer': 1, 'towerIds': towerIds},
              },
            };
          }
          return <String, Object?>{'code': 200};
        },
        sleep: (d) async {},
        log: Logger()..minLevel = LogLevel.error,
        tables: tables(),
        params: const <String, Object?>{'times': 1, 'sellLowRunes': true},
        daily: ctx(count: 1),
        saveInfo: () => info,
      ));
      expect(res.ok, isTrue);
      expect(res.message, contains('清理符魂 1 个'));
      final sells = calls
          .where((c) => c.$1 == 'scene.itemHandler.sellObject')
          .map((c) => c.$2)
          .toList();
      expect(sells, <Object?>[
        <String, Object?>{'count': 1, 'type': 'rune', 'id': 'weak'},
      ]);
    });

    test('开打前符文背包差 1 格：先卖弱符魂再进本，不再整轮跳过', () async {
      Map<String, Object?> rune(String entityId, String attr, int value) =>
          <String, Object?>{
            'type': 'rune',
            'entityId': entityId,
            'id': 'rune_$entityId',
            'part': 0,
            attr: value,
            'lock': 0,
          };
      final info = <String, Object?>{
        'bag': <String, Object?>{
          'magicWeapon': <String, Object?>{
            'w1': <String, Object?>{
              'entityId': 'w1',
              'inlay': <String, Object?>{'0': rune('worn', 'hit', 100)},
            },
          },
          'rune': <String, Object?>{
            'weak': rune('weak', 'hit', 10),
            'strong': rune('strong', 'hit', 200),
          },
        },
      };
      final calls = <(String, Object?)>[];
      final res = await const DemonTowerTask().run(TaskContext(
        onRequest: (route, body) async {
          calls.add((route, body));
          if (route == 'scene.itemHandler.sellObject') {
            // 模拟线路上的镜像增量：卖掉的弱符魂从背包里消失。
            ((info['bag'] as Map)['rune'] as Map).remove('weak');
            return <String, Object?>{
              'code': 200,
              'type': 'rune',
              'id': 'weak',
            };
          }
          if (route.endsWith('switchToLayer')) {
            return <String, Object?>{
              'code': 200,
              'demonTower': <String, Object?>{
                'count': 1,
                'cur': <String, Object?>{'layer': 1, 'towerIds': towerIds},
              },
            };
          }
          return <String, Object?>{'code': 200};
        },
        sleep: (d) async {},
        log: Logger()..minLevel = LogLevel.error,
        tables: tables(),
        params: const <String, Object?>{'times': 1, 'sellLowRunes': true},
        daily: ctx(count: 1),
        saveInfo: () => info,
        // 卖之前差 1 格（9/10），卖之后够（10/10）。
        bagFree: () => BagCells(
          material: 5,
          consume: 5,
          equip: 5,
          rune: ((info['bag'] as Map)['rune'] as Map).containsKey('weak')
              ? 9
              : 10,
        ),
      ));
      expect(res.ok, isTrue);
      expect(res.message, contains('1/1 轮'));
      expect(res.message, contains('清理符魂 1 个'));
      final firstSell = calls.indexWhere(
        (c) => c.$1 == 'scene.itemHandler.sellObject',
      );
      final firstSwitch = calls.indexWhere((c) => c.$1.endsWith('switchToLayer'));
      expect(firstSell, isNonNegative);
      expect(firstSell, lessThan(firstSwitch),
          reason: '符魂要在进本前卖掉，塔里打不开背包');
      expect(
        calls.where((c) => c.$1 == 'scene.itemHandler.sellObject'),
        hasLength(1),
        reason: '卖过一次后镜像已更新，轮末不应重复卖',
      );
    });

    test('切层被服务端拒 → 失败原因写服务端原话，不再发 beginChallenge', () async {
      // 真服 2026-11-08：`code=500 无法切换到该层,大于历史最高层`。
      // 以前 `successBodyOf` 把 500 吃成 null，结果只报「回包认不出」。
      final calls = <String>[];
      final res = await const DemonTowerTask().run(TaskContext(
        onRequest: (route, body) async {
          calls.add(route);
          return <String, Object?>{
            'code': 500,
            'error': '无法切换到该层,大于历史最高层',
          };
        },
        sleep: (d) async {},
        log: Logger()..minLevel = LogLevel.error,
        tables: tables(),
        params: const <String, Object?>{'times': 1},
        daily: ctx(count: 1),
      ));
      expect(res.ok, isFalse);
      expect(res.message, contains('无法切换到该层,大于历史最高层'));
      expect(res.message, isNot(contains('回包认不出')));
      expect(calls.where((r) => r.endsWith('beginChallenge')), isEmpty,
          reason: '切层就被拒了，不能再进本（次数也不能扣）');
    });

    test('5 次次数 → 1 层通关后爬 2 层，之后一直刷 2 层', () async {
      // 用户 2026-11-08 拍板：更高层奖励更好，唯一目标是刷能刷的最高层，
      // 不做「要不要爬层」的开关，也不该爬到战力不够的层去。
      final layers = <int>[];
      final res = await const DemonTowerTask().run(TaskContext(
        onRequest: (route, body) async {
          if (route.endsWith('switchToLayer')) {
            final layer = (body as Map)['layer'] as int;
            layers.add(layer);
            return <String, Object?>{
              'code': 200,
              'demonTower': <String, Object?>{
                'count': 5,
                'cur': <String, Object?>{
                  'layer': layer,
                  'towerIds': towerIds,
                },
              },
            };
          }
          return <String, Object?>{'code': 200};
        },
        sleep: (d) async {},
        log: Logger()..minLevel = LogLevel.error,
        tables: tables(),
        params: const <String, Object?>{'times': 5, 'intervalSec': 0},
        daily: ctx(power: 350000, count: 5),
      ));
      expect(res.ok, isTrue, reason: res.message);
      expect(layers, <int>[1, 2, 2, 2, 2]);
      expect(res.message, contains('第 1~2 层'));
      expect(res.message, contains('5/5 轮'));
    });

    test('通关后下一层仍被拒 → 退回上一层继续刷，不空耗剩余次数', () async {
      final layers = <int>[];
      final res = await const DemonTowerTask().run(TaskContext(
        onRequest: (route, body) async {
          if (route.endsWith('switchToLayer')) {
            final layer = (body as Map)['layer'] as int;
            layers.add(layer);
            if (layer == 2) {
              return <String, Object?>{
                'code': 500,
                'error': '无法切换到该层,大于历史最高层',
              };
            }
            return <String, Object?>{
              'code': 200,
              'demonTower': <String, Object?>{
                'count': 3,
                'cur': <String, Object?>{
                  'layer': layer,
                  'towerIds': towerIds,
                },
              },
            };
          }
          return <String, Object?>{'code': 200};
        },
        sleep: (d) async {},
        log: Logger()..minLevel = LogLevel.error,
        tables: tables(),
        params: const <String, Object?>{'times': 3, 'intervalSec': 0},
        daily: ctx(power: 350000, count: 3),
      ));
      expect(res.ok, isTrue, reason: res.message);
      expect(layers, <int>[1, 2, 1, 1],
          reason: '第 2 轮试 2 层被拒 → 退回 1 层；之后钉死上限，不再试 2 层');
      expect(res.message, contains('3/3 轮'));
    });

    test('解锁到高层 + 战力只够低层 → 切层发战力够的那层', () async {
      Object? sent;
      await const DemonTowerTask().run(TaskContext(
        onRequest: (route, body) async {
          if (route.endsWith('switchToLayer')) {
            sent = (body as Map)['layer'];
            return <String, Object?>{
              'code': 200,
              'demonTower': <String, Object?>{
                'count': 1,
                'cur': <String, Object?>{
                  'layer': 2,
                  'towerIds': towerIds,
                },
              },
            };
          }
          return <String, Object?>{'code': 200};
        },
        sleep: (d) async {},
        log: Logger()..minLevel = LogLevel.error,
        tables: tables(),
        params: const <String, Object?>{'times': 1},
        daily: ctx(
          power: 300000,
          count: 1,
          demonTower: const <String, Object?>{
            'count': 1,
            'cur': <String, Object?>{'layer': 3, 'index': 4},
            'bestRecord': <String, Object?>{'layer': 3, 'index': 4},
          },
        ),
      ));
      expect(sent, 2);
    });

    test('结算回包的 give 只是掉落清单：逐件 getReward 后才算到手', () async {
      final calls = <(String, Object?)>[];
      var ends = 0;
      final res = await const DemonTowerTask().run(TaskContext(
        onRequest: (route, body) async {
          calls.add((route, body));
          if (route.endsWith('switchToLayer')) {
            return <String, Object?>{
              'code': 200,
              'demonTower': <String, Object?>{
                'count': 1,
                'cur': <String, Object?>{
                  'layer': 1,
                  'towerIds': towerIds,
                },
              },
            };
          }
          if (route.endsWith('endChallenge')) {
            ends++;
            if (ends == 1) {
              // 第一件故意不给 dropIndex → 官方口径用数组下标 0。
              return <String, Object?>{
                'code': 200,
                'give': <Object?>[
                  <String, Object?>{
                    'type': 'item',
                    'subType': '101999999',
                    'count': 99,
                  },
                  <String, Object?>{
                    'type': 'coin',
                    'subType': 'spirit',
                    'count': 999,
                    'dropIndex': 1,
                  },
                ],
              };
            }
            return <String, Object?>{'code': 200};
          }
          if (route.endsWith('getReward')) {
            final index = (body as Map)['index'];
            return <String, Object?>{
              'code': 200,
              'give': <Object?>[
                if (index == 0)
                  <String, Object?>{
                    'type': 'item',
                    'subType': '101026006',
                    'count': 3,
                  }
                else
                  <String, Object?>{
                    'type': 'coin',
                    'subType': 'spirit',
                    'count': 500,
                  },
              ],
            };
          }
          return <String, Object?>{'code': 200};
        },
        sleep: (d) async {},
        log: Logger()..minLevel = LogLevel.error,
        tables: tables(),
        params: const <String, Object?>{
          'times': 1,
          'intervalSec': 0,
          'limitedSec': 1,
          'chaseSec': 1,
          'mirrorSec': 1,
          'finalBossSec': 1,
        },
        daily: ctx(count: 1),
      ));
      expect(res.ok, isTrue, reason: res.message);
      final rewards =
          calls.where((c) => c.$1.endsWith('getReward')).toList();
      expect(rewards.map((c) => (c.$2 as Map)['index']), <Object?>[0, 1],
          reason: '缺 dropIndex 用数组下标，有则照用');
      // 结果只报**实领回包**里的东西，不能把结算清单当成已到手。
      expect(res.message, contains('101026006×3'));
      expect(res.message, contains('灵魂+500'));
      expect(res.message, isNot(contains('101999999')));
      expect(res.message, isNot(contains('灵魂+999')));
    });

    test('领奖失败 → 任务失败，不把没过手的掉落报成已获得', () async {
      final res = await const DemonTowerTask().run(TaskContext(
        onRequest: (route, body) async {
          if (route.endsWith('switchToLayer')) {
            return <String, Object?>{
              'code': 200,
              'demonTower': <String, Object?>{
                'count': 1,
                'cur': <String, Object?>{
                  'layer': 1,
                  'towerIds': towerIds,
                },
              },
            };
          }
          if (route.endsWith('endChallenge')) {
            return <String, Object?>{
              'code': 200,
              'give': <Object?>[
                <String, Object?>{
                  'type': 'coin',
                  'subType': 'spirit',
                  'count': 500,
                  'dropIndex': 0,
                },
              ],
            };
          }
          if (route.endsWith('getReward')) {
            return <String, Object?>{'code': 500, 'error': '掉落已失效'};
          }
          return <String, Object?>{'code': 200};
        },
        sleep: (d) async {},
        log: Logger()..minLevel = LogLevel.error,
        tables: tables(),
        params: const <String, Object?>{
          'times': 1,
          'intervalSec': 0,
          'limitedSec': 1,
          'chaseSec': 1,
          'mirrorSec': 1,
          'finalBossSec': 1,
        },
        daily: ctx(count: 1),
      ));
      expect(res.ok, isFalse);
      expect(res.message, contains('领取掉落失败'));
      expect(res.message, isNot(contains('灵魂+500')));
    });

    test('镇妖塔道具按具体塔过滤：选中的 200003 才执行一次', () async {
      final calls = <(String, Object?)>[];
      final res = await const DemonTowerTask().run(TaskContext(
        onRequest: (route, body) async {
          calls.add((route, body));
          if (route.endsWith('switchToLayer')) {
            return <String, Object?>{
              'code': 200,
              'demonTower': <String, Object?>{
                'count': 1,
                'cur': <String, Object?>{
                  'layer': 1,
                  'towerIds': towerIds,
                },
              },
            };
          }
          return <String, Object?>{'code': 200};
        },
        sleep: (d) async {},
        log: Logger()..minLevel = LogLevel.error,
        tables: tables(),
        params: const <String, Object?>{
          'times': 1,
          'consumptions': <Object?>[
            <String, Object?>{
              'itemId': '101001001',
              'target': '200003',
              'count': 1,
              'atPct': 0,
              'atJitterPct': 0,
              'countJitterPct': 0,
            },
          ],
        },
        daily: ctx(count: 1),
      ));
      expect(res.ok, isTrue, reason: res.message);
      expect(
        calls.where((c) => c.$1.endsWith('resurrect')),
        hasLength(1),
        reason: '只有 200003 是限时战，不能 5 张图各复活一次',
      );
      expect(
        calls.where((c) => c.$1.endsWith('useItem')),
        isEmpty,
        reason: '镇妖塔倒计时关不应该用回元露',
      );
    });

    test('塔数不是 5 → 失败，不发 begin', () async {
      final calls = <String>[];
      final res = await const DemonTowerTask().run(TaskContext(
        onRequest: (route, body) async {
          calls.add(route);
          if (route.endsWith('switchToLayer')) {
            return <String, Object?>{
              'code': 200,
              'demonTower': <String, Object?>{
                'count': 1,
                'cur': <String, Object?>{
                  'layer': 1,
                  'towerIds': <Object?>[100001, 200001],
                },
              },
            };
          }
          return <String, Object?>{'code': 200};
        },
        sleep: (d) async {},
        log: Logger()..minLevel = LogLevel.error,
        tables: tables(),
        params: const <String, Object?>{'times': 1},
        daily: ctx(count: 1),
      ));
      expect(res.ok, isFalse);
      expect(res.message, contains('5 张'));
      expect(calls.where((r) => r.endsWith('beginChallenge')), isEmpty);
    });

    test('战力不足 → 不发任何战斗包', () async {
      final calls = <String>[];
      final res = await const DemonTowerTask().run(TaskContext(
        onRequest: (route, body) async {
          calls.add(route);
          return <String, Object?>{'code': 200};
        },
        sleep: (d) async {},
        log: Logger()..minLevel = LogLevel.error,
        tables: tables(),
        params: const <String, Object?>{},
        daily: ctx(power: 41525),
      ));
      expect(res.ok, isFalse);
      expect(res.message, contains('战力不足'));
      expect(calls, isEmpty);
    });

    test('次数为 0 → 直接 ok，不发包', () async {
      final calls = <String>[];
      final res = await const DemonTowerTask().run(TaskContext(
        onRequest: (route, body) async {
          calls.add(route);
          return <String, Object?>{'code': 200};
        },
        sleep: (d) async {},
        log: Logger()..minLevel = LogLevel.error,
        tables: tables(),
        params: const <String, Object?>{},
        daily: ctx(count: 0),
      ));
      expect(res.ok, isTrue);
      expect(calls, isEmpty);
    });

    test('每张图之间等「刷图间隔」：5 张 → 4 次间隔', () async {
      Future<List<Duration>> runOnce(int intervalSec) async {
        final waits = <Duration>[];
        await const DemonTowerTask().run(TaskContext(
          onRequest: (route, body) async {
            if (route.endsWith('switchToLayer')) {
              return <String, Object?>{
                'code': 200,
                'demonTower': <String, Object?>{
                  'count': 1,
                  'cur': <String, Object?>{
                    'layer': 1,
                    'towerIds': towerIds,
                  },
                },
              };
            }
            return <String, Object?>{'code': 200};
          },
          sleep: (d) async => waits.add(d),
          log: Logger()..minLevel = LogLevel.error,
          tables: tables(),
          params: <String, Object?>{
            'times': 1,
            'intervalSec': intervalSec,
            'limitedSec': 1,
            'chaseSec': 1,
            'mirrorSec': 1,
            'finalBossSec': 1,
          },
          daily: ctx(count: 1),
        ));
        return waits;
      }

      final withGap = await runOnce(3);
      expect(withGap.where((d) => d == const Duration(seconds: 3)),
          hasLength(4));
      final noGap = await runOnce(0);
      expect(noGap.where((d) => d == const Duration(seconds: 3)), isEmpty);
    });

    test('进度行写明当前小塔是哪张图（地图名 + 模式）', () async {
      // `progress()` 按 info 级发；`minLevel = error` 的旧用例看不到它，这里必须降到 info。
      final log = Logger()..minLevel = LogLevel.info;
      final rows = <LogRecord>[];
      final sub = log.stream.listen(rows.add);
      final res = await const DemonTowerTask().run(TaskContext(
        onRequest: (route, body) async {
          if (route.endsWith('switchToLayer')) {
            return <String, Object?>{
              'code': 200,
              'demonTower': <String, Object?>{
                'count': 1,
                'cur': <String, Object?>{
                  'layer': 1,
                  'towerIds': towerIds,
                },
              },
            };
          }
          return <String, Object?>{'code': 200};
        },
        sleep: (d) async {},
        log: log,
        tables: tables(),
        params: const <String, Object?>{
          'times': 1,
          'intervalSec': 0,
          'limitedSec': 1,
          'chaseSec': 1,
          'mirrorSec': 1,
          'finalBossSec': 1,
        },
        daily: ctx(count: 1),
      ));
      await pumpEventQueue();
      await sub.cancel();
      await log.close();
      expect(res.ok, isTrue, reason: res.message);
      final progress = rows
          .where((r) => r.tag == Logger.progressTag)
          .map((r) => r.message)
          .join('\n');
      // 第 1 座 = 100001（Dungeon.name = 雷-机关-40，模式 生存战）；
      // 第 5 座 = 800001（妖王殿 · 妖王战）。
      expect(progress, contains('第 1/5 座 · 雷-机关-40 生存战'));
      expect(progress, contains('第 5/5 座 · 妖王殿 妖王战'));
      expect(progress, contains('第 5/5 座 · 妖王殿 妖王战 · 完成'));
    });

    test('四种模式时间各自生效；生存/守卫仍用表里的倒计时', () async {
      final waits = <Duration>[];
      final log = Logger()..minLevel = LogLevel.debug;
      final rows = <String>[];
      final sub = log.stream.listen((r) => rows.add(r.message));
      final res = await const DemonTowerTask().run(TaskContext(
        onRequest: (route, body) async {
          if (route.endsWith('switchToLayer')) {
            return <String, Object?>{
              'code': 200,
              'demonTower': <String, Object?>{
                'count': 1,
                'cur': <String, Object?>{
                  'layer': 1,
                  'towerIds': towerIds,
                },
              },
            };
          }
          return <String, Object?>{'code': 200};
        },
        sleep: (d) async => waits.add(d),
        log: log,
        tables: tables(),
        params: const <String, Object?>{
          'times': 1,
          'limitedSec': 7,
          'chaseSec': 9,
          'mirrorSec': 11,
          'finalBossSec': 8,
          'intervalSec': 0,
        },
        daily: ctx(count: 1),
      ));
      await pumpEventQueue();
      await sub.cancel();
      await log.close();
      expect(res.ok, isTrue);
      // 等待已切成 ≤1 秒的片（等待期间刷新进度行：条按时间推进、秒在跳，用户 2026-10-20）；
      // 每座的时长看进度行的「已用/总时长」（收尾那一拍是「已用=总时长」）。
      expect(waits.every((d) => d <= const Duration(seconds: 1)), isTrue);
      final text = rows.join('\n');
      // 200003 限时 7；300001 追击 9；800001 最终 boss 8；生存/守卫仍用倒计时 60 / 30。
      expect(text, contains('0:07/0:07'));
      expect(text, contains('0:09/0:09'));
      expect(text, contains('0:08/0:08'));
      expect(text, contains('1:00/1:00'));
      expect(text, contains('0:30/0:30'));
      expect(
        waits.where((d) => d == const Duration(seconds: 1)).length,
        7 + 9 + 8 + 60 + 30,
        reason: '五座的总时长（切成 1 秒片）',
      );
    });

    test('停止：一轮 = 5 座塔，必须跑完这一轮；第 2 轮不再开', () async {
      final calls = <(String, Object?)>[];
      var ends = 0;
      var stop = false;
      final tctx = TaskContext(
        shouldStop: () => stop,
        onRequest: (route, body) async {
          calls.add((route, body));
          if (route.endsWith('switchToLayer')) {
            return <String, Object?>{
              'code': 200,
              'demonTower': <String, Object?>{
                'count': 2,
                'cur': <String, Object?>{'layer': 1, 'towerIds': towerIds},
              },
            };
          }
          if (route.endsWith('endChallenge')) {
            ends++;
            // 第 1 轮第 5 座打完时点停止（用户 2026-10-30 的规则：5 张图算一整轮）。
            if (ends == 5) stop = true;
          }
          return <String, Object?>{'code': 200};
        },
        sleep: (d) async {},
        log: Logger()..minLevel = LogLevel.error,
        tables: tables(),
        params: const <String, Object?>{'times': 2},
        daily: ctx(count: 2),
      );
      final res = await const DemonTowerTask().run(tctx);
      expect(calls.where((c) => c.$1.endsWith('switchToLayer')), hasLength(1),
          reason: '第 2 轮不该再开');
      expect(calls.where((c) => c.$1.endsWith('beginChallenge')), hasLength(5),
          reason: '一轮 = 5 座，必须跑完');
      expect(tctx.stopped, isTrue);
      expect(res.ok, isTrue);
      expect(res.message, contains('1/2 轮'));
    });
  });
}
