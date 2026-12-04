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
import 'package:zm5/services/bag_ops.dart';
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/services/props_catalog.dart';
import 'package:zm5/services/run_service.dart';
import 'package:zm5/services/session_registry.dart';
import 'package:zm5/services/snapshot_service.dart';
import 'package:zm5/tasks/service/executability_engine.dart';
import 'package:zm5/ui/theme.dart';
import 'package:zm5/ui/widgets/bag_pane.dart';
import 'package:zm5/ui/widgets/zm5_button.dart';

/// 背包面板：二级分类 tab（仓库不再是独立 tab）、官方口径的道具菜单、
/// 嵌在 tab 行里的跨分类搜索、一键入库/入包。

class _EphemeralStore extends JsonStore {
  _EphemeralStore(super.path);

  @override
  Future<void> save() async {}
}

/// 假 `BagOps`：只替换要测的那条动作，忽略在线会话直接给结果
/// （真 `BagOps` 不发包就返回「请先登录该账号」，测不到成功路径）。
class _FakeBagOps extends BagOps {
  _FakeBagOps({required super.registry, required super.repos});

  @override
  Future<BagOpResult> sell(
    String accountId, {
    required int slot,
    required String type,
    required Map<String, Object?> entry,
    int count = 1,
  }) async =>
      const BagOpResult(ok: true, message: '已出售');
}

/// 记录 `use` 调用的假 `BagOps`（验证「选动作触发对应操作」）。
class _RecordingBagOps extends BagOps {
  _RecordingBagOps({required super.registry, required super.repos});

  final List<String> useCalls = <String>[];

  @override
  Future<BagOpResult> use(
    String accountId, {
    required int slot,
    required String itemId,
    int count = 1,
    int index = 0,
  }) async {
    useCalls.add(itemId);
    return const BagOpResult(ok: true, message: '已使用');
  }
}

/// 记录 `sell` 数量的假 `BagOps`（验证「出售自选数量」，官方 `SellItemCmd` 数量面板）。
class _SellRecordingBagOps extends BagOps {
  _SellRecordingBagOps({required super.registry, required super.repos});

  final List<int> sellCounts = <int>[];

  @override
  Future<BagOpResult> sell(
    String accountId, {
    required int slot,
    required String type,
    required Map<String, Object?> entry,
    int count = 1,
  }) async {
    sellCounts.add(count);
    return const BagOpResult(ok: true, message: '已出售');
  }
}

