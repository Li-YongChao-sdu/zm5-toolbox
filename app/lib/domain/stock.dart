/// **库存的唯一口径**（2026-11-06 架构收口）。
///
/// 收口之前，同一件道具的"有多少"在代码里有四份答案：
/// * `bagItemCount`（只看背包）；
/// * `warehouseItemCount`（只看仓库）；
/// * `DailyContext.bagCount` / `.effectiveCount`（两个入口，靠调用点自己选）；
/// * 任务里自己遍历桶求和（`stove_catalog` / `equip_ops` / `bag_warehouse_helper`）。
///
/// 结果就是「强化任务认为够、刷图喝药认为不够」这类**同一时刻两份结论**。
/// 从这里开始：**任何"够不够"都先取 [Stock.count]，再交给 `SpendPlan`**，
/// 任务与规则不许自己遍历桶、不许把 `null` 当 0。
library;

import 'bag.dart';

/// 一件道具"能从哪里扣"—— 这是**数据**，不是各任务自己记得的约定。
///
/// 用户 2026-11-06 拍板的边界：
/// * 刷图**过程中**打不开背包（界面里没有入口），所以喝药 / 掉落只能用身上带的
///   → [bag]；
/// * 进本**之前**还在主界面，可以把仓库里的道具取到背包 → [bagAndWarehouse]；
/// * 金币 / 票 / 灵魂不在背包桶里，走 [wallet]。
enum StockScope {
  /// 只看背包（刷图内部的消耗、判断掉落放不放得下）。
  bag,

  /// 背包 + 仓库（强化 / 进阶 / 洗练 / 炼丹 / 开格 / 进本前补齐）。
  ///
  /// 开关 `SlotSettings.bagWarehouse` 关闭时**退化成 [bag]** —— 由 [Stock] 自己判，
  /// 调用方不用再写一遍 `if (enabled)`。
  bagAndWarehouse,

  /// 货币（`coin` / `ticket` / `spirit`…），不进背包桶。
  wallet,
}

/// 一次计数的结果：**已知量 + 完整性**。
///
/// 老代码用 `int?` 表示数量，于是 `null` 同时兼任「判不了」和「没有」，
/// 每个调用点自己决定要不要 `?? 0`（`consumption.dart:118`、`equ_reset.dart:74`、
/// `magic_weapon_ops.dart:230/254` 都是这么写的）—— 这正是"显示 0 个"误报的来源。
///
/// 这里把两件事拆开：
/// * [known]：已经数出来的量（`null` = 一个来源都没读成）；
/// * [complete]：还有没有**读不到**的来源（`false` = 真实值可能比 [known] 多）。
///
/// 于是"够不够"有三种答案，而不是两种：
/// * `known >= need` → 够；
/// * `!complete && known < need` → **判不了**（不能报不足，也不能当够）；
/// * `complete && known < need` → 确实不够。
class StockCount {
  const StockCount(this.known, {this.complete = true});

  /// 一个来源都读不到。
  static const StockCount unreadable = StockCount(null, complete: false);

  /// 数出来的量；`null` = 完全判不了。
  final int? known;

  /// `true` = 所有来源都读到了；`false` = 至少一个来源读不到。
  final bool complete;

  /// 有没有数出东西来（哪怕不完整）。
  bool get readable => known != null;

  /// 已知量的下限（判不了按 0，**只用于显示**，不许据此判"不足"）。
  int get floor => known ?? 0;

  /// 两个来源相加：一方读不到时保留另一方的量，并标记为不完整。
  StockCount plus(StockCount other) {
    final a = known;
    final b = other.known;
    if (a == null && b == null) return unreadable;
    return StockCount(
      (a ?? 0) + (b ?? 0),
      complete: complete && other.complete && a != null && b != null,
    );
  }

  @override
  String toString() =>
      readable ? '$known${complete ? '' : '+'}' : 'unreadable';
}

/// 一次 run 内的搬运账本（`RunLedger` 实现它）。
///
/// 放在 [Stock] 旁边是为了**避免循环 import**：`run_ledger.dart` 引 `stock.dart`，
/// 反过来不行。接口只有一个问题要回答：「本次 run 已经把多少件搬进背包了」。
abstract interface class MoveLedger {
  /// 本次 run 已从仓库搬进背包的数量（`0` = 没搬过；负数 = 净存进仓库）。
  int movedIn(String itemId);
}

/// 库存快照：**唯一**的"某件道具有多少"入口。
///
/// 只读、不改镜像（P0）。执行层真正搬运由 `SpendPlan` 产出的动作驱动。
class Stock {
  const Stock({
    this.bagOf,
    this.warehouseOf,
    this.walletOf,
    this.warehouseEnabled = false,
  });

  /// 背包计数；`null` = 拿不到背包桶（判不了，不是 0）。
  final int? Function(String itemId)? bagOf;

