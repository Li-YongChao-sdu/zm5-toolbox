import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/services/relic_treasure_run.dart';

class Fixture {
  int pages = 40;
  int current = 0;
  int ticket = 0;
  bool timeout = false;
  bool changedSlot = false;
  final progress = <String, Object?>{};
  Map? pending;
  final calls = <String>[];
  final waits = <Duration>[];
  Map info() => {
    'p1': {'level': 167},
    'dungeon': {
      '3': {'passNum': 1},
    },
    'relicTreasure': {'id': 7, 'curId': current, 'progress': progress},
    'bag': {
      'item': {
        '99': {'id': '99', 'count': pages},
      },
    },
  };
  Object? table(String name) => switch (name) {
    'FunctionOpen' => {
      '1': {
        'name': 'relicTreasure',
        'activityId': 7,
        'level': 20,
        'dungeonId': '3',
      },
    },
    'Common' => {
      '1': {'relicTreasureActivityId': 7},
    },
    'Activity' => {
      '7': {
        'id': 7,
        'name': '遗迹寻宝',
        'shelfTime': '2026/11/01 00:00:00',
        'underTime': '2026/12/20 23:59:59',
        'weekDay': '0;1;2;3;4;5;6',
      },
    },
    'RelicTreasure' => {
      '101': {
        'id': 101,
        'name': '主路1',
        'prevId': 0,
        'nextId': '112',
        'eventId': '5',
        'receiveNum': -1,
        'subType': 99,
        'count': 8,
      },
      '112': {
        'id': 112,
        'name': '主路噩梦',
        'prevId': 101,
        'nextId': '-1',
        'eventId': '4',
        'receiveNum': 1,
        'subType': 99,
        'count': 24,
      },
    },
    'RelicEvent' => {
      '5': {'name': '普通事件', 'successDropId': '1'},
      '4': {'name': '噩梦事件', 'successDropId': '1'},
    },
    'Drop' => {
      '1': {'itemId': '9'},
    },
    'Prop' => {
      '9': {'name': '测试奖励'},
    },
    _ => {},
  };
  late final run = RelicTreasureRun(
    uid: 42,
    send: (route, body) async {
      calls.add(route);
      if (route.endsWith('getUserInfo')) {
        return {
          'code': 200,
          'user': {'ticket': ticket, 'yuanbao': 10},
        };
      }
      if (timeout) throw StateError('timeout');
      if (route.endsWith('beginRelicTreasure')) {
        final id = (body as Map)['id'];
        pages -= id == 101 ? 8 : 24;
        return {'code': 200, 'eventId': id == 101 ? 5 : 4};
      }
      current =
          calls.lastWhere((s) => s.endsWith('beginRelicTreasure')).isNotEmpty &&
              pages == 32
          ? 101
          : 112;
      progress['$current'] = {'win': 1, 'rewardCnt': 1};
      return {
        'code': 200,
        'give': [
          {'type': 'item', 'subType': 9, 'count': 1},
        ],
      };
    },
    readInfo: () async => info(),
    table: table,
    now: () => DateTime.utc(2026, 12, 2),
    checkActor: () {
      if (changedSlot) throw StateError('切档');
    },
    shouldStop: () => false,
    readPending: () async => pending,
    writePending: (p) async {
      pending = p;
    },
    wait: (d) async {
      waits.add(d);
    },
  );
}

void main() {
  test('普通格查询与确认后仅开一次并核查残页', () async {
    final f = Fixture();
    final before = await f.run.query();
    expect(before.nodes, hasLength(2));
    expect(before.nodes.last.unlocked, isFalse);
    expect(
      await f.run.explore(nodeId: 101, expectedActivity: 7),
      contains('测试奖励'),
    );
    expect(f.pages, 32);
    expect(f.pending, isNull);
    expect(f.waits, isEmpty);
    expect(
      f.calls.where((s) => s.endsWith('beginRelicTreasure')),
      hasLength(1),
    );
  });
  test('特殊格等待10秒且只结算一次', () async {
    final f = Fixture();
    f.progress['101'] = {'win': 1, 'rewardCnt': 1};
    expect(
      await f.run.explore(nodeId: 112, expectedActivity: 7),
      contains('测试奖励'),
    );
    expect(f.waits, [const Duration(seconds: 10)]);
    expect(f.pages, 16);
    expect(f.calls.where((s) => s.endsWith('endRelicTreasure')), hasLength(1));
  });
  test('未解锁或残页不足禁止开局', () async {
    for (final low in [false, true]) {
      final f = Fixture();
      if (low) f.pages = 1;
      await expectLater(
        f.run.explore(nodeId: low ? 101 : 112, expectedActivity: 7),
        throwsStateError,
      );
      expect(f.calls.where((s) => s.endsWith('beginRelicTreasure')), isEmpty);
    }
  });
  test('未知结果保留记录且重进不补发', () async {
    final f = Fixture()..timeout = true;
    await expectLater(
      f.run.explore(nodeId: 101, expectedActivity: 7),
      throwsStateError,
    );
    expect(f.pending, isNotNull);
    f.timeout = false;
    await expectLater(
      f.run.explore(nodeId: 101, expectedActivity: 7),
      throwsStateError,
    );
    expect(
      f.calls.where((s) => s.endsWith('beginRelicTreasure')),
      hasLength(1),
    );
  });
  test('查询不能凭旧win和残页消耗清掉开局未确认', () async {
    final f = Fixture()
      ..pages = 32
      ..current = 101;
    f.progress['101'] = {'win': 1, 'rewardCnt': 1};
    f.pending = {
      'uid': 42,
      'activity': 7,
      'node': 101,
      'cost': 8,
      'pages': 40,
      'ticket': 0,
      'yuanbao': 10,
      'phase': 'begin_pending',
      'rewardCnt': 1,
    };
    expect((await f.run.query()).pending, isTrue);
  });
  test('换档或活动期次变化不提交挑战', () async {
    final f = Fixture()..changedSlot = true;
    await expectLater(
      f.run.explore(nodeId: 101, expectedActivity: 7),
      throwsStateError,
    );
    expect(f.calls, isEmpty);
    f.changedSlot = false;
    await expectLater(
      f.run.explore(nodeId: 101, expectedActivity: 8),
      throwsStateError,
    );
    expect(f.calls.where((s) => s.endsWith('beginRelicTreasure')), isEmpty);
  });
  test('缺失旧次数或未知阶段不能清除未确认记录', () async {
    for (final phase in ['begin_pending', 'unknown']) {
      final f = Fixture()
        ..pages = 32
        ..current = 101;
      f.progress['101'] = {'win': 1, 'rewardCnt': phase == 'unknown' ? 1 : 0};
      f.pending = {
        'uid': 42,
        'activity': 7,
        'node': 101,
        'cost': 8,
        'pages': 40,
        'ticket': 0,
        'yuanbao': 10,
        'phase': phase,
      };
      if (phase == 'unknown') f.pending!['rewardCnt'] = 0;
      expect((await f.run.query()).pending, isTrue);
    }
  });
}
