import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/core/clock.dart';
import 'package:zm5/domain/multiplayer.dart';
import 'package:zm5/protocol/codec.dart';
import 'package:zm5/services/halo_solo_run.dart';
import 'package:zm5/services/save_state.dart';

class FakeBattle implements HaloBattle {
  FakeBattle(this.f);
  final Fixture f;
  bool closed = false;
  final calls = <(String, Map)>[];
  @override
  Future<Object?> request(String route, Map<String, Object?> body) async {
    calls.add((route, body));
    if (route.endsWith('battleExit')) {
      if (f.exitTimeout) throw TimeoutException('exit');
      if (!f.resultTimeout)
        f.push('onHaloResult', {'code': 200, 'score': f.resultScore});
    }
    if (route.endsWith('enter')) f.afterEnter?.call();
    return {'code': 200};
  }

  @override
  Future<void> close() async {
    closed = true;
  }
}

class Fixture {
  final stream = StreamController<Msg>.broadcast(sync: true);
  final calls = <(String, Map)>[];
  final notices = <(String, Map)>[];
  final records = <Map?>[];
  final logs = <String>[];
  int remaining = 2;
  int itemCount = 3;
  int ticket = 100;
  int dungeon = 1500101;
  int instanceDungeon = 1500101;
  int participants = 1;
  int power = 480000;
  int resultScore = 3000;
  int owner = 42;
  Object? instancePassword = 'local-test';
  Object instanceId = 'inst1';
  bool actor = true;
  bool stop = false;
  bool resultTimeout = false;
  bool exitTimeout = false;
  bool instanceTimeout = false;
  bool rewardTimeout = false;
  bool rewardCountChanges = true;
  bool rewardItemChanges = true;
  bool configReady = true;
  bool consume = false;
  bool failRecord = false;
  Map? pending;
  void Function()? afterEnter;
  void Function()? onResult;
  late final battle = FakeBattle(this);

  void push(String route, Map body) =>
      stream.add(Msg(type: 3, id: 0, route: route, body: body));
  Map info() => {
    'power': power,
    'halo': {'haloRewardCnt': remaining},
    'bag': {
      'item': {
        '101005001': {'id': '101005001', 'count': itemCount},
      },
    },
  };
  Future<Object?> send(String route, Object? body) async {
    calls.add((route, Map.of(body as Map)));
    if (route.endsWith('getDungeonId'))
      return {'code': 200, 'dungeonId': dungeon};
    if (route.endsWith('getUserInfo'))
      return {
        'code': 200,
        'user': {'ticket': ticket, 'yuanbao': 0},
      };
    if (route.endsWith('createWaitingRoom'))
      return {
        'code': 200,
        'room': {
          'roomId': 'room1',
          'players': [
            {'uid': owner},
          ],
        },
      };
    return {'code': 200};
  }

  void notify(String route, Map<String, Object?> body) {
    notices.add((route, body));
    if (route.endsWith('loadingProgress') && !instanceTimeout) {
      push('onCreateOnlineCopy', {
        'ip': '127.0.0.1',
        'port': 1000,
        'instId': instanceId,
        'password': instancePassword,
        'copyType': instanceDungeon,
        'cg': 'cg1',
        'playerInfos': [
          for (var n = 0; n < participants; n++)
            {'uid': owner + n, 'cg': 'current-cg'},
        ],
      });
    }
  }

  Future<Object?> reward(String route, Object? body) async {
    calls.add((route, Map.of(body as Map)));
    if (route.endsWith('getHaloReward')) {
      if (rewardTimeout) throw TimeoutException('claim');
      if (rewardCountChanges) remaining--;
      if (rewardItemChanges) itemCount++;
      return {
        'code': 200,
        'consume': consume
            ? [
                {'type': 'coin'},
              ]
            : [],
        'give': [
          {'type': 'item', 'subType': 101005001, 'count': 1},
        ],
      };
    }
    return {'code': 200};
  }

  late final run = HaloSoloRun(
    uid: 42,
    pushes: stream.stream,
    send: (route, body) => route.endsWith('getHaloReward')
        ? reward(route, body)
        : send(route, body),
    notify: notify,
    readInfo: () async {
      if (battle.calls.any((c) => c.$1.endsWith('battleExit'))) {
        onResult?.call();
        onResult = null;
      }
      return info();
    },
    table: (_) => configReady
        ? {
            '1500101': {'name': '十绝阵测试', 'powerMin2': 480000},
            '1500102': {'name': '备用关', 'powerMin2': 480000},
          }
        : {},
    checkActor: () {
      if (!actor) throw StateError('actor changed');
    },
    shouldStop: () => stop,
    connectBattle: (OnlineCopyInfo _) async => battle,
    readPending: () async => pending,
    writePending: (value) async {
      if (failRecord && value != null)
        throw FileSystemException('record failed');
      pending = value;
      records.add(value);
    },
    log: logs.add,
    itemName: (_) => '万能强化石',
    timeout: const Duration(milliseconds: 5),
  );
  int count(String suffix) => calls.where((c) => c.$1.endsWith(suffix)).length;
  Future<void> dispose() => stream.close();
}

