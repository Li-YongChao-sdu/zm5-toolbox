import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/core/clock.dart';
import 'package:zm5/core/logger.dart';
import 'package:zm5/data/repos.dart';
import 'package:zm5/data/store.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/game/session.dart';
import 'package:zm5/protocol/codec.dart' show Msg;
import 'package:zm5/services/session_registry.dart';
import 'package:zm5/services/time_energy.dart';

/// 时光能量服务 —— 守卫（不发包）、四种 type 的路由 / body、回包核验（停止）、
/// 兑换成功后的本地镜像增量（P0 同构 / P4 单点收口）。

/// 假会话：记录每次 request 的 (route, body)，按 route 返回预设回包。
class _FakeSession implements GameSession {
  _FakeSession({this.responses = const <String, Object?>{}});

  final Map<String, Object?> responses;
  final List<(String, Object?)> sent = <(String, Object?)>[];

  @override
  Object? authBody = const {
    'code': 200,
    'user': {'uid': 1, 'name': '号', 'recordCount': 1, 'records': []},
  };

  @override
  Future<Object?> request(String route, Object? body,
      {Duration timeout = const Duration(seconds: 20),
      bool skipSecondPassword = false}) async {
    sent.add((route, body));
    return responses[route] ?? const <String, Object?>{'code': 200};
  }

  @override
  Future<Object?> entry({int index = 0}) async =>
      const <String, Object?>{'code': 200, 'info': <String, Object?>{}};

  @override
  Future<void> close() async {}

  @override
  bool get isClosed => false;

  @override
  Stream<String> get closed => const Stream<String>.empty();

  @override
  Stream<Msg> get pushes => const Stream<Msg>.empty();

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('假会话不碰成员');
}

/// `TimeEnergy` / `Common` / `DungeonTreasureShare` 固定表（对齐内置 baseline）。
Object? fakeTables(String name) => switch (name) {
      'TimeEnergy' => const <String, Object?>{
          '1': {
            'id': 1,
            'type': 0,
            'name': '挑战福星',
            'dungeonId': '200101',
            'weekChangeNum': 6,
            'consume_count': 2,
            'order': 1,
          },
          '2': {
            'id': 2,
            'type': 0,
            'name': '神兽森林',
            'dungeonId': '300101;300102',
            'weekChangeNum': 12,
            'consume_count': 1,
            'order': 4,
          },
          '6': {
            'id': 6,
            'type': 1,
            'name': '藏宝洞',
            'dungeonId': '-1',
            'weekChangeNum': 15,
            'consume_count': 1,
            'order': 7,
          },
          '10': {
            'id': 10,
            'type': 2,
            'name': '镇妖塔',
            'dungeonId': '-1',
            'weekChangeNum': 3,
            'consume_count': 5,
            'order': 9,
          },
          '4': {
            'id': 4,
            'type': 4,
            'name': '噩梦关卡',
            'dungeonId': '-1',
            'weekChangeNum': 6,
            'consume_count': 3,
            'dungeonTreasureShareId': 1400200,
            'order': 5,
          },
        },
      'Common' => const <String, Object?>{
          '1': {
            'timeEnergyMax': 12,
            'cardChallengeMaxNum': 5,
            'demonTowerChallengeNumMax': 5,
          },
        },
      'DungeonTreasureShare' => const <String, Object?>{
          '1400200': {'id': 1400200, 'challengeNumMax': 2},
        },
      _ => const <String, Object?>{},
    };

/// 带 `showDungeonId` / `showLevel` 的表 —— 可见性过滤测试用。
/// `showDungeonId=-1` 恒可见；`268435455` 是本仓配置里官方 `-1` 的写法（同 kStarSentinel）。
Object? filterTables(String name) => switch (name) {
      'TimeEnergy' => const <String, Object?>{
          '1': {
            'id': 1,
            'type': 0,
            'name': '挑战福星',
            'dungeonId': '200101',
            'showDungeonId': -1,
            'showLevel': 1,
            'weekChangeNum': 6,
            'consume_count': 2,
            'order': 1,
          },
          '2': {
            'id': 2,
            'type': 0,
            'name': '神兽森林',
            'dungeonId': '300101',
            'showDungeonId': 6,
            'showLevel': 12,
            'weekChangeNum': 12,
            'consume_count': 1,
            'order': 4,
          },
          '3': {
            'id': 3,
            'type': 0,
            'name': '九宫玄塔',
            'dungeonId': '100011',
            'showDungeonId': 3,
            'showLevel': 10,
            'weekChangeNum': 9,
            'consume_count': 1,
            'order': 3,
          },
          '4': {
            'id': 4,
            'type': 4,
            'name': '噩梦关卡',
            'dungeonId': '-1',
            'showDungeonId': 12,
            'showLevel': 1,
            'weekChangeNum': 6,
            'consume_count': 3,
            'dungeonTreasureShareId': 1400200,
            'order': 5,
          },
          '5': {
            'id': 5,
            'type': 0,
            'name': '哨兵项',
            'dungeonId': '400101',
            'showDungeonId': 268435455,
            'showLevel': 5,
            'weekChangeNum': 3,
            'consume_count': 5,
            'order': 9,
          },
        },
      'Common' => const <String, Object?>{
          '1': {'timeEnergyMax': 12, 'cardChallengeMaxNum': 5},
        },
      _ => const <String, Object?>{},
    };

