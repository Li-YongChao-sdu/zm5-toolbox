/// 阵法旗（精魄 / 阵眼）的客户端模型 + 洗练用的免费额度。
///
/// 官方依据：
/// * 洗练面板只列**已装备**的阵法旗：`FormationsManager.initData` 从
///   `info.formation`（`{位置: 条目}`）建 `ItemVo`，`ForWashView` / `ForYanWashView`
///   再按 `part < 500` 分成「普通精魄」与「阵眼」两套面板
///   （`FormationsManager.as:26-43`、`ForWashView.as:129-140`、`ForYanWashView.as:153-165`）。
/// * 背包里没装备的阵法旗（`bag.formationFlag`）不在洗练列表里。
/// * 免费次数：普通 = `VIP.formationResetNum − everyDaySetting.formationResetNum`；
///   阵眼 = `VIP.formation2ResetNum − everyDaySetting.formation2ResetNum`
///   （`ForWashView.as:279-282`、`ForYanWashView.as:281-284`）。
/// * `FormationFlag.isWash`：0 = 不能洗、1 = 普通精魄、2 = 阵眼
///   （`ForWashView.as:267-271`、`FormationFlagVo.as`）。
/// * 免费档请求体的 `index` 是 2（官方面板把三档重排成 `[2,0,1]`，
///   `ForWashView.as:292-298`）；免费档显示的是 `_VIP` 范围（`-1` 时回落普通列）。
///
/// **本应用的配置界面与官方面板不同**：左栏按**阵法**分栏（一个阵盘 = 一套阵法，
/// 4 件普通精魄 + 阴 / 阳阵眼放在同一栏），不按普通 / 阵眼分（用户 2026-10-22）。
/// 免费次数仍然是**两池分开算**，运行期行为不变。
///
/// 这里只放**纯 Dart**：任务、可执行性规则、配置界面共用。
library;

import '../core/util.dart';
import 'feather.dart';
import 'wash.dart';

/// 普通精魄的每日免费次数字段（VIP 表 / `everyDaySetting` 同名）。
const String kFormationResetField = 'formationResetNum';

/// 阵眼的每日免费次数字段。
const String kFormationYanResetField = 'formation2ResetNum';

/// 阵法旗六个部件名（官方 `ForYanWashView.as:81` 的 `["血魄","智魄","力魄","骨魄","阴","阳"]`）。
///
/// 位置号第 1 位就是部件：`101` = 血魄、`501` = 阴、`601` = 阳。
const Map<String, String> kFormationSlotNames = <String, String>{
  '1': '血魄',
  '2': '智魄',
  '3': '力魄',
  '4': '骨魄',
  '5': '阴',
  '6': '阳',
};

/// 一件已装备的阵法旗（洗练面板能看到的对象）。
class OwnedFormationFlag {
  const OwnedFormationFlag({
    required this.entityId,
    required this.id,
    required this.name,
    required this.attrs,
    required this.part,
    required this.formationKey,
    required this.formationLabel,
    required this.slotLabel,
    required this.isYan,
  });

  /// 服务器分配的实例 id（洗练 / 确认请求体的 `entityId`）。
  final String entityId;

  /// `FormationFlag` 配置 id（如 `220030101`）。
  final String id;

  /// 显示名（存档里带了就用它，否则配置界面按 id 查表）。
  final String name;

  /// 当前词条：属性名 → 数值（只含 > 0 的）。
  final Map<String, int> attrs;

  /// `info.formation` 的键（官方 `ItemVo.part`，如 `101` / `501`）。
  final String part;

  /// 阵法分组键（`g1`…`g12` = 同一个阵盘的 6 件阵旗共用一个键）。
  ///
  /// **普通精魄与阵眼归在一起** —— 配置界面按「阵法」分类，而不是按
  /// 普通 / 阵眼分类（用户 2026-10-22）。
  final String formationKey;

  /// 阵盘显示名（如 `极金阵盘`）：由配置表 `partName`（阵眼物品名 `极金阵眼`）
  /// 换掉结尾「阵眼」得到；查不到名字才退回 `第N阵盘`。
  final String formationLabel;

  /// 部件名（`血魄` / `智魄` / `力魄` / `骨魄` / `阴` / `阳`）。
  final String slotLabel;

