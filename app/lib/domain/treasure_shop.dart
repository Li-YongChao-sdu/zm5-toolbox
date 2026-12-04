/// 藏宝商店（官方 `ShopMore[15]`，`Shop` 表 `type==8`，入口「藏宝洞」）的
/// **唯一数据口径**（任务 / 四态规则 / 配置界面共用）。
///
/// 官方依据（`swf/decompiled` v4750）：
/// * 商品清单 = `Shop` 表里 `type == 8` 的行，`shopId` = 行内 `id`
///   （`ShopProxy.as:59-97` 按 `_loc6_.type == _type` 过滤，购买发 `vo.id`）；
/// * 可见性 = `shelfTime..underTime`、`showLevel`、`visibleAfterDungeonId` /
///   `hideAfterDungeonId`（`ShopProxy.as:65-72,120-134`）；
/// * 限购 = `weekPurchaseMaxNum` → `purchaseMaxNum` → `dayPurchaseMaxNum`
///   （`ShopMallManager.getLimitCount`，`ShopMallManager.as:123-142`）；
/// * 已购次数 = `everyWeekSetting.shopBuyCount[id]` → `everyDaySetting.shopBuyCount[id]`
///   → `info.shop[id].buyCount`（`ShopMallManager.getShopLimitNumById`，`:78-94`）；
/// * 购买只走 `scene.shopHandler.buy {shopId, count}`（`RequestProxy.as:295-298`）。
///
/// **配置里的 `268435455`（0x0FFFFFFF）= 不限**：限购 / 副本可见性三个字段都用它
/// 当哨兵；按有符号数直接比会把它当真实关卡 id，把整店判成不可见。
library;

import '../core/util.dart';

/// 藏宝商店的配置表。
const String kTreasureShopTable = 'Shop';

/// `ShopMore[15].shopType`（`ShopMoreVo.shopType`）。
const int kTreasureShopType = 8;

/// 配置里「不限」的哨兵值。
const int kTreasureShopUnlimited = 268435455;

/// 一件可兑换商品（配置行 + 当前存档已购 / 余额）。
class TreasureShopOffer {
  const TreasureShopOffer({
    required this.id,
    required this.cfg,
    required this.used,
    required this.limit,
    required this.balance,
  });

  /// 服务端商品 id（= `Shop` 行内 `id`）。
  final int id;

  /// `Shop` 配置行。
  final Map<Object?, Object?> cfg;

  /// 当前已购次数（限购口径）。
  final int used;

  /// 限购上限（`kTreasureShopUnlimited` = 不限）。
  final int limit;

  /// 当前余额（买得起判断用）；`null` = 读不到。
  final int? balance;

  String get name {
    final n = '${cfg['name'] ?? ''}';
    return n.isEmpty || n == 'null' ? '商品 $id' : n;
  }

  String get consumeType => '${cfg['consume_type'] ?? ''}';

  String get consumeSubType => '${cfg['consume_subType'] ?? ''}';

  int get consumeCount => asInt(cfg['consume_count']);

  String get sellSubType => '${cfg['sell_subType'] ?? ''}';

  int get sellCount {
    final n = asInt(cfg['sell_count'], orElse: 1);
    return n > 0 ? n : 1;
  }

  /// 剩余可买次数（不限时给一个足够大的数，调用方还会用用户填的数量收口）。
  int get remaining {
    if (limit >= kTreasureShopUnlimited) return kTreasureShopUnlimited;
    final r = limit - used;
    return r > 0 ? r : 0;
  }

  bool get exhausted => remaining <= 0;

  /// 余额够不够买一次；余额读不到 → `null`（判不了，不是「不够」）。
  bool? get affordable {
    final b = balance;
    return b == null ? null : b >= consumeCount;
  }

  /// 消耗的显示文本（如 `乾金玉×10` / `灵魂×500` / `仙魄×40`）。
  String costLabel(Object? Function(String table) tables) {
    final name = _materialName(consumeSubType, tables);
    return '$name×$consumeCount';
  }

  /// 卖出道具的中文名。
  String sellName(Object? Function(String table) tables) =>
      _materialName(sellSubType, tables);

  /// 卖出的显示文本（如 `仙玉土×1`）；数量乘 [times]。
  String sellLabel(Object? Function(String table) tables, {int times = 1}) {
    final n = sellCount * (times < 1 ? 1 : times);
    return '${sellName(tables)}×$n';
  }
}

/// 消耗币种给用户看的名字（`乾金玉` / `灵魂` / `仙魄`）。
String treasureShopCurrencyName(TreasureShopOffer offer) {
  if (offer.consumeType == 'item') return '乾金玉';
  return switch (offer.consumeSubType) {
    'spirit' => '灵魂',
    'fairyMoney' => '仙魄',
    _ => offer.consumeSubType,
  };
}