class _Env {
  _Env(this.svc, this.registry, this.repos, this.fake, this.log);

  final TimeEnergyService svc;
  final SessionRegistry registry;
  final JsonRepos repos;
  final _FakeSession fake;
  final Logger log;
}

void main() {
  late Directory tmp;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('zm5_timeenergy');
  });

  tearDown(() {
    try {
      tmp.deleteSync(recursive: true);
    } on Object {
      /* Windows 偶发占用 */
    }
  });

  Future<_Env> build({
    Map<String, Object?> responses = const {},
    bool online = true,
    Object? Function(String)? tables,
  }) async {
    final store = JsonStore('${tmp.path}${Platform.pathSeparator}store.json');
    await store.load();
    final log = Logger()..minLevel = LogLevel.debug;
    final repos = JsonRepos(store);
    final fake = _FakeSession(responses: responses);
    final registry = SessionRegistry(
      connector: (Account a, {bool freshLogin = false}) async => fake,
      log: log,
    );
    final acc = Account(
      id: 'acc1',
      label: '主号',
      username: 'u',
      password: 'p',
      uid: 1,
      token: '1|u|名|1|s',
      slots: [SlotInfo(index: 0, status: 1)],
    );
    await repos.putAccount(acc);
    if (online) await registry.login(acc);
    final svc = TimeEnergyService(
      registry: registry,
      repos: repos,
      tables: tables ?? fakeTables,
      log: log,
      clock: const SystemClock(),
    );
    return _Env(svc, registry, repos, fake, log);
  }

  /// 进入档（整档镜像）。
  void enter(_Env env, Map<String, Object?> info) {
    env.registry.saveState('acc1').enter(0, <String, Object?>{'info': info});
  }

  Map<String, Object?> infoWith({
    int energy = 10,
    Map<String, Object?>? dungeon,
    Map<String, Object?>? everyDay,
    Map<String, Object?>? everyWeek,
    Map<String, Object?>? demonTower,
    Map<String, Object?>? dungeonTreasure,
  }) =>
      <String, Object?>{
        'energy': energy,
        'dungeon': ?dungeon,
        'everyDaySetting': ?everyDay,
        'everyWeekSetting': ?everyWeek,
        'demonTower': ?demonTower,
        'dungeonTreasure': ?dungeonTreasure,
      };

  Map<String, Object?> bodyOf(_FakeSession f, [int i = 0]) =>
      Map<String, Object?>.from(f.sent[i].$2! as Map);

  group('守卫：不发包', () {
    test('能量不足 → 不发包', () async {
      final env = await build();
      enter(
          env,
          infoWith(
              energy: 0, dungeon: {'300101': {'id': 300101, 'dailyCount': 1}}));
      final r = await env.svc.exchange('acc1', slotIndex: 0, energyId: 2);
      expect(r.ok, isFalse);
      expect(r.message, contains('能量不足'));
      expect(env.fake.sent, isEmpty);
    });

    test('周额度用尽 → 不发包', () async {
      final env = await build();
      enter(
          env,
          infoWith(
              energy: 10,
              everyWeek: {'timeEnergy': {'2': 12}},
              dungeon: {'300101': {'id': 300101, 'dailyCount': 1}}));
      final r = await env.svc.exchange('acc1', slotIndex: 0, energyId: 2);
      expect(r.ok, isFalse);
      expect(r.message, contains('周额度'));
      expect(env.fake.sent, isEmpty);
    });

    test('当前无需兑换（type=0 该组关卡今日无已用次数）→ 不发包', () async {
      final env = await build();
      enter(
          env,
          infoWith(
              energy: 10,
              dungeon: {
                '300101': {'id': 300101, 'dailyCount': 0},
                '300102': {'id': 300102, 'dailyCount': 0},
              }));
      final r = await env.svc.exchange('acc1', slotIndex: 0, energyId: 2);
      expect(r.ok, isFalse);
      expect(r.message, contains('停止'));
      expect(env.fake.sent, isEmpty);
    });

    test('未登录 → 提示「请先登录该账号」且不发包', () async {
      final env = await build(online: false);
      enter(
          env,
          infoWith(dungeon: {'300101': {'id': 300101, 'dailyCount': 1}}));
      final r = await env.svc.exchange('acc1', slotIndex: 0, energyId: 2);
      expect(r.ok, isFalse);
      expect(r.message, contains('请先登录'));
      expect(env.fake.sent, isEmpty);
    });
  });

  group('四种 type 的路由与 body', () {
    test('type=0 → copyBuyCountByEnergy，dungeonId 取「今天已有已用次数」的 mid',
        () async {
      final env = await build();
      enter(
          env,
          infoWith(
              energy: 10,
              dungeon: {
                '300101': {'id': 300101, 'dailyCount': 0},
                '300102': {'id': 300102, 'dailyCount': 3},
              }));
      final r = await env.svc.exchange('acc1', slotIndex: 0, energyId: 2);
      expect(r.ok, isTrue);
      expect(env.fake.sent.single.$1,
          'scene.activityHandler.copyBuyCountByEnergy');
      expect(bodyOf(env.fake), <String, Object?>{'energyId': 2, 'dungeonId': 300102});
    });

    test('type=1 → buyLandformChallengeCnt，body {energyId}', () async {
      final env = await build();
      enter(
          env,
          infoWith(
              energy: 10,
              everyDay: {'landformChallengeCnt': 2}));
      final r = await env.svc.exchange('acc1', slotIndex: 0, energyId: 6);
      expect(r.ok, isTrue);
      expect(env.fake.sent.single.$1,
          'scene.activityHandler.buyLandformChallengeCnt');
      expect(bodyOf(env.fake), <String, Object?>{'energyId': 6});
    });

    test('type=2 → buyDemonTowerCnt，body {energyId}', () async {
      final env = await build();
      enter(env, infoWith(energy: 10, demonTower: {'count': 3}));
      final r = await env.svc.exchange('acc1', slotIndex: 0, energyId: 10);
      expect(r.ok, isTrue);
      expect(env.fake.sent.single.$1, 'scene.activityHandler.buyDemonTowerCnt');
      expect(bodyOf(env.fake), <String, Object?>{'energyId': 10});
    });

    test('type=4 → buyDungeonTreasureCnt，body {energyId}', () async {
      final env = await build();
      enter(
          env,
          infoWith(energy: 10, dungeonTreasure: {
            '1400200': {'id': 1400200, 'remainCnt': 1},
          }));
      final r = await env.svc.exchange('acc1', slotIndex: 0, energyId: 4);
      expect(r.ok, isTrue);
      expect(env.fake.sent.single.$1,
          'scene.activityHandler.buyDungeonTreasureCnt');
      expect(bodyOf(env.fake), <String, Object?>{'energyId': 4});
    });
  });

  group('回包核验：非时光能量消耗 → 停止', () {
    test('consume 出现点券 → 不再发第 2 条并写日志', () async {
      final env = await build(responses: {
        'scene.activityHandler.copyBuyCountByEnergy': const <String, Object?>{
          'code': 200,
          'consume': [
            {'type': 'coin', 'subType': 'ticket', 'count': 5},
          ],
        },
      });
      enter(
          env,
          infoWith(
              energy: 10,
              dungeon: {'300101': {'id': 300101, 'dailyCount': 1}}));
      final r = await env.svc.exchange('acc1',
          slotIndex: 0, energyId: 2, times: 2);
      expect(r.ok, isFalse);
      expect(env.fake.sent.length, 1, reason: '只发了一条就停');
      expect(r.message, contains('非时光能量'));
      expect(
        env.log.recent().any((e) =>
            e.message.contains('非时光能量消耗') && e.tag == 'timeenergy'),
        isTrue,
        reason: '停止原因写进日志',
      );
    });

    test('非能量消耗 → 在应用响应之前停手：回包不落镜像（本地不变）', () async {
      final env = await build(responses: {
        'scene.activityHandler.copyBuyCountByEnergy': const <String, Object?>{
          'code': 200,
          'consume': [
            {'type': 'coin', 'subType': 'ticket', 'count': 5},
          ],
          // 故意带上会被 applyResponse 用的字段，验证「先核验、不应用」。
          'everyWeekSetting': {
            'timeEnergy': {'2': 9},
          },
          'dungeon': {'id': 300101, 'dailyCount': 7},
        },
      });
      enter(
          env,
          infoWith(
              energy: 10,
              dungeon: {'300101': {'id': 300101, 'dailyCount': 1}}));
      final r = await env.svc.exchange('acc1', slotIndex: 0, energyId: 2);
      expect(r.ok, isFalse);
      final info = env.registry.saveState('acc1').info!;
      expect(info['energy'], 10, reason: '回包未被应用，能量不变');
      final rec = (info['dungeon']! as Map)['300101']! as Map;
      expect(rec['dailyCount'], 1, reason: '回包 dungeon 未被应用');
      final te = ((info['everyWeekSetting'] as Map?)?['timeEnergy'] as Map?)?['2'];
      expect(te, isNull, reason: '回包 everyWeekSetting 未被应用');
    });

    test('consume 全是 coin/energy → 正常计数（times=2 连发）', () async {
      final env = await build(responses: {
        'scene.activityHandler.copyBuyCountByEnergy': const <String, Object?>{
          'code': 200,
          'consume': [
            {'type': 'coin', 'subType': 'energy', 'count': 1},
          ],
          'everyWeekSetting': {
            'timeEnergy': {'2': 3},
          },
        },
      });
      enter(
          env,
          infoWith(
              energy: 10,
              dungeon: {'300101': {'id': 300101, 'dailyCount': 1}}));
      final r = await env.svc.exchange('acc1',
          slotIndex: 0, energyId: 2, times: 2);
      expect(r.ok, isTrue);
      expect(r.done, 2);
      expect(env.fake.sent.length, 2);
    });
  });

  group('兑换成功后本地镜像增量（P4：靠回包，不重读整档）', () {
    test('consume 扣能量、everyWeekSetting 周已用、dungeon dailyCount 一并更新',
        () async {
      final env = await build(responses: {
        'scene.activityHandler.copyBuyCountByEnergy': const <String, Object?>{
          'code': 200,
          'consume': [
            {'type': 'coin', 'subType': 'energy', 'count': 1},
          ],
          'everyWeekSetting': {
            'timeEnergy': {'2': 3},
          },
          'dungeon': {'id': 300101, 'dailyCount': 2},
        },
      });
      enter(
          env,
          infoWith(
              energy: 10,
              everyWeek: {'timeEnergy': {'2': 2}},
              dungeon: {'300101': {'id': 300101, 'dailyCount': 1}}));
      final r = await env.svc.exchange('acc1', slotIndex: 0, energyId: 2);
      expect(r.ok, isTrue);

      final save = env.registry.saveState('acc1');
      expect(save.info!['energy'], 9, reason: 'consume 扣 1 点时光能量');
      final te = (save.info!['everyWeekSetting']! as Map)['timeEnergy']! as Map;
      expect(te['2'], 3, reason: '周已用 2→3（回包的 everyWeekSetting）');
      final rec = (save.info!['dungeon']! as Map)['300101']! as Map;
      expect(rec['dailyCount'], 2, reason: '该关 dailyCount 随回包更新');

      // 增量只进**镜像**（唯一权威源，UI 从它读）—— 不再投影回账号槽那份副本
      // （已删，2026-10-17 收口）。
      expect(env.registry.saveState('acc1').isIn(0), isTrue,
          reason: '在场档镜像仍是 UI 的读源');
      expect(save.info!['energy'], 9);
    });

    test('type=2 回包的 demonTower 合并进镜像（count 剩余次数）', () async {
      final env = await build(responses: {
        'scene.activityHandler.buyDemonTowerCnt': const <String, Object?>{
          'code': 200,
          'consume': [
            {'type': 'coin', 'subType': 'energy', 'count': 5},
          ],
          'demonTower': {'count': 4, 'cur': {'layer': 2}},
        },
      });
      enter(env, infoWith(energy: 10, demonTower: {'count': 3}));
      final r = await env.svc.exchange('acc1', slotIndex: 0, energyId: 10);
      expect(r.ok, isTrue);
      final dt = env.registry.saveState('acc1').info!['demonTower']! as Map;
      expect(dt['count'], 4, reason: '镇妖塔剩余次数随回包更新');
    });
  });

  group('board（面板数据）', () {
    test('给出余额、上限、每项的置灰原因（数据判据优先）', () async {
      final env = await build();
      enter(
          env,
          infoWith(
              energy: 6,
              dungeon: {
                '300101': {'id': 300101, 'dailyCount': 1},
                '300102': {'id': 300102, 'dailyCount': 0},
              },
              everyDay: {'landformChallengeCnt': 2},
              demonTower: {'count': 5},
              dungeonTreasure: {
                '1400200': {'id': 1400200, 'remainCnt': 2},
              }));
      final board = env.svc.board('acc1', slotIndex: 0)!;
      expect(board.energy, 6);
      expect(board.energyMax, 12);
      expect(board.online, isTrue);
      // 按 order 排序：1、2、4、6、10。
      expect(board.items.map((e) => e.energyId).toList(),
          <int>[1, 2, 4, 6, 10]);

      TimeEnergyItem of(int id) =>
          board.items.firstWhere((e) => e.energyId == id);
      expect(of(1).blockReason, '当前无需兑换', reason: '福星今日无已用次数');
      expect(of(2).canExchange, isTrue, reason: '有已用次数且能量够');
      expect(of(4).blockReason, '当前无需兑换', reason: '宝箱剩余 == 上限');
      expect(of(6).canExchange, isTrue, reason: '藏宝洞有已用（2/5）');
      expect(of(10).blockReason, '当前无需兑换', reason: '镇妖塔剩余 == 上限');
      expect(of(2).weeklyRemain, 12);
      expect(of(2).targetLabel, '关卡 300101 今日已用 1 次');
    });

    test('能量不足 → 置灰原因「能量不足」', () async {
      final env = await build();
      enter(
          env,
          infoWith(
              energy: 0, dungeon: {'300101': {'id': 300101, 'dailyCount': 1}}));
      final board = env.svc.board('acc1', slotIndex: 0)!;
      final of2 = board.items.firstWhere((e) => e.energyId == 2);
      expect(of2.canExchange, isFalse);
      expect(of2.blockReason, '能量不足');
    });

    test('未进档 → board 为 null', () async {
      final env = await build();
      expect(env.svc.board('acc1', slotIndex: 0), isNull);
    });
  });

  group('可见性过滤（官方 TimeEnergyView.as:80-86）', () {
    test('过滤前（全通关 + 满级）5 行；过滤后仅剩 3 行', () async {
      // 前：level 999 + 3/6/12 全通关 → 5 行全可见。
      final all = await build(tables: filterTables);
      enter(all, <String, Object?>{
        'energy': 10,
        'p1': {'level': 999},
        'dungeon': {
          '3': {'id': 3, 'passNum': 1},
          '6': {'id': 6, 'passNum': 1},
          '12': {'id': 12, 'passNum': 1},
        },
      });
      expect(all.svc.board('acc1', slotIndex: 0)!.items, hasLength(5));

      // 后：level 24 + 只通关 6 → 只剩 [1(-1)、2(6 通关)、5(哨兵)]。
      final some = await build(tables: filterTables);
      enter(some, <String, Object?>{
        'energy': 10,
        'p1': {'level': 24},
        'dungeon': {'6': {'id': 6, 'passNum': 1}},
      });
      final ids = some.svc
          .board('acc1', slotIndex: 0)!
          .items
          .map((e) => e.energyId)
          .toList();
      expect(ids, <int>[1, 2, 5]);
    });

    test('showDungeonId=-1 恒可见（无关卡也不隐藏）', () async {
      final env = await build(tables: filterTables);
      // level=1 无任何通关：只有 -1 的 1 号可见（哨兵项 5 被 showLevel=5 拦下）。
      enter(env, <String, Object?>{'energy': 10, 'p1': {'level': 1}});
      final ids = env.svc
          .board('acc1', slotIndex: 0)!
          .items
          .map((e) => e.energyId)
          .toList();
      expect(ids, <int>[1]);
    });

    test('等级刚好等于 showLevel → 可见；低 1 级 → 不可见', () async {
      final hit = await build(tables: filterTables);
      enter(hit, <String, Object?>{
        'energy': 10,
        'p1': {'level': 12},
        'dungeon': {'6': {'id': 6, 'passNum': 1}},
      });
      expect(
        hit.svc.board('acc1', slotIndex: 0)!.items.map((e) => e.energyId),
        contains(2),
        reason: 'level 12 == showLevel 12 → 可见',
      );

      final miss = await build(tables: filterTables);
      enter(miss, <String, Object?>{
        'energy': 10,
        'p1': {'level': 11},
        'dungeon': {'6': {'id': 6, 'passNum': 1}},
      });
      expect(
        miss.svc.board('acc1', slotIndex: 0)!.items.map((e) => e.energyId),
        isNot(contains(2)),
        reason: 'level 11 < showLevel 12 → 隐藏',
      );
    });
  });
}
