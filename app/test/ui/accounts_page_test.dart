import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/auth/http_session.dart';
import 'package:zm5/auth/login.dart';
import 'package:zm5/bootstrap.dart';
import 'package:zm5/core/clock.dart';
import 'package:zm5/core/logger.dart';
import 'package:zm5/data/repos.dart';
import 'package:zm5/data/store.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/domain/snapshot.dart';
import 'package:zm5/engine/events.dart';
import 'package:zm5/engine/gate.dart';
import 'package:zm5/game/session.dart';
import 'package:zm5/protocol/codec.dart' show Msg;
import 'package:zm5/services/account_service.dart';
import 'package:zm5/services/careers_catalog.dart';
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/services/props_catalog.dart';
import 'package:zm5/services/run_service.dart';
import 'package:zm5/services/session_registry.dart';
import 'package:zm5/services/snapshot_service.dart';
import 'package:zm5/tasks/service/executability_engine.dart';
import 'package:zm5/ui/shell.dart';
import 'package:zm5/ui/theme.dart';
import 'package:zm5/ui/widgets/accounts/account_row.dart';
import 'package:zm5/ui/widgets/status_badge.dart';
import 'package:zm5/ui/widgets/zm5_button.dart';

/// 假游戏会话：返回固定的 auth/entry 数据，不断言其它成员。
class _ProbeSession implements GameSession {
  @override
  String roleName = '主号';

  @override
  int slotCount = 1;

  /// 每次被拿来连接时账号的 token（验证「登录换新」）。
  final List<String> connectedTokens = [];

  /// 整档读取次数（验证「进入档」幂等，§0.3）。
  int entryCalls = 0;

  @override
  Object? authBody = const {
    'code': 200,
    'user': {
      'uid': 5,
      'name': '主号',
      'recordCount': 1,
      'records': [
        {
          'index': 0,
          'status': 1,
          'p1': {'name': '悟空', 'level': 30},
        },
      ],
    },
  };

  @override
  Future<Object?> entry({int index = 0}) async {
    entryCalls++;
    return const {
      'code': 200,
      'info': {
        'bag': {
          'item': [
            {'id': 101000001, 'count': 3},
          ],
        },
      },
    };
  }

  @override
  Future<Object?> request(String route, Object? body,
          {Duration timeout = const Duration(seconds: 20),
          bool skipSecondPassword = false}) async =>
      const {'code': 200};

  @override
  Future<void> close() async {}

  /// P5：registry 订阅断线事件 —— 假会话永不掉线。
  @override
  bool get isClosed => false;

  @override
  Stream<String> get closed => const Stream<String>.empty();

  /// registry 单点消费推送 → 存档镜像（假会话永不推送）。
  @override
  Stream<Msg> get pushes => const Stream<Msg>.empty();

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('假会话不碰成员');
}

/// 测试用存储：跳过真实落盘。
///
/// `testWidgets` 跑在 FakeAsync 区，`JsonStore.save()` 的真实文件 IO 永远
/// 不完成（探测路径会卡在 `putAccount` → `_busy` 转圈把 pumpAndSettle 转爆）。
/// 本文件测试只读内存态，不落盘。
class _EphemeralStore extends JsonStore {
  _EphemeralStore(super.path);

  @override
  Future<void> save() async {}
}

