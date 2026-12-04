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
import 'package:zm5/ui/shell.dart';
import 'package:zm5/ui/theme.dart';

/// 探针：逐页 `pump` 固定几帧后，检查界面是否**静止**（`hasScheduledFrame`）。
/// 有页面始终为 true → 该页存在"永不静止"的帧（无限动画/每帧重建）。
/// **全程只用 `pump`，不用 `pumpAndSettle`**，不会卡死。
void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('zm5_probe'));
  tearDown(() {
    try {
      tmp.deleteSync(recursive: true);
    } on Object {
      /* Windows 偶发占用 */
    }
  });

  testWidgets('probe: 各页是否静止', (tester) async {
    late AppRuntime rt;
    await tester.runAsync(() async {
      final store = JsonStore('${tmp.path}${Platform.pathSeparator}store.json');
      await store.load();
      final log = Logger()..minLevel = LogLevel.error;
      final repos = JsonRepos(store);
      final settings = SettingsRepo(store);
      await repos.putAccount(
        Account(
          id: 'a1',
          label: '主号',
          username: 'u',
          password: 'p',
          uid: 1,
          token: '1|u|名|1|s',
          slots: [SlotInfo(index: 0, status: 1, roleName: '悟空', roleLevel: 30)],
        ),
      );
      final accounts = AccountService(
        repos: repos,
        log: log,
        snapshots: SnapshotService(),
      );
      final registry = SessionRegistry(
        connector: (Account a, {bool freshLogin = false}) async =>
            throw StateError('probe 不联网'),
        log: log,
      );
      // 背包读会话存档镜像（唯一权威源）—— 整档喂进镜像，不再写槽位副本。
      registry.saveState('a1').enter(0, <String, Object?>{
        'code': 200,
        'info': <String, Object?>{
          'bag': <String, Object?>{
            'item': [
              {'id': 101000001, 'count': 3},
            ],
          },
        },
      });
      rt = AppRuntime(
        store: store,
        repos: repos,
        settings: settings,
        log: log,
        events: EngineEvents(),
        guard: GuardRules.empty,
        clock: const SystemClock(),
        accounts: accounts,
        snapshots: SnapshotService(),
        runs: RunService(
          repos: repos,
          settings: settings,
          accounts: accounts,
          snapshots: SnapshotService(),
          log: log,
          events: EngineEvents(),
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

    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [runtimeProvider.overrideWithValue(rt)],
        child: MaterialApp(theme: buildTheme(), home: const Shell()),
      ),
    );
    await tester.pump(const Duration(milliseconds: 50));

    final c = ProviderScope.containerOf(
      tester.element(find.byType(Shell)),
      listen: false,
    );
    c.read(workspaceProvider.notifier).setAccount('a1');
    await tester.pump(const Duration(milliseconds: 50));

    for (var i = 0; i <= kTemplatesPageIndex + 1; i++) {
      c.read(navIndexProvider.notifier).state = i;
      // 固定泵几帧让异步/动画推进。
      for (var k = 0; k < 10; k++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(
        tester.binding.hasScheduledFrame,
        isFalse,
        reason: 'page $i 始终有待处理帧 → 界面不静止（无限动画/每帧重建）',
      );
    }
  });
}
