/// **「高换低」（`PropExchange`）的唯一实现**（2026-11-08 架构收口）。
///
/// 收口之前，同一件事有 4 份实现：
/// * 装备进阶 `equip_ops.advanceExchangeSourcesOf / Covers / PlanOf`（只数背包）；
/// * 法宝 `magic_weapon_ops.magicWeaponOpsExchangePlan`（`Stock`，口径对）；
/// * 炼丹炉合成 `stove_compose.exchangeMaterial`（`stove.materialCount`，只数背包）;
/// * 冲三级炉 `stove_level_three._exchange`（同上）。
///
/// 四份各写一遍「数量从哪来」，于是同一种 bug 反复出现 —— 2026-11-08 用户报
/// 「装备进阶必须手动把材料放进背包才提示可执行」「炼丹炉也一样」。
///
/// 从这里开始，规则只有三条：
/// 1. **判定与执行都调 [planExchange]**（纯函数，只读库存 + 兑换表，不发包）；
/// 2. **数量只能来自 [Stock]**（`stock.count(id, scope)`）—— 本文件不读任何桶，
///    所以「只看背包」这种口径写不出来；
/// 3. **发包只有一处**：`tasks/exchange_exec.dart::runExchangePlan`。
///
/// 兑换语义（`docs/mech/bag.md`，`PropExchView.as:96-108`）：
/// 同 `type`、源 `level` **更高**、1:1、从低阶往高阶用（省着用最高阶）。
library;

import 'exchange_index.dart' show PropExchangeIndex;
import 'spend_plan.dart' show ItemNeed;
import 'stock.dart' show Stock, StockCount, StockScope, kBagWarehouseScope;

/// 一笔兑换：`num` 个 [sId] 1:1 换成 [tId]。
///
/// 两个 id 都是**兑换表里的键**（9 位配置 id，`PropExchange` 行键），
/// 与背包桶、`Prop` 表的编号一致。
class ExchangeAction {
  const ExchangeAction({
    required this.tId,
    required this.sId,
    required this.num,
  });

  final int tId;
  final int sId;
  final int num;

  @override
  String toString() => '$sId→$tId×$num';
}

/// 兑换预演结果：**要发哪些包** + **能不能补齐** + **判不判得了**。
///
/// 四态与 run 拿的是同一个对象，所以不会再出现
/// 「芯片说可高换低、日志说材料不足」（`docs/TASK-FACES.md` §12）。
class ExchangePlan {
  const ExchangePlan({
    this.actions = const <ExchangeAction>[],
    this.shortTargets = const <int>[],
    this.unknown = false,
  });

  /// 逐笔兑换（同 `(tId, sId)` 已合并）。
  final List<ExchangeAction> actions;

  /// 补不齐的目标材料（空 = 全部补齐）。
  final List<int> shortTargets;

  /// `true` = 有来源读不到（判不了）—— 调用方**不许**把它当「不足」报。
  final bool unknown;

  static const ExchangePlan none = ExchangePlan();

  /// 所有缺口都补得齐（`true` 时 [actions] 就是完整的兑换清单）。
  bool get enough => shortTargets.isEmpty && !unknown;

  bool get isEmpty => actions.isEmpty;

  /// 一共要换多少个。
  int get total => actions.fold(0, (s, a) => s + a.num);

  /// 兑换要用的源材料需求（发给取料通道：`propExchange` 只认背包）。
  List<ItemNeed> get sourceNeeds {
    final byId = <int, int>{};
    for (final a in actions) {
      byId[a.sId] = (byId[a.sId] ?? 0) + a.num;
    }
    return <ItemNeed>[
      for (final e in byId.entries)
        (alternatives: <String>['${e.key}'], count: e.value),
    ];
  }
}