/// 账号页重做（B）：左列分层（筛选/⚙/列表/添加）、右列顶账号操作、
/// 账号信息 Tab 分组显示名、存档 Tab 双角色 + 空槽置底、
/// 背包 Tab（物品/资产子 Tab）道具名表 + 空态。
void main() {
  late Directory tmp;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('zm5_accounts');
  });

  tearDown(() {
    try {
      tmp.deleteSync(recursive: true);
    } on Object {
      /* Windows 上偶发占用，忽略 */
    }
  });

  Future<AppRuntime> buildRuntime(WidgetTester tester,
      {List<Account> accounts = const [],
      Future<GameSession> Function(Account a, SettingsRepo settings)?
          connectGameFn,
      Future<String> Function(HttpSession sess, String account, int uid)?
          userAuthFn,
      Future<LoginResult> Function(String account, String password)?
          loginFn}) async {
    late AppRuntime rt;
    await tester.runAsync(() async {
      final store =
          _EphemeralStore('${tmp.path}${Platform.pathSeparator}store.json');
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
        userAuthFn: userAuthFn,
        loginFn: loginFn,
      );
      // P5：在线状态唯一权威源；连接走 accountSvc.connect（与生产一致）。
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
        // 心跳在 UI 测试里不必真跑（否则留下一枚 60s 待决定时器，widget 测试会判失败）。
        timerFactory: (_, _) => _NoopTimer(),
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
        runs: runs,
        registry: registry,
        dataDir: tmp.path,
        functionOpenCatalog: FunctionOpenCatalog(),
        executabilityEngine: ExecutabilityEngine(FunctionOpenCatalog()),
      );
    });
    return rt;
  }

  /// [selectSlot] = 是否顺带把全局工作区选到第一个占用档（多数页依赖「当前档」，
  /// 默认选；只有验证「登录不自动选档」的用例要把初始档位留空）。
  Future<void> pumpShell(WidgetTester tester, AppRuntime rt,
      {bool selectSlot = true, Size size = const Size(1440, 900)}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [runtimeProvider.overrideWithValue(rt)],
        child: MaterialApp(
          theme: buildTheme(),
          home: const Shell(),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 50));
    // 全局「当前账号」默认取第一个账号（背包页等按当前账号渲染）。
    final c = ProviderScope.containerOf(tester.element(find.byType(Shell)),
        listen: false);
    final accs = c.read(accountsProvider);
    if (accs.isNotEmpty) {
      final first = accs.first;
      c.read(workspaceProvider.notifier).setAccount(first.id);
      final occ = first.slots.where((s) => s.occupied);
      if (selectSlot &&
          occ.isNotEmpty &&
          rt.registry.enteredSlot(first.id) == null) {
        // 「当前档」= 会话里进入的档 → 直接进档（与生产 `enterSlot` 等价）。
        // 已进过档的用例（如背包测试先喂了整档）不覆盖其镜像。
        rt.registry.saveState(first.id).enter(
              occ.first.index,
              const <String, Object?>{'info': <String, Object?>{}},
            );
      }
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  Account acc() => Account(
        id: 'acc1',
        label: '主号',
        username: 'u',
        password: 'p',
        uid: 1,
        token: '1|u|名|1|s',
        slots: [
          SlotInfo(index: 0, status: 0),
          SlotInfo(
            index: 1,
            status: 1,
            roleName: '瑶瑶',
            roleLevel: 60,
            roleName2: '二郎神',
            roleLevel2: 50,
          ),
          SlotInfo(index: 2, status: -1),
        ],
      );

  testWidgets('左列分层：列表项上带 登录/编辑/删除；右列顶不再有按钮', (tester) async {
    final rt = await buildRuntime(tester, accounts: [acc()]);
    await pumpShell(tester, rt);

    expect(find.byKey(const ValueKey<String>('accounts-add')), findsOneWidget);
    expect(find.text('主号'), findsOneWidget,
        reason: '账号名只在左列列表（右列顶部信息条已删）');
    // 三个操作改为列表项上的图标按钮（右上角按钮已删）。
    expect(find.byTooltip('登录'), findsOneWidget,
        reason: '按钮对齐官方客户端语义：启动未登录，点「登录」才登录并拉存档');
    expect(find.byTooltip('编辑'), findsOneWidget);
    expect(find.byTooltip('删除'), findsOneWidget);
    expect(find.text('获取存档'), findsNothing,
        reason: '「获取存档」文案已被「登录」取代');

    // 三个操作图标都在左列（左列 320 宽，起始 ~80）；「添加账号」也在左列。
    expect(tester.getCenter(find.byTooltip('编辑')).dx, lessThan(400));
    expect(tester.getCenter(find.byTooltip('登录')).dx, lessThan(400));
    expect(
        tester
            .getCenter(find.byKey(const ValueKey<String>('accounts-add')))
            .dx,
        lessThan(400));
  });

  testWidgets('存档 Tab：未读到存档时整页一句提示（不铺「未探测」行）',
      (tester) async {
    final rt = await buildRuntime(tester, accounts: [
      Account(id: 'accP', label: '新号', username: 'u', password: 'p'),
    ]);
    await pumpShell(tester, rt);

    expect(find.text('未探测'), findsNothing, reason: '未读到时不给一堆未探测');
    expect(find.text('还没有读到存档'), findsOneWidget);
  });

  testWidgets('存档 Tab：status=3 显示红色「已封号」+ 封号到期日', (tester) async {
    final rt = await buildRuntime(tester, accounts: [
      Account(
        id: 'accB',
        label: '封号号',
        username: 'u',
        password: 'p',
        uid: 1,
        token: '1|u|名|1|s',
        slots: [
          SlotInfo(
            index: 0,
            status: 3,
            blockTime: DateTime(2026, 12, 31),
          ),
        ],
      ),
    ]);
    await pumpShell(tester, rt);

    expect(find.text('已封号'), findsOneWidget);
    expect(
      tester.widgetList<Tooltip>(find.byType(Tooltip)).map((t) => t.message),
      contains('封号至 2026-12-31'),
    );
  });

  testWidgets('账号信息 Tab：显示账号信息行', (tester) async {
    final rt = await buildRuntime(tester, accounts: [acc()]);
    await pumpShell(tester, rt);

    expect(find.text('账号信息'), findsOneWidget);
    await tester.tap(find.text('账号信息'));
    await tester.pumpAndSettle();
    expect(find.text('显示名'), findsOneWidget);
    expect(find.text('4399 账号'), findsOneWidget);
    expect(find.text('凭据状态'), findsOneWidget,
        reason: '登录态只是凭据态，不能叫「在线状态」误导用户');
  });

  testWidgets('登录成功自动切回「存档」Tab（宽屏）', (tester) async {
    final fake = _ProbeSession();
    final rt = await buildRuntime(
      tester,
      accounts: [
        Account(
          id: 'accJ',
          label: '主号',
          username: 'u',
          password: 'p',
          uid: 5,
          token: '5|u|旧名|1|s',
          webCookies: const {'USESSIONID': 'abc'},
          slots: [SlotInfo(index: 0, status: 1, roleName: '悟空', roleLevel: 30)],
        ),
      ],
      connectGameFn: (a, st) async => fake,
      userAuthFn: (sess, username, uid) async => '5|u|新名|999|sig9',
    );
    await pumpShell(tester, rt);

    // 先停在「账号信息」，登录后应被自动带回「存档」。
    await tester.tap(find.text('账号信息'));
    await tester.pumpAndSettle();
    expect(find.text('显示名'), findsOneWidget);

    await tester.tap(find.byTooltip('登录'));
    await tester.pumpAndSettle();
    expect(find.text('显示名'), findsNothing,
        reason: '登录成功必须自动切回「存档」Tab（用户 2026-10-19）');
    expect(find.textContaining('点一个档即进入'), findsOneWidget);
  });

  testWidgets('411x914：登录成功自动进入「存档」详情', (tester) async {
    final fake = _ProbeSession();
    final rt = await buildRuntime(
      tester,
      accounts: [
        Account(
          id: 'accJ',
          label: '主号',
          username: 'u',
          password: 'p',
          uid: 5,
          token: '5|u|旧名|1|s',
          webCookies: const {'USESSIONID': 'abc'},
          slots: [SlotInfo(index: 0, status: 1, roleName: '悟空', roleLevel: 30)],
        ),
      ],
      connectGameFn: (a, st) async => fake,
      userAuthFn: (sess, username, uid) async => '5|u|新名|999|sig9',
    );
    await pumpShell(tester, rt, size: const Size(411, 914));

    await tester.tap(find.byTooltip('登录'));
    await tester.pumpAndSettle();

    expect(find.byIcon(Icons.arrow_back), findsOneWidget,
        reason: '窄屏登录后要直接进详情（列表 → 存档）');
    expect(find.textContaining('点一个档即进入'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('存档 Tab：双角色列 + 空槽置底', (tester) async {
    final rt = await buildRuntime(tester, accounts: [acc()]);
    await pumpShell(tester, rt);

    await tester.tap(find.text('存档'));
    await tester.pumpAndSettle();

    // p1 + p2 同列。
    expect(find.text('瑶瑶 Lv.60、二郎神 Lv.50'), findsOneWidget);

    // 空槽置底：档1（非空）在档0（空）上方，档2（未探测）也排其后。
    final y1 = tester.getTopLeft(find.text('档1')).dy;
    final y0 = tester.getTopLeft(find.text('档0')).dy;
    final y2 = tester.getTopLeft(find.text('档2')).dy;
    expect(y1, lessThan(y0), reason: '非空槽排前');
    expect(y1, lessThan(y2), reason: '未探测槽也排非空槽之后');
  });

  testWidgets('背包 Tab：道具名表命中 + 无背包空态', (tester) async {
    await tester.runAsync(PropsCatalog.load);

    final withBag = Account(
      id: 'accB',
      label: '背包号',
      username: 'u2',
      password: 'p',
      uid: 2,
      token: '2|u|名|1|s',
      slots: [
        SlotInfo(index: 0, status: 1, roleName: '悟空', roleLevel: 30),
      ],
    );
    final rt = await buildRuntime(tester, accounts: [withBag]);
    // 背包读**会话存档镜像**（存档的唯一权威源 §0.3）：整档喂进镜像，
    // 不再写 `SlotInfo.bag` 副本（2026-10-17 收口）。
    rt.registry.saveState('accB').enter(0, <String, Object?>{
      'code': 200,
      'info': <String, Object?>{
        'bag': <String, Object?>{
          'item': [
            {'id': 101000001, 'count': 3},
          ],
        },
      },
    });
    await pumpShell(tester, rt);

    await tester.tap(find.text('背包'));
    await tester.pumpAndSettle();

    expect(find.textContaining('材料'), findsWidgets,
        reason: '分类 tab 带计数（item 桶按 isConsume 拆，认不出落「其他道具」）');
    expect(PropsCatalog.instance.length, greaterThan(0),
        reason: '道具名表已加载（runAsync 预热）');
    expect(find.text('点券'), findsWidgets,
        reason: '道具名表把 101000001 解析为「点券」');
    expect(find.text('101000001'), findsOneWidget, reason: 'ID 列');
    expect(find.text('名称'), findsOneWidget, reason: '背包表头');
  });

  testWidgets('背包 Tab：真实 dict 形式 bag 能显示（item 是 id→条目 map）', (tester) async {
    await tester.runAsync(PropsCatalog.load);

    final bagDict = Account(
      id: 'accD',
      label: '字典背包号',
      username: 'u4',
      password: 'p',
      uid: 4,
      token: '4|u|名|1|s',
      slots: [
        SlotInfo(index: 0, status: 1, roleName: '悟空', roleLevel: 30),
      ],
    );
    final rt = await buildRuntime(tester, accounts: [bagDict]);
    // 同上：背包喂进会话存档镜像。
    rt.registry.saveState('accD').enter(0, <String, Object?>{
      'code': 200,
      'info': <String, Object?>{
        'bag': <String, Object?>{
          'item': {'101000001': {'count': 46}},
          'BagMax': 100,
          'emptyCat': <Map<String, Object?>>[],
        },
      },
    });
    await pumpShell(tester, rt);

    await tester.tap(find.text('背包'));
    await tester.pumpAndSettle();

    expect(find.textContaining('其他道具 1'), findsOneWidget,
        reason: 'dict 形式 item 也要收进分类（别判成「背包为空」）');
    expect(find.text('点券'), findsWidgets, reason: 'dict key 解析出道具名');
    expect(find.text('46'), findsOneWidget, reason: 'count 列');
    expect(find.text('101000001'), findsOneWidget, reason: 'ID 列');
    expect(find.text('背包为空'), findsNothing, reason: 'dict bag 不该显示空态');
  });

  testWidgets('「登录」= 换新 token + 进入默认档（整档读一次）；无「刷新」按钮',
      (tester) async {
    await tester.runAsync(PropsCatalog.load);

    var userAuthCalls = 0;
    final fake = _ProbeSession();
    final rt = await buildRuntime(
      tester,
      accounts: [
        Account(
          id: 'accL',
          label: '主号',
          username: 'u',
          password: 'p',
          uid: 5,
          token: '5|u|旧名|1|s',
          webCookies: const {'USESSIONID': 'abc'},
          defaultSlot: 0,
          slots: [
            SlotInfo(index: 0, status: 1, roleName: '悟空', roleLevel: 30),
          ],
        ),
      ],
      connectGameFn: (acc, st) async {
        fake.connectedTokens.add(acc.token);
        return fake;
      },
      userAuthFn: (sess, username, uid) async {
        userAuthCalls++;
        return '5|u|新名|999|sig9';
      },
    );
    await pumpShell(tester, rt);

    // 官方没有「刷新存档」动作（§0.3）：未登录时背包只提示「选择该档读取」。
    await tester.tap(find.text('背包'));
    await tester.pumpAndSettle();
    expect(find.text('刷新'), findsNothing, reason: '官方无此动作，已删除');
    expect(find.text('该存档未读取 —— 去「账号」页重新选择该档'), findsOneWidget);

    // 回账号页「登录」：换新 token 上线；设了默认档 → 自动进入，**不弹「选择存档」**。
    await tester.tap(find.text('账号'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('登录'));
    await tester.pumpAndSettle();
    expect(find.text('选择存档'), findsNothing, reason: '不再弹选档对话框');
    expect(userAuthCalls, 1, reason: '登录必走免密 user_auth 换新 token');
    expect(fake.connectedTokens, ['5|u|新名|999|sig9'],
        reason: '登录后用新 token 连游戏');
    expect(fake.entryCalls, 1,
        reason: '登录自动进入默认档：整档读一次（官方 EnterRecordCmd）');
    expect(find.byTooltip('退出登录'), findsOneWidget,
        reason: 'P5：在线账号的按钮是退出登录');

    // 背包页已由「进入档」回填。
    await tester.tap(find.text('背包'));
    await tester.pumpAndSettle();
    expect(find.textContaining('其他道具 1'), findsOneWidget,
        reason: '进入档已回填背包（item 桶认不出 isConsume → 落「其他道具」）');

    // 退出登录 → 凭据态回落「未登录」。
    await tester.tap(find.text('账号'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('退出登录'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('登录'), findsOneWidget, reason: '退出后按钮回到登录');
    expect(find.widgetWithText(StatusBadge, '未登录'), findsOneWidget,
        reason: '显式退出后徽章回落「未登录」，不能停在「已登录」');
    // 退出登录 = **全局工作区一并回落**（DEV.md §22「退出登录 / 退出存档 → 清空」）：
    // 状态栏不能再挂着旧账号/旧档，提醒红点的「已看」签名也随之复位。
    expect(find.textContaining('未选择账号'), findsOneWidget,
        reason: '退出登录要清掉全局工作区的账号 + 档');

    // 重登：新会话 = 新存档镜像（官方重登要重新进入默认档）。
    await tester.tap(find.byTooltip('登录'));
    await tester.pumpAndSettle();
    expect(fake.entryCalls, 2, reason: '新会话重新进入默认档（镜像随会话丢弃）');
    expect(fake.connectedTokens, ['5|u|新名|999|sig9', '5|u|新名|999|sig9']);
  });

  testWidgets('登录失败（传输层异常）不显示「已登录」', (tester) async {
    final rt = await buildRuntime(
      tester,
      accounts: [
        Account(
          id: 'accF',
          label: '失败号',
          username: 'u',
          password: 'p',
          uid: 5,
          token: '5|u|名|1|s',
          webCookies: const {'USESSIONID': 'abc'},
        ),
      ],
      connectGameFn: (acc, st) async =>
          throw const SocketException('Connection timed out'),
      userAuthFn: (sess, u, uid) async => '5|u|名|2|s',
    );
    await pumpShell(tester, rt);

    await tester.tap(find.byTooltip('登录'));
    await tester.pumpAndSettle();

    expect(find.widgetWithText(StatusBadge, '已登录'), findsNothing,
        reason: '换 token 成功 ≠ 登录成功（用户反馈缺陷）');
    expect(find.widgetWithText(StatusBadge, '登录失败'), findsOneWidget);
    expect(find.byTooltip('登录'), findsOneWidget, reason: '按钮回到「登录」');
  });

  testWidgets('掉线后徽章显示「离线」（不再绿色已登录）+ 详情顶部离线提示',
      (tester) async {
    final rt = await buildRuntime(tester, accounts: [
      Account(
        id: 'accOff',
        label: '掉线号',
        username: 'u',
        password: 'p',
        uid: 5,
        token: '5|u|名|1|s',
        // 凭据有效（上次登录成功），但本次会话没有在线连接。
        loginState: LoginState.ok,
        slots: [SlotInfo(index: 0, status: 1, roleName: '悟空', roleLevel: 30)],
      ),
    ]);
    await pumpShell(tester, rt);

    expect(find.widgetWithText(StatusBadge, '已登录'), findsNothing,
        reason: '掉线后不能还显示绿色已登录');
    expect(find.widgetWithText(StatusBadge, '离线'), findsOneWidget);
    expect(
      tester.widgetList<Tooltip>(find.byType(Tooltip)).map((t) => t.message),
      contains('连接已断开，点右侧登录重连'),
      reason: '离线徽章要说清怎么办',
    );
    expect(find.textContaining('当前离线'), findsOneWidget,
        reason: '详情顶部提示：下面的存档是上次登录的结果');
  });

  testWidgets('二级密码：havePwd 是布尔 true 也显示解锁按钮（用户反馈的 bug）',
      (tester) async {
    // 真机 `connector.entryHandler.auth` 实测：`user.secondPassword.havePwd`
    // 下发的是**布尔 true**（不是数字 1）。早先 `asInt(...) == 1` 读成 false
    // → 解锁按钮永远不出现（探针 tool/probe_2ndpwd.dart）。
    final fake = _ProbeSession()
      ..authBody = const {
        'code': 200,
        'user': {
          'uid': 5,
          'name': '二级密码号',
          'recordCount': 1,
          'secondPassword': {'havePwd': true},
          'records': [
            {'index': 0, 'status': 1, 'p1': {'name': '悟空', 'level': 30}},
          ],
        },
      };
    final rt = await buildRuntime(
      tester,
      accounts: [
        Account(
          id: 'acc2p',
          label: '二级密码号',
          username: 'u',
          password: 'p',
          secondPassword: '4321',
          uid: 5,
          token: '5|u|名|1|s',
          webCookies: const {'USESSIONID': 'abc'},
        ),
      ],
      connectGameFn: (acc, st) async => fake,
      userAuthFn: (sess, u, uid) async => '5|u|名|1|s2',
    );
    await pumpShell(tester, rt);

    final btn = find.byKey(const ValueKey<String>('account-second-pwd-acc2p'));
    // 登录前没有会话 → 会话内存态不存在，不显示按钮。
    expect(btn, findsNothing, reason: '未上线就没有会话内存态');

    await tester.tap(find.byTooltip('登录'));
    await tester.pumpAndSettle();

    // 登录后立刻出现（依赖 registry.events → accountsProvider 刷新，P4 单点）。
    expect(btn, findsOneWidget,
        reason: '服务端说设了二级密码就必须有按钮（havePwd=true 也要认）');
    expect(find.byTooltip('二级密码：上锁（点解锁）'), findsOneWidget);

    // 解锁：密码进会话内存（一条路由都不发）→ 按钮换「已解锁」样式。
    await tester.tap(btn);
    await tester.pumpAndSettle();
    expect(find.byTooltip('二级密码：已解锁（点上锁）'), findsOneWidget);

    // 账号信息 Tab 的「二级密码状态」跟着变。
    await tester.tap(find.text('账号信息'));
    await tester.pumpAndSettle();
    expect(find.text('二级密码状态'), findsOneWidget);
    expect(find.text('已解锁'), findsOneWidget);

    // 再点一次 = 上锁（清内存）。
    await tester.tap(btn);
    await tester.pumpAndSettle();
    expect(find.text('上锁'), findsOneWidget);
    expect(find.text('已解锁'), findsNothing);
  });

  testWidgets('二级密码：服务端没设 → 不显示解锁按钮，状态显示「未设置」',
      (tester) async {
    // _ProbeSession 默认 authBody 没有 secondPassword 段。
    final fake = _ProbeSession();
    final rt = await buildRuntime(
      tester,
      accounts: [
        Account(
          id: 'accNo2p',
          label: '无二级密码',
          username: 'u',
          password: 'p',
          secondPassword: '4321',
          uid: 5,
          token: '5|u|名|1|s',
          webCookies: const {'USESSIONID': 'abc'},
        ),
      ],
      connectGameFn: (acc, st) async => fake,
      userAuthFn: (sess, u, uid) async => '5|u|名|1|s2',
    );
    await pumpShell(tester, rt);

    await tester.tap(find.byTooltip('登录'));
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey<String>('account-second-pwd-accNo2p')),
      findsNothing,
      reason: '账号里填了密码也无关 —— 只看服务端事实',
    );

    await tester.tap(find.text('账号信息'));
    await tester.pumpAndSettle();
    expect(find.text('未设置'), findsOneWidget);
  });

  testWidgets('存档 Tab：选档即进入该档（官方「选档进入」；换档才重读整档）',
      (tester) async {
    final fake = _ProbeSession()
      ..authBody = const {
        'code': 200,
        'user': {
          'uid': 5,
          'name': '主号',
          'recordCount': 2,
          'records': [
            {'index': 0, 'status': 1, 'p1': {'name': '悟空', 'level': 30}},
            {'index': 1, 'status': 1, 'p1': {'name': '唐僧', 'level': 28}},
          ],
        },
      };
    final rt = await buildRuntime(
      tester,
      accounts: [
        Account(
          id: 'accS',
          label: '双档号',
          username: 'u',
          password: 'p',
          uid: 5,
          token: '5|u|名|1|s',
          webCookies: const {'USESSIONID': 'abc'},
          defaultSlot: 0,
          slots: [
            SlotInfo(index: 0, status: 1, roleName: '悟空', roleLevel: 30),
            SlotInfo(index: 1, status: 1, roleName: '唐僧', roleLevel: 28),
          ],
        ),
      ],
      connectGameFn: (acc, st) async => fake,
      userAuthFn: (sess, u, uid) async => '5|u|名|1|s2',
    );
    await pumpShell(tester, rt);

    await tester.tap(find.byTooltip('登录'));
    await tester.pumpAndSettle();
    expect(fake.entryCalls, 1, reason: '登录自动进入默认档（档0）');

    // 存档 Tab 选档1 → 进入档1（换档 = 读一次整档）。
    await tester.tap(find.text('存档'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('档1'));
    await tester.pumpAndSettle();
    expect(fake.entryCalls, 2, reason: '换档 → 读一次整档');

    // 再选档0 → 切回也进入（官方每次切换都读）。
    await tester.tap(find.text('档0'));
    await tester.pumpAndSettle();
    expect(fake.entryCalls, 3, reason: '切回也是进入（官方同构）');
  });

  testWidgets('未设默认档：登录不自动进入（无弹框），点档才进入', (tester) async {
    final fake = _ProbeSession()
      ..authBody = const {
        'code': 200,
        'user': {
          'uid': 5,
          'name': '无默认',
          'recordCount': 1,
          'records': [
            {'index': 0, 'status': 1, 'p1': {'name': '悟空', 'level': 30}},
          ],
        },
      };
    final rt = await buildRuntime(
      tester,
      accounts: [
        Account(
          id: 'accN',
          label: '无默认',
          username: 'u',
          password: 'p',
          uid: 5,
          token: '5|u|名|1|s',
          webCookies: const {'USESSIONID': 'abc'},
          slots: [
            SlotInfo(index: 0, status: 1, roleName: '悟空', roleLevel: 30),
          ],
        ),
      ],
      connectGameFn: (acc, st) async => fake,
      userAuthFn: (sess, u, uid) async => '5|u|名|1|s2',
    );
    // 初始工作区不选档（= 真实「刚进 App、还没进入过任何档」）：
    // 登录无默认档 → 状态栏该显示「未选档」。
    await pumpShell(tester, rt, selectSlot: false);

    await tester.tap(find.byTooltip('登录'));
    await tester.pumpAndSettle();

    expect(find.text('选择存档'), findsNothing, reason: '不再弹选档对话框');
    expect(fake.entryCalls, 0, reason: '无默认档 → 登录不自动进入任何档');
    expect(find.textContaining('未选档'), findsOneWidget,
        reason: '底部状态栏提示去选档');

    // 点档才进入。
    await tester.tap(find.text('档0'));
    await tester.pumpAndSettle();
    expect(fake.entryCalls, 1, reason: '点档 = 进入该档');
  });

  testWidgets('默认存档：☆ 可设/取消，登录自动进入该档', (tester) async {
    final two = Account(
      id: 'accD',
      label: '双档号',
      username: 'u',
      password: 'p',
      uid: 5,
      token: '5|u|名|1|s',
      slots: [
        SlotInfo(index: 0, status: 1, roleName: '悟空', roleLevel: 45),
        SlotInfo(index: 1, status: 1, roleName: '唐僧', roleLevel: 30),
      ],
    );
    final rt = await buildRuntime(tester, accounts: [two]);
    await pumpShell(tester, rt);

    // 存档 Tab 是默认 Tab：两档的 ☆ 都在。
    expect(find.byTooltip('设为默认存档（登录后自动进入）'), findsNWidgets(2));
    expect(find.text('默认'), findsNothing, reason: '初始未设默认');

    // 把档1 设为默认。
    await tester.tap(find.byTooltip('设为默认存档（登录后自动进入）').last);
    await tester.pumpAndSettle();
    expect(find.text('默认'), findsOneWidget);

    // 再点一次取消。
    await tester.tap(find.byTooltip('取消默认存档'));
    await tester.pumpAndSettle();
    expect(find.text('默认'), findsNothing);
  });

  testWidgets('存档 Tab：删除弹四字确认，输入「确认删除」才可点', (tester) async {
    final two = Account(
      id: 'accE',
      label: '双档号',
      username: 'u5',
      password: 'p',
      uid: 5,
      token: '5|u|名|1|s',
      slots: [
        SlotInfo(
            index: 0, status: 1, roleName: '悟空', roleLevel: 45),
        SlotInfo(
            index: 1, status: 1, roleName: '唐僧', roleLevel: 30),
      ],
    );
    final rt = await buildRuntime(tester, accounts: [two]);
    await pumpShell(tester, rt);
    await tester.tap(find.text('存档'));
    await tester.pumpAndSettle();

    expect(find.byTooltip('删除该档'), findsNWidgets(2),
        reason: '每个有存档的槽一个删除入口（官方：非进入即删除）');

    await tester.tap(find.byTooltip('删除该档').first);
    await tester.pumpAndSettle();

    expect(find.textContaining('“确认删除”四个字'), findsOneWidget,
        reason: '对话框文案对齐官方 WarnBar');
    final confirm = find.widgetWithText(Zm5Button, '删除');
    expect(tester.widget<Zm5Button>(confirm).onPressed, isNull,
        reason: '没输入四字不能确认（WarnBar sureContent 门控）');

    await tester.enterText(find.byType(TextField), '确认删除');
    await tester.pumpAndSettle();
    expect(tester.widget<Zm5Button>(confirm).onPressed, isNotNull,
        reason: '输入「确认删除」解锁');

    await tester.tap(find.widgetWithText(Zm5Button, '取消'));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
  });

  testWidgets('存档 Tab：只剩最后一个存档 → 删除按钮禁用（官方文案）', (tester) async {
    final rt = await buildRuntime(tester, accounts: [acc()]);
    await pumpShell(tester, rt);
    await tester.tap(find.text('存档'));
    await tester.pumpAndSettle();

    expect(find.byTooltip('删除该档'), findsNothing,
        reason: '只剩最后一个存档 → 禁用态换官方文案');
    final btn = tester.widget<IconButton>(find.byWidgetPredicate(
        (w) => w is IconButton && w.tooltip == '最后一个存档不能删除'));
    expect(btn.onPressed, isNull,
        reason: '对齐官方 recordCount==1 拦截（alert 不给进确认框）');
  });

  testWidgets('存档 Tab：空槽给「创建存档」入口，职业选中才可确认', (tester) async {
    await tester.runAsync(CareersCatalog.load);

    final rt = await buildRuntime(tester, accounts: [acc()]);
    await pumpShell(tester, rt);
    await tester.tap(find.text('存档'));
    await tester.pumpAndSettle();

    expect(find.byTooltip('创建存档'), findsOneWidget,
        reason: '只有确定的空槽（档0）给入口；档1有档、档2未探测不给');

    await tester.tap(find.byTooltip('创建存档'));
    await tester.pumpAndSettle();

    expect(find.text('创建存档'), findsWidgets, reason: '对话框标题');
    expect(find.text('孙悟空'), findsWidgets, reason: '职业列表来自 careers.json');
    final confirm = find.widgetWithText(Zm5Button, '创建');
    expect(tester.widget<Zm5Button>(confirm).onPressed, isNull,
        reason: '没选职业不能创建');

    await tester.tap(find.text('孙悟空'));
    await tester.pumpAndSettle();
    expect(tester.widget<Zm5Button>(confirm).onPressed, isNotNull,
        reason: '选中主角色后解锁');

    await tester.tap(find.widgetWithText(Zm5Button, '取消'));
    await tester.pumpAndSettle();
    expect(find.text('创建存档'), findsNothing, reason: '对话框已关');
  });

  testWidgets('背包 Tab：分类叫法对齐官方（幻兽/妖王帖），幻兽按 step 查名',
      (tester) async {
    await tester.runAsync(PropsCatalog.load);

    final cards = Account(
      id: 'accF',
      label: '幻兽号',
      username: 'u6',
      password: 'p',
      uid: 6,
      token: '6|u|名|1|s',
      slots: [
        SlotInfo(index: 0, status: 1, roleName: '悟空', roleLevel: 30),
      ],
    );
    final rt = await buildRuntime(tester, accounts: [cards]);
    // 同上：背包喂进会话存档镜像。
    rt.registry.saveState('accF').enter(0, <String, Object?>{
      'code': 200,
      'info': <String, Object?>{
        'bag': <String, Object?>{
          'fairy': {
            '190010001': {'count': 1, 'step': 3},
          },
          'card': [
            {'id': 200010001, 'count': 1},
          ],
        },
      },
    });
    await pumpShell(tester, rt);

    await tester.tap(find.text('背包'));
    await tester.pumpAndSettle();

    // 二级分类：幻兽单独一档（2026-10-20）；卡牌自成一个「卡牌」tab、
    // 「其他道具」只兜底没归属的桶（2026-10-22 用户拍板拆分）。
    expect(find.textContaining('卡牌 1'), findsOneWidget,
        reason: 'card 桶进「卡牌」二级分类（带计数）');
    expect(find.textContaining('幻兽 1'), findsOneWidget,
        reason: 'fairy 单独进「幻兽」二级分类（带计数）');
    expect(find.textContaining('其他道具 0'), findsOneWidget,
        reason: '兜底档没有东西可放（card 已被「卡牌」收走）');
    expect(find.text('妖王帖'), findsNothing);
    expect(find.textContaining('仙女'), findsNothing);
    expect(find.text('噬魂魔童'), findsOneWidget,
        reason: '幻兽条目按 step=3 查对应阶名（表键 190010001_3）');
    expect(find.text('危月燕'), findsOneWidget, reason: '妖王帖条目查名');

    // 幻兽单独一个二级 tab：等级 / 阶 / 经验列。
    await tester.tap(find.textContaining('幻兽 1'));
    await tester.pumpAndSettle();
    expect(find.text('噬魂魔童'), findsOneWidget);
    expect(find.text('3阶'), findsOneWidget);
    expect(find.text('Lv.1'), findsOneWidget);
  });

  testWidgets('背包 Tab：无背包槽显示空态', (tester) async {
    final noBagRt = await buildRuntime(tester, accounts: [
      Account(
        id: 'accC',
        label: '无背包号',
        username: 'u3',
        password: 'p',
        uid: 3,
        token: '3|u|名|1|s',
        slots: [SlotInfo(index: 0, status: 1, roleName: '唐僧', roleLevel: 20)],
      ),
    ]);
    await pumpShell(tester, noBagRt);
    await tester.tap(find.text('背包'));
    await tester.pumpAndSettle();
    expect(find.text('该存档未读取 —— 去「账号」页重新选择该档'), findsOneWidget);
  });

  testWidgets('背包 Tab（资产子 Tab）：显示点券/元宝等快照数值', (tester) async {
    final a = Account(
      id: 'accG',
      label: '资产号',
      username: 'u7',
      password: 'p',
      uid: 7,
      token: '7|u|名|1|s',
      slots: [SlotInfo(index: 0, status: 1, roleName: '悟空', roleLevel: 30)],
    );
    final rt = await buildRuntime(tester, accounts: [a]);
    await tester.runAsync(() async {
      await rt.snapshots.record(
        'accG:0',
        Snapshot(
          at: DateTime(2026, 1, 1),
          amounts: {'ticket': 1234, 'yuanbao': 88, 'spirit': 5000, 'energy': 100},
        ),
      );
    });
    await pumpShell(tester, rt);

    await tester.tap(find.text('背包'));
    await tester.pumpAndSettle();
    // 内层默认「物品」，切到「资产」子 Tab。
    await tester.tap(find.text('资产'));
    await tester.pumpAndSettle();

    expect(find.text('点券'), findsOneWidget, reason: '资产列标题');
    expect(find.text('1234'), findsOneWidget, reason: '点券快照值');
    expect(find.text('88'), findsOneWidget, reason: '元宝快照值');
    expect(find.text('灵魂'), findsOneWidget, reason: '资产列标题');
    expect(find.text('5000'), findsOneWidget, reason: '灵魂快照值');
  });

  testWidgets('Bug1：点「登录」后右侧面板跟随被登录账号（不再回落第一个）',
      (tester) async {
    final fake = _ProbeSession()
      ..authBody = const {
        'code': 200,
        'user': {
          'uid': 9,
          'name': '二号',
          'recordCount': 1,
          'records': [
            {'index': 0, 'status': 1, 'p1': {'name': '唐僧', 'level': 28}},
          ],
        },
      };
    final rt = await buildRuntime(
      tester,
      accounts: [
        Account(
            id: 'accA',
            label: '一号',
            username: 'ua',
            password: 'p',
            uid: 1,
            token: '1|ua|名|1|s'),
        Account(
            id: 'accB',
            label: '二号',
            username: 'ub',
            password: 'p',
            uid: 9,
            token: '9|ub|名|1|s',
            webCookies: const {'USESSIONID': 'abc'}),
      ],
      connectGameFn: (acc, st) async => fake,
      userAuthFn: (sess, u, uid) async => '9|ub|名|1|s2',
    );
    await pumpShell(tester, rt); // 工作区当前账号 = 第一个（一号）

    // 点「二号」那一行的「登录」（不是第一个账号）。
    await tester.tap(find.descendant(
      of: find.widgetWithText(AccountRow, '二号'),
      matching: find.byTooltip('登录'),
    ));
    await tester.pumpAndSettle();

    // 面板应跟随被登录的「二号」（它登录后读到档0 = 唐僧）。
    expect(find.text('唐僧 Lv.28'), findsOneWidget,
        reason: '登录后面板 = 被登录账号（Bug1：旧实现只看临时 selId → 落回第一个）');
  });

  testWidgets('Bug2：点已选中的账号行不清掉已进入的「当前」档', (tester) async {
    final rt = await buildRuntime(tester, accounts: [acc()]);
    await pumpShell(tester, rt); // 当前账号 = acc1，当前档 = 首个占用档（档1）
    await tester.tap(find.text('存档'));
    await tester.pumpAndSettle();
    expect(find.text('当前'), findsOneWidget, reason: '进入的档带「当前」标记');

    // 点左侧同一账号行（select 同一 id）→ 不该清掉已进入的档。
    await tester.tap(find.text('主号'));
    await tester.pumpAndSettle();
    expect(find.text('当前'), findsOneWidget,
        reason: '点已选中账号 → 保留当前档（Bug2：旧 setAccount 无条件清 slot）');
  });

  testWidgets('Bug3：切页再回来记住当前选择（不回落第一个）', (tester) async {
    final rt = await buildRuntime(tester, accounts: [
      Account(
          id: 'accA',
          label: '一号',
          username: 'ua',
          password: 'p',
          uid: 1,
          token: '1|ua|名|1|s',
          slots: [SlotInfo(index: 0, status: 1, roleName: '悟空', roleLevel: 30)]),
      Account(
          id: 'accB',
          label: '二号',
          username: 'ub',
          password: 'p',
          uid: 2,
          token: '2|ub|名|1|s',
          slots: [SlotInfo(index: 0, status: 1, roleName: '唐僧', roleLevel: 28)]),
    ]);
    await pumpShell(tester, rt); // 当前 = 一号
    expect(find.text('悟空 Lv.30'), findsOneWidget, reason: '初始面板 = 第一个账号');

    // 选第二个账号 → 面板跟随。
    await tester.tap(find.text('二号'));
    await tester.pumpAndSettle();
    expect(find.text('唐僧 Lv.28'), findsOneWidget, reason: '面板跟随所选账号');

    // 切页再回来（控制器 autoDispose 重建）。
    await tester.tap(find.text('日常'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('账号'));
    await tester.pumpAndSettle();
    expect(find.text('唐僧 Lv.28'), findsOneWidget,
        reason: '切页回来记住当前账号（Bug3：旧实现 selId 随 autoDispose 清空 → 落回第一个）');
  });

  testWidgets('Bug3b：选档后切到别的账号再切回，原账号的档还在（不再提示未选档）',
      (tester) async {
    final rt = await buildRuntime(tester, accounts: [
      Account(
          id: 'accA',
          label: '一号',
          username: 'ua',
          password: 'p',
          uid: 1,
          token: '1|ua|名|1|s',
          slots: [SlotInfo(index: 0, status: 1, roleName: '悟空', roleLevel: 30)]),
      Account(
          id: 'accB',
          label: '二号',
          username: 'ub',
          password: 'p',
          uid: 2,
          token: '2|ub|名|1|s',
          slots: [SlotInfo(index: 0, status: 1, roleName: '唐僧', roleLevel: 28)]),
    ]);
    await pumpShell(tester, rt); // 当前 = 一号，已进入档0
    await tester.tap(find.text('存档'));
    await tester.pumpAndSettle();
    expect(find.text('当前'), findsOneWidget, reason: '一号已进入档0');

    // 先点另一个账号，再点回来。
    await tester.tap(find.text('二号'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('一号'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('存档'));
    await tester.pumpAndSettle();

    expect(find.text('当前'), findsOneWidget,
        reason: '切回一号应还原它上次进入的档0（用户报：切回后丢成「未选档」）');
    expect(find.textContaining('未选档'), findsNothing);
  });

  // 安卓实测崩溃链（2026-10-12，模拟器日志 12:54:16–17）：
  //   ① TextEditingController was used after being disposed
  //   ② _dependents.isEmpty: is not true
  //   ③ Tried to build dirty widget in the wrong build scope（element tree 废掉）
  // ③ 一出，App 表现为卡死/白屏，只能强杀 —— 即用户看到的「崩溃」。
  testWidgets('添加账号：保存后的关闭动画期间不得再碰已销毁的 controller', (tester) async {
    final rt = await buildRuntime(tester);
    await pumpShell(tester, rt);

    // 安卓特有前置：输入框有焦点 → 软键盘弹出（viewInsets 非零）。
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    await tester.pump();

    await tester.tap(find.byKey(const ValueKey<String>('accounts-add')));
    await tester.pumpAndSettle();
    final fields = find.byType(TextField);
    expect(fields, findsNWidgets(4),
        reason: '显示名 / 4399 账号 / 4399 密码 / 游戏二级密码（可选）');
    await tester.enterText(fields.at(0), '崩溃复现');
    await tester.enterText(fields.at(1), 'user1');
    await tester.enterText(fields.at(2), 'pass1');

    await tester.tap(find.text('保存'));
    await tester.pump(); // pop 生效 → showDialog 的 Future 完成 → 实现里立刻 dispose

    // 关闭过渡还在播（约 150ms），此时**软键盘收起** → MediaQuery(viewInsets) 变化
    // → 整棵树重建 → 对话框里的 AnimatedWidget 走 didUpdateWidget → addListener。
    // Windows 没有软键盘，所以这条重建路径不会触发 —— 正是「只在安卓崩」的原因。
    tester.view.viewInsets = FakeViewPadding.zero;
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 100));

    expect(tester.takeException(), isNull,
        reason: '关闭动画仍在播放时 dispose controller，会把 element tree 打坏');

    // 等关闭过渡播完（对话框彻底离开树），再确认账号真的落库了。
    await tester.pumpAndSettle();
    expect(find.text('崩溃复现'), findsOneWidget, reason: '账号确实保存下来了');
  });
}

/// 测试用：不吃时间的空定时器（心跳在 UI 测试里不必真跑）。
class _NoopTimer implements Timer {
  @override
  void cancel() {}
  @override
  bool get isActive => false;
  @override
  int get tick => 0;
}
