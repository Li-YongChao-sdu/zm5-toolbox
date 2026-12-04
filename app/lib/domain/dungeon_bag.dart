/// 副本的**背包判据**（配置驱动纯逻辑）：这关能不能开背包、进本前背包够不够、
/// 一轮副本最坏要几个新格子。
///
/// **为什么单独一个文件**：这三件事在官方是三条互不相干的代码链
/// （`ModelManager.getCanOpenBag` / `UserModelManager.getHasEnoughBag` / 掉落表），
/// 但对我们来说是**同一个决策**：跑这一趟会不会把包装满、满了以后能不能救。
/// 收在一处，刷图 / 活动BOSS / 镇妖塔 / 福禄寿 共用，不各写一份。
library;

import '../core/util.dart';
import 'bag.dart';

// ---------------------------------------------------------------------------
// 一、这关副本里能不能打开背包
// ---------------------------------------------------------------------------

/// **这关副本里能不能打开背包**。判据逐条照抄官方，全部由配置字段驱动，
/// **不硬编码任何关卡名单**。
///
/// 官方三条链（顺序即下面代码顺序）：
///
/// 1. `ModelManager.getCanOpenBag:645-667` —— 返回 false 的四种：
///    `isTongTian()`（`id==1100101`）/ `countdownMode>0` / `isRelic()`（`type==14`）
///    / `islh()`（`type==16`）。**镇妖塔 152 关全部 `countdownMode>0`，卡在这一条。**
/// 2. `UIBattleLayer.as:274-296` 的**按钮灰化**：`isMultiplayer || isPk(50020) ||
///    isPetPk(50030) || isPetTower(900101~900112) || isUnionBoss(800101~800190)
///    || isWorldBoss(1300101~1301299) || isXingDou || getCanOpenBag()==false`
///    → 除 `btn_sz` 外全部 `SetEnabled(false)`；后面还有一条
///    `fixedAttribute || fixedUserAttribute` → 同样除 `btn_sz` 全灰。
/// 3. `UIBattleLayer.as:192-207` 的**按钮清单**：`fixedAttribute && isNewPlayer` → `[]`；
///    否则 `isChapter()`（`type==13`）或 `isHetiBattle()`（`id==500141/500142`）
///    → 只剩 `["btn_sz"]`。清单外的按钮同样没有背包。
///
/// `isXingDou` 是运行态判据（不在 `LevelConfigVO` 里，配置判不了）——
/// 我们不做那个玩法，不影响。
///
/// 表拿不到 / 关卡不在表里 → **true**（不拦；我们只对认得出的关卡下结论）。
bool canOpenBagIn(Object? Function(String)? tables, int mid) {
  final row = _dungeonRowOf(tables, mid);
  if (row == null) return true;
  final type = asInt(row['type'], orElse: -1);

  // ① getCanOpenBag
  if (mid == 1100101) return false; // isTongTian
  if (asInt(row['countdownMode']) > 0) return false;
  if (type == 14) return false; // isRelic
  if (type == 16) return false; // islh

  // ② 锁属性 → 除设置外全灰
  if (asInt(row['fixedAttribute']) == 1) return false;
  if (asInt(row['fixedUserAttribute']) == 1) return false;

  // ③ PK / 宠物玩法 → 全灰
  if (mid == 50020 || mid == 50030) return false;
  if (mid >= 900101 && mid <= 900112) return false; // isPetTower
  if (mid >= 800101 && mid <= 800190) return false; // isUnionBoss
  if (mid >= 1300101 && mid <= 1301299) return false; // isWorldBoss

  // ④ 按钮清单只剩设置
  if (type == 13) return false; // isChapter
  if (mid == 500141 || mid == 500142) return false; // isHetiBattle
  if (mid == 50070) return false; // isPetLeiTai
  if (mid == 2000101 || mid == 2000201) return false; // isPetBrawl

  return true;
}

