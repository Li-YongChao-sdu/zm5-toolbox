/// 回包驱动镜像（P5-Q4B，拍板 #30）。
///
/// **放在 `domain/`**（2026-10-15 架构审计后迁）：这里全是**纯函数**（只依赖 `core/util`，
/// 无 IO、无 Flutter），而它同时被 `engine/`（`gate.dart`）、`tasks/` 与 `services/`
/// 消费。原先放在 `services/` 时，`engine → services` 与 `tasks → services` 是**反向依赖**
/// （DEV.md §3.1 的依赖只能向下）；迁到 `domain/` 后三层都能合法引用。
///
/// 对齐官方客户端「回包 → 本地镜像」链路（P0）：
/// * **中央总闸**：回包无 `code` → 丢弃；`code != 200` → 一律不动镜像
///   （官方 `RequestServerCmd.as:74-99`：失败回包根本到不了镜像更新代码）。
/// * `consume[]` → 扣：`{type:"coin", subType:"ticket", count:n}` 扣货币；
///   道具类按 `subType`（= 物品 id）扣背包条目（官方 `ConsumeItemCmd.as:26-58`）。
/// * `give[]` → 加：同上方向相反（官方 `GiveItemCmd.as:35-109`）。
/// * `subType` 是万能字段：`type=="coin"` 时是货币 key，道具时是物品 id
///   （官方 `ConsumeItemCmd.as:41` / `GiveItemCmd.as:67` 同一习惯）。
///
/// 保守边界（P0：宁少改不错改）：只映射**高置信桶** —— `item`（按 id 扣/加
/// count）与「type 名 == 存档桶名」的分类（fashion/rune/wing/… 按 entityId
/// 整条操作）。pet / petEgg / buff / magicWeapon 等语义未从**存档格式**验证的
/// 类型**跳过并记 debug**，由跑后 entry 全量回填兜底修正。依据：官方客户端的
/// 内存桶结构（`BagModelManager`）≠ 我们持有的存档格式（`info.bag`），官方
/// 不存在「存档格式增量」的先例，无权威映射可抄 —— 宁可少改，不可错改。
library;

import '../core/util.dart';
import 'bag.dart' show kBucketCardItem;

/// 回包里能进背包/货币镜像的道具类 type（官方 `ItemType.isSeven`，
/// `ItemType.as:165-190`）。其余 type（pet/buff/…）不进背包镜像。
const Set<String> kItemTypes = {
  'item',
  'equipment',
  'fashion',
  'amulet',
  'title',
  'wing',
  'fairy',
  'feather',
  'card',
  'rune',
  'formationFlag',
  'petElf',
  'petBtlFuLu',
  'petBtlTianFu',
  'weaponSpirit',
  'emoji',
};

/// 这些路由成功回包里的 `give` 是「地图里掉出了什么」的清单，**不是到手物**。
///
/// 官方 `CountDownProgress.as:186-209`：镇妖塔结算只把 `give` 交给
/// `TowerModelManager.addDrops` 摆到地上，**不进 `CMD_GIVE_ITEM`**；真正进包的是
/// 逐件 `scene.demonTowerHandler.getReward` 的回包（`SyncRuneDropCmd.as:59-63`）。
///
/// 把清单当资产增量会造出无 `entityId`、无属性的假背包条目（重登即消失），
/// 还会**虚占背包格数** —— 镇妖塔轮前的符魂包预算被假条目挤爆，白跳一整轮
/// （2026-11-17 用户报「塔周灵符没领到」）。
const Set<String> kDropListGiveRoutes = <String>{
  'scene.demonTowerHandler.endChallenge',
};

