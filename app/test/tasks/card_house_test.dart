import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/core/logger.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/tasks/card_house.dart';
import 'package:zm5/tasks/service/rules/card_house.dart';
import 'package:zm5/tasks/task.dart';

/// 「藏宝洞」的纯逻辑 + 执行。
///
/// 假配置取自**真服 `Common` 表的真实形状**（`cardChallengeMaxNum` = 5，
/// 官方 `CardFightView.as:29` 拿它减 `everyDaySetting.landformChallengeCnt`）。
/// 推荐图回包形状来自 2026-10-18 真服探针（`recommend[]` 每项带 `entityId` +
/// `userdata{name, defensiveLevel}`）。
void main() {
  Object? Function(String) tables() => (t) => switch (t) {
        'Common' => <String, Object?>{
            '1': <String, Object?>{'cardChallengeMaxNum': 5, 'cardChallengeTicket': 100},
          },
        _ => null,
      };

  DailyContext ctx({Map<String, Object?> everyDay = const <String, Object?>{}}) =>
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
      );

  /// 三张推荐图（星级依次 5 / 7 / 6）。
  Object? recommend() => <String, Object?>{
        'code': 200,
        'recommend': <Object?>[
          <String, Object?>{
            'entityId': 'e5',
            'rid': 'r5',
            'userdata': <String, Object?>{'name': '石窟', 'defensiveLevel': 5},
          },
          <String, Object?>{
            'entityId': 'e7',
            'rid': 'r7',
            'userdata': <String, Object?>{'name': '天毒伏魔洞', 'defensiveLevel': 7},
          },
          <String, Object?>{
            'entityId': 'e6',
            'rid': 'r6',
            'userdata': <String, Object?>{'name': '伏魔洞', 'defensiveLevel': 6},
          },
        ],
      };

  DailyTaskInfo info() => DailyTaskInfo.fromTaskInfo(
        const CardHouseTask().info,
        rules: const <String>['cardHouse'],
      );

  setUp(resetCardHouseRecommendCache);

  group('配置读取', () {
    test('每日免费上限 = Common.cardChallengeMaxNum（读不到 → 0，不表态）', () {
      expect(cardHouseDailyMax(tables()), 5);
      expect(cardHouseDailyMax(null), 0);
      expect(cardHouseDailyMax((_) => null), 0);
    });

    test('剩余免费次数 = 上限 − everyDaySetting.landformChallengeCnt', () {
      expect(cardHouseFreeRemain(ctx(), tables()), 5, reason: '没这个计数 = 今天还没打过');
      expect(cardHouseFreeRemain(ctx(everyDay: {'landformChallengeCnt': 3}), tables()), 2);
      expect(cardHouseFreeRemain(ctx(everyDay: {'landformChallengeCnt': 9}), tables()), 0,
          reason: '超出上限也钳到 0');
      expect(cardHouseFreeRemain(ctx(), null), isNull, reason: '配置缺 → 判不了');
    });

    test('参数：次数 + 刷图时间 + 时间抖动 + 刷图间隔（统一口径）', () {
      final ps = cardHouseParams(ctx());
      final iv = ps.firstWhere((p) => p.key == 'intervalSec');
      expect(iv.label, '刷图间隔');
      expect(iv.def, 1);
      expect(iv.min, 0);
      expect(iv.max, 3600);
      // 次数文案与其它打图任务统一为「次数」（用户 2026-11-12）。
      expect(ps.firstWhere((p) => p.key == 'times').label, '次数');
    });
  });

  group('挑图', () {
    test('挑星级（defensiveLevel）最高的那张', () {
      final best = cardHousePickRecommend(recommend())!;
      expect('${best['entityId']}', 'e7');
      expect(cardHouseStar(best), 7);
      expect(cardHouseMapName(best), '天毒伏魔洞');
    });

    test('空 / 畸形回包 → null（不猜）', () {
      expect(cardHousePickRecommend(null), isNull);
      expect(cardHousePickRecommend(<String, Object?>{'recommend': <Object?>[]}), isNull);
      expect(cardHousePickRecommend(<String, Object?>{}), isNull);
    });
  });

  group('六面（rules/card_house.dart）', () {
    final rule = CardHouseRule();

    test('还有免费次数 → 可执行，后缀「剩余 N 次」', () {
      final c = ctx(everyDay: {'landformChallengeCnt': 3});
      expect(rule.check(c, info()), isNull);
      expect(rule.isCompleted(c, info()), isFalse);
      expect(rule.inlineDetail(c, info()), '剩余 2 次');
    });

    test('免费次数用尽 → 已完成（后缀由 statusCopy 给）', () {
      final c = ctx(everyDay: {'landformChallengeCnt': 5});
      expect(rule.isCompleted(c, info()), isTrue);
      expect(rule.check(c, info()), '今日次数已用尽');
    });

    test('配置缺 → 不表态（不拦、不给数字）', () {
      final c = DailyContext(
        slot: SlotInfo(index: 0, roleLevel: 100),
        serverTime: DateTime(2026, 10, 18),
        catalog: FunctionOpenCatalog(),
        questMap: const {},
        passedLevels: const {},
        monthCardData: null,
        liveness: 0,
        tables: null,
      );
      expect(rule.check(c, info()), isNull);
      expect(rule.isCompleted(c, info()), isFalse);
      expect(rule.inlineDetail(c, info()), isNull);
    });
  });

  group('执行（run）', () {
    test('打满剩余免费次数：取一次推荐图 → begin/end 各 2 次（times 受剩余限制）', () async {
      final calls = <String>[];
      final res = await const CardHouseTask().run(TaskContext(
        onRequest: (route, body) async {
          calls.add(route.split('.').last);
          if (route == CardHouseTask.routeRecommend) return recommend();
          if (route == CardHouseTask.routeEnd) {
            return <String, Object?>{
              'code': 200,
              'give': <Object?>[
                <String, Object?>{'type': 'coin', 'subType': 'ticket', 'count': 458},
              ],
            };
          }
          return <String, Object?>{'code': 200};
        },
        log: Logger()..minLevel = LogLevel.error,
        tables: tables(),
        params: const <String, Object?>{'times': 5, 'clearSec': 1, 'jitterSec': 0},
        daily: ctx(everyDay: const <String, Object?>{'landformChallengeCnt': 3}),
        sleep: (d) async {},
        rng: Random(1),
      ));
      expect(res.ok, isTrue);
      expect(res.message, contains('2/2 场'));
      expect(calls.where((c) => c == 'getRecommend').length, 1);
      expect(calls.where((c) => c == 'beginBattle').length, 2);
      expect(calls.where((c) => c == 'endBattle').length, 2);
      expect(calls.first, 'getRecommend', reason: '先取推荐图再开打');
    });

    test('两场之间等「刷图间隔」：第二场前等 intervalSec 秒；=0 时不等', () async {
      Future<List<Duration>> runOnce(int intervalSec) async {
        final waits = <Duration>[];
        await const CardHouseTask().run(TaskContext(
          onRequest: (route, body) async {
            if (route == CardHouseTask.routeRecommend) return recommend();
            return <String, Object?>{'code': 200};
          },
          log: Logger()..minLevel = LogLevel.error,
          tables: tables(),
          params: <String, Object?>{
            'times': 2,
            'clearSec': 1,
            'jitterSec': 0,
            'intervalSec': intervalSec,
          },
          daily: ctx(everyDay: const <String, Object?>{'landformChallengeCnt': 3}),
          sleep: (d) async => waits.add(d),
          rng: Random(1),
        ));
        return waits;
      }

      final withGap = await runOnce(3);
      expect(withGap.where((d) => d == const Duration(seconds: 3)), hasLength(1),
          reason: '两场 → 只在第二场前等一次间隔');
      final noGap = await runOnce(0);
      expect(noGap.where((d) => d == const Duration(seconds: 3)), isEmpty,
          reason: '间隔 = 0 就不等');
    });

    test('70 秒缓存：同一轮再跑一次只复用、**不重发** getRecommend', () async {
      Future<int> runOnce() async {
        var recommends = 0;
        await const CardHouseTask().run(TaskContext(
          onRequest: (route, body) async {
            if (route == CardHouseTask.routeRecommend) recommends++;
            return route == CardHouseTask.routeRecommend
                ? recommend()
                : <String, Object?>{'code': 200};
          },
          log: Logger()..minLevel = LogLevel.error,
          tables: tables(),
          params: const <String, Object?>{'times': 1, 'clearSec': 1, 'jitterSec': 0},
          daily: ctx(everyDay: const <String, Object?>{'landformChallengeCnt': 1}),
          sleep: (d) async {},
          rng: Random(1),
        ));
        return recommends;
      }

      expect(await runOnce(), 1, reason: '第一次要真取');
      expect(await runOnce(), 0, reason: '70 秒内复用缓存');
    });

    test('免费次数已用尽 → 一个包都不发', () async {
      final calls = <String>[];
      final res = await const CardHouseTask().run(TaskContext(
        onRequest: (route, body) async {
          calls.add(route);
          return <String, Object?>{'code': 200};
        },
        log: Logger()..minLevel = LogLevel.error,
        tables: tables(),
        params: const <String, Object?>{},
        daily: ctx(everyDay: const <String, Object?>{'landformChallengeCnt': 5}),
        sleep: (d) async {},
      ));
      expect(res.ok, isTrue);
      expect(res.message, contains('今日次数已用尽'));
      expect(calls, isEmpty);
    });

    test('结算失败 → 停手（不再动剩余次数），本次判失败', () async {
      final calls = <String>[];
      final res = await const CardHouseTask().run(TaskContext(
        onRequest: (route, body) async {
          calls.add(route.split('.').last);
          if (route == CardHouseTask.routeRecommend) return recommend();
          if (route == CardHouseTask.routeEnd) {
            return <String, Object?>{'code': 500, 'error': '结算失败'};
          }
          return <String, Object?>{'code': 200};
        },
        log: Logger()..minLevel = LogLevel.error,
        tables: tables(),
        params: const <String, Object?>{'times': 5, 'clearSec': 1, 'jitterSec': 0},
        daily: ctx(),
        sleep: (d) async {},
        rng: Random(1),
      ));
      expect(res.ok, isFalse);
      expect(calls.where((c) => c == 'beginBattle').length, 1);
      expect(calls.where((c) => c == 'endBattle').length, 1);
    });
  });
}