void main() {
  late Directory tmp;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('zm5_bagpane');
  });

  tearDown(() {
    try {
      tmp.deleteSync(recursive: true);
    } on Object {
      /* Windows 偶发占用 */
    }
  });

  /// 建一个**离线** runtime，外加它内部的 repos / registry
  /// （后两者给测试注入假 `BagOps` 用）。
  Future<({AppRuntime rt, JsonRepos repos, SessionRegistry registry})>
      buildRuntime(WidgetTester tester) async {
    late AppRuntime rt;
    late JsonRepos outRepos;
    late SessionRegistry outRegistry;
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
      outRepos = repos;
      outRegistry = registry;
    });
    return (rt: rt, repos: outRepos, registry: outRegistry);
  }

  Future<void> pumpPane(
    WidgetTester tester, {
    required AppRuntime rt,
    required Account account,
    Object? propTable,
    Object? commonTable,
    BagOps? ops,
    Size size = const Size(1440, 900),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          runtimeProvider.overrideWithValue(rt),
          bagPropTableProvider.overrideWithValue(propTable),
          bagCommonTableProvider.overrideWithValue(commonTable),
          if (ops != null) bagOpsProvider.overrideWithValue(ops),
        ],
        child: MaterialApp(
          theme: buildTheme(),
          home: Scaffold(body: BagPane(account: account, slotIndex: 0)),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 50));
  }

  /// 建账号 + **进档一次**：背包喂进**会话存档镜像**（背包的唯一权威源 §0.3）
  /// —— 面板读的就是镜像，不再有 `SlotInfo.bag` 副本（2026-10-17 收口）。
  Account accWithBag(SessionRegistry reg, Map<String, Object?> bag) {
    reg.saveState('acc1').enter(0, <String, Object?>{
      'code': 200,
      'info': <String, Object?>{'bag': bag},
    });
    return Account(
      id: 'acc1',
      label: '主号',
      username: 'u',
      password: 'p',
      uid: 1,
      token: '1|u|名|1|s',
      slots: [SlotInfo(index: 0, status: 1, roleName: '悟空', roleLevel: 60)],
    );
  }

  /// 用道具名表里**真实存在**的名字断言，避免写死（表更新时不用改测试）。
  String nameOf(String id) => PropsCatalog.instance.nameOf(id)!;

  testWidgets('点道具弹出菜单：按 isSell/isUse 启停（官方 MenuManager.as:433/441）',
      (tester) async {
    await tester.runAsync(PropsCatalog.load);
    final rt = (await buildRuntime(tester)).rt;
    const propTable = <String, Object?>{
      // isUse=0 → 「使用」置灰；isSell=1 → 「出售」可用。
      '101000001': {'propSubType': 0, 'isUse': 0, 'isSell': 1, 'isBatch': 0},
      // isUse=1 → 「使用」可用；isSell=0 → 「出售」置灰。
      '101000002': {'propSubType': 0, 'isUse': 1, 'isSell': 0, 'isBatch': 0},
    };
    final acc = accWithBag(rt.registry, <String, Object?>{
      'item': <String, Object?>{
        '101000001': {'id': '101000001', 'count': 46, 'type': 'item'},
        '101000002': {'id': '101000002', 'count': 2, 'type': 'item'},
      },
    });
    await pumpPane(tester, rt: rt, account: acc, propTable: propTable);

    // 点 isUse=0/isSell=1 的那件。
    await tester.tap(find.text(nameOf('101000001')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('bag-menu-use')), findsOneWidget);
    expect(find.byKey(const Key('bag-menu-sell')), findsOneWidget);
    expect(
      tester.widget<ListTile>(find.byKey(const Key('bag-menu-use'))).enabled,
      isFalse,
      reason: 'isUse==0 禁「使用」',
    );
    expect(
      tester.widget<ListTile>(find.byKey(const Key('bag-menu-sell'))).enabled,
      isTrue,
    );

    // 关掉菜单（点遮罩空白处，不触发任何动作），再点 isUse=1/isSell=0 的那件。
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    await tester.tap(find.text(nameOf('101000002')));
    await tester.pumpAndSettle();
    expect(
      tester.widget<ListTile>(find.byKey(const Key('bag-menu-use'))).enabled,
      isTrue,
      reason: 'isUse==1 可用',
    );
    expect(
      tester.widget<ListTile>(find.byKey(const Key('bag-menu-sell'))).enabled,
      isFalse,
      reason: 'isSell==0 禁「出售」',
    );
  });

  testWidgets('出售：先弹数量面板（官方 SellItemCmd 的 sellCountPanel），按所选数量发',
      (tester) async {
    await tester.runAsync(PropsCatalog.load);
    final rig = await buildRuntime(tester);
    const propTable = <String, Object?>{
      '101000001': {'propSubType': 0, 'isUse': 1, 'isSell': 1, 'isBatch': 0},
    };
    final acc = accWithBag(rig.registry, <String, Object?>{
      'item': <String, Object?>{
        '101000001': {'id': '101000001', 'count': 5, 'type': 'item'},
      },
    });
    final ops = _SellRecordingBagOps(registry: rig.registry, repos: rig.repos);
    await pumpPane(tester,
        rt: rig.rt, account: acc, propTable: propTable, ops: ops);

    await tester.tap(find.text(nameOf('101000001')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('bag-menu-sell')));
    await tester.pumpAndSettle();

    // 官方数量面板：默认满叠（5）、范围 1..5，可改小。
    expect(find.text('数量（最多 5）'), findsOneWidget,
        reason: '出售也要能自选数量，不是只能整叠全卖');
    await tester.enterText(
      find.descendant(
          of: find.byType(AlertDialog), matching: find.byType(TextField)),
      '2',
    );
    await tester.tap(find.widgetWithText(Zm5Button, '出售'));
    await tester.pumpAndSettle();

    expect(ops.sellCounts, <int>[2], reason: '发出去的是选的 2，不是整叠 5');
  });

  testWidgets('搜索入口藏在 tab 行里：点开 → 跨分类搜 → 叉号清除并收起',
      (tester) async {
    await tester.runAsync(PropsCatalog.load);
    final rt = (await buildRuntime(tester)).rt;
    const propTable = <String, Object?>{
      '101000001': {'propSubType': 0, 'isUse': 1, 'isSell': 1, 'isBatch': 0, 'isConsume': 0},
      '101000002': {'propSubType': 0, 'isUse': 1, 'isSell': 1, 'isBatch': 0, 'isConsume': 1},
      '101000003': {'propSubType': 0, 'isUse': 1, 'isSell': 1, 'isBatch': 0, 'isConsume': 1},
    };
    final acc = accWithBag(rt.registry, <String, Object?>{
      'item': <String, Object?>{
        '101000001': {'id': '101000001', 'count': 46, 'type': 'item', 'isConsume': 0},
      },
      'warehouseItem': <String, Object?>{
        '101000003': {'id': '101000003', 'count': 9, 'type': 'item', 'isConsume': 1},
      },
    });
    await pumpPane(tester, rt: rt, account: acc, propTable: propTable);

    // 默认：搜索框没展开，仓库里那件看不见（当前分类是「全部」→ 其实可见）…
    expect(find.byKey(const ValueKey<String>('bag-search')), findsNothing);

    // 先切到「材料」分类 → 仓库·消耗品里那件不在当前分类里。
    await tester.tap(find.textContaining('材料 1'));
    await tester.pumpAndSettle();
    expect(find.text(nameOf('101000001')), findsOneWidget);
    expect(find.text(nameOf('101000003')), findsNothing);

    // 搜索展开后**跨分类**搜 → 命中仓库里的那件。
    await tester.tap(find.byKey(const ValueKey<String>('bag-search-toggle')));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.byKey(const ValueKey<String>('bag-search')), '101000003');
    await tester.pumpAndSettle();
    expect(find.text(nameOf('101000003')), findsOneWidget,
        reason: '搜索跨二级分类');

    // 叉号一直有：点了清除并收起。
    expect(find.byKey(const ValueKey<String>('bag-search-clear')),
        findsOneWidget);
    await tester.tap(find.byKey(const ValueKey<String>('bag-search-clear')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('bag-search')), findsNothing);
    expect(find.text(nameOf('101000001')), findsOneWidget,
        reason: '收起后回到二级分类视图（材料）');
  });

  testWidgets('仓库不再是独立 tab，仓库道具并进「仓库·消耗品」二级分类',
      (tester) async {
    await tester.runAsync(PropsCatalog.load);
    final rt = (await buildRuntime(tester)).rt;
    const propTable = <String, Object?>{
      '101000002': {'propSubType': 0, 'isUse': 1, 'isSell': 1, 'isBatch': 0, 'isConsume': 1},
      '101000003': {'propSubType': 0, 'isUse': 1, 'isSell': 1, 'isBatch': 0, 'isConsume': 1},
    };
    final acc = accWithBag(rt.registry, <String, Object?>{
      'item': <String, Object?>{
        '101000002': {'id': '101000002', 'count': 1, 'type': 'item', 'isConsume': 1},
      },
      'warehouseItem': <String, Object?>{
        '101000003': {'id': '101000003', 'count': 9, 'type': 'item', 'isConsume': 1},
      },
      'superWareHouseItem': <String, Object?>{
        '101000002': {'id': '101000002', 'count': 4, 'type': 'item', 'isConsume': 1},
      },
    });
    await pumpPane(tester, rt: rt, account: acc, propTable: propTable);

    // 一级 tab 只有「物品 / 资产」。
    expect(find.text('仓库'), findsNothing);
    expect(find.widgetWithText(Tab, '物品'), findsOneWidget);
    expect(find.widgetWithText(Tab, '资产'), findsOneWidget);

    // 二级分类里两个仓库档位都在。
    expect(find.textContaining('仓库·材料'), findsOneWidget);
    expect(find.textContaining('仓库·消耗品'), findsOneWidget);

    // 一键入库/入包 = 工具条右侧的小图标按钮（不再占据一整行文字）。
    expect(find.byKey(const ValueKey<String>('bag-sync-warehouse')),
        findsOneWidget);
    expect(find.byKey(const ValueKey<String>('bag-sync-bag')), findsOneWidget);
    expect(find.text('一键入库'), findsNothing, reason: '改成图标按钮，无文字');
    expect(find.text('一键入包'), findsNothing);

    // 切到「仓库·消耗品」→ 仓库里那件可见（超级仓库桶不混进来：计数是 1）。
    await tester.tap(find.textContaining('仓库·消耗品'));
    await tester.pumpAndSettle();
    expect(find.text(nameOf('101000003')), findsOneWidget);
  });

  testWidgets('仓库里的道具只能「取出」（官方仓库道具也没有出售/使用/锁定）',
      (tester) async {
    await tester.runAsync(PropsCatalog.load);
    final rt = (await buildRuntime(tester)).rt;
    const propTable = <String, Object?>{
      '101000003': {'propSubType': 0, 'isUse': 1, 'isSell': 1, 'isBatch': 0, 'isConsume': 1},
    };
    final acc = accWithBag(rt.registry, <String, Object?>{
      'warehouseItem': <String, Object?>{
        '101000003': {'id': '101000003', 'count': 9, 'type': 'item', 'isConsume': 1},
      },
    });
    await pumpPane(tester, rt: rt, account: acc, propTable: propTable);

    await tester.tap(find.textContaining('仓库·消耗品'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(nameOf('101000003')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('bag-menu-fromWarehouse')), findsOneWidget);
    expect(find.byKey(const Key('bag-menu-sell')), findsNothing);
    expect(find.byKey(const Key('bag-menu-use')), findsNothing);
    expect(find.byKey(const Key('bag-menu-lock')), findsNothing);
  });

  testWidgets('官方菜单没有路由的类型（时装）不画任何菜单项', (tester) async {
    await tester.runAsync(PropsCatalog.load);
    final rt = (await buildRuntime(tester)).rt;
    final acc = accWithBag(rt.registry, <String, Object?>{
      'fashion': <String, Object?>{
        '101000001': {'id': '101000001', 'count': 1, 'entityId': 'F1'},
      },
    });
    await pumpPane(tester, rt: rt, account: acc);

    // 时装自成一个「时装」二级 tab（2026-10-22 从「其他道具」拆出）。
    final fashionTab = find.byKey(const ValueKey<String>('bag-group-fashion'));
    await tester.ensureVisible(fashionTab);
    await tester.tap(fashionTab);
    await tester.pumpAndSettle();
    await tester.tap(find.text(nameOf('101000001')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('bag-menu-use')), findsNothing);
    expect(find.byKey(const Key('bag-menu-sell')), findsNothing);
    expect(find.byKey(const Key('bag-menu-lock')), findsNothing);
    expect(find.text('这件道具没有可执行的操作'), findsOneWidget);
  });

  testWidgets('灵符 tab 显示当前词条与战力（按 PowerAttribute 系数）', (tester) async {
    await tester.runAsync(PropsCatalog.load);
    final rt = (await buildRuntime(tester)).rt;
    final acc = accWithBag(rt.registry, <String, Object?>{
      'rune': <String, Object?>{
        'R1': <String, Object?>{
          'type': 'rune',
          'id': '401001001',
          'entityId': 'R1',
          'hit': 30,
          'critical': 10,
        },
      },
    });
    await pumpPane(tester, rt: rt, account: acc);

    final runeTab = find.byKey(const ValueKey<String>('bag-group-rune'));
    await tester.ensureVisible(runeTab);
    await tester.tap(runeTab);
    await tester.pumpAndSettle();

    expect(find.text('词条'), findsOneWidget);
    expect(find.text('战力'), findsOneWidget);
    // 命中 30×4 + 暴击 10×6 = 180（PowerAttribute 默认系数）。
    expect(find.text('命中 +30；暴击 +10'), findsOneWidget);
    expect(find.text('180'), findsOneWidget);
  });

  // 19 档在 1000 宽窗口放不下 → CompactTabBar 必然出现「往后翻」箭头；
  // 点到头之后最后的「其他道具」chip 能滚进可视区并被点中
  // （横向滚动桌面不好操作，翻页全靠箭头 —— 见 compact_tab_bar.dart）。
  testWidgets('19 档 tab 条放不下 → 箭头翻页能点到最后的「其他道具」', (tester) async {
    await tester.runAsync(PropsCatalog.load);
    final rt = (await buildRuntime(tester)).rt;
    // 一件兜底桶道具（`maze` 仍是兜底档）：选中「其他道具」后它应该出现在
    // 列表里（证明 tap 真命中）。
    final acc = accWithBag(rt.registry, <String, Object?>{
      'maze': <String, Object?>{
        '101000001': {'id': '101000001', 'count': 1},
      },
    });
    await pumpPane(
      tester,
      rt: rt,
      account: acc,
      size: const Size(1000, 900),
    );
    await tester.pumpAndSettle();

    // 放不下 → 两端箭头都渲染（左箭头此时到头置灰）。
    final leftArrow =
        find.byKey(const ValueKey<String>('bag-group-arrow-left'));
    final rightArrow =
        find.byKey(const ValueKey<String>('bag-group-arrow-right'));
    expect(leftArrow, findsOneWidget);
    expect(rightArrow, findsOneWidget);
    expect(tester.widget<IconButton>(rightArrow).onPressed, isNotNull,
        reason: '没滚到头，右箭头可用');

    // 反复点右箭头，直到最后的「其他道具」chip 完整进入可视区。
    final miscChip = find.byKey(const ValueKey<String>('bag-group-misc'));
    bool chipVisible() {
      final r = tester.getRect(miscChip);
      return r.left >= 0 && r.right <= 1000;
    }

    for (var i = 0; i < 30 && !chipVisible(); i++) {
      await tester.tap(rightArrow);
      await tester.pumpAndSettle();
    }
    expect(chipVisible(), isTrue, reason: '点右箭头应能翻页到「其他道具」');

    // 点中最后的 chip → 切到「其他道具」分类 → 兜底桶里那件显示出来。
    await tester.tap(miscChip);
    await tester.pumpAndSettle();
    expect(find.text(nameOf('101000001')), findsOneWidget,
        reason: '选「其他道具」后兜底桶（maze）里的道具要显示');
  });

  testWidgets('未进档（bag == null）：物品页给提示、不铺空表', (tester) async {
    await tester.runAsync(PropsCatalog.load);
    final rt = (await buildRuntime(tester)).rt;
    final acc = Account(
      id: 'acc2',
      label: '未进档',
      username: 'u',
      password: 'p',
      uid: 2,
      token: '2|u|名|1|s',
      slots: [SlotInfo(index: 0, status: 1)],
    );
    await pumpPane(tester, rt: rt, account: acc);

    expect(find.textContaining('该存档未读取'), findsOneWidget);

    // 未登录：一键入库/入包两个小图标按钮都在、都置灰，原因收进 tooltip。
    final inBtn = find.byKey(const ValueKey<String>('bag-sync-warehouse'));
    final outBtn = find.byKey(const ValueKey<String>('bag-sync-bag'));
    expect(inBtn, findsOneWidget);
    expect(outBtn, findsOneWidget);
    expect(tester.widget<IconButton>(inBtn).onPressed, isNull,
        reason: '未登录时一键入库置灰');
    expect(tester.widget<IconButton>(outBtn).onPressed, isNull,
        reason: '未登录时一键入包置灰');
    expect(tester.widget<IconButton>(inBtn).tooltip, contains('未登录'));
    expect(find.textContaining('未登录'), findsNothing,
        reason: '未登录的原因收进 tooltip，不再占一整行文字');
  });

  testWidgets('一键入库/入包 = 小图标按钮：图标方向明确、未登录置灰',
      (tester) async {
    await tester.runAsync(PropsCatalog.load);
    final rt = (await buildRuntime(tester)).rt;
    final acc = accWithBag(rt.registry, <String, Object?>{
      'item': <String, Object?>{
        '101000001': {'id': '101000001', 'count': 1, 'type': 'item'},
      },
    });
    await pumpPane(tester, rt: rt, account: acc);

    final inBtn = find.byKey(const ValueKey<String>('bag-sync-warehouse'));
    final outBtn = find.byKey(const ValueKey<String>('bag-sync-bag'));
    expect((tester.widget<IconButton>(inBtn)).icon, isA<Icon>());
    expect(
      (tester.widget<IconButton>(inBtn).icon as Icon).icon,
      Icons.move_to_inbox_outlined,
      reason: '入库 = 往仓库搬',
    );
    expect(
      (tester.widget<IconButton>(outBtn).icon as Icon).icon,
      Icons.outbox_outlined,
      reason: '入包 = 往背包搬',
    );
    expect(tester.widget<IconButton>(inBtn).onPressed, isNull,
        reason: '未登录置灰');
    expect(tester.widget<IconButton>(outBtn).onPressed, isNull);
  });

  testWidgets('出售结果只写日志：失败 → warn（服务端原因原样带上）、无 SnackBar',
      (tester) async {
    await tester.runAsync(PropsCatalog.load);
    final rt = (await buildRuntime(tester)).rt;
    rt.log.minLevel = LogLevel.debug;
    const propTable = <String, Object?>{
      '101000001': {'propSubType': 0, 'isUse': 0, 'isSell': 1, 'isBatch': 0},
    };
    final acc = accWithBag(rt.registry, <String, Object?>{
      'item': <String, Object?>{
        '101000001': {'id': '101000001', 'count': 3, 'type': 'item'},
      },
    });
    await pumpPane(tester, rt: rt, account: acc, propTable: propTable);

    // 点道具 → 菜单「出售」→ 确认出售（离线 → 真 `BagOps` 不发包、直接失败）。
    await tester.tap(find.text(nameOf('101000001')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('bag-menu-sell')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(Zm5Button, '出售'));
    await tester.pumpAndSettle();

    expect(find.byType(SnackBar), findsNothing, reason: '不再有底部浮层');
    final recs = rt.log.recent().where((r) => r.tag == 'bag').toList();
    expect(recs, isNotEmpty, reason: '操作结果要写进日志');
    expect(recs.last.level, LogLevel.warn, reason: '失败走 warn');
    expect(recs.last.message, contains('出售失败'));
    expect(recs.last.message, contains('请先登录该账号'),
        reason: '失败原因用服务端 / 服务层的原话');
  });

  testWidgets('出售结果只写日志：成功 → info（带道具名）、无 SnackBar',
      (tester) async {
    await tester.runAsync(PropsCatalog.load);
    final h = await buildRuntime(tester);
    h.rt.log.minLevel = LogLevel.debug;
    const propTable = <String, Object?>{
      '101000001': {'propSubType': 0, 'isUse': 0, 'isSell': 1, 'isBatch': 0},
    };
    final acc = accWithBag(h.registry, <String, Object?>{
      'item': <String, Object?>{
        '101000001': {'id': '101000001', 'count': 3, 'type': 'item'},
      },
    });
    await pumpPane(tester,
        rt: h.rt,
        account: acc,
        propTable: propTable,
        ops: _FakeBagOps(registry: h.registry, repos: h.repos));

    await tester.tap(find.text(nameOf('101000001')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('bag-menu-sell')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(Zm5Button, '出售'));
    await tester.pumpAndSettle();

    expect(find.byType(SnackBar), findsNothing);
    final recs = h.rt.log.recent().where((r) => r.tag == 'bag').toList();
    expect(recs, isNotEmpty);
    expect(recs.last.level, LogLevel.info, reason: '成功走 info');
    expect(recs.last.message, contains('已出售'));
    expect(recs.last.message, contains(nameOf('101000001')),
        reason: '成功的日志带上道具名');
  });

  // ------------------------------------------------------------ 需求7：小弹层
  //
  // 原来用 showModalBottomSheet（从底部滑出的大面板）。改成跟随点击位置的小弹层。

  testWidgets('点道具 → 小弹层跟随点击位置，不从底部滑出大面板', (tester) async {
    await tester.runAsync(PropsCatalog.load);
    final rt = (await buildRuntime(tester)).rt;
    const propTable = <String, Object?>{
      '101000001': {'propSubType': 0, 'isUse': 1, 'isSell': 1, 'isBatch': 0},
    };
    final acc = accWithBag(rt.registry, <String, Object?>{
      'item': <String, Object?>{
        '101000001': {'id': '101000001', 'count': 3, 'type': 'item'},
      },
    });
    await pumpPane(tester, rt: rt, account: acc, propTable: propTable);

    final itemFinder = find.text(nameOf('101000001'));
    final itemDy = tester.getCenter(itemFinder).dy;

    await tester.tap(itemFinder);
    await tester.pumpAndSettle();

    // 菜单出现、key 形如 bag-menu-<action>。
    final menuUse = find.byKey(const Key('bag-menu-use'));
    expect(menuUse, findsOneWidget);
    expect(find.byType(BottomSheet), findsNothing,
        reason: '不再是从底部滑出的 BottomSheet 大面板');

    // 弹层出现在被点道具附近（纵向差在一个小范围内），而不是贴在屏幕底部。
    final menuDy = tester.getTopLeft(menuUse).dy;
    expect((menuDy - itemDy).abs(), lessThan(160),
        reason: '弹层跟随点击位置（menu dy=$menuDy vs item dy=$itemDy）');
    expect(menuDy, lessThan(600),
        reason: '1440×900 屏幕上菜单不在底部（bottom sheet 会落在 ~700+）');
  });

  testWidgets('选「使用/打开」→ 触发对应 ops.use（itemId 正确）', (tester) async {
    await tester.runAsync(PropsCatalog.load);
    final h = await buildRuntime(tester);
    const propTable = <String, Object?>{
      '101000001': {'propSubType': 0, 'isUse': 1, 'isSell': 0, 'isBatch': 0},
    };
    final acc = accWithBag(h.registry, <String, Object?>{
      'item': <String, Object?>{
        '101000001': {'id': '101000001', 'count': 3, 'type': 'item'},
      },
    });
    final ops = _RecordingBagOps(registry: h.registry, repos: h.repos);
    await pumpPane(tester,
        rt: h.rt, account: acc, propTable: propTable, ops: ops);

    await tester.tap(find.text(nameOf('101000001')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('bag-menu-use')));
    await tester.pumpAndSettle();

    expect(ops.useCalls, ['101000001'], reason: '选「使用」应发 useItem');
  });

  testWidgets('置灰菜单项点击无反应：菜单不关、不触发操作', (tester) async {
    await tester.runAsync(PropsCatalog.load);
    final h = await buildRuntime(tester);
    const propTable = <String, Object?>{
      // isUse=0 → 「使用/打开」置灰；isSell=1 → 「出售」可用。
      '101000001': {'propSubType': 0, 'isUse': 0, 'isSell': 1, 'isBatch': 0},
    };
    final acc = accWithBag(h.registry, <String, Object?>{
      'item': <String, Object?>{
        '101000001': {'id': '101000001', 'count': 3, 'type': 'item'},
      },
    });
    final ops = _RecordingBagOps(registry: h.registry, repos: h.repos);
    await pumpPane(tester,
        rt: h.rt, account: acc, propTable: propTable, ops: ops);

    await tester.tap(find.text(nameOf('101000001')));
    await tester.pumpAndSettle();
    final menuUse = find.byKey(const Key('bag-menu-use'));
    expect(menuUse, findsOneWidget);
    expect(tester.widget<ListTile>(menuUse).enabled, isFalse,
        reason: 'isUse==0 → 使用项置灰');

    // 点置灰项：onPress 为 null，菜单保持打开、不触发任何操作。
    await tester.tap(menuUse);
    await tester.pumpAndSettle();
    expect(menuUse, findsOneWidget, reason: '置灰项点了不应关闭菜单');
    expect(ops.useCalls, isEmpty, reason: '置灰项不应触发 use');
  });
}
