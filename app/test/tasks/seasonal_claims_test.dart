import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/core/logger.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/tasks/relic_task_reward.dart';
import 'package:zm5/tasks/service/gate.dart';
import 'package:zm5/tasks/service/rules/seasonal_claims.dart';
import 'package:zm5/tasks/task.dart';
import 'package:zm5/tasks/thanksgiving_login.dart';

class Fixture {
  Fixture() {
    tables = {
      'Common': {
        '1': {'landingRewardOther': 2088, 'relicTreasureActivityId': 2111},
      },
      'Activity': {
        '2088': {
          'id': 2088,
          'name': '感恩节-5天登录',
          'shelfTime': '2026/11/24-00:00:00',
          'underTime': '2026/12/7-23:59:59',
          'weekDay': '0;1;2;3;4;5;6',
        },
        '2111': {
          'id': 2111,
          'name': '遗迹寻宝',
          'shelfTime': '2026/11/24-00:00:00',
          'underTime': '2026/12/7-23:59:59',
          'weekDay': '0;1;2;3;4;5;6',
        },
      },
      'FunctionOpen': {
        '53': {
          'name': 'thank_day',
          'activityId': 2088,
          'level': 20,
          'dungeonId': '3',
        },
        '99': {
          'name': 'relicTreasure',
          'activityId': 2111,
          'level': 20,
          'dungeonId': '28',
        },
      },
      'LandingRewardOther': {
        for (var i = 1; i <= 5; i++)
          '$i': <String, Object?>{'id': i, 'activityId': 2088},
      },
      'RelicTask': {
        for (var i = 0; i < 4; i++)
          '${860045 + i}': {
            'id': 860045 + i,
            'activityId': 2111,
            'order': i + 1,
            'describe': '遗迹前置${i + 1}',
          },
      },
    };
  }
  late Map<String, Object?> tables;
  final info = <String, Object?>{
    'p1': {'level': 167},
    'dungeon': {
      '3': {'passNum': 1},
      '28': {'passNum': 1},
    },
    'landingRewardOther': {'day': 0, 'lastGetTime': 0},
  };
  final statuses = <int, int>{860045: 2, 860046: 2, 860047: 2, 860048: 2};
  final requests = <({String route, Object? body})>[];
  var now = DateTime.utc(2026, 12, 3, 4);
  var walletReads = 0;
  var walletChangeAt = 3;
  bool unknownWallet = false,
      changeWallet = false,
      consume = false,
      noFlag = false,
      reject = false,
      timeout = false;
  DailyContext get daily => DailyContext(
    slot: SlotInfo(index: 0),
    serverTime: now,
    catalog: FunctionOpenCatalog(),
    questMap: {
      for (final e in statuses.entries) e.key: {'id': e.key, 'status': e.value},
    },
    passedLevels: const {3: 1, 28: 1},
    monthCardData: null,
    liveness: 0,
    roleLevel: 167,
    rawInfo: info,
    tables: (name) => tables[name],
  );
  TaskContext get context => TaskContext(
    log: Logger()..minLevel = LogLevel.error,
    daily: daily,
    tables: (name) => tables[name],
    saveInfo: () => info,
    onRequest: (route, body) async {
      requests.add((route: route, body: body));
      if (route.endsWith('getUserInfo')) {
        walletReads++;
        return {
          'code': 200,
          'user': {
            'ticket': unknownWallet
                ? null
                : changeWallet && walletReads >= walletChangeAt
                ? 99
                : 100,
            'yuanbao': 20,
          },
        };
      }
      if (route.endsWith('getQuestList')) {
        return {
          'code': 200,
          'quest': [
            for (final e in statuses.entries) {'id': e.key, 'status': e.value},
          ],
        };
      }
      if (timeout) throw StateError('timeout');
      if (reject) return {'code': 500, 'error': '背包空间不足'};
      if (route.endsWith('commitQuest')) {
        final id = (body as Map)['qId'] as int;
        if (!noFlag) statuses[id] = 3;
        return {
          'code': 200,
          'consume': consume
              ? [
                  {'count': 1},
                ]
              : [],
          'give': [
            {'type': 'item', 'subType': 101048055, 'count': 3},
          ],
        };
      }
      if (route.endsWith('getLandingRewardOther')) {
        final progress = info['landingRewardOther'] as Map;
        return {
          'code': 200,
          'landingReward': {'day': (progress['day'] as int) + (noFlag ? 0 : 1)},
          'consume': consume
              ? [
                  {'count': 1},
                ]
              : [],
          'give': [
            {'type': 'item', 'subType': 101005001, 'count': 1},
          ],
        };
      }
      throw StateError('unexpected route');
    },
  );
  int count(String suffix) =>
      requests.where((r) => r.route.endsWith(suffix)).length;
}

