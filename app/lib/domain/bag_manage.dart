/// 背包管理（开格 / 出售清单）的纯逻辑。
///
/// 口径来源：
/// * 开格：`BagView.as:256-385` → `BAG_EXTEND {type,count}` →
///   `BackpackProxy.bagExtend` → `scene.recordHandler.openPack`；
///   `BagModelManager.updateBagItemMax`（`:689-724`）的 type 映射：
///   **2 = 材料背包**、**5 = 材料仓库**；
/// * 成本：`OpenPack` 表第 `2000+N` 行 = 材料背包第 N 格、
///   第 `5000+N` 行 = 材料仓库第 N 格，`consume_subType`（仙织革）+ `consume_count`；
/// * 上限：`Common.packMaxNum`（500）/ `Common.wareHouseMaxNum`（250）。
library;

import '../core/util.dart';
import 'bag.dart';
import 'spend_plan.dart';
import 'stock.dart';

/// 开格的一边（材料背包 / 材料仓库）。
class BagExpandSide {
  const BagExpandSide({
    required this.label,
    required this.type,
    required this.currentMax,
    required this.cap,
    required this.nextSlot,
    required this.cost,
    required this.costItemId,
    required this.full,
  });

  /// 面向用户的叫法（`材料背包` / `材料仓库`）。
  final String label;

  /// `openPack` 的 `type`（2 = 材料背包，5 = 材料仓库）。
  final int type;

  final int currentMax;
  final int cap;
  final int nextSlot;
  final int cost;
  final String costItemId;
  final bool full;

  /// 下一格的成本文案（`仙织革 ×5`）。
  String get costText => '$cost';
}

/// 一次开格的判断结果。
class BagExpandPlan {
  const BagExpandPlan({
    this.bag,
    this.warehouse,
    this.choice,
    this.reason,
    this.ownedCount = const StockCount(0),
    this.spend,
  });

  final BagExpandSide? bag;
  final BagExpandSide? warehouse;

  /// 应该开的那一边；null = 这次开不了（原因在 [reason]）。
  final BagExpandSide? choice;
  final String? reason;

  /// 当前仙织革数量（**带完整性**：读不到就是 [StockCount.unreadable]，不是 0）。
  final StockCount ownedCount;

  /// 仙织革够不够最便宜那一格 —— 由 `planSpend` 算（唯一实现）。
  ///
  /// 老实现自己写 `owned < cost`，且读不到时按 0 报「仙织革不足」；
  /// 现在读不到就是 `unknown`（「数据未就绪」），不会再说成"不足"。
  final SpendPlan? spend;

  /// 显示用的整数（判不了按 0，**只用于显示**）。
  int get owned => ownedCount.floor;

  bool get canOpen => choice != null;

  /// 确实不够（不是判不了）。
  bool get isShort => spend?.isShort ?? false;

  /// 判不了（有来源读不到）。
  bool get isUnknown => spend?.isUnknown ?? false;
}

/// 比较「材料背包下一格」与「材料仓库下一格」，返回这次该开哪边。
///
/// * 两边都满 → [reason] = 两边都开满了；
/// * 仙织革不够最便宜的一格 → [reason] = `planSpend` 给的话（`材料不足：仙织革 需 5，现有 4`）；
/// * 同价 → 材料背包优先；
/// * 读不到库存 → [isUnknown]（「数据未就绪」），不说成不足。
///
/// [stock] 是**唯一库存口径**；开格属于主界面的消耗，范围默认背包 + 仓库。
BagExpandPlan bagExpandPlanOf(
  Object? info,
  Object? Function(String table) tables,
  Stock stock, {
  StockScope scope = kBagWarehouseScope,
}) {
  final bag = info is Map ? info['bag'] : null;
  if (bag is! Map) {
    return const BagExpandPlan(reason: '读不到背包');
  }
  final common = _rowOf(tables('Common'), '1');
  final packCap = asInt(common?['packMaxNum'], orElse: 0);
  final whCap = asInt(common?['wareHouseMaxNum'], orElse: 0);
  if (packCap <= 0 || whCap <= 0) {
    return const BagExpandPlan(reason: '缺背包容量上限配置');
  }
  final bagSide = _sideOf(
    tables,
    label: '材料背包',
    type: 2,
    current: asInt(bag['itemBagMax'], orElse: 0),
    cap: packCap,
    base: 2000,
  );
  final whSide = _sideOf(
    tables,
    label: '材料仓库',
    type: 5,
    current: asInt(bag['itemWarehouseMax'], orElse: 0),
    cap: whCap,
    base: 5000,
  );
  if (bagSide == null || whSide == null) {
    return const BagExpandPlan(reason: '缺开格配置（OpenPack 表）');
  }
  final candidates = <BagExpandSide>[
    if (!bagSide.full) bagSide,
    if (!whSide.full) whSide,
  ];
  // `OpenPack.consume_subType` 可能写 8 位真 id，而背包里存 9 位配置 id
  // （2026-11-04 用户报过「领了仙织革仍提示不足」）—— 换算收进 `Stock`。
  final priced = stock.withPropTable(tables('Prop'));
  final itemId = candidates.isNotEmpty
      ? candidates.first.costItemId
      : (bagSide.costItemId.isNotEmpty
          ? bagSide.costItemId
          : whSide.costItemId);
  final ownedCount =
      itemId.isEmpty ? const StockCount(0) : priced.count(itemId, scope);
  if (candidates.isEmpty) {
    return BagExpandPlan(
      bag: bagSide,
      warehouse: whSide,
      reason: '两边都开满了',
      ownedCount: ownedCount,
    );
  }
  candidates.sort((a, b) {
    final c = a.cost.compareTo(b.cost);
    return c != 0 ? c : (a.type == 2 ? -1 : 1);
  });
  final cheapest = candidates.first;
  // 「够不够最便宜那一格」交给唯一实现；备选 id 只有一条（仙织革）。
  final spend = planSpend(
    priced,
    SpendRequest(
      items: <ItemNeed>[
        (alternatives: <String>[cheapest.costItemId], count: cheapest.cost),
      ],
      scope: scope,
    ),
    nameOf: (id) => _costNameOf(tables('Prop'), id),
  );
  if (!spend.affordable) {
    return BagExpandPlan(
      bag: bagSide,
      warehouse: whSide,
      reason: spend.reason ?? '仙织革不足',
      ownedCount: ownedCount,
      spend: spend,
    );
  }
  return BagExpandPlan(
    bag: bagSide,
    warehouse: whSide,
    choice: cheapest,
    ownedCount: ownedCount,
    spend: spend,
  );
}

