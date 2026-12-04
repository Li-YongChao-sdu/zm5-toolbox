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
import 'package:zm5/ui/theme.dart';

/// 外观层：双主题、主题模式与日志面板状态的持久化。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('双主题：默认深色；浅 / 深分明（token 生效）', () {
    // buildTheme() 无参默认深色（兼容既有调用）。
    expect(buildTheme().brightness, Brightness.dark);
    expect(buildDarkTheme().brightness, Brightness.dark);
    expect(buildLightTheme().brightness, Brightness.light);
    expect(
      buildLightTheme().scaffoldBackgroundColor,
      isNot(buildDarkTheme().scaffoldBackgroundColor),
    );
    // 应用了圆角 token。
    final shape = buildDarkTheme().cardTheme.shape;
    expect(shape, isA<RoundedRectangleBorder>());
    expect(Radii.card, greaterThan(0));
  });

  test('主题模式 / 日志面板状态：落盘 + clamp', () async {
    final dir = Directory.systemTemp.createTempSync('zm5_appearance');
    addTearDown(() {
      try {
        dir.deleteSync(recursive: true);
      } on Object {
        /* Windows 偶发占用 */
      }
    });

    final store =
        JsonStore('${dir.path}${Platform.pathSeparator}store.json');
    await store.load();
    final log = Logger()..minLevel = LogLevel.error;
    final repos = JsonRepos(store);
    final settings = SettingsRepo(store);
    final rt = AppRuntime(
      store: store,
      repos: repos,
      settings: settings,
      log: log,
      events: EngineEvents(),
      guard: GuardRules.empty,
      clock: const SystemClock(),
      accounts: AccountService(
        repos: repos,
        log: log,
        snapshots: SnapshotService(),
      ),
      snapshots: SnapshotService(),
      runs: RunService(
        repos: repos,
        settings: settings,
        accounts: AccountService(
          repos: repos,
          log: log,
          snapshots: SnapshotService(),
        ),
        snapshots: SnapshotService(),
        log: log,
        events: EngineEvents(),
        clock: const SystemClock(),
        guard: GuardRules.empty,
        registry: SessionRegistry(
          connector: (Account a, {bool freshLogin = false}) async =>
              throw StateError('不联网'),
          log: log,
        ),
      ),
      registry: SessionRegistry(
        connector: (Account a, {bool freshLogin = false}) async =>
            throw StateError('不联网'),
        log: log,
      ),
      dataDir: dir.path,
      functionOpenCatalog: FunctionOpenCatalog(),
      executabilityEngine: ExecutabilityEngine(FunctionOpenCatalog()),
    );
    final container = ProviderContainer(
      overrides: [runtimeProvider.overrideWithValue(rt)],
    );
    addTearDown(container.dispose);

    // 主题模式：默认跟随系统，可切换并落盘。
    expect(container.read(themeModeProvider), ThemeMode.system);
    await container.read(themeModeProvider.notifier).set(ThemeMode.light);
    expect(container.read(themeModeProvider), ThemeMode.light);
    expect(settings.themeMode, 'light');

    // 日志面板：默认展开；收起落盘；高度 clamp；全屏落盘。
    final prefs = container.read(logPanelProvider.notifier);
    expect(container.read(logPanelProvider).open, isTrue);
    prefs.toggle();
    expect(container.read(logPanelProvider).open, isFalse);
    expect(settings.logOpen, isFalse);

    prefs.setHeight(1);
    expect(container.read(logPanelProvider).height, LogPanelPrefs.minHeight);
    prefs.setHeight(99999);
    expect(container.read(logPanelProvider).height, LogPanelPrefs.maxHeight);

    prefs.setFull(true);
    expect(container.read(logPanelProvider).full, isTrue);
    expect(settings.logFull, isTrue);
  });
}