/// 打不开背包的**原因**（一句人话，给日志/提示用）；能开 → null。
///
/// 与 [canOpenBagIn] 同一套判据，只是把命中的那条说出来 ——
/// 用户看到「镇妖塔（倒计时副本）里打不开背包」比看到 `false` 有用得多。
String? bagClosedReasonOf(Object? Function(String)? tables, int mid) {
  if (canOpenBagIn(tables, mid)) return null;
  final row = _dungeonRowOf(tables, mid);
  if (row == null) return null;
  final type = asInt(row['type'], orElse: -1);
  if (mid == 1100101) return '通天塔里打不开背包';
  if (asInt(row['countdownMode']) > 0) return '倒计时副本里打不开背包';
  if (type == 14) return '遗迹副本里打不开背包';
  if (type == 16) return '轮回副本里打不开背包';
  if (asInt(row['fixedAttribute']) == 1) return '锁属性副本里打不开背包';
  if (asInt(row['fixedUserAttribute']) == 1) return '锁角色属性副本里打不开背包';
  if (type == 13) return '章节关里打不开背包';
  return '这个副本里打不开背包';
}

// ---------------------------------------------------------------------------
// 二、背包还剩几个空格（官方 `BagModelManager.getBagEmpty(type)`）
// ---------------------------------------------------------------------------

/// 各背包的剩余空格。`null` 字段 = 那个桶的容量/形态读不出来。
///
/// 官方四个「玩家能开」的桶（`BagModelManager.as:135-139` 的容量赋值）：
/// `equipBagMax` / `fashionBagMax` / `itemBagMax` / `consumablesBagMax`；
/// 另加符文 / 羽毛 / 阵旗三个专桶（同处 `:139,145,146`）。
class BagCells {
  const BagCells({
    this.equip,
    this.material,
    this.consume,
    this.fashion,
    this.rune,
    this.feather,
    this.flag,
  });

  /// 装备背包空格（`equipBagMax − 装备件数`）。
  final int? equip;

  /// 材料背包空格（`itemBagMax − 非消耗品件数`）。
  final int? material;

  /// 消耗品背包空格（`consumablesBagMax − 消耗品件数`）。
  final int? consume;

  /// 时装背包空格。
  final int? fashion;

  /// 符文 / 羽毛 / 阵旗专桶空格。
  final int? rune;
  final int? feather;
  final int? flag;

  bool get known => equip != null && material != null && consume != null;

  /// 四个「官方 bagLimit 段」的最小空格（判「够不够」时取最紧的那个）。
  @override
  String toString() =>
      '装备${equip ?? '?'}/材料${material ?? '?'}/消耗品${consume ?? '?'}/时装${fashion ?? '?'}';
}

/// 从存档 `info` 读各背包剩余空格。**判不了 → 对应字段 null**（不猜 0）。
///
/// [classOf] 用来把合并桶 `info.bag.item` 里的条目分到材料/消耗品
/// （官方 `ItemVo.isConsume`；见 `domain/bag.dart::bagClassOf`）。
BagCells? bagCellsOf(
  Object? info, {
  required BagClass? Function(String itemId) classOf,
}) {
  if (info is! Map) return null;
  final bag = info['bag'];
  if (bag is! Map) return null;

  int? freeOf(String maxKey, String bucket) {
    final max = asInt(bag[maxKey], orElse: 0);
    if (max <= 0) return null;
    final entries = bagEntriesOfBucket(bag[bucket]);
    if (entries == null) return null;
    return max - entries.length;
  }

  final usage = bagUsage(info, classOf: classOf);
  return BagCells(
    equip: freeOf('equipBagMax', 'equip'),
    material: usage?.material.free,
    consume: usage?.consume.free,
    fashion: freeOf('fashionBagMax', 'fashion'),
    rune: freeOf('runeBagMax', 'rune'),
    feather: freeOf('featherBagMax', 'feather'),
    flag: freeOf('formationFlagBagMax', 'formationFlag'),
  );
}

// ---------------------------------------------------------------------------
// 三、官方 `Dungeon.bagLimit` 四段预留
// ---------------------------------------------------------------------------

