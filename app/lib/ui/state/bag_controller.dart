import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/logger.dart';
import '../../core/util.dart';
import '../../domain/bag.dart' as baglib;
import '../../domain/gain_entries.dart';
import '../../domain/inventory_ops.dart' show movedItemsOf;
import '../../services/bag_ops.dart';
import '../../services/props_catalog.dart';

/// 一个背包条目 + 它属于哪个存档桶（`item` / `equip` / `warehouseItem`…）。
typedef BagEntry = ({String bucket, Map<String, Object?> entry});

/// `Common` 表 `equLevelSell` 的兜底值（官方表实测 100；表缺失时用它）。
const int kEquLevelSellDefault = 100;

/// 背包页里**要跨部件共享的状态**：搜索词 / 搜索展开态 / 多选。
///
/// 只有「数据 + 行为」在这儿；展开-收起这类**纯界面态**（输入框文本、指针坐标、
/// `TabController`）仍留在 widget —— 见 `bag/pane.dart` 的 `_BagPaneState`（P3）。
/// 不可变 + 手写 [copyWith]，不引 codegen、不加依赖。
class BagState {
  const BagState({
    this.search = '',
    this.searchOpen = false,
    this.selectMode = false,
    this.selected = const <String, BagEntry>{},
  });

  /// 搜索关键词（搜索展开时**跨二级分类**过滤）。
  final String search;

  /// 搜索入口是否展开。
  final bool searchOpen;

  /// 多选模式（批量出售）。
  final bool selectMode;

  /// 已勾选条目：key = [BagController.itemKey]。
  final Map<String, BagEntry> selected;

  BagState copyWith({
    String? search,
    bool? searchOpen,
    bool? selectMode,
    Map<String, BagEntry>? selected,
  }) =>
      BagState(
        search: search ?? this.search,
        searchOpen: searchOpen ?? this.searchOpen,
        selectMode: selectMode ?? this.selectMode,
        selected: selected ?? this.selected,
      );
}

/// 背包页控制器：把原来挂在 `_BagPaneState` 扩展上的「数据 + 行为」收进来 ——
/// widget 只 `ref.watch` 它自动重建，**不再需要 `setState`**
/// （`State.setState` 是 `@protected`，扩展里调它得过 `ignore_for_file`，检查就失效了）。
///
/// 业务动作**不另建缓存**（P4）：一律转调 `services/` 的 [BagOps]，
/// 由 `bag/providers.dart` 的 provider 注入。
class BagController extends StateNotifier<BagState> {
  BagController({
    required this.ops,
    required this.propTable,
    required this.commonTable,
    required this.log,
  }) : super(const BagState());

  /// 「背包 / 仓库操作」服务（P4：一律走它，不另建缓存）。
  final BagOps ops;

  /// `Prop` 热表**读取器**（不是值）：热表可能被线上快照中途替换
  /// （`GameInfoService.check()` → `_tables[name] = t`），保持与旧代码「每次现读」一致。
  final Object? Function() propTable;

  /// `Common` 热表读取器（取 `equLevelSell`）。
  final Object? Function() commonTable;

  final Logger log;

  // ------------------------------------------------------------ 搜索 / 多选

  void setSearch(String v) => state = state.copyWith(search: v);

  void setSearchOpen(bool v) => state = state.copyWith(searchOpen: v);

  void enterSelectMode() => state =
      state.copyWith(selectMode: true, selected: const <String, BagEntry>{});

  void exitSelectMode() => state =
      state.copyWith(selectMode: false, selected: const <String, BagEntry>{});

  /// 勾选 / 取消勾选（仓库道具不参与 —— 调用方先用 [selectable] 判过）。
  void toggleSelect(BagEntry x) {
    final k = itemKey(x);
    final next = Map<String, BagEntry>.of(state.selected);
    if (next.containsKey(k)) {
      next.remove(k);
    } else {
      next[k] = x;
    }
    state = state.copyWith(selected: next);
  }