/// 仙织革这类开格材料的显示名（`Prop.name`；查不到退回「仙织革」——
/// `OpenPack` 的开格成本**全表只有仙织革**，不猜别的）。
String _costNameOf(Object? propTable, String itemId) {
  if (propTable is Map) {
    final row = _rowOf(propTable, itemId);
    final name = '${row?['name'] ?? ''}'.trim();
    if (name.isNotEmpty) return name;
  }
  return '仙织革';
}

BagExpandSide? _sideOf(
  Object? Function(String table) tables, {
  required String label,
  required int type,
  required int current,
  required int cap,
  required int base,
}) {
  if (current <= 0) return null;
  if (current >= cap) {
    // 已到上限：不要再查 `cap + 1` 那一行 —— 真实 `OpenPack` 只配到上限那一格。
    return BagExpandSide(
      label: label,
      type: type,
      currentMax: current,
      cap: cap,
      nextSlot: current + 1,
      cost: 0,
      costItemId: '',
      full: true,
    );
  }
  final slot = current + 1;
  final row = _rowOf(tables('OpenPack'), '${base + slot}');
  if (row == null) return null;
  final cost = asInt(row['consume_count'], orElse: 0);
  final itemId = '${row['consume_subType'] ?? ''}';
  if (cost <= 0 || itemId.isEmpty) return null;
  return BagExpandSide(
    label: label,
    type: type,
    currentMax: current,
    cap: cap,
    nextSlot: slot,
    cost: cost,
    costItemId: itemId,
    full: false,
  );
}

/// 出售清单里的一项（按 9 位 subType 选，不管当前有没有）。
///
/// [count] = 背包 + 仓库的总数（`includeWarehouse == false` 时就是背包数）；
/// [bagCount] / [warehouseCount] 分开保留，界面要写「背包 N / 仓库 M」。
class BagSellRow {
  const BagSellRow({
    required this.id,
    required this.name,
    required this.count,
    required this.sellable,
    this.skipReason,
    this.bagCount = 0,
    this.warehouseCount = 0,
    this.warehouseChecked = false,
  });

  final String id;
  final String name;
  final int count;
  final bool sellable;
  final String? skipReason;
  final int bagCount;
  final int warehouseCount;

  /// 生成这一行时有没有把仓库算进来（只影响「不在背包/仓库」这类文案）。
  final bool warehouseChecked;
}

