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
import 'package:zm5/services/account_service.dart';
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/services/run_service.dart';
import 'package:zm5/services/session_registry.dart';
import 'package:zm5/services/snapshot_service.dart';
import 'package:zm5/tasks/service/executability_engine.dart';
import 'package:zm5/ui/nav.dart';
import 'package:zm5/ui/pages/reminders_page.dart';
import 'package:zm5/ui/theme.dart';
import 'package:zm5/ui/widgets/reminders/reminder_registry.dart';

/// 提醒页：空状态、每条提醒的出现 / 不出现，以及窄屏（411×914）与宽屏都不溢出。
///
/// 数据只从**会话存档镜像**读 —— 测试里直接 `registry.saveState(id).enter(...)`
/// 写入整档镜像；配置表用 `remindersTableProvider` override 注入（生产读热表）。
void main() {
  late Directory tmp;

  setUp(() => tmp = Directory.systemTemp.createTempSync('zm5_reminders'));
  tearDown(() {
    try {
      tmp.deleteSync(recursive: true);
    } on Object {
      /* Windows 上偶发占用 */
    }
  });

  /// 判据用的固定表（与内置 baseline 同值）。
  final tables = <String, Object?>{
    'Common': {
      '1': {'timeEnergyMax': 12, 'demonTowerChallengeNumMax': 5},
    },
    'DungeonTreasureShare': {
      '1400100': {'challengeNumMax': 10},
    },
    'WorldBossHelper': {
      '1': {'challengeNumMax': 5},
    },
  };

  /// 养成周用的固定表：带上 `SpeedDevelop` 与各玩法的「每日恢复」。
  Map<String, Object?> growthTables({int frame = 4}) => <String, Object?>{
        'Common': {
          '1': {
            'timeEnergyMax': 12,
            'demonTowerChallengeNumDaily': 1,
            'demonTowerChallengeNumMax': 5,
          },
        },
        'DungeonTreasureShare': {
          '1400100': {'challengeNumDaily': 2, 'challengeNumMax': 10},
        },
        'WorldBossHelper': {
          '1': {'challengeNumDaily': 1, 'challengeNumMax': 5},
        },
        'SpeedDevelop': {
          '1': {'develop_frame': frame},
        },
      };

  /// 找到某一个星期几的那天（不写死日期，避免哪天跑变红）。
  DateTime dayOf(int weekday) {
    var d = DateTime(2026, 10, 1);
    while (d.weekday != weekday) {
      d = d.add(const Duration(days: 1));
    }
    return d;
  }

  Future<AppRuntime> buildRuntime(WidgetTester tester) async {
    late AppRuntime rt;
    await tester.runAsync(() async {
      final store = JsonStore('${tmp.path}${Platform.pathSeparator}s.json');
      await store.load();
      final log = Logger()..minLevel = LogLevel.error;
      final repos = JsonRepos(store);
      final settings = SettingsRepo(store);
      final events = EngineEvents();
      await repos.putAccount(Account(
        id: 'a1',
        label: '账号a1',
        username: 'u1',
        password: 'p',
        uid: 1,
        token: '1|u|名|1|s',
        slots: [
          SlotInfo(index: 0, status: 1, roleName: '悟空', roleLevel: 30),
        ],
      ));
      final accountSvc = AccountService(
        repos: repos,
        log: log,
        snapshots: SnapshotService(),
      );
      final registry = SessionRegistry(
        connector: (Account a, {bool freshLogin = false}) =>
            throw StateError('提醒页测试不碰网络'),
        log: log,
      );
      rt = AppRuntime(
        store: store,
        repos: repos,
        settings: settings,
        log: log,
        events: events,
        guard: GuardRules.empty,
        clock: const SystemClock(),
        accounts: accountSvc,
        snapshots: SnapshotService(),
        runs: RunService(
          repos: repos,
          settings: settings,
          accounts: accountSvc,
          snapshots: SnapshotService(),
          log: log,
          events: events,
          clock: const SystemClock(),
          guard: GuardRules.empty,
          registry: registry,
        ),
        registry: registry,
        dataDir: tmp.path,
        functionOpenCatalog: FunctionOpenCatalog(),
        executabilityEngine: ExecutabilityEngine(FunctionOpenCatalog()),
      );
    });
    return rt;
  }

  /// 泵提醒页；[info] 非空时先写进会话存档镜像（模拟「已进档」）。
  /// [tableMap] 覆盖判据用的配置表（默认用上面的 `tables`）。
  Future<ProviderContainer> pumpPage(
    WidgetTester tester,
    AppRuntime rt, {
    Size size = const Size(411, 914),
    Object? info,
    bool enter = true,
    Map<String, Object?>? tableMap,
  }) async {
    // 改**视口本身**（只改 MediaQuery / 套 SizedBox 无效，见 narrow_layout_test 的坑）。
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          runtimeProvider.overrideWithValue(rt),
          remindersTableProvider.overrideWithValue(
              (String name) => (tableMap ?? tables)[name]),
        ],
        child: MaterialApp(
          theme: buildTheme(),
          home: const Scaffold(body: RemindersPage()),
        ),
      ),
    );
    final c = ProviderScope.containerOf(
        tester.element(find.byType(RemindersPage)),
        listen: false);
    if (enter) {
      c.read(workspaceProvider.notifier).setAccount('a1');
      if (info != null) {
        rt.registry.saveState('a1').enter(0, {'info': info});
      }
    }
    await tester.pump(const Duration(milliseconds: 50));
    return c;
  }

  testWidgets('未登录 / 未进档：一张「先登录并进入存档」提示卡', (tester) async {
    final rt = await buildRuntime(tester);
    await pumpPage(tester, rt, enter: false);

    expect(find.text('先登录并进入存档'), findsOneWidget);
    expect(find.text('暂无提醒'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('已进档但都没攒满：空状态「暂无提醒」', (tester) async {
    final rt = await buildRuntime(tester);
    await pumpPage(tester, rt, info: {
      'energy': 10,
      'dungeonTreasure': {
        '1400100': {'remainCnt': 9},
      },
      'demonTower': {'count': 4},
      'halo': {'haloRewardCnt': 4},
      'worldBoss': {'count': 4},
    });

    expect(find.text('暂无提醒'), findsOneWidget);
    expect(find.text('时光能量即将溢出'), findsNothing);
  });

  testWidgets('每条提醒攒满就出现（文案逐字对上）', (tester) async {
    final rt = await buildRuntime(tester);
    await pumpPage(tester, rt, info: {
      'energy': 11,
      'dungeonTreasure': {
        '1400100': {'remainCnt': 10},
      },
      'demonTower': {'count': 5},
      'halo': {'haloRewardCnt': 5},
      'worldBoss': {'count': 5},
    });

    expect(find.text('时光能量即将溢出'), findsOneWidget);
    expect(find.text('时光能量 11/12，建议尽快兑换'), findsOneWidget);
    expect(find.text('蛮荒次数已满（10/10），请及时使用'), findsOneWidget);
    expect(find.text('镇妖塔次数已满（5/5），请及时使用'), findsOneWidget);
    expect(find.text('十绝阵次数已满（5/5），请及时使用'), findsOneWidget);
    expect(find.text('世界 boss 次数已满（5/5），请及时使用'), findsOneWidget);
    expect(find.text('暂无提醒'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('缺表（上限取不到）就不显示，不猜数字', (tester) async {
    final rt = await buildRuntime(tester);
    // 覆写掉表：Common 为空 → timeEnergy / demonTower 上限取不到。
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(411, 914);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          runtimeProvider.overrideWithValue(rt),
          remindersTableProvider.overrideWithValue(
              (String name) => name == 'WorldBossHelper'
                  ? tables['WorldBossHelper']
                  : null),
        ],
        child: MaterialApp(
          theme: buildTheme(),
          home: const Scaffold(body: RemindersPage()),
        ),
      ),
    );
    final c = ProviderScope.containerOf(
        tester.element(find.byType(RemindersPage)),
        listen: false);
    c.read(workspaceProvider.notifier).setAccount('a1');
    rt.registry.saveState('a1').enter(0, {
      'info': {
        'energy': 12,
        'demonTower': {'count': 5},
        'worldBoss': {'count': 5},
      },
    });
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('时光能量即将溢出'), findsNothing);
    expect(find.text('镇妖塔次数已满'), findsNothing);
    expect(find.text('世界 boss 次数已满（5/5），请及时使用'), findsOneWidget);
  });

  testWidgets('时光能量的动作按钮切到「背包」页（索引 3）', (tester) async {
    final rt = await buildRuntime(tester);
    final c = await pumpPage(tester, rt, info: {'energy': 11});

    expect(c.read(navIndexProvider), 0);
    await tester.tap(find.text('去背包兑换'));
    await tester.pump();
    expect(c.read(navIndexProvider), kBagPageIndex);
  });

  testWidgets('411×914（手机竖屏）下 5 张卡片不溢出', (tester) async {
    final rt = await buildRuntime(tester);
    await pumpPage(tester, rt, size: const Size(411, 914), info: {
      'energy': 11,
      'dungeonTreasure': {
        '1400100': {'remainCnt': 10},
      },
      'demonTower': {'count': 5},
      'halo': {'haloRewardCnt': 5},
      'worldBoss': {'count': 5},
    });

    expect(tester.takeException(), isNull,
        reason: '411dp 宽下提醒卡片不应有布局溢出');
  });

  testWidgets('1440×900（宽屏）下不溢出', (tester) async {
    final rt = await buildRuntime(tester);
    await pumpPage(tester, rt, size: const Size(1440, 900), info: {
      'energy': 11,
      'dungeonTreasure': {
        '1400100': {'remainCnt': 10},
      },
      'demonTower': {'count': 5},
      'halo': {'haloRewardCnt': 5},
      'worldBoss': {'count': 5},
    });

    expect(tester.takeException(), isNull);
  });

  group('养成周「留次数」', () {
    testWidgets('本周 frame4 + 周五 → 出现「下周为蛮荒周」卡（文案逐字）', (tester) async {
      final rt = await buildRuntime(tester);
      await pumpPage(
        tester,
        rt,
        info: {'serverTime': dayOf(DateTime.friday).millisecondsSinceEpoch},
        tableMap: growthTables(frame: 4),
      );

      expect(find.text('下周为蛮荒周'), findsOneWidget);
      expect(find.text('今日需要留 2 次蛮荒次数'), findsOneWidget);
      expect(find.text('暂无提醒'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('日期不合适（周二）→ 不出现该卡', (tester) async {
      final rt = await buildRuntime(tester);
      await pumpPage(
        tester,
        rt,
        info: {'serverTime': dayOf(DateTime.tuesday).millisecondsSinceEpoch},
        tableMap: growthTables(frame: 4),
      );

      expect(find.text('下周为蛮荒周'), findsNothing);
      expect(find.text('暂无提醒'), findsOneWidget);
    });

    testWidgets('frame 不合适（本周空周 frame2 → 下周空周）→ 不出现该卡', (tester) async {
      final rt = await buildRuntime(tester);
      await pumpPage(
        tester,
        rt,
        info: {'serverTime': dayOf(DateTime.friday).millisecondsSinceEpoch},
        tableMap: growthTables(frame: 2),
      );

      expect(find.textContaining('周为'), findsNothing);
      expect(find.text('暂无提醒'), findsOneWidget);
    });
  });
}
