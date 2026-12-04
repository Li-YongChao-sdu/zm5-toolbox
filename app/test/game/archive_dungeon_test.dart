import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/game/archive.dart';

/// 副本进度取数：`info.dungeon` / `info.chapter.dungeon`（Map 或 List 两种形状）。
void main() {
  group('archive 副本进度', () {
    test('Map 形状：passNum / dailyCount', () {
      final info = <String, Object?>{
        'dungeon': <String, Object?>{
          '30060': {'passNum': 2, 'dailyCount': 1},
          '16': {'passNum': 0, 'dailyCount': 0},
        },
      };
      expect(passedLevelsOf(info), {30060: 2, 16: 0});
      expect(dungeonDailyOf(info), {30060: 1, 16: 0});
    });

    test('List 形状 + chapter.dungeon', () {
      final info = <String, Object?>{
        'chapter': <String, Object?>{
          'dungeon': <Object?>[
            {'id': 200101, 'passNum': 1, 'dailyCount': 3},
          ],
        },
      };
      expect(passedLevelsOf(info), {200101: 1});
      expect(dungeonDailyOf(info), {200101: 3});
    });

    test('无 info → null（未知，不是"没打过"）', () {
      expect(passedLevelsOf(null), isNull);
      expect(dungeonDailyOf(null), isNull);
      expect(dungeonStarsOf(null), isNull);
    });

    test('dungeonStarsOf：Map 形状取 star；List 形状 + chapter.dungeon 都对', () {
      final mapShape = <String, Object?>{
        'dungeon': <String, Object?>{
          '30060': {'passNum': 2, 'dailyCount': 1, 'star': 3},
          '16': {'passNum': 0, 'dailyCount': 0, 'star': 0},
        },
      };
      expect(dungeonStarsOf(mapShape), {30060: 3, 16: 0});

      final listShape = <String, Object?>{
        'chapter': <String, Object?>{
          'dungeon': <Object?>[
            {'id': 200101, 'star': 2},
            {'id': 200102, 'star': 0},
          ],
        },
      };
      expect(dungeonStarsOf(listShape), {200101: 2, 200102: 0});

      // 没带 star 的行 → 0（不猜），别炸。
      expect(dungeonStarsOf(<String, Object?>{
        'dungeon': <String, Object?>{
          '7': {'passNum': 1},
        },
      }), {7: 0});
    });

    test('dungeonTreasureOf：shareId → remainCnt', () {
      final info = <String, Object?>{
        'dungeonTreasure': <String, Object?>{
          '1400200': {'remainCnt': 0, 't': 1791734400000},
          '1400100': {'remainCnt': 8},
        },
      };
      expect(dungeonTreasureOf(info), {1400200: 0, 1400100: 8});
      expect(dungeonTreasureOf(<String, Object?>{}), isEmpty);
      expect(dungeonTreasureOf(null), isNull);
    });
  });

  // 存档任务按 `taskClass` 分桶（官方 TaskDataVo.label 的存档侧口径）：
  // 盛典 84 / 每日 97 / 新人养成 95 等；`dragon_treasure` / `holiday_welfare` /
  // `white_dragon` 三条规则都靠它取「进行中/可领」任务。
  group('questsOfClass / questIdsWithStatus（任务分桶）', () {
    final questMap = <int, dynamic>{
      1: <String, Object?>{'id': 1, 'taskClass': 84, 'status': 3},
      2: <String, Object?>{'id': 2, 'taskClass': 84, 'status': 1},
      3: <String, Object?>{'id': 3, 'taskClass': 95, 'status': 2},
      // 服务端会把数字下发成字符串（4399 老毛病）—— 同样要认。
      4: <String, Object?>{'id': '4', 'taskClass': '84', 'status': '3'},
    };

    test('null → 空列表（拿不到存档不猜）', () {
      expect(questsOfClass(null, 84), isEmpty);
      expect(questIdsWithStatus(null, 84, 3), isEmpty);
    });

    test('按 taskClass 筛、按 id 升序；字符串数值也认', () {
      expect(questsOfClass(questMap, 84).map((q) => q.id).toList(), <int>[1, 2, 4]);
      expect(questsOfClass(questMap, 95).map((q) => q.id).toList(), <int>[3]);
      expect(questIdsWithStatus(questMap, 84, 3), <int>[1, 4]);
      expect(questIdsWithStatus(questMap, 95, 2), <int>[3]);
      expect(questIdsWithStatus(questMap, 84, 99), isEmpty, reason: '没有这个状态');
    });

    test('缺 id → 用 Map 键兜底；缺 status → 0；缺 taskClass / 非 Map 值跳过', () {
      final m = <int, dynamic>{
        10: <String, Object?>{'taskClass': 84, 'status': 1}, // 缺 id → 用键 10
        11: <String, Object?>{'taskClass': 84}, // 缺 status → 0
        12: '不是对象', // 非 Map → 跳过
        13: <String, Object?>{'status': 2}, // 缺 taskClass → 不在桶里
        14: <String, Object?>{'taskClass': 95, 'status': 1}, // 别的桶
      };
      expect(questsOfClass(m, 84).map((q) => q.id).toList(), <int>[10, 11]);
      expect(questsOfClass(m, 84).map((q) => q.status).toList(), <int>[1, 0]);
    });
  });

  group('联盟 / 斗宠阵容判据的兜底', () {
    test('inUnionOf：无 info / 无 league / league 非对象 / leagueId 空 → false', () {
      expect(inUnionOf(null), isFalse);
      expect(inUnionOf(<String, Object?>{}), isFalse);
      expect(inUnionOf(<String, Object?>{'league': 'nope'}), isFalse);
      expect(
        inUnionOf(<String, Object?>{
          'league': <String, Object?>{'leagueId': ''},
        }),
        isFalse,
        reason: '空串 = 不在联盟（官方 UnionManager.myUnionId != ""）',
      );
      expect(
        inUnionOf(<String, Object?>{
          'league': <String, Object?>{'leagueId': null},
        }),
        isFalse,
      );
    });

    test('inUnionOf：leagueId 非空（字符串 / 数字都行）→ true', () {
      expect(
        inUnionOf(<String, Object?>{
          'league': <String, Object?>{'leagueId': '42'},
        }),
        isTrue,
      );
      expect(
        inUnionOf(<String, Object?>{
          'league': <String, Object?>{'leagueId': 42},
        }),
        isTrue,
      );
    });

    test('petArenaLineupOf：petTeam 非数组 / 缺失 → null（判不了）；数组 → 条数', () {
      expect(petArenaLineupOf(null), isNull);
      expect(petArenaLineupOf(<String, Object?>{}), isNull);
      expect(petArenaLineupOf(<String, Object?>{'petTeam': 'oops'}), isNull);
      expect(petArenaLineupOf(<String, Object?>{'petTeam': <Object?>[]}), 0);
      expect(
        petArenaLineupOf(<String, Object?>{'petTeam': <Object?>['a', 'b', 'c']}),
        3,
      );
    });

    test('petMaxLevelOf：List 旧形状也兼容；坏行跳过，等级字符串也认', () {
      expect(
        petMaxLevelOf(<String, Object?>{
          'bag': <String, Object?>{
            'pet': <Object?>[
              <String, Object?>{'level': 5},
              <String, Object?>{'level': '12'},
              '不是对象',
            ],
          },
        }),
        12,
      );
    });
  });
}
