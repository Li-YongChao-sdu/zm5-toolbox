import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/core/clock.dart';
import 'package:zm5/core/logger.dart';
import 'package:zm5/data/repos.dart';
import 'package:zm5/data/store.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/game/session.dart';
import 'package:zm5/protocol/codec.dart' show Msg;
import 'package:zm5/services/bag_ops.dart';
import 'package:zm5/services/session_registry.dart';

/// 背包 / 仓库操作服务 —— 每个操作断言「正确路由 + 正确 body」，
/// 以及失败不伪造、未登录不发包（P0 同构 / P4 单点收口）。

/// 假会话：记录每次 request 的 (route, body)，按 route 返回预设回包。
class _FakeSession implements GameSession {
  _FakeSession({this.responses = const <String, Object?>{}});

  final Map<String, Object?> responses;
  final List<(String, Object?)> sent = <(String, Object?)>[];

  @override
  Object? authBody = const {
    'code': 200,
    'user': {
      'uid': 1,
      'name': '号',
      'recordCount': 1,
      'records': [
        {'index': 0, 'status': 1},
      ],
    },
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

class _Env {
  _Env(this.ops, this.registry, this.repos, this.fake);

  final BagOps ops;
  final SessionRegistry registry;
  final JsonRepos repos;
  final _FakeSession fake;
}

void main() {
  late Directory tmp;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('zm5_bagops');
  });

  tearDown(() {
    try {
      tmp.deleteSync(recursive: true);
    } on Object {
      /* Windows 偶发占用 */
    }
  });

  Future<_Env> build({Map<String, Object?> responses = const {}}) async {
    final store = JsonStore('${tmp.path}${Platform.pathSeparator}store.json');
    await store.load();
    final log = Logger()..minLevel = LogLevel.error;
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
    await registry.login(acc);
    final ops = BagOps(registry: registry, repos: repos, clock: const SystemClock());
    return _Env(ops, registry, repos, fake);
  }

  Map<String, Object?> bodyOf(_FakeSession f) =>
      Map<String, Object?>.from(f.sent.single.$2! as Map);

  group('出售（scene.itemHandler.sellObject，SellItemCmd.as:49-54）', () {
    test('item 类：id 取 9 位 subType（条目 id）', () async {
      final env = await build();
      final r = await env.ops.sell(
        'acc1',
        slot: 0,
        type: 'item',
        entry: const <String, Object?>{'id': 101001001, 'count': 5, 'entityId': 'e9'},
        count: 2,
      );
      expect(r.ok, isTrue);
      expect(env.fake.sent.single.$1, 'scene.itemHandler.sellObject');
      expect(bodyOf(env.fake), <String, Object?>{
        'count': 2,
        'type': 'item',
        'id': '101001001',
      });
    });

    test('装备类：id 取 entityId（不是 id）', () async {
      final env = await build();
      final r = await env.ops.sell(
        'acc1',
        slot: 0,
        type: 'equipment',
        entry: const <String, Object?>{'id': 301001001, 'entityId': 'E-77', 'count': 1},
      );
      expect(r.ok, isTrue);
      expect(bodyOf(env.fake), <String, Object?>{
        'count': 1,
        'type': 'equipment',
        'id': 'E-77',
      });
    });
  });

  group('批量出售 = 循环逐个 sellObject（官方批量 body 无法确认，不用）', () {
    test('两件 → 两条 sellObject，顺序与 id 取法正确', () async {
      final env = await build();
      final r = await env.ops.batchSell('acc1', slot: 0, items: [
        (type: 'item', entry: const {'id': 101001001, 'count': 3}, count: 3),
        (type: 'equipment', entry: const {'entityId': 'E-2', 'count': 1}, count: 1),
      ]);
      expect(r.ok, isTrue);
      expect(env.fake.sent.map((e) => e.$1).toList(),
          <String>['scene.itemHandler.sellObject', 'scene.itemHandler.sellObject']);
      expect((env.fake.sent[0].$2! as Map)['id'], '101001001');
      expect((env.fake.sent[1].$2! as Map)['id'], 'E-2');
    });
  });

