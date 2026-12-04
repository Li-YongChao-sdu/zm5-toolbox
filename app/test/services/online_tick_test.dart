import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/core/clock.dart';
import 'package:zm5/core/logger.dart';
import 'package:zm5/data/repos.dart';
import 'package:zm5/data/store.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/engine/events.dart';
import 'package:zm5/engine/gate.dart';
import 'package:zm5/game/session.dart';
import 'package:zm5/protocol/codec.dart' show Msg;
import 'package:zm5/services/account_service.dart';
import 'package:zm5/services/run_service.dart';
import 'package:zm5/services/session_registry.dart';
import 'package:zm5/services/snapshot_service.dart';

/// **60 秒在线心跳**（`RunService`）：只在「会话在线 + 已进档」时启停，退出登录 /
/// 断线即停；tick 与「回包有变更」共用**同一条**重算/重画通道（`runs.trace`）。
///
/// 用假 Timer（[timerFactory] 注入）—— 不真等 60 秒，也不留真 Timer。

class _FakeTimer implements Timer {
  _FakeTimer(this._cb);
  final void Function(Timer) _cb;
  bool _active = true;
  Duration firedWith = Duration.zero;

  @override
  bool get isActive => _active;

  @override
  int get tick => 0;

  @override
  void cancel() => _active = false;

  void fire() {
    if (_active) _cb(this);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _FakeSession implements GameSession {
  final StreamController<String> _closed = StreamController<String>.broadcast();
  bool _isClosed = false;

  @override
  Object? authBody = const {
    'code': 200,
    'user': {'uid': 1, 'name': '号'},
  };

  @override
  int slot = 0;

  @override
  bool get isClosed => _isClosed;

  @override
  Stream<String> get closed => _closed.stream;

  @override
  Stream<Msg> get pushes => const Stream<Msg>.empty();

  @override
  Future<Object?> entry({int index = 0}) async =>
      const <String, Object?>{'code': 200, 'info': <String, Object?>{}};

  @override
  Future<Object?> request(String route, Object? body,
          {Duration timeout = const Duration(seconds: 20),
          bool skipSecondPassword = false}) async =>
      const <String, Object?>{'code': 200};

  @override
  Future<void> close() async {
    if (_isClosed) return;
    _isClosed = true;
    if (!_closed.isClosed) _closed.add('本地关闭');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('假会话不碰成员');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('zm5_tick'));
  tearDown(() {
    try {
      tmp.deleteSync(recursive: true);
    } on Object {
      /* Windows 偶发占用 */
    }
  });

  Future<(RunService, SessionRegistry, JsonRepos, List<_FakeTimer>)> build() async {
    final store = JsonStore('${tmp.path}${Platform.pathSeparator}store.json');
    await store.load();
    final log = Logger()..minLevel = LogLevel.error;
    final repos = JsonRepos(store);
    final settings = SettingsRepo(store);
    final registry = SessionRegistry(
      connector: (Account a, {bool freshLogin = false}) async => _FakeSession(),
      log: log,
    );
    final timers = <_FakeTimer>[];
    final svc = RunService(
      repos: repos,
      settings: settings,
      accounts:
          AccountService(repos: repos, log: log, snapshots: SnapshotService()),
      snapshots: SnapshotService(),
      log: log,
      events: EngineEvents(),
      clock: const SystemClock(),
      guard: GuardRules.empty,
      registry: registry,
      timerFactory: (d, cb) {
        final t = _FakeTimer(cb);
        t.firedWith = d;
        timers.add(t);
        return t;
      },
    );
    return (svc, registry, repos, timers);
  }

  Account acc() => Account(
        id: 'A',
        label: '号A',
        username: 'u',
        password: 'p',
        uid: 1,
        token: '1|u|名|1|s',
        slots: [SlotInfo(index: 0, status: 1, roleName: '甲', roleLevel: 10)],
      );

  test('心跳只在「在线 + 已进档」时启停', () async {
    final (svc, registry, repos, timers) = await build();
    final a = acc();
    await repos.putAccount(a);

    // 只登录、没进档 → 没有可推导的进度，不起心跳。
    await registry.login(a);
    expect(svc.heartbeatActive, isFalse,
        reason: '在线但未进档 → 没有要按时间推进的东西，不该起心跳');
    expect(timers, isEmpty);

    // 进档（`enterSlot` 会 `repos.putAccount` → 触发同步检查）→ 起心跳。
    registry.saveState('A').enter(0,
        <String, Object?>{'code': 200, 'info': <String, Object?>{}});
    await repos.putAccount(a);
    expect(svc.heartbeatActive, isTrue);
    expect(timers, hasLength(1));
    expect(timers.single.firedWith, const Duration(minutes: 1),
        reason: '用户要求：一分钟一刷新');

    // 退出登录 → 停（且 cancel）。
    await registry.logout('A');
    expect(svc.heartbeatActive, isFalse);
    expect(timers.single.isActive, isFalse);

    await svc.dispose();
  });

  test('tick 与「手动重算」共用同一条 Listenable（runs.trace）', () async {
    final (svc, registry, repos, timers) = await build();
    final a = acc();
    await repos.putAccount(a);
    await registry.login(a);
    registry.saveState('A').enter(0,
        <String, Object?>{'code': 200, 'info': <String, Object?>{}});
    await repos.putAccount(a);
    expect(svc.heartbeatActive, isTrue);

    var n = 0;
    svc.trace.addListener(() => n++);

    timers.single.fire();
    expect(n, 1, reason: '心跳 tick → 通知页面按实时镜像重算六面');

    svc.pumpDailyView();
    expect(n, 2, reason: '回包变更也走同一条通道（不新增第二个 Listenable）');

    await svc.dispose();
  });

  test('dispose（应用退出）→ 心跳停', () async {
    final (svc, registry, repos, timers) = await build();
    final a = acc();
    await repos.putAccount(a);
    await registry.login(a);
    registry.saveState('A').enter(0,
        <String, Object?>{'code': 200, 'info': <String, Object?>{}});
    await repos.putAccount(a);
    expect(svc.heartbeatActive, isTrue);

    await svc.dispose();
    expect(svc.heartbeatActive, isFalse);
    expect(timers.single.isActive, isFalse);
  });

  test('ensureDailyViewHeartbeat：进档（不落盘）后手动确保一次即起 —— 补上旧的漏触发点', () async {
    final (svc, registry, repos, timers) = await build();
    final a = acc();
    await repos.putAccount(a);
    await registry.login(a);
    await pumpEventQueue(); // 让 online 事件送达 RunService（_onlineAccounts 记上）
    // 进档**不落盘**（`slot_ops.enterSlot` 只回填槽元数据、不 `putAccount`）→ 旧的
    // 触发点 `repos.changes` 不响，timer 起不来（=「提示只能靠重登刷新」）。
    registry.saveState('A').enter(
        0, <String, Object?>{'code': 200, 'info': <String, Object?>{}});
    expect(svc.heartbeatActive, isFalse,
        reason: '进档本身不触发 refresh —— 这正是旧写的洞');
    // 组合根在「存档一变」时调它（`bootstrap.MirrorRevisionNotifier`）。
    svc.ensureDailyViewHeartbeat();
    expect(svc.heartbeatActive, isTrue);
    expect(timers, hasLength(1));
    await svc.dispose();
  });
}
