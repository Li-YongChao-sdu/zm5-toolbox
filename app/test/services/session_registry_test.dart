import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/core/logger.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/game/session.dart';
import 'package:zm5/protocol/codec.dart' show Msg;
import 'package:zm5/services/save_state.dart';
import 'package:zm5/services/session_registry.dart';

/// 假会话：记录关闭次数，[closed] 流可手动触发断线（P5-Q2A 数据源）。
class _FakeSession implements GameSession {
  _FakeSession(this.id);

  final int id;
  final StreamController<String> _closed = StreamController<String>.broadcast();
  bool closedCalled = false;
  bool _isClosed = false;

  @override
  bool get isClosed => _isClosed || closedCalled;

  @override
  Stream<String> get closed => _closed.stream;

  /// 推送流（SessionRegistry 单点消费 → 存档镜像）。
  final StreamController<Msg> _pushes = StreamController<Msg>.broadcast();

  @override
  Stream<Msg> get pushes => _pushes.stream;

  /// 模拟服务端推送（`onQuestFinish` 等）。
  void push(Msg m) {
    if (!_pushes.isClosed) _pushes.add(m);
  }

  @override
  Future<void> close() async {
    closedCalled = true;
    if (!_closed.isClosed) _closed.add('本地关闭');
  }

  /// 模拟服务端断开（连接层 `_failAll` 的等价物）。
  void drop(String reason) {
    _isClosed = true;
    if (!_closed.isClosed) _closed.add(reason);
  }

  /// 回前台判活的结果：`false` = 连接已失效（让 registry 走一次恢复）。
  bool aliveOnResume = true;

  /// 是否被「切后台」挂起过判死看门狗。
  bool suspended = false;

  @override
  void suspendKeepAlive() => suspended = true;