/// 当前可见、且消耗是可自动兑换的（`item` / `coin:spirit` / `coin:fairyMoney`）
/// 的商品。**按 `Shop` 表顺序**返回，已换完的也在里面（`remaining == 0`），
/// 方便界面显示「剩余限购 0」。
///
/// `ticket` / `yuanbao` 等付费货币一律跳过（任务不自动花钱）。
List<TreasureShopOffer> treasureShopOffers({
  required Object? Function(String table) tables,
  required Object? info,
  required DateTime now,
  required Map<int, int>? passedLevels,
  required int roleLevel,
  int? Function(String itemId)? bagCount,
}) {
  final table = tables(kTreasureShopTable);
  if (table is! Map) return const <TreasureShopOffer>[];
  final map = info is Map ? info.cast<Object?, Object?>() : null;
  final out = <TreasureShopOffer>[];
  for (final e in table.entries) {
    final row = e.value;
    if (row is! Map) continue;
    if (asInt(row['type']) != kTreasureShopType) continue;
    if (!_supportedConsume(row)) continue;
    if (!treasureShopVisible(
      row,
      now: now,
      passedLevels: passedLevels,
      roleLevel: roleLevel,
    )) {
      continue;
    }
    final id = _shopIdOf(e.key, row);
    if (id <= 0) continue;
    final cfg = row.cast<Object?, Object?>();
    out.add(
      TreasureShopOffer(
        id: id,
        cfg: cfg,
        used: treasureShopUsed(map, id),
        limit: treasureShopPurchaseLimit(cfg),
        balance: treasureShopBalance(
          cfg,
          info: map,
          bagCount: bagCount,
        ),
      ),
    );
  }
  return out;
}

/// 一件商品现在可不可见（时间窗 + 等级 + 副本进度）。
bool treasureShopVisible(
  Map row, {
  required DateTime now,
  required Map<int, int>? passedLevels,
  required int roleLevel,
}) {
  final start = _parseTime('${row['shelfTime'] ?? ''}');
  if (start != null && now.isBefore(start)) return false;
  final end = _parseTime('${row['underTime'] ?? ''}');
  if (end != null && now.isAfter(end)) return false;

  final showLevel = asInt(row['showLevel']);
  if (showLevel > 0 && roleLevel < showLevel) return false;

  final hide = asInt(row['hideAfterDungeonId']);
  if (_realLevelId(hide) && _passed(passedLevels, hide)) return false;
  final visibleAfter = asInt(row['visibleAfterDungeonId']);
  if (_realLevelId(visibleAfter) && !_passed(passedLevels, visibleAfter)) {
    return false;
  }
  return true;
}

/// 限购上限（`weekPurchaseMaxNum` → `purchaseMaxNum` → `dayPurchaseMaxNum`）；
/// 都没有 → [kTreasureShopUnlimited]。
int treasureShopPurchaseLimit(Map<Object?, Object?> cfg) {
  for (final key in const <String>[
    'weekPurchaseMaxNum',
    'purchaseMaxNum',
    'dayPurchaseMaxNum',
  ]) {
    final v = asInt(cfg[key]);
    // `268435455` = 这一档不限，继续看下一档（真实数据里三个字段都填了哨兵）。
    if (v > 0 && v < kTreasureShopUnlimited) return v;
  }
  return kTreasureShopUnlimited;
}

/// 已购次数：`everyWeekSetting.shopBuyCount[id]` → `everyDaySetting.shopBuyCount[id]`
/// → `info.shop[id].buyCount`（官方三级取，**先命中先算**）。
int treasureShopUsed(Map<Object?, Object?>? info, int id) {
  if (info == null) return 0;
  final week = _buyCountAt(_shopBuyCountBucket(info['everyWeekSetting']), id);
  if (week != null) return week;
  final day = _buyCountAt(_shopBuyCountBucket(info['everyDaySetting']), id);
  if (day != null) return day;
  final forever = _buyCountAt(info['shop'], id);
  return forever ?? 0;
}

/// `everyWeekSetting` / `everyDaySetting` 里的 `shopBuyCount` 桶。
Object? _shopBuyCountBucket(Object? setting) =>
    setting is Map ? setting['shopBuyCount'] : null;