  group('使用 / 批量使用', () {
    test('使用：scene.itemHandler.useItem {index, count, id}', () async {
      final env = await build();
      await env.ops.use('acc1', slot: 0, itemId: '101001001', count: 1, index: 2);
      expect(env.fake.sent.single.$1, 'scene.itemHandler.useItem');
      expect(bodyOf(env.fake), <String, Object?>{
        'index': 2,
        'count': 1,
        'id': '101001001',
      });
    });

    test('批量使用：scene.itemHandler.batchUseItem {id, count}', () async {
      final env = await build();
      await env.ops.batchUse('acc1', slot: 0, itemId: '101001001', count: 9);
      expect(env.fake.sent.single.$1, 'scene.itemHandler.batchUseItem');
      expect(bodyOf(env.fake), <String, Object?>{'id': '101001001', 'count': 9});
    });
  });

  group('锁定（scene.equipHandler.lock，Unify.as:2230 + BagMediator.as:88-91）', () {
    test('body = {entityId, type}', () async {
      final env = await build();
      await env.ops.lock('acc1',
          slot: 0,
          type: 'equipment',
          entry: const <String, Object?>{'entityId': 'E-1'});
      expect(env.fake.sent.single.$1, 'scene.equipHandler.lock');
      expect(bodyOf(env.fake), <String, Object?>{
        'entityId': 'E-1',
        'type': 'equipment',
      });
    });
  });

  group('仓库（WarehouseProxy.as:57-224）', () {
    test('存入仓库：bagToWarehouse {itemId, count}', () async {
      final env = await build();
      await env.ops.bagToWarehouse('acc1', slot: 0, itemId: '101001001', count: 3);
      expect(env.fake.sent.single.$1, 'scene.recordHandler.bagToWarehouse');
      expect(bodyOf(env.fake), <String, Object?>{'itemId': '101001001', 'count': 3});
    });

    test('取出仓库：warehouseToBag {itemId, count}', () async {
      final env = await build();
      await env.ops.warehouseToBag('acc1', slot: 0, itemId: '101001001', count: 1);
      expect(env.fake.sent.single.$1, 'scene.recordHandler.warehouseToBag');
    });

    test('一键同步：syncBagAndWarehouse {operateType}（1=入库 / 2=入包）', () async {
      final env = await build();
      await env.ops.syncBagAndWarehouse('acc1', slot: 0, operateType: 1);
      expect(env.fake.sent.single.$1, 'scene.recordHandler.syncBagAndWarehouse');
      expect(bodyOf(env.fake), <String, Object?>{'operateType': 1});
      await env.ops.syncBagAndWarehouse('acc1', slot: 0, operateType: 2);
      expect((env.fake.sent[1].$2! as Map)['operateType'], 2);
    });
  });

  group('超级仓库已删除（我们不提供这个功能，官方有）', () {
    test('BagOps 上不再有超级仓库路由常量 / 方法', () async {
      final env = await build();
      // 编译期就不该存在：这里只钉住「普通仓库那条还在」。
      expect(kBagToWarehouseRoute, 'scene.recordHandler.bagToWarehouse');
      expect(kWarehouseToBagRoute, 'scene.recordHandler.warehouseToBag');
      expect(env.ops.bagToWarehouse, isNotNull);
    });
  });

