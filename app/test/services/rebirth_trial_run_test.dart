import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/core/clock.dart';
import 'package:zm5/services/rebirth_trial_run.dart';
import 'package:zm5/services/save_state.dart';

class Fixture {
  final calls = <(String, Map)>[];
  final logs = <String>[];
  Map tower = {
    'cur': 0,
    'score': 0,
    'actId': 2070,
    'index': 0,
    'reward': <String, int>{},
  };
  DateTime time = DateTime(2026, 10, 25);
  Map activity = {
    'id': 2070,
    'name': '轮回试炼-测试',
    'posName': '0;0;cyclicTrial',
    'shelfTime': '2026/10/1-00:00:00',
    'underTime': '2026/11/1-23:59:59',
    'showShelfTime': '2026/10/1-00:00:00',
    'showUnderTime': '2026/11/8-23:59:59',
    'weekDay': '0;1;2;3;4;5;6',
  };
  num p1 = 560000;
  num p2 = 0;
  int ticket = 100;
  bool stop = false;
  bool validActor = true;
  bool needReport = false;
  bool online = false;
  bool wrongDungeon = false;
  bool timeout = false;
  bool settleProgress = true;
  bool rewardProgress = true;
  bool consume = false;
  bool missingDungeon = false;
  void Function()? onWait;
  void Function(String)? beforeSend;

  Map clone(Map map) => jsonDecode(jsonEncode(map)) as Map;
  Object? table(String name) => switch (name) {
    'Activity' => {'2070': activity},
    'Dungeon' =>
      missingDungeon
          ? {}
          : {
              for (var layer = 1; layer <= 13; layer++)
                '${1800100 + layer}': {
                  'powerMin2': layer <= 10 ? 140000 : 560000,
                },
            },
    _ => null,
  };

  late final run = RebirthTrialRun(
    send: (route, body) async {
      calls.add((route, Map.of(body as Map)));
      beforeSend?.call(route);
      if (route.endsWith('getUserInfo')) {
        return {
          'code': 200,
          'user': {'ticket': ticket, 'yuanbao': 0},
        };
      }
      if (route.endsWith('getPower')) return {'code': 200, 'p1': p1, 'p2': p2};
      if (route.endsWith('openChallenge')) {
        if (timeout) throw StateError('timeout');
        return {
          'code': 200,
          'dungeonId': wrongDungeon ? 1800114 : 1800101 + (tower['cur'] as int),
          'needReport': needReport,
          'isOnline': online,
        };
      }
      if (route.endsWith('endChallenge')) {
        if (settleProgress) tower['cur'] = (tower['cur'] as int) + 1;
        for (final layer in rebirthRewardLayers) {
          if ((tower['cur'] as int) >= layer) {
            (tower['reward'] as Map).putIfAbsent('${1800100 + layer}', () => 1);
          }
        }
        return {
          'code': 200,
          'consume': consume
              ? [
                  {'type': 'coin'},
                ]
              : [],
          'rebirthTower': {
            ...clone(tower),
            'score': (tower['cur'] as int) * 10000,
          },
        };
      }
      if (route.endsWith('getReward')) {
        if (rewardProgress) (tower['reward'] as Map)['${body['id']}'] = 2;
        return {
          'code': 200,
          'give': [
            {'type': 'item', 'subType': 101005001, 'count': 1},
          ],
        };
      }
      throw StateError('unexpected route $route');
    },
    readInfo: () async => {'rebirthTower': clone(tower)},
    table: table,
    now: () => time,
    checkActor: () {
      if (!validActor) throw StateError('actor changed');
    },
    shouldStop: () => stop,
    log: logs.add,
    wait: (_) async {
      onWait?.call();
    },
  );
  List<(String, Map)> mutations() =>
      calls.where((r) => r.$1.contains('rebirthTowerHandler')).toList();
}