/// `type` → 存档 `info.bag` 桶名。仅收「命名一致」的直映射；
/// amulet（存档无桶）与未知类型返回 null（跳过，entry 全量兜底）。
String? bucketOf(String type) => switch (type) {
      'item' => 'item',
      'equipment' => 'equip',
      'fashion' => 'fashion',
      'title' => 'title',
      'wing' => 'wing',
      'fairy' => 'fairy',
      'feather' => 'feather',
      'card' => 'card',
      'rune' => 'rune',
      'formationFlag' => 'formationFlag',
      'petElf' => 'petElf',
      'petBtlFuLu' => 'petBtlFuLu',
      'petBtlTianFu' => 'petBtlTianFu',
      'weaponSpirit' => 'weaponSpirit',
      'emoji' => 'emoji',
      _ => null,
    };

/// 官方 `UserModelManager.updateMoney`（`:401-490`）能加减的 `coin.subType`。
///
/// 只收「名字直映射且我们会读」的子集（资产面板 / 可执行性）——
/// `exp` 不进：官方 `addExp` 改的是经验值，等级要等级表换算，我们不维护。
/// **其它有意不进镜像的货币**（靠跑后 entry 全量兜底）：`unionMoney` /
/// `chapterEnergy` / `dailyTaskMoney` / `haloMoney` / `baoquan` / `rechargeMoney` /
/// `totalRechargeMoney` / `trialStone` / `petLeitaiPoint` / `petJingcaiPoint` 等
/// —— 官方 `updateMoney` 会处理，但我们不读这些字段，故不动（点券保护走
/// `ticketDeltaOf` 独立路径，不受此表影响）。
const Set<String> kCoinFields = {
  'ticket',
  'yuanbao',
  'energy',
  'sweepEnergy',
  'spirit',
  'jingshu',
  'arenaMoney',
  'petArenaMoney',
  'fairyMoney',
  'workersMoney',
  'yuanxiaoMoney',
  'teacherMoney',
  'studentMoney',
  'lingyu',
  'gutou',
  'quxiefu',
  'achievementPoints',
};

/// 回包里所有「到手」条目：顶层 `give` + `operate[].give`。
///
/// 官方两条路同源：`RequestProxy.updateSaveData` 见顶层 `give` 就发
/// `CMD_GIVE_ITEM`；云梯 `CloudLadderProxy.startBack`（`:95-117`）对每个
/// `operate[i].give` 也逐条发。落点奖励**只**在后者里，不认就整步漏记。
/// 两边都发 = 两笔，不去重（与官方一致）。
List<Object?> giveEntriesOf(Object? body) {
  if (body is! Map) return const <Object?>[];
  final out = <Object?>[..._listOf(body['give'])];
  for (final op in _listOf(body['operate'])) {
    if (op is Map) out.addAll(_listOf(op['give']));
  }
  return out;
}

/// 货币/资源增量（官方 `GiveItemCmd.as:35-99` / `ConsumeItemCmd.as:27-58`
/// → `UserModelManager.updateMoney`）：`consume` 扣、`give` 加。
///
/// 官方同构（P0）：会话内时光能量/点券/元宝/灵魂等**只**从回包的
/// `coin{subType,count}` 增量来，客户端从不为此重读整档。
/// 返回是否有变更。
bool applyCoinDelta(Map<String, Object?> info, Object? resp) {
  final m = successBodyOf(resp);
  if (m == null) return false;
  var changed = false;
  for (final e in _listOf(m['consume'])) {
    if (_applyCoin(info, e, -1)) changed = true;
  }
  for (final e in giveEntriesOf(m)) {
    if (_applyCoin(info, e, 1)) changed = true;
  }
  return changed;
}

bool _applyCoin(Map<String, Object?> info, Object? e, int sign) {
  if (e is! Map || '${e['type']}' != 'coin') return false;
  final key = '${e['subType'] ?? ''}';
  if (!kCoinFields.contains(key)) return false;
  final n = asInt(e['count'], orElse: 0);
  if (n == 0) return false;
  info[key] = asInt(info[key]) + sign * n;
  return true;
}