void main() {
  test('服务端数字实例编号入场原样传递，不转为字符串', () async {
    final f = Fixture()..instanceId = 123456;
    addTearDown(f.dispose);
    expect(
      await f.run.run(score: 3000, expectedDungeon: 1500101),
      contains('领奖成功'),
    );
    expect(f.battle.calls.first.$2['instId'], 123456);
    expect(f.count('getHaloReward'), 1);
  });
  test('实例原始口令为null时入场原样传递，不改成空字符串', () async {
    final f = Fixture()..instancePassword = null;
    addTearDown(f.dispose);
    expect(
      await f.run.run(score: 3000, expectedDungeon: 1500101),
      contains('领奖成功'),
    );
    expect(f.battle.calls.first.$2['password'], isNull);
    expect(f.count('getHaloReward'), 1);
  });
  test('公开单人实例允许服务端下发空口令，仍核对关卡和本人座位', () async {
    final f = Fixture()..instancePassword = '';
    addTearDown(f.dispose);
    expect(
      await f.run.run(score: 3000, expectedDungeon: 1500101),
      contains('领奖成功'),
    );
    expect(f.battle.calls.first.$2['password'], '');
    expect(f.count('getHaloReward'), 1);
    expect(f.remaining, 1);
    expect(f.pending, isNull);
  });
  for (final score in haloSoloScores) {
    test('单人$score分仅一局且领奖一次，使用本实例cg', () async {
      final f = Fixture()..resultScore = score;
      addTearDown(f.dispose);
      expect(
        await f.run.run(score: score, expectedDungeon: 1500101),
        contains('领奖成功'),
      );
      expect(f.count('createWaitingRoom'), 1);
      expect(f.count('getHaloReward'), 1);
      expect(f.count('loadingProgress'), 0);
      expect(f.notices, hasLength(1));
      expect(f.notices.single.$1, 'room.waitingRoomHandler.loadingProgress');
      expect(f.notices.single.$2, {
        'roomId': 'room1',
        'percent': 100,
        'version': 1,
      });
      expect(f.remaining, 1);
      expect(f.battle.calls.first.$2['cg'], 'current-cg');
      expect(f.battle.calls.last.$2['data'], hasLength(score ~/ 1000));
      expect(f.battle.closed, isTrue);
      expect(f.count('exitWaitingRoom'), 1);
      expect(f.pending, isNull);
    });
  }
  test('拒绝其他分数，且不发查询', () async {
    final f = Fixture();
    addTearDown(f.dispose);
    await expectLater(
      f.run.run(score: 2000, expectedDungeon: 1500101),
      throwsArgumentError,
    );
    expect(f.calls, isEmpty);
  });
  test('无次数不建房不领奖', () async {
    final f = Fixture()..remaining = 0;
    addTearDown(f.dispose);
    expect(
      await f.run.run(score: 3000, expectedDungeon: 1500101),
      contains('已用尽'),
    );
    expect(f.count('createWaitingRoom'), 0);
  });
  test('战力不足不建房', () async {
    final f = Fixture()..power = 479999;
    addTearDown(f.dispose);
    expect(
      await f.run.run(score: 1000, expectedDungeon: 1500101),
      contains('战力不足'),
    );
    expect(f.count('createWaitingRoom'), 0);
  });
  test('配置缺失停止', () async {
    final f = Fixture()..configReady = false;
    addTearDown(f.dispose);
    await expectLater(
      f.run.run(score: 1000, expectedDungeon: 1500101),
      throwsStateError,
    );
    expect(f.count('createWaitingRoom'), 0);
  });
  test('查询后关卡变化停止', () async {
    final f = Fixture()..dungeon = 1500102;
    addTearDown(f.dispose);
    await expectLater(
      f.run.run(score: 1000, expectedDungeon: 1500101),
      throwsStateError,
    );
    expect(f.count('createWaitingRoom'), 0);
  });
  for (final mode in ['wrong', 'two', 'owner']) {
    test('拒绝不对应当前单人存档的战斗实例：$mode', () async {
      final f = Fixture();
      addTearDown(f.dispose);
      if (mode == 'wrong') f.instanceDungeon = 1500102;
      if (mode == 'two') f.participants = 2;
      if (mode == 'owner') f.owner = 43;
      await expectLater(
        f.run.run(score: 1000, expectedDungeon: 1500101),
        throwsStateError,
      );
      expect(f.battle.calls, isEmpty);
      expect(f.count('getHaloReward'), 0);
    });
  }
  test('实例超时只建房一次，并退房', () async {
    final f = Fixture()..instanceTimeout = true;
    addTearDown(f.dispose);
    await expectLater(
      f.run.run(score: 1000, expectedDungeon: 1500101),
      throwsA(isA<TimeoutException>()),
    );
    expect(f.count('createWaitingRoom'), 1);
    expect(f.count('exitWaitingRoom'), 1);
  });
  for (final mode in ['exit', 'result', 'claim']) {
    test('未知结果保留记录，后续运行不得重发：$mode', () async {
      final f = Fixture();
      addTearDown(f.dispose);
      f.exitTimeout = mode == 'exit';
      f.resultTimeout = mode == 'result';
      f.rewardTimeout = mode == 'claim';
      await expectLater(
        f.run.run(score: 3000, expectedDungeon: 1500101),
        throwsA(isA<TimeoutException>()),
      );
      expect(f.pending, isNotNull);
      await expectLater(
        f.run.run(score: 3000, expectedDungeon: 1500101),
        throwsStateError,
      );
      expect(f.count('createWaitingRoom'), 1);
      expect(f.count('getHaloReward'), mode == 'claim' ? 1 : 0);
      expect(f.battle.closed, isTrue);
    });
  }
  test('服务端分数不符不领奖', () async {
    final f = Fixture()..resultScore = 1000;
    addTearDown(f.dispose);
    await expectLater(
      f.run.run(score: 3000, expectedDungeon: 1500101),
      throwsStateError,
    );
    expect(f.count('getHaloReward'), 0);
    expect(f.pending, isNotNull);
  });
  for (final mode in ['count', 'items', 'consume']) {
    test('领奖核对异常不重发：$mode', () async {
      final f = Fixture();
      addTearDown(f.dispose);
      f.rewardCountChanges = mode != 'count';
      f.rewardItemChanges = mode != 'items';
      f.consume = mode == 'consume';
      await expectLater(
        f.run.run(score: 3000, expectedDungeon: 1500101),
        throwsStateError,
      );
      expect(f.count('getHaloReward'), 1);
      expect(f.pending, isNotNull);
    });
  }
  test('领奖前重新核对次数，已无次数不得提交领奖', () async {
    final f = Fixture();
    addTearDown(f.dispose);
    f.onResult = () => f.remaining = 0;
    await expectLater(
      f.run.run(score: 3000, expectedDungeon: 1500101),
      throwsStateError,
    );
    expect(f.count('getHaloReward'), 0);
  });
  test('切档后不结算、不向新档发送退房请求', () async {
    final f = Fixture();
    addTearDown(f.dispose);
    f.afterEnter = () => f.actor = false;
    await expectLater(
      f.run.run(score: 3000, expectedDungeon: 1500101),
      throwsStateError,
    );
    expect(f.battle.calls.length, 1);
    expect(f.count('getHaloReward'), 0);
    expect(f.count('exitWaitingRoom'), 0);
  });
  test('停止于入场前不建房', () async {
    final f = Fixture()..stop = true;
    addTearDown(f.dispose);
    expect(
      await f.run.run(score: 3000, expectedDungeon: 1500101),
      contains('已停止'),
    );
    expect(f.count('createWaitingRoom'), 0);
  });
  test('入场后停止仍收尾本局', () async {
    final f = Fixture();
    addTearDown(f.dispose);
    f.afterEnter = () => f.stop = true;
    expect(
      await f.run.run(score: 3000, expectedDungeon: 1500101),
      contains('领奖成功'),
    );
    expect(f.count('getHaloReward'), 1);
  });
  test('记录无法落盘时不提交结算', () async {
    final f = Fixture()..failRecord = true;
    addTearDown(f.dispose);
    await expectLater(
      f.run.run(score: 3000, expectedDungeon: 1500101),
      throwsA(isA<FileSystemException>()),
    );
    expect(f.battle.calls.length, 1);
  });
  test('本地未确认记录重建后仍保留，坏记录不得清空', () async {
    final dir = await Directory.systemTemp.createTemp('halo-test-');
    addTearDown(() => dir.delete(recursive: true));
    final path = '${dir.path}/pending.json';
    await HaloJournal(path).write({'phase': 'battle_pending'});
    expect(await HaloJournal(path).read(), {'phase': 'battle_pending'});
    await HaloJournal(path).write(null);
    expect(await HaloJournal(path).read(), isNull);
    await File(path).writeAsString('bad');
    await expectLater(HaloJournal(path).read(), throwsFormatException);
  });
  test('成功回包更新镜像，失败回包不动次数', () {
    final save = SaveState(FakeClock(DateTime(2026, 11, 26)));
    save.enter(0, {
      'code': 200,
      'info': {
        'halo': {'haloRewardCnt': 2},
      },
    });
    save.applyResponse('scene.copyHandler.getHaloReward', {
      'code': 200,
      'halo': {'haloRewardCnt': 1},
    });
    expect((save.info!['halo'] as Map)['haloRewardCnt'], 1);
    save.applyResponse('scene.copyHandler.getHaloReward', {
      'code': 500,
      'halo': {'haloRewardCnt': 0},
    });
    expect((save.info!['halo'] as Map)['haloRewardCnt'], 1);
  });
}
