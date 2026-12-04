import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/core/logger.dart';
import 'package:zm5/data/repos.dart';
import 'package:zm5/data/store.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/domain/bag.dart' as baglib;
import 'package:zm5/services/bag_ops.dart';
import 'package:zm5/services/session_registry.dart';
import 'package:zm5/ui/state/bag_controller.dart';

/// 测试用存储：跳过真实落盘。
class _EphemeralStore extends JsonStore {
  _EphemeralStore(super.path);

  @override
  Future<void> save() async {}
}

/// 记录调用的假 `BagOps`：吞掉在线会话判定，直接给结果（真 `BagOps`
/// 未登录就返回「请先登录该账号」，测不到成功路径）。
class _FakeBagOps extends BagOps {
  _FakeBagOps({
    required super.registry,
    required super.repos,
    this.failFor = const <String>{},
  });

  /// 按动作名（冒号前）白名单让那次调用返回失败。
  final Set<String> failFor;

  final List<String> calls = <String>[];
  final List<BagSellItem> sellItems = <BagSellItem>[];

  /// 成功回包（给「日志写清搬了什么 / 获得了什么」的用例注入）。
  Object? useResponse;
  Object? syncResponse;

  BagOpResult _res(String tag, {Object? response}) {
    calls.add(tag);
    return failFor.contains(tag.split(':').first)
        ? const BagOpResult(ok: false, message: '请先登录该账号')
        : BagOpResult(ok: true, message: '完成', response: response);
  }

  @override
  Future<BagOpResult> use(String accountId,
          {required int slot, required String itemId, int count = 1, int index = 0}) async =>
      _res('use:$itemId:$count', response: useResponse);

  @override
  Future<BagOpResult> batchUse(String accountId,
          {required int slot, required String itemId, required int count}) async =>
      _res('batchUse:$itemId:$count');

  @override
  Future<BagOpResult> sell(String accountId,
          {required int slot,
          required String type,
          required Map<String, Object?> entry,
          int count = 1}) async =>
      _res('sell:$type:${entry['id']}:$count');

  @override
  Future<BagOpResult> lock(String accountId,
          {required int slot, required String type, required Map<String, Object?> entry}) async =>
      _res('lock:$type:${entry['id']}');

  @override
  Future<BagOpResult> bagToWarehouse(String accountId,
          {required int slot, required Object itemId, required int count}) async =>
      _res('bagToWarehouse:$itemId:$count');

  @override
  Future<BagOpResult> warehouseToBag(String accountId,
          {required int slot, required Object itemId, required int count}) async =>
      _res('warehouseToBag:$itemId:$count');

  @override
  Future<BagOpResult> syncBagAndWarehouse(String accountId,
          {required int slot, required int operateType}) async =>
      _res('sync:$operateType', response: syncResponse);

  @override
  Future<BagOpResult> batchSell(String accountId,
      {required int slot, required List<BagSellItem> items}) async {
    sellItems.addAll(items);
    return _res('batchSell:${items.length}');
  }
}