/// `Dungeon.bagLimit` 解析结果（四段：**装备;材料;消耗品;时装**）。
///
/// 官方 `LevelConfigVO.getbagLimit:598-641`：按分号切四段，`>0` 的才是一条要求，
/// 每条带 `name`（装备/材料/消耗品/时装）与 `needNum`（要预留几格）。
/// `-1` / 空 = 这一段不要求 → **解析时就归零**，所以本类字段值域只有
/// `0`（不要求）与 `>0`（要预留几格）两种，不会出现负数。
class BagLimit {
  const BagLimit({
    this.equip = 0,
    this.material = 0,
    this.consume = 0,
    this.fashion = 0,
  });

  final int equip;
  final int material;
  final int consume;
  final int fashion;

  bool get isEmpty => equip <= 0 && material <= 0 && consume <= 0 && fashion <= 0;
}

/// 读 `Dungeon.bagLimit`；没配 / 全 `-1` → null（官方 `HasbagLimit()` 为假）。
BagLimit? bagLimitOf(Object? Function(String)? tables, int mid) {
  final row = _dungeonRowOf(tables, mid);
  if (row == null) return null;
  final raw = '${row['bagLimit'] ?? ''}';
  if (raw.isEmpty || raw == '-1' || raw == '-1;-1;-1;-1') return null;
  final p = raw.split(';');
  // **负数一律归零**：官方这里 `-1` 表示「这一段不要求」（`-1;2;1;-1`
  // = 装备不要求 / 材料预留 2 格 / 消耗品 1 格 / 时装不要求）。
  // 直接把 -1 读进来，「预留几格」这个字段就会出现负格数 —— 下游虽然靠
  // `need <= 0` 跳过了它（所以用户侧没出错），但数据语义是错的：
  // 本类对外只有一个含义 —— **0 = 不要求，正数 = 要预留几格**。
  int at(int i) {
    if (i >= p.length) return 0;
    final v = asInt(p[i], orElse: 0);
    return v > 0 ? v : 0;
  }
  final limit = BagLimit(
    equip: at(0),
    material: at(1),
    consume: at(2),
    fashion: at(3),
  );
  return limit.isEmpty ? null : limit;
}

/// 官方 `UserModelManager.getHasEnoughBag:728-758`：**进本前**按 `bagLimit` 逐段比空格，
/// 不够就拦，提示原文口径是「需要预留【材料】背包 N 个格子」（`Tips` 303）。
///
/// 返回 null = 放行（没配 `bagLimit` / 空格读不出来 —— 不猜、不拦）。
///
/// 这类关**全部打不开背包**（`fixedAttribute=1` 的活动BOSS 普通档），
/// 所以这是它们唯一的机会：拦在门外比进去卡死好。
String? bagLimitBlockReason(
  BagCells? cells,
  BagLimit? limit,
) {
  if (limit == null || cells == null) return null;

  final checks = <(String, int, int?)>[
    ('装备', limit.equip, cells.equip),
    ('材料', limit.material, cells.material),
    ('消耗品', limit.consume, cells.consume),
    ('时装', limit.fashion, cells.fashion),
  ];
  for (final (name, need, free) in checks) {
    if (need <= 0 || free == null) continue;
    // 官方口径（`Tips` 303），不加「背包已满：」前缀 —— 调用方那行已经有
    // 「跳过：」/「背包已满」的语境，再叠一层就是「跳过：背包已满：需要预留…」。
    if (need > free) return '需要预留【$name】背包 $need 个格子';
  }
  return null;
}

// ---------------------------------------------------------------------------
// 四、掉落组 → 最坏占几个格
// ---------------------------------------------------------------------------

