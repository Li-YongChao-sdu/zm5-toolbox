import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/bootstrap.dart';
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
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/services/run_service.dart';
import 'package:zm5/services/session_registry.dart';
import 'package:zm5/services/snapshot_service.dart';
import 'package:zm5/services/time_energy.dart';
import 'package:zm5/tasks/service/executability_engine.dart';
import 'package:zm5/ui/theme.dart';
import 'package:zm5/ui/widgets/bag_pane.dart';
import 'package:zm5/ui/widgets/time_energy_pane.dart';
import 'package:zm5/ui/widgets/zm5_button.dart';

/// 「时光能量」面板（背包页顶层 tab）：列表渲染 + 置灰行 + 空态 + 一键兑换反馈。

class _EphemeralStore extends JsonStore {
  _EphemeralStore(super.path);

  @override
  Future<void> save() async {}
}

class _FakeSession implements GameSession {
  @override
  Object? authBody = const {'code': 200, 'user': {'uid': 1, 'name': '号'}};

  @override
  Future<Object?> request(String route, Object? body,
          {Duration timeout = const Duration(seconds: 20),
          bool skipSecondPassword = false}) async =>
      const <String, Object?>{'code': 200};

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

/// 记录 `exchange` 调用的假服务（真服务需在线会话，测反馈路径更直接）。
class _RecordingService extends TimeEnergyService {
  _RecordingService({
    required super.registry,
    required super.repos,
    super.tables,
  });

  final List<int> calls = <int>[];

  @override
  Future<TimeEnergyResult> exchange(
    String accountId, {
    required int slotIndex,
    required int energyId,
    int times = 1,
  }) async {
    calls.add(energyId);
    return const TimeEnergyResult(ok: true, done: 1, message: '兑换成功');
  }
}

Object? fakeTables(String name) => switch (name) {
      'TimeEnergy' => const <String, Object?>{
          '2': {
            'id': 2,
            'type': 0,
            'name': '神兽森林',
            'dungeonId': '300101',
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
        },
      'Common' => const <String, Object?>{
          '1': {
            'timeEnergyMax': 12,
            'cardChallengeMaxNum': 5,
            'demonTowerChallengeNumMax': 5,
          },
        },
      _ => const <String, Object?>{},
    };

void main() {
  late Directory tmp;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('zm5_tepane');
  });

  tearDown(() {
    try {
      tmp.deleteSync(recursive: true);
    } on Object {
      /* Windows 偶发占用 */
    }
  });