  @override
  bool resumeKeepAlive() {
    suspended = false;
    return aliveOnResume;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('未实现的 GameSession 成员：$invocation');
}

void main() {
  group('SessionRegistry（P5 长连接的唯一在线权威源）', () {
    late List<_FakeSession> made;
    late List<(String, bool)> connectorCalls;
    late List<(String, int)> entered;
    late SessionRegistry reg;

    Account acct(String id) => Account(id: id, label: id, username: id);

    setUp(() {
      made = <_FakeSession>[];
      connectorCalls = <(String, bool)>[];
      entered = <(String, int)>[];
      reg = SessionRegistry(
        connector: (Account a, {bool freshLogin = false}) async {
          connectorCalls.add((a.id, freshLogin));
          final s = _FakeSession(made.length);
          made.add(s);
          return s;
        },
        // 「回到前台恢复」用的两件东西（组合根在 bootstrap 里注入同样的两个）。
        accountOf: acct,
        enterSlot: (Account a, int index, GameSession s, SaveState save) async =>
            entered.add((a.id, index)),
        log: Logger()..minLevel = LogLevel.error,
      );
    });

    tearDown(() async {
      await reg.closeAll();
    });

    test('login 后在线；同账号并发 login 共享同一条连接（顶号防护）', () async {
      final a = acct('a1');
      final f1 = reg.login(a);
      final f2 = reg.login(a); // 首次上线还在飞，第二次必须并进来
      expect(identical(f1, f2), isTrue);
      final s = await f1;
      expect(reg.isOnline('a1'), isTrue);
      expect(made, hasLength(1));
      expect(connectorCalls, hasLength(1));
      expect(s.isClosed, isFalse);
    });

    test('已在线再 login（非 fresh）直接复用，不再连', () async {
      final a = acct('a1');
      final s1 = await reg.login(a);
      final s2 = await reg.login(a);
      expect(identical(s1, s2), isTrue);
      expect(connectorCalls, hasLength(1));
    });

    test('镜像变更流：镜像改内容 → 收到该账号 id（P4：权威源一处发通知）', () async {
      final a = acct('a1');
      await reg.login(a);
      final got = <String>[];
      final sub = reg.mirrorChanges.listen(got.add);

      reg.saveState('a1').enter(0, <String, Object?>{'code': 200, 'info': {}});
      reg.saveState('a1').applyResponse('scene.foo.bar', <String, Object?>{
        'code': 200,
        'give': [
          {'type': 'coin', 'subType': 'energy', 'count': 1},
        ],
      });
      await Future<void>.delayed(Duration.zero);
      expect(got, ['a1', 'a1'], reason: '进档 + 回包有变更 → 各发一次');
      await sub.cancel();
    });

    test('会话存档镜像：随在线会话生灭（登录建、退出/断线清）', () async {
      final a = acct('a1');
      await reg.login(a);
      reg.saveState('a1').enter(0, {'code': 200, 'info': {}});
      expect(reg.saveState('a1').entered, isTrue);

      await reg.logout('a1');
      expect(reg.saveState('a1').entered, isFalse,
          reason: '退出登录 → 镜像清空（重登要重新进入档）');

      await reg.login(a);
      reg.saveState('a1').enter(0, {'code': 200, 'info': {}});
      (made.last).drop('服务端踢线');
      await Future<void>.delayed(Duration.zero);
      expect(reg.saveState('a1').entered, isFalse, reason: '断线 → 镜像清空');
    });

    test('推送单点消费：onQuestFinish → 存档镜像任务状态更新', () async {
      final a = acct('a1');
      await reg.login(a);
      final save = reg.saveState('a1')
        ..enter(0, {
          'code': 200,
          'info': {
            'quest': [
              {'id': 1, 'status': 1},
            ],
          },
        });
      made.last.push(const Msg(
        type: 4,
        id: 1,
        route: 'onQuestFinish',
        body: {'id': 1, 'status': 3},
      ));
      await Future<void>.delayed(Duration.zero);
      final q = (save.info!['quest'] as List).first as Map;
      expect(q['status'], 3, reason: '推送经 registry 进存档镜像（官方 SocketProxy）');
    });

    test('freshLogin（登录按钮）换新连接：旧的先关再连', () async {
      final a = acct('a1');
      final old = (await reg.login(a)) as _FakeSession;
      final neu = await reg.login(a, freshLogin: true);
      expect(identical(old, neu), isFalse);
      expect(old.closedCalled, isTrue);
      expect(connectorCalls, [( 'a1', false), ( 'a1', true)]);
      expect(reg.isOnline('a1'), isTrue);
      expect(made, hasLength(2));
    });

    test('断线（连接层 closed 事件）→ 状态如实回落并广播，不自动重连', () async {
      final a = acct('a1');
      final events = <RegistryEvent>[];
      final sub = reg.events.listen(events.add);
      final s = (await reg.login(a)) as _FakeSession;
      await pumpEventQueue();

      s.drop('心跳中断（120s 未收到服务端心跳）');
      await pumpEventQueue();

      expect(reg.isOnline('a1'), isFalse);
      expect(connectorCalls, hasLength(1)); // 不自动重连（P5-Q2A）
      expect(events.map((e) => e.online), [true, false]);
      expect(events.last.reason, contains('心跳中断'));
      await sub.cancel();
    });

    test('切后台挂起判死看门狗；回前台判活失败 → 恢复一次（重连 + 回原档）', () async {
      final a = acct('a1');
      final s = (await reg.login(a)) as _FakeSession;
      // 进档 2：恢复要能把这一档带回来。
      reg.saveState('a1').enter(2, <String, Object?>{'code': 200, 'info': {}});

      reg.onAppPaused();
      expect(s.suspended, isTrue, reason: '切后台必须挂起判死看门狗（否则解冻后欠账补爆）');

      s.aliveOnResume = false; // 连接已失效
      await reg.onAppResumed();
      await pumpEventQueue();

      expect(connectorCalls, hasLength(2), reason: '判死 → 只恢复一次（重连一次）');
      expect(connectorCalls.last.$2, isFalse,
          reason: '恢复复用旧 token（freshLogin=false），省掉一次 4399 请求');
      expect(entered, [('a1', 2)], reason: '只重连不进档 = 在线但"瞎了"，必须回原档');
      expect(reg.isOnline('a1'), isTrue);
    });

    test('回前台时在线表为空 → 不恢复已掉线的账号', () async {
      final a = acct('a1');
      final s = (await reg.login(a)) as _FakeSession;
      s.drop('网络断');
      await pumpEventQueue();
      expect(reg.isOnline('a1'), isFalse);
      expect(connectorCalls, hasLength(1));

      await reg.onAppResumed();
      await pumpEventQueue();

      expect(connectorCalls, hasLength(1),
          reason: '已掉线的账号不在在线表，回前台不重连（用户要求）');
      expect(entered, isEmpty);
    });

    test('切后台没判死（连接还活）→ 回前台什么都不做', () async {
      final a = acct('a1');
      final s = (await reg.login(a)) as _FakeSession;
      reg.onAppPaused();
      expect(s.suspended, isTrue);
      await reg.onAppResumed();
      await pumpEventQueue();
      expect(s.suspended, isFalse);
      expect(connectorCalls, hasLength(1), reason: '活着就不该重连');
      expect(entered, isEmpty);
    });

    test('logout 断开连接并广播；重复 logout 幂等', () async {
      final a = acct('a1');
      final events = <RegistryEvent>[];
      final sub = reg.events.listen(events.add);
      final s = (await reg.login(a)) as _FakeSession;
      await pumpEventQueue();

      await reg.logout('a1');
      await pumpEventQueue();
      expect(s.closedCalled, isTrue);
      expect(reg.isOnline('a1'), isFalse);

      await reg.logout('a1'); // 幂等：不抛
      await pumpEventQueue();
      expect(events.last.reason, contains('退出登录'));
      await sub.cancel();
    });

    test('login 失败（连接器抛错）→ 不入表、online=false、错误上抛', () async {
      final bad = SessionRegistry(
        connector: (Account a, {bool freshLogin = false}) async =>
            throw StateError('连不上'),
        log: Logger()..minLevel = LogLevel.error,
      );
      final a = acct('a2');
      await expectLater(bad.login(a), throwsStateError);
      expect(bad.isOnline('a2'), isFalse);
      await bad.closeAll();
    });

    test('并发 login 中失败一次，pending 清掉后可再试', () async {
      var fail = true;
      var calls = 0;
      final r = SessionRegistry(
        connector: (Account a, {bool freshLogin = false}) async {
          calls++;
          if (fail) throw StateError('first fail');
          return _FakeSession(99);
        },
        log: Logger()..minLevel = LogLevel.error,
      );
      final a = acct('a3');
      await expectLater(r.login(a), throwsStateError);
      fail = false;
      final s = await r.login(a);
      expect(calls, 2);
      expect(r.isOnline('a3'), isTrue);
      expect(s.isClosed, isFalse);
      await r.closeAll();
    });

    test('closeAll 关掉全部连接并清空（应用退出）', () async {
      final a1 = acct('a1');
      final a2 = acct('a2');
      final s1 = (await reg.login(a1)) as _FakeSession;
      final s2 = (await reg.login(a2)) as _FakeSession;
      await reg.closeAll();
      expect(s1.closedCalled, isTrue);
      expect(s2.closedCalled, isTrue);
      expect(reg.isOnline('a1'), isFalse);
      expect(reg.isOnline('a2'), isFalse);
    });
  });
}
