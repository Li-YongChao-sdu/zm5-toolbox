import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/core/logger.dart';
import 'package:zm5/core/util.dart' show asInt;
import 'package:zm5/domain/account.dart';
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/tasks/dungeon_modes.dart' show dungeonFreeRunsLive;
import 'package:zm5/tasks/service/rules/activity_fulu_shou.dart';
import 'package:zm5/tasks/service/rules/card_house.dart';
import 'package:zm5/tasks/service/rules/demon_tower.dart';
import 'package:zm5/tasks/service/rules/dungeon_item.dart';
import 'package:zm5/tasks/task.dart';
import 'package:zm5/tasks/time_energy_buy.dart';

/// 「时光能量换次数」改成各任务开关（用户 2026-11-11）：
/// * 开关只是**许可**：免费次数用完、还换得动 → 四态仍可执行；
/// * 换不动（周额度 / 能量）→ 照旧「已完成 / 次数已用尽」；
/// * 行查找：普通关按 `dungeonId` 名单，宝箱池按 `treasureShareId`。
void main() {
  final Map<String, Object?> timeEnergy = <String, Object?>{
    '1': <String, Object?>{
      'id': 1,
      'name': '副本次数',
      'type': 0,
      'order': 1,
      'consume_count': 2,
      'weekChangeNum': 3,
      'dungeonId': '31010;31020;40110',
    },
    '2': <String, Object?>{
      'id': 2,
      'name': '藏宝洞次数',
      'type': 1,
      'order': 2,
      'consume_count': 5,
      'weekChangeNum': 2,
    },
    '3': <String, Object?>{
      'id': 3,
      'name': '镇妖塔次数',
      'type': 2,
      'order': 3,
      'consume_count': 2,
      'weekChangeNum': 1,
    },
    '4': <String, Object?>{
      'id': 4,
      'name': '宝箱次数',
      'type': 4,
      'order': 4,
      'consume_count': 3,
      'weekChangeNum': 2,
      'dungeonTreasureShareId': 77,
    },
  };

  final Map<String, Object?> dungeon = <String, Object?>{
    '31010': <String, Object?>{
      'id': 31010,
      'name': '共享一',
      'difficult': 3,
      'isShowList': 1,
      'dailyCountMax': 3,
      'treasureShareId': 77,
    },
    '31020': <String, Object?>{
      'id': 31020,
      'name': '共享二',
      'difficult': 3,
      'isShowList': 1,
      'dailyCountMax': 3,
      'treasureShareId': 77,
    },
    '40110': <String, Object?>{
      'id': 40110,
      'name': '福',
      'dailyCountMax': 2,
      'vipCountMax': '0;0',
    },
    '40120': <String, Object?>{'id': 40120, 'name': '禄', 'dailyCountMax': 2},
    '40130': <String, Object?>{'id': 40130, 'name': '寿', 'dailyCountMax': 2},
  };

  Object? tables(String name) => switch (name) {
    'TimeEnergy' => timeEnergy,
    'Dungeon' => dungeon,
    'DungeonHelper' => <String, Object?>{
      '31010': <String, Object?>{
        'id': 31010,
        'type': 3,
        'name': '十殿',
        'dailyMax': 3,
        'shareDailyDungeonId': '31010',
        'levelIds': '31010;31020',
      },
    },
    'Common' => <String, Object?>{
      '1': <String, Object?>{
        'fulushou': '40110;40120;40130',
        'cardChallengeMaxNum': 5,
        'demonTowerChallengeNumMax': 5,
      },
    },
    _ => null,
  };

  Map<String, Object?> info({
    int energy = 100,
    Map<String, Object?> weekly = const <String, Object?>{},
  }) => <String, Object?>{
    'energy': energy,
    'everyWeekSetting': <String, Object?>{'timeEnergy': weekly},
  };

  DailyContext ctx({
    Map<String, Object?> stepParams = const <String, Object?>{},
    Map<String, Object?>? rawInfo,
    Map<int, int>? dungeonDaily,
    Map<String, dynamic> everyDay = const <String, dynamic>{},
    Object? demonTower,
  }) => DailyContext(
    slot: SlotInfo(index: 0),
    serverTime: DateTime(2026, 11, 11),
    catalog: FunctionOpenCatalog(),
    questMap: const <int, dynamic>{},
    passedLevels: const <int, int>{},
    monthCardData: null,
    liveness: 0,
    tables: tables,
    stepParams: stepParams,
    rawInfo: rawInfo,
    dungeonDaily: dungeonDaily,
    everyDay: everyDay,
    demonTower: demonTower,
  );

  DailyTaskInfo task(String type) => DailyTaskInfo(
    type: type,
    title: '',
    description: '',
    group: '',
    routes: const <String>[],
    params: const [],
    executabilityRules: const <String>[],
  );

  group('兑换行查找与守卫', () {
    test('普通关按 dungeonId 名单找 type=0 行', () {
      expect(timeEnergyRowForMid(tables, 31020)?.id, 1);
      expect(timeEnergyRowForMid(tables, 99999)?.id, isNull);
    });

    test('没进名单的关回落到宝箱池 type=4 行', () {
      Object? withExtra(String n) => n == 'Dungeon'
          ? <String, Object?>{
              '90001': <String, Object?>{
                'id': 90001,
                'treasureShareId': 77,
              },
            }
          : tables(n);
      expect(timeEnergyRowForMid(withExtra, 90001)?.id, 4);
    });

    test('换不换得动：周额度 + 能量都要够', () {
      final row = timeEnergyRowForType(tables, 2)!;
      expect(timeEnergyCanBuyAttempts(ctx(rawInfo: info()), row), isTrue);
      expect(
        timeEnergyCanBuyAttempts(ctx(rawInfo: info(energy: 1)), row),
        isFalse,
        reason: '能量不足',
      );
      expect(
        timeEnergyCanBuyAttempts(
          ctx(rawInfo: info(weekly: <String, Object?>{'3': 1})),
          row,
        ),
        isFalse,
        reason: '周额度用尽',
      );
    });

    test('开关关着 → exchangeRow 恒为 null', () {
      expect(timeEnergyExchangeRow(ctx(rawInfo: info()), <int>[31010]), isNull);
      expect(
        timeEnergyExchangeRow(
          ctx(
            rawInfo: info(),
            stepParams: <String, Object?>{'exchangeTimes': 1},
          ),
          <int>[31010],
        )?.id,
        1,
      );
    });

    test('本周还能换几次 = 周额度 − 已用；没进档 → 判不了', () {
      final row = timeEnergyRowForMid(tables, 31010)!;
      expect(timeEnergyWeeklyLeft(ctx(rawInfo: info()), row), 3);
      expect(
        timeEnergyWeeklyLeft(
          ctx(rawInfo: info(weekly: <String, Object?>{'1': 2})),
          row,
        ),
        1,
      );
      expect(
        timeEnergyWeeklyLeft(
          ctx(rawInfo: info(weekly: <String, Object?>{'1': 9})),
          row,
        ),
        0,
      );
      expect(timeEnergyWeeklyLeft(ctx(), row), isNull, reason: '没进档');
      expect(timeEnergyWeeklyLeft(ctx(rawInfo: info()), null), isNull,
          reason: '这一关没有兑换行');
    });
  });

  group('兑换计数器：免费额度按实时镜像现算', () {
    /// 一份会随兑换回包变化的实时镜像（`saveInfo` 优先于进档快照）。
    ({
      TaskContext ctx,
      List<Object?> bodies,
      Map<String, Object?> live,
    }) harness({
      int weeklyUsed = 0,
      int energy = 100,
      int dailyUsed = 3,
    }) {
      final live = <String, Object?>{
        'energy': energy,
        'everyWeekSetting': <String, Object?>{
          'timeEnergy': <String, Object?>{'1': weeklyUsed},
        },
        'dungeon': <String, Object?>{
          '31010': <String, Object?>{
            'id': 31010,
            'dailyCount': dailyUsed,
          },
        },
      };
      final bodies = <Object?>[];
      final c = TaskContext(
        onRequest: (route, body) async {
          bodies.add(body);
          final used = weeklyUsed + bodies.length;
          live['everyWeekSetting'] = <String, Object?>{
            'timeEnergy': <String, Object?>{'1': used},
          };
          live['energy'] = energy - bodies.length * 2;
          // 官方 `buyBack`：回包把选中那一关的 `dailyCount` 减 1（镜像写回）。
          final d = live['dungeon']! as Map;
          final rec = d['${(body! as Map)['dungeonId']}'];
          if (rec is Map && asInt(rec['dailyCount']) > 0) {
            rec['dailyCount'] = asInt(rec['dailyCount']) - 1;
          }
          return <String, Object?>{'code': 200};
        },
        log: Logger()..minLevel = LogLevel.error,
        saveInfo: () => live,
      );
      return (ctx: c, bodies: bodies, live: live);
    }

    TimeEnergyAttemptSource source(
      TaskContext c, {
      int? Function()? freeRuns,
      int? maxBuys,
      int mid = 31010,
    }) => TimeEnergyAttemptSource(
      ctx: c,
      row: timeEnergyRowForMid(tables, mid)!,
      freeRuns: freeRuns ?? () => dungeonFreeRunsLive(tables, c.saveInfo?.call(), mid),
      mid: mid,
      label: '九宫塔',
      maxBuys: maxBuys,
    );

    test('免费次数按镜像现算：有次数就不换，用完才换（不按轮重置）', () async {
      final h = harness(dailyUsed: 2);
      final src = source(h.ctx);
      expect(await src.ensure(), isTrue, reason: '镜像说还剩 1 次免费 → 不花能量');
      expect(h.bodies, isEmpty);

      // 这一轮打完：官方 `dailyFight()` 把 dailyCount +1（镜像 +1）。
      ((h.live['dungeon']! as Map)['31010']! as Map)['dailyCount'] = 3;
      expect(await src.ensure(), isTrue, reason: '免费 0 → 换 1 次');
      expect(src.bought, 1);
      expect(h.bodies, hasLength(1));

      ((h.live['dungeon']! as Map)['31010']! as Map)['dailyCount'] = 3;
      expect(await src.ensure(), isTrue);
      expect(src.bought, 2, reason: '每一轮都按最新镜像重新判断');
    });

    test('兑换成功后镜像没跟上 → 先吃换来的那次，不过度再买', () async {
      final h = harness();
      final src = source(h.ctx, freeRuns: () => 0);
      expect(await src.ensure(), isTrue);
      expect(await src.ensure(), isTrue, reason: '换来的那一轮不该再买一次');
      expect(src.bought, 1, reason: '镜像滞后不该多花能量');
    });

    test('周额度用完 → 立刻停手并写明原因', () async {
      final h = harness(weeklyUsed: 3);
      final src = source(h.ctx);
      expect(await src.ensure(), isFalse);
      expect(src.stopReason, contains('额度已用尽'));
      expect(h.bodies, isEmpty);
    });

    test('配了「换几次」→ 到数就停', () async {
      final h = harness();
      final src = source(h.ctx, freeRuns: () => 0, maxBuys: 1);
      expect(await src.ensure(), isTrue, reason: '换 1 次');
      expect(await src.ensure(), isTrue, reason: '换来的那次（镜像没跟上）');
      expect(await src.ensure(), isFalse);
      expect(src.bought, 1);
      expect(src.stopReason, contains('只换 1 次'));
    });

    test('只有「免费次数已用完」才算服务端确认用完', () {
      expect(
        timeEnergyFreeExhaustedReject(
          'scene.copyHandler.createSinglePlayerCopy 被拒：今日免费次数已用完',
        ),
        isTrue,
      );
      expect(
        timeEnergyFreeExhaustedReject(
          'scene.copyHandler.createSinglePlayerCopy 被拒：无法进入：前置关卡未完成',
        ),
        isFalse,
      );
      expect(timeEnergyFreeExhaustedReject(null), isFalse);
    });

    test('兑换发「真正打过的关」，都不打过 → dungeonId 0', () async {
      final used = harness();
      await source(used.ctx, freeRuns: () => 0, mid: 31010).ensure();
      expect((used.bodies.single! as Map)['dungeonId'], 31010,
          reason: '这一关的 dailyCount>0 → 换它');

      // 一关都没打过（dailyCount 全是 0）→ 官方发 0，由服务端挑一行。
      final untouched = harness(dailyUsed: 0);
      await source(untouched.ctx, freeRuns: () => 0, mid: 31010).ensure();
      expect((untouched.bodies.single! as Map)['dungeonId'], 0);
    });
  });

  group('四态：免费次数用完 + 开着兑换 → 仍可执行', () {
    test('刷图项（十殿）：换得动 → 不做完；换不动 → 已完成', () {
      final rule = DungeonItemDailyRule();
      final t = task('dungeon_ten_yama');
      Map<String, Object?> params(bool buy) => <String, Object?>{
        'cfg': <String, Object?>{
          'mode': 'custom',
          'levels': <String, Object?>{
            '31010': <String, Object?>{'times': 3},
          },
          'exchangeMid': 31010,
          if (buy) 'exchangeTimes': 1,
        },
      };

      final on = ctx(
        stepParams: params(true),
        rawInfo: info(),
        dungeonDaily: const <int, int>{31010: 3},
      );
      expect(rule.isCompleted(on, t), isFalse);
      expect(rule.inlineDetail(on, t), '免费次数已用完 · 时光能量可兑换次数');

      final off = ctx(
        stepParams: params(false),
        rawInfo: info(),
        dungeonDaily: const <int, int>{31010: 3},
      );
      expect(rule.isCompleted(off, t), isTrue);
      expect(rule.inlineDetail(off, t), '今日次数已用完');

      final noEnergy = ctx(
        stepParams: params(true),
        rawInfo: info(energy: 0),
        dungeonDaily: const <int, int>{31010: 3},
      );
      expect(rule.isCompleted(noEnergy, t), isTrue, reason: '换不动就别许愿');

      // 模式不在兑换名单（一键通关 / 补强化石等）→ 残留开关不算数。
      final clearAll = ctx(
        stepParams: <String, Object?>{
          'cfg': <String, Object?>{
            'mode': 'clearAll',
            'exchangeTimes': 1,
          },
        },
        rawInfo: info(),
        dungeonDaily: const <int, int>{31010: 3},
      );
      expect(rule.isCompleted(clearAll, t), isTrue);
      expect(rule.inlineDetail(clearAll, t), '今日次数已用完');
    });

    test('镇妖塔：免费 0 次 + 换几次 → 可执行', () {
      final rule = DemonTowerRule();
      final t = task('demon_tower');
      final on = ctx(
        stepParams: <String, Object?>{'exchangeTimes': 1},
        rawInfo: info(),
        demonTower: <String, Object?>{'count': 0},
      );
      expect(rule.isCompleted(on, t), isFalse);
      expect(rule.check(on, t), isNull);
      expect(rule.inlineDetail(on, t), '免费次数已用完 · 时光能量可兑换次数');

      final off = ctx(
        rawInfo: info(),
        demonTower: <String, Object?>{'count': 0},
      );
      expect(rule.isCompleted(off, t), isTrue);
      expect(rule.check(off, t), '今日次数已用尽');
    });

    test('藏宝洞：免费 0 次 + 换几次 → 可执行', () {
      final rule = CardHouseRule();
      final t = task('card_house');
      final on = ctx(
        stepParams: <String, Object?>{'exchangeTimes': 1},
        rawInfo: info(),
        everyDay: const <String, dynamic>{'landformChallengeCnt': 5},
      );
      expect(rule.isCompleted(on, t), isFalse);
      expect(rule.check(on, t), isNull);
      expect(rule.inlineDetail(on, t), '免费次数已用完 · 时光能量可兑换次数');

      final off = ctx(
        rawInfo: info(),
        everyDay: const <String, dynamic>{'landformChallengeCnt': 5},
      );
      expect(rule.isCompleted(off, t), isTrue);
      expect(rule.check(off, t), '今日次数已用尽');
    });

    test('福禄寿（福）：不做换次数 —— 免费 0 次就是已完成', () {
      final rule = FuLuShouFreeRule();
      final t = task('fu_lu_shou_fu');
      // 老方案里残留的换次数配置也不再生效（用户 2026-11-11：福禄寿不换次数）。
      final on = ctx(
        stepParams: <String, Object?>{'exchangeTimes': 1},
        rawInfo: info(),
        dungeonDaily: const <int, int>{40110: 2},
      );
      expect(rule.isCompleted(on, t), isTrue);
      expect(rule.inlineDetail(on, t), isNull);
      expect(rule.check(on, t), isNull);
    });
  });
}