  bool isSelected(BagEntry x) => state.selected.containsKey(itemKey(x));

  // ------------------------------------------------------------ 官方菜单

  /// 按官方右键菜单列项（`MenuManager.as:328-476`, `local == "backpack"`）；
  /// 表数据现读（`Prop` / `Common` 两个热表）。
  List<baglib.BagMenuItem> menuItemsFor(
    String bucket,
    Map<String, Object?> entry,
  ) =>
      baglib.bagMenuActions(bucket, entry,
          propTable: propTable(), equLevelSell: equLevelSell());

  /// 装备达此等级不可出售（官方 `Common.equLevelSell`，`MenuManager.as:449`）。
  int equLevelSell() {
    final common = commonTable();
    if (common is Map) {
      final row = common['1'];
      if (row is Map) {
        return asInt(row['equLevelSell'], orElse: kEquLevelSellDefault);
      }
    }
    return kEquLevelSellDefault;
  }

  // ------------------------------------------------------------ 动作

  /// 执行菜单里选中的动作（数量面板 / 确认框在 UI 做完，这里只发包 + 写日志）。
  ///
  /// [count] 只有「批量使用 / 出售」需要（用户在数量面板选的数，默认满叠）；
  /// 其余动作的数量口径（`use` 恒 1、整叠动作用条目 `count`）在这里定，UI 不重复。
  Future<void> runAction(
    String accountId, {
    required int slot,
    required String bucket,
    required Map<String, Object?> entry,
    required baglib.BagAction action,
    int? count,
  }) async {
    final opCount = asInt(entry['count'], orElse: 1);
    BagOpResult? r;
    // 写日志用的数量：只写**真的发出去**的那个数（`use` 恒 1、锁定无数量）。
    int? logCount = opCount;
    switch (action) {
      case baglib.BagAction.use:
        logCount = 1;
        r = await ops.use(accountId, slot: slot, itemId: '${entry['id']}');
      case baglib.BagAction.allUse:
        r = await ops.batchUse(accountId,
            slot: slot, itemId: '${entry['id']}', count: opCount);
      case baglib.BagAction.batchUse:
        final n = count ?? opCount;
        logCount = n;
        r = await ops.batchUse(accountId,
            slot: slot, itemId: '${entry['id']}', count: n);
      case baglib.BagAction.sell:
        final n = count ?? opCount;
        logCount = n;
        r = await ops.sell(accountId,
            slot: slot,
            type: baglib.itemTypeOfBucket(bucket),
            entry: entry,
            count: n);
      case baglib.BagAction.lock:
        logCount = null;
        r = await ops.lock(accountId,
            slot: slot,
            type: baglib.itemTypeOfBucket(bucket),
            entry: entry);
      case baglib.BagAction.toWarehouse:
        r = await ops.bagToWarehouse(accountId,
            slot: slot, itemId: entry['id']!, count: opCount);
      case baglib.BagAction.fromWarehouse:
        r = await ops.warehouseToBag(accountId,
            slot: slot, itemId: entry['id']!, count: opCount);
    }
    // 结果**只为日志留痕**，不再弹浮层。
    _logResult(r,
        action: actionName(action), itemName: nameOf(entry), count: logCount);
  }

  /// 批量出售已勾选条目 + 清空选择（确认框在 UI：需要 `context`）。
  Future<void> sellSelected(String accountId, {required int slot}) async {
    final picked = state.selected.values.toList(growable: false);
    if (picked.isEmpty) return;
    final r = await ops.batchSell(
      accountId,
      slot: slot,
      items: <BagSellItem>[
        for (final x in picked)
          (
            type: baglib.itemTypeOfBucket(x.bucket),
            entry: x.entry,
            count: asInt(x.entry['count'], orElse: 1),
          ),
      ],
    );
    // 页面已销毁（autoDispose 收走了控制器）→ 不再回写状态。
    if (!mounted) return;
    state = state.copyWith(
        selectMode: false, selected: const <String, BagEntry>{});
    _logResult(r, action: '批量出售');
  }