  /// 仓库计数；`null` = 拿不到仓库桶（判不了）。
  final int? Function(String itemId)? warehouseOf;

  /// 货币计数（`coin` / `ticket` / `spirit`…）；`null` = 没有这个来源。
  final int? Function(String itemId)? walletOf;

  /// 存档级开关：背包-仓库算法是否开启（默认关）。
  final bool warehouseEnabled;

  /// **全项目唯一**的库存构造口（A29：`Stock(` 只许出现在本文件）。
  ///
  /// 入参含义：
  /// * [bagCount] / [warehouseCount]：外部注入的计数（单测、探针、或调用方已有一份
  ///   更快/更准的来源）。**不传**才从 [info] 直接读桶 —— 两条路都走同一套
  ///   「8/9 位编号兜底 + 账本叠加」，不会因为入口不同而口径不同。
  /// * [ledger]：本次 run 的搬运账本（背包 +已搬入 / 仓库 − 已搬出）。
  /// * [propTable]：`Prop` 表，用来兼容「8 位真道具 id ↔ 9 位配置 id」两种编号。
  ///
  /// [propTable]（`Prop` 表）用来兼容「8 位真道具 id ↔ 9 位配置 id」两种编号：
  /// 背包里存的是 9 位配置 id，而 `OpenPack.consume_subType` 之类写的是 8 位真 id
  /// （`bagItemIdAlternate`，2026-11-04 用户报过「领了仙织革仍提示不足」）。
  factory Stock.of(
    Object? info, {
    bool warehouseEnabled = false,
    Object? propTable,
    int? Function(String itemId)? walletOf,
    int? Function(String itemId)? bagCount,
    int? Function(String itemId)? warehouseCount,
    MoveLedger? ledger,
  }) {
    final readBag = bagCount ?? (id) => bagItemCount(info, id);
    final readWarehouse =
        warehouseCount ?? (id) => warehouseItemCount(info, id);

    // ① 8/9 位编号兜底：直接查为 0 时再查另一种编号，查到非 0 才采用
    //    （绝不用 null 覆盖已知值）。
    int? Function(String) numbered(int? Function(String) read) =>
        _withAlternateIds(propTable, read);

    // ② 账本叠加：背包 +已搬入、仓库 −已搬出。总量不变，只是把「回包还没到」
    //    的那一段补上（见 `domain/run_ledger.dart`）。
    //    **回包已落地就不补**：`RunLedger.movedIn` 只返回「在途补偿量」，生产
    //    链路（`bag_warehouse_helper` 带 `mirrored: true`）恒为 0 —— 否则镜像里
    //    已经加过一次的背包会被再加一遍，「取几件」算少（2026-11-08 修）。
    int? Function(String) ledgered(
      int? Function(String) read, {
      required bool bagSide,
    }) {
      final book = ledger;
      if (book == null) return read;
      return (id) {
        final n = read(id);
        if (n == null) return null;
        final moved = book.movedIn(id);
        if (moved == 0) return n;
        final v = bagSide ? n + moved : n - moved;
        return v < 0 ? 0 : v;
      };
    }

    return Stock(
      bagOf: ledgered(numbered(readBag), bagSide: true),
      warehouseOf: ledgered(numbered(readWarehouse), bagSide: false),
      walletOf: walletOf,
      warehouseEnabled: warehouseEnabled,
    );
  }

  /// 仓库来源是否真的参与计数（开关开着**且**桶读得到）。
  bool get warehouseActive => warehouseEnabled && warehouseOf != null;

  /// 按 [scope] 数一件道具。
  StockCount count(String itemId, [StockScope scope = StockScope.bag]) {
    switch (scope) {
      case StockScope.bag:
        final n = bagOf?.call(itemId);
        return n == null ? StockCount.unreadable : StockCount(n);
      case StockScope.bagAndWarehouse:
        if (!warehouseEnabled) return count(itemId, StockScope.bag);
        final bag = count(itemId, StockScope.bag);
        final wh = warehouseOf?.call(itemId);
        return bag.plus(wh == null ? StockCount.unreadable : StockCount(wh));
      case StockScope.wallet:
        final n = walletOf?.call(itemId);
        return n == null ? StockCount.unreadable : StockCount(n);
    }
  }

  /// 背包里这件道具的数量（`null` = 判不了）。给"只看背包"的旧调用点过渡用。
  int? bagCount(String itemId) => bagOf?.call(itemId);

  /// 仓库里这件道具的数量（`null` = 判不了）。
  int? warehouseCount(String itemId) => warehouseOf?.call(itemId);

  /// 换一份货币来源（[Stock.of] 之后补注入用）。
  Stock withWallet(int? Function(String itemId)? walletOf) => Stock(
        bagOf: bagOf,
        warehouseOf: warehouseOf,
        walletOf: walletOf,
        warehouseEnabled: warehouseEnabled,
      );

