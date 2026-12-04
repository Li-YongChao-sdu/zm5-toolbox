import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/core/logger.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/domain/dungeon_bag.dart' show BagCells;
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/tasks/activity_boss.dart';
import 'package:zm5/tasks/dungeon_run_params.dart';
import 'package:zm5/tasks/dungeon_run_plan.dart';
import 'package:zm5/tasks/service/executability_engine.dart';
import 'package:zm5/tasks/service/rules/boss.dart';
import 'package:zm5/tasks/task.dart';

/// 活动 boss（挑战魔龙 / GM切磋 / 快速养成·挑战）的纯逻辑 + 执行。
///
/// 假配置取自**真服 `DungeonHelper.json` 的形状**（`shareDailyDungeonId` =
/// `"普通mid;噩梦mid"`），`Dungeon.powerMin2` 也照真实值给（噩梦 = 750000/517000、
/// 普通 = 哨兵 268435455）。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Object? Function(String) tables() => (t) => switch (t) {
        'DungeonHelper' => <String, Object?>{
            '500107': <String, Object?>{
              'id': 500107, 'type': 7, 'shareDailyDungeonId': '500107;500108',
            },
            '500114': <String, Object?>{
              'id': 500114, 'type': 14, 'shareDailyDungeonId': '500114;500115',
            },
            '500137': <String, Object?>{
              'id': 500137, 'type': 26, 'shareDailyDungeonId': '500137;500138',
            },
            // 挑战刑天 = type 10（`XingTian.getRemain() = getDungeonHelperNumRemain(10)`）
            '500105': <String, Object?>{
              'id': 500105, 'type': 10, 'shareDailyDungeonId': '500105;500111',
            },
            // 挑战牛魔 = type 9（`BullKing.getRemain() = getDungeonHelperNumRemain(9)`）
            '500104': <String, Object?>{
              'id': 500104, 'type': 9, 'shareDailyDungeonId': '500104;500110',
            },
            // 挑战GM = type 12（`FunctionOpen.fightGm`，Activity 行 dungeonId 一致）
            '500112': <String, Object?>{
              'id': 500112, 'type': 12, 'shareDailyDungeonId': '500112;500113',
            },
            '30010': <String, Object?>{'id': 30010, 'type': 6},
          },
        'Dungeon' => <String, Object?>{
            '500107': <String, Object?>{
              'id': 500107, 'name': '魔龙（普通）', 'difficult': 3,
              'closeType': 3, 'dailyCountMax': 2, 'powerMin2': 268435455,
              // 真服：活动 boss 普通关属性固定 → 没有道具栏（回元露不可用）。
              'fixedAttribute': 1,
              // 真服：魔龙**普通关禁法宝**、噩梦关不锁（`closeMagicWeapon` 0/1）。
              'closeMagicWeapon': 1,
            },
            '500108': <String, Object?>{
              'id': 500108, 'name': '魔龙（噩梦）', 'difficult': 3,
              'closeType': 3, 'dailyCountMax': 2, 'powerMin2': 750000,
              'fixedAttribute': 0,
              'closeMagicWeapon': 0,
            },
            '500114': <String, Object?>{
              'id': 500114, 'name': '邪·悟空（普通）', 'difficult': 3,
              'closeType': 3, 'dailyCountMax': 1, 'powerMin2': 268435455,
              'closeMagicWeapon': 1,
            },
            '500115': <String, Object?>{
              'id': 500115, 'name': '邪·悟空（噩梦）', 'difficult': 3,
              'closeType': 3, 'dailyCountMax': 1, 'powerMin2': 750000,
              'closeMagicWeapon': 1,
            },
            '500137': <String, Object?>{
              'id': 500137, 'name': '邪·瑶瑶（普通）', 'difficult': 3,
              'closeType': 3, 'dailyCountMax': 1, 'powerMin2': 268435455,
              'closeMagicWeapon': 1,
            },
            '500138': <String, Object?>{
              'id': 500138, 'name': '邪·瑶瑶（噩梦）', 'difficult': 3,
              'closeType': 3, 'dailyCountMax': 1, 'powerMin2': 750000,
              'closeMagicWeapon': 1,
            },
            // 刑天两关：真服 `powerMin2` 都是哨兵（不要求战力）；
            // 普通关属性固定（`fixedAttribute=1`）、噩梦关不锁；**两关都禁法宝**。
            '500105': <String, Object?>{
              'id': 500105, 'name': '刑天（锁属性）', 'difficult': 3,
              'closeType': 3, 'dailyCountMax': 2, 'powerMin2': 268435455,
              'fixedAttribute': 1,
              'closeMagicWeapon': 1,
            },
            '500111': <String, Object?>{
              'id': 500111, 'name': '刑天（无锁属性）', 'difficult': 3,
              'closeType': 3, 'dailyCountMax': 2, 'powerMin2': 268435455,
              'fixedAttribute': 0,
              'closeMagicWeapon': 1,
            },
            // 牛魔两关：与刑天同口径（真服 `powerMin2` 哨兵、两关都禁法宝）。
            '500104': <String, Object?>{
              'id': 500104, 'name': '牛魔王（普通）', 'difficult': 3,
              'closeType': 3, 'dailyCountMax': 2, 'powerMin2': 268435455,
              'fixedAttribute': 1,
              'closeMagicWeapon': 1,
            },
            '500110': <String, Object?>{
              'id': 500110, 'name': '牛魔王（噩梦）', 'difficult': 3,
              'closeType': 3, 'dailyCountMax': 2, 'powerMin2': 268435455,
              'fixedAttribute': 0,
              'closeMagicWeapon': 1,
            },
            // 挑战GM 两关（真服 2026-10-19 配置）：每日 3 次；普通关不卡战力、禁法宝；
            // 噩梦关本地战力门槛 517000、可用法宝。
            '500112': <String, Object?>{
              'id': 500112, 'name': '挑战GM（普通）', 'difficult': 3,
              'closeType': 3, 'dailyCountMax': 3, 'powerMin2': 268435455,
              'closeMagicWeapon': 1,
            },
            '500113': <String, Object?>{
              'id': 500113, 'name': '挑战GM（噩梦）', 'difficult': 3,
              'closeType': 3, 'dailyCountMax': 3, 'powerMin2': 517000,
              'closeMagicWeapon': 0,
            },
          },
        // 活动 boss 关**不在**流程表里 → 单关进本即结算。
        'DungeonRoute' => <String, Object?>{'levels': <String, Object?>{}},
        'DungeonGrade' => <String, Object?>{},
        'SpeedDevelop' => <String, Object?>{
            '1': <String, Object?>{'develop_frame': 1, 'dungeonHelperType': '14;26'},
          },
        'VIP' => <String, Object?>{
            '0': <String, Object?>{'resurrectionNum': 2},
          },
        _ => null,
      };

  DailyContext ctx({
    int power = 0,
    Map<int, int>? daily,
    Map<String, Object?> stepParams = const <String, Object?>{},
    Object? Function(String)? overrideTables,
    String? Function(String)? itemName,
    int? Function(String)? bagCount,
    Map<String, dynamic> everyDay = const <String, dynamic>{},
    DateTime? now,
    Map<int, int>? passedLevels,
    Map<int, dynamic>? questMap,
    Set<int> freeExhausted = const <int>{},
  }) =>
      DailyContext(
        slot: SlotInfo(index: 0, roleLevel: 100),
        serverTime: now ?? DateTime(2026, 10, 18),
        catalog: FunctionOpenCatalog(),
        questMap: questMap ?? const {},
        passedLevels: passedLevels ?? const {},
        dungeonDaily: daily,
        freeExhaustedMids: freeExhausted,
        monthCardData: null,
        liveness: 0,
        power: power,
        tables: overrideTables ?? tables(),
        itemName: itemName,
        bagCount: bagCount,
        everyDay: everyDay,
        stepParams: stepParams,
      );

  DailyTaskInfo infoOf(String type) {
    final TaskInfo info = switch (type) {
      'gm_spar' => const ActivityBossTask(
          type: 'gm_spar', title: 'GM切磋', helperType: 20,
          functionOpenName: 'fightGm2').info,
      'challenge_xing_tian' => const ActivityBossTask(
          type: 'challenge_xing_tian', title: '挑战刑天', helperType: 10,
          functionOpenName: 'xingTian').info,
      'challenge_bull_king' => const ActivityBossTask(
          type: 'challenge_bull_king', title: '挑战牛魔', helperType: 9,
          functionOpenName: 'bullKing').info,
      'challenge_gm' => const ActivityBossTask(
          type: 'challenge_gm', title: '挑战GM', helperType: 12,
          functionOpenName: 'fightGm').info,
      'speed_grow_boss' => const SpeedGrowBossTask().info,
      _ => const ActivityBossTask(
          type: 'challenge_mo_long', title: '挑战魔龙', helperType: 7,
          functionOpenName: 'moLong').info,
    };
    return DailyTaskInfo.fromTaskInfo(info, rules: const <String>['activityBoss']);
  }

  /// 活动窗（真实配置）：`FunctionOpen.moLong/fightGm2/speedDevelop` → `Activity`
  /// 的 `activityId` 分支。`ActivityBossRule` 本身**不判活动窗**（它只判次数/战力），
  /// 所以这组只挂 `functionUnlock` + `activityBoss`，验证官方 `isOpenByVo` 的结果。
  group('活动门控（真实 Activity 表）', () {
    setUpAll(() async {
      await FunctionOpenCatalog().load();
    });

    final engine = ExecutabilityEngine(FunctionOpenCatalog());

    DailyTaskInfo gated(String type) => DailyTaskInfo.fromTaskInfo(
          infoOf(type).toTaskInfo(),
          rules: const <String>['functionUnlock', 'activityBoss'],
        );

    // 先过掉 FunctionOpen 的等级 / 副本 / 任务门槛，才能验证到活动窗那一段。
    DailyContext gatedCtx(DateTime now) => ctx(
          now: now,
          power: 1,
          passedLevels: const <int, int>{1: 1, 2: 1, 3: 1, 30030: 1},
          questMap: const <int, dynamic>{
            1: {'status': 3},
          },
        );

    test('挑战魔龙 2026-10-19 → 不可执行 ·「活动已结束」（2043 到 10/18）', () {
      final r = engine.evaluate(
        gated('challenge_mo_long'),
        gatedCtx(DateTime(2026, 10, 19, 12)),
      );
      expect(r.executable, isFalse);
      expect(r.stateWord, '不可执行');
      expect(r.suffix, '活动已结束');
    });

    test('GM切磋 2026-10-19 → 可执行（2054 到 11/1，全天开放）', () {
      final r = engine.evaluate(
        gated('gm_spar'),
        gatedCtx(DateTime(2026, 10, 19, 12)),
      );
      expect(r.executable, isTrue, reason: r.reasons.join('；'));
      expect(r.stateWord, '可执行');
    });

    test('挑战刑天 2026-10-19 → 可执行（2068 到 11/8，全天开放）', () {
      final r = engine.evaluate(
        gated('challenge_xing_tian'),
        gatedCtx(DateTime(2026, 10, 19, 12)),
      );
      expect(r.executable, isTrue, reason: r.reasons.join('；'));
      expect(r.stateWord, '可执行');
    });

    test('挑战牛魔 2026-09-20 → 可执行（2035 到 10/4，全天开放）', () {
      final r = engine.evaluate(
        gated('challenge_bull_king'),
        gatedCtx(DateTime(2026, 9, 20, 12)),
      );
      expect(r.executable, isTrue, reason: r.reasons.join('；'));
      expect(r.stateWord, '可执行');
    });

    test('快速养成·挑战 2026-11-30 → 不可执行 ·「活动已结束」（1950 到 10/26 23:59）', () {
      final r = engine.evaluate(
        gated('speed_grow_boss'),
        gatedCtx(DateTime(2026, 11, 30, 12)),
      );
      expect(r.executable, isFalse);
      expect(r.stateWord, '不可执行');
      expect(r.suffix, '活动已结束');
    });

    test('快速养成·挑战 2026-10-19（当天仍在窗口内）→ 不是活动已结束', () {
      final r = engine.evaluate(
        gated('speed_grow_boss'),
        gatedCtx(DateTime(2026, 10, 19, 23, 0)),
      );
      expect(r.suffix, isNot(contains('活动已结束')), reason: r.reasons.join('；'));
    });
  });

  group('配置读取：分组两关 / 选关 / 剩余次数 / 战力', () {
    test('分组两关 = shareDailyDungeonId 的 [普通, 噩梦]', () {
      expect(activityBossPairMids(tables(), 7), <int>[500107, 500108]);
      expect(activityBossPairMids(tables(), 14), <int>[500114, 500115]);
      // 挑战刑天 = DungeonHelper type 10 组 [普通;噩梦]
      expect(activityBossPairMids(tables(), 10), <int>[500105, 500111]);
      // 挑战牛魔 = DungeonHelper type 9 组 [普通;噩梦]
      expect(activityBossPairMids(tables(), 9), <int>[500104, 500110]);
      // 挑战GM = DungeonHelper type 12 组 [500112;500113]
      expect(activityBossPairMids(tables(), 12), <int>[500112, 500113]);
      // 没有这个 type / 表拿不到 → 空（不猜）
      expect(activityBossPairMids(tables(), 999), isEmpty);
      expect(activityBossPairMids(null, 7), isEmpty);
    });

    test('选关：挑战噩梦开 → 第二关，关 → 第一关', () {
      final pair = activityBossPairMids(tables(), 7);
      expect(activityBossPickMid(pair, false), 500107);
      expect(activityBossPickMid(pair, true), 500108);
      // 组里只有一关时退回第一关（不崩）
      expect(activityBossPickMid(<int>[7], true), 7);
      expect(activityBossPickMid(const <int>[], true), 0);
    });

    test('剩余次数 = 上限 − 组内两关已刷之和', () {
      expect(activityBossRemain(tables(), null, 7), 2);
      expect(activityBossRemain(tables(), <int, int>{500107: 1}, 7), 1);
      // 刷的是**噩梦**那一关也要算进来（同一组共享）
      expect(activityBossRemain(tables(), <int, int>{500108: 2}, 7), 0);
      // 快速养成的组上限是 1
      expect(activityBossRemain(tables(), null, 14), 1);
      // 挑战GM 的组上限是 3
      expect(activityBossRemain(tables(), null, 12), 3);
      // 挑战牛魔 = type 9，每日 2 次、两关共享
      expect(activityBossRemain(tables(), null, 9), 2);
      expect(activityBossRemain(tables(), <int, int>{500110: 1}, 9), 1);
      // 没有这个分组 → null（判不了，不表态）
      expect(activityBossRemain(tables(), null, 999), isNull);
    });

    test('战力门槛：哨兵/读不到 = 不要求；不足给一句人话', () {
      expect(activityBossPowerReason(tables(), 1, 500107), '');
      expect(activityBossPowerReason(tables(), 1, 500108), '战力不足（需 75w）');
      expect(activityBossPowerReason(tables(), 750000, 500108), '');
      expect(activityBossPowerReason(tables(), 999999, 500108), '');
      // 挑战GM：普通关不要求；噩梦关 51.7w
      expect(activityBossPowerReason(tables(), 1, 500112), '');
      expect(activityBossPowerReason(tables(), 1, 500113), '战力不足（需 51.7w）');
      expect(activityBossPowerReason(tables(), 517000, 500113), '');
      // 挑战牛魔：两关都是哨兵 → 不要求战力
      expect(activityBossPowerReason(tables(), 1, 500104), '');
      expect(activityBossPowerReason(tables(), 1, 500110), '');
    });

    test('快速养成当周两组 = SpeedDevelop.dungeonHelperType', () {
      expect(speedGrowBossTypes(tables()), <int>[14, 26]);
      expect(speedGrowBossTypes(null), isEmpty);
    });
  });

  group('六面（ActivityBossRule）', () {
    test('次数还有 + 普通关不卡战力 → 可执行 ·「剩余 2 次」', () {
      final rule = ActivityBossRule();
      final r = ctx(power: 1);
      expect(rule.check(r, infoOf('challenge_mo_long')), isNull);
      expect(rule.isCompleted(r, infoOf('challenge_mo_long')), isFalse);
      expect(rule.inlineDetail(r, infoOf('challenge_mo_long')), '剩余 2 次');
    });

    test('打满 → 已完成（后缀「剩余 0 次」）', () {
      final rule = ActivityBossRule();
      final r = ctx(daily: <int, int>{500107: 1, 500108: 1});
      expect(rule.isCompleted(r, infoOf('challenge_mo_long')), isTrue);
      expect(rule.inlineDetail(r, infoOf('challenge_mo_long')), '剩余 0 次');
    });

    test('服务端确认免费次数用完 → 不可执行（即使本地 dailyCount 还是旧值）', () {
      final rule = ActivityBossRule();
      final r = ctx(freeExhausted: const <int>{500107});
      expect(rule.isCompleted(r, infoOf('challenge_mo_long')), isTrue);
      expect(
        rule.check(r, infoOf('challenge_mo_long')),
        '今日免费次数已用完',
      );
      expect(
        rule.inlineDetail(r, infoOf('challenge_mo_long')),
        '剩余 0 次',
      );
    });

    test('选噩梦但战力不足 → 自动改打普通，不拦、后缀提示', () {
      final rule = ActivityBossRule();
      final r = ctx(
        power: 41525,
        stepParams: const <String, Object?>{'nightmare': true},
      );
      expect(rule.check(r, infoOf('challenge_mo_long')), isNull);
      expect(
        rule.inlineDetail(r, infoOf('challenge_mo_long')),
        '剩余 2 次 · 噩梦战力不足，改打普通',
      );
      // 战力够 → 仍打噩梦，不带降级提示
      final strong = ctx(
        power: 999999,
        stepParams: const <String, Object?>{'nightmare': true},
      );
      expect(rule.check(strong, infoOf('challenge_mo_long')), isNull);
      expect(
        rule.inlineDetail(strong, infoOf('challenge_mo_long')),
        '剩余 2 次',
      );
    });

    test('普通关也战力不足 → 仍拦「战力不足（需 75w）」', () {
      Object? Function(String) hardTables() => (t) {
            if (t != 'Dungeon') return tables()(t);
            final base = Map<Object?, Object?>.from(
                tables()('Dungeon')! as Map<Object?, Object?>);
            final normal =
                Map<Object?, Object?>.from(base['500107']! as Map<Object?, Object?>);
            normal['powerMin2'] = 750000;
            return <Object?, Object?>{...base, '500107': normal};
          };
      final rule = ActivityBossRule();
      final r = ctx(
        power: 41525,
        overrideTables: hardTables(),
        stepParams: const <String, Object?>{'nightmare': true},
      );
      expect(rule.check(r, infoOf('challenge_mo_long')), '战力不足（需 75w）');
    });

    test('配置读不到 → 不表态（不拦、不报数字）', () {
      final rule = ActivityBossRule();
      final r = ctx(overrideTables: (t) => null);
      expect(rule.check(r, infoOf('challenge_mo_long')), isNull);
      expect(rule.isCompleted(r, infoOf('challenge_mo_long')), isFalse);
      expect(rule.inlineDetail(r, infoOf('challenge_mo_long')), isNull);
    });
  });

  group('详情（按任务区分：魔龙/GM切磋不给；快速养成只给 boss 名 + 次数）', () {
    Object? Function(String) detailTables() => (t) => switch (t) {
          'DungeonHelper' => <String, Object?>{
              '500114': <String, Object?>{
                'id': 500114, 'type': 14, 'shareDailyDungeonId': '500114;500115',
              },
              '500137': <String, Object?>{
                'id': 500137, 'type': 26, 'shareDailyDungeonId': '500137;500138',
              },
            },
          'Dungeon' => <String, Object?>{
              '500114': <String, Object?>{
                'id': 500114, 'name': '邪·悟空（普通）', 'dailyCountMax': 1,
              },
              '500115': <String, Object?>{
                'id': 500115, 'name': '邪·悟空（噩梦）', 'dailyCountMax': 1,
              },
              '500137': <String, Object?>{
                'id': 500137, 'name': '邪·瑶瑶（普通）', 'dailyCountMax': 1,
              },
              '500138': <String, Object?>{
                'id': 500138, 'name': '邪·瑶瑶（噩梦）', 'dailyCountMax': 1,
              },
            },
          'SpeedDevelop' => <String, Object?>{
              '1': <String, Object?>{'develop_frame': 1, 'dungeonHelperType': '14;26'},
            },
          _ => null,
        };

    test('魔龙 / GM切磋 / 挑战GM / 挑战刑天 / 挑战牛魔 → 不做详情（UI 不显示 ⓘ）', () {
      final rule = ActivityBossRule();
      final c = ctx();
      for (final type in const <String>[
        'challenge_mo_long',
        'gm_spar',
        'challenge_gm',
        'challenge_xing_tian',
        'challenge_bull_king',
      ]) {
        final t = infoOf(type);
        expect(rule.fullDetail(c, t), isNull);
        expect(rule.hasDetail(c, t), rule.fullDetail(c, t) != null,
            reason: '$type：hasDetail 必须与 fullDetail 等价');
      }
    });

    test('快速养成·挑战 → 只有「当前 boss」组：boss 名 + 剩余次数，不给摘要', () {
      final rule = ActivityBossRule();
      final c = ctx(overrideTables: detailTables(), daily: const <int, int>{500114: 1});
      final t = infoOf('speed_grow_boss');
      final built = rule.fullDetail(c, t);
      expect(rule.hasDetail(c, t), built != null, reason: '有 boss 组 → 声明详情');
      final d = built!;
      expect(d.groups.length, 1, reason: '本轮时间 / 难度 / 掉落都不要');
      expect(d.groups.single.title, '当前 boss');
      expect(d.summary, isNull);
      final rows = d.groups.single.rows;
      expect(rows.length, 2);
      expect(rows[0].label, '邪·悟空（普通）');
      expect(rows[0].value, '剩余 0 次');
      expect(rows[1].label, '邪·瑶瑶（普通）');
      expect(rows[1].value, '剩余 1 次');
    });

    test('快速养成·挑战 挑战噩梦 → 取该组第二关（噩梦）', () {
      final rule = ActivityBossRule();
      final c = ctx(
        overrideTables: detailTables(),
        stepParams: const <String, Object?>{'nightmare': true},
      );
      final t = infoOf('speed_grow_boss');
      final built = rule.fullDetail(c, t);
      expect(rule.hasDetail(c, t), built != null, reason: '有 boss 组 → 声明详情');
      final d = built!;
      expect(d.groups.single.rows.first.label, '邪·悟空（噩梦）');
    });

    test('配置读不到（SpeedDevelop 空）→ 不给详情；认不出关卡名 → null', () {
      final rule = ActivityBossRule();
      final c = ctx(overrideTables: (t) => null);
      final t = infoOf('speed_grow_boss');
      expect(rule.fullDetail(c, t), isNull);
      expect(rule.hasDetail(c, t), rule.fullDetail(c, t) != null,
          reason: '配置缺 → 两边都判「没有详情」');
      expect(activityBossLevelName(tables(), 999), isNull, reason: '认不出关卡名 → null');
    });
  });

  group('刷图次数默认 = min(免费次数上限, 剩余次数)', () {
    test('timesParamDefault：默认打满剩余，剩余判不了 → 1', () {
      expect(timesParamDefault(2, 2), 2);
      expect(timesParamDefault(2, 5), 2, reason: '剩余 > 上限 → 取上限');
      expect(timesParamDefault(5, 2), 2, reason: '剩余 < 上限 → 取剩余');
      expect(timesParamDefault(0, 3), 3);
      expect(timesParamDefault(5, null), 1);
      expect(timesParamDefault(5, 0), 1);
    });

    test('活动 boss：魔龙默认 = 该组今日剩余；快速养成 = 两组之和', () {
      final def2 = activityBossParams(ctx(), types: const <int>[7], withTimes: true);
      expect(def2.firstWhere((p) => p.key == 'times').def, 2);

      final def1 = activityBossParams(
          ctx(daily: const <int, int>{500107: 1}), types: const <int>[7], withTimes: true);
      expect(def1.firstWhere((p) => p.key == 'times').def, 1);

      final both = activityBossParams(ctx(), types: const <int>[14, 26], withTimes: true);
      expect(both.firstWhere((p) => p.key == 'times').def, 2);

      // 挑战GM：每日 3 次 → 默认打满 3
      final gm3 = activityBossParams(ctx(), types: const <int>[12], withTimes: true);
      expect(gm3.firstWhere((p) => p.key == 'times').def, 3);

      // 挑战牛魔：每日 2 次 → 默认打满 2
      final bull = activityBossParams(ctx(), types: const <int>[9], withTimes: true);
      expect(bull.firstWhere((p) => p.key == 'times').def, 2);
    });

    test('withTimes=false 不给「刷图次数」参数', () {
      final ps = activityBossParams(ctx(), types: const <int>[7], withTimes: false);
      expect(ps.map((p) => p.key), isNot(contains('times')));
    });

    test('参数含「刷图间隔」（intervalSec / 刷图间隔 / 默认 1）', () {
      final ps = activityBossParams(ctx(), types: const <int>[7], withTimes: true);
      final iv = ps.firstWhere((p) => p.key == 'intervalSec');
      expect(iv.label, '刷图间隔');
      expect(iv.def, 1);
      expect(iv.min, 0);
      expect(iv.max, 3600);
    });

    test('「挑战噩梦」排在普通区最后（刷图间隔之后，高级区之前）', () {
      final ps = activityBossParams(ctx(), types: const <int>[7], withTimes: true);
      final iv = ps.indexWhere((p) => p.key == 'intervalSec');
      final nm = ps.indexWhere((p) => p.key == 'nightmare');
      expect(nm, iv + 1);
      expect(ps[nm].advanced, isFalse);
      expect(ps[nm + 1].advanced, isTrue,
          reason: '它后面应直接进入高级区');
    });

    test('「挑战噩梦」默认**开**（用户 2026-10-30：活动 boss 默认打噩梦）', () {
      final ps = activityBossParams(ctx(), types: const <int>[7], withTimes: true);
      final nm = ps.firstWhere((p) => p.key == 'nightmare');
      expect(nm.def, isTrue, reason: '配置界面的噩梦开关默认打开');
      // 时长默认走**噩梦关**的「按这一关算」口径（开关是开、时长也得是那一档）。
      final nmMid = activityBossPickMid(activityBossPairMids(ctx().tables, 7), true);
      final normalMid =
          activityBossPickMid(activityBossPairMids(ctx().tables, 7), false);
      expect(nmMid, isNot(normalMid), reason: '两组关确实是不同 mid');
      expect(ps.firstWhere((p) => p.key == 'clearSec').def,
          dungeonFightDefaults(ctx().tables, nmMid).clearSec);
    });

    test('法宝项：两档关都禁用法宝的玩法整项不出现（用户 2026-10-20）', () {
      // 挑战魔龙：噩梦关 `closeMagicWeapon=0` 允许法宝 → 保留该项（普通关里置灰）。
      final mo = activityBossParams(ctx(), types: const <int>[7], withTimes: true);
      expect(mo.map((p) => p.key), contains('useMagicWeaponCnt'));

      // 挑战刑天：普通 500105 / 噩梦 500111 都 `closeMagicWeapon=1` → 整项不出现。
      final xt = activityBossParams(ctx(), types: const <int>[10], withTimes: true);
      expect(xt.map((p) => p.key), isNot(contains('useMagicWeaponCnt')));
      expect(xt.map((p) => p.key), isNot(contains('useMagicWeaponCntJitter')));

      // 挑战牛魔：两关同样都禁法宝 → 整项不出现。
      final nm = activityBossParams(ctx(), types: const <int>[9], withTimes: true);
      expect(nm.map((p) => p.key), isNot(contains('useMagicWeaponCnt')));
      expect(nm.map((p) => p.key), isNot(contains('useMagicWeaponCntJitter')));

      // 快速养成当周两组（14 / 26）：两关都禁 → 同样不出现。
      final sg =
          activityBossParams(ctx(), types: const <int>[14, 26], withTimes: true);
      expect(sg.map((p) => p.key), isNot(contains('useMagicWeaponCnt')));

      // 挑战GM：噩梦关 `closeMagicWeapon=0` 允许法宝 → 保留该项（普通关里置灰）。
      final gm = activityBossParams(ctx(), types: const <int>[12], withTimes: true);
      expect(gm.map((p) => p.key), contains('useMagicWeaponCnt'));
    });

    test('法宝默认值 = 文档默认档（活动 boss 兜底 60 秒 → 1±1）；妖王卡沿用旧档 1±1',
        () {
      final ps = activityBossParams(ctx(), types: const <int>[7], withTimes: true);
      // 60 秒落在文档「≥60 秒」档 → 1±1。
      expect(ps.firstWhere((p) => p.key == 'useMagicWeaponCnt').def, 1);
      expect(ps.firstWhere((p) => p.key == 'useMagicWeaponCntJitter').def, 1);
      expect(ps.firstWhere((p) => p.key == 'useBossCardCnt').def, 1);
      expect(ps.firstWhere((p) => p.key == 'useBossCardCntJitter').def, 1);
    });
  });

  group('道具候选（免费复活 + 还魂丹 + 道具栏）', () {
    test('普通关（没有道具栏）+ 背包未知 → 只给还魂丹', () {
      final caps = activityBossCapabilities(
        ctx(bagCount: (_) => null),
        const <int>[7],
        const <String, Object?>{'nightmare': false},
      );
      expect(caps.itemBar, isFalse);
      expect(caps.consumables, <String>[kReviveItemId]);
    });

    test('免费复活还有次数、背包 0 个还魂丹 → 候选仍含还魂丹', () {
      final caps = activityBossCapabilities(
        ctx(
          bagCount: (_) => 0,
          everyDay: const <String, dynamic>{'freeResurrectCnt': 0},
        ),
        const <int>[7],
        const <String, Object?>{'nightmare': false},
      );
      expect(caps.consumables, contains(kReviveItemId));
    });

    test('噩梦关（有道具栏）+ 背包有回元露/还魂丹 → 两个都给', () {
      final caps = activityBossCapabilities(
        ctx(bagCount: (id) => switch (id) {
          '101009001' => 3,
          '101001001' => 1,
          _ => 0,
        }),
        const <int>[7],
        const <String, Object?>{'nightmare': true},
      );
      expect(caps.itemBar, isTrue);
      expect(caps.consumables, <String>['101009001', kReviveItemId]);
    });
  });

  group('执行（run）', () {
    test('普通关：canEnterCopy → create → 领掉落 → finish；次数受剩余限制', () async {
      final calls = <String>[];
      const task = ActivityBossTask(
          type: 'challenge_mo_long', title: '挑战魔龙', helperType: 7,
          functionOpenName: 'moLong');
      final res = await task.run(TaskContext(
        onRequest: (route, body) async {
          calls.add(route.split('.').last);
          if (route.endsWith('createSinglePlayerCopy')) {
            return <String, Object?>{'code': 200, 'rnd': 1, 'drops': <Object?>[
              {'type': 'coin', 'subType': 'spirit', 'count': 5},
            ]};
          }
          return <String, Object?>{'code': 200};
        },
        sleep: (d) async {},
        log: Logger()..minLevel = LogLevel.error,
        tables: tables(),
        params: <String, Object?>{
          'nightmare': false,
          'times': 5, // 想打 5 次，但这一组只剩 2 次
          'clearSec': 1,
          'jitterSec': 0,
        },
        daily: ctx(power: 999999),
      ));
      expect(res.ok, isTrue);
      expect(res.message, contains('2/2 轮'));
      expect(calls.where((c) => c == 'createSinglePlayerCopy').length, 2);
      expect(calls.where((c) => c == 'canEnterCopy').length, 2,
          reason: '官方进本前要问一次准入');
      expect(calls.where((c) => c == 'finishSingleCopy').length, 2);
      // 只打普通关（500107），不进噩梦
      expect(calls.first, 'canEnterCopy');
    });

    test('挑战牛魔：按 DungeonHelper type 9 打普通关 500104，次数受剩余限制', () async {
      final calls = <String>[];
      final bodies = <String>[];
      const task = ActivityBossTask(
          type: 'challenge_bull_king', title: '挑战牛魔', helperType: 9,
          functionOpenName: 'bullKing');
      final res = await task.run(TaskContext(
        onRequest: (route, body) async {
          calls.add(route.split('.').last);
          bodies.add('$body');
          if (route.endsWith('createSinglePlayerCopy')) {
            return <String, Object?>{'code': 200, 'rnd': 1, 'drops': <Object?>[]};
          }
          return <String, Object?>{'code': 200};
        },
        sleep: (d) async {},
        log: Logger()..minLevel = LogLevel.error,
        tables: tables(),
        params: <String, Object?>{
          'nightmare': false,
          'times': 5, // 想打 5 次，但这一组只剩 2 次
          'clearSec': 1,
          'jitterSec': 0,
        },
        daily: ctx(power: 999999),
      ));
      expect(res.ok, isTrue);
      expect(res.message, contains('2/2 轮'));
      expect(calls.where((c) => c == 'createSinglePlayerCopy').length, 2);
      expect(bodies.join('|'), contains('500104'), reason: '实际打普通关');
      expect(bodies.join('|'), isNot(contains('500110')));
    });

    test('选噩梦但战力不足 → 自动改打普通，照常发包', () async {
      final calls = <String>[];
      final bodies = <String>[];
      const task = ActivityBossTask(
          type: 'challenge_mo_long', title: '挑战魔龙', helperType: 7,
          functionOpenName: 'moLong');
      final res = await task.run(TaskContext(
        onRequest: (route, body) async {
          calls.add(route);
          bodies.add('$body');
          if (route.endsWith('createSinglePlayerCopy')) {
            return <String, Object?>{'code': 200, 'rnd': 1, 'drops': <Object?>[]};
          }
          return <String, Object?>{'code': 200};
        },
        sleep: (d) async {},
        log: Logger()..minLevel = LogLevel.error,
        tables: tables(),
        params: <String, Object?>{
          'nightmare': true,
          'times': 1,
          'clearSec': 1,
          'jitterSec': 0,
        },
        daily: ctx(power: 41525), // 41525 < 750000，降级到普通关
      ));
      expect(res.ok, isTrue);
      expect(calls, isNotEmpty, reason: '降级后照常进本');
      expect(bodies.join('|'), contains('500107'), reason: '实际打的是普通关');
      expect(bodies.join('|'), isNot(contains('500108')));
    });

    test('降级后普通关也不足 → 直接跳过，**一个包都不发**', () async {
      final calls = <String>[];
      Object? Function(String) hardTables() => (t) {
            if (t != 'Dungeon') return tables()(t);
            final base = Map<Object?, Object?>.from(
                tables()('Dungeon')! as Map<Object?, Object?>);
            final normal =
                Map<Object?, Object?>.from(base['500107']! as Map<Object?, Object?>);
            normal['powerMin2'] = 750000;
            return <Object?, Object?>{...base, '500107': normal};
          };
      const task = ActivityBossTask(
          type: 'challenge_mo_long', title: '挑战魔龙', helperType: 7,
          functionOpenName: 'moLong');
      final res = await task.run(TaskContext(
        onRequest: (route, body) async {
          calls.add(route);
          return <String, Object?>{'code': 200, 'rnd': 1};
        },
        sleep: (d) async {},
        log: Logger()..minLevel = LogLevel.error,
        tables: hardTables(),
        params: <String, Object?>{
          'nightmare': true,
          'times': 1,
          'clearSec': 1,
          'jitterSec': 0,
        },
        daily: ctx(power: 41525),
      ));
      expect(res.ok, isFalse);
      expect(res.message, contains('战力不足'));
      expect(calls, isEmpty, reason: '本地判不足 = 与客户端一致，不发任何请求');
    });

    test('两轮之间等「刷图间隔」：第二轮前等 intervalSec 秒；=0 时不等', () async {
      Future<List<Duration>> runOnce(int intervalSec) async {
        final waits = <Duration>[];
        const task = ActivityBossTask(
            type: 'challenge_mo_long', title: '挑战魔龙', helperType: 7,
            functionOpenName: 'moLong');
        await task.run(TaskContext(
          onRequest: (route, body) async {
            if (route.endsWith('createSinglePlayerCopy')) {
              return <String, Object?>{'code': 200, 'rnd': 1, 'drops': <Object?>[]};
            }
            return <String, Object?>{'code': 200};
          },
          sleep: (d) async => waits.add(d),
          log: Logger()..minLevel = LogLevel.error,
          tables: tables(),
          params: <String, Object?>{
            'nightmare': false,
            'times': 2,
            'clearSec': 1,
            'jitterSec': 0,
            'intervalSec': intervalSec,
          },
          daily: ctx(power: 999999),
        ));
        return waits;
      }

      final withGap = await runOnce(3);
      expect(withGap.where((d) => d == const Duration(seconds: 3)), hasLength(1),
          reason: '两轮 → 只在第二轮前等一次间隔');
      final noGap = await runOnce(0);
      expect(noGap.where((d) => d == const Duration(seconds: 3)), isEmpty,
          reason: '间隔 = 0 就不等');
    });

    test('跑前背包闸：bagLimit 材料格不够 → 跳过，一个包都不发（2026-11-03 缺口①）',
        () async {
      final calls = <String>[];
      // 只给挑战GM 这一组的最小配置：普通关配官方 `bagLimit`（材料预留 2 格）。
      Object? Function(String) gmTables() => (t) => switch (t) {
            'DungeonHelper' => <String, Object?>{
                '500112': <String, Object?>{
                  'id': 500112, 'type': 12, 'shareDailyDungeonId': '500112;500113',
                },
              },
            'Dungeon' => <String, Object?>{
                '500112': <String, Object?>{
                  'id': 500112, 'name': '挑战GM（普通）', 'difficult': 3,
                  'closeType': 3, 'dailyCountMax': 3, 'powerMin2': 268435455,
                  'bagLimit': '-1;2;-1;-1', // 官方口径：进本前预留材料背包 2 格
                },
              },
            _ => null,
          };
      const task = ActivityBossTask(
          type: 'challenge_gm', title: '挑战GM', helperType: 12,
          functionOpenName: 'fightGm');
      final res = await task.run(TaskContext(
        onRequest: (route, body) async {
          calls.add(route.split('.').last);
          return <String, Object?>{'code': 200, 'rnd': 1};
        },
        sleep: (d) async {},
        log: Logger()..minLevel = LogLevel.error,
        tables: gmTables(),
        bagFree: () => const BagCells(material: 1), // 只剩 1 格 < 需要的 2 格
        params: <String, Object?>{
          'nightmare': false,
          'times': 2,
          'clearSec': 1,
          'jitterSec': 0,
        },
        daily: ctx(power: 999999),
      ));
      expect(res.ok, isTrue, reason: '跳过不是失败（与刷图同款口径）');
      expect(res.message, contains('跳过'));
      expect(res.message, contains('需要预留【材料】背包 2 个格子'));
      expect(calls, isEmpty, reason: '拦在门外：次数与道具都不动');
    });

    test('轮间实测：第 1 轮把材料包塞满 → 停下不再进第 2 轮（2026-11-03 缺口②）',
        () async {
      final calls = <String>[];
      var materialFree = 1;
      const task = ActivityBossTask(
          type: 'challenge_gm', title: '挑战GM', helperType: 12,
          functionOpenName: 'fightGm');
      final res = await task.run(TaskContext(
        onRequest: (route, body) async {
          calls.add(route.split('.').last);
          if (route.endsWith('createSinglePlayerCopy')) {
            materialFree = 0; // 第 1 轮掉落把材料包塞满
            return <String, Object?>{'code': 200, 'rnd': 1, 'drops': <Object?>[]};
          }
          return <String, Object?>{'code': 200};
        },
        sleep: (d) async {},
        log: Logger()..minLevel = LogLevel.error,
        tables: tables(),
        bagFree: () => BagCells(material: materialFree),
        params: <String, Object?>{
          'nightmare': true, // 500113：属性未锁 → 能开背包
          'times': 2,
          'clearSec': 1,
          'jitterSec': 0,
        },
        daily: ctx(power: 999999),
      ));
      expect(res.ok, isTrue);
      expect(res.message, contains('1/2 轮'));
      expect(res.message, contains('有未完成的轮次'));
      expect(calls.where((c) => c == 'createSinglePlayerCopy').length, 1,
          reason: '第 2 轮进本前被轮间实测拦下');
      expect(calls.where((c) => c == 'finishSingleCopy').length, 1,
          reason: '第 1 轮本身是完成态（已结算）');
    });

    test('中止兜底：syncDropInfo 被拒「背包空间不足」→ 结算包照发（2026-11-03 缺口③）',
        () async {
      final calls = <String>[];
      const task = ActivityBossTask(
          type: 'challenge_gm', title: '挑战GM', helperType: 12,
          functionOpenName: 'fightGm');
      final res = await task.run(TaskContext(
        onRequest: (route, body) async {
          calls.add(route.split('.').last);
          if (route.endsWith('createSinglePlayerCopy')) {
            return <String, Object?>{'code': 200, 'rnd': 1, 'drops': <Object?>[
              {'type': 'coin', 'subType': 'spirit', 'count': 5},
            ]};
          }
          if (route.endsWith('syncDropInfo')) {
            // 真服口径（2026-11-03 日志）：道具背包空间不足 → 公共层置中止
            return <String, Object?>{'code': 500, 'error': '道具背包空间不足'};
          }
          return <String, Object?>{'code': 200};
        },
        sleep: (d) async {},
        log: Logger()..minLevel = LogLevel.error,
        tables: tables(),
        params: <String, Object?>{
          'nightmare': false,
          'times': 2,
          'clearSec': 1,
          'jitterSec': 0,
        },
        daily: ctx(power: 999999),
      ));
      expect(res.ok, isFalse);
      expect(res.message, contains('已中止'));
      expect(res.message, contains('背包'));
      expect(calls.where((c) => c == 'finishSingleCopy').length, 1,
          reason: '中止后结算走 essential 通道照样发，人不卡副本里（W-04）');
      expect(calls.where((c) => c == 'createSinglePlayerCopy').length, 1,
          reason: '失败那轮已扣次数，不再发下一轮');
    });
  });
}
