/// 翅膀的**纯解析**（存档 + 配置表 → 翅膀清单与拥有态）。
///
/// **为什么放 domain**：四态规则（`tasks/service/rules/`，A31 禁读任务配置）
/// 与 UI 选择器（`ui/widgets/grow/list_picker.dart`，A7 禁 import tasks/**）
/// 都要用同一份「翅膀清单 + 拥有态」，两边只能共同依赖 domain。
///
/// **翅膀 id 口径（2026-11-07 修复「翅膀不存在」的根因）**：
/// * `Wing` 配置表是**一行一级**的结构，行键与 `row['id']` 都是
///   `翅膀id_等级`（如 `150050001_6`）—— **不是**翅膀 id；
/// * 真正的翅膀 id 在 `WingId` 表（键 = 翅膀 id，如 `150050001`，
///   带 `order` 排序与 `name`）；翅膀名用 `Wing` 表一级行（`id_1`）的
///   `name`（燕之翼 / 青鸾之翼…），比 WingId 的「第 N 个翅膀」好认；
/// * 拥有态 = 背包 `bag.wing` 桶里有同 id 实例，或正穿着它（`p1.equipments.wing`）。
///
/// 官方依据：`WingManager.as:114` 用 `originalWingId + "_" + level` 拼行键；
/// `WingControl.as:169` 发包 `{"wingId": wingVo.originalWingId}`。
library;

import '../core/util.dart';
import 'bag.dart';

/// 一只翅膀的只读快照（清单行）。
class WingOption {
  const WingOption({
    required this.id,
    required this.name,
    required this.order,
    required this.owned,
    this.level = 0,
    this.entityId = '',
  });

  /// 翅膀 id（`WingId` 表键，如 `150050001`）—— 发包用的就是它。
  final String id;

  final String name;

  /// 解锁顺序（`WingId.order`；无 WingId 表时按配置表首现顺序）。
  final int order;

  /// 已拥有（背包有实例或正穿着）。
  final bool owned;

  /// 拥有时的当前等级（未拥有 = 0）。
  final int level;

  /// 拥有时的实例 entityId（未拥有 = ''）。
  final String entityId;
}

/// 全部翅膀 + 拥有态（按解锁顺序）。
///
/// [wingIdTable] = `WingId` 表；[wingTable] = `Wing` 表（一级行取名）。
/// `WingId` 表缺失时从 `Wing` 表行键拆出 id 兜底（测试/旧数据）。
List<WingOption> wingOptionsOf(Object? info, Object? wingIdTable, Object? wingTable) {
  final owned = _ownedWingsOf(info);

  // 翅膀名：`Wing` 表一级行（id_1）的 name 最准（燕之翼…），缺失退 WingId.name。
  String nameOf(String id, Object? fallback) {
    if (wingTable is Map) {
      final row = wingTable['${id}_1'];
      final n = '${row is Map ? row['name'] ?? '' : ''}'.trim();
      if (n.isNotEmpty) return n;
    }
    final n2 = '$fallback'.trim();
    return n2.isNotEmpty ? n2 : id;
  }

  final out = <WingOption>[];
  void add(String id, int order, Object? nameFallback) {
    if (id.isEmpty || out.any((o) => o.id == id)) return;
    final own = owned[id];
    out.add(WingOption(
      id: id,
      name: nameOf(id, nameFallback),
      order: order,
      owned: own != null,
      level: own?.$1 ?? 0,
      entityId: own?.$2 ?? '',
    ));
  }

  if (wingIdTable is Map) {
    final rows = <(int, String, Object?)>[];
    for (final e in wingIdTable.entries) {
      final row = e.value;
      if (row is! Map) continue;
      rows.add((asInt(row['order'], orElse: 0), '${e.key}', row['name']));
    }
    rows.sort((a, b) => a.$1 != b.$1 ? a.$1 - b.$1 : a.$2.compareTo(b.$2));
    for (final r in rows) {
      add(r.$2, r.$1, r.$3);
    }
    if (out.isNotEmpty) return out;
  }

  // 兜底：Wing 表行键 `id_level` 拆 id（保持首现顺序）。
  if (wingTable is Map) {
    var order = 0;
    for (final e in wingTable.entries) {
      final id = '${e.key}'.split('_').first;
      final row = e.value;
      final lvl = row is Map ? asInt(row['level'], orElse: 0) : 0;
      if (lvl == 1 || '${row is Map ? row['id'] ?? '' : ''}' == '${e.key}') {
        add(id, order++, row is Map ? row['name'] : null);
      }
    }
  }
  return out;
}