  /// 给两个来源补上「8 位真道具 id ↔ 9 位配置 id」的兜底（`bagItemIdAlternate`）。
  ///
  /// 背包里存 9 位配置 id，而 `OpenPack.consume_subType` 之类写 8 位真 id
  /// （2026-11-04 用户报过「领了仙织革仍提示不足」）—— 这类换算以前散在
  /// `bagItemCountAny` 里，只被开格用过；现在所有走 [Stock] 的判定都自动带。
  ///
  /// 只在"直接查为 0"时才去查另一种编号，查到非 0 才采用，绝不用 `null` 覆盖已知值。
  Stock withPropTable(Object? propTable) {
    if (propTable is! Map) return this;
    int? Function(String)? wrap(int? Function(String itemId)? base) =>
        base == null ? null : _withAlternateIds(propTable, base);

    return Stock(
      bagOf: wrap(bagOf),
      warehouseOf: wrap(warehouseOf),
      walletOf: walletOf,
      warehouseEnabled: warehouseEnabled,
    );
  }

  /// 换一个开关状态（模板 / 默认值预览用）。
  Stock withWarehouse(bool enabled) => Stock(
        bagOf: bagOf,
        warehouseOf: warehouseOf,
        walletOf: walletOf,
        warehouseEnabled: enabled,
      );

  /// **整单预演视图**：把 [scope] 下的可用总量折成「只有背包一袋」。
  ///
  /// 装备进阶这类"一批装备共用同一堆高阶材料"的预演，要连续模拟
  /// 「兑换 → 消耗 → 再算下一件」。分成背包 / 仓库两个桶来扣很易错（取料通道
  /// 本来就能把仓库搬到背包），所以预演里统一把总量当成一袋、仓库恒 0，
  /// 再用 [withBagDelta] 往上叠模拟增减。**只读，不改镜像**。
  ///
  /// [scope] 取任务自己的 `spendScope`：开关关着时 `count` 自己退化成只看背包。
  Stock projected([StockScope scope = StockScope.bagAndWarehouse]) {
    int? total(String id) => count(id, scope).known;
    return Stock(
      bagOf: total,
      warehouseOf: (_) => 0,
      walletOf: walletOf,
      warehouseEnabled: false,
    );
  }

  /// 在预演视图上叠加一份「假设已经发生」的增减（不改镜像）。
  ///
  /// [delta] 是 `itemId → 增减量`（负数 = 已消耗）。**按引用持有**：预演循环里
  /// 继续改这份 Map，读到的就是最新状态，无需每步重建 [Stock]。
  /// 注意它只改背包侧，配 [projected]（仓库恒 0）使用；不要拿它改真实库存。
  Stock withBagDelta(Map<String, int> delta) {
    // 不能因为初始为空就返回 `this`：调用方持有的是同一份 Map，后面会往里写；
    // 返回自身会让所有模拟增减都失效（整单预演会永远判「兑换后还不够」）。
    final base = bagOf;
    final int? Function(String)? wrapped = base == null
        ? null
        : (id) {
            final n = base(id);
            if (n == null) return null;
            final v = n + (delta[id] ?? 0);
            return v < 0 ? 0 : v;
          };
    return Stock(
      bagOf: wrapped,
      warehouseOf: warehouseOf,
      walletOf: walletOf,
      warehouseEnabled: warehouseEnabled,
    );
  }
}

/// 进本 / 刷图这类"**只有背包可用**"的消耗范围（用户 2026-11-06 拍板）。
///
/// 单独给常量是为了让调用点读起来就是一句话，而不是散落的 `StockScope.bag`。
const StockScope kBagOnlyScope = StockScope.bag;

/// 给一个"按 id 数数"的读取器补上 **8 位真道具 id ↔ 9 位配置 id** 的兜底。
///
/// 只在"直接查为 0"时才去查另一种编号，且把**所有**另一种编号都查一遍再求和
/// ——8 位 id 会被多行复用（燕之翼 `101030001` 与青雀凝华 `101030129` 共用
/// `50515057`），只挑一行就会恒为 0。查到非 0 才采用，绝不用 `null` 覆盖已知值。
int? Function(String) _withAlternateIds(
  Object? propTable,
  int? Function(String) read,
) {
  if (propTable is! Map) return read;
  return (id) {
    final direct = read(id);
    if (direct == null || direct > 0) return direct;
    var sum = 0;
    var sawAny = false;
    for (final alt in bagItemIdAlternates(propTable, id)) {
      final n = read(alt);
      if (n == null) continue;
      sawAny = true;
      sum += n;
    }
    return sawAny && sum > 0 ? sum : direct;
  };
}

/// 主界面类操作（强化 / 进阶 / 洗练 / 炼丹 / 开格）的消耗范围。
const StockScope kBagWarehouseScope = StockScope.bagAndWarehouse;