  /// 是否阵眼（`part >= 500`；配置表 `isWash == 2` 由 [formationIsYan] 优先判）。
  final bool isYan;

  int attrValue(String attr) => attrs[attr] ?? 0;

  OwnedFormationFlag copyWith({Map<String, int>? attrs}) => OwnedFormationFlag(
    entityId: entityId,
    id: id,
    name: name,
    attrs: attrs ?? this.attrs,
    part: part,
    formationKey: formationKey,
    formationLabel: formationLabel,
    slotLabel: slotLabel,
    isYan: isYan,
  );
}

/// 从整档 `info` 解析**所有已装备**的阵法旗。
///
/// 读 `info.formation`（官方 `{位置: 条目}`，也兼容数组形式）。背包里没装备的
/// 阵法旗不列 —— 官方面板也只列已装备的。
/// [table] = `FormationFlag` 配置表：存档条目里通常没有 `partName`，
/// 用 `id` 查表补上，阵盘才能显示真名（`极金阵盘`）而不是「第N阵盘」。
/// [known] = false 表示 `info.formation` 的形状认不出（不要据此报「没有精魄」）。
({List<OwnedFormationFlag> flags, bool known}) formationFlagsOf(
  Object? info, {
  Object? table,
}) {
  if (info is! Map) {
    return (flags: const <OwnedFormationFlag>[], known: false);
  }
  final raw = info['formation'];
  if (raw == null) return (flags: const <OwnedFormationFlag>[], known: true);

  final entries = <({String part, Map<Object?, Object?> node})>[];
  var badShape = false;
  if (raw is Map) {
    for (final e in raw.entries) {
      final v = e.value;
      if (v is! Map) {
        badShape = true;
        continue;
      }
      final node = v.cast<Object?, Object?>();
      final part = _partOfNode(node, fallback: '${e.key}');
      if (part.isEmpty) {
        badShape = true;
        continue;
      }
      entries.add((part: part, node: node));
    }
  } else if (raw is List) {
    for (final v in raw) {
      if (v is! Map) {
        badShape = true;
        continue;
      }
      final node = v.cast<Object?, Object?>();
      final part = _partOfNode(node);
      if (part.isEmpty) {
        badShape = true;
        continue;
      }
      entries.add((part: part, node: node));
    }
  } else {
    return (flags: const <OwnedFormationFlag>[], known: false);
  }

  final out = <String, OwnedFormationFlag>{};
  for (final e in entries) {
    final f = formationFlagFromNode(e.node, partOverride: e.part, table: table);
    if (f == null) continue;
    out.putIfAbsent(f.entityId, () => f);
  }

  final list = out.values.toList(growable: false)
    ..sort((a, b) {
      if (a.isYan != b.isYan) return a.isYan ? 1 : -1;
      final byPart = _partNumber(a.part).compareTo(_partNumber(b.part));
      if (byPart != 0) return byPart;
      return a.entityId.compareTo(b.entityId);
    });
  return (flags: list, known: !badShape);
}

/// 一个洗练回包 / 存档条目 → [OwnedFormationFlag]；缺 entityId / id / part → null。
///
/// [fallback] 用于回包只带词条、不带身份字段的情况（沿用旧实例的 id / part / 名字）。
/// [table] = `FormationFlag` 配置表：条目没带 `partName` 时用 `id` 查表补（阵盘真名）。
OwnedFormationFlag? formationFlagFromNode(
  Object? node, {
  OwnedFormationFlag? fallback,
  String partOverride = '',
  Object? table,
}) {
  if (node is! Map) return null;
  String pick(String key, String fallbackValue) {
    final v = '${node[key] ?? ''}'.trim();
    return v.isNotEmpty ? v : fallbackValue;
  }

  final entityId = pick('entityId', fallback?.entityId ?? '');
  final id = pick('id', fallback?.id ?? '');
  final part = partOverride.isNotEmpty
      ? partOverride
      : pick('part', fallback?.part ?? '');
  if (entityId.isEmpty || id.isEmpty || part.isEmpty) return null;

  final hasAttrs = kFeatherAttrs.any(node.containsKey);
  final attrs = <String, int>{};
  if (hasAttrs) {
    for (final a in kFeatherAttrs) {
      final v = asInt(node[a], orElse: 0);
      if (v > 0) attrs[a] = v;
    }
  } else if (fallback != null) {
    attrs.addAll(fallback.attrs);
  }

  final name = pick('name', fallback?.name ?? '');
  // 存档条目通常不带 `partName`（阵盘名），从配置表按 id 补；表也查不到才回落「第N阵盘」。
  var partName = '${node['partName'] ?? ''}'.trim();
  if (partName.isEmpty && table != null) {
    final row = formationFlagRowOf(table, id);
    partName = '${row?['partName'] ?? ''}'.trim();
  }
  return _buildFlag(
    entityId: entityId,
    id: id,
    name: name,
    attrs: attrs,
    part: part,
    partName: partName,
  );
}

