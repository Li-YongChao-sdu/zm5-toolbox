import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/core/logger.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/domain/turkey_bounty.dart';
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/tasks/task.dart';
import 'package:zm5/tasks/turkey_bounty.dart';

void main() {
  Map<String, Object?> tables() => {
    'Common': {
      '1': {'dungeonActivityMax': 3, 'dungeonActivityMonsterIDs': '9'},
    },
    'ActivityCommon': {
      '1': {'catchChickId': 88, 'xiongShouId': 88},
    },
    'Activity': {
      '88': {
        'id': 88,
        'name': '感恩节-抓火鸡',
        'shelfTime': '2026/11/1-00:00:00',
        'underTime': '2026/12/31-23:59:59',
      },
    },
    'DungeonActivity': {
      '7': {
        'id': 7,
        'name': '普通关',
        'isDungeonActivity': 1,
        'monsterID': 9,
        'rolelevel': 20,
        'probability': 0.5,
      },
      '8': {
        'id': 8,
        'name': '后面的普通关',
        'isDungeonActivity': 1,
        'monsterID': 9,
        'rolelevel': 20,
        'probability': 0.5,
      },
      '300': {
        'id': 300,
        'name': '精英关',
        'isDungeonActivity': 1,
        'monsterID': 9,
        'rolelevel': 20,
        'probability': 1,
      },
    },
    'Dungeon': {
      '7': {'difficult': 0, 'dailyCountMax': -1},
      '8': {'difficult': 0, 'dailyCountMax': 2},
      '300': {'difficult': 1, 'dailyCountMax': 2},
    },
  };
  Map<String, Object?> info() => {
    'p1': {'level': 100},
    'dungeon': {
      '7': {'passNum': 1},
      '8': {'passNum': 1},
      '300': {'passNum': 1},
    },
    'everyDaySetting': <String, Object?>{},
  };
  TurkeyBountyState state(
    Map<String, Object?> t,
    Map<String, Object?> i, [
    DateTime? at,
  ]) => turkeyBountyState(
    tables: (name) => t[name],
    info: i,
    now: at ?? DateTime(2026, 12, 2),
  );

  test('只选免费普通主线，概率相同优先后面的关卡', () {
    final s = state(tables(), info());
    expect(s.reason, isNull);
    expect(s.remaining, 3);
    expect(s.stage?.mid, 8);
    expect(s.activityId, 88);
  });
  test('每日免费次数耗尽不再提供目标', () {
    final i = info();
    i['everyDaySetting'] = {'dungeonActivityCnt': 3};
    final s = state(tables(), i);
    expect(s.remaining, 0);
    expect(s.stage, isNull);
  });
  test('单关免费次数耗尽，回到另一普通关，不选择精英', () {
    final i = info();
    (i['dungeon'] as Map)['8'] = {'passNum': 1, 'dailyCount': 2};
    expect(state(tables(), i).stage?.mid, 7);
  });
  test('过期活动即使今日次数未使用也停止', () {
    expect(state(tables(), info(), DateTime(2027)).reason, '活动已结束');
  });
  test('缺配置、期次关联不一致或角色等级未知时不猜可执行', () {
    final t = tables();
    t.remove('Common');
    expect(state(t, info()).known, isFalse);
    final t2 = tables();
    t2['ActivityCommon'] = {
      '1': {'catchChickId': 88, 'xiongShouId': 77},
    };
    expect(state(t2, info()).known, isFalse);
    final i = info();
    i.remove('p1');
    expect(state(tables(), i).known, isFalse);
  });
  test('无已通关免费普通主线时不提供目标', () {
    final i = info();
    i['dungeon'] = {
      '300': {'passNum': 1},
    };
    expect(state(tables(), i).stage, isNull);
    expect(state(tables(), i).reason, '没有适用免费主线');
  });
  test('掉落仅包含当前活动怪，经验和其他怪不领取', () {
    expect(turkeyDropClaimable({'monsterId': 9, 'type': 'item'}, 9), isTrue);
    expect(turkeyDropClaimable({'monsterId': 9, 'type': 'exp'}, 9), isFalse);
    expect(
      turkeyDropClaimable({
        'monsterId': 9,
        'type': 'coin',
        'subType': 'exp',
      }, 9),
      isFalse,
    );
    expect(turkeyDropClaimable({'monsterId': 10, 'type': 'item'}, 9), isFalse);
    expect(turkeyDropClaimable(null, 9), isFalse);
  });

  Future<({TaskResult result, List<(String, Object?)> calls})> runTask({
    String mode = 'normal',
    int used = 0,
    int wanted = 1,
  }) async {
    final config = tables(), save = info();
    save.addAll({
      '_id': '42_r7',
      'uid': '42',
      'everyDaySetting': {'dungeonActivityCnt': used},
    });
    var ticket = 100, claimed = 0;
    final calls = <(String, Object?)>[];
    final ctx = TaskContext(
      daily: DailyContext(
        slot: SlotInfo(index: 0),
        serverTime: DateTime(2026, 12, 2),
        catalog: FunctionOpenCatalog(),
        questMap: const {},
        passedLevels: const {},
        monthCardData: null,
        liveness: 0,
        rawInfo: save,
        tables: (n) => config[n],
      ),
      log: Logger()..minLevel = LogLevel.error,
      tables: (n) => config[n],
      saveInfo: () => save,
      refreshSaveInfo: () async =>
          mode == 'mismatch' ? {...save, 'uid': '84'} : save,
      params: {'times': wanted, 'clearSec': 1},
      sleep: (_) async {},
      clock: () => 0,
      onRequest: (route, body) async {
        calls.add((route, body));
        final request = body is Map ? body : const {};
        if (route.endsWith('getUserInfo')) {
          return {
            'code': 200,
            'user': {'ticket': ticket, if (mode != 'badWallet') 'yuanbao': 7},
          };
        }
        if (route.endsWith('createSinglePlayerCopy')) {
          if (mode == 'timeout') throw TimeoutException('create');
          if (mode == 'denied') return {'code': 500, 'error': '免费次数不足'};
          if (mode == 'paid') {
            ticket--;
            return {
              'code': 200,
              'rnd': 1234,
              'consume': [
                {'type': 'coin', 'subType': 'ticket', 'count': 1},
              ],
            };
          }
          return {
            'code': 200,
            'rnd': 1234,
            'drops': [
              {
                'type': 'item',
                'monsterId': 10,
                'subType': '101005001',
                'count': 1,
                'dropIndex': 0,
              },
              if (mode != 'noTarget')
                {
                  'type': 'item',
                  'monsterId': 9,
                  'subType': '101098044',
                  'count': 1,
                  'dropIndex': 1,
                },
              {'type': 'exp', 'monsterId': 9, 'count': 10, 'dropIndex': 2},
            ],
          };
        }
        if (route.endsWith('syncDropInfo')) {
          if (mode == 'claimRejected') return {'code': 500, 'error': '领取拒绝'};
          claimed++;
          return {
            'code': 200,
            'give': [
              {'type': 'item', 'subType': '101098044', 'count': 1},
            ],
          };
        }
        if (route.endsWith('finishSingleCopy') && request['win'] == 1) {
          (save['everyDaySetting'] as Map)['dungeonActivityCnt'] =
              used + claimed;
        }
        return {'code': 200};
      },
    );
    return (result: await const TurkeyBountyTask().run(ctx), calls: calls);
  }

  test('默认一场，仅领取一次活动怪掉落，结算核对后完成', () async {
    final r = await runTask();
    expect(r.result.ok, isTrue, reason: r.result.message);
    expect(r.result.message, contains('完成 1 场'));
    expect(r.calls.where((c) => c.$1.endsWith('syncDropInfo')), hasLength(1));
    final creates = r.calls
        .where((c) => c.$1.endsWith('createSinglePlayerCopy'))
        .toList();
    expect(creates, hasLength(1));
    expect((creates.single.$2 as Map)['mid'], 8);
    expect((creates.single.$2 as Map)['costGem'], 0);
  });
  test('设置超过剩余免费次数时最多打剩余的一场', () async {
    final r = await runTask(used: 2, wanted: 99);
    expect(r.result.ok, isTrue, reason: r.result.message);
    expect(
      r.calls.where((c) => c.$1.endsWith('createSinglePlayerCopy')),
      hasLength(1),
    );
  });
  test('今日活动次数耗尽不发送任何请求', () async {
    final r = await runTask(used: 3, wanted: 3);
    expect(r.result.message, '今日次数已用尽');
    expect(r.calls, isEmpty);
  });
  test('没有活动怪时只退出，不领取其他怪也不继续下一场', () async {
    final r = await runTask(mode: 'noTarget', wanted: 3);
    expect(r.result.ok, isTrue, reason: r.result.message);
    expect(r.calls.where((c) => c.$1.endsWith('syncDropInfo')), isEmpty);
    final finishes = r.calls
        .where((c) => c.$1.endsWith('finishSingleCopy'))
        .toList();
    expect(finishes, hasLength(1));
    expect((finishes.single.$2 as Map)['win'], 0);
    expect(
      r.calls.where((c) => c.$1.endsWith('createSinglePlayerCopy')),
      hasLength(1),
    );
  });
  for (final mode in ['timeout', 'denied', 'paid']) {
    test('开局$mode停止且不结算或再开局', () async {
      final r = await runTask(mode: mode, wanted: 3);
      expect(r.result.ok, isFalse);
      expect(
        r.calls.where((c) => c.$1.endsWith('createSinglePlayerCopy')),
        hasLength(1),
      );
      expect(r.calls.where((c) => c.$1.endsWith('finishSingleCopy')), isEmpty);
      expect(r.calls.where((c) => c.$1.endsWith('syncDropInfo')), isEmpty);
    });
  }
  for (final mode in ['mismatch', 'badWallet']) {
    test('身份或余额$mode未就绪不进入副本', () async {
      final r = await runTask(mode: mode, wanted: 3);
      expect(r.result.ok, isFalse);
      expect(
        r.calls.where((c) => c.$1.endsWith('createSinglePlayerCopy')),
        isEmpty,
      );
    });
  }
  test('活动怪领取被拒时不继续第二场', () async {
    final r = await runTask(mode: 'claimRejected', wanted: 3);
    expect(r.result.ok, isFalse);
    expect(
      r.calls.where((c) => c.$1.endsWith('createSinglePlayerCopy')),
      hasLength(1),
    );
  });
}