/// 一组掉落**最坏**要占几个新格子（按背包桶分开）。
///
/// 先按**能不能堆叠**分两类，这是官方 `BagVO.addItem`（`:35-72`）的口径：
/// **只有 `type == "item"` 才按 id 累加 `count`**（材料 / 消耗品），
/// 其余类型按 `entityId` 每件各占一格（装备 / 符文 / 羽毛 / 阵旗）。
///
/// * 材料/消耗品（**可堆叠**）：`itemId` 是候选 id 列，`itemMaxNum` 是这一组最多
///   掉几件 → 占格 = `min(候选种类数, itemMaxNum)`（同 id 进同一格，只有不同 id
///   才吃新格）；
/// * 装备（**不堆叠**）：`equMaxNum` = 总件数 → 占格 = `equMaxNum`；
/// * 符文 / 羽毛 / 阵旗（**不堆叠**，`Rune`/`Feather`/`FormationFlag` 是带属性
///   词条的独立实例）→ 占格 = `runeMaxNum` / `featherMaxNum` /
///   `formationFlagMaxNum`（**件数**，不是候选种类数）。
///
/// **材料 vs 消耗品的拆分是估算**：`itemMaxNum` 是总件数，不告诉我们会掉哪个桶。
/// 按两边候选**种类数**比例分配（向上取整）—— 单选桶的组（绝大多数）因此是精确的，
/// 混选桶的组偏保守。宁可拦错，不放过。
///
/// **材料 vs 消耗品的拆分是估算**：`itemMaxNum` 是总件数，不告诉我们会掉哪个桶。
/// 按两边候选**种类数**比例分配（向上取整）—— 单选桶的组（绝大多数）因此是精确的，
/// 混选桶的组偏保守。宁可拦错，不放过。
class DropCells {
  const DropCells({
    this.material = 0,
    this.consume = 0,
    this.equip = 0,
    this.rune = 0,
    this.feather = 0,
    this.flag = 0,
  });

  final int material;
  final int consume;
  final int equip;
  final int rune;
  final int feather;
  final int flag;

  DropCells operator +(DropCells o) => DropCells(
        material: material + o.material,
        consume: consume + o.consume,
        equip: equip + o.equip,
        rune: rune + o.rune,
        feather: feather + o.feather,
        flag: flag + o.flag,
      );

  /// 跑 [n] 轮后的最坏占格。
  ///
  /// **只有「不堆叠」的那几桶才随轮数线性涨**（装备 / 符文 / 羽毛 / 阵旗——
  /// 每件是独立实例，一件一格，见 `BagVO.as:35-72`：只有 `type=="item"` 才按
  /// id 累加 `count`，其余按 `entityId` 各占一格）。
  ///
  /// 材料 / 消耗品**不乘**：`Dungeon.dropId` 是固定掉落组，第 2 轮掉的是同一批
  /// 候选 id，同 id 堆进同一格（全库没有「道具堆叠上限」字段，`Prop` 表也没有）。
  /// 2026-10-31 修：之前一律 `* n`，把 50 轮算成 250 格，把不限次的普通关全拦了。
  ///
  /// [equipmentClearedEachRound] = 每轮跑完会清装备（主线 / 精英的「只留最高战力
  /// 装备」「出售掉落装备」、神兽森林「保留 N 件」、刷饰品自动清包）：这时装备
  /// **不会跨轮累积**，只算一轮的量；符文 / 羽毛 / 阵旗没有对应清理，照旧乘。
  DropCells repeat(int n, {bool equipmentClearedEachRound = false}) {
    final k = n < 1 ? 1 : n;
    return DropCells(
      material: material,
      consume: consume,
      equip: equipmentClearedEachRound ? equip : equip * k,
      rune: rune * k,
      feather: feather * k,
      flag: flag * k,
    );
  }

  int get total => material + consume + equip + rune + feather + flag;
}