/// 商品一次的当前余额：
/// * `item` → 背包里该道具的数量；
/// * `coin:spirit` → `info.spirit`；
/// * `coin:fairyMoney` → `info.fairyMoney`。
int? treasureShopBalance(
  Map<Object?, Object?> cfg, {
  required Map<Object?, Object?>? info,
  int? Function(String itemId)? bagCount,
}) {
  final type = '${cfg['consume_type'] ?? ''}';
  final sub = '${cfg['consume_subType'] ?? ''}';
  if (type == 'item') return bagCount?.call(sub);
  if (type == 'coin' && (sub == 'spirit' || sub == 'fairyMoney')) {
    return info == null ? null : asInt(info[sub]);
  }
  return null;
}

/// 参数里勾选的商品 id：`{entries: {shopId: true}}`（`params['entries']` 就是
/// shopId 的 Map；也兼容再包一层 `{entries: {...}}` 的旧形状、老版本的
/// `{shopId: 数量}`，以及 id 列表）。没配过 / 形状不对 → 空（默认一项都不选）。
Set<int> treasureShopEntriesOf(Map<String, Object?> params) {
  final raw = params['entries'];
  if (raw is List) {
    return <int>{
      for (final v in raw)
        if ((int.tryParse('$v') ?? 0) > 0) int.parse('$v'),
    };
  }
  if (raw is! Map) return const <int>{};
  final nested = raw['entries'];
  final entries = nested is Map ? nested : raw;
  final out = <int>{};
  for (final e in entries.entries) {
    final id = int.tryParse('${e.key}');
    if (id == null || id <= 0) continue;
    // 老形态的值是数量（>0 算勾）；新形态的值是 true。
    if (e.value is bool) {
      if (e.value == true) out.add(id);
    } else if (asInt(e.value) > 0) {
      out.add(id);
    }
  }
  return out;
}

/// 消耗类型是否在自动兑换范围：`item` 或 `coin` 的 `spirit` / `fairyMoney`。
bool _supportedConsume(Map row) {
  final type = '${row['consume_type'] ?? ''}';
  final sub = '${row['consume_subType'] ?? ''}';
  if (type == 'item') return true;
  return type == 'coin' && (sub == 'spirit' || sub == 'fairyMoney');
}

int _shopIdOf(Object? key, Map row) {
  final fromKey = int.tryParse('$key');
  if (fromKey != null && fromKey > 0) return fromKey;
  return asInt(row['id']);
}

/// 副本 id 是不是**真门槛**（`268435455` = 不限，不是关卡 id）。
bool _realLevelId(int id) => id > 0 && id < kTreasureShopUnlimited;

bool _passed(Map<int, int>? passedLevels, int id) =>
    (passedLevels?[id] ?? 0) > 0;

/// `everyWeekSetting.shopBuyCount` / `everyDaySetting.shopBuyCount` / `info.shop`
/// 三个桶里取某个 id 的已购次数；桶里**没有这个 id** → null（继续下一级）；
/// 有但值为 `{buyCount: N}` → N。
int? _buyCountAt(Object? bucket, int id) {
  if (bucket is! Map) return null;
  final key = '$id';
  if (!bucket.containsKey(key) && !bucket.containsKey(id)) return null;
  final v = bucket.containsKey(key) ? bucket[key] : bucket[id];
  if (v is Map) return asInt(v['buyCount']);
  return asInt(v);
}

/// 道具 / 币种的中文名（`Prop` / `ObjectType`）；查不到退回 id。
String _materialName(String id, Object? Function(String table) tables) {
  if (id.isEmpty || id == 'null') return '？';
  final prop = tables('Prop');
  if (prop is Map) {
    final row = prop[id];
    if (row is Map) {
      final n = '${row['name'] ?? ''}';
      if (n.isNotEmpty && n != 'null') return n;
    }
  }
  final objectType = tables('ObjectType');
  if (objectType is Map) {
    for (final v in objectType.values) {
      if (v is Map &&
          '${v['type']}' == 'coin' &&
          '${v['subType']}' == id) {
        final d = '${v['describe'] ?? ''}';
        if (d.isNotEmpty && d != 'null') return d;
      }
    }
  }
  return id;
}

/// 时间串 `2026/10/1-0:0:0`（日期与时间之间是 `-`，月/日不补零）；
/// `-1` / 空 / `null` → null（不限）。
DateTime? _parseTime(String s) {
  if (s.isEmpty || s == 'null' || s == '-1') return null;
  try {
    final sep = s.contains(' ') ? ' ' : '-';
    final parts = s.split(sep);
    if (parts.length != 2) return null;
    final d = parts[0].split('/').map(int.parse).toList();
    final t = parts[1].split(':').map(int.parse).toList();
    if (d.length != 3 || t.length < 2) return null;
    return DateTime(d[0], d[1], d[2], t[0], t[1], t.length > 2 ? t[2] : 0);
  } catch (_) {
    return null;
  }
}
