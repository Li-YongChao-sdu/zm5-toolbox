import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/core/logger.dart';
import 'package:zm5/domain/elite_stone.dart';
import 'package:zm5/services/elite_stone_run.dart';
import 'package:zm5/tasks/task.dart';

class Fixture {
  int today = 3;
  int used = 0;
  int stones = 50;
  int trash = 7;
  bool charge = false;
  bool missingGain = false;
  bool timeout = false;
  bool stopped = false;
  bool stopDuringBattle = false;
  bool changeDay = false;
  bool changeWallet = false;
  bool locked = false;
  bool legacyRecords = false;
  int reset = 1000;
  int ticket = 100;
  final calls = <(String, Object?)>[];
  final props = {
    '101005001': {'isConsume': 0, 'isSell': 1, 'propType': 1005},
    '101000002': {'isConsume': 1, 'isSell': 1, 'propType': 1001},
  };
  Object? table(String name) => switch (name) {
    'Prop' => props,
    'Dungeon' => {
      '30010': {'dailyCountMax': 2, 'name': '精英碧玉径'},
    },
    'DungeonGrade' => {
      '30010': {'treasurePointTicket': '0;5', 'treasureItemNum': '0;1'},
    },
    _ => null,
  };
  Future<Map> info() async => {
    'everyDaySetting': {'eliteSweep': today, 'resetTime': reset},
    if (legacyRecords)
      'chapter': {
        'dungeon': [
          {'id': '30010', 'passNum': '1', 'dailyCount': '$used'},
        ],
      }
    else
      'dungeon': {
        '30010': {'passNum': 1, 'dailyCount': used},
      },
    'bag': {
      'itemBagMax': 10,
      'consumablesBagMax': 10,
      'item': {
        '101005001': {'id': 101005001, 'count': stones},
        '101000002': {
          'id': 101000002,
          'count': trash,
          'lock': locked ? '1' : 0,
        },
      },
    },
  };
  late final task = TaskContext(
    log: Logger(),
    tables: table,
    shouldStop: () => stopped,
    onRequest: (route, body) async {
      calls.add((route.split('.').last, body));
      switch (route.split('.').last) {
        case 'getUserInfo':
          return {
            'code': 200,
            'user': {'ticket': ticket, 'yuanbao': 10},
          };
        case 'createSinglePlayerCopy':
          if (timeout) throw StateError('timeout');
          used++;
          return {'code': 200, 'rnd': 12, 'drops': []};
        case 'finishSingleCopy':
          if (stopDuringBattle) stopped = true;
          return {'code': 200, 'give': []};
        case 'getCard':
          return {
            'code': 200,
            'items': [101005001],
          };
        case 'turnCard':
          if (changeDay) reset++;
          if (changeWallet) ticket--;
          today++;
          if (!missingGain) stones++;
          trash += 2;
          return {
            'code': 200,
            'give': [
              {'type': 'item', 'subType': 101005001, 'count': 1},
              {'type': 'item', 'subType': 101000002, 'count': 2},
            ],
            'consume': charge
                ? [
                    {'type': 'coin', 'subType': 'ticket', 'count': 1},
                  ]
                : [],
          };
        case 'sellObject':
          expect(body, {'type': 'item', 'id': '101000002', 'count': 2});
          trash -= 2;
          return {'code': 200};
      }
      throw StateError('Unexpected route $route');
    },
  );
  EliteStoneRun get runner => EliteStoneRun(
    task: task,
    readInfo: () async => jsonDecode(jsonEncode(await info())) as Map,
    checkActor: () {},
  );
  int count(String route) => calls.where((call) => call.$1 == route).length;
}

void main() {
  test('今日达到4停止，出售本轮新增奖励并保护原库存', () async {
    final f = Fixture();
    final result = await f.runner.run(waitSeconds: 0, maxRounds: 160);
    expect(result, contains('今日目标已完成'));
    expect(f.count('createSinglePlayerCopy'), 1);
    expect(f.count('turnCard'), 1);
    expect(f.count('syncDropInfo'), 0);
    expect(f.stones, 51);
    expect(f.trash, 7);
  });
  test('已有大量库存仍以当天计数为准', () async {
    final f = Fixture()..today = 0;
    await f.runner.run(waitSeconds: 0, maxRounds: 1);
    expect(f.count('createSinglePlayerCopy'), 1);
  });
  test('兼容旧存档chapter列表格式和字符串次数', () async {
    final f = Fixture()..legacyRecords = true;
    await f.runner.run(waitSeconds: 0, maxRounds: 160);
    expect(f.count('createSinglePlayerCopy'), 1);
    expect(f.today, 4);
    expect(f.trash, 7);
  });
  test('今日已经4个时不会开局', () async {
    final f = Fixture()..today = 4;
    await f.runner.run(waitSeconds: 0, maxRounds: 160);
    expect(f.count('createSinglePlayerCopy'), 0);
  });
  test('免费次数已耗尽时不会开局或换次数', () async {
    final f = Fixture()..used = 2;
    await f.runner.run(waitSeconds: 0, maxRounds: 160);
    expect(f.count('createSinglePlayerCopy'), 0);
  });
  for (final scenario in ['charge', 'missingGain', 'timeout']) {
    test('$scenario 后停止，不重复开局或出售', () async {
      final f = Fixture()
        ..charge = scenario == 'charge'
        ..missingGain = scenario == 'missingGain'
        ..timeout = scenario == 'timeout';
      await expectLater(
        f.runner.run(waitSeconds: 0, maxRounds: 160),
        throwsStateError,
      );
      expect(f.count('createSinglePlayerCopy'), 1);
      expect(f.count('sellObject'), 0);
    });
  }
  test('战斗中停止仍完成本轮翻牌，随后停止', () async {
    final f = Fixture()
      ..today = 0
      ..stopDuringBattle = true;
    await f.runner.run(waitSeconds: 0, maxRounds: 160);
    expect(f.count('turnCard'), 1);
    expect(f.count('createSinglePlayerCopy'), 1);
  });
  test('没有免费首张牌的关卡会被跳过', () async {
    final f = Fixture();
    Object? tables(String name) => name == 'DungeonGrade'
        ? {
            '30010': {'treasurePointTicket': '5', 'treasureItemNum': '0'},
          }
        : f.table(name);
    expect(
      selectEliteStoneStage(tables, passed: {30010: 1}, daily: {}),
      isNull,
    );
  });
  for (final scenario in ['day', 'wallet', 'locked']) {
    test('$scenario 异常后停止并保留待核对奖励', () async {
      final f = Fixture()
        ..changeDay = scenario == 'day'
        ..changeWallet = scenario == 'wallet'
        ..locked = scenario == 'locked';
      await expectLater(
        f.runner.run(waitSeconds: 0, maxRounds: 160),
        throwsStateError,
      );
      expect(f.count('createSinglePlayerCopy'), 1);
      expect(f.count('sellObject'), 0);
      expect(f.trash, 9);
    });
  }
}