/// 角色经验 / 等级增量（官方 `GiveItemCmd` → `UserModelManager.addExp` → `UserVO.updateExp`）。
///
/// 回包 `give` 里 `type=='coin' && subType=='exp'` 的条目，`count` 即本次经验。
/// 按官方同构算法写回 `p1.exp/p1.level`：经验先累加，够升级就逐级 +1 并扣掉该级
/// 所需经验（`EXP[level].upgradeEXP`），等级上限取 `Common['1'].levelMax` 钳制 ——
/// 与官方 `CommonConfig.levelMax` 同源。不新增请求、不轮询；没进档 / 表没就绪 → 不动。
/// 返回是否写了镜像。
bool applyRoleExpDelta(
  Map<String, Object?> info,
  Object? resp,
  Object? Function(String table)? tableReader,
) {
  final m = successBodyOf(resp);
  if (m == null || tableReader == null) return false;
  var gain = 0;
  for (final e in giveEntriesOf(m)) {
    if (e is Map &&
        '${e['type']}' == 'coin' &&
        '${e['subType'] ?? ''}' == 'exp') {
      gain += asInt(e['count'], orElse: 0);
    }
  }
  if (gain == 0) return false;

  final p1 = info['p1'];
  if (p1 is! Map) return false;

  // 等级上限：官方 CommonConfig.levelMax，运行时由 Common 表单行（key '1'）填充。
  final common = tableReader('Common');
  final c1 = common is Map ? (common['1'] ?? common[1]) : null;
  final levelMax = c1 is Map ? asInt(c1['levelMax'], orElse: 0) : 0;
  if (levelMax <= 0) return false; // 表没就绪，不猜

  final expTable = tableReader('EXP');
  if (expTable is! Map) return false;

  int nextExpOf(int level) {
    final row = expTable['$level'] ?? expTable[level];
    return row is Map ? asInt(row['upgradeEXP'], orElse: -1) : -1;
  }

  final level = asInt(p1['level']);
  if (level >= levelMax) return false; // 对齐官方 canAddExp：满级不再加
  var target = level;
  var exp = asInt(p1['exp']) + gain;
  var nextExp = nextExpOf(target);
  while (nextExp >= 0 && exp >= nextExp) {
    target++;
    if (target >= levelMax) target = levelMax;
    exp -= nextExp;
    if (target >= levelMax) break; // 到顶即停（官方满级 canAddExp 直接拦）
    nextExp = nextExpOf(target);
  }

  p1['exp'] = exp;
  if (target != level) {
    p1['level'] = target;
  }
  // 顶层 level 兜底同步（archive 里 p1 缺失时退回顶层 level）。
  info['level'] = target;
  return true;
}

/// 一笔回包对点券（ticket）的净变化：负 = 消耗，正 = 获得，0 = 无关。
///
/// 点券保护（P-A-4）的数据源（P5-Q4B）：官方没有「每步全量 entry」，
/// 资产变化只从回包 `consume`/`give` 的 `coin` 增量来 —— 这里同源累计。
int ticketDeltaOf(Object? resp) {
  final m = successBodyOf(resp);
  if (m == null) return 0;
  var d = 0;
  for (final e in _listOf(m['consume'])) {
    if (_isTicket(e)) d -= _countOf(e);
  }
  for (final e in _listOf(m['give'])) {
    if (_isTicket(e)) d += _countOf(e);
  }
  return d;
}

/// 一笔回包里**实际消耗**的点券（只算 `consume`，不拿 `give` 抵消）。
///
/// 每日预算按「今天花出去多少」算，不能因为同一回包返还了少量点券就少算。
int ticketConsumeOf(Object? resp) {
  final m = successBodyOf(resp);
  if (m == null) return 0;
  var spent = 0;
  for (final e in _listOf(m['consume'])) {
    if (_isTicket(e)) spent += _countOf(e);
  }
  return spent;
}