  Future<AppRuntime> buildRuntime(
    WidgetTester tester, {
    required Map<String, Object?>? info,
  }) async {
    late AppRuntime rt;
    await tester.runAsync(() async {
      final store =
          _EphemeralStore('${tmp.path}${Platform.pathSeparator}store.json');
      await store.load();
      final log = Logger()..minLevel = LogLevel.error;
      final repos = JsonRepos(store);
      final settings = SettingsRepo(store);
      final events = EngineEvents();
      final accounts =
          AccountService(repos: repos, log: log, snapshots: SnapshotService());
      final registry = SessionRegistry(
        connector: (Account a, {bool freshLogin = false}) async => _FakeSession(),
        log: log,
      );
      final runs = RunService(
        repos: repos,
        settings: settings,
        accounts: accounts,
        snapshots: SnapshotService(),
        log: log,
        events: events,
        clock: const SystemClock(),
        guard: GuardRules.empty,
        registry: registry,
      );
      rt = AppRuntime(
        store: store,
        repos: repos,
        settings: settings,
        log: log,
        events: events,
        guard: GuardRules.empty,
        clock: const SystemClock(),
        accounts: accounts,
        snapshots: SnapshotService(),
        runs: runs,
        registry: registry,
        dataDir: tmp.path,
        functionOpenCatalog: FunctionOpenCatalog(),
        executabilityEngine: ExecutabilityEngine(FunctionOpenCatalog()),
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
      // 面板读**会话存档镜像**（存档的唯一权威源 §0.3）：整档喂进镜像，
      // 不再写 `SlotInfo.info` 副本（2026-10-17 收口）。
      if (info != null) {
        registry.saveState('acc1').enter(0, <String, Object?>{
          'code': 200,
          'info': info,
        });
      }
    });
    return rt;
  }

  Account accountOf(AppRuntime rt) => rt.repos.account('acc1')!;

  Future<void> pump(
    WidgetTester tester, {
    required AppRuntime rt,
    required Widget child,
    TimeEnergyService? svc,
  }) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          runtimeProvider.overrideWithValue(rt),
          if (svc != null) timeEnergyServiceProvider.overrideWithValue(svc),
        ],
        child: MaterialApp(theme: buildTheme(), home: Scaffold(body: child)),
      ),
    );
    await tester.pump(const Duration(milliseconds: 50));
  }

  Map<String, Object?> infoWith({
    int energy = 10,
    Map<String, Object?>? dungeon,
    Map<String, Object?>? everyDay,
  }) =>
      <String, Object?>{
        'energy': energy,
        'dungeon': ?dungeon,
        'everyDaySetting': ?everyDay,
      };

  testWidgets('背包页有顶层 tab「时光能量」，点开显示面板', (tester) async {
    final rt = await buildRuntime(
      tester,
      info: infoWith(dungeon: {'300101': {'id': 300101, 'dailyCount': 1}}),
    );
    final acc = accountOf(rt);
    final svc = _RecordingService(
      registry: rt.registry,
      repos: rt.repos,
      tables: fakeTables,
    );
    await pump(tester, rt: rt, svc: svc, child: BagPane(account: acc, slotIndex: 0));

    expect(find.widgetWithText(Tab, '时光能量'), findsOneWidget);
    await tester.tap(find.widgetWithText(Tab, '时光能量'));
    await tester.pumpAndSettle();
    expect(find.text('时光能量 10 / 12'), findsOneWidget);
    expect(find.text('神兽森林'), findsOneWidget);
  });

  testWidgets('列表渲染：可兑换行按钮可用、无需兑换行置灰并写原因', (tester) async {
    final rt = await buildRuntime(
      tester,
      info: infoWith(
        energy: 10,
        // type0 有已用次数 → 可兑换；type1 无已用 → 置灰「当前无需兑换」。
        dungeon: {'300101': {'id': 300101, 'dailyCount': 1}},
        everyDay: {'landformChallengeCnt': 0},
      ),
    );
    final acc = accountOf(rt);
    final svc = _RecordingService(
      registry: rt.registry,
      repos: rt.repos,
      tables: fakeTables,
    );
    await pump(
      tester,
      rt: rt,
      svc: svc,
      child: TimeEnergyPane(account: acc, slotIndex: 0),
    );

    expect(find.text('神兽森林'), findsOneWidget);
    expect(find.text('藏宝洞'), findsOneWidget);
    expect(find.textContaining('每次消耗 1'), findsNWidgets(2));

    final buy2 = tester.widget<Zm5Button>(
      find.byKey(const ValueKey<String>('time-energy-buy-2')),
    );
    expect(buy2.onPressed, isNotNull, reason: '神兽森林可兑换');

    final buy6 = tester.widget<Zm5Button>(
      find.byKey(const ValueKey<String>('time-energy-buy-6')),
    );
    expect(buy6.onPressed, isNull, reason: '藏宝洞今日无需兑换 → 置灰');
    expect(find.textContaining('当前无需兑换'), findsOneWidget);
  });

  testWidgets('存档未读取 → 空态', (tester) async {
    final rt = await buildRuntime(tester, info: null);
    final acc = accountOf(rt);
    final svc = _RecordingService(
      registry: rt.registry,
      repos: rt.repos,
      tables: fakeTables,
    );
    await pump(
      tester,
      rt: rt,
      svc: svc,
      child: TimeEnergyPane(account: acc, slotIndex: 0),
    );
    expect(find.textContaining('该存档未读取'), findsOneWidget);
    expect(find.byType(Zm5Button), findsNothing);
  });

  testWidgets('点「兑换」：调服务 + 顶部轻提示（无 SnackBar）', (tester) async {
    final rt = await buildRuntime(
      tester,
      info: infoWith(dungeon: {'300101': {'id': 300101, 'dailyCount': 1}}),
    );
    final acc = accountOf(rt);
    final svc = _RecordingService(
      registry: rt.registry,
      repos: rt.repos,
      tables: fakeTables,
    );
    await pump(
      tester,
      rt: rt,
      svc: svc,
      child: TimeEnergyPane(account: acc, slotIndex: 0),
    );

    await tester.tap(find.byKey(const ValueKey<String>('time-energy-buy-2')));
    await tester.pump();
    expect(svc.calls, <int>[2]);
    expect(find.text('兑换成功'), findsOneWidget, reason: '顶部轻提示');
    expect(find.byType(SnackBar), findsNothing, reason: '禁用底部浮层');
  });
}