/// `FormationFlag` 表查行：表键 / 行内 `id` 两套写法都认。
Map<Object?, Object?>? formationFlagRowOf(Object? table, String id) =>
    washRowOf(table, id);

/// 是否阵眼：配置表 `isWash == 2` 优先，查不到才看位置号（`part >= 500`）。
bool formationIsYan(OwnedFormationFlag flag, Object? row) {
  if (row is Map && row.containsKey('isWash')) {
    return asInt(row['isWash'], orElse: 0) == 2;
  }
  return flag.isYan;
}

/// 这面阵旗能不能洗（`FormationFlag.isWash != 0`）；配置行缺失 → 不能判，按不能洗处理。
bool formationCanWash(Object? row) {
  if (row is! Map) return false;
  return asInt(row['isWash'], orElse: 0) != 0;
}

/// 把洗出的新阵旗写回整档镜像：`info.formation[part]`（Map 或 List）。
///
/// 与官方 `ForProxy.washSureBack` 同语义：按 `entityId` 找到条目、**保留原位置 `part`**，
/// 回包没带的旧词条要删掉（否则旧词条会挂在镜像里）。返回是否有改动。
bool applyFormationFlagUpdate(Map<String, Object?> info, Object? node) {
  if (node is! Map) return false;
  final patch = Map<String, Object?>.from(node);
  final entityId = '${patch['entityId'] ?? ''}'.trim();
  if (entityId.isEmpty) return false;

  final raw = info['formation'];
  var part = '${patch['part'] ?? ''}'.trim();
  if (part.isEmpty) {
    final existing = _findNode(raw, entityId);
    if (existing != null) part = _partOfNode(existing);
  }
  if (part.isEmpty) return false;
  patch['entityId'] = entityId;
  patch['part'] = part;

  if (raw is Map) {
    final key = _keyFor(raw, entityId, part);
    final cur = raw[key];
    if (cur is Map) {
      _applyNode(cur.cast<Object?, Object?>(), patch);
    } else {
      final entry = <String, Object?>{};
      _applyNode(entry, patch);
      raw[key] = entry;
    }
    return true;
  }
  if (raw is List) {
    for (var i = 0; i < raw.length; i++) {
      final v = raw[i];
      if (v is! Map) continue;
      if ('${v['entityId'] ?? ''}' != entityId &&
          _partOfNode(v.cast<Object?, Object?>()) != part) {
        continue;
      }
      _applyNode(v.cast<Object?, Object?>(), patch);
      return true;
    }
    final entry = <String, Object?>{};
    _applyNode(entry, patch);
    raw.add(entry);
    return true;
  }
  if (raw == null) {
    final entry = <String, Object?>{};
    _applyNode(entry, patch);
    info['formation'] = <String, Object?>{part: entry};
    return true;
  }
  return false;
}

/// 当前存档里某个 `entityId` 的阵法旗节点；没有 → null。
Map<String, Object?>? formationFlagNodeOf(Object? info, String entityId) {
  if (info is! Map || entityId.isEmpty) return null;
  final found = _findNode(info['formation'], entityId);
  if (found == null) return null;
  return found.cast<String, Object?>();
}

/// 今日两池免费洗练额度（普通精魄 / 阵眼）。
({WashFreeStatus normal, WashFreeStatus yan}) formationFreeStatusOf({
  required int vipLevel,
  required Object? everyDay,
  required Object? vipTable,
}) => (
  normal: washFreeStatusOf(
    vipLevel: vipLevel,
    everyDay: everyDay,
    vipTable: vipTable,
    totalField: kFormationResetField,
    usedField: kFormationResetField,
  ),
  yan: washFreeStatusOf(
    vipLevel: vipLevel,
    everyDay: everyDay,
    vipTable: vipTable,
    totalField: kFormationYanResetField,
    usedField: kFormationYanResetField,
  ),
);