/// 一笔回包对某个货币（`coin.subType`，如 `spirit`）的净变化：
/// 负 = 消耗，正 = 获得，0 = 无关。
///
/// 与 [ticketDeltaOf] 同源，只是币种可指定；许愿 / 幻兽喂养按回包扣本地余额用。
int coinDeltaOf(Object? resp, String subType) {
  final m = successBodyOf(resp);
  if (m == null) return 0;
  var d = 0;
  for (final e in _listOf(m['consume'])) {
    if (_isCoin(e, subType)) d -= _countOf(e);
  }
  for (final e in giveEntriesOf(m)) {
    if (_isCoin(e, subType)) d += _countOf(e);
  }
  return d;
}

bool _isCoin(Object? e, String subType) =>
    e is Map && '${e['type']}' == 'coin' && '${e['subType'] ?? ''}' == subType;

/// 对存档格式的背包（`info.bag` 子树）应用一个**成功**回包的增量。
///
/// 返回是否有变更；`onSkip` 用于把跳过的类型记进 debug 日志（P4：注明依据）。
bool applyBagDelta(
  Map<String, Object?> bag,
  Object? resp, {
  void Function(String msg)? onSkip,
}) {
  final m = successBodyOf(resp);
  if (m == null) return false;
  var changed = false;
  for (final e in _listOf(m['consume'])) {
    if (_applyOne(bag, e, gain: false, onSkip: onSkip)) changed = true;
  }
  for (final e in giveEntriesOf(m)) {
    if (_applyOne(bag, e, gain: true, onSkip: onSkip)) changed = true;
  }
  return changed;
}

/// 出售路由（官方 `ServerConst.as:88` 的 `SELL_ITEM`）。
const String kSellObjectRoute = 'scene.itemHandler.sellObject';

/// 出售回包的镜像增量 —— 官方 `controllers/item/SellItemCmd.as:57-81`
/// （`backFunction`）。
///
/// 服务端回包 = **顶层的** `{id, count, type}`：
/// * `type == "item"` → 官方 `BagModelManager.removeItemById(id, count)`，`id` 是 9 位
///   subType，按 id 扣条目 count（扣到 0 删条）；
/// * 其余类型 → 官方 `removeItemByEntityId(entityId, count)`，而官方发包时 `id` 装的就是
///   `entityId`（`SellItemCmd.as:33-36`），故按 entityId 整条删。
/// 之后官方 `UPDATE_ITEM` 刷 UI —— 镜像改了我们这边就同样刷新。
///
/// **出售不走 `give` / `consume`**（[applyBagDelta] 看不见它）→ 必须单独消费这条
/// 回包形状，这正是「背包出售后列表不刷新」的根因。
///
/// 返回是否有变更；路由不符 / 形状不对 / 桶缺失 / 失败回包 → false（**不猜**）。
bool applySellDelta(Map<String, Object?> bag, String route, Object? resp) {
  if (route != kSellObjectRoute) return false;
  final m = successBodyOf(resp);
  if (m == null) return false;
  final type = '${m['type'] ?? ''}';
  final id = '${m['id'] ?? ''}';
  if (type.isEmpty || id.isEmpty) return false;
  if (!kItemTypes.contains(type)) return false;
  final bucketKey = bucketOf(type);
  if (bucketKey == null) return false;
  final bucket = bag[bucketKey];
  if (bucket is! Map) return false;

  if (type == 'item') {
    final entry = bucket[id];
    if (entry is! Map) return false;
    final raw = asInt(m['count'], orElse: 1);
    final nv = raw <= 0 ? 0 : asInt(entry['count'], orElse: 1) - raw;
    if (nv <= 0) {
      bucket.remove(id);
    } else {
      entry['count'] = nv;
    }
    return true;
  }
  // 其余类型：按 entityId 整条删（回包 `id` = 发包时的 entityId）。
  if (!bucket.containsKey(id)) return false;
  bucket.remove(id);
  return true;
}

// ------------------------------------------------------------------ 内部

