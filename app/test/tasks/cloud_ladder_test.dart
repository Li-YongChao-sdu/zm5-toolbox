import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/core/logger.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/tasks/cloud_ladder.dart';
import 'package:zm5/tasks/service/rules/cloud_ladder.dart';
import 'package:zm5/tasks/task.dart';

/// 「登云梯」的纯逻辑 + 执行。
///
/// 配置形状取自真服 `CloudLadderHelp`（`dayFreeCount=1` / `maxCount=120` /
/// `cloudLadder="6;40;80;120"` / `rewardId="4450;4451;4452;4453"`）。
/// 回包形状来自 2026-10-20 真服探针（`tool/probe_cloud_ladder.dart --play`）：
/// `cloudLadder {}` 回包带 `operate[]` + `everyDaySetting.cloudLadderCount` +
/// `cloudLadder{pos,event}`；`getCloudLadderReward {i}` 回包带 `give` + 更新后的
/// `cloudLadder.reward`。
void main() {
  const help = <String, Object?>{
    '1': <String, Object?>{
      'dayFreeCount': 1,
      'maxCount': 120,
      'cloudLadder': '6;40;80;120',
      'rewardId': '4450;4451;4452;4453',
    },
  };

  Object? Function(String) tables() => (t) => switch (t) {
        'CloudLadderHelp' => help,
        'Reward' => <String, Object?>{
            '4450': <String, Object?>{'type': 'item', 'subType': '101098001', 'count': '1'},
            '4451': <String, Object?>{'type': 'item', 'subType': '101098002', 'count': '1'},
            '4452': <String, Object?>{'type': 'item', 'subType': '101098007', 'count': '1'},
            '4453': <String, Object?>{'type': 'item', 'subType': '101098008', 'count': '1'},
          },
        _ => null,
      };

  DailyContext ctx({
    Map<String, Object?> everyDay = const <String, Object?>{},
    Object? cloudLadder,
  }) =>
      DailyContext(
        slot: SlotInfo(index: 0, roleLevel: 100),
        serverTime: DateTime(2026, 10, 20),
        catalog: FunctionOpenCatalog(),
        questMap: const {},
        passedLevels: const {},
        monthCardData: null,
        liveness: 0,
        tables: tables(),
        everyDay: everyDay,
        cloudLadder: cloudLadder,
      );

  DailyTaskInfo info() => DailyTaskInfo.fromTaskInfo(
        const CloudLadderTask().info,
        rules: const <String>['cloudLadder'],
      );

  group('配置读取 / 棋盘状态', () {
    test('CloudLadderHelp 解析：每日免费 / 上限 / 阈值 / 奖励 id', () {
      final cfg = cloudLadderConfig(help)!;
      expect(cfg.dayFreeCount, 1);
      expect(cfg.maxCount, 120);
      expect(cfg.thresholds, <int>[6, 40, 80, 120]);
      expect(cfg.rewardId, '4450;4451;4452;4453');
      expect(cloudLadderConfig(null), isNull);
      expect(cloudLadderConfig(<String, Object?>{}), isNull);
    });

    test('免费剩余 = dayFreeCount − everyDaySetting.cloudLadderCount', () {
      expect(cloudLadderFreeLeft(dayFreeCount: 1, used: 0), 1);
      expect(cloudLadderFreeLeft(dayFreeCount: 1, used: 1), 0);
      expect(cloudLadderFreeLeft(dayFreeCount: 1, used: 3), 0, reason: '不为负');
      expect(cloudLadderFreeState(help, const <String, dynamic>{}),
          (left: 1, total: 1));
      expect(
          cloudLadderFreeState(help, const <String, dynamic>{'cloudLadderCount': 1}),
          (left: 0, total: 1));
      expect(cloudLadderFreeState(null, const <String, dynamic>{}), isNull);
    });

    test('棋盘 pos / event / 已领里程碑 / 可领里程碑', () {
      final board = <String, Object?>{
        'pos': 41,
        'event': 1,
        'reward': <String, Object?>{
          '0': <String, Object?>{'time': 1, 'reward': '4450'},
        },
      };
      expect(cloudLadderPos(board), 41);
      expect(cloudLadderEvent(board), 1);
      expect(cloudLadderClaimed(board), <int>[0]);
      expect(cloudLadderPos(null), 0, reason: '服务端零值省略字段 → 缺省 0');
      expect(cloudLadderClaimed(null), isEmpty);
      // pos=41 → 到了 #0(6)/#1(40)，未到 #2(80)；#0 已领 → 可领只剩 #1。
      expect(
        cloudLadderClaimable(
            thresholds: const <int>[6, 40, 80, 120], pos: 41, claimed: const <int>[0]),
        <int>[1],
      );
    });
  });

  group('六面（rules/cloud_ladder.dart）', () {
    final rule = CloudLadderRule();

    test('还有免费步数 → 可执行，后缀「剩余 N/M 次」', () {
      final c = ctx();
      expect(rule.check(c, info()), isNull);
      expect(rule.isCompleted(c, info()), isFalse);
      expect(rule.inlineDetail(c, info()), '剩余 1/1 次');
    });

    test('免费走完、无待领 → 已完成（后缀「今日已领」）', () {
      final c = ctx(
        everyDay: const <String, Object?>{'cloudLadderCount': 1},
        cloudLadder: <String, Object?>{
          'pos': 6,
          'reward': <String, Object?>{'0': <String, Object?>{'reward': '4450'}},
        },
      );
      expect(rule.isCompleted(c, info()), isTrue);
      expect(rule.inlineDetail(c, info()), '今日已领');
    });

    test('免费走完、还有待领里程碑 → 可执行，后缀「可领 N 档」', () {
      final c = ctx(
        everyDay: const <String, Object?>{'cloudLadderCount': 1},
        cloudLadder: <String, Object?>{'pos': 40},
      );
      expect(rule.isCompleted(c, info()), isFalse);
      expect(rule.inlineDetail(c, info()), '可领 2 档');
    });

    test('配置缺 → 不表态（不拦、不给数字）', () {
      final c = DailyContext(
        slot: SlotInfo(index: 0, roleLevel: 100),
        serverTime: DateTime(2026, 10, 20),
        catalog: FunctionOpenCatalog(),
        questMap: const {},
        passedLevels: const {},
        monthCardData: null,
        liveness: 0,
        tables: null,
      );
      expect(rule.isCompleted(c, info()), isFalse);
      expect(rule.inlineDetail(c, info()), isNull);
      expect(rule.fullDetail(c, info()), isNull);
      expect(rule.hasDetail(c, info()), rule.fullDetail(c, info()) != null,
          reason: '配置缺 → 两边都判「没有详情」');
    });

    test('详情：里程碑逐行（已领 / 可领 / 还差 N 格）', () {
      final c = ctx(
        everyDay: const <String, Object?>{'cloudLadderCount': 1},
        cloudLadder: <String, Object?>{
          'pos': 41,
          'reward': <String, Object?>{'0': <String, Object?>{'reward': '4450'}},
        },
      );
      final t = info();
      final built = rule.fullDetail(c, t);
      expect(rule.hasDetail(c, t), built != null, reason: '有门槛档 → 声明详情');
      final detail = built!;
      final rows = detail.groups.first.rows;
      expect(rows, hasLength(4));
      expect(rows[0].label, startsWith('第 6 格'));
      expect(rows[0].value, '已领');
      expect(rows[1].value, '可领');
      expect(rows[2].value, '还差 39 格');
      expect(rows[3].value, '还差 79 格');
    });
  });

  group('执行（run）', () {
    test('走满免费步 → 领已达里程碑；一步一奖各发一次', () async {
      final calls = <String>[];
      final res = await const CloudLadderTask().run(TaskContext(
        onRequest: (route, body) async {
          calls.add('${route.split('.').last}:${body is Map ? body['i'] ?? '' : ''}');
          if (route == kCloudLadderChessRoute) {
            return <String, Object?>{
              'code': 200,
              'operate': <Object?>[
                <String, Object?>{'start': 0, 'point': 6, 'endPos': 6, 'event': 0, 'give': <Object?>[]},
              ],
              'everyDaySetting': <String, Object?>{'cloudLadderCount': 1},
              'cloudLadder': <String, Object?>{'pos': 6, 'event': 0},
            };
          }
          return <String, Object?>{
            'code': 200,
            'give': <Object?>[
              <String, Object?>{'type': 'item', 'subType': '101098001', 'count': 1},
            ],
            'cloudLadder': <String, Object?>{
              'pos': 6,
              'reward': <String, Object?>{'0': <String, Object?>{'reward': '4450'}},
            },
          };
        },
        log: Logger()..minLevel = LogLevel.error,
        tables: tables(),
        params: const <String, Object?>{},
        daily: ctx(),
      ));
      expect(res.ok, isTrue, reason: res.message);
      expect(res.message, contains('走 1 步、领 1 档'));
      expect(calls.where((c) => c.startsWith('cloudLadder')).length, 1);
      expect(calls.where((c) => c.startsWith('getCloudLadderReward:0')).length, 1);
    });

    test('免费已用完、无待领 → 一个包都不发', () async {
      final calls = <String>[];
      final res = await const CloudLadderTask().run(TaskContext(
        onRequest: (route, body) async {
          calls.add(route);
          return <String, Object?>{'code': 200};
        },
        log: Logger()..minLevel = LogLevel.error,
        tables: tables(),
        params: const <String, Object?>{},
        daily: ctx(
          everyDay: const <String, Object?>{'cloudLadderCount': 1},
          cloudLadder: <String, Object?>{
            'pos': 6,
            'reward': <String, Object?>{'0': <String, Object?>{'reward': '4450'}},
          },
        ),
      ));
      expect(res.ok, isTrue);
      expect(calls, isEmpty);
    });

    test('免费已用完但仍有待领里程碑 → 只发领奖包', () async {
      final calls = <String>[];
      final res = await const CloudLadderTask().run(TaskContext(
        onRequest: (route, body) async {
          calls.add('${route.split('.').last}:${body is Map ? body['i'] : ''}');
          return <String, Object?>{
            'code': 200,
            'cloudLadder': <String, Object?>{'pos': 40},
          };
        },
        log: Logger()..minLevel = LogLevel.error,
        tables: tables(),
        params: const <String, Object?>{},
        daily: ctx(
          everyDay: const <String, Object?>{'cloudLadderCount': 1},
          cloudLadder: <String, Object?>{'pos': 40},
        ),
      ));
      expect(res.ok, isTrue, reason: res.message);
      expect(calls, <String>['getCloudLadderReward:0', 'getCloudLadderReward:1']);
    });

    test('落在「再来一次」(event==1) → 免费续走一步', () async {
      var chess = 0;
      final res = await const CloudLadderTask().run(TaskContext(
        onRequest: (route, body) async {
          if (route == kCloudLadderChessRoute) {
            chess++;
            // 第 1 步落在 event==1（免费再来一次，未扣次数）；第 2 步正常。
            return chess == 1
                ? <String, Object?>{
                    'code': 200,
                    'everyDaySetting': <String, Object?>{'cloudLadderCount': 0},
                    'cloudLadder': <String, Object?>{'pos': 12, 'event': 1},
                  }
                : <String, Object?>{
                    'code': 200,
                    'everyDaySetting': <String, Object?>{'cloudLadderCount': 1},
                    'cloudLadder': <String, Object?>{'pos': 18, 'event': 0},
                  };
          }
          return <String, Object?>{'code': 200};
        },
        log: Logger()..minLevel = LogLevel.error,
        tables: tables(),
        params: const <String, Object?>{},
        daily: ctx(),
      ));
      expect(res.ok, isTrue, reason: res.message);
      expect(chess, 2, reason: 'event==1 后再走一步；第 2 步 event==0 且次数用完 → 停');
      expect(res.message, contains('走 2 步'));
    });

    test('服务端拒绝（如活动已结束）→ 记失败、不空转', () async {
      final res = await const CloudLadderTask().run(TaskContext(
        onRequest: (route, body) async =>
            <String, Object?>{'code': 500, 'error': '活动已经结束'},
        log: Logger()..minLevel = LogLevel.error,
        tables: tables(),
        params: const <String, Object?>{},
        daily: ctx(),
      ));
      expect(res.ok, isFalse);
      expect(res.message, contains('活动已经结束'));
    });
  });
}
