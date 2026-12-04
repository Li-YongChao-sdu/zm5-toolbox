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
import 'package:zm5/ui/widgets/account_editor.dart';

class _EphemeralStore extends JsonStore {
  _EphemeralStore(super.path);

  @override
  Future<void> save() async {}
}

/// 账号编辑对话框：可选的「游戏二级密码」输入框
/// （存进 [Account.secondPassword]，只落本地数据目录，UI 一律脱敏）。
void main() {
  late Directory tmp;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('zm5_acceditor');
  });

  tearDown(() {
    try {
      tmp.deleteSync(recursive: true);
    } on Object {
      /* Windows 偶发占用 */
    }
  });



  /// 真实文件 IO 必须包在 `tester.runAsync` 里（flutter_test 的假异步区里
  /// 真实 IO 的 Future 永不完成 → 卡死；`bag_pane_test` 同样处理）。
  Future<AppRuntime> buildRuntime(WidgetTester tester) async {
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
      connector: (Account a, {bool freshLogin = false}) async =>
          throw UnsupportedError('测试不联网'),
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
    });
    return rt;
  }

  Future<Account> pumpEditor(
    WidgetTester tester, {
    required AppRuntime rt,
    required Account account,
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [runtimeProvider.overrideWithValue(rt)],
        child: MaterialApp(
          theme: buildTheme(),
          home: _Harness(existing: account),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    return account;
  }

  testWidgets('有「游戏二级密码」输入框：默认脱敏、带出已有值、保存后写回',
      (tester) async {
    final rt = await buildRuntime(tester);
    final acc = Account(
      id: 'a1',
      label: '主号',
      username: 'u',
      password: 'pw',
      secondPassword: 'sp123',
    );
    await rt.repos.putAccount(acc);
    await pumpEditor(tester, rt: rt, account: acc);

    final field = find.byKey(const Key('account-editor-second-password'));
    expect(field, findsOneWidget);
    final tf = tester.widget<TextField>(field);
    expect(tf.obscureText, isTrue, reason: '密码一律脱敏');
    expect(tf.controller!.text, 'sp123', reason: '编辑时带出已有值');

    await tester.enterText(field, 'sp456');
    await tester.pumpAndSettle();
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    expect(rt.repos.account('a1')!.secondPassword, 'sp456');
  });

  testWidgets('留空 = 不填（可选字段），不会误清已有值以外的东西', (tester) async {
    final rt = await buildRuntime(tester);
    final acc = Account(
      id: 'a1',
      label: '主号',
      username: 'u',
      password: 'pw',
      secondPassword: 'sp123',
    );
    await rt.repos.putAccount(acc);
    await pumpEditor(tester, rt: rt, account: acc);

    await tester.enterText(
        find.byKey(const Key('account-editor-second-password')), '');
    await tester.pumpAndSettle();
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    expect(rt.repos.account('a1')!.secondPassword, isEmpty);
  });

  testWidgets('添加账号：账号留空 → 对话框不关 + 红字；补上后保存，显示名回落账号名', (tester) async {
    final rt = await buildRuntime(tester);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [runtimeProvider.overrideWithValue(rt)],
        child: MaterialApp(theme: buildTheme(), home: const _Harness()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('添加账号'), findsOneWidget);

    // 不填账号直接保存：**不关窗**、就地报错（以前是关窗后静默 return）。
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(find.text('添加账号'), findsOneWidget, reason: '校验没过，对话框要留着');
    expect(find.text('请填写 4399 账号'), findsOneWidget);
    expect(rt.repos.accounts(), isEmpty, reason: '没填账号就不该落盘');

    // 补上账号：红字消失，显示名留空 → 用账号名当显示名。
    await tester.enterText(
        find.byKey(const Key('account-editor-username')), ' bai_long ');
    await tester.pumpAndSettle();
    expect(find.text('请填写 4399 账号'), findsNothing);
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    final saved = rt.repos.accounts();
    expect(saved.length, 1);
    expect(saved.single.username, 'bai_long', reason: '前后空格要去掉');
    expect(saved.single.label, 'bai_long', reason: '显示名留空 = 账号名');
  });

  test('Account 序列化：secondPassword 落盘且能读回（旧数据没有该键也不炸）', () {
    final a =
        Account(id: 'a1', label: '主号', username: 'u', secondPassword: 'abc');
    final j = a.toJson();
    expect(j['secondPassword'], 'abc');
    expect(Account.fromJson(j).secondPassword, 'abc');
    expect(Account.fromJson(<String, Object?>{'id': 'a1'}).secondPassword, '');
  });
}

/// 测试壳：点一下打开账号编辑对话框。
class _Harness extends ConsumerWidget {
  const _Harness({this.existing});

  final Account? existing;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      body: FilledButton(
        onPressed: () => showAccountEditor(context, ref, existing: existing),
        child: const Text('open'),
      ),
    );
  }
}