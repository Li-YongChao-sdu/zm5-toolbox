import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/domain/fairy_trial.dart';

/// 幻兽派遣的纯数据层：
/// * 槽位三态（空闲 / 进行中 / 到点可领）与按位合并；
/// * 每日次数 = `FairySendHelp` − `everyDaySetting`；
/// * 幻兽配对（第一只按 `condition_1` 顺序取刚够用的低阶、第二只不同种类）；
/// * 偏好顺序 → 分值（第 1 位 9 分 … 第 9 位 1 分）；
/// * DP 阈值（基准值来自 `tools/fairy_trial_dp.py`，两边必须一致）。
void main() {
  const int now = 1790508800000;

  Map<String, Object?> slot({
    required int id,
    List<Map<String, Object?>> reward = const <Map<String, Object?>>[],
    List<String> fairy = const <String>[],
    int expired = 0,
  }) => <String, Object?>{
    'id': id,
    'reward': reward,
    'fairy': fairy,
    'createTime': now - 1000,
    'expiredTime': expired,
  };

  group('槽位', () {
    test('三态：空闲 / 进行中 / 到点可领', () {
      final slots = fairyTrialSlots(<String, Object?>{
        'fairyCollectData': <String, Object?>{
          '0': slot(
            id: 22,
            reward: <Map<String, Object?>>[
              <String, Object?>{'type': 'item', 'subType': '101035001', 'count': 2},
              <String, Object?>{'type': 'item', 'subType': '101037001', 'count': 2},
            ],
          ),
          '1': slot(id: 14, fairy: <String>['e1', 'e2'], expired: now + 60000),
          '2': slot(id: 19, fairy: <String>['e3', 'e4'], expired: now - 1000),
        },
      });
      expect(slots.length, 3);
      expect(slots[0].hasTask, isTrue);
      expect(slots[0].dispatched, isFalse);
      expect(slots[0].claimable(now), isFalse);
      expect(slots[0].items.length, 2);
      expect(slots[0].items.first.propId, '101035001');
      expect(slots[0].items.first.count, 2);

      expect(slots[1].running(now), isTrue);
      expect(slots[1].claimable(now), isFalse);
      expect(slots[1].remainMinutes(now), 1);

      expect(slots[2].claimable(now), isTrue);
      expect(slots[2].running(now), isFalse);
      expect(slots[2].remainMinutes(now), 0);
    });

    test('缺位补空、整档没有该键时也给 3 个空位', () {
      final slots = fairyTrialSlots(<String, Object?>{});
      expect(slots.length, 3);
      expect(slots.every((s) => !s.hasTask && !s.dispatched), isTrue);
    });

    test('回包按位合并：给 null 才清空，缺键不动别的位', () {
      final cur = <String, Object?>{
        '0': slot(id: 1),
        '1': slot(id: 2),
      };
      final merged = fairyTrialApplyCollectData(cur, <String, Object?>{
        '1': null,
        '2': slot(id: 3),
      });
      expect(merged.keys.toSet(), <String>{'0', '2'});
      // 回包一个键都没有 = 原样保留（不把棋盘擦成空）
      final keep = fairyTrialApplyCollectData(cur, <String, Object?>{});
      expect(keep.keys.toSet(), <String>{'0', '1'});
    });
  });

  group('每日次数', () {
    final help = <String, Object?>{
      '1': <String, Object?>{
        'stallNum': 3,
        'sendDayNum': 2,
        'refreshDayNum': 2,
        'level': '4;3;2;1',
        'probability': '0.03;0.05;0.13;0.79',
      },
    };

    test('没动过 = 2 次都还在', () {
      final c = fairyTrialCounts(<String, Object?>{}, help);
      expect(c.send, 2);
      expect(c.refresh, 2);
      expect(c.sendUsedUp, isFalse);
    });

    test('用掉 1 次派遣 / 2 次刷新', () {
      final c = fairyTrialCounts(<String, Object?>{
        'everyDaySetting': <String, Object?>{
          'fairySendDayNum': 1,
          'fairyRefreshDayNum': 2,
        },
      }, help);
      expect(c.send, 1);
      expect(c.refresh, 0);
    });

    test('表读不到按 2 / 2 兜底', () {
      final c = fairyTrialCounts(<String, Object?>{}, null);
      expect(c.send, 2);
      expect(c.refresh, 2);
    });

    test('等级概率与等级同序', () {
      final p = fairyTrialLevelProbability(help);
      expect(p[4], closeTo(0.03, 1e-9));
      expect(p[3], closeTo(0.05, 1e-9));
      expect(p[2], closeTo(0.13, 1e-9));
      expect(p[1], closeTo(0.79, 1e-9));
    });
  });

  group('配置行', () {
    final table = <String, Object?>{
      '5': <String, Object?>{
        'id': 5,
        'name': '击退妖猴',
        'level': 4,
        'cd': 240,
        'rewardId': '8001',
        'condition_1': '190090001_3;190090001_4;190090001_5',
        'condition_2': 4,
      },
      '2': <String, Object?>{
        'id': 2,
        'name': '星斗探险',
        'level': 3,
        'cd': 120,
        'rewardId': '8002;8003',
        'condition_1': '190040001_2;190040001_3',
        'condition_2': 3,
      },
    };

    test('按 id 升序、条件与奖励列表都解析出来', () {
      final list = fairyTrialTasks(table);
      expect(list.map((t) => t.id).toList(), <int>[2, 5]);
      expect(list[1].grade, 'S');
      expect(list[1].cdMinutes, 240);
      expect(list[1].durationMs, 240 * 60 * 1000);
      expect(list[1].needs.length, 3);
      expect(list[1].needs.first.species, '190090001');
      expect(list[1].needs.first.step, 3);
      expect(list[1].secondStep, 4);
      expect(list[0].rewardIds, <int>[8002, 8003]);
      expect(fairyTrialTaskOf(table, 5)?.name, '击退妖猴');
      expect(fairyTrialTaskOf(table, 99), isNull);
    });
  });

  group('幻兽配对', () {
    FairyTrialFairy f(String id, String species, int step) =>
        FairyTrialFairy(entityId: id, species: species, step: step, name: id);

    final task = fairyTrialTaskOf(<String, Object?>{
      '1': <String, Object?>{
        'id': 1,
        'level': 4,
        'cd': 240,
        'rewardId': '8001',
        'condition_1': '190040001_3',
        'condition_2': 4,
      },
    }, 1)!;

    test('第一只取刚够用的低阶，第二只不同种类', () {
      final pool = <FairyTrialFairy>[
        f('a1', '190040001', 3),
        f('a2', '190040001', 5),
        f('b1', '190090001', 4),
        f('c1', '190090001', 9),
      ];
      final pair = fairyTrialPair(task, pool)!;
      expect(pair, <String>['a1', 'b1']);
    });

    test('第一只阶不够 → 这条任务当没有', () {
      final pool = <FairyTrialFairy>[
        f('a1', '190040001', 2),
        f('b1', '190090001', 9),
      ];
      expect(fairyTrialPair(task, pool), isNull);
      expect(fairyTrialFeasible(task, pool), isFalse);
    });

    test('第二只只有同种类 → 接不了', () {
      final pool = <FairyTrialFairy>[
        f('a1', '190040001', 3),
        f('a2', '190040001', 5),
      ];
      expect(fairyTrialPair(task, pool), isNull);
    });

    test('第二只阶门槛不够 → 接不了', () {
      final pool = <FairyTrialFairy>[
        f('a1', '190040001', 3),
        f('b1', '190090001', 3),
      ];
      expect(fairyTrialPair(task, pool), isNull);
    });

    test('已被占用的排除', () {
      final pool = <FairyTrialFairy>[
        f('a1', '190040001', 3),
        f('b1', '190090001', 4),
      ];
      expect(
        fairyTrialPair(task, pool, used: <String>{'a1'}),
        isNull,
      );
    });

    test('池子来源：bag.fairy 的 Map / List 两种形状 + 1p/2p 身上装备', () {
      final info = <String, Object?>{
        'bag': <String, Object?>{
          'fairy': <String, Object?>{
            'e1': <String, Object?>{'entityId': 'e1', 'id': '190040001', 'step': 3},
          },
        },
        'p1': <String, Object?>{
          'equipments': <String, Object?>{'fairy': <String, Object?>{'entityId': 'e2', 'id': '190090001', 'step': 5}},
        },
      };
      final pool = fairyTrialPool(info);
      expect(pool.map((e) => e.entityId).toSet(), <String>{'e1', 'e2'});
      // 已被某个槽占用的不算
      final busy = fairyTrialPool(<String, Object?>{
        ...info,
        'fairyCollectData': <String, Object?>{
          '0': slot(id: 1, fairy: <String>['e1'], expired: now + 1000),
        },
      });
      expect(busy.map((e) => e.entityId).toList(), <String>['e2']);
    });
  });

  group('奖励偏好', () {
    test('默认顺序 = 9 个道具，第 1 位 9 分、最后 1 位 1 分', () {
      const order = kFairyTrialDefaultOrder;
      expect(order.length, 9);
      expect(fairyTrialScoreOfProp('101098001', order), 9);
      expect(fairyTrialScoreOfProp('101035001', order), 8);
      expect(fairyTrialScoreOfProp('101042005', order), 6);
      expect(fairyTrialScoreOfProp('101042001', order), 4);
      expect(fairyTrialScoreOfProp('101042004', order), 1);
      // 不在列表里 = 不要
      expect(fairyTrialScoreOfProp('101037001', order), 0);
    });

    test('一条任务按「最想要的那件」定分，副道具不叠', () {
      const order = kFairyTrialDefaultOrder;
      final items = <FairyTrialItem>[
        const FairyTrialItem(propId: '101035001', count: 2),
        const FairyTrialItem(propId: '101037001', count: 2),
      ];
      expect(fairyTrialScoreOf(items, order), 8);
    });

    test('用户改顺序 → 分值跟着变', () {
      final order = <String>['101042001', '101098001'];
      expect(fairyTrialScoreOfProp('101042001', order), 2);
      expect(fairyTrialScoreOfProp('101098001', order), 1);
    });

    test('方案里没配 / 配成空 → 回落默认顺序', () {
      expect(fairyTrialOrderOf(null), kFairyTrialDefaultOrder);
      expect(fairyTrialOrderOf(<String, Object?>{'order': <Object?>[]}), kFairyTrialDefaultOrder);
      expect(
        fairyTrialOrderOf(<String, Object?>{
          'order': <Object?>['101042001', '101042001', ''],
        }),
        <String>['101042001'],
      );
    });
  });

  group('抽奖分布', () {
    final taskTable = <String, Object?>{
      '1': <String, Object?>{
        'id': 1, 'level': 4, 'cd': 240, 'rewardId': '8001',
        'condition_1': '190040001_3', 'condition_2': 4,
      },
      '2': <String, Object?>{
        'id': 2, 'level': 3, 'cd': 120, 'rewardId': '8002;8003',
        'condition_1': '190040001_2', 'condition_2': 3,
      },
      '3': <String, Object?>{
        'id': 3, 'level': 1, 'cd': 30, 'rewardId': '8006',
        'condition_1': '190040001_1', 'condition_2': 1,
      },
    };
    final rewardTable = <String, Object?>{
      '8001': <String, Object?>{'subType': '101098001,101037001', 'count': '1,2'},
      '8002': <String, Object?>{'subType': '101035001,101037001', 'count': '1,1'},
      '8003': <String, Object?>{'subType': '101035002,101037001', 'count': '1,1'},
      '8006': <String, Object?>{'subType': '101042001,101012001', 'count': '5,1'},
    };
    final help = <String, Object?>{
      '1': <String, Object?>{'level': '4;3;2;1', 'probability': '0.03;0.05;0.13;0.79'},
    };

    test('接不住的任务行不参与抽奖（S 也一样）', () {
      // 只养了 190040001 一种：永远凑不出「第二只不同种类」→ 什么都派不了
      final solo = <FairyTrialFairy>[
        const FairyTrialFairy(entityId: 'a', species: '190040001', step: 5, name: 'a'),
      ];
      final draw = fairyTrialDraw(
        taskTable: taskTable,
        rewardTable: rewardTable,
        helpTable: help,
        pool: solo,
        order: kFairyTrialDefaultOrder,
      );
      expect(draw, isEmpty);
    });

    test('条件够 → 概率按等级归一化', () {
      final pool = <FairyTrialFairy>[
        const FairyTrialFairy(entityId: 'a', species: '190040001', step: 5, name: 'a'),
        const FairyTrialFairy(entityId: 'b', species: '190090001', step: 5, name: 'b'),
      ];
      final draw = fairyTrialDraw(
        taskTable: taskTable,
        rewardTable: rewardTable,
        helpTable: help,
        pool: pool,
        order: kFairyTrialDefaultOrder,
      );
      expect(draw.keys.toSet(), <int>{9, 8, 7, 4});
      // 表里只放了 3 行（0.03 + 0.05 + 0.79 = 0.87）→ 按这 3 行的总概率归一化
      expect(draw[9], closeTo(0.03 / 0.87, 1e-9));
      expect(draw[8], closeTo(0.025 / 0.87, 1e-9));
      expect(draw[7], closeTo(0.025 / 0.87, 1e-9));
      expect(draw[4], closeTo(0.79 / 0.87, 1e-9));
      expect(draw.values.reduce((a, b) => a + b), closeTo(1.0, 1e-9));
    });
  });

  group('决策（DP）', () {
    // 默认偏好的抽奖分布（tools/fairy_trial_dp.py 同一份）
    const draw = <int, double>{
      9: 0.03, 8: 0.025, 7: 0.025, 6: 0.065, 5: 0.065,
      4: 0.1975, 3: 0.1975, 2: 0.1975, 1: 0.1975,
    };

    FairyTrialPlan plan(List<int> board, int r, {int d = 2, bool free = true}) =>
        fairyTrialPlanOf(
          board: board,
          draw: draw,
          sends: d,
          refreshes: r,
          freeReroll: free,
        );

    test('全是水灵参（1 分）+ 还有刷新 → 刷新', () {
      final p = plan(<int>[1, 1, 1], 2);
      expect(p.refresh, isTrue);
      expect(p.value, closeTo(10.758, 0.01));
    });

    test('土灵参（4 分）在剩 2 次刷新时也会被刷掉', () {
      final p = plan(<int>[4, 1, 1], 2);
      expect(p.refresh, isTrue);
      expect(p.value, closeTo(10.758, 0.01));
    });

    test('剩 1 次刷新时土灵参就留下', () {
      final p = plan(<int>[4, 1, 1], 1);
      expect(p.shouldDispatch, isTrue);
      expect(p.score, 4);
      expect(p.value, closeTo(9.369, 0.01));
    });

    test('地浊气（5 分）以上永远直接派', () {
      for (final v in <int>[5, 6, 7, 8, 9]) {
        for (final r in <int>[2, 1, 0]) {
          final p = plan(<int>[v, 1, 1], r);
          expect(p.shouldDispatch, isTrue, reason: 'v=$v r=$r');
          expect(p.score, v, reason: 'v=$v r=$r');
        }
      }
    });

    test('没刷新次数了 → 棋盘上有什么派什么（不浪费次数）', () {
      final p = plan(<int>[1, 1, 1], 0);
      expect(p.shouldDispatch, isTrue);
      expect(p.score, 1);
      expect(p.value, closeTo(4.335, 0.01));
    });

    test('吃不到免费重抽（并行）时，只是「不能等」，不是「不吃刷新」', () {
      // 并行下同样会先用刷新把棋盘换一遍，但期望更低
      final serial = plan(<int>[1, 1, 1], 2);
      final parallel = plan(<int>[1, 1, 1], 2, free: false);
      expect(parallel.refresh, isTrue);
      expect(serial.value, greaterThan(parallel.value));
    });

    test('次数用完 → 别动；抽奖分布为空时只派不能刷', () {
      expect(plan(<int>[9], 2, d: 0).shouldDispatch, isFalse);
      // 分布为空 = 刷新只会换来一批同样接不住的任务 → 不刷，但棋盘上现成的照样派
      final p = fairyTrialPlanOf(
        board: const <int>[9],
        draw: const <int, double>{},
        sends: 2,
        refreshes: 2,
        freeReroll: true,
      );
      expect(p.refresh, isFalse);
      expect(p.shouldDispatch, isTrue);
      expect(p.score, 9);
    });

    test('棋盘为空 + 还有刷新 → 刷新（换一批任务看）', () {
      final p = plan(const <int>[], 1);
      expect(p.refresh, isTrue);
    });
  });

  group('时间护栏', () {
    test('结算 = 次日 0 点', () {
      final t = DateTime(2026, 10, 27, 23, 30);
      expect(fairyTrialDayEnd(t), DateTime(2026, 10, 28));
    });

    test('23:30 派 S（4 小时）来不及；19:00 来得及；19:50 是最后能派的时刻', () {
      expect(fairyTrialEnoughTime(DateTime(2026, 10, 27, 23, 30), 240 * 60 * 1000), isFalse);
      expect(fairyTrialEnoughTime(DateTime(2026, 10, 27, 19, 0), 240 * 60 * 1000), isTrue);
      // 4h + 10 分钟余量 → 19:50 刚好卡住边界
      expect(fairyTrialEnoughTime(DateTime(2026, 10, 27, 19, 50), 240 * 60 * 1000), isTrue);
      expect(fairyTrialEnoughTime(DateTime(2026, 10, 27, 19, 51), 240 * 60 * 1000), isFalse);
    });
  });
}