/// 中央总闸（官方 `RequestServerCmd.as:74-99`）：无 code 丢弃、非 200 不消费。
///
/// 公共（P5：镜像与任务状态增量共用同一条官方失败包语义）。
Map<String, Object?>? successBodyOf(Object? resp) {
  if (resp is! Map) return null;
  if (asInt(resp['code'], orElse: -1) != 200) return null;
  return Map<String, Object?>.from(resp);
}

List<Object?> _listOf(Object? v) => v is List ? v : const <Object?>[];

bool _isTicket(Object? e) =>
    e is Map && '${e['type']}' == 'coin' && '${e['subType']}' == 'ticket';

int _countOf(Object? e) => e is Map ? asInt(e['count'], orElse: 1) : 1;

/// 这条是不是**卡牌道具**：官方 `BagModelManager.addItemByObj` 判的
/// `type == "item" && isConsume == 2`（`:401-426`）。
///
/// `isConsume` 优先取信封，其次取 `data`（`ItemVo.buildFromObject` 以 `data` 为准，
/// 但有旧回包把它放在外层）；`data` 里也没有 → 取条目里可能存在的同名键。
bool _isCardItem(Map e, Map<Object?, Object?>? data) {
  final v = e['isConsume'] ?? data?['isConsume'] ?? data?['isconsume'];
  return v is num && v.toInt() == 2;
}

/// 从 `bag.item` 里把同 id 的旧条目**摘掉**并返回它的数量（认不出 → 0）。
///
/// 只服务「卡牌道具改袋」这一次性迁移：老版本没分袋，这类道具被写进了材料桶；
/// 不分袋的存档里 `bag.item` 既可能是 `Map<id, 条目>` 也可能是 `List<条目>`
/// （两种真服都见过，见 `bagEntriesOfBucket` 的注释），所以两种形态都要认。
int _takeLegacyItemCount(Map<String, Object?> bag, String id) {
  final legacy = bag['item'];
  if (legacy is Map) {
    final old = legacy.remove(id);
    return old is Map ? asInt(old['count'], orElse: 1) : 0;
  }
  if (legacy is List) {
    var count = 0;
    for (var i = legacy.length - 1; i >= 0; i--) {
      final v = legacy[i];
      if (v is! Map || '${v['id'] ?? ''}' != id) continue;
      count += asInt(v['count'], orElse: 1);
      legacy.removeAt(i);
    }
    return count;
  }
  return 0;
}