/// 一组 `Drop` 行合起来最坏占几格；认不出（表缺 / 行不存在）→ null。
///
/// **跨组合并后再数**，不是逐组相加 —— 同一件材料在多组里出现（镇妖塔一座塔的
/// 4 个掉落组重复用 `14001`/`14501`）会堆叠进同一个格子，逐组加会算成 10 倍。
DropCells? dropCellsOf(
  Object? Function(String)? tables,
  Iterable<int> dropIds, {
  required BagClass? Function(String itemId)? classOf,
}) {
  final table = tables?.call('Drop');
  if (table is! Map) return null;

  final itemIds = <int>{};
  final runeIds = <int>{};
  final featherIds = <int>{};
  final flagIds = <int>{};
  var itemMax = 0;
  var equipMax = 0;
  var runeMax = 0;
  var featherMax = 0;
  var flagMax = 0;
  var sawAny = false;

  for (final id in dropIds) {
    if (id <= 0) continue;
    final raw = table['$id'] ?? table[id];
    if (raw is! Map) continue;
    sawAny = true;
    final row = raw.cast<Object?, Object?>();
    itemIds.addAll(_idList(row['itemId']));
    runeIds.addAll(_idList(row['runeId']));
    featherIds.addAll(_idList(row['featherId']));
    flagIds.addAll(_idList(row['formationFlagId']));
    itemMax += asInt(row['itemMaxNum'], orElse: 0);
    runeMax += asInt(row['runeMaxNum'], orElse: 0);
    featherMax += asInt(row['featherMaxNum'], orElse: 0);
    flagMax += asInt(row['formationFlagMaxNum'], orElse: 0);
    // 装备**不堆叠**：掉两件同名装备就是两个格子，所以按「总件数」算而不是按种类。
    equipMax += asInt(row['equMaxNum'], orElse: 0);
  }
  if (!sawAny) return null;

  // 材料 / 消耗品：同一 id 只占一格 → 先按 id 分类数，再用「总件数」截断。
  // **卡牌道具（`isConsume == 2`）不算格子**：它进独立袋 `cardItem`，不占材料袋
  // 容量（官方 `initItemBag` 只给材料 / 消耗品设 `*BagMax`）。算进来会虚报预留格数，
  // 把本来打得过的关拦在门外（2026-11-09）。
  final materialIds = <int>[];
  final consumeIds = <int>[];
  for (final id in itemIds) {
    switch (classOf?.call('$id')) {
      case BagClass.consume:
        consumeIds.add(id);
      case BagClass.card:
        break; // 不占材料 / 消耗品格
      case BagClass.material:
      case null:
        materialIds.add(id); // 查不到归属 → 归材料（多数掉落是材料，偏保守）
    }
  }
  var matCells = materialIds.length;
  var useCells = consumeIds.length;
  final total = matCells + useCells;
  if (itemMax > 0 && total > itemMax) {
    // 总件数比种类还少 → 按种类比例缩（材料优先，因为绝大多数掉落是材料）
    if (useCells == 0) {
      matCells = itemMax;
    } else if (matCells == 0) {
      useCells = itemMax;
    } else {
      useCells = (itemMax * useCells / total).ceil();
      if (useCells > itemMax) useCells = itemMax;
      matCells = itemMax - useCells;
    }
  }

  // 符文 / 羽毛 / 阵旗 = **装备性质**（`Rune` / `Feather` / `FormationFlag` 三张
  // 独立表，带品质与词条，每件是独立实例）→ 占格 = **件数**，不是候选种类数。
  // `xxxMaxNum` 就是这一组最多掉几件；没配（<=0）但有候选 → 保守按种类数
  // （每种都可能落到不同件上）。
  // 2026-10-31 修：之前用 `min(种类数, 件数)`，3 种候选能掉 6 件时算成 3 格，
  // 低估一半（用户实测：符文/羽毛/阵旗都不堆叠）。
  int pieces(Iterable<int> ids, int maxNum) {
    if (ids.isEmpty) return 0;
    return maxNum > 0 ? maxNum : ids.length;
  }

  return DropCells(
    material: matCells,
    consume: useCells,
    equip: equipMax,
    rune: pieces(runeIds, runeMax),
    feather: pieces(featherIds, featherMax),
    flag: pieces(flagIds, flagMax),
  );
}

/// 掉落 id 列 → 正整数列表（`-1` / 空 / 非数字全丢，去重）。
///
/// **两种分隔符都要认**：`Dungeon.dropId` 里有 `3004,3005,3071,12001`（逗号）
/// 也有 `7001;7002;7003;7004;7005,7006`（混用）—— 只认分号会整条读空。
List<int> _idList(Object? v) {
  final out = <int>[];
  if (v == null) return out;
  for (final part in '$v'.split(RegExp(r'[;,]'))) {
    final n = int.tryParse(part.trim());
    if (n != null && n > 0 && !out.contains(n)) out.add(n);
  }
  return out;
}

