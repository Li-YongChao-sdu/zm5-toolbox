import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/services/dungeon_catalog.dart';
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/tasks/task.dart';

/// `services/dungeon_catalog.dart` 门面：转出的服务侧符号行为与原实现同源。
void main() {
  group('dungeonFightDefaults（转出）', () {
    test('有星级行 → 按星级阈值打折；缺表 / mid<=0 / 认不出分组 → 兜底 60±10', () {
      Object? tbl(String s) => switch (s) {
            'DungeonGrade' => <String, Object?>{
                '40010': <String, Object?>{'id': 40010, 'star_time': 300},
              },
            _ => null,
          };
      final d = dungeonFightDefaults(tbl, 40010);
      expect(d.clearSec, 240); // 300 * 80%
      expect(d.jitterSec, 30); // 300 * 10%
      expect(d.hpPct, 90);
      expect(d.hpJitterPct, 5);

      final miss = dungeonFightDefaults(tbl, 999999);
      expect(miss.clearSec, 60);
      expect(miss.jitterSec, 10);

      final zero = dungeonFightDefaults(null, 0);
      expect(zero.clearSec, 60);
      expect(zero.jitterSec, 10);
    });
  });

  group('chainHasBothSides（转出）', () {
    Object? tbl(String s) => s == 'DungeonRoute'
        ? <String, Object?>{
            'levels': <String, Object?>{
              '1': <String, Object?>{'main': <Object?>[2]},
            },
            'mobOnly': <String, Object?>{'1': true},
            'bossOnly': <String, Object?>{'2': true},
          }
        : null;

    test('链上小怪 + boss 两边都有 → true', () {
      expect(chainHasBothSides(tbl, 1), isTrue);
    });

    test('只有一边 → false', () {
      Object? only(String s) => s == 'DungeonRoute'
          ? <String, Object?>{
              'levels': <String, Object?>{
                '1': <String, Object?>{'main': <Object?>[2]},
              },
              'mobOnly': <String, Object?>{'1': true, '2': true},
            }
          : null;
      expect(chainHasBothSides(only, 1), isFalse);
    });

    test('缺表 / mid<=0 → false（不猜）', () {
      expect(chainHasBothSides(null, 1), isFalse);
      expect(chainHasBothSides(tbl, 0), isFalse);
    });
  });

  group('buildDungeonCatalog（转出）', () {
    test('搭出分层目录并可回查', () {
      Object? t(String s) => s == 'Dungeon'
          ? <String, Object?>{
              '1': <String, Object?>{
                'id': 1, 'name': '碧玉径', 'isShowList': 0, 'difficult': 0,
                'needLevel': 1, 'prevId': '-1', 'nextId': 2,
                'mapURL': 'No_1-1_V283', 'closeType': 2,
              },
            }
          : null;
      final cat = buildDungeonCatalog(DailyContext(
        slot: SlotInfo(index: 0, roleLevel: 10),
        serverTime: DateTime(2026, 10, 16),
        catalog: FunctionOpenCatalog(),
        questMap: const {},
        passedLevels: const {},
        monthCardData: null,
        liveness: 0,
        tables: t,
      ));
      expect(cat, isA<DungeonCatalog>());
      expect(cat.byId(1)!.name, '碧玉径');
      expect(cat.byId(999), isNull);
    });
  });

  test('转出的常量 / 档位定义可用', () {
    expect(kDungeonConsumables, isNotEmpty);
  });

  group('道具消耗：回元露（道具栏） vs 还魂丹（复活）', () {
    Object? tbl(String s) => switch (s) {
          'Common' => <String, Object?>{
              '1': <String, Object?>{'pvpDungeonId': '50100;50090;50040'},
            },
          // 镇妖塔塔层：倒计时不在 Dungeon.custom，而在 DungeonTower.countdown
          'DungeonTower' => <String, Object?>{
              '300032': <String, Object?>{
                'id': 300032,
                'dungeonID': 1000305,
                'countdown': 55,
              },
            },
          'Dungeon' => <String, Object?>{
              '1': <String, Object?>{'id': 1},
              // 活动 boss 普通/噩梦：canTakeItem **都是 0**（不作为判据），差别只在
              // fixedAttribute —— 所以普通不能用回元露、噩梦能用（用户实测）。
              '500107': <String, Object?>{
                'id': 500107,
                'canTakeItem': 0,
                'fixedAttribute': 1,
                'canTakeMonsterCard': 1,
              },
              '500108': <String, Object?>{
                'id': 500108,
                'canTakeItem': 0,
                'fixedAttribute': 0,
                'canTakeMonsterCard': 1,
              },
              // 福禄寿三关：福星/禄星能用回元露（妖王帖不能），寿星 isShou 全不能
              '200101': <String, Object?>{'id': 200101, 'canTakeMonsterCard': 0},
              '200201': <String, Object?>{'id': 200201, 'canTakeMonsterCard': 0},
              '200301': <String, Object?>{'id': 200301, 'canTakeMonsterCard': 0},
              '40010': <String, Object?>{'id': 40010, 'canTakeMonsterCard': 0},
              '4010': <String, Object?>{'id': 4010, 'canTakeMonsterCard': 1},
              '50020': <String, Object?>{'id': 50020},
              '800101': <String, Object?>{'id': 800101},
              '1300101': <String, Object?>{'id': 1300101},
              '1100101': <String, Object?>{'id': 1100101},
              '1410101': <String, Object?>{'id': 1410101},
              '90001': <String, Object?>{'id': 90001, 'type': 16},
              '900101': <String, Object?>{'id': 900101},
              '50100': <String, Object?>{'id': 50100},
              '50090': <String, Object?>{'id': 50090},
              '1500101': <String, Object?>{
                'id': 1500101,
                'custom': '{"s":{"countdownMode":3}}',
              },
              '1000305': <String, Object?>{'id': 1000305}, // 塔层（倒计时见 DungeonTower）
            },
          _ => null,
        };

    test('普通刷图关 / 福星 / 活动boss 噩梦 → 有道具栏（回元露可用）', () {
      expect(dungeonItemBarUsable(tbl, 1), isTrue);
      expect(dungeonItemBarUsable(tbl, 4010), isTrue);
      expect(dungeonItemBarUsable(tbl, 200101), isTrue); // 福星（实测能用回元露）
      expect(dungeonItemBarUsable(tbl, 200201), isTrue); // 禄星
      // **活动 boss 噩梦能用**（用户 2026-10-18 实测）：它的 `canTakeItem` 也是 0，
      // 所以 `canTakeItem` **不是**判据；差别在 `fixedAttribute`（普通=1、噩梦=0）。
      expect(dungeonItemBarUsable(tbl, 500108), isTrue);
    });

    test('活动 boss 普通关（`fixedAttribute=1`）→ 没有道具栏', () {
      expect(dungeonItemBarUsable(tbl, 500107), isFalse);
    });

    test('福禄寿—寿星（200301，官方 isShou）→ 没有道具栏', () {
      expect(dungeonItemBarUsable(tbl, 200301), isFalse);
    });

    test('竞技场 / 联盟boss / 世界boss / 通天 / 单人三人 / 轮回 / 宠物爬塔 / isPvP → 没有道具栏', () {
      expect(dungeonItemBarUsable(tbl, 50020), isFalse);
      expect(dungeonItemBarUsable(tbl, 800101), isFalse);
      expect(dungeonItemBarUsable(tbl, 1300101), isFalse);
      expect(dungeonItemBarUsable(tbl, 1100101), isFalse);
      expect(dungeonItemBarUsable(tbl, 1410101), isFalse);
      expect(dungeonItemBarUsable(tbl, 90001), isFalse); // islh
      expect(dungeonItemBarUsable(tbl, 900101), isFalse); // isPetTower
      expect(dungeonItemBarUsable(tbl, 50100), isFalse); // isPvP 名单
      expect(dungeonItemBarUsable(tbl, 50090), isFalse);
    });

    test('倒计时关 → 没有道具栏（`Dungeon.custom` 与 `DungeonTower.countdown` 两处都看）', () {
      expect(dungeonItemBarUsable(tbl, 1500101), isFalse); // custom.s.countdownMode>0
      // 镇妖塔塔层：Dungeon.custom 里**没有** countdownMode，倒计时在 DungeonTower
      expect(dungeonTowerCountdown(tbl, 1000305), 55);
      expect(dungeonItemBarUsable(tbl, 1000305), isFalse);
      expect(dungeonTowerCountdown(tbl, 1), 0); // 不是塔层 → 不表态
    });

    test('Boss卡（妖王帖）：道具栏能用 **且** `canTakeMonsterCard=1` 才可用（两道闸）', () {
      expect(dungeonBossCardUsable(tbl, 40010), isFalse); // 道具栏能用，但卡片被禁
      expect(dungeonBossCardUsable(tbl, 4010), isTrue); // 两道都过
      // 福禄寿：回元露能用、妖王帖不能用（`canTakeMonsterCard=0`）—— 你实测的正是这个
      expect(dungeonBossCardUsable(tbl, 200101), isFalse);
      // 活动 boss 噩梦：两道都过 → **妖王帖也能用**（与用户实测一致）
      expect(dungeonBossCardUsable(tbl, 500108), isTrue);
      // 活动 boss 普通：道具栏都关着 → 卡片也关
      expect(dungeonBossCardUsable(tbl, 500107), isFalse);
      expect(dungeonBossCardUsable(tbl, 999999), isTrue); // 判不了 → 不误判
      expect(dungeonBossCardUsable(null, 1), isTrue);
    });

    test('候选清单：只列背包里有的；没道具栏的关只给还魂丹；背包空 → 空；拿不到背包 → 默认', () {
      DailyContext c(int? Function(String)? bag) => DailyContext(
            slot: SlotInfo(index: 0),
            serverTime: DateTime(2026, 10, 18),
            catalog: FunctionOpenCatalog(),
            questMap: const <int, dynamic>{},
            passedLevels: const {},
            monthCardData: null,
            liveness: 0,
            tables: tbl,
            bagCount: bag,
          );
      // 背包里只有「回元露六品」和「还魂丹」
      final opts = dungeonConsumableOptions(
        c((id) => id == '101009006' ? 3 : (id == kReviveItemId ? 1 : 0)),
        1,
      );
      expect(opts, <String>['101009006', kReviveItemId]);
      // 福星（回元露能用）→ 回元露照样出现
      expect(dungeonConsumableOptions(c((id) => 5), 200101),
          contains('101009006'));
      // 活动 boss 普通（没道具栏）→ 回元露不出现，只留还魂丹
      expect(dungeonConsumableOptions(c((id) => 5), 500107),
          <String>[kReviveItemId]);
      // 背包里一件都没有 → 空清单（界面会提示）
      expect(dungeonConsumableOptions(c((id) => 0), 1), isEmpty);
      // **拿不到背包**（`bagCount` 本身是 null）→ 默认清单（判不了就都给）
      expect(dungeonConsumableOptions(c(null), 1), kDungeonConsumables);
    });

    test('判不了（这一关不在表里 / 表缺 / mid<=0）→ true（不误判成"不能用"）', () {
      expect(dungeonItemBarUsable(tbl, 999999), isTrue);
      expect(dungeonItemBarUsable(null, 1), isTrue);
      expect(dungeonItemBarUsable(tbl, 0), isTrue);
    });

    test('候选清单：回元露在前、还魂丹在最后，且还魂丹不算"回元露"', () {
      expect(kDungeonConsumables, isNotEmpty);
      expect(kDungeonConsumables.first, kRecoverConsumables.first);
      expect(kDungeonConsumables.last, kReviveItemId);
      expect(kRecoverConsumables.contains(kReviveItemId), isFalse);
    });
  });
}
