import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/tasks/star_maze_priority.dart';

/// 星斗幻境「幻境秘宝」优先级表（用户 2026-10-25 拍板：按加伤害多排序）。
void main() {
  const props = <String, Object?>{
    '10042': <String, Object?>{'id': 10042, 'type': 3, 'lvMax': 5, 'career': 0, 'quality': 4},
    '10001': <String, Object?>{'id': 10001, 'type': 3, 'lvMax': 4, 'career': 0, 'quality': 1},
    '10025': <String, Object?>{'id': 10025, 'type': 3, 'lvMax': 1, 'career': 0, 'quality': 1},
    '20006': <String, Object?>{'id': 20006, 'type': 3, 'lvMax': 1, 'career': 1, 'quality': 2},
    '20083': <String, Object?>{'id': 20083, 'type': 3, 'lvMax': 9, 'career': 8, 'quality': 4},
    '6001': <String, Object?>{'id': 6001, 'type': 5, 'lvMax': 0, 'number': -10},
    '5001': <String, Object?>{'id': 5001, 'type': 5, 'lvMax': 0, 'number': 10},
    '1006': <String, Object?>{'id': 1006, 'type': 4, 'lvMax': 0},
  };

  group('分档', () {
    test('S 档：用户点名的 10 件', () {
      for (final id in <int>[
        10025, 10039, 10042, 10047, 10053, 10057, 10061, 10064, 10070, 10074,
      ]) {
        expect(starMazeBaseScore(id), kStarMazeScoreS, reason: '$id 应为 S');
      }
    });

    test('A / B / C / D / E 各就各位', () {
      expect(starMazeBaseScore(20087), kStarMazeScoreA, reason: '瑶瑶强专属');
      expect(starMazeBaseScore(10046), kStarMazeScoreA, reason: '白骨冥甲');
      expect(starMazeBaseScore(20078), kStarMazeScoreB, reason: '好运铃铛');
      expect(starMazeBaseScore(20006), kStarMazeScoreC, reason: '救命猴毛');
      expect(starMazeBaseScore(10001), kStarMazeScoreD, reason: '攻击魔石');
      expect(starMazeBaseScore(6001), kStarMazeScoreE, reason: '扣体力');
      expect(starMazeBaseScore(1006), kStarMazeScoreE, reason: '临时中毒');
    });

    test('馒头 / 星币平时是 D 档', () {
      expect(starMazeBaseScore(5001), kStarMazeScoreBread);
      expect(starMazeBaseScore(7004), kStarMazeScoreCoin);
    });

    test('表里没列到的新道具按 type/career/quality 兜底', () {
      expect(
        starMazeBaseScore(
          99999,
          <Object?, Object?>{'id': 99999, 'type': 4},
        ),
        kStarMazeScoreE,
        reason: '临时状态',
      );
      expect(
        starMazeBaseScore(
          99998,
          <Object?, Object?>{'id': 99998, 'type': 3, 'career': 0, 'quality': 1},
        ),
        kStarMazeScoreD,
        reason: '未知宝石',
      );
      expect(
        starMazeBaseScore(
          99997,
          <Object?, Object?>{'id': 99997, 'type': 3, 'career': 2, 'quality': 4},
        ),
        kStarMazeScoreC,
        reason: '未知专属先按弱专属',
      );
    });
  });

  group('满级 / 已拥有', () {
    test('lvMax == 1 且已拿到 → 归零（用户拍板：不可叠级的不再选）', () {
      expect(
        starMazePickScore(
          subType: 10025,
          propTable: props,
          owned: const <int, int>{10025: 1},
          stamina: 100,
          stepsLeft: 0,
        ),
        kStarMazeScoreE,
      );
      expect(
        starMazePickScore(
          subType: 10025,
          propTable: props,
          owned: const <int, int>{},
          stamina: 100,
          stepsLeft: 0,
        ),
        kStarMazeScoreS,
      );
    });

    test('可叠级（lvMax > 1）拿到过也不降分', () {
      expect(
        starMazePickScore(
          subType: 10042,
          propTable: props,
          owned: const <int, int>{10042: 1},
          stamina: 100,
          stepsLeft: 0,
        ),
        kStarMazeScoreS,
      );
      expect(
        starMazePickScore(
          subType: 10042,
          propTable: props,
          owned: const <int, int>{10042: 5},
          stamina: 100,
          stepsLeft: 0,
        ),
        kStarMazeScoreE,
        reason: '叠到 lvMax 也算满',
      );
    });

    test('20083 九尾续魂心：官方特判「有 1 件就算满」', () {
      expect(starMazeMaxLevel(20083, props['20083'] as Map<Object?, Object?>), 1,
          reason: '表里写 9，官方按「有 1 件就算满」');
      expect(
        starMazePickScore(
          subType: 20083,
          propTable: props,
          owned: const <int, int>{20083: 1},
          stamina: 100,
          stepsLeft: 0,
        ),
        kStarMazeScoreE,
      );
      expect(
        starMazeMaxed(20083, propTable: props, owned: const <int, int>{20083: 1}),
        isTrue,
      );
    });
  });

  group('体力吃紧抬馒头', () {
    test('体力够 → 馒头还是 D；不够 → 压过 S', () {
      expect(
        starMazePickScore(
          subType: 5001,
          propTable: props,
          owned: const <int, int>{},
          stamina: 100,
          stepsLeft: 2,
        ),
        kStarMazeScoreBread,
      );
      expect(
        starMazePickScore(
          subType: 5001,
          propTable: props,
          owned: const <int, int>{},
          stamina: 10,
          stepsLeft: 5,
        ),
        kStarMazeScoreBread + kStarMazeScoreBreadBoost,
      );
      expect(
        starMazeStaminaTight(stamina: 10, stepsLeft: 5),
        isTrue,
      );
      expect(
        starMazeStaminaTight(stamina: 100, stepsLeft: 5),
        isFalse,
      );
    });
  });

  group('候选选择', () {
    test('挑分数最高的下标；同分取靠前的', () {
      expect(
        starMazeBestIndex(
          <int>[10001, 10042, 20078],
          propTable: props,
          stamina: 100,
          stepsLeft: 0,
        ),
        1,
      );
      expect(
        starMazeBestIndex(<int>[10001, 10001], propTable: props),
        0,
      );
    });

    test('全是满级物品也返回 0（协议必须选一个）', () {
      expect(
        starMazeBestIndex(
          <int>[10025],
          propTable: props,
          owned: const <int, int>{10025: 1},
        ),
        0,
      );
      expect(starMazeBestIndex(<int>[]), 0);
    });
  });
}