/// 背包控制器**直接单测**。
///
/// 覆盖：搜索/多选状态转移、条目键与查名/匹配、`equLevelSell` 兜底、
/// 官方菜单列项、动作分发（数量口径）、批量出售（空选择早退）、日志留痕。
void main() {
  late Directory tmp;

  setUp(() => tmp = Directory.systemTemp.createTempSync('zm5_bagctl'));
  tearDown(() {
    try {
      tmp.deleteSync(recursive: true);
    } on Object {
      /* Windows 偶发占用 */
    }
  });

  final log = Logger();

  /// 建控制器；[ops] 不传则自建一个（未登录路径不作为本测试重点）。
  Future<BagController> make({
    BagOps? ops,
    Object? Function()? propTable,
    Object? Function()? commonTable,
  }) async {
    final store =
        _EphemeralStore('${tmp.path}${Platform.pathSeparator}store.json');
    await store.load();
    final repos = JsonRepos(store);
    final registry = SessionRegistry(
      connector: (Account a, {bool freshLogin = false}) async =>
          throw UnsupportedError('测试不联网'),
      log: log,
    );
    return BagController(
      ops: ops ?? _FakeBagOps(registry: registry, repos: repos),
      propTable: propTable ?? () => null,
      commonTable: commonTable ?? () => null,
      log: log,
    );
  }

  BagEntry entry(String id, {int count = 1, String bucket = 'item'}) =>
      (bucket: bucket, entry: <String, Object?>{'id': id, 'count': count});

  test('搜索 / 多选状态转移：进出多选、勾选与取消、进入时清空已选', () async {
    final c = await make();
    expect(c.state.search, '');
    expect(c.state.selectMode, isFalse);

    c.setSearch('灵魂');
    expect(c.state.search, '灵魂');
    c.setSearchOpen(true);
    expect(c.state.searchOpen, isTrue);

    final x = entry('101000001', count: 46);
    c.toggleSelect(x);
    expect(c.isSelected(x), isTrue);
    expect(c.state.selected.length, 1);
    expect(c.state.selected.keys.single, 'item:101000001');

    // 再点一次 = 取消勾选。
    c.toggleSelect(x);
    expect(c.isSelected(x), isFalse);
    expect(c.state.selected, isEmpty);

    // 进入多选会清掉旧选择。
    c.toggleSelect(x);
    c.enterSelectMode();
    expect(c.state.selectMode, isTrue);
    expect(c.state.selected, isEmpty, reason: '进入多选从空开始');

    c.toggleSelect(x);
    c.exitSelectMode();
    expect(c.state.selectMode, isFalse);
    expect(c.state.selected, isEmpty);
  });

  test('itemKey：桶 + entityId 优先，没 entityId 才用 id', () async {
    expect(BagController.itemKey(entry('101000001')), 'item:101000001');
    expect(
      BagController.itemKey(
          (bucket: 'equip', entry: <String, Object?>{'id': '1', 'entityId': 'E9'})),
      'equip:E9',
    );
  });

  test('nameOf / matches：无 id 给「—」，查不到给「#id」；匹配名或 id', () async {
    expect(BagController.nameOf(<String, Object?>{'id': null}), '—');
    expect(BagController.nameOf(<String, Object?>{'id': '999'}), '#999',
        reason: '道具名表未加载 → 退回 #id');

    final x = entry('123456789');
    expect(BagController.matches(x, '2345'), isTrue, reason: 'ID 子串命中');
    expect(BagController.matches(x, 'zzz'), isFalse);
  });

  test('actionName：动作 → 中文名', () async {
    expect(BagController.actionName(baglib.BagAction.use), '使用');
    expect(BagController.actionName(baglib.BagAction.allUse), '全部使用');
    expect(BagController.actionName(baglib.BagAction.batchUse), '批量使用');
    expect(BagController.actionName(baglib.BagAction.sell), '出售');
    expect(BagController.actionName(baglib.BagAction.lock), '锁定');
    expect(BagController.actionName(baglib.BagAction.toWarehouse), '存入仓库');
    expect(BagController.actionName(baglib.BagAction.fromWarehouse), '取出仓库');
  });

  test('equLevelSell：表缺失 / 形状不对 → 兜底 100；有行 → 表值', () async {
    final base = await make();
    expect(base.equLevelSell(), kEquLevelSellDefault);
    expect(kEquLevelSellDefault, 100);

    final c = await make(
      commonTable: () => <String, Object?>{
        '1': <String, Object?>{'equLevelSell': 250},
      },
    );
    expect(c.equLevelSell(), 250);

    // 行不是 Map / 没有这一行 → 兜底。
    final bad = await make(commonTable: () => <String, Object?>{'1': '坏'});
    expect(bad.equLevelSell(), 100);

    final missing = await make(
      commonTable: () => <String, Object?>{
        '2': <String, Object?>{'equLevelSell': 9},
      },
    );
    expect(missing.equLevelSell(), 100);
  });

  test('menuItemsFor：按官方规则列项（isUse/isSell 决定置灰）；仓库只有「取出」',
      () async {
    final c = await make(
      propTable: () => <String, Object?>{
        '101000001': <String, Object?>{
          'propSubType': 0,
          'isUse': 0,
          'isSell': 1,
          'isBatch': 0,
        },
      },
    );
    final items = c.menuItemsFor('item', <String, Object?>{'id': '101000001'});
    expect(items.map((i) => i.label).toList(),
        <String>['使用/打开', '出售', '存入仓库']);
    expect(items.map((i) => i.enabled).toList(), <bool>[false, true, true],
        reason: 'isUse==0 禁使用、isSell==1 可出售');

    final wh = c.menuItemsFor('warehouseItem', <String, Object?>{'id': '101000003'});
    expect(wh.map((i) => i.label).toList(), <String>['取出']);
  });

  test('runAction：动作分发与数量口径（use 恒 1、整叠用条目数、自选数量）', () async {
    final store =
        _EphemeralStore('${tmp.path}${Platform.pathSeparator}store.json');
    await store.load();
    final repos = JsonRepos(store);
    final registry = SessionRegistry(
      connector: (Account a, {bool freshLogin = false}) async =>
          throw UnsupportedError('测试不联网'),
      log: log,
    );
    final ops = _FakeBagOps(registry: registry, repos: repos);
    final c = await make(ops: ops);
    final e = <String, Object?>{'id': '101000001', 'count': 46};

    await c.runAction('acc1',
        slot: 0, bucket: 'item', entry: e, action: baglib.BagAction.use);
    expect(ops.calls.last, 'use:101000001:1', reason: 'use 恒 1，不看条目数');

    await c.runAction('acc1',
        slot: 0, bucket: 'item', entry: e, action: baglib.BagAction.allUse);
    expect(ops.calls.last, 'batchUse:101000001:46', reason: '全部使用 = 整叠');

    await c.runAction('acc1',
        slot: 0, bucket: 'item', entry: e, action: baglib.BagAction.batchUse);
    expect(ops.calls.last, 'batchUse:101000001:46', reason: '没传数量 → 整叠');

    await c.runAction('acc1',
        slot: 0,
        bucket: 'item',
        entry: e,
        action: baglib.BagAction.batchUse,
        count: 7);
    expect(ops.calls.last, 'batchUse:101000001:7', reason: '自选数量生效');

    await c.runAction('acc1',
        slot: 0, bucket: 'item', entry: e, action: baglib.BagAction.sell,
        count: 2);
    expect(ops.calls.last, 'sell:item:101000001:2');

    await c.runAction('acc1',
        slot: 0, bucket: 'item', entry: e, action: baglib.BagAction.lock);
    expect(ops.calls.last, 'lock:item:101000001');

    await c.runAction('acc1',
        slot: 0, bucket: 'item', entry: e, action: baglib.BagAction.toWarehouse);
    expect(ops.calls.last, 'bagToWarehouse:101000001:46');

    await c.runAction('acc1',
        slot: 0,
        bucket: 'warehouseItem',
        entry: e,
        action: baglib.BagAction.fromWarehouse);
    expect(ops.calls.last, 'warehouseToBag:101000001:46');

    // 成功留痕（日志面板能看到）。
    final recs = log.recent().where((r) => r.tag == 'bag').toList();
    expect(recs.last.level, LogLevel.info);
    expect(recs.last.message, contains('完成'));
  });

  test('runAction：失败结果走 warn 并带上原因原话', () async {
    final store =
        _EphemeralStore('${tmp.path}${Platform.pathSeparator}store.json');
    await store.load();
    final repos = JsonRepos(store);
    final registry = SessionRegistry(
      connector: (Account a, {bool freshLogin = false}) async =>
          throw UnsupportedError('测试不联网'),
      log: log,
    );
    final ops =
        _FakeBagOps(registry: registry, repos: repos, failFor: {'sell'});
    final c = await make(ops: ops);
    await c.runAction('acc1',
        slot: 0,
        bucket: 'item',
        entry: <String, Object?>{'id': '101000001', 'count': 3},
        action: baglib.BagAction.sell);

    final recs = log.recent().where((r) => r.tag == 'bag').toList();
    expect(recs.last.level, LogLevel.warn);
    expect(recs.last.message, contains('出售失败'));
    expect(recs.last.message, contains('请先登录该账号'),
        reason: '失败原因用服务层原话');
  });

  test('sellSelected：空选择早退（不发包）；有选择 → 逐项带上 type/count，收尾清空多选',
      () async {
    final store =
        _EphemeralStore('${tmp.path}${Platform.pathSeparator}store.json');
    await store.load();
    final repos = JsonRepos(store);
    final registry = SessionRegistry(
      connector: (Account a, {bool freshLogin = false}) async =>
          throw UnsupportedError('测试不联网'),
      log: log,
    );
    final ops = _FakeBagOps(registry: registry, repos: repos);
    final c = await make(ops: ops);

    // 空选择 → 一个包都不发。
    await c.sellSelected('acc1', slot: 0);
    expect(ops.calls, isEmpty);

    c.enterSelectMode();
    c.toggleSelect(entry('101000001', count: 4));
    c.toggleSelect(entry('9', count: 1, bucket: 'equip'));
    expect(c.state.selected.length, 2);

    await c.sellSelected('acc1', slot: 0);
    expect(ops.sellItems.length, 2);
    final byType = <String, int>{
      for (final it in ops.sellItems) it.type: it.count,
    };
    expect(byType, <String, int>{'item': 4, 'equipment': 1},
        reason: 'equip 桶 → 官方类型 equipment；数量取条目 count');
    expect(c.state.selectMode, isFalse, reason: '收尾退出多选');
    expect(c.state.selected, isEmpty, reason: '收尾清空已选');
  });

  test('sync：日志写清搬了哪几种（回包 moved）；没有同种就说无相同道具', () async {
    final store =
        _EphemeralStore('${tmp.path}${Platform.pathSeparator}store.json');
    await store.load();
    final repos = JsonRepos(store);
    final registry = SessionRegistry(
      connector: (Account a, {bool freshLogin = false}) async =>
          throw UnsupportedError('测试不联网'),
      log: log,
    );
    final ops = _FakeBagOps(registry: registry, repos: repos)
      ..syncResponse = <String, Object?>{
        'code': 200,
        'moved': <Object?>[
          <String, Object?>{'id': '101030001', 'count': 20},
          <String, Object?>{'id': '101030002', 'count': 5},
        ],
      };
    final c = await make(ops: ops);

    await c.sync('acc1', slot: 0, operateType: 1);
    var msg = log.recent().where((r) => r.tag == 'bag').last.message;
    expect(msg, startsWith('完成：'));
    expect(msg, contains('101030001×20'));
    expect(msg, contains('101030002×5'));

    ops.syncResponse = <String, Object?>{'code': 200, 'moved': <Object?>[]};
    await c.sync('acc1', slot: 0, operateType: 2);
    msg = log.recent().where((r) => r.tag == 'bag').last.message;
    expect(msg, '完成：无相同道具');
  });

  test('使用：回包 give 变成行尾「获得 …」，不再只说用了什么', () async {
    final store =
        _EphemeralStore('${tmp.path}${Platform.pathSeparator}store.json');
    await store.load();
    final repos = JsonRepos(store);
    final registry = SessionRegistry(
      connector: (Account a, {bool freshLogin = false}) async =>
          throw UnsupportedError('测试不联网'),
      log: log,
    );
    final ops = _FakeBagOps(registry: registry, repos: repos)
      ..useResponse = <String, Object?>{
        'code': 200,
        'give': <Object?>[
          <String, Object?>{'type': 'item', 'subType': '101030002', 'count': 2},
          <String, Object?>{'type': 'coin', 'subType': 'spirit', 'count': 50},
        ],
      };
    final c = await make(ops: ops);

    await c.runAction('acc1',
        slot: 0,
        bucket: 'item',
        entry: <String, Object?>{'id': '101030001', 'count': 1},
        action: baglib.BagAction.use);

    final msg = log.recent().where((r) => r.tag == 'bag').last.message;
    expect(msg, startsWith('完成：「#101030001」×1'));
    expect(msg, contains('获得 101030002×2、灵魂+50'));
  });
}