bool _applyOne(
  Map<String, Object?> bag,
  Object? e, {
  required bool gain,
  void Function(String msg)? onSkip,
}) {
  if (e is! Map) return false;
  final type = '${e['type'] ?? ''}';
  if (type.isEmpty) return false;
  // 货币不经背包：点券走 ticketDeltaOf，其他货币一期不维护镜像（entry 兜底）。
  if (type == 'coin') return false;
  if (!kItemTypes.contains(type)) {
    onSkip?.call('非背包类 type=$type（宠物/buff 等，跳过，跑后 entry 兜底）');
    return false;
  }
  final bucketKey0 = bucketOf(type);
  if (bucketKey0 == null) {
    onSkip?.call('未映射桶 type=$type（跳过，跑后 entry 兜底）');
    return false;
  }

  final id = '${e['subType'] ?? ''}';
  // 官方 `ItemVo.buildFromObject`（ItemVo.as:243-247）：信封带 `data` 时，
  // **条目字段以 `data` 为准**（翅膀 / 幻兽 / 法宝的 vo 都装在 data 里），
  // 信封只提供 `type`。只看信封会造出「没有 entityId、没有 level」的假条目 ——
  // 翅膀解锁后穿戴仍说「未解锁」、进阶又按 0 级算材料，就是这么来的（2026-11-08）。
  final data = e['data'];
  final dataMap = data is Map ? data.cast<Object?, Object?>() : null;
  final entityId = dataMap?['entityId'] ?? e['entityId'];

  // **`type == "item"` 要按 `isConsume` 三分**（官方 `BagModelManager.addItemByObj`
  // `:401-426`）：0 材料 / 1 消耗品 / **2 卡牌道具 → 独立袋 `cardItem`**。
  // 不分这一刀，藏宝洞 / 主线发的舞剑姬、御禽使这类卡牌道具就被当成材料塞进
  // `bag.item`：占材料格、显示在「背包·材料」、还能被「存入仓库」搬走 ——
  // 而官方客户端从来不发那条 `bagToWarehouse`（`WarehouseModule.as:144`）。
  final bucketKey = type == 'item' && _isCardItem(e, dataMap)
      ? kBucketCardItem
      : bucketKey0;
  // 卡牌袋缺失 → 按官方 `initData` 建一个空袋（`param1.cardItem` 本来就可能为空）；
  // 其余桶缺失仍不改（空背包 / 认不出的桶，宁少改不错改）。
  if (bucketKey == kBucketCardItem && bag[bucketKey] is! Map) {
    bag[bucketKey] = <String, Object?>{};
  }
  final bucket = bag[bucketKey];
  if (bucket is! Map) return false;

  if (gain) {
    final idOfGain = '${dataMap?['id'] ?? id}';
    if (idOfGain.isEmpty) return false;
    // give 元素 = data 的字段 + 信封字段（`type` / `subType` / `isNew` …）。
    final obj = <String, Object?>{};
    if (dataMap != null) obj.addAll(dataMap.cast<String, Object?>());
    for (final en in e.entries) {
      if ('${en.key}' == 'data') continue;
      obj['${en.key}'] = en.value;
    }
    obj['type'] = type;
    obj['id'] = idOfGain;
    // 官方 `BagVO.addItem`（BagVO.as:35-67）：
    //   * item / petBtlFuLu / petBtlTianFu 按 **id** 命中 → `count +=`（give 的 count 是增量）；
    //   * 其余按 entityId 命中 → 整条替换。
    final stackable =
        type == 'item' || type == 'petBtlFuLu' || type == 'petBtlTianFu';
    final key = stackable ? idOfGain : '${entityId ?? idOfGain}';
    // **旧数据迁移**：以前没有卡牌袋，这类道具被写进了 `bag.item`。服务端只有一份，
    // 不处理就变成「两个桶各一条」（数量翻倍）→ 把旧位置的**数量**搬过来再清掉。
    if (bucketKey == kBucketCardItem && bucket[idOfGain] == null) {
      final legacyCount = _takeLegacyItemCount(bag, idOfGain);
      if (legacyCount > 0) {
        obj['count'] = asInt(obj['count'], orElse: 1) + legacyCount;
      }
    }
    final existing = bucket[key];
    if (stackable && existing is Map) {
      final merged = Map<String, Object?>.from(existing)
        ..['count'] = asInt(existing['count'], orElse: 1) +
            asInt(obj['count'], orElse: 1);
      bucket[key] = merged;
    } else {
      bucket[key] = obj;
    }
    return true;
  }

  // 消耗（官方 BagVO.removeItem：entityId 命中整条删，否则按 id 扣 count）。
  if (entityId != null) {
    final key = '$entityId';
    if (bucket.containsKey(key)) {
      bucket.remove(key);
      return true;
    }
  }
  if (id.isEmpty) return false;
  var target = bucket;
  var entry = bucket[id];
  if (entry is! Map && bucketKey == kBucketCardItem) {
    // 旧数据还留在材料袋里（那次没分袋）→ 就从那里扣，别在卡牌袋里造负数。
    final legacy = bag['item'];
    if (legacy is Map && legacy[id] is Map) {
      target = legacy;
      entry = legacy[id];
    }
  }
  if (entry is! Map) return false;
  if (type != 'item') {
    // 无 count 语义的分类（卡牌/时装等）：整条删。
    target.remove(id);
    return true;
  }
  // item 桶：条目自带 count；官方 `count == -1` 表示清零（BagVO.removeItem）。
  final raw = asInt(e['count'], orElse: 1);
  final nv = raw == -1 ? 0 : asInt(entry['count']) - raw;
  if (nv <= 0) {
    target.remove(id);
  } else {
    entry['count'] = nv;
  }
  return true;
}

