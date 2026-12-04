import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/core/util.dart';
import 'package:zm5/domain/bag.dart';
import 'package:zm5/domain/dungeon_bag.dart';
import 'package:zm5/tasks/dungeon_modes.dart';
import 'package:zm5/tasks/sweep_guard.dart';

/// 背包 / 次数 / 扫荡 三条判据的纯逻辑（2026-10-31 新增）。
///
/// 数据全部手搓成**真实配置的形状**（表键是字符串、数值可能是字符串），
/// 不用"看起来像"的简化结构 —— 这一批 bug 的共同病根就是**读错层级/读错字段**，
/// 用扁平 stub 测等于没测。
void main() {
  Object? Function(String) tables() {
    final t = <String, Object?>{
      // Common 表：**只有一行**，字段全在 `"1"` 里（真实形状）
      'Common': <String, Object?>{
        '1': <String, Object?>{'id': 1, 'sweepEnergyTicket': 2, 'blackMarketActivityId': 1951},
      },
      'Dungeon': <String, Object?>{
        // 普通关：能开背包、每日 2 次、掉落用逗号分隔
        '30040': <String, Object?>{
          'id': 30040,
          'name': '护城弱水',
          'dailyCountMax': 2,
          'dropId': '3004,3005',
          'bagLimit': '-1;-1;-1;-1',
        },
        // 每轮掉 1 件装备（3071）：「每轮清装备」时只该算 1 格。
        '30050': <String, Object?>{
          'id': 30050,
          'name': '掉装备的关',
          'dailyCountMax': 2,
          'dropId': '3071',
        },
        // 活动BOSS 普通档：锁属性 → 打不开背包；bagLimit 要求材料预留 2 格
        '500101': <String, Object?>{
          'id': 500101,
          'name': '年兽（普通）',
          'dailyCountMax': 1,
          'fixedAttribute': 1,
          'bagLimit': '-1;2;1;-1',
        },
        // 倒计时副本（镇妖塔那一族）：打不开背包
        '1000101': <String, Object?>{
          'id': 1000101,
          'name': '镇妖塔-某塔',
          'type': 15,
          'countdownMode': 1,
          'dailyCountMax': 268435455,
        },
        // 万象古树：dailyCountMax 是哨兵，次数在宝箱池
        '300113': <String, Object?>{
          'id': 300113,
          'name': '丹熏山',
          'difficult': 41,
          'dailyCountMax': 268435455,
          'treasureShareId': 1400600,
        },
        // 神兽森林的一关：组内共享
        '300101': <String, Object?>{
          'id': 300101,
          'name': '火舌峡谷',
          'dailyCountMax': 4,
        },
        // 噩梦一关：dailyCountMax 哨兵，宝箱池在 DungeonGrade
        '40010': <String, Object?>{
          'id': 40010,
          'name': '昆仑宫',
          'difficult': 2,
          'dailyCountMax': 268435455,
        },
        // 章节关：按钮清单只剩设置
        '1600101': <String, Object?>{'id': 1600101, 'name': '剧情关', 'type': 13},
        // 合体战：按钮清单只剩设置
        '500141': <String, Object?>{'id': 500141, 'name': '貔貅挑战（普通）'},
      },
      'DungeonGrade': <String, Object?>{
        '40010': <String, Object?>{'id': 40010, 'treasureShareId': 1400200},
      },
      'DungeonHelper': <String, Object?>{
        '300101': <String, Object?>{
          'id': 300101,
          'type': 25,
          'name': '火舌峡谷',
          'shareDailyDungeonId': '300101;300102;300112',
        },
        '300113': <String, Object?>{
          'id': 300113,
          'type': 27,
          'name': '丹熏山',
          'shareDailyDungeonId': '-1',
        },
      },
      'Drop': <String, Object?>{
        // 三个候选材料，最多掉 8 件 → 最多占 3 格（同 id 堆叠）
        '3004': <String, Object?>{
          'id': 3004,
          'itemId': '101001001;101002001;101003001',
          'itemMaxNum': 8,
          'itemProbability': '1;1;1',
        },
        // 和 3004 掉**同一批** id → 合起来仍然只占 3 格（跨组要去重）
        '3005': <String, Object?>{
          'id': 3005,
          'itemId': '101001001;101002001;101003001',
          'itemMaxNum': 8,
          'itemProbability': '1;1;1',
        },
        // 装备组：每部位 1 件候选，总件数 1 → 占 1 格
        '3071': <String, Object?>{
          'id': 3071,
          'equip_1': '110001001',
          'equip_2': '110002001',
          'equMaxNum': 1,
          'equProbability': '1;1',
        },
        // 符文：3 个候选、runeMaxNum=1 → 占 1 格
        '14001': <String, Object?>{
          'id': 14001,
          'runeId': '210010001;210020001;210030001',
          'runeMaxNum': 1,
        },
        // 符魂：单一材料
        '14501': <String, Object?>{'id': 14501, 'itemId': '101026006', 'itemMaxNum': 1},
      },
      'DemonTowerChallenge': <String, Object?>{
        '1': <String, Object?>{
          'id': 1,
          // 分号分 5 段 = 一轮 5 座塔；每座塔 4 个掉落组
          'towerDropId': '14001,14501,14001,14501;'
              '14001,14501,14001,14501;'
              '14001,14501,14001,14501;'
              '14001,14501,14001,14501;'
              '14001,14501,14001,14501',
        },
      },
      'Sweep': <String, Object?>{
        '30040': <String, Object?>{'id': 30040, 'type': 0, 'consumeId': 7},
        '40010': <String, Object?>{
          'id': 40010,
          'type': 4,
          'consumeId': 7,
          'deductDungeonId': 268435455,
        },
      },
      'ConsumeConfig': <String, Object?>{
        '7': <String, Object?>{
          'id': 7,
          'consume_type': 'coin',
          'consume_subType': 'sweepEnergy',
          'consume_count': '10',
        },
      },
    };
    return (s) => t[s];
  }

  BagClass? material(String _) => BagClass.material;

  group('singleRowOf：Common 只有一行', () {
    test('从 "1" 行取字段（真实形状）', () {
      final row = singleRowOf(tables()('Common'));
      expect(row?['sweepEnergyTicket'], 2);
      expect(row?['blackMarketActivityId'], 1951);
    });

    test('平表也认（两种形状都不炸）', () {
      expect(singleRowOf(<String, Object?>{'a': 1})?['a'], 1);
      expect(singleRowOf(null), isNull);
    });
  });

  group('canOpenBagIn：三条官方判据链', () {
    test('普通关 / 万象古树 / 神兽森林 → 能开', () {
      expect(canOpenBagIn(tables(), 30040), isTrue);
      expect(canOpenBagIn(tables(), 300113), isTrue);
      expect(canOpenBagIn(tables(), 300101), isTrue);
    });

    test('倒计时副本（镇妖塔）→ 打不开', () {
      expect(canOpenBagIn(tables(), 1000101), isFalse);
      expect(bagClosedReasonOf(tables(), 1000101), contains('倒计时'));
    });

    test('锁属性（活动BOSS 普通档）→ 打不开', () {
      expect(canOpenBagIn(tables(), 500101), isFalse);
      expect(bagClosedReasonOf(tables(), 500101), contains('锁属性'));
    });

    test('章节关 / 合体战 → 按钮只剩设置，也算打不开', () {
      expect(canOpenBagIn(tables(), 1600101), isFalse);
      expect(canOpenBagIn(tables(), 500141), isFalse);
    });

    test('表里没这关 → 不拦（不猜）', () {
      expect(canOpenBagIn(tables(), 999999), isTrue);
    });
  });

  group('bagLimit：官方四段预留', () {
    test('全 -1 → null（官方 HasbagLimit 为假）', () {
      expect(bagLimitOf(tables(), 30040), isNull);
    });

    test('装备;材料;消耗品;时装 顺序解析', () {
      final l = bagLimitOf(tables(), 500101);
      expect(l?.equip, 0);
      expect(l?.material, 2);
      expect(l?.consume, 1);
      expect(l?.fashion, 0);
    });

    test('空格不够 → 官方口径的提示', () {
      const cells = BagCells(equip: 9, material: 1, consume: 9, fashion: 9);
      final why = bagLimitBlockReason(cells, bagLimitOf(tables(), 500101));
      expect(why, contains('需要预留【材料】背包 2 个格子'));
    });

    test('空格够 / 读不到 → 放行', () {
      expect(
        bagLimitBlockReason(
          const BagCells(equip: 9, material: 2, consume: 1, fashion: 9),
          bagLimitOf(tables(), 500101),
        ),
        isNull,
      );
      expect(bagLimitBlockReason(null, bagLimitOf(tables(), 500101)), isNull);
    });
  });

  group('dropCellsOf：跨组去重后数格子', () {
    test('两组掉同一批材料 → 仍然只占 3 格（不是 6）', () {
      final c = dropCellsOf(tables(), <int>[3004, 3005], classOf: material);
      expect(c?.material, 3);
    });

    test('装备按件数算（不堆叠）', () {
      final c = dropCellsOf(tables(), <int>[3071], classOf: material);
      expect(c?.equip, 1);
    });

    test('符文按 runeMaxNum 算件数（不堆叠）', () {
      final c = dropCellsOf(tables(), <int>[14001], classOf: material);
      expect(c?.rune, 1);
    });

    test('认不出（表缺 / id 不存在）→ null', () {
      expect(dropCellsOf(null, <int>[3004], classOf: material), isNull);
      expect(dropCellsOf(tables(), <int>[123456], classOf: material), isNull);
    });
  });

  group('DropCells.repeat：轮数只放大「不堆叠」的桶', () {
    test('材料不随轮数涨（同批 id 堆同一格）', () {
      expect(const DropCells(material: 3).repeat(50).material, 3);
      expect(const DropCells(consume: 2).repeat(50).consume, 2);
    });

    test('装备 / 符文 / 羽毛 / 阵旗线性涨（一件一格）', () {
      final many =
          const DropCells(equip: 1, rune: 2, feather: 1, flag: 1).repeat(3);
      expect(many.equip, 3);
      expect(many.rune, 6);
      expect(many.feather, 3);
      expect(many.flag, 3);
    });

    test('repeat(0) 按 1 轮算', () {
      expect(const DropCells(equip: 2).repeat(0).equip, 2);
    });
  });

  group('levelRoundCellsOf：dropId 两种分隔符都认', () {
    test('逗号分隔的 dropId 能读到', () {
      final c = levelRoundCellsOf(tables(), 30040, classOf: material);
      expect(c?.material, 3, reason: '3004 与 3005 是同一批 id，去重后 3 格');
    });
  });

  group('towerRoundCellsOf：一轮 = 5 座塔', () {
    test('同 id 材料堆 1 格，符文按件数各占一格', () {
      final c = towerRoundCellsOf(tables(), 1, classOf: material);
      // 20 次掉落全是同一个材料 id → 1 格
      expect(c?.material, 1);
      // 符文有 3 个候选、每组 runeMaxNum=1，但共掉 10 件（每组各 1 件）
      // → 符文**不堆叠**，10 件 = 10 格
      expect(c?.rune, 10);
      expect(c?.total, 11);
    });

    test('认不出 → null', () {
      expect(towerRoundCellsOf(null, 1, classOf: material), isNull);
      expect(towerRoundCellsOf(tables(), 99, classOf: material), isNull);
    });
  });

  group('dungeonFreeRunsOf：三道闸取最小', () {
    test('万象古树：只有宝箱这道闸', () {
      expect(dungeonFreeRunsOf(tables(), {}, {1400600: 2}, 300113), 2);
      expect(dungeonFreeRunsOf(tables(), {}, {1400600: 0}, 300113), 0);
    });

    test('噩梦：宝箱在 DungeonGrade（Dungeon 没有这个字段）', () {
      expect(dungeonFreeRunsOf(tables(), {}, {1400200: 2}, 40010), 2);
    });

    test('神兽森林：组内已刷 1 次 → 剩 3（不是 4）', () {
      expect(dungeonFreeRunsOf(tables(), {300101: 1}, null, 300101), 3);
      expect(dungeonFreeRunsOf(tables(), {300102: 2, 300112: 2}, null, 300101), 0);
    });

    test('逐关计次的关按自己的剩余', () {
      expect(dungeonFreeRunsOf(tables(), {30040: 1}, null, 30040), 1);
      expect(dungeonFreeRunsOf(tables(), {}, null, 30040), 2);
    });

    test('宝箱读不到（null）→ 不拿它砍', () {
      expect(dungeonFreeRunsOf(tables(), {}, null, 300113), isNull);
    });

    test('三道闸全不适用 → null（不限次）', () {
      expect(dungeonFreeRunsOf(tables(), {}, null, 1000101), isNull);
    });
  });

  group('扫荡闸门', () {
    test('单次能量来自 Sweep.consumeId → ConsumeConfig', () {
      expect(sweepEnergyPerRun(tables(), 30040), 10);
      expect(sweepEnergyPerRun(tables(), 40010), 10);
      expect(sweepEnergyPerRun(tables(), 999), isNull);
    });

    test('能量不够 → 停下并说清', () {
      final why = sweepStopReason(
        tables: tables(),
        info: <String, Object?>{'sweepEnergy': 4},
        mid: 30040,
        usedDaily: <int, int>{},
        treasure: null,
        done: 0,
      );
      expect(why, contains('速通能量只够 0 次'));
    });

    test('月卡 buff（BuffScene type 999）→ 不因能量停', () {
      final why = sweepStopReason(
        tables: tables(),
        info: <String, Object?>{
          'sweepEnergy': 4,
          'buffs': <String, Object?>{
            '1': <String, Object?>{'type': 999},
          },
        },
        mid: 30040,
        usedDaily: <int, int>{},
        treasure: null,
        done: 0,
      );
      expect(why, isNull);
    });

    test('噩梦宝箱空 → 停下（type=4 走宝箱池）', () {
      final why = sweepStopReason(
        tables: tables(),
        info: <String, Object?>{'sweepEnergy': 999},
        mid: 40010,
        usedDaily: <int, int>{},
        treasure: <int, int>{1400200: 0},
        done: 0,
      );
      expect(why, contains('噩梦宝箱已用完'));
    });

    test('扫到剩余次数上限 → 停下', () {
      final why = sweepStopReason(
        tables: tables(),
        info: <String, Object?>{'sweepEnergy': 999},
        mid: 30040,
        usedDaily: <int, int>{},
        treasure: null,
        done: 2,
      );
      expect(why, contains('次数已用完'));
    });

    test('开了时光能量换次数 → 次数那道闸交给兑换，不再按剩余拦下', () {
      expect(
        sweepStopReason(
          tables: tables(),
          info: <String, Object?>{'sweepEnergy': 999},
          mid: 30040,
          usedDaily: <int, int>{},
          treasure: null,
          done: 2,
          ignoreAttempts: true,
        ),
        isNull,
      );
      // 速通能量那道闸照旧：开了兑换也不能拿点券换能量。
      expect(
        sweepStopReason(
          tables: tables(),
          info: <String, Object?>{'sweepEnergy': 4},
          mid: 30040,
          usedDaily: <int, int>{},
          treasure: null,
          done: 2,
          ignoreAttempts: true,
        ),
        contains('速通能量只够 0 次'),
      );
    });

    test('回包出现点券消耗 → 立刻收手的判据', () {
      expect(
        sweepPaidConsumeOf(<String, Object?>{
          'code': 200,
          'consume': <Object?>[
            <String, Object?>{'type': 'coin', 'subType': 'ticket', 'count': 20},
          ],
        }),
        20,
      );
      // 只花速通能量（coin/sweepEnergy）→ 不算花钱
      expect(
        sweepPaidConsumeOf(<String, Object?>{
          'code': 200,
          'consume': <Object?>[
            <String, Object?>{'type': 'coin', 'subType': 'sweepEnergy', 'count': 10},
          ],
        }),
        0,
      );
    });
  });

  group('bagCellsOf / dungeonBagPrecheck', () {
    Map<String, Object?> bagInfo({required int materialCount, required int materialMax}) =>
        <String, Object?>{
          'bag': <String, Object?>{
            'itemBagMax': materialMax,
            'consumablesBagMax': 20,
            'equipBagMax': 100,
            'fashionBagMax': 50,
            'item': <String, Object?>{
              for (var i = 0; i < materialCount; i++)
                '10100100$i': <String, Object?>{'id': '10100100$i', 'count': 1},
            },
            'equip': <Object?>[],
            'fashion': <Object?>[],
          },
        };

    test('四类空格读得出来', () {
      final cells = bagCellsOf(bagInfo(materialCount: 58, materialMax: 60),
          classOf: material);
      expect(cells?.material, 2);
      expect(cells?.equip, 100);
      expect(cells?.fashion, 50);
    });

    test('剩 2 格放不下 3 格 → 拦，并说清差多少', () {
      final cells = bagCellsOf(bagInfo(materialCount: 58, materialMax: 60),
          classOf: material);
      final why = dungeonBagPrecheck(tables(), cells, 30040,
          classOf: material, rounds: 1);
      expect(why, contains('材料背包剩 2 格'));
    });

    test('够 → 放行', () {
      final cells = bagCellsOf(bagInfo(materialCount: 0, materialMax: 60),
          classOf: material);
      expect(
        dungeonBagPrecheck(tables(), cells, 30040, classOf: material),
        isNull,
      );
    });

    test('没有 bag / 没有容量字段 → 判不了，放行（不猜）', () {
      expect(bagCellsOf(<String, Object?>{}, classOf: material), isNull);
      expect(dungeonBagPrecheck(tables(), null, 30040, classOf: material), isNull);
    });

    test('extraCells：尾部只收一轮，由跑前闸按轮数放大', () {
      expect(
        dungeonBagPrecheck(
          tables(),
          const BagCells(material: 60, consume: 20, equip: 3),
          30040,
          classOf: material,
          rounds: 2,
          extraCells: const DropCells(equip: 4),
        ),
        contains('装备背包剩 3 格，需 8 格'),
      );
    });

    test('入口关估不了、尾部估得了 → 仍按尾部判（已知放不下就拦）', () {
      // 30060 没配 dropId / showItemIds → 入口关本身估不了。
      expect(
        dungeonBagPrecheck(
          tables(),
          const BagCells(material: 60, consume: 20, equip: 3),
          30060,
          classOf: material,
          extraCells: const DropCells(equip: 4),
        ),
        contains('装备背包剩 3 格，需 4 格'),
      );
    });

    test('每轮清装备 → 装备只按一轮算，不随轮数放大', () {
      // 30050 每轮 1 件装备；300 轮不清的话要 300 格。
      const cells = BagCells(material: 60, consume: 20, equip: 25);
      expect(
        dungeonBagPrecheck(tables(), cells, 30050,
            classOf: material, rounds: 300),
        contains('装备背包剩 25 格，需 300 格'),
      );
      expect(
        dungeonBagPrecheck(
          tables(),
          cells,
          30050,
          classOf: material,
          rounds: 300,
          equipmentClearedEachRound: true,
        ),
        isNull,
        reason: '每轮卖掉多余的装备 → 不会堆到 300 格（用户 2026-11-15）',
      );
    });

    test('每轮清装备：隐藏支线同样只算一轮（2 件/轮 × 300 轮 ≠ 600 格）', () {
      // 用户这次报的形态：入口关只掉材料，支线每轮 2 件装备、跑 300 轮。
      const cells = BagCells(material: 60, consume: 20, equip: 25);
      const tail = DropCells(equip: 2);
      expect(
        dungeonBagPrecheck(tables(), cells, 30040,
            classOf: material, rounds: 300, extraCells: tail),
        contains('装备背包剩 25 格，需 600 格'),
      );
      expect(
        dungeonBagPrecheck(
          tables(),
          cells,
          30040,
          classOf: material,
          rounds: 300,
          extraCells: tail,
          equipmentClearedEachRound: true,
        ),
        isNull,
      );
    });

    test('每轮清装备不影响符文 / 羽毛 / 阵旗（它们不清理，仍随轮数涨）', () {
      const cells =
          BagCells(material: 60, consume: 20, equip: 25, rune: 1);
      expect(
        dungeonBagPrecheck(
          tables(),
          cells,
          30040,
          classOf: material,
          rounds: 10,
          extraCells: const DropCells(rune: 2),
          equipmentClearedEachRound: true,
        ),
        contains('符文背包剩 1 格，需 20 格'),
      );
    });
  });
}