// ------------------------------------------------------------------ 内部

OwnedFormationFlag _buildFlag({
  required String entityId,
  required String id,
  required String name,
  required Map<String, int> attrs,
  required String part,
  required String partName,
}) {
  final meta = _partsOf(part);
  final isYan = _partNumber(part) >= 500;
  final slot = meta?.slot;
  final group = meta?.group;
  return OwnedFormationFlag(
    entityId: entityId,
    id: id,
    name: name,
    attrs: attrs,
    part: part,
    formationKey: 'g${group ?? part}',
    formationLabel: _diskLabelOf(
      _formationLabelOf(partName, isYan: isYan, group: group),
    ),
    slotLabel:
        kFormationSlotNames['$slot'] ?? (slot == null ? part : '第$slot位'),
    isYan: isYan,
  );
}

/// 位置号：第 1 位 = 部件（1..6），后两位 = 阵盘序号（1..12）。
({int slot, int group})? _partsOf(String part) {
  if (part.length < 3) return null;
  final slot = int.tryParse(part.substring(0, 1));
  final group = int.tryParse(part.substring(1));
  if (slot == null || group == null) return null;
  return (slot: slot, group: group);
}

int _partNumber(String part) => int.tryParse(part) ?? 0;

/// 配置里的阵法名：普通行 `部件·阵法` 取后半，阵眼行 `阵法·阴阳` 取前半。
String _formationLabelOf(String partName, {required bool isYan, int? group}) {
  final s = partName.trim();
  if (s.isNotEmpty) {
    final i = s.indexOf('·');
    if (i >= 0) {
      final left = s.substring(0, i).trim();
      final right = s.substring(i + 1).trim();
      if (isYan && left.isNotEmpty) return left;
      if (!isYan && right.isNotEmpty) return right;
    } else {
      return s;
    }
  }
  return group == null ? '阵盘' : '第$group阵盘';
}

/// 阵盘显示名：配置里的名字是**阵眼物品名**（`极金阵眼` / `天气阵眼`），
/// 阵盘本身叫 `极金阵盘` / `天气阵盘` —— 把结尾的「阵眼」换成「阵盘」。
/// 认不出的名字原样返回；完全没有名字才会走到「第N阵盘」兜底。
String _diskLabelOf(String formationName) {
  final s = formationName.trim();
  if (s.isEmpty) return s;
  if (s.endsWith('阵眼') && s.length > 2) {
    return '${s.substring(0, s.length - 2)}阵盘';
  }
  return s;
}

String _partOfNode(Map<Object?, Object?> node, {String fallback = ''}) {
  final own = '${node['part'] ?? ''}'.trim();
  return own.isNotEmpty ? own : fallback.trim();
}

void _applyNode(Map<Object?, Object?> cur, Map<String, Object?> patch) {
  for (final a in kFeatherAttrs) {
    if (!patch.containsKey(a)) cur.remove(a);
  }
  cur.addAll(patch);
  // 位置号是镜像的键 / 索引，回包没带也要保留。
  cur['part'] = patch['part'];
}

Map<Object?, Object?>? _findNode(Object? raw, String entityId) {
  if (raw is Map) {
    for (final v in raw.values) {
      if (v is Map && '${v['entityId'] ?? ''}' == entityId) {
        return v.cast<Object?, Object?>();
      }
    }
    return null;
  }
  if (raw is List) {
    for (final v in raw) {
      if (v is Map && '${v['entityId'] ?? ''}' == entityId) {
        return v.cast<Object?, Object?>();
      }
    }
  }
  return null;
}

/// 写回用的键：先按 entityId 命中已有条目，再按 `part`，最后新建。
Object _keyFor(Map raw, String entityId, String part) {
  for (final e in raw.entries) {
    final v = e.value;
    if (v is Map && '${v['entityId'] ?? ''}' == entityId) return e.key;
  }
  if (raw.containsKey(part)) return part;
  final asIntKey = int.tryParse(part);
  if (asIntKey != null && raw.containsKey(asIntKey)) return asIntKey;
  return part;
}
