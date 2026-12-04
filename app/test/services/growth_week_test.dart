import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/services/growth_week.dart';
import 'package:zm5/services/reminders.dart';

/// 养成周「留次数」提醒（**纯逻辑**）：frame → 玩法映射、下周推算、留次数公式与文案。
void main() {
  /// 找到某一个星期几的那天（不写死日期，避免哪天跑变红）。
  DateTime dayOf(int weekday) {
    var d = DateTime(2026, 10, 1);
    while (d.weekday != weekday) {
      d = d.add(const Duration(days: 1));
    }
    return d;
  }

  /// 判据用的固定表（与内置 baseline 同值）。
  Map<String, Object?> tableMap({int frame = 1}) => <String, Object?>{
        'SpeedDevelop': {
          '1': {'develop_frame': frame},
        },
        'Common': {
          '1': {'demonTowerChallengeNumDaily': 1, 'demonTowerChallengeNumMax': 5},
        },
        'DungeonTreasureShare': {
          '1400100': {'challengeNumDaily': 2, 'challengeNumMax': 10},
        },
        'WorldBossHelper': {
          '1': {'challengeNumDaily': 1, 'challengeNumMax': 5},
        },
      };

  Object? Function(String) tableFn([Map<String, Object?>? t]) =>
      (name) => (t ?? tableMap())[name];

  group('growthWeekFrame（读 SpeedDevelop[\'1\'].develop_frame）', () {
    test('1..4 原样读出', () {
      for (var f = 1; f <= 4; f++) {
        expect(growthWeekFrame(tableFn(tableMap(frame: f))('SpeedDevelop')), f);
      }
    });

    test('服务端把数字下发成字符串也能读（asInt 容错）', () {
      expect(growthWeekFrame({'1': {'develop_frame': '2'}}), 2);
    });

    test('越界 / 缺失 / 空表 → null（不猜）', () {
      expect(growthWeekFrame({'1': {'develop_frame': 0}}), isNull);
      expect(growthWeekFrame({'1': {'develop_frame': 5}}), isNull);
      expect(growthWeekFrame({'1': {}}), isNull);
      expect(growthWeekFrame({'2': {'develop_frame': 1}}), isNull);
      expect(growthWeekFrame(const <String, Object?>{}), isNull);
      expect(growthWeekFrame(null), isNull);
    });
  });

  group('nextGrowthWeekFrame（4→1 循环）', () {
    test('1→2 / 2→3 / 3→4 / 4→1', () {
      expect(nextGrowthWeekFrame(1), 2);
      expect(nextGrowthWeekFrame(2), 3);
      expect(nextGrowthWeekFrame(3), 4);
      expect(nextGrowthWeekFrame(4), 1);
    });
  });

  group('frame → 那周要留次数的玩法（截图结论）', () {
    test('1 → 蛮荒；2 → 镇妖塔；3 → 空（无玩法）；4 → 十绝阵 + 世界 boss', () {
      expect(kGrowthWeeks[1]!.name, '蛮荒');
      expect(kGrowthWeeks[1]!.plays.map((p) => p.name), ['蛮荒']);
      expect(kGrowthWeeks[2]!.plays.map((p) => p.name), ['镇妖塔']);
      expect(kGrowthWeeks[3]!.plays, isEmpty);
      expect(kGrowthWeeks[4]!.name, '十绝和世界boss');
      expect(kGrowthWeeks[4]!.plays.map((p) => p.name), ['十绝阵', '世界boss']);
    });
  });

  group('growthWeekPlayNums（每日恢复 / 上限读配置）', () {
    test('蛮荒 2/10、镇妖塔 1/5、世界 boss 1/5、十绝阵 1/5', () {
      expect(growthWeekPlayNums('dungeonTreasure', tableFn()),
          (daily: 2, cap: 10));
      expect(growthWeekPlayNums('demonTower', tableFn()), (daily: 1, cap: 5));
      expect(growthWeekPlayNums('worldBoss', tableFn()), (daily: 1, cap: 5));
      expect(growthWeekPlayNums('halo', tableFn()),
          (daily: kHaloChallengeNumDaily, cap: kHaloRewardCntMax));
    });

    test('表 / 字段取不到 → null（不猜）', () {
      expect(growthWeekPlayNums('dungeonTreasure', tableFn(<String, Object?>{})),
          isNull);
      expect(
        growthWeekPlayNums('demonTower', tableFn({
          'Common': {
            '1': {'demonTowerChallengeNumMax': 5},
          },
        })),
        isNull,
      );
    });
  });

  group('growthWeekSaveTarget（只在周五/六/日/一有值）', () {
    test('蛮荒（每日 2、上限 10）：周五 2 / 周六 4 / 周日 6 / 周一 8', () {
      expect(growthWeekSaveTarget(daily: 2, cap: 10, serverTime: dayOf(DateTime.friday)), 2);
      expect(growthWeekSaveTarget(daily: 2, cap: 10, serverTime: dayOf(DateTime.saturday)), 4);
      expect(growthWeekSaveTarget(daily: 2, cap: 10, serverTime: dayOf(DateTime.sunday)), 6);
      expect(growthWeekSaveTarget(daily: 2, cap: 10, serverTime: dayOf(DateTime.monday)), 8);
    });

    test('镇妖塔 / 十绝阵 / 世界 boss（每日 1、上限 5）：1/2/3/4', () {
      expect(growthWeekSaveTarget(daily: 1, cap: 5, serverTime: dayOf(DateTime.friday)), 1);
      expect(growthWeekSaveTarget(daily: 1, cap: 5, serverTime: dayOf(DateTime.saturday)), 2);
      expect(growthWeekSaveTarget(daily: 1, cap: 5, serverTime: dayOf(DateTime.sunday)), 3);
      expect(growthWeekSaveTarget(daily: 1, cap: 5, serverTime: dayOf(DateTime.monday)), 4);
    });

    test('周二 / 周三 / 周四 → null（不给"留"的提示）', () {
      for (final w in [DateTime.tuesday, DateTime.wednesday, DateTime.thursday]) {
        expect(growthWeekSaveTarget(daily: 2, cap: 10, serverTime: dayOf(w)), isNull);
        expect(growthWeekSaveTarget(daily: 1, cap: 5, serverTime: dayOf(w)), isNull);
      }
    });

    test('封顶不超过上限（min(cap, daily×k)）', () {
      expect(growthWeekSaveTarget(daily: 2, cap: 3, serverTime: dayOf(DateTime.monday)), 3);
    });
  });

  group('growthWeekReminder（文案逐字 + 不出现）', () {
    // 卡片报的是**下一周**的玩法：本周 frame4 → 下周 frame1（蛮荒）。
    test('下周为蛮荒周（本周 frame4）：周五 / 六 / 日标题「下周为蛮荒周」', () {
      for (final w in [DateTime.friday, DateTime.saturday, DateTime.sunday]) {
        final r = growthWeekReminder(
          table: tableFn(tableMap(frame: 4)),
          serverTime: dayOf(w),
        )!;
        expect(r.id, 'growthWeek');
        expect(r.title, '下周为蛮荒周');
      }
      expect(
        growthWeekReminder(
          table: tableFn(tableMap(frame: 4)),
          serverTime: dayOf(DateTime.friday),
        )!.message,
        '今日需要留 2 次蛮荒次数',
      );
    });

    test('下周为蛮荒周（本周 frame4）：周一「明天为蛮荒周」/「今日需要留 8 次蛮荒次数」', () {
      final r = growthWeekReminder(
        table: tableFn(tableMap(frame: 4)),
        serverTime: dayOf(DateTime.monday),
      )!;
      expect(r.title, '明天为蛮荒周');
      expect(r.message, '今日需要留 8 次蛮荒次数');
    });

    test('下周为镇妖塔周（本周 frame1）：说明「今日需要留 1 次镇妖塔次数」', () {
      final r = growthWeekReminder(
        table: tableFn(tableMap(frame: 1)),
        serverTime: dayOf(DateTime.friday),
      )!;
      expect(r.title, '下周为镇妖塔周');
      expect(r.message, '今日需要留 1 次镇妖塔次数');
    });

    test('下周为十绝和世界boss周（本周 frame3）：说明两项', () {
      final r = growthWeekReminder(
        table: tableFn(tableMap(frame: 3)),
        serverTime: dayOf(DateTime.friday),
      )!;
      expect(r.title, '下周为十绝和世界boss周');
      expect(r.message, '今日需要留 1 次十绝阵次数、1 次世界boss次数');
    });

    test('下周是空周（本周 frame2 → 下周 frame3）→ 不出现', () {
      expect(
        growthWeekReminder(
          table: tableFn(tableMap(frame: 2)),
          serverTime: dayOf(DateTime.friday),
        ),
        isNull,
      );
    });

    test('周二 / 周三 / 周四 → 不出现', () {
      for (final w in [DateTime.tuesday, DateTime.wednesday, DateTime.thursday]) {
        expect(
          growthWeekReminder(
            table: tableFn(tableMap(frame: 4)),
            serverTime: dayOf(w),
          ),
          isNull,
        );
      }
    });

    test('读不到 SpeedDevelop / develop_frame 非法 → 不出现', () {
      expect(
        growthWeekReminder(
          table: tableFn(<String, Object?>{}),
          serverTime: dayOf(DateTime.friday),
        ),
        isNull,
      );
      expect(
        growthWeekReminder(
          table: tableFn(tableMap(frame: 9)),
          serverTime: dayOf(DateTime.friday),
        ),
        isNull,
      );
    });

    test('上限 / 每日恢复读不到 → 不出现（不猜）', () {
      final noDaily = <String, Object?>{
        'SpeedDevelop': {'1': {'develop_frame': 4}},
        'DungeonTreasureShare': {'1400100': {'challengeNumMax': 10}},
      };
      expect(
        growthWeekReminder(
          table: tableFn(noDaily),
          serverTime: dayOf(DateTime.friday),
        ),
        isNull,
      );
    });
  });
}