// ---------------------------------------------------------------------------
// 仓库互转 / 锁定（官方 WarehouseProxy / BagMediator 用**本地发起参数**更新内存模型）
// ---------------------------------------------------------------------------

/// 背包↔仓库互转的镜像增量。
///
/// 官方依据（`modules/warehouse/model/WarehouseProxy.as`）：回包回调**不用回包
/// 字段**，而是用**本地发起时的 itemVo** 更新内存模型 ——
/// `bagToWarehouseBack:63-75`、`warehouseToBagBack:83-95`；
/// 一键同步 `startSyncBack:146-224` 用回包的 `moved` + `operateType`。
/// 我们同样不重读整档（P0：客户端也不会）。
///
/// 超级仓库那两条（`bagToWarehouseSuperBack` / `warehouseToBagSuperBack`）
/// **没有分支**：官方有这个机制，我们不提供这个功能、也不会发这两条路由。
///
/// [bag] = `info.bag`；[request] = 我们发出去的 body；`resp` 需 `code == 200`。
bool applyWarehouseDelta(
  Map<String, Object?> bag,
  String route,
  Object? resp, {
  Object? request,
}) {
  final m = successBodyOf(resp);
  if (m == null) return false;
  final req = request is Map ? request : const <String, Object?>{};
  switch (route) {
    case 'scene.recordHandler.bagToWarehouse':
      return _bucketMove(
        bag,
        from: 'item',
        to: 'warehouseItem',
        id: '${req['itemId'] ?? ''}',
        count: asInt(req['count'], orElse: 1),
      );
    case 'scene.recordHandler.warehouseToBag':
      return _bucketMove(
        bag,
        from: 'warehouseItem',
        to: 'item',
        id: '${req['itemId'] ?? ''}',
        count: asInt(req['count'], orElse: 1),
      );
    case 'scene.recordHandler.syncBagAndWarehouse':
      final moved = m['moved'];
      if (moved is! List) return false;
      final op = asInt(
        m['operateType'],
        orElse: asInt(req['operateType'], orElse: 0),
      );
      var changed = false;
      for (final e in moved) {
        if (e is! Map) continue;
        final id = '${e['id'] ?? ''}';
        final c = asInt(e['count'], orElse: 1);
        if (id.isEmpty || c <= 0) continue;
        changed |= op == 1
            ? _bucketMove(
                bag,
                from: 'item',
                to: 'warehouseItem',
                id: id,
                count: c,
              )
            : _bucketMove(
                bag,
                from: 'warehouseItem',
                to: 'item',
                id: id,
                count: c,
              );
      }
      return changed;
  }
  return false;
}

