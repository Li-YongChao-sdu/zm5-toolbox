import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/core/logger.dart';
import 'package:zm5/core/util.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/tasks/pet_trial.dart';
import 'package:zm5/tasks/service/rules/pet_trial.dart';
import 'package:zm5/tasks/task.dart';

/// 「灵宠试炼」的纯逻辑 + 执行。
///
/// 假配置取自**真服表形状**（`PetChallengeLayer`：每层 `startId`~`passId` = 6 关、
/// `resetNumber` 每日免费重置次数；`PetChallengDungeon`：每关 `prevId`/`nextId` 串链、
/// `dailyCountMax=1`）。存档侧形状来自 2026-10-18 真服探针：
/// `info.petDungeonSetting = {layerId?, dungeonHistory: {关卡id: {dailyCnt}}, trialStone}`、
/// `info.petDungeonTeam = [entityId…]`。
void main() {
  final levels = <String, Object?>{};
  for (var layer = 1; layer <= 2; layer++) {
    final base = (layer - 1) * 6;
    for (var i = 0; i < 6; i++) {
      final id = base + i + 1;
      levels['$id'] = <String, Object?>{
        'id': id,
        'layerId': layer,
        'prevId': i == 0 ? 0 : id - 1,
        'nextId': id,
        'name': '第 ${i + 1} 关',
        'dailyCountMax': 1,
      };
    }
  }

  Object? Function(String) tables() => (t) => switch (t) {
        'Common' => <String, Object?>{
            '1': <String, Object?>{'PetChallengeLayerMax': 21},
          },
        'PetChallengeLayer' => <String, Object?>{
            '1': <String, Object?>{
              'id': 1, 'layerName': '第一周天', 'resetNumber': 1,
              'powerLimit': 31000, 'maxPetLevel': 12, 'startId': 1, 'passId': 6,
            },
            '2': <String, Object?>{
              'id': 2, 'layerName': '第二周天', 'resetNumber': 1,
              'powerLimit': 43000, 'maxPetLevel': 18, 'startId': 7, 'passId': 12,
            },
          },
        'PetChallengDungeon' => levels,
        _ => null,
      };

  DailyContext ctx({
    Object? setting,
    Object? team,
    Map<String, Object?> everyDay = const <String, Object?>{},
  }) =>
      DailyContext(
        slot: SlotInfo(index: 0, roleLevel: 100),
        serverTime: DateTime(2026, 10, 18),
        catalog: FunctionOpenCatalog(),
        questMap: const {},
        passedLevels: const {},
        monthCardData: null,
        liveness: 0,
        tables: tables(),
        everyDay: everyDay,
        petDungeonSetting: setting,
        petDungeonTeam: team,
      );

  DailyTaskInfo info() => DailyTaskInfo.fromTaskInfo(
        const PetTrialTask().info,
        rules: const <String>['petTrial'],
      );

  group('配置读取：当前关 / 本层是否打满 / 剩余免费重置', () {
    test('当前关 = 本层里「上一关已通、这一关没通」的那一关（一次没打 → 第 1 关）', () {
      int? idOf(Map<int, int> h) =>
          asInt(petTrialCurrentLevel(tables(), 1, h)?['id']);
      expect(idOf(const <int, int>{}), 1);
      expect(idOf(const <int, int>{1: 1}), 2);
      expect(idOf(const <int, int>{1: 1, 2: 1, 3: 1}), 4);
      expect(idOf(const <int, int>{1: 1, 2: 1, 3: 1, 4: 1, 5: 1}), 6);
      // 全通 → 退回第 1 关（官方 currLevelVo 的默认下标 0）
      expect(idOf(const <int, int>{1: 1, 2: 1, 3: 1, 4: 1, 5: 1, 6: 1}), 1);
      // 第 1 关通、第 2 关也通 → 第 3 关
      expect(idOf(const <int, int>{1: 1, 2: 1}), 3);
    });

    test('本层打满 = 本层 6 关 dailyCnt 全 > 0；剩余关数同步', () {
      expect(petTrialLayerCleared(tables(), 1, const <int, int>{1: 1, 2: 1}), isFalse);
      expect(petTrialLayerRemain(tables(), 1, const <int, int>{1: 1, 2: 1}), 4);
      expect(
        petTrialLayerCleared(tables(), 1,
            const <int, int>{1: 1, 2: 1, 3: 1, 4: 1, 5: 1, 6: 1}),
        isTrue,
      );
      expect(petTrialLayerCleared(tables(), 9, const <int, int>{}), isFalse,
          reason: '层配置读不到 → 不表态');
    });

    test('剩余免费重置 = 本层 resetNumber − everyDaySetting.petDungeonResetCnt', () {
      expect(petTrialFreeResetRemain(tables(), const <String, Object?>{}, 1), 1);
      expect(
        petTrialFreeResetRemain(tables(), const <String, Object?>{'petDungeonResetCnt': 1}, 1),
        0,
      );
      expect(petTrialFreeResetRemain(tables(), const <String, Object?>{}, 9), isNull);
    });

    test('上阵宠物：null = 判不了；空 / 只 -1 = 确实没上阵', () {
      expect(petTrialTeam(null), isNull);
      expect(petTrialTeam(<Object?>[]), isEmpty);
      expect(petTrialTeam(<Object?>['-1']), isEmpty);
      expect(petTrialTeam(<Object?>['p1', '-1', 'p2']), <String>['p1', 'p2']);
    });

    test('参数：自动进层 + 刷图时间 + 时间抖动 + 刷图间隔（默认 1）', () {
      final ps = petTrialParams(ctx());
      final iv = ps.firstWhere((p) => p.key == 'intervalSec');
      expect(iv.label, '刷图间隔');
      expect(iv.def, 1);
      expect(iv.min, 0);
      expect(iv.max, 3600);
      expect(ps.map((p) => p.key), isNot(contains('consumptions')),
          reason: '灵宠试炼已删除道具消耗功能');
    });
  });

  group('六面（rules/pet_trial.dart）', () {
    final rule = PetTrialRule();

    test('没上阵宠物 → 不可执行 ·「需先上阵宠物」', () {
      final c = ctx(team: <Object?>[], setting: {'dungeonHistory': <String, Object?>{}});
      expect(rule.check(c, info()), '需先上阵宠物');
    });

    test('存档没 petDungeonTeam → 不表态（不谎报）', () {
      expect(rule.check(ctx(team: null), info()), isNull);
    });

    test('本层打满 + 免费重置用完 → 已完成', () {
      final c = ctx(
        team: <Object?>['p1'],
        setting: {
          'dungeonHistory': {
            for (final id in [1, 2, 3, 4, 5, 6]) '$id': {'dailyCnt': 1},
          },
        },
        everyDay: const <String, Object?>{'petDungeonResetCnt': 1},
      );
      expect(rule.isCompleted(c, info()), isTrue);
      expect(rule.inlineDetail(c, info()), '第 1 周天已打满');
    });

    test('还有没打的关 → 可执行，后缀「第 N 周天 · 本层剩 M 关」', () {
      final c = ctx(
        team: <Object?>['p1'],
        setting: {
          'layerId': 2,
          'dungeonHistory': {'7': {'dailyCnt': 1}},
        },
      );
      expect(rule.isCompleted(c, info()), isFalse);
      expect(rule.inlineDetail(c, info()), '第 2 周天 · 本层剩 5 关');
    });
  });

  group('执行（run）', () {
    test('打满本层 → 最后用免费重置再打一轮（不花试炼石）', () async {
      final calls = <String>[];
      final history = <String, Object?>{};
      var lastBegin = 0;
      final res = await const PetTrialTask().run(TaskContext(
        onRequest: (route, body) async {
          calls.add(route.split('.').last);
          switch (route) {
            case PetTrialTask.routeSaveTeam:
              return <String, Object?>{'code': 200};
            case PetTrialTask.routeBegin:
              lastBegin = asInt((body as Map)['petDungeonId']);
              return <String, Object?>{'code': 200};
            case PetTrialTask.routeEnd:
              history['$lastBegin'] = {'dailyCnt': 1};
              return <String, Object?>{
                'code': 200,
                'petDungeonSetting': {'layerId': 1, 'dungeonHistory': history},
              };
            case PetTrialTask.routeReset:
              history.clear();
              return <String, Object?>{
                'code': 200,
                'petDungeonSetting': {'layerId': 1, 'dungeonHistory': history},
                'everyDaySetting': {'petDungeonResetCnt': 1},
              };
          }
          return <String, Object?>{'code': 200};
        },
        log: Logger()..minLevel = LogLevel.error,
        tables: tables(),
        params: const <String, Object?>{'autoNext': false, 'clearSec': 1, 'jitterSec': 0},
        daily: ctx(team: <Object?>['p1'], setting: {'dungeonHistory': <String, Object?>{}}),
        sleep: (d) async {},
        rng: Random(1),
      ));
      expect(res.ok, isTrue);
      expect(calls.where((c) => c == 'beginChallengeDungeon').length, 12,
          reason: '本层 6 关打两轮（中间免费重置一次）');
      expect(calls.where((c) => c == 'resetPetChallengeDungeon').length, 1);
      expect(calls.where((c) => c == 'toNextLayer').length, 0, reason: '开关关着不进层');
      expect(calls.where((c) => c == 'savePetDungeonTeam').length, 1);
      expect(calls.first, 'savePetDungeonTeam', reason: '先上阵再打');
    });

    test('每场之间等「刷图间隔」：第一场不等、之后每场前等；=0 时不等', () async {
      Future<List<Duration>> runOnce(int intervalSec) async {
        final waits = <Duration>[];
        final history = <String, Object?>{};
        var lastBegin = 0;
        await const PetTrialTask().run(TaskContext(
          onRequest: (route, body) async {
            switch (route) {
              case PetTrialTask.routeSaveTeam:
                return <String, Object?>{'code': 200};
              case PetTrialTask.routeBegin:
                lastBegin = asInt((body as Map)['petDungeonId']);
                return <String, Object?>{'code': 200};
              case PetTrialTask.routeEnd:
                history['$lastBegin'] = {'dailyCnt': 1};
                return <String, Object?>{
                  'code': 200,
                  'petDungeonSetting': {'layerId': 1, 'dungeonHistory': history},
                };
              case PetTrialTask.routeReset:
                history.clear();
                return <String, Object?>{
                  'code': 200,
                  'petDungeonSetting': {'layerId': 1, 'dungeonHistory': history},
                  'everyDaySetting': {'petDungeonResetCnt': 1},
                };
            }
            return <String, Object?>{'code': 200};
          },
          log: Logger()..minLevel = LogLevel.error,
          tables: tables(),
          params: <String, Object?>{
            'autoNext': false,
            'clearSec': 1,
            'jitterSec': 0,
            'intervalSec': intervalSec,
          },
          daily: ctx(team: <Object?>['p1'], setting: {'dungeonHistory': <String, Object?>{}}),
          sleep: (d) async => waits.add(d),
          rng: Random(1),
        ));
        return waits;
      }

      // 本层 6 关 × 两轮（中间免费重置一次）→ 12 场。
      final withGap = await runOnce(3);
      expect(withGap.where((d) => d == const Duration(seconds: 3)), hasLength(11),
          reason: '12 场、第一场不等 → 11 次间隔');
      expect(withGap.where((d) => d == const Duration(seconds: 1)), hasLength(12),
          reason: '每场各等 1 秒「刷图时间」');
      final noGap = await runOnce(0);
      expect(noGap.where((d) => d == const Duration(seconds: 3)), isEmpty,
          reason: '间隔 = 0 就不等');
    });

    test('自动进层：本层打满 → 进下一周天 → 再打满 → 战力限制停在原地 → 免费重置', () async {
      final calls = <String>[];
      final history = <String, Object?>{};
      var layer = 1;
      var lastBegin = 0;
      final res = await const PetTrialTask().run(TaskContext(
        onRequest: (route, body) async {
          calls.add(route.split('.').last);
          switch (route) {
            case PetTrialTask.routeSaveTeam:
              return <String, Object?>{'code': 200};
            case PetTrialTask.routeBegin:
              lastBegin = asInt((body as Map)['petDungeonId']);
              return <String, Object?>{'code': 200};
            case PetTrialTask.routeEnd:
              history['$lastBegin'] = {'dailyCnt': 1};
              return <String, Object?>{
                'code': 200,
                'petDungeonSetting': {'layerId': layer, 'dungeonHistory': history},
              };
            case PetTrialTask.routeNextLayer:
              if (layer >= 2) {
                return <String, Object?>{'code': 500, 'error': '战力不足'};
              }
              layer = 2;
              history.clear();
              return <String, Object?>{
                'code': 200,
                'petDungeonSetting': {'layerId': 2, 'dungeonHistory': history},
              };
            case PetTrialTask.routeReset:
              history.clear();
              return <String, Object?>{
                'code': 200,
                'petDungeonSetting': {'layerId': layer, 'dungeonHistory': history},
                'everyDaySetting': {'petDungeonResetCnt': 1},
              };
          }
          return <String, Object?>{'code': 200};
        },
        log: Logger()..minLevel = LogLevel.error,
        tables: tables(),
        params: const <String, Object?>{'autoNext': true, 'clearSec': 1, 'jitterSec': 0},
        daily: ctx(team: <Object?>['p1'], setting: {'dungeonHistory': <String, Object?>{}}),
        sleep: (d) async {},
        rng: Random(1),
      ));
      expect(res.ok, isTrue);
      expect(res.message, contains('进层 1 次'));
      expect(res.message, contains('重置 1 次'));
      // 第 1 周天 6 关 + 第 2 周天 6 关 + 重置后再打第 2 周天 6 关
      expect(calls.where((c) => c == 'endChallengeDugeon').length, 18);
      expect(calls.where((c) => c == 'beginChallengeDungeon').length, 18);
    });

    test('没上阵宠物 → 直接失败、一个包都不发', () async {
      final calls = <String>[];
      final res = await const PetTrialTask().run(TaskContext(
        onRequest: (route, body) async {
          calls.add(route);
          return <String, Object?>{'code': 200};
        },
        log: Logger()..minLevel = LogLevel.error,
        tables: tables(),
        params: const <String, Object?>{},
        daily: ctx(team: <Object?>[]),
        sleep: (d) async {},
      ));
      expect(res.ok, isFalse);
      expect(res.message, contains('需先上阵宠物'));
      expect(calls, isEmpty);
    });
  });
}