/// 这一关**一轮**最坏占几个格（含关卡链上的随机房间：按最坏全抽）。
///
/// 数据源 = `Dungeon.dropId`（`;` 分隔的一列掉落组）。
/// 判不了（没配 dropId / 表缺）→ null。
///
/// **噩梦 / 活动关的兜底**：这类关 `dropId` 是 `-1;-1;…`（掉落不写在这张表，
/// 由服务端按 `getDungeonTreasureDrop` 现给），但 `showItemIds` 会列出"本关会掉
/// 哪些道具"。2026-10-31 真号实测：莎莎号打 `40030 玉英宫`，`dropId` 全 -1 →
/// 判不了 → 放行 → 打完宝箱把材料背包填满，最后 `turnCard` 被服务端拒
/// 「请预留1个材料背包格子」，次数已经扣了。所以这里退回按 `showItemIds`
/// 的**种类数**估（每种占一格，偏保守 —— 宁可拦错）。
DropCells? levelRoundCellsOf(
  Object? Function(String)? tables,
  int mid, {
  required BagClass? Function(String itemId)? classOf,
}) {
  final row = _dungeonRowOf(tables, mid);
  if (row == null) return null;
  final ids = _idList(row['dropId']);
  if (ids.isNotEmpty) {
    return dropCellsOf(tables, ids, classOf: classOf);
  }
  // `dropId` 全无效 → 用展示列估（只分材料 / 消耗品两种桶，`showItemIds`
  // 里出现的都是道具，不涉及装备）。
  final shown = _idList(row['showItemIds']);
  if (shown.isEmpty) return null;
  var mat = 0;
  var use = 0;
  for (final id in shown) {
    switch (classOf?.call('$id')) {
      case BagClass.consume:
        use++;
      case BagClass.card:
        break; // 卡牌道具不占材料 / 消耗品格（独立袋）
      case BagClass.material:
      case null:
        mat++; // 查不到归属 → 归材料（偏保守）
    }
  }
  // 噩梦类关卡通关后还要**翻牌**（`getCard` + `turnCard`），服务端翻牌时同样
  // 要一个材料格 —— 真实拒绝原文就是「请预留1个材料背包格子」（2026-10-31 实测）。
  // 不把这 1 格算进去，就会出现「跑前放行 → 打完宝箱包满了 → 翻牌被拒」。
  mat += 1;
  return DropCells(material: mat, consume: use);
}

/// **镇妖塔**某一层**一轮**（5 座塔 + 层宝箱）最坏占几个格。
///
/// `DemonTowerChallenge.towerDropId` 是**分号分 5 段**（= 一轮要连打的 5 座塔，
/// 每段是该座塔的掉落组），`treasureDropId` 是这一层的**共享宝箱**掉落组。
///
/// 这是「镇妖塔掉落事前不可知」那句话的**反证**：配置里写得很清楚
/// （旧注释与旧文档写错了，2026-10-31 核正）。
DropCells? towerRoundCellsOf(
  Object? Function(String)? tables,
  int layer, {
  required BagClass? Function(String itemId)? classOf,
}) {
  final table = tables?.call('DemonTowerChallenge');
  if (table is! Map) return null;
  final raw = table['$layer'] ?? table[layer];
  if (raw is! Map) return null;
  final row = raw.cast<Object?, Object?>();

  final ids = <int>[];
  for (final seg in '${row['towerDropId'] ?? ''}'.split(';')) {
    for (final part in seg.split(',')) {
      final n = int.tryParse(part.trim());
      if (n != null && n > 0) ids.add(n);
    }
  }
  // ⚠️ **不加 `treasureDropId`**：它是同一层 5 座塔掉落组的**扁平重复**
  // （层1 = `14001,14501` × 8 + `14002,14502`），客户端 `DemonTowerChallengeVo`
  // 根本没这个字段、代码从不读它。两边都算等于把同一批东西数两遍。
  if (ids.isEmpty) return null;
  return dropCellsOf(tables, ids, classOf: classOf);
}

// ---------------------------------------------------------------------------
// 五、跑前总闸
// ---------------------------------------------------------------------------