/// 算一份兑换计划（**纯函数**：只读 [stock] 与 [index]，不改任何状态）。
///
/// [needs] = 本次要凑齐的材料（每条 `(alternatives, count)`，`a+b` = 二选一）。
/// [scope] = 数量口径，**默认背包 + 仓库**；调用方应传任务的 `spendScope`。
/// [used] = 跨多份计划共享的「已占用源」（一次 run 里换了两次的时候传同一个 Map，
/// 避免把同一批高阶材料重复算成两笔）。
///
/// 返回的 [ExchangePlan.actions] 只包含**缺口量**（不多换）；
/// 任一缺口补不齐 → [ExchangePlan.shortTargets] 非空，调用方据此**一笔都不发**。
ExchangePlan planExchange({
  required List<ItemNeed> needs,
  required Stock stock,
  required PropExchangeIndex index,
  StockScope scope = kBagWarehouseScope,
  Map<int, int>? used,
}) {
  if (needs.isEmpty) return ExchangePlan.none;
  // 兑换表没加载 = **换不了**（不是「数量读不到」）：表是配置，缺了就是没有
  // 可换的同一 type 材料，四态该说「材料不足」而不是「数据未就绪」。
  if (index.isEmpty) {
    return ExchangePlan(
      shortTargets: <int>[
        for (final n in needs)
          if (n.alternatives.isNotEmpty)
            int.tryParse(n.alternatives.first) ?? -1,
      ],
    );
  }

  final busy = used ?? <int, int>{};
  final actions = <ExchangeAction>[];
  final shorts = <int>[];
  var unknown = false;

  void add(ExchangeAction a) {
    final i = actions.indexWhere(
      (x) => x.tId == a.tId && x.sId == a.sId,
    );
    if (i < 0) {
      actions.add(a);
      return;
    }
    final old = actions[i];
    actions[i] = ExchangeAction(
      tId: old.tId,
      sId: old.sId,
      num: old.num + a.num,
    );
  }

  for (final need in needs) {
    if (need.count <= 0) continue;
    final alts = need.alternatives
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList(growable: false);
    if (alts.isEmpty) continue;

    // ① 现有量：备选是「二选一」，取最多的那条（不是求和）。
    var have = 0;
    var readable = false;
    var complete = true;
    for (final id in alts) {
      final StockCount c = stock.count(id, scope);
      if (c.known == null) {
        complete = false;
        continue;
      }
      readable = true;
      if (!c.complete) complete = false;
      if (c.known! > have) have = c.known!;
    }
    if (!readable) {
      // 一个来源都读不到：判不了，不猜。
      unknown = true;
      continue;
    }
    var missing = need.count - have;
    if (missing <= 0) continue;

    // ② 目标：备选里第一个在兑换表里查得到的。
    ({int id, int type, int level})? target;
    for (final id in alts) {
      final sub = int.tryParse(id);
      if (sub == null) continue;
      final entry = index.entryOf(sub);
      if (entry == null) continue;
      target = (id: sub, type: entry.type, level: entry.level);
      break;
    }
    if (target == null) {
      shorts.add(int.tryParse(alts.first) ?? -1);
      if (!complete) unknown = true;
      continue;
    }

    // ③ 源：同 type、level 更高，按 level 升序用（先低阶，保高阶）。
    for (var stage = 1; stage <= index.stageCount(target.type); stage++) {
      if (missing <= 0) break;
      final src = index.targetAt(target.type, stage);
      if (src == null || src.level <= target.level) continue;
      final c = stock.count('${src.sub}', scope);
      if (c.known == null) {
        complete = false;
        continue;
      }
      final left = c.known! - (busy[src.sub] ?? 0);
      if (left <= 0) continue;
      final take = missing < left ? missing : left;
      busy[src.sub] = (busy[src.sub] ?? 0) + take;
      add(ExchangeAction(tId: target.id, sId: src.sub, num: take));
      missing -= take;
    }
    if (missing > 0) {
      shorts.add(target.id);
      if (!complete) unknown = true;
    }
  }

  return ExchangePlan(
    actions: actions,
    shortTargets: shorts,
    unknown: unknown,
  );
}

/// 一组需求「直接够不够」—— 与 [planExchange] 同一份库存口径，只回答数量。
///
/// 给「四态先判直接、再判高换低」用：两段用的是同一个 [Stock]，
/// 不会出现「直接说够、高换低说不够」。
int exchangeHaveOf(
  List<String> alternatives,
  Stock stock, {
  StockScope scope = kBagWarehouseScope,
}) {
  var have = 0;
  for (final id in alternatives) {
    final c = stock.count(id, scope);
    final n = c.known;
    if (n != null && n > have) have = n;
  }
  return have;
}

/// 一条「可换来源」：同一兑换链里、level 比目标高的那个高阶材料。
///
/// [count] 保留「已知量 + 完整性」，某一环读不到时由
/// [ExchangeSourceStock.unknown] 统一标记，调用方不许把它当 0 报「不足」。
class ExchangeSourceEntry {
  const ExchangeSourceEntry({
    required this.sub,
    required this.level,
    required this.count,
  });

  final int sub;
  final int level;
  final StockCount count;
}

/// 某目标材料在同一兑换链里**所有更高阶材料**的可用总量（= B+C+…）。
///
/// [entries] 按 level 从低到高（默认先动低阶、保高阶），与 [planExchange] ③
/// 同源；[total] 是各环节已知量之和。[unknown] 为真时 [total] 只是下限，
/// 不能据此说「够」或「不够」。
class ExchangeSourceStock {
  const ExchangeSourceStock({
    this.entries = const <ExchangeSourceEntry>[],
    this.unknown = false,
  });

  final List<ExchangeSourceEntry> entries;

  /// 有来源读不到（表缺失 / 桶认不出 / 目标不在兑换表）。
  final bool unknown;

  int get total => entries.fold<int>(
        0,
        (int s, ExchangeSourceEntry e) => s + (e.count.known ?? 0),
      );
}

/// 统计 [targetId] 在同一兑换链里所有更高阶材料的可用总量（B+C+…）。
///
/// 跟随 [scope]：`bagAndWarehouse` 在仓库开关开着时自己会加仓库那一半，
/// 所以「源只在仓库」也算得进来。数量只从 [stock.count] 取，绝不遍历桶。
/// 表缺失 / 目标不在兑换表 / 任一环节读不到 → [ExchangeSourceStock.unknown]
/// 置位，**不许把判不了算成 0**（详情里的「可换 Z」据此显示 `—`）。
ExchangeSourceStock exchangeSourceStockOf({
  required int targetId,
  required Stock stock,
  required PropExchangeIndex index,
  StockScope scope = kBagWarehouseScope,
}) {
  if (index.isEmpty) {
    return const ExchangeSourceStock(unknown: true);
  }
  final target = index.entryOf(targetId);
  if (target == null) {
    return const ExchangeSourceStock(unknown: true);
  }
  final entries = <ExchangeSourceEntry>[];
  var unknown = false;
  for (var stage = 1; stage <= index.stageCount(target.type); stage++) {
    final src = index.targetAt(target.type, stage);
    // 同链里 level 唯一：同阶就是目标自己，排除（与 planExchange ③ 同口径，
    // 不改原函数，免得把材料算虚高）。
    if (src == null || src.level <= target.level) continue;
    final c = stock.count('${src.sub}', scope);
    if (c.known == null || !c.complete) unknown = true;
    entries.add(
      ExchangeSourceEntry(sub: src.sub, level: src.level, count: c),
    );
  }
  return ExchangeSourceStock(entries: entries, unknown: unknown);
}