/// 拥有的翅膀：`id → (level, entityId)`（背包桶 + 正穿着的，穿着优先）。
Map<String, (int, String)> _ownedWingsOf(Object? info) {
  if (info is! Map) return const <String, (int, String)>{};
  final out = <String, (int, String)>{};

  void take(Map node) {
    final id = '${node['id'] ?? ''}'.trim();
    if (id.isEmpty) return;
    final entityId = '${node['entityId'] ?? ''}'.trim();
    out[id] = (asInt(node['level'], orElse: 0), entityId);
  }

  final bag = info['bag'];
  if (bag is Map) {
    for (final node in bagNodesOfBucket(bag['wing']) ?? const <Map>[]) {
      take(node.cast<Object?, Object?>());
    }
  }
  final p1 = info['p1'];
  final equips = p1 is Map ? p1['equipments'] : null;
  final worn = equips is Map ? equips['wing'] : null;
  if (worn is Map && worn['id'] != null) {
    take(worn.cast<Object?, Object?>());
  }
  return out;
}

/// 这只翅膀拥有没有（四态规则与 run 共用的口径）。
bool wingOwnedOf(Object? info, String wingId) =>
    _ownedWingsOf(info).containsKey(wingId);

/// 选择器里选中的翅膀 id（**int 形，按列表顺序；单选与多选同一条读数口径**）。
///
/// 存法两种都认（2026-11-08 解锁 / 进阶改多选，老方案不动）：
/// * `config['series']` 是数字 / 数字串 → 一只（老的单选方案）；
/// * `config['series']` 是 List   → 多只（多选编辑器写的就是它）。
///
/// 非法值（<= 0、空串、认不出的类型）**跳过而不是猜**；重复的只留第一次。
/// 写入形态由 `ui/widgets/grow/list_picker.dart` 决定，读侧只有这一份口径 ——
/// run / 消耗声明的 `arg.cfg.series` / 摘要文案都调它，谁也别自己拆 Map。
List<int> pickedWingIdsOf(Object? cfg) {
  if (cfg is! Map) return const <int>[];
  final out = <int>[];
  void take(Object? v) {
    final id = v is int ? v : int.tryParse('${v ?? ''}'.trim());
    if (id == null || id <= 0 || out.contains(id)) return;
    out.add(id);
  }

  final raw = cfg['series'];
  if (raw is List) {
    for (final v in raw) {
      take(v);
    }
  } else {
    take(raw);
  }
  return out;
}

/// 这只翅膀**当前等级**（未拥有 = 0）。
///
/// 消耗声明的行模板用它算「下一级」：`Wing` 表是**一行一级**，激活/进阶的
/// 材料写在 `翅膀id_(当前等级+1)` 那一行（未拥有 → `_1`）。
int wingLevelOf(Object? info, String wingId) =>
    _ownedWingsOf(info)[wingId]?.$1 ?? 0;

/// 这只翅膀的**存档节点**（穿着优先，其次背包桶）；没有 → 空表。
///
/// 四态规则（A31 读不到方案配置）要拿节点上的 `level` / `inlay` / `entityId`，
/// 与 run 用的是同一份节点（`_ownedWingsOf` 同源），所以两边的判据不会各说一套。
Map<String, Object?> ownedWingNodeOf(Object? info, String wingId) {
  if (info is! Map || wingId.isEmpty) return const <String, Object?>{};
  final id = wingId.trim();
  Map<String, Object?> hit = const <String, Object?>{};
  void take(Map node) {
    if ('${node['id'] ?? ''}'.trim() != id) return;
    hit = node.cast<String, Object?>();
  }

  final p1 = info['p1'];
  final equips = p1 is Map ? p1['equipments'] : null;
  final worn = equips is Map ? equips['wing'] : null;
  if (worn is Map) take(worn);
  if (hit.isNotEmpty) return hit;

  final bag = info['bag'];
  if (bag is Map) {
    for (final node in bagNodesOfBucket(bag['wing']) ?? const <Map>[]) {
      take(node);
      if (hit.isNotEmpty) return hit;
    }
  }
  return hit;
}