  /// 一键入库（`operateType == 1`）/ 一键入包（`== 2`）。
  Future<void> sync(
    String accountId, {
    required int slot,
    required int operateType,
  }) async {
    final r = await ops.syncBagAndWarehouse(accountId,
        slot: slot, operateType: operateType);
    // 回包 `moved:[{id,count}]` = 这一趟真的搬了哪几种、各几个 —— 日志要写清
    // 搬了什么，不能只说「已一键入库」（用户 2026-11-12）。
    final moved = movedItemsOf(r.response);
    _logResult(r,
        action: operateType == 1 ? '一键入库' : '一键入包',
        detail: !r.ok
            ? null
            : (moved.isEmpty
                ? '无相同道具'
                : formatIdCounts(moved, itemName: _gainName)));
  }

  // ------------------------------------------------------------ 纯函数

  /// 条目唯一键：桶 + `entityId`（没有就用 `id`）。
  static String itemKey(BagEntry x) =>
      '${x.bucket}:${x.entry['entityId'] ?? x.entry['id']}';

  /// 查名：条目带阶信息时传给 [PropsCatalog.nameOf]（Fairy 用 `step`、
  /// Wing 用 `level`，对齐官方 `Prop.as` 的 `id_阶` 查询键）。
  static String nameOf(Map<String, Object?> it) {
    final id = it['id'];
    if (id == null) return '—';
    return PropsCatalog.instance.nameOf(id, step: baglib.stepOfEntry(it)) ??
        '#$id';
  }

  /// 搜索匹配（条目名 / ID）。
  static bool matches(BagEntry x, String q) =>
      '${x.entry['id'] ?? ''}'.toLowerCase().contains(q) ||
      nameOf(x.entry).toLowerCase().contains(q);

  /// 官方菜单动作 → 日志里的中文动作名。
  static String actionName(baglib.BagAction a) => switch (a) {
        baglib.BagAction.use => '使用',
        baglib.BagAction.allUse => '全部使用',
        baglib.BagAction.batchUse => '批量使用',
        baglib.BagAction.sell => '出售',
        baglib.BagAction.lock => '锁定',
        baglib.BagAction.toWarehouse => '存入仓库',
        baglib.BagAction.fromWarehouse => '取出仓库',
      };

  // ------------------------------------------------------------ 内部

  /// 回包里的道具 id → 名字（道具名表；查不到留空，由 `formatGains` 退回原样）。
  static String? _gainName(String id) => PropsCatalog.instance.nameOf(id);

  /// 背包操作结果**只写日志**（不再弹浮层 —— 日志面板本来就在界面上）。
  /// 成功 info / 失败 warn；失败把**服务端 / 服务层的原话**带上（如二级密码那条），
  /// 前面加动作名 + 道具名。
  ///
  /// [detail] = 已排版好的明细（一键入库的 `moved` 清单），优先于 [itemName]/[count]。
  /// 成功回包带 `give`（开箱类消耗品）时在行尾补「获得 …」—— 不能只说用了什么，
  /// 不说到手什么（用户 2026-11-12）。
  void _logResult(
    BagOpResult? r, {
    required String action,
    String? itemName,
    int? count,
    String? detail,
  }) {
    if (r == null) return;
    final what = detail ??
        (itemName == null
            ? ''
            : (count == null ? '「$itemName」' : '「$itemName」×$count'));
    if (r.ok) {
      final base = what.isEmpty ? r.message : '${r.message}：$what';
      final gain = gainsOfResponse(r.response, itemName: _gainName);
      log.info('bag', gain == null ? base : '$base · 获得 $gain');
    } else {
      log.warn('bag', '$action失败${what.isEmpty ? '' : '（$what）'}：${r.message}');
    }
  }
}