/// 查出售清单在当前背包（可选仓库）里的实际情况；都没有 → count=0。
///
/// [includeWarehouse] = 存档开了「背包-仓库算法」时传 true：仓库里的数量也算进
/// [BagSellRow.count]，并检查仓库条目的锁定状态。执行时 `sellObject` 只认背包，
/// 所以数量是「能卖多少」的判定口径，真正出售前仍会先把仓库的取到背包。
List<BagSellRow> bagSellRowsOf(
  Object? info,
  Object? propTable,
  Iterable<String> ids, {
  bool includeWarehouse = false,
}) {
  final entries = bagEntries(info) ?? const <Map<String, Object?>>[];
  final byId = <String, Map<String, Object?>>{
    for (final e in entries) '${e['id'] ?? ''}': e,
  };
  final whEntries = includeWarehouse
      ? (warehouseEntries(info) ?? const <Map<String, Object?>>[])
      : const <Map<String, Object?>>[];
  final whById = <String, Map<String, Object?>>{
    for (final e in whEntries) '${e['id'] ?? ''}': e,
  };
  final out = <BagSellRow>[];
  for (final raw in ids) {
    final id = raw.trim();
    if (id.isEmpty) continue;
    final entry = byId[id];
    final whEntry = whById[id];
    final prop = propRowOf(propTable, id);
    final name = '${prop?['name'] ?? ''}'.trim();
    final display = name.isNotEmpty ? name : '道具';
    final bagCount = entry == null ? 0 : asInt(entry['count'], orElse: 1);
    final whCount = whEntry == null ? 0 : asInt(whEntry['count'], orElse: 1);
    final count = bagCount + whCount;
    var sellable = true;
    String? why;
    if (count > 0) {
      final isSell = prop?['isSell'];
      if (isSell is num && isSell.toInt() == 0) {
        sellable = false;
        why = '配置标记不可出售';
      } else if (entry != null && isLocked(entry)) {
        sellable = false;
        why = '已锁定';
      } else if (whEntry != null && isLocked(whEntry)) {
        sellable = false;
        why = '仓库里已锁定';
      } else if (entry != null) {
        final extract = entry['extract'];
        if (extract is Map &&
            (asInt(extract['level']) > 0 || asInt(extract['exp']) > 0)) {
          sellable = false;
          why = '有提炼经验';
        }
      } else if (whEntry != null) {
        final extract = whEntry['extract'];
        if (extract is Map &&
            (asInt(extract['level']) > 0 || asInt(extract['exp']) > 0)) {
          sellable = false;
          why = '仓库里有提炼经验';
        }
      }
    }
    out.add(
      BagSellRow(
        id: id,
        name: display,
        count: count,
        sellable: sellable,
        skipReason: why,
        bagCount: bagCount,
        warehouseCount: whCount,
        warehouseChecked: includeWarehouse,
      ),
    );
  }
  return out;
}

/// 可以出售的道具（`Prop` 表；不是「当前背包里已有的」）。
///
/// 官方 `MenuManager.as:441`：`isSell == 0` 的道具**根本没有「出售」菜单项**，
/// 所以这里直接不列（旧版会把它们列出来打「不可出售」标签，仍可加进清单）。
/// 条目态的拦路原因（已锁定 / 有提炼经验）配置表里看不到，留给
/// [bagSellRowsOf] 在执行时判。货币（点券 / 灵魂…）虽然 `isSell == 1`，但走存档
/// `coin`、不进背包，这里也不列。只收有名字、且 id 像道具（9 位 / 11 位数字）的行；
/// 按编号升序。
List<({String id, String name})> allSellablePropsOf(Object? propTable) {
  if (propTable is! Map) return const <({String id, String name})>[];
  final out = <({String id, String name})>[];
  for (final e in propTable.entries) {
    final id = '${e.key}';
    final row = e.value;
    if (row is! Map) continue;
    if (id.length != 9 && id.length != 11) continue;
    if (!RegExp(r'^\d+(_\d+)?$').hasMatch(id)) continue;
    final name = '${row['name'] ?? ''}'.trim();
    if (name.isEmpty) continue;
    final isSell = row['isSell'];
    if (isSell is num && isSell.toInt() == 0) continue;
    // 货币（点券 / 灵魂 / 元宝…）`isSell` 也是 1，但它们走存档 `coin`、根本不进背包
    // （`nameType == '货币'`、`propType == 1000`）→ 背包里没有「出售」菜单。
    if (asInt(row['propType'], orElse: 0) == 1000) continue;
    out.add((id: id, name: name));
  }
  out.sort((a, b) => comparePropId(a.id, b.id));
  return out;
}

/// 道具编号排序：先比位数再比字面，9 位 / 11 位混排时也按数值升序。
int comparePropId(String a, String b) {
  if (a.length != b.length) return a.length.compareTo(b.length);
  return a.compareTo(b);
}

/// 开格回包的镜像增量：官方 `BagModelManager.updateBagItemMax`（`:689-724`）。
///
/// 回包 `{type, newMax}`；type 映射：
/// 1 装备 / 2 材料背包 / 3 消耗品背包 / 4 时装 / 5 材料仓库 /
/// 6 消耗品仓库 / 7 羽毛 / 8 灵符 / 9 精魄 / 10 真灵。
bool applyBagExtend(Map<String, Object?> info, Object? resp) {
  if (resp is! Map) return false;
  if (asInt(resp['code'], orElse: 0) != 200) return false;
  final type = asInt(resp['type'], orElse: -1);
  final newMax = asInt(resp['newMax'], orElse: -1);
  if (type < 0 || newMax < 0) return false;
  final field = switch (type) {
    1 => 'equipBagMax',
    2 => 'itemBagMax',
    3 => 'consumablesBagMax',
    4 => 'fashionBagMax',
    5 => 'itemWarehouseMax',
    6 => 'consumablesWarehouseMax',
    7 => 'featherBagMax',
    8 => 'runeBagMax',
    9 => 'formationFlagBagMax',
    10 => 'petElfBagMax',
    _ => null,
  };
  if (field == null) return false;
  final bag = info['bag'];
  if (bag is! Map) return false;
  bag[field] = newMax;
  return true;
}

Map<String, Object?>? _rowOf(Object? table, String key) {
  if (table is! Map) return null;
  final v = table[key] ?? table[int.tryParse(key)];
  return v is Map ? v.cast<String, Object?>() : null;
}