/// 这只翅膀的**最高等级**（`Wing` 表里 `id_level` 的最大 level）。
///
/// `Wing` 是「一行一级」的表（`150010001_1` … `150010001_7`），所以满阶 = 最大行。
/// 表里没有这只翅膀 → 0（判不了满没满）。
int wingMaxLevelOf(Object? wingTable, String wingId) {
  if (wingTable is! Map || wingId.isEmpty) return 0;
  final prefix = '${wingId.trim()}_';
  var max = 0;
  for (final key in wingTable.keys) {
    final k = '$key';
    if (!k.startsWith(prefix)) continue;
    final lvl = int.tryParse(k.substring(prefix.length)) ?? 0;
    if (lvl > max) max = lvl;
  }
  return max;
}

/// 孔数（`Wing` 表 `id_level` 行的 `hole`）；读不出 / 形状不对 → 0。
///
/// [wingNode] = 翅膀实例（要有 `id` 与 `level`）。孔数**随等级变**，所以按
/// 「当前等级」那一行取（`150010001_1` 是 3 孔，`_2` 起是 4 孔…）。
int wingHoleOf(Object? wingTable, Object? wingNode) {
  if (wingTable is! Map || wingNode is! Map) return 0;
  final id = '${wingNode['id'] ?? ''}'.trim();
  if (id.isEmpty) return 0;
  final level = asInt(wingNode['level'], orElse: 0);
  if (level <= 0) return 0;
  final row = wingTable['${id}_$level'];
  if (row is! Map) return 0;
  return asInt(row['hole'], orElse: 0);
}

/// 这只翅膀的名字（`Wing` 表一级行的 `name`，如「燕之翼」）；查不到 → 空串。
///
/// 用途：`consume_subType` 里的 8 位 id 可能被多行复用（`50515057` 同时是
/// 「燕之翼」和「青雀凝华」），换算成 9 位存档 id 时靠名字唯一化。
String wingNameOf(Object? wingTable, String wingId) {
  if (wingTable is! Map) return '';
  final row = wingTable['${wingId}_1'];
  final n = '${row is Map ? row['name'] ?? '' : ''}'.trim();
  return n;
}

/// 升到下一级的**前置任务**没完成时的阻塞原因；完成 / 无门槛 / 判不了 → null。
///
/// 官方 `WingControl.as:157-162`：点进阶前查 `TaskManager.taskIsCompleteById`
/// （`questMap[taskId].status == 3` 才算完成），没完成本地拦截不发包。
/// 每级的前置任务写在 `Wing` 表 `翅膀id_(当前等级+1)` 行的 `taskId`。
/// 四态规则与 run 共用这一份，保证不发包、不被服务端拒。
String? wingPreTaskBlock({
  required Object? wingTable,
  required Object? taskTypeTable,
  required Map<int, Object?> questMap,
  required String wingId,
  required int level,
}) {
  if (wingTable is! Map) return null;
  final row = wingTable['${wingId}_${level + 1}'];
  if (row is! Map) return null;
  final taskId = asInt(row['taskId'], orElse: 0);
  if (taskId <= 0) return null;
  final q = questMap[taskId];
  if (q is Map && asInt(q['status']) == 3) return null;
  var name = '';
  if (taskTypeTable is Map) {
    final tr = taskTypeTable['$taskId'];
    if (tr is Map) name = '${tr['name'] ?? ''}'.trim();
  }
  return '需先完成${name.isEmpty ? "任务$taskId" : name}';
}

