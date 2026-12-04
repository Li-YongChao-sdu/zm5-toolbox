import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/bootstrap.dart';
import 'package:zm5/core/clock.dart';
import 'package:zm5/core/logger.dart';
import 'package:zm5/data/repos.dart';
import 'package:zm5/data/store.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/engine/events.dart';
import 'package:zm5/engine/gate.dart';
import 'package:zm5/game/session.dart' as game;
import 'package:zm5/protocol/codec.dart' show Msg;
import 'package:zm5/services/account_service.dart';
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/services/run_service.dart';
import 'package:zm5/services/session_registry.dart';
import 'package:zm5/services/snapshot_service.dart';
import 'package:zm5/tasks/service/executability_engine.dart';
import 'package:zm5/ui/state/accounts_page_controller.dart';

/// 测试用存储：跳过真实落盘。
class _EphemeralStore extends JsonStore {
  _EphemeralStore(super.path);

  @override
  Future<void> save() async {}
}

/// 假游戏会话：只提供 registry 上线所需的成员，其余成员一律不碰。
class _FakeSession implements game.GameSession {
  _FakeSession({this.authBody = const <String, Object?>{}});

  @override
  Object? authBody;

  @override
  String roleName = '';

  @override
  int slotCount = 0;

  @override
  Stream<Msg> get pushes => const Stream<Msg>.empty();

  @override
  Stream<String> get closed => const Stream<String>.empty();

  @override
  bool get isClosed => false;

  @override
  Future<void> close() async {}

  // 建档 / 删档等路由统一给一个成功回包。
  @override
  Future<Object?> request(
    String route,
    Object? body, {
    Duration timeout = const Duration(seconds: 20),
    bool skipSecondPassword = false,
  }) async => const <String, Object?>{
    'code': 200,
    'record': <String, Object?>{
      'p1': <String, Object?>{'name': '悟空', 'level': 30},
    },
  };

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('假会话不碰成员');
}