void main() {
  test('通关至13层，逐层开局结算，不开14层或自动领奖', () async {
    final f = Fixture();
    expect(
      await f.run.run(activityId: 2070, waitSeconds: 10),
      contains('第13层'),
    );
    expect(f.tower['cur'], 13);
    expect(f.mutations().length, 26);
    expect(f.calls.where((r) => r.$1.endsWith('getReward')), isEmpty);
    expect(
      f.run.status().then((s) => s.claimable),
      completion([3, 6, 9, 11, 13]),
    );
    expect(f.logs.last, contains('130000'));
  });

  test('战力14万只到10层，不能用2P补足1P战力', () async {
    final f = Fixture()
      ..p1 = 140000
      ..p2 = 9999999;
    expect(
      await f.run.run(activityId: 2070, waitSeconds: 10),
      contains('不足第11层'),
    );
    expect(f.tower['cur'], 10);
    expect(f.mutations().length, 20);
  });
  test('选择2P时只检测2P', () async {
    final f = Fixture()..p1 = 9999999;
    f.tower['index'] = 1;
    await f.run.run(activityId: 2070, waitSeconds: 10);
    expect(f.mutations(), isEmpty);
  });
  test('缺少战力配置不开局', () async {
    final f = Fixture()..missingDungeon = true;
    await expectLater(
      f.run.run(activityId: 2070, waitSeconds: 10),
      throwsStateError,
    );
    expect(f.mutations(), isEmpty);
  });
  test('过了挑战期仍可领取奖励，无需战力', () async {
    final f = Fixture()
      ..time = DateTime(2026, 11, 5)
      ..p1 = 0;
    f.tower.addAll({
      'cur': 13,
      'reward': {for (final n in rebirthRewardLayers) '${1800100 + n}': 1},
    });
    expect(await f.run.claim(activityId: 2070), contains('5档'));
    expect(f.mutations().map((r) => r.$2['id']), [
      1800103,
      1800106,
      1800109,
      1800111,
      1800113,
    ]);
    expect(f.calls.any((r) => r.$1.endsWith('getPower')), isFalse);
    expect(await f.run.claim(activityId: 2070), contains('暂无'));
    expect(f.mutations().length, 5);
  });
  test('只领已通关且可领的前13层奖励', () async {
    final f = Fixture();
    f.tower.addAll({
      'cur': 9,
      'reward': {'1800103': 2, '1800106': 1, '1800113': 1, '1800115': 1},
    });
    await f.run.claim(activityId: 2070);
    expect(f.mutations().map((r) => r.$2['id']), [1800106]);
  });
  test('领奖标志不变化只发一次', () async {
    final f = Fixture()..rewardProgress = false;
    f.tower.addAll({
      'cur': 6,
      'reward': {'1800103': 1, '1800106': 1},
    });
    await expectLater(f.run.claim(activityId: 2070), throwsStateError);
    expect(f.mutations().length, 1);
  });
  test('超过领奖期拒绝领奖', () async {
    final f = Fixture()..time = DateTime(2026, 11, 9);
    await expectLater(f.run.claim(activityId: 2070), throwsStateError);
    expect(f.mutations(), isEmpty);
  });
  test('挑战期结束不开局', () async {
    final f = Fixture()..time = DateTime(2026, 11, 5);
    await expectLater(
      f.run.run(activityId: 2070, waitSeconds: 10),
      throwsStateError,
    );
    expect(f.calls, isEmpty);
  });
  for (final date in ['', 'invalid']) {
    test('活动日期不可解析时不开局：$date', () async {
      final f = Fixture();
      f.activity['underTime'] = date;
      await expectLater(
        f.run.run(activityId: 2070, waitSeconds: 10),
        throwsStateError,
      );
      expect(f.mutations(), isEmpty);
    });
  }
  for (final mode in ['report', 'online', 'dungeon']) {
    test('录像、在线或错误关卡不提交结算：$mode', () async {
      final f = Fixture()
        ..needReport = mode == 'report'
        ..online = mode == 'online'
        ..wrongDungeon = mode == 'dungeon';
      await expectLater(
        f.run.run(activityId: 2070, waitSeconds: 10),
        throwsStateError,
      );
      expect(f.mutations().length, 1);
    });
  }
  test('开局超时不重试不结算', () async {
    final f = Fixture()..timeout = true;
    await expectLater(
      f.run.run(activityId: 2070, waitSeconds: 10),
      throwsStateError,
    );
    expect(f.mutations().length, 1);
  });
  test('未推进层数时停止', () async {
    final f = Fixture()..settleProgress = false;
    await expectLater(
      f.run.run(activityId: 2070, waitSeconds: 10),
      throwsStateError,
    );
    expect(f.mutations().length, 2);
  });
  test('非预期消耗不继续下一关', () async {
    final f = Fixture()..consume = true;
    await expectLater(
      f.run.run(activityId: 2070, waitSeconds: 10),
      throwsStateError,
    );
    expect(f.mutations().length, 2);
  });
  test('点券变化不继续下一关', () async {
    final f = Fixture();
    f.onWait = () => f.ticket--;
    await expectLater(
      f.run.run(activityId: 2070, waitSeconds: 10),
      throwsStateError,
    );
    expect(f.mutations().length, 2);
  });
  test('点击停止仍结算当前局，不开启下一局', () async {
    final f = Fixture();
    f.onWait = () => f.stop = true;
    expect(await f.run.run(activityId: 2070, waitSeconds: 10), contains('已停止'));
    expect(f.mutations().length, 2);
    expect(f.tower['cur'], 1);
  });
  test('切换存档后不能提交结算', () async {
    final f = Fixture();
    f.onWait = () => f.validActor = false;
    await expectLater(
      f.run.run(activityId: 2070, waitSeconds: 10),
      throwsStateError,
    );
    expect(f.mutations().length, 1);
  });
  test('确认后期次变更不发送变更请求', () async {
    final f = Fixture();
    await expectLater(
      f.run.run(activityId: 2037, waitSeconds: 10),
      throwsStateError,
    );
    expect(f.calls, isEmpty);
  });
  test('等待期间活动结束不提交结算', () async {
    final f = Fixture();
    f.onWait = () => f.time = DateTime(2026, 11, 2);
    await expectLater(
      f.run.run(activityId: 2070, waitSeconds: 10),
      throwsStateError,
    );
    expect(f.mutations().length, 1);
  });
  test('已经13层没有挑战请求', () async {
    final f = Fixture();
    f.tower['cur'] = 13;
    await f.run.run(activityId: 2070, waitSeconds: 10);
    expect(f.calls, isEmpty);
  });
  test('轮回回包统一更新镜像，失败回包不修改', () {
    final save = SaveState(FakeClock(DateTime(2026, 10, 25)));
    save.enter(0, {
      'code': 200,
      'info': {
        'rebirthTower': {'cur': 2},
      },
    });
    save.applyResponse('scene.rebirthTowerHandler.endChallenge', {
      'code': 200,
      'rebirthTower': {'cur': 3, 'score': 30000},
    });
    expect((save.info!['rebirthTower'] as Map)['cur'], 3);
    save.applyResponse('scene.rebirthTowerHandler.getReward', {
      'code': 500,
      'rebirthTower': {'cur': 0},
    });
    expect((save.info!['rebirthTower'] as Map)['cur'], 3);
  });
}