/// 锁定 / 解锁回包 —— 官方 `BagMediator.as:85-95` 回调 `checkLock(param1.equip)`，
/// `BagView.as:425-435` 里用 `param1.entityId` 找条目、把 `param1.lock` 写给
/// `ItemVo.lock`。**回包 `equip` 是对象 `{entityId, lock}`**，不是布尔。
///
/// 老实现把 `equip` 当布尔读 → 对象的 `asBool` 恒为 false，点「锁定」回来仍
/// 显示未锁定、点「解锁」倒是能变（用户 2026-11-11：能锁不能解）。
/// 仍兼容标量 `true/1/"1"`（别的入口 / 旧服务端）。
/// 找不到条目 / 回包没有 `equip` / 既没传也没回 entityId → 不改。
bool applyLockDelta(
  Map<String, Object?> bag,
  Object? resp, {
  required String type,
  required Object? entityId,
}) {
  final m = successBodyOf(resp);
  if (m == null) return false;
  if (!m.containsKey('equip')) return false;
  final equip = m['equip'];
  var target = entityId;
  final int locked;
  if (equip is Map) {
    locked = asBool(equip['lock']) ? 1 : 0;
    final eid = equip['entityId'];
    if (eid != null && '$eid'.isNotEmpty) target = eid;
  } else {
    // 标量形态：官方把值喂给 `ItemVo.lock`（int），AS3 会把 true 转成 1；
    // 用 `asInt` 会把 `true` 读成 0 → 锁图标反过来。
    locked = asBool(equip) ? 1 : 0;
  }
  if (target == null) return false;
  final bucketKey = bucketOf(type);
  if (bucketKey == null) return false;
  final b = bag[bucketKey];
  if (b is! Map) return false;
  for (final e in b.entries) {
    final v = e.value;
    if (v is Map && '${v['entityId']}' == '$target') {
      if (asInt(v['lock'], orElse: 0) == locked) return false;
      v['lock'] = locked;
      return true;
    }
  }
  return false;
}

/// 把一个 id 从 [from] 桶搬到 [to] 桶（存档桶既可能是 `{id: 条目}` 的 Map，
/// 也可能是条目 List —— 两种都兼容，与 `bag_pane` 的读法一致）。
/// 源桶找不到该 id → 整体不改（保守：不凭空造服务端状态）。
bool _bucketMove(
  Map<String, Object?> bag, {
  required String from,
  required String to,
  required String id,
  required int count,
}) {
  if (id.isEmpty || count <= 0) return false;
  if (!_bucketRemove(bag[from], id, count)) return false;
  _bucketAdd(bag, to, id, count);
  return true;
}

bool _bucketRemove(Object? bucket, String id, int count) {
  if (bucket is Map) {
    final direct = bucket[id];
    if (direct is Map) {
      final nv = asInt(direct['count'], orElse: 1) - count;
      if (nv <= 0) {
        bucket.remove(id);
      } else {
        direct['count'] = nv;
      }
      return true;
    }
    for (final e in bucket.entries) {
      final v = e.value;
      if (v is Map && '${v['id']}' == id) {
        final nv = asInt(v['count'], orElse: 1) - count;
        if (nv <= 0) {
          bucket.remove(e.key);
        } else {
          v['count'] = nv;
        }
        return true;
      }
    }
    return false;
  }
  if (bucket is List) {
    for (var i = 0; i < bucket.length; i++) {
      final v = bucket[i];
      if (v is Map && '${v['id']}' == id) {
        final nv = asInt(v['count'], orElse: 1) - count;
        if (nv <= 0) {
          bucket.removeAt(i);
        } else {
          v['count'] = nv;
        }
        return true;
      }
    }
  }
  return false;
}

void _bucketAdd(
  Map<String, Object?> bag,
  String bucketKey,
  String id,
  int count,
) {
  final bucket = bag[bucketKey];
  if (bucket is Map) {
    final existing = bucket[id];
    if (existing is Map) {
      existing['count'] = asInt(existing['count'], orElse: 1) + count;
    } else {
      bucket[id] = <String, Object?>{'id': id, 'count': count, 'type': 'item'};
    }
    return;
  }
  if (bucket is List) {
    for (final v in bucket) {
      if (v is Map && '${v['id']}' == id) {
        v['count'] = asInt(v['count'], orElse: 1) + count;
        return;
      }
    }
    bucket.add(<String, Object?>{'id': id, 'count': count, 'type': 'item'});
    return;
  }
  // 桶不存在：仓库三桶在存档里都是 `{id: 条目}` 对象（官方 `BagVO.buildFromObject`
  // 按对象键遍历），故按 Map 建桶 —— 只在「存入空仓库」这类情况才走这里。
  bag[bucketKey] = <String, Object?>{
    id: <String, Object?>{'id': id, 'count': count, 'type': 'item'},
  };
}
