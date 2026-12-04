import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/core/logger.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/game/session.dart';
import 'package:zm5/protocol/codec.dart' show Msg;
import 'package:zm5/services/online_keepalive.dart';
import 'package:zm5/services/session_registry.dart';

/// 只需要「在线 / 不在线」的假会话（保活判据只认在线账号数）。
class _FakeSession implements GameSession {
  @override
  bool get isClosed => false;

  @override
  Stream<String> get closed => const Stream<String>.empty();

  @override
  Stream<Msg> get pushes => const Stream<Msg>.empty();

  @override
  Future<void> close() async {}

  @override
  void suspendKeepAlive() {}

  @override
  bool resumeKeepAlive() => true;

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('未实现的 GameSession 成员：$invocation');
}

void main() {
  Account acct(String id) => Account(id: id, label: id, username: id);

  late SessionRegistry reg;
  late List<bool> calls;
  late OnlineKeepAlive ka;

  setUp(() {
    reg = SessionRegistry(
      connector: (Account a, {bool freshLogin = false}) async => _FakeSession(),
      log: Logger()..minLevel = LogLevel.error,
    );
    calls = <bool>[];
    ka = OnlineKeepAlive(
      registry: reg,
      log: Logger()..minLevel = LogLevel.error,
      apply: (bool active) async {
        calls.add(active);
        return true;
      },
    );
  });

  tearDown(() async {
    await ka.dispose();
    await reg.closeAll();
  });

  test('有账号在线 → 起保活；全部退出登录 → 停', () async {
    ka.start();
    await pumpEventQueue();
    expect(calls, isEmpty, reason: '没有在线账号就不该起服务');

    await reg.login(acct('a1'));
    await pumpEventQueue();
    expect(calls, [true]);
    expect(ka.active, isTrue);

    // 第二个账号上线：服务已经在跑，不重复起。
    await reg.login(acct('a2'));
    await pumpEventQueue();
    expect(calls, [true]);

    // 还剩一个在线 → 不能停。
    await reg.logout('a1');
    await pumpEventQueue();
    expect(calls, [true]);

    await reg.logout('a2');
    await pumpEventQueue();
    expect(calls, [true, false], reason: '最后一个账号下线才停服务');
    expect(ka.active, isFalse);
  });

  test('开关关掉 → 立刻停；再打开 → 重新起（与是否有在线账号无关）', () async {
    ka.start();
    await reg.login(acct('a1'));
    await pumpEventQueue();
    expect(calls, [true]);

    ka.enabled = false;
    await ka.sync();
    expect(calls, [true, false]);

    ka.enabled = true;
    await ka.sync();
    expect(calls, [true, false, true]);
  });

  test('平台启动失败 → 不标记已启动，下次变化会重试', () async {
    var fail = true;
    ka = OnlineKeepAlive(
      registry: reg,
      log: Logger()..minLevel = LogLevel.error,
      apply: (bool active) async {
        calls.add(active);
        if (active && fail) return false;
        return true;
      },
    );
    ka.start();
    await reg.login(acct('a1'));
    await pumpEventQueue();
    expect(calls, [true]);
    expect(ka.active, isFalse, reason: '启动失败不能假装已启动');

    fail = false;
    await ka.sync();
    expect(calls, [true, true], reason: '下一次对账必须重试');
    expect(ka.active, isTrue);
  });
}