/// 账号页控制器**直接单测**（构造依赖最多：`AppRuntime` + `WorkspaceNotifier`
/// + 二级密码会话态读取口）。
///
/// 覆盖：选中与回落、忙态、凭据校验、默认档切换、删除账号、退出登录、
/// 进档前置（离线/忙态短接）、二级密码解锁/上锁与提示、删档/建档结果文案、
/// 签到刷新早退。
void main() {
  late Directory tmp;

  setUp(() => tmp = Directory.systemTemp.createTempSync('zm5_accountsctl'));
  tearDown(() {
    try {
      tmp.deleteSync(recursive: true);
    } on Object {
      /* Windows 偶发占用 */
    }
  });

  Future<AppRuntime> buildRuntime({
    List<Account> accounts = const <Account>[],
    Future<game.GameSession> Function(Account a, SettingsRepo settings)?
    connectGameFn,
  }) async {
    final store = _EphemeralStore(
      '${tmp.path}${Platform.pathSeparator}store.json',
    );
    await store.load();
    final log = Logger()..minLevel = LogLevel.error;
    final repos = JsonRepos(store);
    final settings = SettingsRepo(store);
    final events = EngineEvents();
    for (final a in accounts) {
      await repos.putAccount(a);
    }
    final accountSvc = AccountService(
      repos: repos,
      log: log,
      snapshots: SnapshotService(),
      connectGameFn: connectGameFn,
    );
    final registry = SessionRegistry(
      connector: (Account a, {bool freshLogin = false}) =>
          accountSvc.connect(a, settings: settings, freshLogin: freshLogin),
      log: log,
    );
    final runs = RunService(
      repos: repos,
      settings: settings,
      accounts: accountSvc,
      snapshots: SnapshotService(),
      log: log,
      events: events,
      clock: const SystemClock(),
      guard: GuardRules.empty,
      registry: registry,
    );
    return AppRuntime(
      store: store,
      repos: repos,
      settings: settings,
      log: log,
      events: events,
      guard: GuardRules.empty,
      clock: const SystemClock(),
      accounts: accountSvc,
      snapshots: SnapshotService(),
      runs: runs,
      registry: registry,
      dataDir: tmp.path,
      functionOpenCatalog: FunctionOpenCatalog(),
      executabilityEngine: ExecutabilityEngine(FunctionOpenCatalog()),
    );
  }

  ({AccountsPageController c, WorkspaceNotifier ws}) make(AppRuntime rt) {
    final ws = WorkspaceNotifier();
    return (
      c: AccountsPageController(
        rt: rt,
        workspace: ws,
        secondPassword: game.secondPasswordGate,
      ),
      ws: ws,
    );
  }

  AccountsPageController controller(AppRuntime rt, WorkspaceNotifier ws) =>
      AccountsPageController(
        rt: rt,
        workspace: ws,
        secondPassword: game.secondPasswordGate,
      );

  Account acc({
    String id = 'a1',
    String? username = 'u',
    String? password = 'p',
  }) => Account(
    id: id,
    label: '主号',
    username: username ?? '',
    password: password ?? '',
    uid: 1,
    token: '1|u|名|1|s',
    slots: [SlotInfo(index: 0, status: 1, roleName: '悟空', roleLevel: 30)],
  );

  test('select：写进全局工作区；effectiveSelection 直读工作区并回落首个', () async {
    final rt = await buildRuntime(accounts: [acc()]);
    final ws = WorkspaceNotifier();
    final c = controller(rt, ws);

    c.select('a1');
    expect(ws.state.accountId, 'a1', reason: '选中 = 设为全局当前账号');

    final list = [acc(id: 'a1'), acc(id: 'a2')];
    expect(c.effectiveSelection(list)?.id, 'a1', reason: '当前账号在列表里 → 命中');
    // 直读工作区：外部改工作区，选中随之变化（不再存第二份状态）。
    ws.setAccount('a2');
    expect(c.effectiveSelection(list)?.id, 'a2', reason: '直读工作区 accountId');
    ws.setAccount('absent');
    expect(c.effectiveSelection(list)?.id, 'a1', reason: '当前账号落不到 → 回首个');
    expect(c.effectiveSelection(const <Account>[]), isNull);
  });

  test('Workspace 只存 accountId（「当前档」不在这里，见 currentSlotProvider）', () async {
    final ws = WorkspaceNotifier();
    ws.setAccount('a1');
    expect(ws.state.accountId, 'a1');
    ws.setAccount('a1'); // 同一个 id → 无操作
    expect(ws.state.accountId, 'a1');
    ws.setAccount('a2');
    expect(ws.state.accountId, 'a2');
    ws.reset();
    expect(ws.state.accountId, isNull);
  });

  test('setBusy / busy：忙态开合', () async {
    final rt = await buildRuntime();
    final m = make(rt);
    expect(m.c.busy, isFalse);
    m.c.setBusy(true);
    expect(m.c.busy, isTrue);
    m.c.setBusy(false);
    expect(m.c.busy, isFalse);
  });

  test('credentialsError：已有Cookie可走免密，不强制填写密码', () async {
    final rt = await buildRuntime();
    final m = make(rt);
    final account = Account(
      id: 'cookie-only',
      label: '测试',
      username: 'user',
      uid: 1,
      webCookies: {'Pauth': 'test-session'},
    );
    expect(m.c.credentialsError(account), isNull);
    account.webCookies.clear();
    expect(m.c.credentialsError(account), '请先填写 4399 账号与密码');
    await rt.close();
  });

  test('credentialsError：账号或密码缺一 → 提示；都填 → null', () async {
    final rt = await buildRuntime();
    final m = make(rt);
    expect(m.c.credentialsError(acc(username: 'u', password: 'p')), isNull);
    expect(
      m.c.credentialsError(acc(username: '', password: 'p')),
      '请先填写 4399 账号与密码',
    );
    expect(
      m.c.credentialsError(acc(username: 'u', password: '')),
      '请先填写 4399 账号与密码',
    );
  });

  test(
    'onlineOf / hasSecondPassword / secondUnlocked：离线或无 uid 一律 false',
    () async {
      final rt = await buildRuntime();
      final m = make(rt);
      final a = acc();
      expect(m.c.onlineOf(a), isFalse);
      expect(m.c.hasSecondPassword(a), isFalse);
      expect(m.c.secondUnlocked(a), isFalse);

      final noUid = Account(id: 'x', label: 'x', username: 'u', password: 'p');
      expect(m.c.hasSecondPassword(noUid), isFalse, reason: '没 uid → 查不到会话态');
    },
  );

  test('toggleDefaultSlot：再点一次取消（落盘）', () async {
    final rt = await buildRuntime(accounts: [acc()]);
    final a = rt.repos.account('a1')!;
    final m = make(rt);
    expect(a.defaultSlot, isNull);

    await m.c.toggleDefaultSlot(a, 0);
    expect(a.defaultSlot, 0);
    expect(rt.repos.account('a1')!.defaultSlot, 0, reason: '落盘');

    await m.c.toggleDefaultSlot(a, 0);
    expect(a.defaultSlot, isNull, reason: '再点一次 = 取消');
    expect(rt.repos.account('a1')!.defaultSlot, isNull);
  });

  test('removeAccount：从仓库移除；删的正是当前账号 → 面板回落列表第一个', () async {
    final rt = await buildRuntime(
      accounts: [
        acc(id: 'a1'),
        acc(id: 'a2'),
        acc(id: 'a3'),
      ],
    );
    final ws = WorkspaceNotifier();
    final c = controller(rt, ws);
    c.select('a1');

    await c.removeAccount(acc(id: 'a2'));
    expect(rt.repos.account('a2'), isNull, reason: '已从仓库移除');
    expect(
      c.effectiveSelection(rt.repos.accounts())?.id,
      'a1',
      reason: '删的不是当前账号 → 选中保持',
    );

    await c.removeAccount(acc(id: 'a1'));
    expect(
      c.effectiveSelection(rt.repos.accounts())?.id,
      'a3',
      reason: '删的正是当前账号 → 当前账号落不到列表，面板回落到第一个',
    );
  });

  test('logout：断开 + 凭据回落「未登录」 + 全局工作区一并回落', () async {
    final rt = await buildRuntime(accounts: [acc()]);
    final a = rt.repos.account('a1')!;
    final ws = WorkspaceNotifier();
    final c = controller(rt, ws);
    c.select('a1');
    c.setBusy(true);
    c.setBusy(false);
    a.loginState = LoginState.ok;

    await c.logout(a);
    expect(a.loginState, LoginState.none, reason: '退出登录 → 凭据态回落');
    expect(ws.state.accountId, isNull, reason: '全局工作区一并回落');
    expect(c.busy, isFalse, reason: '收尾不遗留忙态');
  });

  test('enterSlot：离线 → 返回「还没登录」，不落忙态', () async {
    final rt = await buildRuntime(accounts: [acc()]);
    final a = rt.repos.account('a1')!;
    final m = make(rt);
    expect(await m.c.enterSlot(a, 0), '还没登录');
    expect(m.c.busy, isFalse);
  });

  test('enterSlot：已在线但正忙 → 短接返回 null（不重复进入）', () async {
    final rt = await buildRuntime(
      accounts: [acc()],
      connectGameFn: (a, s) async => _FakeSession(),
    );
    final a = rt.repos.account('a1')!;
    await rt.registry.login(a);
    addTearDown(() => game.forgetSecondPassword(a.uid!));

    final m = make(rt);
    m.c.setBusy(true);
    expect(await m.c.enterSlot(a, 0), isNull, reason: '忙态短接');
    expect(m.c.busy, isTrue, reason: '短接时不改忙态');
  });

  test('toggleSecondPassword：离线 → null；在线：没填密码提示、填了才解锁、再点即上锁', () async {
    final rt = await buildRuntime(
      accounts: [acc()],
      connectGameFn: (a, s) async => _FakeSession(
        authBody: const <String, Object?>{
          'code': 200,
          'user': <String, Object?>{
            'secondPassword': <String, Object?>{'havePwd': true},
          },
        },
      ),
    );
    final a = rt.repos.account('a1')!..secondPassword = '';
    final offline = make(rt);
    expect(offline.c.toggleSecondPassword(a), isNull, reason: '没上线没有会话态');

    await rt.registry.login(a);
    addTearDown(() => game.forgetSecondPassword(a.uid!));
    final m = make(rt);
    expect(m.c.hasSecondPassword(a), isTrue, reason: '服务端说设了二级密码');
    expect(m.c.secondUnlocked(a), isFalse);

    expect(m.c.toggleSecondPassword(a), '还没填二级密码', reason: '账号里没填密码');
    expect(m.c.secondUnlocked(a), isFalse);

    a.secondPassword = '4321';
    expect(m.c.toggleSecondPassword(a), isNull);
    expect(m.c.secondUnlocked(a), isTrue, reason: '解锁 = 密码进会话内存');

    expect(m.c.toggleSecondPassword(a), isNull);
    expect(m.c.secondUnlocked(a), isFalse, reason: '再点 = 上锁（清内存）');
  });

  test('deleteSlot：只剩一个存档 → 结果文案带官方原因，收尾不遗留忙态', () async {
    final rt = await buildRuntime(accounts: [acc()]);
    final a = rt.repos.account('a1')!;
    final m = make(rt);
    expect(await m.c.deleteSlot(a, 0), '删除失败：最后一个存档不能删除');
    expect(m.c.busy, isFalse);
  });

  test('createSlot：连上后服务端 200 → 本地建槽、返回成功文案', () async {
    final rt = await buildRuntime(
      accounts: [acc()],
      connectGameFn: (a, s) async => _FakeSession(),
    );
    final a = rt.repos.account('a1')!;
    a.slotOrNull(0)!
      ..status =
          0 // 空槽，可建
      ..roleName = ''
      ..roleLevel = 0;
    final m = make(rt);

    expect(await m.c.createSlot(a, 0, <int>[1]), '档0 创建成功：1');
    expect(a.slotOrNull(0)!.status, 1);
    expect(a.slotOrNull(0)!.roleName, '悟空', reason: '用回包 record 建槽');
    expect(m.c.busy, isFalse);
  });

  test('refreshForumSignins：无签到记录源 → 早退不抛', () async {
    final rt = await buildRuntime(accounts: [acc()]);
    final a = rt.repos.account('a1')!;
    final m = make(rt);
    await m.c.refreshForumSignins(<Account>[a]);
    expect(m.c.busy, isFalse, reason: '只读刷新不改忙态');
  });
}
