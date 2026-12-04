import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/core/logger.dart';
import 'package:zm5/domain/river_rob.dart';
import 'package:zm5/game/session.dart';
import 'package:zm5/services/save_state.dart';
import 'package:zm5/services/toolbox_session.dart';
import 'package:zm5/services/tongtian_river.dart';
import 'package:zm5/tasks/task.dart';

class Session implements GameSession {
  @override
  int get uid => 1;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class Save implements SaveState {
  @override
  final Map<String, Object?> info = {
    'p1': {'level': 50, 'fightPower': 1000},
    'tongtianRiver': <String, Object?>{},
    'everyDaySetting': <String, Object?>{
      'resetTime': 100,
      'tongtianRiverRobNum': 0,
    },
    'bag': {
      'item': {
        '101042005': {'id': '101042005', 'count': 0},
      },
    },
  };
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class Fixture {
  final save = Save();
  final calls = <(String, Map)>[];
  var now = 2000000;
  var stopped = false;
  var validActor = true;
  var used = 0;
  var robbed = 0;
  var ticket = 100;
  var count = 0;
  var starts = 1900000;
  var goodId = 1004;
  var rewardChanges = true;
  var quotaChanges = true;
  var beginTimeout = false;
  var endTimeout = false;
  var busyOnce = false;
  var wrongVoyage = false;
  var eventsValid = true;
  var consume = false;
  var emptyList = false;
  Map? pending;
  void Function()? afterBegin;
  void Function()? afterEnd;
  void Function()? onSleep;
  int get begins => calls.where((v) => v.$1.endsWith('beginAttack')).length;
  int get ends => calls.where((v) => v.$1.endsWith('endAttack')).length;
  Map ship() => {
    'uid': '2',
    'goodId': goodId,
    'startTime': starts,
    'endTime': 4000000,
    'userdata': {'name': '船主', 'level': 50, 'fightPower': 1000},
    'robEvents': List.filled(robbed, {}),
  };
  void sync() {
    (save.info['everyDaySetting'] as Map)['tongtianRiverRobNum'] = used;
    (((save.info['bag'] as Map)['item'] as Map)['101042005'] as Map)['count'] =
        count;
  }

  late final river = TongtianRiver(
    ToolboxSessionContext(
      session: Session(),
      save: save,
      bindingMatches: () => validActor,
      checkActor: () {
        if (!validActor) throw StateError('actor changed');
      },
      task: TaskContext(
        log: Logger(),
        shouldStop: () => stopped,
        tables: (name) => switch (name) {
          'TongtianRiver' => {
            '1': {'robLevelReward': '0,1;1,0.5;-1,1'},
          },
          'TongtianRiverEscortTarget' => {
            '1004': {'target_subType': '101042005'},
            '2004': {'target_subType': '101042006'},
          },
          _ => {},
        },
        onRequest: (route, body) async {
          calls.add((route, Map.of(body as Map)));
          if (route.endsWith('getUserInfo'))
            return {
              'code': 200,
              'user': {'ticket': ticket, 'yuanbao': 0},
            };
          if (route.endsWith('getEscortList'))
            return {
              'code': 200,
              'serverTime': now,
              'list': emptyList ? [] : [ship()],
            };
          if (route.endsWith('getRobEvent'))
            return {
              'code': 200,
              'event': eventsValid ? List.filled(robbed, {}) : 'bad',
            };
          if (route.endsWith('beginAttack')) {
            if (beginTimeout) throw StateError('timeout');
            if (busyOnce) {
              busyOnce = false;
              return {'code': 500, 'error': '正在交战中'};
            }
            afterBegin?.call();
            return {
              'code': 200,
              'escortData': {
                ...ship(),
                if (wrongVoyage) 'startTime': starts + 1,
              },
            };
          }
          if (route.endsWith('endAttack')) {
            if (endTimeout) throw StateError('timeout');
            if (quotaChanges) used++;
            if (rewardChanges) count++;
            robbed++;
            sync();
            afterEnd?.call();
            return {
              'code': 200,
              'give': [
                {'type': 'item', 'subType': 101042005, 'count': 1},
              ],
              'consume': consume
                  ? [
                      {'type': 'coin', 'count': 1},
                    ]
                  : [],
            };
          }
          throw StateError('unexpected $route');
        },
      ),
    ),
    refreshInfo: () async {
      sync();
    },
    readPending: () async => pending,
    writePending: (value) async {
      pending = value;
    },
    clock: () => now,
    sleep: (duration) async {
      now += duration.inMilliseconds;
      onSleep?.call();
    },
  );
  Future<String> run({
    int battles = 1,
    bool chain = true,
    int wait = 2,
    RiverCargo cargo = RiverCargo.any,
  }) => river.autoRob(
    RiverRobOptions(
      maxBattles: battles,
      chainTwice: chain,
      maxWaitSeconds: wait,
      battleWaitSeconds: 1,
      cargo: cargo,
    ),
  );
}

void main() {
  test('自动成功一局，严格扣1次且到账', () async {
    final f = Fixture();
    expect(await f.run(), contains('成功1次'));
    expect(f.begins, 1);
    expect(f.ends, 1);
    expect(f.used, 1);
    expect(f.pending, isNull);
  });
  test('原海舰连续抢两次，不先刷新其他船单', () async {
    final f = Fixture();
    expect(await f.run(battles: 2), contains('成功2次'));
    expect(f.begins, 2);
    expect(f.ends, 2);
    expect(f.calls.where((v) => v.$1.endsWith('getEscortList')).length, 1);
  });
  test('关闭连抢时同一航次只抢一次', () async {
    final f = Fixture();
    expect(await f.run(battles: 2, chain: false, wait: 5), contains('成功1次'));
    expect(f.begins, 1);
  });
  test('只用剩余免费次数，不额外开始下一局', () async {
    final f = Fixture()..used = 3;
    expect(await f.run(battles: 4), contains('成功1次'));
    expect(f.begins, 1);
    expect(f.used, 4);
  });
  test('今日次数用完不请求船单或开局', () async {
    final f = Fixture()..used = 4;
    expect(await f.run(), contains('次数已用尽'));
    expect(f.begins, 0);
    expect(f.calls.where((v) => v.$1.endsWith('getEscortList')), isEmpty);
  });
  test('首分钟等待解保，未解保前不提交挑战', () async {
    final f = Fixture()..starts = 1970000;
    expect(await f.run(wait: 40), contains('成功1次'));
    expect(f.now, greaterThanOrEqualTo(2031100));
    expect(f.begins, 1);
  });
  test('最长等待到时退出，不凭空开战', () async {
    final f = Fixture()..emptyList = true;
    expect(await f.run(wait: 3), contains('成功0次'));
    expect(f.now, 2003000);
    expect(f.begins, 0);
  });
  test('特定货物筛选不匹配时不开战', () async {
    final f = Fixture();
    expect(await f.run(cargo: RiverCargo.earth), contains('成功0次'));
    expect(f.begins, 0);
  });
  test('目标已被抢满两次则跳过', () async {
    final f = Fixture()..robbed = 2;
    await f.run();
    expect(f.begins, 0);
  });
  test('明确未入场的忙碌拒绝可稍后重新选择', () async {
    final f = Fixture()..busyOnce = true;
    expect(await f.run(wait: 4), contains('成功1次'));
    expect(f.begins, 2);
    expect(f.ends, 1);
  });
  for (final phase in ['begin', 'end']) {
    test('未知$phase结果不重发，并阻止后续自动和手动重复提交', () async {
      final f = Fixture()
        ..beginTimeout = phase == 'begin'
        ..endTimeout = phase == 'end';
      await expectLater(f.run(), throwsStateError);
      expect(f.pending, isNotNull);
      await expectLater(f.run(), throwsStateError);
      await expectLater(
        f.river.rob((
          name: '船主',
          tier: 4,
          level: 50,
          id: '2',
          start: f.starts,
        ), waitSeconds: 1),
        throwsStateError,
      );
      expect(f.begins, 1);
      expect(f.ends, phase == 'end' ? 1 : 0);
    });
  }
  test('入场回包变成新航次时不发送胜利结算', () async {
    final f = Fixture()..wrongVoyage = true;
    await expectLater(f.run(), throwsStateError);
    expect(f.ends, 0);
    expect(f.pending, isNotNull);
  });
  test('被抢记录格式异常时不开局', () async {
    final f = Fixture()..eventsValid = false;
    await expectLater(f.run(), throwsStateError);
    expect(f.begins, 0);
  });
  for (final mode in ['quota', 'reward', 'wallet', 'consume', 'day']) {
    test('异常$mode核查阻止下一局', () async {
      final f = Fixture();
      f.quotaChanges = mode != 'quota';
      f.rewardChanges = mode != 'reward';
      f.consume = mode == 'consume';
      if (mode == 'wallet') f.afterEnd = () => f.ticket--;
      if (mode == 'day')
        f.afterEnd = () =>
            (f.save.info['everyDaySetting'] as Map)['resetTime'] = 101;
      await expectLater(f.run(battles: 4), throwsStateError);
      expect(f.begins, 1);
      expect(f.ends, 1);
      expect(f.pending, isNotNull);
    });
  }
  test('已入场后停止仍结算本局，不再开下一局', () async {
    final f = Fixture();
    f.afterBegin = () => f.stopped = true;
    expect(await f.run(battles: 4), contains('已停止'));
    expect(f.begins, 1);
    expect(f.ends, 1);
  });
  test('切换存档后停止，不向新档提交胜利结算', () async {
    final f = Fixture();
    f.afterBegin = () => f.validActor = false;
    await expectLater(f.run(), throwsStateError);
    expect(f.ends, 0);
  });
  test('等待候选时停止，及时返回不再拉取船单', () async {
    final f = Fixture()..emptyList = true;
    f.onSleep = () => f.stopped = true;
    expect(await f.run(wait: 60), contains('已停止'));
    expect(f.now, lessThan(2001000));
    expect(f.begins, 0);
  });
  test('未确认记录只有次数与奖励同时核对后才解除', () async {
    final f = Fixture()
      ..used = 1
      ..count = 1;
    f.pending = {
      'uid': 1,
      'day': 100,
      'remaining': 4,
      'ticket': 100,
      'yuanbao': 0,
      'items': {'101042005': 0},
    };
    expect(await f.run(), contains('成功1次'));
    expect(f.used, 2);
  });
  test('资源异常标记不能自动解除', () async {
    final f = Fixture()
      ..used = 1
      ..count = 1;
    f.pending = {
      'phase': 'unsafe',
      'uid': 1,
      'day': 100,
      'remaining': 4,
      'ticket': 100,
      'yuanbao': 0,
      'items': {'101042005': 0},
    };
    await expectLater(f.run(), throwsStateError);
    expect(f.begins, 0);
  });
  test('抢船未确认记录重启保留，坏记录不当作无记录', () async {
    final directory = await Directory.systemTemp.createTemp('river-test-');
    addTearDown(() => directory.delete(recursive: true));
    final path = '${directory.path}/pending.json';
    await RiverRobJournal(path).write({'phase': 'begin_pending'});
    expect(await RiverRobJournal(path).read(), {'phase': 'begin_pending'});
    await RiverRobJournal(path).write(null);
    expect(await RiverRobJournal(path).read(), isNull);
    await File(path).writeAsString('bad');
    await expectLater(RiverRobJournal(path).read(), throwsFormatException);
  });
}
