import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/domain/account.dart' show SlotInfoRef;
import 'package:zm5/domain/function_open.dart';
import 'package:zm5/tasks/daily_task.dart';
import 'package:zm5/tasks/dungeon_item_config.dart';
import 'package:zm5/tasks/dungeon_items.dart';
import 'package:zm5/tasks/dungeon_material_plan.dart';

/// 刷图项的**配置**纯逻辑：解析 / 选关 / 校验 / 材料批量。
///
/// 口径（用户 2026-11-03）：
/// * 主线不限每关次数与总和（上限 999999）；精英按每关每日上限（2）单独限；
/// * 共享次数的项总和 ≤ 组剩余；
/// * 加入方案按每日上限、本次运行按今日剩余；
/// * 材料批量「高换低 → X」：低于 X 的阶段自动「不处理」。
void main() {
  // 最小配置表：两关精英（每日 2 次）+ 一关共享组（3 次）。
  Object? tables(String name) => switch (name) {
    'Dungeon' => <String, Object?>{
      '30010': <String, Object?>{
        'id': 30010,
        'name': '精英一',
        'difficult': 1,
        'isShowList': 1,
        'dailyCountMax': 2,
        'needLevel': 1,
        // 掉的强化石：`101005005` = 第 4 阶（补强化石判据用）。
        'showItemIds': '101005005',
      },
      '30020': <String, Object?>{
        'id': 30020,
        'name': '精英二',
        'difficult': 1,
        'isShowList': 1,
        'dailyCountMax': 2,
        'needLevel': 1,
      },
      '31010': <String, Object?>{
        'id': 31010,
        'name': '共享一',
        'difficult': 3,
        'isShowList': 1,
        // 十殿真实配置：整组共享 3 次/天（上限取首关 `dailyCountMax`）。
        'dailyCountMax': 3,
      },
      '31020': <String, Object?>{
        'id': 31020,
        'name': '共享二',
        'difficult': 3,
        'isShowList': 1,
        'dailyCountMax': 3,
      },
      '32010': <String, Object?>{
        'id': 32010,
        'name': '噩梦一',
        'difficult': 2,
        'isShowList': 1,
        'dailyCountMax': 268435455,
      },
      // 主线链（id=1 顺 nextId）。
      '1': <String, Object?>{
        'id': 1,
        'name': '主线一',
        'difficult': 0,
        'isShowList': 1,
        'dailyCountMax': 268435455,
        'nextId': -1,
      },
    },
    'DungeonHelper' => <String, Object?>{
      '31010': <String, Object?>{
        'id': 31010,
        'type': 3,
        'name': '十殿',
        'dailyMax': 3,
        'shareDailyDungeonId': '31010',
        'levelIds': '31010;31020',
      },
      '31020': <String, Object?>{
        'id': 31020,
        'type': 3,
        'name': '十殿',
        'dailyMax': 3,
        'shareDailyDungeonId': '31010',
        'levelIds': '31010;31020',
      },
    },
    // 换次数：十殿这一组走 `type=0`（`dungeonId` 名单），单次 1 能量、周额度 9。
    'TimeEnergy' => <String, Object?>{
      '1': <String, Object?>{
        'id': 1,
        'name': '副本次数',
        'type': 0,
        'order': 1,
        'consume_count': 1,
        'weekChangeNum': 9,
        'dungeonId': '31010;31020',
      },
    },
    'Sweep' => <String, Object?>{
      '30020': <String, Object?>{'id': 30020},
    },
    // 强化表：series 1 强化到 1 级要用第 1 阶石头（补强化石判据的最底层）。
    'EquRefine' => <String, Object?>{
      '1': <String, Object?>{
        'series': 1,
        'refineLev': 1,
        'consume_subType': 'spirit;101005002+101005001 4;1',
      },
    },
    'Equipment' => <String, Object?>{
      '1': <String, Object?>{'id': 'eq_sword', 'series': 1},
    },
    'DungeonRoute' => <String, Object?>{'levels': <String, Object?>{}},
    _ => null,
  };

  DailyContext ctx({
    Map<String, Object?> stepParams = const <String, Object?>{},
    Map<int, int> passed = const <int, int>{},
    Map<int, int>? dungeonDaily,
    Object? Function(String)? tablesOf,
    Object? rawInfo,
    Map<int, dynamic> questMap = const <int, dynamic>{},
  }) => DailyContext(
    slot: const _FakeSlot(),
    serverTime: DateTime(2026, 11, 3),
    catalog: const _NoCatalog(),
    questMap: questMap,
    passedLevels: passed,
    monthCardData: null,
    liveness: 0,
    tables: tablesOf ?? tables,
    stepParams: stepParams,
    rawInfo: rawInfo,
    dungeonDaily: dungeonDaily,
  );

  DungeonItemCfg cfgOf(
    Map<String, Object?> levels, [
    String mode = 'custom',
    int? stopAt,
  ]) => DungeonItemCfg.fromRaw(<String, Object?>{
    'mode': mode,
    'stopAt': ?stopAt,
    'levels': levels,
  });

  /// 存档镜像里的兑换事实：能量余额 + 本周已换次数（`TimeEnergy` 第 [rowId] 行）。
  Map<String, Object?> energyInfo({
    int rowId = 1,
    int energy = 20,
    int weeklyUsed = 0,
  }) => <String, Object?>{
    'energy': energy,
    'everyWeekSetting': <String, Object?>{
      'timeEnergy': <String, Object?>{'$rowId': weeklyUsed},
    },
  };

  group('DungeonItemCfg 解析', () {
    test('次数就是「选不选」：没有复选框（用户 2026-11-03）', () {
      const c = DungeonLevelCfg(times: 0, sweep: true);
      expect(c.selected, isFalse, reason: 'times=0 = 不刷，开关也不算选中');
      final plan = DungeonItemCfg.fromRaw(<String, Object?>{
        'mode': 'custom',
        'levels': <String, Object?>{
          '30010': <String, Object?>{'times': 2},
        },
      });
      expect(plan.levelOf(30010).selected, isTrue);
      expect(plan.levelOf(30020).selected, isFalse);
    });

    test('toMap / fromRaw 往返不丢字段', () {
      const plan = DungeonItemCfg(
        mode: DungeonItemMode.needStone,
        levels: <int, DungeonLevelCfg>{},
      );
      final back = DungeonItemCfg.fromRaw(plan.toMap());
      expect(back.mode, DungeonItemMode.needStone);
      expect(back.material.isEmpty, isTrue);
      expect(back.consumptions, isEmpty);
    });
  });

  group('validateDungeonItemCfg：两种上限口径', () {
    test('精英：每关超每日上限（2）→ 拒绝', () {
      final c = ctx();
      final cfg = cfgOf(<String, Object?>{
        '30010': <String, Object?>{'times': 3},
      });
      expect(
        validateDungeonItemCfg(c, dungeonItemOf('dungeon_elite')!, cfg,
            forRun: false),
        contains('每天最多 2 次'),
      );
    });

    test('精英：两关各 2 次都合法（逐关计次，不做总和限制）', () {
      final c = ctx();
      final cfg = cfgOf(<String, Object?>{
        '30010': <String, Object?>{'times': 2},
        '30020': <String, Object?>{'times': 2},
      });
      expect(
        validateDungeonItemCfg(c, dungeonItemOf('dungeon_elite')!, cfg,
            forRun: false),
        isNull,
      );
    });

    test('主线：填 999999 也不拦（不烧次数，用户 2026-11-03）', () {
      final c = ctx();
      final cfg = cfgOf(<String, Object?>{
        '1': <String, Object?>{'times': 999999},
      });
      expect(
        validateDungeonItemCfg(c, dungeonItemOf('dungeon_main')!, cfg,
            forRun: false),
        isNull,
      );
    });

    test('共享组：今天刷完了仍能加入（加入按每日上限、运行按今日剩余）', () {
      // 2026-11-07 用户报的 bug：今天已完成 → 加入时次数被压成 0，卡在输入框里改不动。
      final usedUp = ctx(dungeonDaily: const <int, int>{31010: 3});
      final item = dungeonItemOf('dungeon_ten_yama')!;
      final cfg = cfgOf(<String, Object?>{
        '31010': <String, Object?>{'times': 3},
      });

      expect(
        validateDungeonItemCfg(usedUp, item, cfg, forRun: false),
        isNull,
        reason: '加入 / 编辑方案只看每日上限（3）；今天刷完了也照样能排方案',
      );
      expect(
        validateDungeonItemCfg(usedUp, item, cfg, forRun: true),
        isNotNull,
        reason: '本次运行仍按今日剩余收口（剩 0 → 拒绝）',
      );

      final level = dungeonItemLevels(usedUp, item).firstWhere(
        (r) => r.id == 31010,
      );
      expect(
        dungeonItemLevelInputMax(usedUp, item, cfg, level, forRun: false),
        3,
        reason: '输入框上限 = 每日上限，不能是「今日剩余 0」',
      );
      expect(
        dungeonItemLevelInputMax(usedUp, item, cfg, level, forRun: true),
        0,
        reason: '真跑时填不出超过今日剩余的数',
      );
    });

    test('配了时光能量兑换 → 真跑也按每日上限，不再被今日剩余 0 卡死', () {
      final usedUp = ctx(dungeonDaily: const <int, int>{31010: 3});
      final item = dungeonItemOf('dungeon_ten_yama')!;
      final cfg = DungeonItemCfg.fromRaw(<String, Object?>{
        'mode': 'custom',
        'levels': <String, Object?>{
          '31010': <String, Object?>{'times': 3},
        },
        'exchangeMid': 31010,
        'exchangeTimes': 1,
      });

      expect(
        validateDungeonItemCfg(usedUp, item, cfg, forRun: true),
        isNull,
        reason: '免费次数用完还能用时光能量换，按每日上限 3 验',
      );
      final level = dungeonItemLevels(usedUp, item).firstWhere(
        (r) => r.id == 31010,
      );
      expect(
        dungeonItemLevelInputMax(usedUp, item, cfg, level, forRun: true),
        3,
        reason: '输入框上限按每日上限（免费 + 兑换）',
      );
      final back = DungeonItemCfg.fromRaw(cfg.toMap());
      expect(back.exchangeMid, 31010, reason: '选关要跟着方案 JSON 往返');
      expect(back.exchangeTimes, 1);
    });

    group('时光能量换次数的模式名单与换满（用户 2026-11-11）', () {
    test('只有名单里的模式能配兑换', () {
      DungeonItem it(String t) => dungeonItemOf(t)!;
      const custom = DungeonItemMode.custom;
      const clearAll = DungeonItemMode.clearAll;
      expect(
        dungeonItemModeAllowsExchange(it('dungeon_nightmare'), custom),
        isTrue,
      );
      expect(
        dungeonItemModeAllowsExchange(it('dungeon_nightmare'), clearAll),
        isFalse,
        reason: '噩梦一键通关不领宝箱，不该花能量换次数',
      );
      expect(
        dungeonItemModeAllowsExchange(
            it('dungeon_ten_yama'), DungeonItemMode.heartMethod),
        isTrue,
      );
      expect(
        dungeonItemModeAllowsExchange(
            it('dungeon_nine_tower'), DungeonItemMode.unlockNext),
        isTrue,
      );
      expect(
        dungeonItemModeAllowsExchange(
            it('dungeon_tree_king'), DungeonItemMode.branchQuest),
        isTrue,
      );
      expect(dungeonItemModeAllowsExchange(it('dungeon_pet_forest'), custom),
          isTrue);
      expect(dungeonItemModeAllowsExchange(it('dungeon_wxsg'), custom), isTrue);
      expect(dungeonItemModeAllowsExchange(it('dungeon_main'), custom), isFalse);
      expect(
        dungeonItemModeAllowsExchange(it('dungeon_elite'), custom),
        isFalse,
      );
      expect(
        dungeonItemModeAllowsExchange(it('dungeon_elite'), clearAll),
        isFalse,
      );
    });

    test('自定义 + 兑换：没选关 → 提示先选，真跑不猜', () {
      final c = ctx();
      final item = dungeonItemOf('dungeon_ten_yama')!;
      final cfg = DungeonItemCfg.fromRaw(<String, Object?>{
        'mode': 'custom',
        'exchangeTimes': 1,
        'levels': <String, Object?>{
          '31010': <String, Object?>{'times': 1},
          '31020': <String, Object?>{'times': 1},
        },
      });
      expect(
        validateDungeonItemCfg(c, item, cfg, forRun: false),
        contains('选择一个关卡'),
      );
      final plan = dungeonItemTargets(c, item, cfg, forRun: true);
      expect(plan.targets, isEmpty);
      expect(plan.note, contains('选择一个关卡'));
    });

    test('自定义 + 兑换：只跑选中的那一关，表格里填的次数不参与', () {
      final c = ctx();
      final item = dungeonItemOf('dungeon_ten_yama')!;
      final cfg = DungeonItemCfg.fromRaw(<String, Object?>{
        'mode': 'custom',
        'exchangeMid': 31020,
        'exchangeTimes': 1,
        'levels': <String, Object?>{
          '31010': <String, Object?>{'times': 2},
          '31020': <String, Object?>{'times': 1},
        },
      });
      final plan = dungeonItemTargets(c, item, cfg, forRun: true);
      expect(plan.targets.single.mid, 31020);
    });

    test('自定义 + 换满：免费次数之外接着换，跑到本周额度用完', () {
      // 用户 2026-11-13 九宫塔实测：免费 3 次只是每日额度，换来的次数是**额外**的；
      // 本周用了 3/9 时「换满」应当继续换 6 次，而不是跑完免费 3 次就停。
      final c = ctx(
        dungeonDaily: const <int, int>{31010: 3},
        rawInfo: energyInfo(weeklyUsed: 3),
      );
      final item = dungeonItemOf('dungeon_ten_yama')!;
      final cfg = DungeonItemCfg.fromRaw(<String, Object?>{
        'mode': 'custom',
        'exchangeMid': 31010,
        'exchangeFull': true,
        'levels': <String, Object?>{
          '31010': <String, Object?>{'times': 1},
        },
      });
      expect(
        dungeonItemTargets(c, item, cfg, forRun: true).targets.single.times,
        6,
        reason: '今日免费已用完（剩 0）+ 本周还能换 6 次',
      );
      expect(
        dungeonItemTargets(c, item, cfg, forRun: false).targets.single.times,
        9,
        reason: '配置口径：免费上限 3 + 本周还能换 6 次',
      );
      expect(validateDungeonItemCfg(c, item, cfg, forRun: true), isNull);
      final back = DungeonItemCfg.fromRaw(cfg.toMap());
      expect(back.exchangeFull, isTrue);
      expect(back.exchangeTimes, 0);
    });

    test('兑换开关：换几次 / 换满 任一成立即生效', () {
      const none = DungeonItemCfg();
      expect(none.exchangeActive, isFalse);
      expect(none.withExchangeTimes(2).exchangeActive, isTrue);
      expect(none.withExchangeFull(true).exchangeActive, isTrue);
      expect(
        none.withExchangeTimes(2).withExchangeTimes(0).exchangeActive,
        isFalse,
      );
    });
  });

  test('自定义：一关都没填 → 提示去填次数（没有复选框）', () {
      final c = ctx();
      final cfg = cfgOf(<String, Object?>{});
      expect(
        validateDungeonItemCfg(c, dungeonItemOf('dungeon_nightmare')!, cfg,
            forRun: false),
        contains('填次数'),
      );
    });

    test('一键通关：全部通关也允许保存（保存不校验，真跑时报一句原因）', () {
      final c = ctx(passed: const <int, int>{30010: 1, 30020: 1});
      final cfg = cfgOf(<String, Object?>{}, 'clearAll');
      final item = dungeonItemOf('dungeon_elite')!;
      expect(validateDungeonItemCfg(c, item, cfg, forRun: false), isNull);
      // 真跑到那一步才由选关给出原因。
      expect(
        dungeonItemTargets(c, item, cfg, forRun: true).note,
        contains('已经全部通关'),
      );
    });

    test('补强化石：判不了时按原因分三种提示，不猜', () {
      final cfg = cfgOf(<String, Object?>{}, 'needStone');
      final item = dungeonItemOf('dungeon_elite')!;

      // ① 没进档：tables 正常但 rawInfo 缺。
      expect(
        validateDungeonItemCfg(ctx(), item, cfg, forRun: false),
        contains('没进档'),
      );
      // ② 强化表没加载：连 EquRefine 都取不到（漏热表白名单那种）。
      expect(
        validateDungeonItemCfg(ctx(tablesOf: (_) => null), item, cfg,
            forRun: false),
        contains('EquRefine 未加载'),
      );
      // ③ 有在穿装备但认不出：装备 id 不在 Equipment 表。
      final unknown = ctx(
        rawInfo: <String, Object?>{
          'p1': <String, Object?>{
            'equipments': <String, Object?>{
              '1': <String, Object?>{'id': 'no_such_equip', 'level': 0},
            },
          },
        },
      );
      expect(
        validateDungeonItemCfg(unknown, item, cfg, forRun: false),
        contains('认不出强化阶段'),
      );
    });
  });

  group('dungeonItemTargets：三种模式', () {
    test('自定义：按填了次数的关跑（顺序 = 表内顺序）', () {
      final c = ctx();
      final cfg = cfgOf(<String, Object?>{
        '30020': <String, Object?>{'times': 1, 'sweep': true},
        '30010': <String, Object?>{'times': 2},
      });
      final plan = dungeonItemTargets(
        c,
        dungeonItemOf('dungeon_elite')!,
        cfg,
        forRun: false,
      );
      expect(plan.targets.map((t) => t.mid).toList(), <int>[30010, 30020]);
      expect(plan.targets[1].sweep, isTrue);
    });

    test('运行时按今日剩余收口：精英剩 1 次只跑 1 轮', () {
      // 今日已打 1 次 → 每关剩 1；配 2 次 → 只跑 1。
      final c = DailyContext(
        slot: const _FakeSlot(),
        serverTime: DateTime(2026, 11, 3),
        catalog: const _NoCatalog(),
        questMap: const <int, dynamic>{},
        passedLevels: const <int, int>{},
        monthCardData: null,
        liveness: 0,
        tables: tables,
        stepParams: const <String, Object?>{},
        dungeonDaily: const <int, int>{30010: 1, 30020: 0},
      );
      final cfg = cfgOf(<String, Object?>{
        '30010': <String, Object?>{'times': 2},
      });
      final plan = dungeonItemTargets(
        c,
        dungeonItemOf('dungeon_elite')!,
        cfg,
        forRun: true,
      );
      expect(plan.targets.single.times, 1);
    });

    test('一键通关：只跑没通且门槛通过的关，每关 1 次', () {
      final c = ctx(passed: const <int, int>{30010: 1});
      final cfg = cfgOf(<String, Object?>{}, 'clearAll');
      final plan = dungeonItemTargets(
        c,
        dungeonItemOf('dungeon_elite')!,
        cfg,
        forRun: false,
      );
      expect(plan.targets.map((t) => t.mid), <int>[30020]);
      expect(plan.targets.single.times, 1, reason: '一键通关每关 1 次（用户定）');
    });

    test('一键通关到所选关（含）：打到终点就收手（七轮）', () {
      final c = ctx(passed: const <int, int>{30010: 1});
      final cfg = cfgOf(<String, Object?>{}, 'clearAll', 30020);
      final plan = dungeonItemTargets(
        c,
        dungeonItemOf('dungeon_elite')!,
        cfg,
        forRun: false,
      );
      expect(plan.targets.map((t) => t.mid), <int>[30020]);
    });

    test('一键通关：所选关已通 = 到此为止，后面更不打', () {
      final c = ctx(passed: const <int, int>{30010: 1, 30020: 1});
      final cfg = cfgOf(<String, Object?>{}, 'clearAll', 30010);
      final plan = dungeonItemTargets(
        c,
        dungeonItemOf('dungeon_elite')!,
        cfg,
        forRun: false,
      );
      expect(plan.isEmpty, isTrue);
    });

    test('stopAt 序列化往返不丢，非法值（≤0）归为通到底', () {
      final a = DungeonItemCfg.fromRaw(<String, Object?>{
        'mode': 'clearAll',
        'stopAt': 30020,
      });
      expect(a.stopAt, 30020);
      expect(DungeonItemCfg.fromRaw(a.toMap()).stopAt, 30020);
      final b = DungeonItemCfg.fromRaw(<String, Object?>{
        'mode': 'clearAll',
        'stopAt': 0,
      });
      expect(b.stopAt, isNull);
    });

    test('九宫塔精英开关序列化往返（旧掉落出售 / 能量换次数键不再读）', () {
      final cfg = DungeonItemCfg.fromRaw(<String, Object?>{
        'mode': 'custom',
        'sellItemIds': <Object?>['101014001', '101301014'],
        'buyTimesWithEnergy': true,
        'levels': <String, Object?>{
          '100011': <String, Object?>{'times': 2, 'elite': true},
        },
      });
      expect(cfg.levelOf(100011).elite, isTrue);
      expect(cfg.toMap().containsKey('buyTimesWithEnergy'), isFalse,
          reason: '能量换次数已删除');
      expect(cfg.toMap().containsKey('sellItemIds'), isFalse,
          reason: '掉落材料出售已删除（用户 2026-11-10）');
      final back = DungeonItemCfg.fromRaw(cfg.toMap());
      expect(back.levelOf(100011).elite, isTrue);
    });

    test('天树王「自动出售低级羽毛」开关 JSON 往返', () {
      final cfg = DungeonItemCfg.fromRaw(<String, Object?>{
        'mode': 'custom',
        'sellWeakFeathers': true,
      });
      expect(cfg.sellWeakFeathers, isTrue);
      expect(cfg.toMap()['sellWeakFeathers'], isTrue);
      expect(DungeonItemCfg.fromRaw(cfg.toMap()).sellWeakFeathers, isTrue);
      expect(
        DungeonItemCfg.fromRaw(const <String, Object?>{'mode': 'custom'})
            .sellWeakFeathers,
        isFalse,
      );
    });

    test('一键通关：碰到未解锁的关就停，不跨过去打后面的（四轮口径）', () {
      // 30020 要 999 级 → 解锁不了；一键通关应当只跑 30010 就收手。
      Object? locked(String name) => switch (name) {
        'Dungeon' => <String, Object?>{
          '30010': <String, Object?>{
            'id': 30010,
            'name': '精英一',
            'difficult': 1,
            'isShowList': 1,
            'dailyCountMax': 2,
            'needLevel': 1,
          },
          '30020': <String, Object?>{
            'id': 30020,
            'name': '精英二',
            'difficult': 1,
            'isShowList': 1,
            'dailyCountMax': 2,
            'needLevel': 999,
          },
        },
        'DungeonRoute' => <String, Object?>{'levels': <String, Object?>{}},
        _ => null,
      };
      final c = ctx(tablesOf: locked);
      final cfg = cfgOf(<String, Object?>{}, 'clearAll');
      final plan = dungeonItemTargets(
        c,
        dungeonItemOf('dungeon_elite')!,
        cfg,
        forRun: false,
      );
      expect(plan.targets.map((t) => t.mid), <int>[30010]);
    });

    test('噩梦也有一键通关（不领宝箱一路打）', () {
      final modes = dungeonItemOf('dungeon_nightmare')!.modes;
      expect(modes, contains(DungeonItemMode.clearAll));
      expect(modes.first, DungeonItemMode.custom);
    });

    // ---------------------------------------------------------------
    // 七轮 bug：一键通关只打第一关（日志实测主线 / 精英都是「1 关」）。
    // 根因：第 2 关的 prevId 就是第 1 关，而 passedLevels 是**任务开始时的快照** ——
    // 第 1 关刚打通，快照里还是未通关 → 第 2 关判「需先通关第 1 关」→ 立刻收手。
    // ---------------------------------------------------------------
    Object? chainTables(String name) => switch (name) {
      'Dungeon' => <String, Object?>{
        '1': <String, Object?>{
          'id': 1,
          'name': '碧玉径',
          'difficult': 0,
          'isShowList': 1,
          'dailyCountMax': 268435455,
          'needLevel': 1,
          'prevId': '-1',
          'nextId': 2,
        },
        '2': <String, Object?>{
          'id': 2,
          'name': '邀月廊',
          'difficult': 0,
          'isShowList': 1,
          'dailyCountMax': 268435455,
          'needLevel': 1,
          'prevId': '1',
          'nextId': 3,
        },
        '3': <String, Object?>{
          'id': 3,
          'name': '昆仑宫',
          'difficult': 0,
          'isShowList': 1,
          'dailyCountMax': 268435455,
          'needLevel': 1,
          'prevId': '2',
          'nextId': -1,
        },
        // 精英：30010 的 prev 挂着同名主线关（1），30020 挂着 30010 + 主线 2。
        '30010': <String, Object?>{
          'id': 30010,
          'name': '碧玉径',
          'difficult': 1,
          'isShowList': 1,
          'dailyCountMax': 2,
          'needLevel': 1,
          'prevId': '1',
        },
        '30020': <String, Object?>{
          'id': 30020,
          'name': '邀月廊',
          'difficult': 1,
          'isShowList': 1,
          'dailyCountMax': 2,
          'needLevel': 1,
          'prevId': '30010;2',
        },
      },
      'DungeonRoute' => <String, Object?>{'levels': <String, Object?>{}},
      _ => null,
    };

    test('一键通关：主线顺 prevId 链一路打通，不再只打第一关（七轮 bug）', () {
      final c = ctx(tablesOf: chainTables);
      final plan = dungeonItemTargets(
        c,
        dungeonItemOf('dungeon_main')!,
        cfgOf(<String, Object?>{}, 'clearAll'),
        forRun: false,
      );
      expect(plan.targets.map((t) => t.mid), <int>[1, 2, 3]);
      expect(plan.stoppedAt, isNull);
    });

    test('一键通关：表内前置忽略，表外前置（同名主线关）照样拦住', () {
      final item = dungeonItemOf('dungeon_elite')!;
      final cfg = cfgOf(<String, Object?>{}, 'clearAll');

      // 主线 1 已通、主线 2 没通：30010 能打，30020 差主线「邀月廊」。
      final a = dungeonItemTargets(
        ctx(tablesOf: chainTables, passed: const <int, int>{1: 1}),
        item,
        cfg,
        forRun: false,
      );
      expect(
        a.targets.map((t) => t.mid),
        <int>[30010],
        reason: '30010 的表内前置（无）+ 表外前置（主线 1）都满足',
      );
      expect(a.stoppedAt, contains('邀月廊'));

      // 主线 2 通了 → 两关连着打。
      final b = dungeonItemTargets(
        ctx(tablesOf: chainTables, passed: const <int, int>{1: 1, 2: 1}),
        item,
        cfg,
        forRun: false,
      );
      expect(b.targets.map((t) => t.mid), <int>[30010, 30020]);
      expect(b.stoppedAt, isNull);
    });

    test('一键通关：配置 / 加入方案时不按门槛拦，真跑时才停（2026-11-04 口径）', () {
      // 用「要 999 级」造一个当场进不去的关（等价于主线没通的前置）。
      Object? locked(String name) => switch (name) {
        'Dungeon' => <String, Object?>{
          '30010': <String, Object?>{
            'id': 30010,
            'name': '精英一',
            'difficult': 1,
            'isShowList': 1,
            'dailyCountMax': 2,
            'needLevel': 1,
          },
          '30020': <String, Object?>{
            'id': 30020,
            'name': '精英二',
            'difficult': 1,
            'isShowList': 1,
            'dailyCountMax': 2,
            'needLevel': 999,
          },
        },
        'DungeonRoute' => <String, Object?>{'levels': <String, Object?>{}},
        _ => null,
      };
      final c = ctx(tablesOf: locked);
      final cfg = cfgOf(<String, Object?>{}, 'clearAll');
      final item = dungeonItemOf('dungeon_elite')!;

      // ① 不判门槛：两关都收进来（前面步骤可能先把主线打通）。
      final plan = dungeonItemTargets(
        c,
        item,
        cfg,
        forRun: false,
        checkGate: false,
      );
      expect(plan.targets.map((t) => t.mid), <int>[30010, 30020]);

      // ② 校验放行：加入方案 / 点运行都不再因「没解锁」被拦。
      expect(validateDungeonItemCfg(c, item, cfg, forRun: false), isNull);
      expect(validateDungeonItemCfg(c, item, cfg, forRun: true), isNull);

      // ③ 真跑到这一关仍会停（默认 checkGate = true）——运行时再判。
      final atRun = dungeonItemTargets(c, item, cfg, forRun: true);
      expect(atRun.targets.map((t) => t.mid), <int>[30010]);
    });

    test('补强化石：要补的关用完当日次数，不是每关只打 1 次（四轮口径）', () {
      final c = ctx(
        rawInfo: <String, Object?>{
          'p1': <String, Object?>{
            'equipments': <String, Object?>{
              '1': <String, Object?>{'id': 'eq_sword', 'level': 0},
            },
          },
        },
      );
      final cfg = cfgOf(<String, Object?>{}, 'needStone');
      final plan = dungeonItemTargets(
        c,
        dungeonItemOf('dungeon_elite')!,
        cfg,
        forRun: false,
      );
      // 30010 掉第 4 阶 > 当前缺的第 1 阶 → 要补；每日上限 2 → 跑 2 次。
      expect(plan.targets.map((t) => t.mid), <int>[30010]);
      expect(plan.targets.single.times, 2);
    });

    test('补强化石：掉「正好等于最低阶段」的关也要刷（2026-11-15 衣服 111 级卡料）', () {
      // 装备强化到 1 级要第 1 阶石头；一关掉第 1 阶（等于最低阶段），
      // 另一关掉第 2 阶（更高）。两关都必须是目标 —— 严格大于会漏掉第 1 阶那关。
      Object? exact(String name) => switch (name) {
        'Dungeon' => <String, Object?>{
          '30010': <String, Object?>{
            'id': 30010,
            'name': '精英一',
            'difficult': 1,
            'isShowList': 1,
            'dailyCountMax': 2,
            'needLevel': 1,
            'showItemIds': '101005002',
          },
          '30020': <String, Object?>{
            'id': 30020,
            'name': '精英二',
            'difficult': 1,
            'isShowList': 1,
            'dailyCountMax': 2,
            'needLevel': 1,
            'showItemIds': '101005003',
          },
        },
        'EquRefine' => <String, Object?>{
          '1': <String, Object?>{
            'series': 1,
            'refineLev': 1,
            'consume_subType': 'spirit;101005002+101005001 4;1',
          },
        },
        'Equipment' => <String, Object?>{
          '1': <String, Object?>{'id': 'eq_sword', 'series': 1},
        },
        'DungeonRoute' => <String, Object?>{'levels': <String, Object?>{}},
        _ => null,
      };
      final c = ctx(
        tablesOf: exact,
        rawInfo: <String, Object?>{
          'p1': <String, Object?>{
            'equipments': <String, Object?>{
              '1': <String, Object?>{'id': 'eq_sword', 'level': 0},
            },
          },
        },
      );
      final plan = dungeonItemTargets(
        c,
        dungeonItemOf('dungeon_elite')!,
        cfgOf(<String, Object?>{}, 'needStone'),
        forRun: false,
      );
      expect(plan.targets.map((t) => t.mid), <int>[30010, 30020]);
    });
  });

  // ---------------------------------------------------------------
  // 九宫塔「一键通关」：层级解锁看 `Dungeon.prevId`（`100021.prevId='100014;9'`），
  // 客户端 `NineTower1View.checkPrevId`（:273-331）。四组共享 3 次/天。
  // ---------------------------------------------------------------
  group('九宫塔「一键通关」', () {
    final nine = dungeonItemOf('dungeon_nine_tower')!;

    /// 九宫塔假表：三层 + 普通主线「玉英宫」（id 9）。
    /// `100014` 是 `100011` 的结算层（不在 `DungeonHelper` 名单里）。
    Object? Function(String)? nineTables({
      int cap = 3,
      Map<int, String> prev = const <int, String>{},
    }) {
      Object? table(String name) => switch (name) {
        'Dungeon' => <String, Object?>{
          '100011': <String, Object?>{
            'id': 100011,
            'name': '九宫玄塔一层',
            'difficult': 3,
            'isShowList': 1,
            'dailyCountMax': cap,
            'needLevel': 1,
            'prevId': prev[100011] ?? '-1',
          },
          '100021': <String, Object?>{
            'id': 100021,
            'name': '九宫玄塔二层',
            'difficult': 3,
            'isShowList': 1,
            'dailyCountMax': 268435455,
            'needLevel': 1,
            'prevId': prev[100021] ?? '100014;9',
          },
          '100031': <String, Object?>{
            'id': 100031,
            'name': '九宫玄塔三层',
            'difficult': 3,
            'isShowList': 1,
            'dailyCountMax': 268435455,
            'needLevel': 1,
            'prevId': prev[100031] ?? '100021;15',
          },
          // 表外前置：普通主线「玉英宫」。
          '9': <String, Object?>{
            'id': 9,
            'name': '玉英宫',
            'difficult': 0,
            'isShowList': 1,
            'dailyCountMax': 268435455,
            'needLevel': 1,
            'prevId': '-1',
          },
        },
        'DungeonHelper' => <String, Object?>{
          '100011': <String, Object?>{
            'id': 100011,
            'type': 1,
            'shareDailyDungeonId': '100011;100021;100031',
          },
          '100021': <String, Object?>{
            'id': 100021,
            'type': 1,
            'shareDailyDungeonId': '100011;100021;100031',
          },
          '100031': <String, Object?>{
            'id': 100031,
            'type': 1,
            'shareDailyDungeonId': '100011;100021;100031',
          },
        },
        // 九宫塔的结算层在流程表里（`100014` 是 `100011` 的 main）。
        'DungeonRoute' => <String, Object?>{
          'levels': <String, Object?>{
            '100011': <String, Object?>{'main': <int>[100014]},
            '100021': <String, Object?>{'main': <int>[100029]},
            '100031': <String, Object?>{'main': <int>[100039]},
          },
        },
        // 四组共享一份兑换额度：单次 1 能量、每周 9 次。
        'TimeEnergy' => <String, Object?>{
          '3': <String, Object?>{
            'id': 3,
            'name': '九宫塔次数',
            'type': 0,
            'order': 4,
            'consume_count': 1,
            'weekChangeNum': 9,
            'dungeonId': '100011;100021;100031',
          },
        },
        _ => null,
      };
      return table;
    }

    DungeonTargetPlan planOf(
      DailyContext c, {
      bool forRun = false,
      bool checkGate = true,
    }) => dungeonItemTargets(
      c,
      nine,
      cfgOf(<String, Object?>{}, 'unlockNext'),
      forRun: forRun,
      checkGate: checkGate,
    );

    test('只有九宫塔有逐层推进的「一键通关」，其它刷图项不变', () {
      expect(
        nine.modes,
        <DungeonItemMode>[
          DungeonItemMode.custom,
          DungeonItemMode.unlockNext,
        ],
      );
      for (final type in <String>[
        'dungeon_ten_yama',
        'dungeon_pet_forest',
        'dungeon_wxsg',
        'dungeon_tree_king',
        'dungeon_nightmare',
        'dungeon_elite',
        'dungeon_main',
      ]) {
        expect(
          dungeonItemOf(type)!.modes,
          isNot(contains(DungeonItemMode.unlockNext)),
          reason: '$type 不该有一键通关（unlockNext）',
        );
      }
      expect(dungeonItemModeLabel(DungeonItemMode.unlockNext), '一键通关');
      expect(dungeonItemModeHint(DungeonItemMode.unlockNext), contains('重复'));
    });

    test('下一关可进：按表内顺序给它 1 次（流程关 100014 不算门槛）', () {
      // 一层已通、玉英宫已通；二层 prev 是「100014;9」——
      // 100014 是本项自己的流程关，不能当表外前置拦（否则永远打不动二层）。
      final c = ctx(
        tablesOf: nineTables(
          // 三层只挂表内前置，避免被表外的 15 挡住，专心验证链式解锁。
          prev: const <int, String>{100031: '100021'},
        ),
        passed: const <int, int>{100011: 1, 9: 1},
      );
      final plan = planOf(c);
      expect(
        plan.targets.map((t) => t.mid),
        <int>[100021, 100031, 100031],
        reason: '两关各 1 次，剩 1 次重复最后一关',
      );
      expect(plan.stoppedAt, isNull);
    });

    test('下一关被表外前置卡住：回头重复当前可打的最后一关，用满次数', () {
      // 一层已通，玉英宫没通 → 二层进不去（表外前置），只能重复一层。
      final c = ctx(
        tablesOf: nineTables(),
        passed: const <int, int>{100011: 1},
      );
      final plan = planOf(c);
      expect(plan.targets.map((t) => t.mid), <int>[100011, 100011, 100011]);
      expect(plan.stoppedAt, contains('玉英宫'));
      expect(plan.stoppedAt, contains('需先通关'));
      expect(plan.note, isNull);

      // 真跑按今日剩余截断：共享每天 3 次、已用 2 次 → 只剩 1 次。
      final atRun = planOf(
        ctx(
          tablesOf: nineTables(),
          passed: const <int, int>{100011: 1},
          dungeonDaily: const <int, int>{100011: 2},
        ),
        forRun: true,
      );
      expect(atRun.targets.map((t) => t.mid), <int>[100011]);
    });

    test('全部通关：重复最后一关', () {
      final c = ctx(
        tablesOf: nineTables(),
        passed: const <int, int>{100011: 1, 100021: 1, 100031: 1},
      );
      final plan = planOf(c);
      expect(plan.targets.map((t) => t.mid), <int>[100031, 100031, 100031]);
      expect(plan.note, isNull);
    });

    test('第一关就进不去：不给 target，note 写清哪一关、什么原因', () {
      final c = ctx(
        tablesOf: nineTables(prev: const <int, String>{100011: '9'}),
      );
      final plan = planOf(c);
      expect(plan.isEmpty, isTrue);
      expect(plan.note, contains('九宫玄塔一层'));
      expect(plan.note, contains('玉英宫'));
      expect(plan.stoppedAt, contains('需先通关'));
      // 配置 / 加入方案**不按门槛拦**（用户 2026-11-04：前面的步骤可能先把地图打通）：
      // 能保存；本次运行才按当时的存档判。
      expect(
        validateDungeonItemCfg(
          c,
          nine,
          cfgOf(<String, Object?>{}, 'unlockNext'),
          forRun: false,
        ),
        isNull,
      );
      expect(
        validateDungeonItemCfg(
          c,
          nine,
          cfgOf(<String, Object?>{}, 'unlockNext'),
          forRun: true,
        ),
        contains('玉英宫'),
      );
    });

    test('配置校验不按门槛拦（checkGate=false）：只要模式可保存', () {
      final c = ctx(
        tablesOf: nineTables(prev: const <int, String>{100011: '9'}),
      );
      final plan = planOf(c, checkGate: false);
      expect(
        plan.targets.map((t) => t.mid),
        <int>[100011, 100021, 100031],
        reason: '不判门槛 → 按表内顺序把没通的关收进来',
      );
      expect(plan.note, isNull);
      expect(plan.stoppedAt, isNull);
    });

    test('unlockNext 序列化往返', () {
      const cfg = DungeonItemCfg(mode: DungeonItemMode.unlockNext);
      expect(cfg.toMap()['mode'], 'unlockNext');
      expect(
        DungeonItemCfg.fromRaw(cfg.toMap()).mode,
        DungeonItemMode.unlockNext,
      );
      expect(dungeonItemModeOf('unlockNext'), DungeonItemMode.unlockNext);
      expect(dungeonItemSummary(nine, cfg.toParams()), '一键通关');
    });

    test('「通关到」：推进到所选关（含）就停，不再往后解锁', () {
      // 一层、玉英宫已通，通关到二层 → 只打二层，三层不进链；
      // 剩 2 次重复二层（用户 2026-11-10 拍板：到终点后剩余次数重复最后一关）。
      final c = ctx(
        tablesOf: nineTables(
          prev: const <int, String>{100031: '100021'},
        ),
        passed: const <int, int>{100011: 1, 9: 1},
      );
      final plan = dungeonItemTargets(
        c,
        nine,
        cfgOf(<String, Object?>{}, 'unlockNext', 100021),
        forRun: false,
        checkGate: true,
      );
      expect(
        plan.targets.map((t) => t.mid),
        <int>[100021, 100021, 100021],
        reason: '链到二层为止（1 次），剩余 2 次重复二层；三层不出现',
      );
      expect(plan.stoppedAt, isNull);
      expect(plan.note, isNull);
    });

    test('「通关到」所选关已通：不再推进，剩余次数重复这一关', () {
      final c = ctx(
        tablesOf: nineTables(
          prev: const <int, String>{100031: '100021'},
        ),
        passed: const <int, int>{100011: 1, 100021: 1, 9: 1},
      );
      final plan = dungeonItemTargets(
        c,
        nine,
        cfgOf(<String, Object?>{}, 'unlockNext', 100021),
        forRun: false,
        checkGate: true,
      );
      expect(plan.targets.map((t) => t.mid), <int>[100021, 100021, 100021]);
      expect(plan.stoppedAt, isNull);
    });

    test('「通关到」在门槛之后：先被门槛拦下，到不了所选关', () {
      // 一层已通、玉英宫没通 → 二层被表外前置卡住，即使通关到三层也到不了。
      final c = ctx(
        tablesOf: nineTables(),
        passed: const <int, int>{100011: 1},
      );
      final plan = dungeonItemTargets(
        c,
        nine,
        cfgOf(<String, Object?>{}, 'unlockNext', 100031),
        forRun: false,
        checkGate: true,
      );
      expect(plan.targets.map((t) => t.mid), <int>[100011, 100011, 100011]);
      expect(plan.stoppedAt, contains('玉英宫'));
    });

    // 用户 2026-11-13 九宫塔实测：免费 3 次跑完后还有周额度 / 能量却没换。
    // 根因：把 `Dungeon.dailyCountMax`（3）当成了兑换后的总数；官方口径是
    // **兑换 = 免费次数之外的额外次数**，能换多少只看周额度 + 能量。
    test('换满：免费次数之外接着换到本周额度用完', () {
      final c = ctx(
        tablesOf: nineTables(),
        passed: const <int, int>{100011: 1, 9: 1},
        dungeonDaily: const <int, int>{100011: 3},
        rawInfo: energyInfo(rowId: 3, energy: 11, weeklyUsed: 3),
      );
      DungeonTargetPlan run(bool forRun) => dungeonItemTargets(
        c,
        nine,
        cfgOf(<String, Object?>{}, 'unlockNext').withExchangeFull(true),
        forRun: forRun,
      );
      int total(DungeonTargetPlan p) =>
          p.targets.fold<int>(0, (a, t) => a + t.times);

      expect(total(run(true)), 6, reason: '今日免费剩 0 + 本周还能换 6 次');
      expect(
        total(run(false)),
        9,
        reason: '配置口径：免费上限 3 + 本周还能换 6 次',
      );
      expect(
        validateDungeonItemCfg(
          c,
          nine,
          cfgOf(<String, Object?>{}, 'unlockNext').withExchangeFull(true),
          forRun: true,
        ),
        isNull,
      );
    });

    test('换满：本周额度已用尽 → 只跑免费次数', () {
      final c = ctx(
        tablesOf: nineTables(),
        passed: const <int, int>{100011: 1, 9: 1},
        rawInfo: energyInfo(rowId: 3, energy: 99, weeklyUsed: 9),
      );
      final plan = dungeonItemTargets(
        c,
        nine,
        cfgOf(<String, Object?>{}, 'unlockNext').withExchangeFull(true),
        forRun: true,
      );
      expect(plan.targets.fold<int>(0, (a, t) => a + t.times), 3);
    });
  });

  group('MaterialPlan 批量与摘要', () {
    test('全阶段「高换低 → 神将」：低于神将的阶段自动不处理', () {
      const plan = MaterialPlan.empty();
      final out = plan.applyRange(from: 1, to: 27, act: MaterialAct.exchange, target: 20);
      expect(out.ruleOf(20).act, MaterialAct.keep, reason: '等于目标 = 不处理');
      expect(out.ruleOf(10).act, MaterialAct.keep, reason: '低于目标 = 不处理');
      expect(out.ruleOf(21).act, MaterialAct.exchange);
      expect(out.ruleOf(21).to, 20);
      expect(out.ruleOf(27).to, 20);
    });

    test('批量出售后可被单条覆盖', () {
      var plan = const MaterialPlan.empty()
          .applyRange(from: 1, to: 27, act: MaterialAct.sell);
      plan = plan.applyRange(from: 5, to: 5, act: MaterialAct.keep);
      expect(plan.ruleOf(4).act, MaterialAct.sell);
      expect(plan.ruleOf(5).isKeep, isTrue);
      expect(plan.ruleOf(6).act, MaterialAct.sell);
    });

    test('摘要：出售几阶 + 高换低到哪阶', () {
      final plan = const MaterialPlan.empty()
          .applyRange(from: 21, to: 27, act: MaterialAct.exchange, target: 20)
          .applyRange(from: 1, to: 3, act: MaterialAct.sell);
      final text = plan.summarize(_Namer());
      expect(text, contains('出售 3 阶'));
      expect(text, contains('高换低→20阶'));
    });
  });

  // ---------------------------------------------------------------
  // 十殿「养心法」（用户 2026-11-09）：按品阶养 1p 心法，品阶 → 殿用
  // 丹药材料掉落反查（不再用 `Compose.dungeonId`——它全是主线第 1 关）。
  // ---------------------------------------------------------------
  group('十殿养心法', () {
    Map<String, Object?> pill(
      int id,
      String name,
      String target,
      int level,
      String material,
    ) => <String, Object?>{
      'id': id,
      'labelType': 3,
      'name': name,
      'targetId': target,
      'targetType': 'item',
      'composeLevel': level,
      'dungeonId': 268435455,
      'mifangId': 268435455,
      'composeExp': 10,
      'consume_type': 'item',
      'consume_subType': material,
      'consume_count': '1',
    };

    Map<String, Object?> medical(
      int rowId,
      String id,
      String name,
      int grade,
      int heartId,
    ) => <String, Object?>{
      'id': id,
      'name': name,
      'grade': grade,
      'numMax': 3,
      'heartId': heartId,
      'heartLev': 5,
    };

    Object? Function(String) heartTables() => (name) => switch (name) {
      'Dungeon' => <String, Object?>{
        '1': <String, Object?>{
          'id': 1,
          'name': '主线一',
          'difficult': 0,
          'isShowList': 1,
          'dailyCountMax': 268435455,
          'nextId': -1,
        },
        '400101': <String, Object?>{
          'id': 400101,
          'name': '玄冥宫',
          'difficult': 3,
          'isShowList': 0,
          'dailyCountMax': 3,
          'dropId': '-1;4201',
        },
        '400201': <String, Object?>{
          'id': 400201,
          'name': '普明宫',
          'difficult': 3,
          'isShowList': 0,
          'dailyCountMax': 3,
          'dropId': '-1;4202',
        },
      },
      'DungeonHelper' => <String, Object?>{
        '400101': <String, Object?>{
          'id': 400101,
          'type': 3,
          'order': 1,
          'shareDailyDungeonId': '400101;400201',
        },
        '400201': <String, Object?>{
          'id': 400201,
          'type': 3,
          'order': 2,
          'shareDailyDungeonId': '400101;400201',
        },
      },
      'Drop' => <String, Object?>{
        '4201': <String, Object?>{'itemId': '101025001;101025002'},
        '4202': <String, Object?>{'itemId': '101025005;101025006'},
      },
      'Compose' => <String, Object?>{
        '3001': pill(3001, '一品丹A', '50503937', 1, '101025001'),
        '3002': pill(3002, '一品丹B', '50503938', 1, '101025002'),
        '3007': pill(3007, '二品丹A', '50503943', 2, '101025005'),
        '3008': pill(3008, '二品丹B', '50503944', 2, '101025006'),
      },
      'Medical' => <String, Object?>{
        '101008001': medical(1, '50503937', '一品丹A', 1, 10001),
        '101008002': medical(2, '50503938', '一品丹B', 1, 10002),
        '101008003': medical(3, '50503943', '二品丹A', 2, 10001),
        '101008004': medical(4, '50503944', '二品丹B', 2, 10002),
      },
      'TimeEnergy' => <String, Object?>{
        '1': <String, Object?>{
          'id': 1,
          'name': '副本次数',
          'type': 0,
          'order': 1,
          'consume_count': 1,
          'weekChangeNum': 9,
          'dungeonId': '400101;400201',
        },
      },
      'DungeonRoute' => <String, Object?>{'levels': <String, Object?>{}},
      _ => null,
    };

    DailyContext heartCtx({
      required int stoveLevel,
      required Map<String, Object?> medicalUsed,
      Map<int, int>? dungeonDaily,
      int weeklyUsed = 0,
      int energy = 20,
    }) => ctx(
      tablesOf: heartTables(),
      rawInfo: <String, Object?>{
        'compose': <String, Object?>{'level': stoveLevel, 'exp': 0},
        'p1': <String, Object?>{'medical': medicalUsed},
        ...energyInfo(energy: energy, weeklyUsed: weeklyUsed),
      },
      dungeonDaily: dungeonDaily,
    );

    const halfTwo = <String, Object?>{
      '101008001': 3,
      '101008002': 3,
      '101008003': 3,
    };
    final item = dungeonItemOf('dungeon_ten_yama')!;
    const cfg = DungeonItemCfg(mode: DungeonItemMode.heartMethod);

    test('最低没满的一品能炼 → 打一品殿（玄冥宫）', () {
      final c = heartCtx(stoveLevel: 1, medicalUsed: const <String, Object?>{});
      final plan = dungeonItemTargets(c, item, cfg, forRun: true);
      expect(plan.targets.single.mid, 400101);
      expect(plan.targets.single.times, 3);
    });

    test('一品已满、二品能炼 → 打二品殿（普明宫）', () {
      final c = heartCtx(stoveLevel: 2, medicalUsed: halfTwo);
      final plan = dungeonItemTargets(c, item, cfg, forRun: true);
      expect(plan.targets.single.mid, 400201);
    });

    test('一品已满、二品炼不了 → 继续刷能炼的一品殿', () {
      final c = heartCtx(stoveLevel: 1, medicalUsed: halfTwo);
      final plan = dungeonItemTargets(c, item, cfg, forRun: true);
      expect(plan.targets.single.mid, 400101);
    });

    test('全部养满 → 打能炼的最高品阶（二品）', () {
      final c = heartCtx(
        stoveLevel: 2,
        medicalUsed: <String, Object?>{
          ...halfTwo,
          '101008004': 3,
        },
      );
      final plan = dungeonItemTargets(c, item, cfg, forRun: true);
      expect(plan.targets.single.mid, 400201);
    });

    test('一炉都炼不了 → 不给 target，写明原因', () {
      final c = heartCtx(stoveLevel: 0, medicalUsed: const <String, Object?>{});
      final plan = dungeonItemTargets(c, item, cfg, forRun: true);
      expect(plan.isEmpty, isTrue);
      expect(plan.note, contains('炼不了任何品阶'));
    });

    test('旧模式键 powerUp 不再兼容（按自定义）', () {
      expect(dungeonItemModeOf('powerUp'), DungeonItemMode.custom);
      expect(dungeonItemModeOf('heartMethod'), DungeonItemMode.heartMethod);
      expect(dungeonItemSummary(item, cfg.toParams()), '养心法');
    });

    // 自动出售已满心法材料（用户 2026-11-10）：
    // 只卖吃满品阶、别的品阶不再需要的材料；冲炉用的最高可炼品阶材料留着。
    Map<String, Object?> infoOf(
      int stoveLevel,
      Map<String, Object?> used,
    ) => <String, Object?>{
      'compose': <String, Object?>{'level': stoveLevel},
      'p1': <String, Object?>{'medical': used},
    };

    const fullOne = <String, Object?>{
      '101008001': 3,
      '101008002': 3,
    };

    test('最高阶保留例外：一品已满但二品炉没解锁 → 一品材料不卖（留着冲炉）', () {
      expect(
        fullHeartMatsToSell(infoOf(1, fullOne), heartTables()),
        isEmpty,
      );
    });

    test('二品炉已解锁、一品已满且材料不被别的品需要 → 卖一品材料', () {
      expect(
        fullHeartMatsToSell(infoOf(2, fullOne), heartTables()),
        <String>['101025001', '101025002'],
      );
    });

    test('两品都满 → 四品材料全卖', () {
      expect(
        fullHeartMatsToSell(
          infoOf(2, <String, Object?>{
            ...fullOne,
            '101008003': 3,
            '101008004': 3,
          }),
          heartTables(),
        ),
        <String>['101025001', '101025002', '101025005', '101025006'],
      );
    });

    test('开关 JSON 往返不丢', () {
      const withSell = DungeonItemCfg(
        mode: DungeonItemMode.heartMethod,
        sellFullHeartMats: true,
      );
      expect(DungeonItemCfg.fromRaw(withSell.toMap()).sellFullHeartMats, isTrue);
      expect(
        const DungeonItemCfg(mode: DungeonItemMode.heartMethod)
            .toMap()
            .containsKey('sellFullHeartMats'),
        isFalse,
      );
    });

    // 时光能量兑换（用户 2026-11-11）：换几次 = 免费跑完后再换几次，
    // 换满 = 免费额度之外一路换到本周额度用完（用户 2026-11-13 修正）。
    test('换几次：今日剩 0 + 换 2 次 → 打 2 次', () {
      final c = heartCtx(
        stoveLevel: 1,
        medicalUsed: const <String, Object?>{},
        dungeonDaily: const <int, int>{400101: 3},
      );
      final plan = dungeonItemTargets(
        c,
        item,
        cfg.withExchangeTimes(2),
        forRun: true,
      );
      expect(plan.targets.single.mid, 400101);
      expect(plan.targets.single.times, 2);
    });

    test('换满：免费上限 3 + 本周还能换的 6 次 = 9 次', () {
      final c = heartCtx(
        stoveLevel: 1,
        medicalUsed: const <String, Object?>{},
        weeklyUsed: 3,
      );
      final plan = dungeonItemTargets(
        c,
        item,
        cfg.withExchangeFull(true),
        forRun: true,
      );
      expect(plan.targets.single.times, 9);
    });

    test('换几次超过本周额度 → 收到「免费 + 本周剩余」', () {
      final c = heartCtx(
        stoveLevel: 1,
        medicalUsed: const <String, Object?>{},
        weeklyUsed: 3,
      );
      expect(
        dungeonItemTargets(
          c,
          item,
          cfg.withExchangeTimes(9),
          forRun: true,
        ).targets.single.times,
        9,
        reason: '免费 3 + 想换 9 次，但本周只剩 6 次 → 9',
      );
      expect(
        dungeonItemTargets(c, item, cfg, forRun: true).targets.single.times,
        3,
        reason: '没配兑换时按今日剩余跑',
      );
    });
  });

  // ---------------------------------------------------------------
  // 九宫塔：精英层不再单独列出，普通层行上加「精英」开关。
  // ---------------------------------------------------------------
  group('九宫塔精英开关', () {
    Object? Function(String) nineTables() => (name) => switch (name) {
      'Dungeon' => <String, Object?>{
        '100011': <String, Object?>{
          'id': 100011,
          'name': '九宫玄塔一层',
          'difficult': 3,
          'isShowList': 0,
          'dailyCountMax': 3,
          'needLevel': 1,
          'prevId': '-1',
          'mapURL': 'magic_1-',
        },
        '100021': <String, Object?>{
          'id': 100021,
          'name': '九宫玄塔二层',
          'difficult': 3,
          'isShowList': 0,
          'dailyCountMax': 3,
          'needLevel': 1,
          'prevId': '100011',
          'mapURL': 'magic_2-',
        },
        '100101': <String, Object?>{
          'id': 100101,
          'name': '精英九宫玄塔-第1层',
          'difficult': 3,
          'isShowList': 0,
          'dailyCountMax': 3,
          'needLevel': 1,
          'prevId': '100011',
          'mapURL': 'elite_magic_1',
        },
        '100102': <String, Object?>{
          'id': 100102,
          'name': '精英九宫玄塔-第2层',
          'difficult': 3,
          'isShowList': 0,
          'dailyCountMax': 3,
          'needLevel': 1,
          'prevId': '100021',
          'mapURL': 'elite_magic_2',
        },
      },
      'DungeonHelper' => <String, Object?>{
        '100011': <String, Object?>{
          'id': 100011,
          'type': 1,
          'order': 1,
          'shareDailyDungeonId': '100011;100021;100101;100102',
        },
        '100021': <String, Object?>{
          'id': 100021,
          'type': 1,
          'order': 2,
          'shareDailyDungeonId': '100011;100021;100101;100102',
        },
        '100101': <String, Object?>{
          'id': 100101,
          'type': 8,
          'order': 1,
          'shareDailyDungeonId': '100011;100021;100101;100102',
        },
        '100102': <String, Object?>{
          'id': 100102,
          'type': 8,
          'order': 2,
          'shareDailyDungeonId': '100011;100021;100101;100102',
        },
      },
      'DungeonRoute' => <String, Object?>{'levels': <String, Object?>{}},
      _ => null,
    };

    final item = dungeonItemOf('dungeon_nine_tower')!;

    test('普通层行带精英层 id；精英行标记为不再单独列出', () {
      final c = ctx(tablesOf: nineTables());
      final rows = dungeonItemLevels(c, item);
      expect(rows.firstWhere((r) => r.id == 100011).eliteId, 100101);
      expect(rows.firstWhere((r) => r.id == 100101).isEliteNineTower, isTrue);
    });

    test('精英开关打开 → 实际打精英层', () {
      final c = ctx(tablesOf: nineTables());
      final cfg = DungeonItemCfg.fromRaw(<String, Object?>{
        'mode': 'custom',
        'levels': <String, Object?>{
          '100011': <String, Object?>{'times': 1, 'elite': true},
        },
      });
      final plan = dungeonItemTargets(c, item, cfg, forRun: false);
      expect(plan.targets.single.mid, 100101);
    });

    test('旧配置里单独勾的精英层 → 折叠成普通层的精英开关', () {
      final c = ctx(tablesOf: nineTables());
      final old = DungeonItemCfg.fromRaw(<String, Object?>{
        'mode': 'custom',
        'levels': <String, Object?>{
          '100101': <String, Object?>{'times': 2},
        },
      });
      final migrated = migrateNineTowerCfg(c, item, old);
      expect(migrated.levelOf(100011).times, 2);
      expect(migrated.levelOf(100011).elite, isTrue);
      expect(migrated.levelOf(100101).selected, isFalse);
    });

    test('一键通关模式只推进普通层，不自动打精英层', () {
      final c = ctx(tablesOf: nineTables());
      final cfg = DungeonItemCfg.fromRaw(<String, Object?>{'mode': 'unlockNext'});
      final plan = dungeonItemTargets(
        c,
        item,
        cfg,
        forRun: false,
        checkGate: false,
      );
      expect(plan.targets.map((t) => t.mid), isNot(contains(100101)));
      expect(plan.targets.map((t) => t.mid), contains(100011));
    });
  });

  group('一键通关模式隐藏', () {
    test('只在运行时隐藏：编辑方案照常保留；运行且全部通关才不给', () {
      final main = dungeonItemOf('dungeon_main')!;
      final done = ctx(passed: const <int, int>{1: 1});
      final doneRows = dungeonItemLevels(done, main);
      expect(
        dungeonItemModesFor(done, main, levels: doneRows, forRun: true),
        isNot(contains(DungeonItemMode.clearAll)),
        reason: '运行 + 全部通关 → 不给一键通关',
      );
      expect(
        dungeonItemModesFor(done, main, levels: doneRows),
        contains(DungeonItemMode.clearAll),
        reason: '加入方案 / 编辑步骤 → 照常显示',
      );

      final notDone = ctx();
      final rows = dungeonItemLevels(notDone, main);
      expect(
        dungeonItemModesFor(notDone, main, levels: rows, forRun: true),
        contains(DungeonItemMode.clearAll),
        reason: '还有没通关的关 → 运行时也保留',
      );
    });
  });

  // ---------------------------------------------------------------
  // 天树王「支线任务」（用户 2026-11-10）：三关对应三条 label==1 的支线，
  // status 2 / 3 都算完成；全完成后刷 700301。
  // ---------------------------------------------------------------
  group('天树王支线任务', () {
    Object? Function(String) treeTables() => (name) => switch (name) {
      'Dungeon' => <String, Object?>{
        '700101': <String, Object?>{
          'id': 700101,
          'name': '天树王·青鸾',
          'difficult': 3,
          'isShowList': 0,
          'dailyCountMax': 2,
          'needLevel': 1,
        },
        '700201': <String, Object?>{
          'id': 700201,
          'name': '天树王·金曜孔雀王',
          'difficult': 3,
          'isShowList': 0,
          'dailyCountMax': 2,
          'needLevel': 1,
        },
        '700301': <String, Object?>{
          'id': 700301,
          'name': '天树王·金翅大鹏雕',
          'difficult': 3,
          'isShowList': 0,
          'dailyCountMax': 2,
          'needLevel': 1,
        },
      },
      'DungeonHelper' => <String, Object?>{
        for (final id in const <int>[700101, 700201, 700301])
          '$id': <String, Object?>{
            'id': id,
            'type': 4,
            'shareDailyDungeonId': '700101;700201;700301',
          },
      },
      'TaskType' => <String, Object?>{
        '1307': <String, Object?>{
          'id': 1307,
          'label': 1,
          'name': '驱逐青鸾',
          'dungeonId': 700101,
          'targetNum': 5,
        },
        '1309': <String, Object?>{
          'id': 1309,
          'label': 1,
          'name': '驱逐金曜孔雀王',
          'dungeonId': 700201,
          'targetNum': 5,
        },
        '1314': <String, Object?>{
          'id': 1314,
          'label': 1,
          'name': '驱逐金翅大鹏雕',
          'dungeonId': 700301,
          'targetNum': 5,
        },
        // label 0 是主线，不许混进支线候选。
        '1200': <String, Object?>{
          'id': 1200,
          'label': 0,
          'name': '主线任务',
          'dungeonId': 700101,
        },
      },
      'DungeonRoute' => <String, Object?>{'levels': <String, Object?>{}},
      _ => null,
    };

    final item = dungeonItemOf('dungeon_tree_king')!;
    const cfg = DungeonItemCfg(mode: DungeonItemMode.branchQuest);

    DailyContext treeCtx(Map<int, dynamic> questMap) =>
        ctx(tablesOf: treeTables(), questMap: questMap);

    test('模式只给天树王：custom + branchQuest，摘要写「支线任务」', () {
      expect(item.modes, <DungeonItemMode>[
        DungeonItemMode.custom,
        DungeonItemMode.branchQuest,
      ]);
      expect(dungeonItemModeLabel(DungeonItemMode.branchQuest), '支线任务');
      expect(dungeonItemSummary(item, cfg.toParams()), '支线任务');
      expect(
        dungeonItemOf('dungeon_main')!.modes,
        isNot(contains(DungeonItemMode.branchQuest)),
      );
    });

    test('按关卡升序选第一条没完成的支线，次数 = 整组剩余（最多 2）', () {
      final plan = dungeonItemTargets(
        treeCtx(<int, dynamic>{
          1307: <String, Object?>{'status': 1},
          1309: <String, Object?>{'status': 1},
        }),
        item,
        cfg,
        forRun: true,
      );
      expect(plan.targets.single.mid, 700101);
      expect(plan.targets.single.times, 2);
    });

    test('status 2（可领）视为完成 → 跳到下一条支线', () {
      final plan = dungeonItemTargets(
        treeCtx(<int, dynamic>{
          1307: <String, Object?>{'status': 2},
          1309: <String, Object?>{'status': 1},
        }),
        item,
        cfg,
        forRun: true,
      );
      expect(plan.targets.single.mid, 700201);
    });

    test('三条都 status >= 2 → 刷 700301 金翅大鹏雕', () {
      final plan = dungeonItemTargets(
        treeCtx(<int, dynamic>{
          1307: <String, Object?>{'status': 2},
          1309: <String, Object?>{'status': 3},
          1314: <String, Object?>{'status': 2},
        }),
        item,
        cfg,
        forRun: true,
      );
      expect(plan.targets.single.mid, 700301);
      expect(plan.targets.single.times, 2);
    });

    test('配置 / 加入方案不按门槛拦；真跑这一关进不去才说原因', () {
      Object? Function(String) locked() => (name) =>
          name == 'Dungeon'
              ? <String, Object?>{
                  ...(treeTables()('Dungeon')! as Map<String, Object?>),
                  '700101': <String, Object?>{
                    'id': 700101,
                    'name': '天树王·青鸾',
                    'difficult': 3,
                    'isShowList': 0,
                    'dailyCountMax': 2,
                    'needLevel': 999,
                  },
                }
              : treeTables()(name);
      final c = ctx(
        tablesOf: locked(),
        questMap: <int, dynamic>{
          1307: <String, Object?>{'status': 1},
        },
      );
      final dry = dungeonItemTargets(c, item, cfg, forRun: false);
      expect(dry.targets.single.mid, 700101, reason: '配方案时要能选进去');

      final real = dungeonItemTargets(c, item, cfg, forRun: true);
      expect(real.isEmpty, isTrue);
      expect(real.note, contains('未解锁'));
    });

    test('下一条支线进不去 → 回落到本次已跑通的关，不剩次数', () {
      Object? Function(String) nextLocked() => (name) =>
          name == 'Dungeon'
              ? <String, Object?>{
                  ...(treeTables()('Dungeon')! as Map<String, Object?>),
                  '700201': <String, Object?>{
                    'id': 700201,
                    'name': '天树王·金曜孔雀王',
                    'difficult': 3,
                    'isShowList': 0,
                    'dailyCountMax': 2,
                    'needLevel': 999,
                  },
                }
              : treeTables()(name);
      final c = ctx(
        tablesOf: nextLocked(),
        questMap: <int, dynamic>{
          1307: <String, Object?>{'status': 2},
          1309: <String, Object?>{'status': 1},
        },
      );
      final pick = branchQuestPick(
        c,
        item,
        forRun: true,
        remain: 2,
        clearedThisRun: const <int>{700101},
        ranThisRun: const <int>{700101},
      );
      expect(pick.mid, 700101, reason: '下一条支线门槛没过，回落已跑通的青鸾');
      expect(pick.times, 2);
    });

    test('没有可回落的关 → 仍如实报未解锁（不硬凑）', () {
      Object? Function(String) nextLocked() => (name) =>
          name == 'Dungeon'
              ? <String, Object?>{
                  ...(treeTables()('Dungeon')! as Map<String, Object?>),
                  '700201': <String, Object?>{
                    'id': 700201,
                    'name': '天树王·金曜孔雀王',
                    'difficult': 3,
                    'isShowList': 0,
                    'dailyCountMax': 2,
                    'needLevel': 999,
                  },
                }
              : treeTables()(name);
      final c = ctx(
        tablesOf: nextLocked(),
        questMap: <int, dynamic>{
          1307: <String, Object?>{'status': 2},
          1309: <String, Object?>{'status': 1},
        },
      );
      final pick = branchQuestPick(c, item, forRun: true, remain: 2);
      expect(pick.isEmpty, isTrue);
      expect(pick.note, contains('未解锁'));
    });
  });

  // ---------------------------------------------------------------
  // 改名（用户 2026-11-10）：只改用户可见显示名。
  // ---------------------------------------------------------------
  group('刷图项显示名', () {
    test('十殿 → 十殿阎罗；九宫塔 → 九宫玄塔（type 不变）', () {
      expect(dungeonItemOf('dungeon_ten_yama')!.title, '十殿阎罗');
      expect(dungeonItemOf('dungeon_nine_tower')!.title, '九宫玄塔');
      expect(dungeonItemOf('dungeon_nine_tower')!.type, 'dungeon_nine_tower');
      expect(
        dungeonItemOf('dungeon_nine_tower')!.helperTypes,
        <int>[1, 8, 13, 21],
      );
    });
  });
}

class _Namer implements StageNamer {
  @override
  String? nameOf(int stage) => '$stage阶';
}

/// 只实现 [SlotInfoRef] 需要的那一个 getter（其余桩不需要）。
class _FakeSlot implements SlotInfoRef {
  const _FakeSlot();
  @override
  int get roleLevel => 30;
}

class _NoCatalog implements FunctionOpenCatalogBase {
  const _NoCatalog();
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}