/// 翅膀选择器一行的**显示名**：直接取 `Wing` 表 `<id>_<当前等级>` 行的 `name`
/// （如「六阶蝶之翼」/「七阶龙之翼」，表行自带阶数，按存档实际等级走，不写死名字）。
///
/// `WingId` 表不在运行时热表清单里，名字一律走 `Wing` 表 + 兜底，别依赖 `WingId`；
/// 未拥有显示基础名（[WingOption.name]）。表行缺名字时按 [WingOption.level] 补阶数。
///
/// 只用于显示：写回方案仍是基础名（`ListPickerEditor._pick` 用 `title`），
/// 单选 / 多选的存储形状不受影响（TASK-FACES §13）。
String wingDisplayNameOf(
  WingOption option,
  Object? Function(String table)? tables,
) {
  if (!option.owned || option.level <= 0) return option.name;
  final table = tables?.call('Wing');
  if (table is Map) {
    final row = table['${option.id}_${option.level}'];
    final n = row is Map ? '${row['name'] ?? ''}'.trim() : '';
    if (n.isNotEmpty) return n;
  }
  // 表行缺名字：按当前等级补阶数，不依赖 WingId。
  return '${option.level}阶${option.name}';
}

// ---------------------------------------------------------------------------
// 回包 → 镜像（升级 / 进阶 / 镶嵌 / 穿上）
// ---------------------------------------------------------------------------

/// 把一条**翅膀 vo** 写回镜像（升级、进阶、羽毛镶嵌、羽毛卸下共用）。
///
/// 官方三处同源：
/// * `WingProxy.upgradeBack`：`give[0].data` 是**更新后**的翅膀 vo（`level` 已 +1；
///   `level == 1` 是激活、其余是进阶）；
/// * `WingProxy.featherInlayBack` / `featherUninlayBack`：回包 `wing` 是更新后的 vo
///   （`inlay` 已变）；
/// * `WingManager.updateWingItemVo`（`:304-336`）：**先按 id 找 p1、p2 穿着的**，
///   都没命中才写背包桶。
///
/// 不回并的后果（用户 2026-11-08 报的「必须重登账号才正常」）：
/// 解锁完镜像里 level 还是 0 → 穿戴说「翅膀未解锁」、进阶按 0 级那一行算材料；
/// 镶嵌完 `inlay` 不变 → 同一根羽毛反复镶。
///
/// [addIfMissing] = 背包桶里没有就新增（解锁新翅膀用；进阶 / 镶嵌只更新已有条目）。
/// 返回是否有改动。
bool applyWingUpdate(
  Map<String, Object?> info,
  Object? node, {
  bool addIfMissing = false,
}) {
  if (node is! Map) return false;
  final patch = Map<String, Object?>.from(node.cast<Object?, Object?>());
  final id = '${patch['id'] ?? ''}'.trim();
  final eid = '${patch['entityId'] ?? ''}'.trim();
  if (id.isEmpty && eid.isEmpty) return false;

  /// 「同一条」：两边都有 entityId 就比 entityId（唯一），否则比翅膀 id。
  bool same(Object? v) {
    if (v is! Map) return false;
    final veid = '${v['entityId'] ?? ''}'.trim();
    if (eid.isNotEmpty && veid.isNotEmpty) return veid == eid;
    return id.isNotEmpty && '${v['id'] ?? ''}'.trim() == id;
  }

  // ① 穿着的：官方先 p1 后 p2，命中即返回（不会再写背包）。
  for (final roleKey in const <String>['p1', 'p2']) {
    final role = info[roleKey];
    final equipments = role is Map ? role['equipments'] : null;
    final cur = equipments is Map ? equipments['wing'] : null;
    if (cur is Map && same(cur)) {
      cur.addAll(patch);
      return true;
    }
  }

  // ② 背包桶：Map 按 entityId 做键（官方 BagVO 同构），List 直接追加。
  final bag = info['bag'];
  if (bag is! Map) return false;
  final bucket = bag['wing'];
  final key = eid.isNotEmpty ? eid : id;
  if (bucket is Map) {
    Object? hit;
    for (final e in bucket.entries) {
      if (same(e.value)) {
        hit = e.key;
        break;
      }
    }
    if (hit != null) {
      final cur = bucket[hit];
      if (cur is Map) {
        cur.addAll(patch);
        return true;
      }
      bucket[hit] = patch;
      return true;
    }
    if (!addIfMissing) return false;
    bucket[key] = patch;
    return true;
  }
  if (bucket is List) {
    for (final v in bucket) {
      if (same(v)) {
        (v as Map).addAll(patch);
        return true;
      }
    }
    if (!addIfMissing) return false;
    bucket.add(patch);
    return true;
  }
  if (bucket == null && addIfMissing) {
    bag['wing'] = <String, Object?>{key: patch};
    return true;
  }
  return false;
}