void main() {
  group('感恩节当天免费登录', () {
    test('当天登录奖励预检只声明本档item物品，排除货币及其他袋', () {
      final f = Fixture();
      (f.tables['LandingRewardOther'] as Map)['1'] = {
        'id': 1,
        'activityId': 2088,
        'type': 'coin;item;feather;item',
        'subType': 'spirit;101005001,101005002;71001;101005002',
        'count': '10;1,1;1;1',
      };
      (f.tables['LandingRewardOther'] as Map)['2'] = {
        'id': 2,
        'activityId': 2088,
        'type': 'item',
        'subType': '101005003',
        'count': '1',
      };
      final rewards = const ThanksgivingLoginTask().info.bagRewards!;
      expect(rewards.kind, BagRewardsKind.itemsOf);
      expect(rewards.idsFor(f.daily), ['101005001', '101005002']);
      f.info['landingRewardOther'] = {
        'day': 1,
        'lastGetTime': f.now.millisecondsSinceEpoch,
      };
      expect(rewards.idsFor(f.daily), isEmpty);
    });
    test('活动关联和五档都动态读取，缺失或串期拒绝', () {
      final f = Fixture();
      expect(thanksgivingClaimState(f.daily).outcome.verdict, Verdict.pass);
      (f.tables['Common'] as Map)['1'] = {'landingRewardOther': 9999};
      expect(thanksgivingClaimState(f.daily).outcome.verdict, Verdict.unknown);
    });
    test('不完整五档不猜测', () {
      final f = Fixture();
      (f.tables['LandingRewardOther'] as Map).remove('5');
      expect(thanksgivingClaimState(f.daily).outcome.verdict, Verdict.unknown);
    });
    test('北京时间跨日，上一日23:59可领，当日00:00不重领', () {
      final f = Fixture()..now = DateTime.utc(2026, 12, 2, 16, 0, 1);
      f.info['landingRewardOther'] = {
        'day': 1,
        'lastGetTime': DateTime.utc(
          2026,
          12,
          2,
          15,
          59,
          59,
        ).millisecondsSinceEpoch,
      };
      expect(thanksgivingClaimState(f.daily).outcome.verdict, Verdict.pass);
      f.info['landingRewardOther'] = {
        'day': 1,
        'lastGetTime': DateTime.utc(2026, 12, 2, 16).millisecondsSinceEpoch,
      };
      expect(thanksgivingClaimState(f.daily).outcome.verdict, Verdict.done);
    });
    test('五档领满、未来时间、缺进度均不提交', () async {
      for (final data in [
        <String, Object?>{'day': 5, 'lastGetTime': 0},
        <String, Object?>{
          'day': 1,
          'lastGetTime': DateTime.utc(2026, 12, 4).millisecondsSinceEpoch,
        },
        null,
      ]) {
        final f = Fixture();
        f.info['landingRewardOther'] = data;
        await const ThanksgivingLoginTask().run(f.context);
        expect(f.count('getLandingRewardOther'), 0);
      }
    });
    test('过期和等级副本门槛阻止直接运行', () async {
      for (var i = 0; i < 3; i++) {
        final f = Fixture();
        if (i == 0) f.now = DateTime.utc(2026, 12, 8);
        if (i == 1) f.info['p1'] = {'level': 1};
        if (i == 2) f.info['dungeon'] = {};
        await const ThanksgivingLoginTask().run(f.context);
        expect(f.count('getLandingRewardOther'), 0);
      }
    });
    test('只提交空参数领取一天，不补领，并报告实际奖励', () async {
      final f = Fixture();
      final result = await const ThanksgivingLoginTask().run(f.context);
      expect(result.ok, isTrue, reason: result.message);
      expect(f.count('getLandingRewardOther'), 1);
      expect(
        f.requests
            .singleWhere((r) => r.route.endsWith('getLandingRewardOther'))
            .body,
        isEmpty,
      );
      expect(result.message, contains('第1天'));
    });
    test('余额未知不领；消耗、失败、回包标志不符、异常均失败且只提交一次', () async {
      final unknown = Fixture()..unknownWallet = true;
      expect(
        (await const ThanksgivingLoginTask().run(unknown.context)).ok,
        isFalse,
      );
      expect(unknown.count('getLandingRewardOther'), 0);
      for (var i = 0; i < 4; i++) {
        final f = Fixture()
          ..consume = i == 0
          ..reject = i == 1
          ..noFlag = i == 2
          ..timeout = i == 3;
        expect(
          (await const ThanksgivingLoginTask().run(f.context)).ok,
          isFalse,
        );
        expect(f.count('getLandingRewardOther'), 1);
      }
    });
    test('当天登录领取后余额变化不报成功', () async {
      final f = Fixture()
        ..changeWallet = true
        ..walletChangeAt = 2;
      expect((await const ThanksgivingLoginTask().run(f.context)).ok, isFalse);
      expect(f.count('getLandingRewardOther'), 1);
    });
  });
  group('遗迹四项日常领奖', () {
    test('遗迹奖励预检沿本期可领任务rewardId解析并去重', () {
      final f = Fixture();
      f.statuses[860046] = 1;
      f.statuses[860047] = 3;
      final table = f.tables['RelicTask'] as Map;
      for (var i = 0; i < 4; i++) {
        (table['${860045 + i}'] as Map)['rewardId'] = 92001 + i;
      }
      f.tables['Reward'] = {
        '92001': {
          'type': 'coin;item',
          'subType': 'spirit;101048055',
          'count': '10;3',
        },
        '92002': {'type': 'item', 'subType': '101005002', 'count': '1'},
        '92003': {'type': 'item', 'subType': '101005003', 'count': '1'},
        '92004': {
          'type': 'pet;item',
          'subType': '170111101;101048055,101005001',
          'count': '1;3,1',
        },
      };
      final rewards = const RelicTaskRewardTask().info.bagRewards!;
      expect(rewards.kind, BagRewardsKind.itemsOf);
      expect(rewards.idsFor(f.daily), ['101048055', '101005001']);
      f.statuses.updateAll((_, _) => 3);
      expect(rewards.idsFor(f.daily), isEmpty);
    });
    test('四态分别反映可领、前置未完、已全领、活动结束', () {
      final f = Fixture();
      final rule = RelicTaskRewardRule();
      final task = DailyTaskInfo.fromTaskInfo(const RelicTaskRewardTask().info);
      expect(rule.gate(f.daily, task).verdict, Verdict.pass);
      f.statuses.updateAll((_, _) => 1);
      expect(rule.gate(f.daily, task).verdict, Verdict.pending);
      f.statuses.updateAll((_, _) => 3);
      expect(rule.gate(f.daily, task).verdict, Verdict.done);
      f.now = DateTime.utc(2026, 12, 8);
      expect(rule.gate(f.daily, task).verdict, Verdict.block);
    });
    test('只领当前活动status2，不接取、不补打、不寻宝', () async {
      final f = Fixture();
      f.statuses[860046] = 1;
      f.statuses[860047] = 3;
      final result = await const RelicTaskRewardTask().run(f.context);
      expect(result.ok, isTrue, reason: result.message);
      expect(
        f.requests
            .where((r) => r.route.endsWith('commitQuest'))
            .map((r) => (r.body as Map)['qId']),
        [860045, 860048],
      );
      expect(
        f.requests.every(
          (r) => [
            'getQuestList',
            'getUserInfo',
            'commitQuest',
          ].any(r.route.endsWith),
        ),
        isTrue,
      );
    });
    test('本期任务必须四项且身份不重复', () async {
      final f = Fixture();
      (f.tables['RelicTask'] as Map).remove('860048');
      expect((await const RelicTaskRewardTask().run(f.context)).ok, isFalse);
      expect(f.count('commitQuest'), 0);
    });
    test('领取后余额变化停止后续提交', () async {
      final f = Fixture()..changeWallet = true;
      expect((await const RelicTaskRewardTask().run(f.context)).ok, isFalse);
      expect(f.count('commitQuest'), 1);
    });
    test('余额未知不提交遗迹领奖', () async {
      final f = Fixture()..unknownWallet = true;
      expect((await const RelicTaskRewardTask().run(f.context)).ok, isFalse);
      expect(f.count('commitQuest'), 0);
    });
    test('领取标志不变、消耗、拒绝及超时不重发也不继续下一项', () async {
      for (var i = 0; i < 4; i++) {
        final f = Fixture()
          ..noFlag = i == 0
          ..consume = i == 1
          ..reject = i == 2
          ..timeout = i == 3;
        expect((await const RelicTaskRewardTask().run(f.context)).ok, isFalse);
        expect(f.count('commitQuest'), 1);
      }
    });
  });
}
