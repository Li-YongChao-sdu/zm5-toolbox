import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/core/clock.dart';
import 'package:zm5/core/logger.dart';
import 'package:zm5/data/repos.dart';
import 'package:zm5/data/store.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/domain/plan.dart';
import 'package:zm5/domain/run.dart';
import 'package:zm5/engine/events.dart';
import 'package:zm5/engine/gate.dart';
import 'package:zm5/game/session.dart';
import 'package:zm5/protocol/codec.dart' show Msg;
import 'package:zm5/services/account_service.dart';
import 'package:zm5/services/run_service.dart';
import 'package:zm5/services/session_registry.dart';
import 'package:zm5/services/snapshot_service.dart';

/// 连接在飞追踪：并发语义的断言全靠它。
///
/// 顶号 bug 的形态 = 同一账号同时有 ≥2 条连接（同 token 双连接，服务端
/// 互踢，其中一个掉线）。
class _Track {
  int inFlight = 0;
  int maxInFlight = 0;
  final Map<String, int> perAccount = <String, int>{};
  int maxPerAccount = 0;

  void open(String id) {
    inFlight++;
    if (inFlight > maxInFlight) maxInFlight = inFlight;
    final n = (perAccount[id] ?? 0) + 1;
    perAccount[id] = n;
    if (n > maxPerAccount) maxPerAccount = n;
  }

  void release(String id) {
    inFlight--;
    perAccount[id] = (perAccount[id] ?? 1) - 1;
  }
}

/// 假会话：open/close 记账；可选把 `entry` 挂起（[hold]）来制造并发窗口。
///
/// P5：`closed` 流 + `isClosed` 必须实现（SessionRegistry 订阅断线事件）。
class _TrackedSession implements GameSession {
  _TrackedSession(this._track, this._id, [this._hold]);

  final _Track _track;
  final String _id;
  final Future<void>? _hold;

  final StreamController<String> _closed = StreamController<String>.broadcast();
  bool _isClosed = false;

  /// 经 `request` 发出的业务路由（验证「零每步 entry」等发包形态）。
  final List<String> sentRoutes = <String>[];

  /// 整档读取次数（验证「进入档」幂等：官方会话内只读一次）。
  int entryCalls = 0;

  @override
  bool get isClosed => _isClosed;

  @override
  Stream<String> get closed => _closed.stream;

  @override
  Stream<Msg> get pushes => const Stream<Msg>.empty();

  @override
  Object? authBody = const {
    'code': 200,
    'user': {
      'uid': 1,
      'name': '号',
      'recordCount': 2,
      'records': [
        {
          'index': 0,
          'status': 1,
          'p1': {'name': '甲', 'level': 10}
        },
        {
          'index': 1,
          'status': 1,
          'p1': {'name': '乙', 'level': 10}
        },
      ],
    },
  };

  @override
  int slot = 0;

  @override
  Future<Object?> entry({int index = 0}) async {
    entryCalls++;
    slot = index;
    final h = _hold;
    if (h != null) await h;
    return const {
      'code': 200,
      'info': <String, Object?>{
        // 在联盟里 → 「联盟贡献」可执行（`inUnion` 规则要求 `league.leagueId` 非空）。
        'league': <String, Object?>{'leagueId': '1'},
      },
    };
  }

  @override
  Future<Object?> request(String route, Object? body,
      {Duration timeout = const Duration(seconds: 20),
      bool skipSecondPassword = false}) async {
    sentRoutes.add(route);
    return const {'code': 200};
  }

