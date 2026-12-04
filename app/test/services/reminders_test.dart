import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/services/reminders.dart';

/// 提醒判据（**纯函数**）：每条规则的「出现 / 不出现」与边界值（恰好等于上限）。
void main() {
  Map<String, Object?> tableMap() => <String, Object?>{
        'Common': {
          '1': {'timeEnergyMax': 12, 'demonTowerChallengeNumMax': 5},
        },
        'DungeonTreasureShare': {
          '1400100': {'challengeNumMax': 10},
        },
        'WorldBossHelper': {
          '1': {'challengeNumMax': 5},
        },
      };

  Object? Function(String) tableFn([Map<String, Object?>? t]) =>
      (name) => (t ?? tableMap())[name];

  group('时光能量即将溢出（energy > 10，/上限 取 Common.timeEnergyMax）', () {
    test('10 及以下不提醒', () {
      expect(timeEnergyReminder(energy: 10, max: 12), isNull);
      expect(timeEnergyReminder(energy: 0, max: 12), isNull);
    });

    test('11 起提醒，文案带上限', () {
      final r = timeEnergyReminder(energy: 11, max: 12)!;
      expect(r.id, 'timeEnergy');
      expect(r.title, '时光能量即将溢出');
      expect(r.message, '时光能量 11/12，建议尽快兑换');
      expect(r.action, ReminderAction.openBag);
    });

    test('上限取不到（无表）不显示', () {
      expect(timeEnergyReminder(energy: 12, max: null), isNull);
    });
  });

  group('蛮荒次数已满（remainCnt >= 上限 10）', () {
    test('未满不提醒', () {
      expect(dungeonTreasureReminder(remainCnt: 9, max: 10), isNull);
    });

    test('恰好等于上限就提醒（边界）', () {
      final r = dungeonTreasureReminder(remainCnt: 10, max: 10)!;
      expect(r.message, '蛮荒次数已满（10/10），请及时使用');
      expect(r.action, ReminderAction.none);
    });

    test('remainCnt / 上限取不到都不显示', () {
      expect(dungeonTreasureReminder(remainCnt: null, max: 10), isNull);
      expect(dungeonTreasureReminder(remainCnt: 10, max: null), isNull);
    });
  });

  group('镇妖塔 / 十绝阵 / 世界 boss 次数已满', () {
    test('镇妖塔：4 不提醒，5 提醒（上限 5）', () {
      expect(demonTowerReminder(count: 4, max: 5), isNull);
      expect(demonTowerReminder(count: 5, max: 5)!.message,
          '镇妖塔次数已满（5/5），请及时使用');
    });

    test('十绝阵：4 不提醒，5 提醒（上限 = kHaloRewardCntMax）', () {
      expect(haloReminder(cnt: 4, max: kHaloRewardCntMax), isNull);
      expect(haloReminder(cnt: 5, max: kHaloRewardCntMax)!.message,
          '十绝阵次数已满（5/5），请及时使用');
    });

    test('世界 boss：4 不提醒，5 提醒（上限 5）', () {
      expect(worldBossReminder(count: 4, max: 5), isNull);
      expect(worldBossReminder(count: 5, max: 5)!.message,
          '世界 boss 次数已满（5/5），请及时使用');
    });

    test('上限取不到不显示', () {
      expect(demonTowerReminder(count: 9, max: null), isNull);
      expect(worldBossReminder(count: 9, max: null), isNull);
    });
  });

  group('reminderInputsOf（从镜像 + 表一处取值）', () {
    test('各字段按存档口径读出', () {
      final x = reminderInputsOf(
        {
          'energy': 11,
          'dungeonTreasure': {
            '1400100': {'remainCnt': 10},
          },
          'demonTower': {'count': 5},
          'halo': {'haloRewardCnt': 5},
          'worldBoss': {'count': 5},
        },
        table: tableFn(),
      );
      expect(x.energy, 11);
      expect(x.timeEnergyMax, 12);
      expect(x.dungeonTreasureRemain, 10);
      expect(x.dungeonTreasureMax, 10);
      expect(x.demonTowerCount, 5);
      expect(x.demonTowerMax, 5);
      expect(x.haloRewardCnt, 5);
      expect(x.haloMax, kHaloRewardCntMax);
      expect(x.worldBossCount, 5);
      expect(x.worldBossMax, 5);
    });

    test('服务端把数字下发成字符串也能读（asInt 容错）', () {
      final x = reminderInputsOf(
        {
          'energy': '11',
          'demonTower': {'count': '5'},
        },
        table: tableFn(),
      );
      expect(x.energy, 11);
      expect(x.demonTowerCount, 5);
    });

    test('表缺失时上限为 null（不猜）', () {
      final x = reminderInputsOf({'energy': 11}, table: tableFn(<String, Object?>{}));
      expect(x.timeEnergyMax, isNull);
      expect(x.dungeonTreasureMax, isNull);
      expect(x.demonTowerMax, isNull);
      expect(x.worldBossMax, isNull);
    });
  });

  group('remindersOf（汇总顺序 + 全不满足为空）', () {
    test('五条都满足时按展示顺序给出', () {
      final x = reminderInputsOf(
        {
          'energy': 11,
          'dungeonTreasure': {
            '1400100': {'remainCnt': 10},
          },
          'demonTower': {'count': 5},
          'halo': {'haloRewardCnt': 5},
          'worldBoss': {'count': 5},
        },
        table: tableFn(),
      );
      expect(
        remindersOf(x).map((r) => r.id).toList(),
        ['timeEnergy', 'dungeonTreasure', 'demonTower', 'halo', 'worldBoss'],
      );
    });

    test('全部未达上限 → 空列表', () {
      final x = reminderInputsOf(
        {
          'energy': 10,
          'dungeonTreasure': {
            '1400100': {'remainCnt': 9},
          },
          'demonTower': {'count': 4},
          'halo': {'haloRewardCnt': 4},
          'worldBoss': {'count': 4},
        },
        table: tableFn(),
      );
      expect(remindersOf(x), isEmpty);
    });

    test('无 info（未进档）→ 空列表（不猜）', () {
      expect(remindersOf(reminderInputsOf(null, table: tableFn())), isEmpty);
    });
  });
}