  group('失败文案（官方只读 error；没有才用中文码语义）', () {
    test('code=502 → 说清是二级密码、并指路去账号页解锁', () async {
      final env = await build(responses: {
        'scene.itemHandler.sellObject': const <String, Object?>{'code': 502},
      });
      final r = await env.ops.sell('acc1',
          slot: 0, type: 'item', entry: const {'id': '101001001'}, count: 1);
      expect(r.ok, isFalse);
      expect(r.message, contains('二级密码'));
      expect(r.message, contains('解锁'));
      expect(r.message, isNot(contains('code=502')),
          reason: '不该只甩一个光秃秃的 code');
    });

    test('优先读官方 error 字段（原来只读 message/msg → 读不到）', () async {
      final env = await build(responses: {
        'scene.itemHandler.sellObject':
            const <String, Object?>{'code': 500, 'error': '道具不足'},
      });
      final r = await env.ops.sell('acc1',
          slot: 0, type: 'item', entry: const {'id': '101001001'}, count: 1);
      expect(r.message, '道具不足');
    });

    test('code=201 → 说背包满、这件没领到', () async {
      final env = await build(responses: {
        'scene.itemHandler.sellObject': const <String, Object?>{'code': 201},
      });
      final r = await env.ops.sell('acc1',
          slot: 0, type: 'item', entry: const {'id': '101001001'}, count: 1);
      expect(r.message, contains('背包'));
      expect(r.message, contains('没领到'));
    });

    test('未知码：带 code + 下一步', () async {
      final env = await build(responses: {
        'scene.itemHandler.sellObject': const <String, Object?>{'code': 777},
      });
      final r = await env.ops.sell('acc1',
          slot: 0, type: 'item', entry: const {'id': '101001001'}, count: 1);
      expect(r.message, contains('777'));
      expect(r.message, contains('日志'));
    });
  });

  group('失败 / 未登录', () {
    test('失败回包（code != 200）→ 不 ok，且不动镜像', () async {
      final env = await build(responses: {
        'scene.itemHandler.sellObject':
            const <String, Object?>{'code': 500, 'message': '背包已满'},
      });
      final save = env.registry.saveState('acc1');
      save.enter(0, <String, Object?>{
        'info': <String, Object?>{
          'bag': <String, Object?>{
            'item': <String, Object?>{
              '101001001': <String, Object?>{
                'id': '101001001',
                'count': 5,
                'type': 'item',
              },
            },
          },
        },
      });
      final r = await env.ops.sell('acc1',
          slot: 0, type: 'item', entry: const {'id': '101001001'}, count: 1);
      expect(r.ok, isFalse);
      expect(r.message, contains('背包已满'));
      final item = (save.info!['bag']! as Map)['item']! as Map;
      expect((item['101001001']! as Map)['count'], 5, reason: '失败回包不动镜像');
    });
    test('未登录（无在线会话）→ 提示「请先登录该账号」且不发包', () async {
      final env = await build();
      final r = await env.ops.sell('nobody',
          slot: 0, type: 'item', entry: const {'id': '101001001'}, count: 1);
      expect(r.ok, isFalse);
      expect(r.message, contains('请先登录'));
      expect(env.fake.sent, isEmpty);
    });
  });

  group('P4：成功回包 → 镜像增量 → 投影回账号', () {
    test('出售回包的 consume 扣掉背包（增量只进镜像）', () async {
      final env = await build(responses: {
        'scene.itemHandler.sellObject': const <String, Object?>{
          'code': 200,
          'consume': [
            {'type': 'item', 'subType': '101001001', 'count': 1},
          ],
        },
      });
      final save = env.registry.saveState('acc1');
      save.enter(0, <String, Object?>{
        'info': <String, Object?>{
          'bag': <String, Object?>{
            'item': <String, Object?>{
              '101001001': <String, Object?>{
                'id': '101001001',
                'count': 3,
                'type': 'item',
              },
            },
          },
        },
      });
      final r = await env.ops.sell('acc1',
          slot: 0, type: 'item', entry: const {'id': '101001001'}, count: 1);
      expect(r.ok, isTrue);
      final item = (save.bag!['item']! as Map)['101001001']! as Map;
      expect(item['count'], 2, reason: '镜像增量即 UI 读源（不再投影回账号槽）');
    });
  });
}