  @override
  Future<void> close() async {
    if (_isClosed) return;
    _isClosed = true;
    _track.release(_id);
    if (!_closed.isClosed) _closed.add('本地关闭');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('假会话不碰成员');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tmp;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('zm5_runs');
  });

  tearDown(() {
    try {
      tmp.deleteSync(recursive: true);
    } on Object {
      /* Windows 上偶发占用，忽略 */
    }
  });

  Future<RunService> build({
    required SessionConnector connector,
    int concurrency = 3,
  }) async {
    final store = JsonStore('${tmp.path}${Platform.pathSeparator}store.json');
    await store.load();
    final repos = JsonRepos(store);
    final settings = SettingsRepo(store)..concurrency = concurrency;
    final log = Logger()..minLevel = LogLevel.error;
    return RunService(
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
      registry: SessionRegistry(connector: connector, log: log),
    );
  }

  Account acc(String id) => Account(
        id: id,
        label: '号$id',
        username: 'u$id',
        password: 'p',
        slots: [
          SlotInfo(index: 0, status: 1, roleName: '甲', roleLevel: 10),
          SlotInfo(index: 1, status: 1, roleName: '乙', roleLevel: 10),
        ],
      );

  /// 未知任务类型：pipeline 记一步失败就过（不发包、不依赖网络）。
  List<PlanStep> steps(String seed) => [PlanStep(taskType: 'fake.$seed')];

  group('runMany 并发语义（P5 长连接）', () {
    test('同账号两档：一条连接串起两档，跑完不关（保持在线），退出才断', () async {
      final track = _Track();
      final a = acc('A');
      final svc = await build(
        concurrency: 3,
        connector: (acct, {bool freshLogin = false}) async {
          track.open(acct.id);
          return _TrackedSession(track, acct.id);
        },
      );

      await svc.runMany(targets: [
        RunTarget(account: a, slot: 0, steps: steps('a0')),
        RunTarget(account: a, slot: 1, steps: steps('a1')),
      ]);

      expect(track.maxPerAccount, 1,
          reason: '并发只能在账号层：同一账号的档位必须串行，否则同 token 两条连接，'
              '其中一个会被服务端顶号踢下线');
      expect(svc.completed, 2, reason: '两个档位都要跑到（串行 ≠ 少跑）');
      expect(track.inFlight, 1, reason: 'P5：执行完**不关**连接，账号保持在线');
      expect(svc.registry.isOnline('A'), isTrue);

      await svc.registry.closeAll();
      expect(track.inFlight, 0, reason: '只有退出登录/应用退出才断开');
    });

    test('离线账号执行 = 隐式自动上线（P5-Q1A），连接器只被调一次', () async {
      final track = _Track();
      final calls = <String>[];
      final a = acc('A');
      final svc = await build(
        concurrency: 1,
        connector: (acct, {bool freshLogin = false}) async {
          calls.add('${acct.id}:fresh=$freshLogin');
          track.open(acct.id);
          return _TrackedSession(track, acct.id);
        },
      );

      await svc.runMany(targets: [
        RunTarget(account: a, slot: 0, steps: steps('a0')),
        RunTarget(account: a, slot: 1, steps: steps('a1')),
      ]);

      expect(calls, ['A:fresh=false'], reason: '隐式上线走 hadToken 快路径，且两档共用一次');
      expect(svc.registry.isOnline('A'), isTrue);
      await svc.registry.closeAll();
    });

    test('上线失败：原样上抛、**只连一次**（不重试，DEV.md §0.1）', () async {
      var calls = 0;
      final a = acc('A');
      final svc = await build(
        concurrency: 1,
        connector: (acct, {bool freshLogin = false}) async {
          calls++;
          throw StateError('连不上');
        },
      );

      // 连接失败不炸整批：目标记一次失败，跑完返回（P1：不重试，只日志）。
      final results = await svc.runMany(targets: [
        RunTarget(account: a, slot: 0, steps: steps('a0')),
      ]);

      expect(calls, 1,
          reason: '「连接失败重连 1 次」已删（DEV.md §0.1：现在不做，不留代码位）'
              '—— 一次失败只连一次，失败即上抛');
      expect(svc.completed, 1);
      expect(results, isEmpty, reason: '连不上就没有 Run 结果');
      await svc.registry.closeAll();
    });

    test('已在线账号执行直接复用，不再新建连接', () async {
      final track = _Track();
      final a = acc('A');
      final svc = await build(
        concurrency: 1,
        connector: (acct, {bool freshLogin = false}) async {
          track.open(acct.id);
          return _TrackedSession(track, acct.id);
        },
      );

      await svc.registry.login(a);
      expect(track.inFlight, 1);

      await svc.runMany(targets: [
        RunTarget(account: a, slot: 0, steps: steps('x')),
        RunTarget(account: a, slot: 1, steps: steps('y')),
      ]);

      expect(track.perAccount['A'], 1, reason: '复用同一条在线连接');
      expect(track.inFlight, 1, reason: '跑完仍在线');
      await svc.registry.closeAll();
      expect(track.inFlight, 0);
    });

    test('跨账号仍可并发：账号 A 挂着时账号 B 必须能连上（不能全局串行化）', () async {
      final track = _Track();
      final holdA = Completer<void>();
      final bConnected = Completer<void>();
      final svc = await build(
        concurrency: 2,
        connector: (acct, {bool freshLogin = false}) async {
          track.open(acct.id);
          if (acct.id == 'A') return _TrackedSession(track, 'A', holdA.future);
          bConnected.complete();
          return _TrackedSession(track, 'B');
        },
      );

      final future = svc.runMany(targets: [
        RunTarget(account: acc('A'), slot: 0, steps: steps('a')),
        RunTarget(account: acc('B'), slot: 0, steps: steps('b')),
      ]);

      await bConnected.future.timeout(
        const Duration(seconds: 5),
        onTimeout: () => throw StateError('A 还挂着时 B 必须能连上 —— 并发被错误地全局串行化了'),
      );
      expect(track.inFlight, 2, reason: '两条连接同时在飞（账号级并发）');
      expect(track.maxInFlight, 2);

      holdA.complete();
      await future;
      expect(svc.completed, 2);
      expect(track.inFlight, 2, reason: 'P5：两个账号都保持在线，不因跑完断开');
      await svc.registry.closeAll();
      expect(track.inFlight, 0, reason: '应用退出统一断开');
    });
  });

  group('官方「进入档」模型（整档只读一次，无每步 entry）', () {
    test('进入档读一次整档（+师徒探测），同档重跑不重读', () async {
      final track = _Track();
      _TrackedSession? ses;
      final svc = await build(
        concurrency: 1,
        connector: (acct, {bool freshLogin = false}) async {
          track.open(acct.id);
          final s = _TrackedSession(track, acct.id);
          ses = s;
          return s;
        },
      );

      final a = acc('A');
      await svc.runMany(targets: [
        RunTarget(
          account: a,
          slot: 0,
          steps: [PlanStep(taskType: 'union_devote')],
        ),
      ]);

      expect(ses!.entryCalls, 1, reason: '进入档：整档读一次（官方 EnterRecordCmd）');
      expect(
          ses!.sentRoutes,
          [
            'scene.mailHandler.getAllMail',
            'scene.shopHandler.getMysteryShop',
            'scene.activityHandler.getDouble11Data',
            'scene.apprenticeshipHandler.getApprenticeshipSimpleData',
            // 我们额外加的黑市快照：进档只 1 条（P0 偏差，§8.8）
            'scene.shopHandler.getBlackMarket',
            // 许愿池状态：进档多读 1 条（只读、不落盘；DEVIATIONS #14）
            'scene.activityHandler.getWishPoolInfo',
            // 天树王翼链状态：进档多读 1 条（只读、不落盘；DEVIATIONS #15）
            'scene.copyHandler.getDungeonWingId',
            // 联盟药园状态：进档多读 1 条（只读、不落盘；DEVIATIONS #19）
            'scene.gardenHandler.getGardenInfo',
            // 竞技场 / 斗宠**不再补读**（「本周已打」在进档整档里，2026-10-15 实测定案）。
            'scene.leagueHandler.leagueDevote',
          ],
          reason: '进入档补拉官方 4 条 + 黑市 1 条 + 许愿池 1 条 + 翼链 1 条后只发任务本身');
      expect(ses!.sentRoutes.contains('connector.entryHandler.entry'), isFalse,
          reason: '整档只走 session.entry，不经业务回包通道');

      // 同账号同档再跑：已在场 → 不重读整档（幂等）。
      await svc.runMany(targets: [
        RunTarget(
          account: a,
          slot: 0,
          steps: [PlanStep(taskType: 'union_devote')],
        ),
      ]);
      expect(ses!.entryCalls, 1, reason: '已在场 → 不重读整档（官方同构）');
      await svc.registry.closeAll();
    });
  });

  // 用户 2026-10-30：停止信号只有 `stopRequested` 一个来源，`runMany` 开头清零。
  // 这里钉住「余下目标不再执行」和「下一次运行信号已复位」两条外部可见行为。
  group('用户停止（单点信号）', () {
    test('停止后余下目标不执行；下一次执行的信号已复位', () async {
      final track = _Track();
      final a = acc('A');
      final svc = await build(
        concurrency: 1,
        connector: (acct, {bool freshLogin = false}) async {
          track.open(acct.id);
          return _TrackedSession(track, acct.id);
        },
      );

      // 第一步结算后「用户点了停止」——等价于停在两个目标之间。
      svc.onStepSettled = ({
        required Account account,
        required int slot,
        required Plan plan,
        required PlanStep step,
        required bool completed,
        required bool pending,
        required bool blocked,
        required bool skipped,
        required bool ok,
        required bool hasNextCheck,
        bool? direct,
      }) {
        svc.stop();
      };

      final results = await svc.runMany(targets: [
        RunTarget(
          account: a,
          slot: 0,
          steps: [
            PlanStep(taskType: 'union_devote'),
            PlanStep(taskType: 'union_devote'),
          ],
        ),
        RunTarget(account: a, slot: 1, steps: [
          PlanStep(taskType: 'union_devote'),
        ]),
      ]);

      expect(results, hasLength(1), reason: '第 2 个目标一个包都不发，也不进结果');
      expect(svc.completed, 1, reason: '进度不许把没跑的目标算成已完成');
      expect(results.single.stopped, isTrue, reason: '方案头 / 收尾要说「已停止」');
      expect(results.single.steps, hasLength(1),
          reason: '第 1 个目标的第 2 步不再开始');
      expect(results.single.steps.single.ok, isTrue,
          reason: '正在跑的那一步照常结算（不是失败）');
      expect(svc.running, isFalse);
      expect(svc.stopRequested, isTrue, reason: '本次运行内信号保持置位');

      // 下一次运行：`runMany` 开头清零 → 不受上一次影响，能正常跑完。
      svc.onStepSettled = null;
      final again = await svc.runMany(targets: [
        RunTarget(account: a, slot: 0, steps: [
          PlanStep(taskType: 'union_devote'),
        ]),
      ]);
      expect(again, hasLength(1));
      expect(again.single.stopped, isFalse);
      expect(again.single.steps, hasLength(1));
      expect(svc.stopRequested, isFalse, reason: 'stopRequested 已复位');
      await svc.registry.closeAll();
    });
  });
}