/// 穿上**翅膀**的回包（`scene.characterHandler.putOnEquip`，`type == "wing"`）。
///
/// 官方 `PutonItemCmd.backFunction`（`assetName == "backpack"`）：回包只给
/// `equipEntityId` / `oldEntityId`，**条目本身取本地背包里那一条**
/// （`BagModelManager.removeItemByEntityId` → `equipments.addItem`，按 `part`
/// 落位，翅膀的 `part` 就是 `wing`，`Equipment.as:130-186`）。
///
/// 所以这里照做：把 `bag.wing` 里那条搬到 `p{index+1}.equipments.wing`，
/// `oldEntityId` 指的那条搬回背包。不搬的后果：穿戴完镜像还停在「没穿」，
/// 后面的羽毛镶嵌会再穿一次 → 服务端 `翅膀不存在!`（用户 2026-11-08 的日志）。
bool applyWingPutOn(
  Map<String, Object?> info,
  Object? request,
  Object? response,
) {
  if (request is! Map || '${request['type']}' != 'wing') return false;
  final index = asInt(request['index'], orElse: 0);
  final role = info['p${index == 0 ? 1 : 2}'];
  final equipments = role is Map ? role['equipments'] : null;
  if (equipments is! Map) return false;
  final resp = response is Map ? response : const <String, Object?>{};
  final newEid = '${resp['equipEntityId'] ?? request['entityId'] ?? ''}';
  if (newEid.isEmpty) return false;

  final bag = info['bag'];
  if (bag is! Map) return false;
  final bucket = bag['wing'];

  /// 回包带 `equip` 时以它为准（当前服务端对翅膀不下发，留作兜底）。
  Map<String, Object?>? node;
  final fromResp = resp['equip'];
  if (fromResp is Map) {
    node = Map<String, Object?>.from(fromResp.cast<Object?, Object?>());
  } else if (bucket is Map) {
    for (final e in bucket.entries) {
      final v = e.value;
      if (v is Map && '${v['entityId'] ?? ''}' == newEid) {
        node = v.cast<String, Object?>();
        break;
      }
    }
  } else if (bucket is List) {
    for (final v in bucket) {
      if (v is Map && '${v['entityId'] ?? ''}' == newEid) {
        node = v.cast<String, Object?>();
        break;
      }
    }
  }
  if (node == null) return false;

  // 从背包里拿掉（穿的这条）。
  if (bucket is Map) {
    bucket.removeWhere((_, v) => v is Map && '${v['entityId'] ?? ''}' == newEid);
  } else if (bucket is List) {
    bucket.removeWhere((v) => v is Map && '${v['entityId'] ?? ''}' == newEid);
  }

  // 换下来的旧翅膀回背包。
  final oldEid = '${resp['oldEntityId'] ?? ''}';
  if (oldEid.isNotEmpty) {
    final cur = equipments['wing'];
    if (cur is Map && '${cur['entityId'] ?? ''}' == oldEid) {
      final back = Map<String, Object?>.from(cur.cast<Object?, Object?>());
      equipments.remove('wing');
      bag['wing'] ??= <String, Object?>{};
      addBagNode(bag['wing'], back);
    }
  }

  equipments['wing'] = node;
  return true;
}
