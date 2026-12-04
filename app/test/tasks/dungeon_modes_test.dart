import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/core/util.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/tasks/daily_task.dart';
import 'package:zm5/tasks/dungeon_modes.dart';

/// 新玩法档（`DungeonHelper` 分组）的**纯函数**：关卡集合 / 共享每日次数 / 置灰。
///
/// 全部用注入的假表 + 假存档，**不碰网络、不吃时钟**。
void main() {
  // ------------------------------------------------------------------ 假表
  /// 九宫塔 4 个 type 共用**同一份 25 关名单**（真实配置就是这样，
  /// 见 `DungeonHelper.json` 100011 的 `shareDailyDungeonId`）；
  /// 这里缩成 4 关（type1 两关 + type8/13 各一关），够验「按 type 分组、不按名单分」。
  const nineShare = '100011;100021;100101;100201';

  /// 神兽森林：12 关一份名单（缩成 2 关）。
  const forestShare = '300101;300102';

  Map<String, Object?> helper(int type, int id, String share,
          {int order = 1, int resetType = 0, int challengeNumMax = 0}) =>
      <String, Object?>{
        'id': id,
        'type': type,
        'order': order,
        'shareDailyDungeonId': share,
        'resetType': resetType,
        'challengeNumMax': challengeNumMax,
      };

  Object? Function(String) tables() => (t) => switch (t) {
        'DungeonHelper' => <String, Object?>{
            '100011': helper(1, 100011, nineShare, order: 1),
            '100021': helper(1, 100021, nineShare, order: 2),
            '100101': helper(8, 100101, nineShare),
            '100201': helper(13, 100201, nineShare),
            '300101': helper(25, 300101, forestShare, order: 1),
            '300102': helper(25, 300102, forestShare, order: 2),
            '300113': helper(27, 300113, '-1'),
            '700101': helper(4, 700101, '700101;700201', order: 1),
            // 别的玩法的 type（3人组队）—— 不许混进来
            '400401': helper(3, 400401, '400101;400401'),
            '30010': helper(6, 30010, '30010'),
          },
        'Dungeon' => <String, Object?>{
            '100011': <String, Object?>{
              'id': 100011, 'name': '九宫玄塔一层', 'difficult': 3,
              'isShowList': 0, 'needLevel': 1, 'prevId': '-1', 'closeType': 0,
              'dailyCountMax': 3, 'mapURL': 'magic_1-',
            },
            '100021': <String, Object?>{
              'id': 100021, 'name': '九宫玄塔二层', 'difficult': 3,
              'isShowList': 0, 'needLevel': 1, 'prevId': '100011', 'closeType': 0,
              'dailyCountMax': 3, 'mapURL': 'magic_2-',
            },
            '100101': <String, Object?>{
              'id': 100101, 'name': '精英九宫玄塔-第1层', 'difficult': 3,
              'isShowList': 0, 'needLevel': 1, 'prevId': '100011', 'closeType': 3,
              'dailyCountMax': 3, 'mapURL': 'elite_magic_1_V256',
            },
            '100201': <String, Object?>{
              'id': 100201, 'name': '四象宝塔-持国天王', 'difficult': 3,
              'isShowList': 0, 'needLevel': 104, 'prevId': '100091;51',
              'closeType': 3, 'dailyCountMax': 3, 'mapURL': 'linglong_tower_1_V226',
            },
            '300101': <String, Object?>{
              'id': 300101, 'name': '火舌峡谷', 'difficult': 3,
              'isShowList': 0, 'needLevel': 1, 'prevId': '-1', 'closeType': 3,
              'dailyCountMax': 4, 'mapURL': 'beast_01',
            },
            '300102': <String, Object?>{
              'id': 300102, 'name': '枯萎森林', 'difficult': 3,
              'isShowList': 0, 'needLevel': 24, 'prevId': '-1', 'closeType': 3,
              'dailyCountMax': 4, 'mapURL': 'beast_02V225',
            },
            '300113': <String, Object?>{
              'id': 300113, 'name': '丹熏山', 'difficult': 41,
              'isShowList': 0, 'needLevel': 130, 'prevId': '-1', 'closeType': 3,
              'dailyCountMax': 268435455, 'treasureShareId': 1400600,
              'mapURL': 'wangxiang_1_V469',
            },
            '700101': <String, Object?>{
              'id': 700101, 'name': '天树王·青鸾', 'difficult': 3,
              'isShowList': 0, 'needLevel': 1, 'prevId': '-1', 'closeType': 3,
              'dailyCountMax': 2, 'mapURL': 'wing_101_V228',
            },
            // ---- 真实回归用例（照抄 `Dungeon.json` 真值，见 GAME-REF §6）----
            // 精英/噩梦的 `prevId` **同时挂同难度的上一关 + 低一难度的同名关**，所以
            // 光显示关卡名分不清是哪个难度 —— 必须带难度前缀（`TeamHallView.as:196-205`）。
            // 下面每个 id 的 name/difficult/prevId 都按真表抄。
            '1': <String, Object?>{
              'id': 1, 'name': '碧玉径', 'difficult': 0,
              'isShowList': 0, 'needLevel': 1, 'prevId': '-1', 'closeType': 2,
            },
            '21': <String, Object?>{
              'id': 21, 'name': '雷罚殿', 'difficult': 0,
              'isShowList': 0, 'needLevel': 1, 'prevId': '20', 'closeType': 0,
            },
            '71': <String, Object?>{
              'id': 71, 'name': '九云梯', 'difficult': 0,
              'isShowList': 0, 'needLevel': 1, 'prevId': '70', 'closeType': 0,
            },
            '72': <String, Object?>{
              'id': 72, 'name': '琼芝星树', 'difficult': 0,
              'isShowList': 0, 'needLevel': 1, 'prevId': '71', 'closeType': 0,
            },
            // 精英首关：`prevId == "1"` → 前置是**普通档**的同名关（30010 与 1 都叫碧玉径）。
            '30010': <String, Object?>{
              'id': 30010, 'name': '碧玉径', 'difficult': 1,
              'isShowList': 1, 'needLevel': 1, 'prevId': '1', 'closeType': 1,
              'dailyCountMax': 2,
            },
            '30200': <String, Object?>{
              'id': 30200, 'name': '天雷门', 'difficult': 1,
              'isShowList': 1, 'needLevel': 1, 'prevId': '30190;20', 'closeType': 1,
              'dailyCountMax': 2,
            },
            '30210': <String, Object?>{
              'id': 30210, 'name': '雷罚殿', 'difficult': 1,
              'isShowList': 1, 'needLevel': 1, 'prevId': '30200;21', 'closeType': 1,
              'dailyCountMax': 2,
            },
            '30710': <String, Object?>{
              'id': 30710, 'name': '九云梯', 'difficult': 1,
              'isShowList': 1, 'needLevel': 1, 'prevId': '30700;71', 'closeType': 1,
              'dailyCountMax': 2,
            },
            '30720': <String, Object?>{
              'id': 30720, 'name': '琼芝星树', 'difficult': 1,
              'isShowList': 1, 'needLevel': 1, 'prevId': '30710;72', 'closeType': 1,
              'dailyCountMax': 2,
            },
            // 噩梦：`prevId` 挂「噩梦上一关（40060 化世桥）+ 精英档同名关（30210 雷罚殿）」。
            '40060': <String, Object?>{
              'id': 40060, 'name': '化世桥', 'difficult': 2,
              'isShowList': 1, 'needLevel': 1, 'prevId': '40050;30180', 'closeType': 1,
            },
            '40070': <String, Object?>{
              'id': 40070, 'name': '雷罚殿', 'difficult': 2,
              'isShowList': 1, 'needLevel': 1, 'prevId': '40060;30210', 'closeType': 1,
            },
          },
        // 共享宝箱：万象古树 `Dungeon` 与 `DungeonGrade` 都带 `1400600`；
        // 另有只落在 `DungeonGrade` 的行（噩梦 27 关就是这种）—— 用来验回退。
        'DungeonGrade' => <String, Object?>{
            '300113': <String, Object?>{'id': 300113, 'treasureShareId': 1400600},
            '40010': <String, Object?>{'id': 40010, 'treasureShareId': 1400200},
          },
        _ => null,
      };

  DailyContext ctx({
    Object? Function(String)? t,
    int roleLevel = 200,
    Map<int, int> passed = const {},
    Map<int, int>? daily,
    Map<int, int>? treasure,
    int? Function(String)? bagCount,
    String? Function(String)? itemName,
  }) =>
      DailyContext(
        slot: SlotInfo(index: 0, roleLevel: roleLevel),
        serverTime: DateTime(2026, 10, 14),
        catalog: FunctionOpenCatalog(),
        questMap: const {},
        passedLevels: passed,
        dungeonDaily: daily,
        dungeonTreasure: treasure,
        monthCardData: null,
        liveness: 0,
        tables: t ?? tables(),
        bagCount: bagCount,
        itemName: itemName,
      );

  // ------------------------------------------------------- 关卡集合提取
  group('dungeonLevelRequirementsOf：关卡名 Tooltip 的通关要求', () {
    test('无要求 → 无通关要求', () {
      expect(
        dungeonLevelRequirementsOf(
          ctx(),
          const <Object?, Object?>{},
        ),
        '无通关要求',
      );
    });

    test('等级 + 前置关都要列出来（前置名带难度前缀 / 未知关卡用 id）', () {
      final row = (tables().call('Dungeon')! as Map)['100201'] as Map;
      final text =
          dungeonLevelRequirementsOf(ctx(), row.cast<Object?, Object?>());
      expect(text, contains('需 104 级'));
      expect(text, contains('需先通关「关卡 100091」'));
      expect(text, contains('需先通关「关卡 51」'));
    });
  });

  group('dungeonModesOf：从 DungeonHelper 提取玩法档', () {
    test('按 type 分组、组内按 id 升序；别的玩法的 type 不许混进来', () {
      final modes = dungeonModesOf(tables());
      expect(modes.map((m) => m.name).toList(), <String>[
        '神兽森林',
        '万象古树',
        '九宫玄塔',
        '精英九宫玄塔',
        '四象宝塔',
        '天树王',
        '十殿阎罗',
      ]);
      expect(modes.map((m) => m.type).toList(), <int>[25, 27, 1, 8, 13, 4, 3]);
      expect(dungeonModesOf(tables()).first.levelIds, <int>[300101, 300102]);
      final nine = modes.firstWhere((m) => m.type == 1);
      expect(nine.levelIds, <int>[100011, 100021]);
      // 十殿（type 3）**收进来了**（用户 2026-10-18 要求做进刷图 tab）；3人组队（type 6）仍不收
      expect(modes.any((m) => m.type == 3), isTrue);
      expect(modes.any((m) => m.type == 6), isFalse);
    });

    test('九宫塔 4 组共用同一份 25 关名单 → 按 type 分组、不按名单分组', () {
      final modes = dungeonModesOf(tables());
      final nine = modes.firstWhere((m) => m.type == 1);
      final elite = modes.firstWhere((m) => m.type == 8);
      expect(nine.shareIds, elite.shareIds, reason: '共享名单是一样的');
      expect(nine.levelIds, isNot(elite.levelIds), reason: '但各自的关卡不同');
    });

    test('表拿不到 / 空表 → 空（不猜）', () {
      expect(dungeonModesOf(null), isEmpty);
      expect(dungeonModesOf((t) => null), isEmpty);
      expect(dungeonModesOf((t) => const <Object?>[]), isEmpty);
    });

    test('组里第一关不在 Dungeon 表 → 上限读不到（0）也不炸', () {
      final modes = dungeonModesOf((t) => t == 'DungeonHelper'
          ? <String, Object?>{'x': helper(25, 300101, forestShare)}
          : null);
      expect(modes.single.levelIds, <int>[300101]);
      expect(modes.single.dailyMax, 0);
    });
  });

  group('idListOf：分号串 / List / 脏数据', () {
    test('两种形状都认，非正数丢掉、去重', () {
      expect(idListOf('1;2;3'), <int>[1, 2, 3]);
      expect(idListOf(<Object?>[1, '2', 3]), <int>[1, 2, 3]);
      expect(idListOf('-1'), isEmpty);
      expect(idListOf('300101;-1;300101'), <int>[300101]);
      expect(idListOf(null), isEmpty);
      expect(idListOf(7), <int>[7]);
    });
  });

  group('dungeonSharedRemain：共享每日剩余 = 上限 − Σ 名单已刷', () {
    test('官方样板：上限 3、名单 4 关加起来刷过 1 次 → 剩 2', () {
      final mode = dungeonModesOf(tables()).firstWhere((m) => m.type == 1);
      expect(mode.dailyMax, 3);
      expect(dungeonSharedRemain(ctx(daily: {100011: 1}), mode), 2);
      // 刷的是**别的**关（另一组的 100101）也要算进来 —— 同一份名单
      expect(dungeonSharedRemain(ctx(daily: {100101: 1, 100201: 1}), mode), 1);
    });

    test('刷满 / 超了 → 0（不下负数）', () {
      final mode = dungeonModesOf(tables()).firstWhere((m) => m.type == 1);
      expect(dungeonSharedRemain(ctx(daily: {100011: 3}), mode), 0);
      expect(dungeonSharedRemain(ctx(daily: {100011: 2, 100021: 5}), mode), 0);
    });

    test('没进档（dungeonDaily 缺）→ 按 0 次算，剩满', () {
      final mode = dungeonModesOf(tables()).firstWhere((m) => m.type == 1);
      expect(dungeonSharedRemain(ctx(), mode), 3);
    });

    test('不共享 / 不限次 → null（判不了，不置灰）', () {
      final modes = dungeonModesOf(tables());
      final wangxiang = modes.firstWhere((m) => m.type == 27); // 丹熏山
      expect(wangxiang.sharedDaily, isFalse);
      expect(dungeonSharedRemain(ctx(), wangxiang), isNull);

      final unlimited = dungeonModesOf((t) => t == 'DungeonHelper'
          ? <String, Object?>{
              '1': helper(25, 300101, '300101'),
            }
          : t == 'Dungeon'
              ? <String, Object?>{
                  '300101': <String, Object?>{'id': 300101, 'dailyCountMax': 268435455},
                }
              : null).single;
      expect(dungeonSharedRemain(ctx(daily: {300101: 9}), unlimited), isNull,
          reason: '哨兵 268435455 = 不限次');
    });

    test('resetType==1 的组改用 challengeNumMax（官方 :979-982）', () {
      final mode = dungeonModesOf((t) => t == 'DungeonHelper'
          ? <String, Object?>{
              '1': helper(25, 300101, '300101',
                  resetType: 1, challengeNumMax: 5),
            }
          : t == 'Dungeon'
              ? <String, Object?>{
                  '300101': <String, Object?>{'id': 300101, 'dailyCountMax': 3},
                }
              : null).single;
      expect(mode.dailyMax, 5);
      expect(dungeonSharedRemain(ctx(daily: {300101: 2}), mode), 3);
    });
  });

  group('dungeonModeDisabledReason：等级 → 前置 → 共享次数 → 共享宝箱', () {
    final modes = dungeonModesOf(tables());
    DungeonMode mode(int type) => modes.firstWhere((m) => m.type == type);
    Map<Object?, Object?> row(int id) =>
        (tables()('Dungeon')! as Map)['$id']! as Map<Object?, Object?>;

    test('等级不够 → 需要 X 级（**不带当前等级**）', () {
      expect(
        dungeonModeDisabledReason(ctx(roleLevel: 10), mode(25), row(300102)),
        '需要 24 级',
        reason: '用户要求不显示「当前多少级」，只说需要多少级',
      );
    });

    test('前置没通 → 逐个列出未通关前置关卡名（prevId 里任何一关没通都拦）', () {
      // 100021（九宫玄塔二层）前置 = 100011（九宫玄塔一层），表里有名字
      expect(dungeonModeDisabledReason(ctx(), mode(1), row(100021)),
          '需先通关「九宫玄塔一层」');
      expect(
        dungeonModeDisabledReason(ctx(passed: {100011: 1}), mode(1), row(100021)),
        '',
      );
      // `prevId = "100091;51"`：两关都要通；这俩不在表 → 退回「关卡 <id>」
      expect(dungeonModeDisabledReason(ctx(), mode(13), row(100201)),
          '需先通关「关卡 100091」「关卡 51」');
      expect(
        dungeonModeDisabledReason(
            ctx(passed: {100091: 1}), mode(13), row(100201)),
        '需先通关「关卡 51」',
        reason: '只剩 51 没通',
      );
      expect(
        dungeonModeDisabledReason(
            ctx(passed: {100091: 1, 51: 1}), mode(13), row(100201)),
        '',
      );
    });

    test('进入道具消耗不足 → SpendPlan 统一口径；够了不拦；读不到说「数据未就绪」', () {
      // 100011：consume_type=item、sub=101041001、count=1（真实配置如此）。
      final r = Map<Object?, Object?>.from(row(100011))
        ..addAll(<Object?, Object?>{
          'consume_type': 'item',
          'consume_subType': '101041001',
          'consume_count': 2,
        });
      String? nameOf(String id) => id == '101041001' ? '诸星挑战券' : null;
      // 当前 1 个 < 需要 2 个 → 拦（reason 由 `planSpend` 统一生成，不再手拼「×n（当前 m）」）
      expect(
        dungeonModeDisabledReason(
            ctx(bagCount: (id) => 1, itemName: nameOf), mode(1), r),
        '材料不足：诸星挑战券 需 2，现有 1',
      );
      // 当前 3 个 ≥ 需要 2 个 → 不拦
      expect(
        dungeonModeDisabledReason(
            ctx(bagCount: (id) => 3, itemName: nameOf), mode(1), r),
        '',
      );
      // 拿不到背包（bagCount 没注入，还没进档）→ 不许当"够了"放过，如实说数据未就绪
      expect(
        dungeonModeDisabledReason(ctx(), mode(1), r),
        '数据未就绪：道具 101041001 数量读不到',
      );
      // 道具名查不到 → 退回「道具 <id>」
      expect(
        dungeonModeDisabledReason(
            ctx(bagCount: (id) => 0, itemName: (id) => null), mode(1), r),
        '材料不足：道具 101041001 需 2，现有 0',
      );
    });

    test('共享次数满 → 今日次数已满（用的是**共享**剩余，不是逐关）', () {
      // 逐关看：300101 自己只刷了 1 次（上限 4），但名单里 300102 刷了 3 次 → 共享 4/4
      expect(
        dungeonModeDisabledReason(
            ctx(daily: {300101: 1, 300102: 3}), mode(25), row(300101)),
        '今日次数已满（4/4）',
      );
      expect(
        dungeonModeDisabledReason(
            ctx(daily: {300101: 1, 300102: 2}), mode(25), row(300101)),
        '',
      );
    });

    test('神兽森林（真实 300102 枯萎森林）：门禁就两条 —— 等级 + 组共享次数', () {
      // 官方面板 `Forest1View` 对单关**只判** `playerLevel >= needLevel`（`:145`）与
      // 整组剩余次数（`:167`，`getDungeonHelperNumRemain(25)`）；「开启条件」也只写等级
      // （`Forest1View.as:256-263`）。`Dungeon` 里这一族 `prevId` 全 `-1` → 没有前置关。
      expect(dungeonModeDisabledReason(ctx(roleLevel: 10), mode(25), row(300102)),
          '需要 24 级');
      expect(
        dungeonModeDisabledReason(
            ctx(daily: {300101: 2, 300102: 2}), mode(25), row(300102)),
        '今日次数已满（4/4）',
      );
    });

    test('万象古树：共享宝箱用完 → 置灰；没有存档数据 → 不判（不置灰）', () {
      expect(
        dungeonModeDisabledReason(
            ctx(treasure: {1400600: 0}), mode(27), row(300113)),
        '今日宝箱已用完',
      );
      expect(
        dungeonModeDisabledReason(
            ctx(treasure: {1400600: 2}), mode(27), row(300113)),
        '',
      );
      expect(
        dungeonModeDisabledReason(ctx(treasure: {}), mode(27), row(300113)),
        '今日宝箱已用完',
        reason: '读不到这条宝箱 = 0（ShareCountManager.as:49-54）',
      );
      expect(
        dungeonModeDisabledReason(ctx(), mode(27), row(300113)),
        '',
        reason: '整个存档都拿不到 = 还没进档，不判',
      );
    });

    test('天树王 tab0：2 次/天共享（700101 → 700201）', () {
      expect(
        dungeonModeDisabledReason(ctx(daily: {700101: 2}), mode(4), row(700101)),
        '今日次数已满（2/2）',
      );
      expect(dungeonModeDisabledReason(ctx(), mode(4), row(700101)), '');
    });
  });

  group('前置关名带难度前缀（真实反馈：精英「雷罚殿」）', () {
    final modes = dungeonModesOf(tables());
    Map<Object?, Object?> row(int id) =>
        (tables()('Dungeon')! as Map)['$id']! as Map<Object?, Object?>;

    test('精英雷罚殿：同难度的前置要写「精英」，普通档那个保持原名', () {
      // 真实配置：`Dungeon[30210].prevId == "30200;21"` —— 30200 是**精英天雷门**，
      // 21 是**普通雷罚殿**。两者关卡名同名（精英与普通 1:1 同名），不加前缀分不清。
      expect(dungeonModeDisabledReason(ctx(), modes.first, row(30210)),
          '需先通关「精英天雷门」「雷罚殿」');
      // 只通了一个 → 只列还没通的那个（且仍带难度前缀）
      expect(
        dungeonModeDisabledReason(ctx(passed: {30200: 1}), modes.first, row(30210)),
        '需先通关「雷罚殿」',
      );
      expect(
        dungeonModeDisabledReason(
            ctx(passed: {30200: 1, 21: 1}), modes.first, row(30210)),
        '',
      );
    });

    test('精英首关（30010 碧玉径）：前置是**普通档**同名关 → 不加前缀', () {
      // 真实配置：`Dungeon[30010].prevId == "1"`（普通档 1 也叫「碧玉径」）。
      // 名字虽然与当前关同名，但它是**普通档**，官方不给它加前缀。
      expect(dungeonModeDisabledReason(ctx(), modes.first, row(30010)),
          '需先通关「碧玉径」');
      expect(
        dungeonModeDisabledReason(ctx(passed: {1: 1}), modes.first, row(30010)),
        '',
      );
    });

    test('精英中段（30720 琼芝星树）：跨难度前置各带各的前缀', () {
      // 真实配置：`Dungeon[30720].prevId == "30710;72"` —— 精英九云梯 + 普通琼芝星树。
      expect(dungeonModeDisabledReason(ctx(), modes.first, row(30720)),
          '需先通关「精英九云梯」「琼芝星树」');
    });

    test('噩梦雷罚殿：两个前置分别是噩梦档与精英档，各带各的前缀', () {
      // 真实配置：`Dungeon[40070].prevId == "40060;30210"` —— 40060 是**噩梦化世桥**
      // （不是「天雷门」：噩梦档关名与普通/精英并不同名），30210 是**精英雷罚殿**。
      expect(dungeonModeDisabledReason(ctx(), modes.first, row(40070)),
          '需先通关「噩梦化世桥」「精英雷罚殿」');
    });

    test('普通档 / 新玩法档（difficult 0 / 3 / 41）不加前缀（官方只给 1、2 加）', () {
      // 官方 `TeamHallView.as:197-204` 只对 difficult==1/2 拼「精英」「噩梦」。
      expect(dungeonTieredLevelName(row(21), 21), '雷罚殿');
      expect(dungeonTieredLevelName(row(100011), 100011), '九宫玄塔一层');
      expect(dungeonTieredLevelName(row(300113), 300113), '丹熏山');
      expect(dungeonDifficultyPrefix(0), '');
      expect(dungeonDifficultyPrefix(3), '');
      expect(dungeonDifficultyPrefix(41), '');
      expect(dungeonDifficultyPrefix(1), '精英');
      expect(dungeonDifficultyPrefix(2), '噩梦');
    });

    test('表里没有这一关 → 退回「关卡 <id>」，不加猜出来的前缀', () {
      expect(dungeonTieredLevelName(null, 99999), '关卡 99999');
    });
  });

  group('dungeonTreasureShareId：宝箱池先读 Dungeon、缺则回 DungeonGrade', () {
    test('两表都有 → 取 Dungeon 的', () {
      final t = tables();
      final row = (t('Dungeon')! as Map)['300113']! as Map<Object?, Object?>;
      expect(dungeonTreasureShareId(t, row), 1400600);
    });

    test('只有 DungeonGrade 有（噩梦就是这种）→ 回退读到', () {
      final t = tables();
      final row = <Object?, Object?>{'id': 40010, 'difficult': 2};
      expect(asInt((t('Dungeon')! as Map)['40010']?['treasureShareId'] as Object?),
          0,
          reason: '前提：Dungeon 行里确实没有这个字段');
      expect(dungeonTreasureShareId(t, row), 1400200);
    });

    test('两表都没有 → 0（不判宝箱）', () {
      final t = tables();
      expect(
        dungeonTreasureShareId(t, <Object?, Object?>{'id': 100011}),
        0,
      );
      expect(dungeonTreasureShareId(null, <Object?, Object?>{'id': 1}), 0);
    });
  });

  group('isPetForestLevel：beast_ 关（官方 isPetForest_Level）', () {
    test('mapURL 以 beast_ 开头才算', () {
      final t = tables();
      expect(isPetForestLevel(t, 300101), isTrue);
      expect(isPetForestLevel(t, 300102), isTrue);
      expect(isPetForestLevel(t, 100011), isFalse);
      expect(isPetForestLevel(t, 700101), isFalse);
      expect(isPetForestLevel(t, 300113), isFalse);
      expect(isPetForestLevel(t, 999999), isFalse, reason: '表里没有 → 不发');
      expect(isPetForestLevel(null, 300101), isFalse);
    });
  });

  test('dungeonModeOfLevel：能回查某关属于哪一组', () {
    final t = tables();
    expect(dungeonModeOfLevel(t, 100101)!.name, '精英九宫玄塔');
    expect(dungeonModeOfLevel(t, 300113)!.name, '万象古树');
    expect(dungeonModeOfLevel(t, 1), isNull);
    expect(dungeonModeOfLevel(t, 0), isNull);
  });

  // ------------------------------------------------------- 扫荡的三道门槛（2026-10-18）
  //
  // 官方口径（反编译源码核对）：
  // * 按钮**出现** = 先通关 `Sweep.openSweepDungeonId`（`BasicSweepModule.as:61-67`、
  //   `TeamDoorView.as:449-463`）；
  // * 再要 `本关已达星数 >= Sweep.star` **且** `战力 >= Sweep.powerMin`（`SweepModule.as:130-144`）。
  group('dungeonSweepDisabledReason：扫荡门槛', () {
    Object? Function(String) sweepTables() => (t) => switch (t) {
          'Sweep' => <String, Object?>{
              '30010': <String, Object?>{
                'id': 30010,
                'name': '碧玉径',
                'openSweepDungeonId': 30060,
                'star': 3,
                'powerMin': 1631000,
              },
            },
          'Dungeon' => <String, Object?>{
              '30060': <String, Object?>{
                'id': 30060,
                'name': '天墉城',
                'difficult': 1,
              },
            },
          _ => null,
        };

    DailyContext c({
      Map<int, int> passed = const <int, int>{},
      Map<int, int>? stars,
      int power = 0,
    }) =>
        DailyContext(
          slot: SlotInfo(index: 0, roleLevel: 200),
          serverTime: DateTime(2026, 10, 18),
          catalog: FunctionOpenCatalog(),
          questMap: const <int, dynamic>{},
          passedLevels: passed,
          dungeonStars: stars,
          power: power,
          monthCardData: null,
          liveness: 0,
        );

    test('三道都过 → 空串（可用）', () {
      expect(
        dungeonSweepDisabledReason(sweepTables(), 30010,
            c(passed: <int, int>{30060: 1}, stars: <int, int>{30010: 3}, power: 2000000)),
        '',
      );
    });

    test('前置关没通 → 先说通关（且带关卡名，不吐裸 id）', () {
      final r = dungeonSweepDisabledReason(sweepTables(), 30010,
          c(stars: <int, int>{30010: 3}, power: 2000000));
      expect(r, contains('需先通关'));
      expect(r, contains('精英天墉城'), reason: '带难度前缀的关名（精英与普通同名）');
    });

    test('本关星数不够 → 说要几星、当前几星', () {
      final r = dungeonSweepDisabledReason(sweepTables(), 30010,
          c(passed: <int, int>{30060: 1}, stars: <int, int>{30010: 1}, power: 2000000));
      expect(r, contains('需 3 星'));
      expect(r, contains('当前 1 星'));
    });

    test('战力不够 → 「战力未达标，需 N」', () {
      expect(
        dungeonSweepDisabledReason(sweepTables(), 30010,
            c(passed: <int, int>{30060: 1}, stars: <int, int>{30010: 3}, power: 107000)),
        '战力未达标，需 1631000',
      );
    });

    test('表里没有这一关 → 空串（控件根本不出现，不在这儿表态）', () {
      expect(dungeonSweepDisabledReason(sweepTables(), 2, c()), '');
    });
  });
}