/// **跑前**背包够不够跑这一趟；返回一句人话 = 别跑（要先清包），null = 放行。
///
/// 两条判据，优先级从准到宽：
/// 1. 这关配了 `Dungeon.bagLimit` → 官方 `getHasEnoughBag` 原样（**精确**）；
///    这类关（活动BOSS 普通档）**打不开背包**，只能拦在门外。
/// 2. 否则按掉落组估最坏占格（[DropCells.repeat]：[rounds] **只放大不堆叠的桶**，
///    材料/消耗品不随轮数涨），与剩余空格比（**估**）。
///    判不了（无 dropId / 表缺 / 背包读不出）→ **放行**，交给跑中检查
///    （A 类能开背包的玩法有挂起兜底，不需要在这里下重手）。
///
/// [extraCells] = 固定路径后面那几关的**一轮**占格（未按轮数放大，本函数统一乘）。
///
/// [equipmentClearedEachRound] = 每轮结束会清装备：装备只算一轮的量，不随轮数涨
/// （2026-11-15 用户报「背包里没装备，跑前却说需 600 格」——隐藏支线每轮掉 2 件
/// 装备 × 300 轮被线性放大，而「只留最高战力装备」每轮都会卖掉多余的）。
/// 运行期还有 `BagWatch` 按轮后实测兜底，清不干净会在轮边界停下，不会卡死。
String? dungeonBagPrecheck(
  Object? Function(String)? tables,
  BagCells? cells,
  int mid, {
  required BagClass? Function(String itemId)? classOf,
  int rounds = 1,
  DropCells? extraCells,
  bool equipmentClearedEachRound = false,
}) {
  final official = bagLimitBlockReason(cells, bagLimitOf(tables, mid));
  if (official != null) return official;

  final perRound = levelRoundCellsOf(tables, mid, classOf: classOf);
  // 入口关本身估不了、但路径后面几关估得了时，仍按已知的尾部判（已知下界
  // 都放不下就肯定放不下）；两边都判不了才放行。
  if (perRound == null && extraCells == null) return null;
  DropCells scaled(DropCells c) =>
      c.repeat(rounds, equipmentClearedEachRound: equipmentClearedEachRound);
  var need = perRound == null ? const DropCells() : scaled(perRound);
  if (extraCells != null) need = need + scaled(extraCells);

  if (cells == null) return null;
  return dropCellsBlockReason(cells, need);
}

/// 「这几个桶要 [need] 格，现在够不够」—— 不够给人话，够 / 判不了给 null。
///
/// 从 [dungeonBagPrecheck] 里抽出来的公共段：镇妖塔按整轮预算判、活动关按
/// `bagLimit` 判，都能直接用它，不必各自重写一遍比较逻辑。
String? dropCellsBlockReason(BagCells cells, DropCells need) {
  final parts = <String>[];
  void check(String name, int n, int? free) {
    if (n <= 0 || free == null) return;
    if (n > free) parts.add('$name背包剩 $free 格，需 $n 格');
  }

  check('材料', need.material, cells.material);
  check('消耗品', need.consume, cells.consume);
  check('装备', need.equip, cells.equip);
  check('符文', need.rune, cells.rune);
  check('羽毛', need.feather, cells.feather);
  check('阵旗', need.flag, cells.flag);

  if (parts.isEmpty) return null;
  // 不加「背包已满：」前缀（同 [bagLimitBlockReason]）——调用方的行里已有语境。
  return parts.join('，');
}

// ---------------------------------------------------------------------------
// 内部小工具
// ---------------------------------------------------------------------------

Map<Object?, Object?>? _dungeonRowOf(Object? Function(String)? tables, int mid) {
  if (mid <= 0) return null;
  final t = tables?.call('Dungeon');
  if (t is Map) {
    final r = t['$mid'] ?? t[mid];
    if (r is Map) return r.cast<Object?, Object?>();
  }
  if (t is List) {
    for (final r in t) {
      if (r is Map && asInt(r['id']) == mid) return r.cast<Object?, Object?>();
    }
  }
  return null;
}
