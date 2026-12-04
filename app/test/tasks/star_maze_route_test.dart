import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/tasks/star_maze_route.dart';

/// 星斗幻境路线规划：只看节点类型（看不到奖励），一次规划到妖王。
void main() {
  /// 5 行小地图（最后一行是妖王）。
  ///
  /// ```text
  /// row0  101 201
  /// row1  201 401
  /// row2  301 202
  /// row3  201 501
  /// row4  203   0
  /// ```
  final map5 = <List<List<int>>>[
    <List<int>>[
      <int>[0, 1],
      <int>[1],
    ],
    <List<int>>[
      <int>[0],
      <int>[1],
    ],
    <List<int>>[
      <int>[0, 1],
      <int>[1],
    ],
    <List<int>>[
      <int>[0],
      <int>[0],
    ],
    <List<int>>[<int>[], <int>[]],
  ];
  final ev5 = <List<List<int>>>[
    <List<int>>[
      <int>[101, 1],
      <int>[201, 101],
    ],
    <List<int>>[
      <int>[201, 201],
      <int>[401, 40101],
    ],
    <List<int>>[
      <int>[301, 1],
      <int>[202, 651],
    ],
    <List<int>>[
      <int>[201, 1401],
      <int>[501, 601451],
    ],
    <List<int>>[
      <int>[203, 1601],
      <int>[0, 0],
    ],
  ];

  group('节点评分', () {
    test('温泉 > 问号 > 精英 > 宝箱 > 小怪 > 空；不明事件为负', () {
      final hot = starMazeNodeValue(
        type: kMazeNodeHotSpring,
        param: 40101,
        row: 1,
        rows: 5,
        chapter: 1,
      );
      final quiz = starMazeNodeValue(
        type: kMazeNodeQuiz,
        param: 1,
        row: 1,
        rows: 5,
        chapter: 1,
      );
      final elite = starMazeNodeValue(
        type: kMazeNodeElite,
        param: 1,
        row: 1,
        rows: 5,
        chapter: 1,
      );
      final box = starMazeNodeValue(
        type: kMazeNodeBoxA,
        param: 1,
        row: 1,
        rows: 5,
        chapter: 1,
      );
      final monster = starMazeNodeValue(
        type: kMazeNodeMonster,
        param: 1,
        row: 1,
        rows: 5,
        chapter: 1,
      );
      final empty = starMazeNodeValue(
        type: kMazeNodeEmpty,
        param: 0,
        row: 1,
        rows: 5,
        chapter: 1,
      );
      final unknown = starMazeNodeValue(
        type: kMazeNodeEmpty,
        param: 20002,
        row: 1,
        rows: 5,
        chapter: 1,
      );
      expect(hot, greaterThan(quiz));
      expect(quiz, greaterThan(elite));
      expect(elite, greaterThan(box));
      expect(box, greaterThan(monster));
      expect(empty, 0);
      expect(unknown, lessThan(0));
    });

    test('商店：每章最后两行 / 第 3 章加分', () {
      int shopAt(int row, int chapter) => starMazeNodeValue(
            type: kMazeNodeShop,
            param: 1,
            row: row,
            rows: 11,
            chapter: chapter,
          );
      expect(shopAt(5, 1), 30);
      expect(shopAt(9, 1), 60, reason: '倒数第二行');
      expect(shopAt(10, 1), 60, reason: '最后一行');
      expect(shopAt(5, 3), 60, reason: '第 3 章全程');
    });
  });

  group('规划', () {
    test('入口（无 pos）：挑出一条问号 + 温泉 + 精英 + 宝箱最多的路线', () {
      final plan = starMazePlanRoute(
        map: map5,
        events: ev5,
        from: null,
        stamina: 100,
        chapter: 1,
      )!;
      expect(plan.path, <StarMazeNode>[
        const StarMazeNode(0, 0),
        const StarMazeNode(1, 1),
        const StarMazeNode(2, 1),
        const StarMazeNode(3, 1),
        const StarMazeNode(4, 0),
      ]);
      expect(plan.steps, 5);
      expect(plan.hotSprings, 1);
      expect(plan.battles, 2, reason: '精英 + 妖王');
      expect(plan.staminaShort, isFalse);
    });

    test('半途接手：从脚下这一格的下一行开始，不含脚下', () {
      final plan = starMazePlanRoute(
        map: map5,
        events: ev5,
        from: const StarMazeNode(2, 1),
        stamina: 100,
        chapter: 1,
      )!;
      expect(plan.path, <StarMazeNode>[
        const StarMazeNode(3, 1),
        const StarMazeNode(4, 0),
      ]);
      expect(plan.steps, 2);
    });

    test('体力不够时宁可少拿奖励，也要选带温泉的路线', () {
      // row0 左 401 / 右 202；row1 左 202 / 右 201；row2 妖王。
      final map = <List<List<int>>>[
        <List<int>>[
          <int>[0],
          <int>[1],
        ],
        <List<int>>[
          <int>[0],
          <int>[0],
        ],
        <List<int>>[<int>[], <int>[]],
      ];
      final events = <List<List<int>>>[
        <List<int>>[
          <int>[401, 40101],
          <int>[202, 651],
        ],
        <List<int>>[
          <int>[201, 201],
          <int>[202, 652],
        ],
        <List<int>>[
          <int>[203, 1601],
          <int>[0, 0],
        ],
      ];
      final rich = starMazePlanRoute(
        map: map,
        events: events,
        from: null,
        stamina: 100,
        chapter: 1,
      )!;
      expect(rich.path.first, const StarMazeNode(0, 1), reason: '体力够 → 多打精英');

      final tight = starMazePlanRoute(
        map: map,
        events: events,
        from: null,
        stamina: 0,
        chapter: 1,
      )!;
      expect(tight.path.first, const StarMazeNode(0, 0), reason: '体力不够 → 先走温泉');
      expect(tight.hotSprings, 1);
      expect(tight.staminaShort, isFalse);
    });

    test('已经在妖王行 → 空路线', () {
      final plan = starMazePlanRoute(
        map: map5,
        events: ev5,
        from: const StarMazeNode(4, 0),
        stamina: 10,
        chapter: 1,
      )!;
      expect(plan.path, isEmpty);
    });

    test('没有任何通路 → null', () {
      final map = <List<List<int>>>[
        <List<int>>[<int>[]],
        <List<int>>[<int>[]],
      ];
      final events = <List<List<int>>>[
        <List<int>>[
          <int>[201, 1],
        ],
        <List<int>>[
          <int>[203, 1601],
        ],
      ];
      expect(
        starMazePlanRoute(
          map: map,
          events: events,
          from: null,
          stamina: 100,
          chapter: 1,
        ),
        isNull,
      );
    });
  });

  group('回包 / 配置解析', () {
    test('map/event 必须是三层列表', () {
      expect(starMazeGrid(null), isNull);
      expect(starMazeGrid(<Object?>[1, 2]), isNull);
      expect(
        starMazeGrid(<Object?>[
          <Object?>[
            <Object?>[1, 2],
          ],
        ]),
        <List<List<int>>>[
          <List<int>>[
            <int>[1, 2],
          ],
        ],
      );
      expect(starMazeTypeAt(ev5, 0, 0), 101);
      expect(starMazeParamAt(ev5, 1, 1), 40101);
      expect(starMazeTypeAt(ev5, 99, 0), 0);
    });

    test('initialize / deleteProp', () {
      expect(
        starMazeInitialize('100,100;101,100'),
        <int, int>{100: 100, 101: 100},
      );
      expect(starMazeInitialize('101,50'), <int, int>{101: 50});
      expect(starMazeInitialize(null), isEmpty);
      expect(starMazeStepCost('101,5'), 5);
      expect(starMazeStepCost('100,3'), kMazeStepStamina, reason: '只认体力');
    });
  });
}
