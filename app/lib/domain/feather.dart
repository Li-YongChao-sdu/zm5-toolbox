/// 羽毛（Feather）的客户端模型 + 洗练规则。
///
/// 官方依据：
/// * 洗练面板只列**已镶嵌**的羽毛：`WashFeatherView.as:239-282` 从
///   `currWingItemVo.inlayInfo` 取词条；背包里的羽毛不在洗练列表里。
/// * 洗练请求体是 `{entityId, lock: [属性名...], index}`（`BasicViewWash.as:305-311`）。
/// * 免费档 `featherVIPRest`；免费次数 = `VIP.featherResetNum −
///   everyDaySetting.featherResetNum`（`VipModelManager.as:157-160`）。
/// * VIP8 起 `isFeatherResetKeep == 1`，免费洗练可以保留原属性；低于 VIP8
///   服务端会直接替换（客户端只在 `needReplace` 为真时弹保留/替换，
///   `WingProxy.as:141-153`）。
/// * 12 种词条等概率、范围内每个整数等概率（Tips 1118）。
/// * 词条品质门槛在 `QualityColor` 表，按属性各一套（`PropColor.as:60-99`）。
///
/// 这里只放**纯 Dart**（不依赖 Flutter）：任务、可执行性规则、配置界面共用。
library;

import '../core/util.dart';
import 'bag.dart';
import 'wash.dart';
import 'wash_attrs.dart';

export 'wash_attrs.dart';

/// 词条品质档名（`PropColor.as:32` 的前 7 档；羽毛最高到「上古」）。
const List<String> kFeatherQualityNames = <String>[
  '普通',
  '优秀',
  '精良',
  '史诗',
  '传说',
  '神器',
  '上古',
];

/// 洗练策略：`custom` = 按用户配的羽毛顺序 / 目标洗（老行为）；
/// `auto` = 只洗角色1当前穿戴翅膀上的羽毛，按词条战力自动排目标。
enum FeatherWashMode { custom, auto }

/// 全自动洗练的第一阶段词条（先锁这四个）。
const List<String> kFeatherAutoPhase1Attrs = <String>[
  'atk',
  'critical',
  'lucky',
  'dodge',
];

/// 全自动洗练的第二阶段词条（第一阶段锁满后，再锁这两个）。
const List<String> kFeatherAutoPhase2Attrs = <String>['reHP', 'reMP'];

/// 战力相同时的固定词条优先级（与任务口径一致，不随排序算法变）。
const List<String> kFeatherPowerTieOrder = <String>[
  'atk',
  'critical',
  'lucky',
  'dodge',
  'reHP',
  'reMP',
  'hpMax',
  'mpMax',
  'phyDef',
  'hit',
  'toughness',
  'guardian',
];

/// 一根已镶嵌的羽毛（洗练面板能看到的对象）。
class OwnedFeather {
  const OwnedFeather({
    required this.entityId,
    required this.id,
    required this.name,
    required this.quality,
    required this.attributeNum,
    required this.attrs,
    required this.role,
    required this.pos,
    this.wingKey = '',
    this.wingLabel = '',
    this.wingName = '',
    this.wingIndex = 0,
  });

  /// 服务器分配的实例 id（洗练请求体的 `entityId`）。
  final String entityId;

  /// `Feather` 配置 id（表键，如 `160000002`）。
  final String id;

  final String name;

  /// 羽毛品质 1~6（`Feather.quality`）；0 = 还没从配置表查到。
  final int quality;

  /// 词条数（`Feather.attributeNum`）。
  final int attributeNum;

  /// 当前词条：属性名 → 数值（只含 > 0 的）。
  final Map<String, int> attrs;

  /// `p1` / `p2`（哪只角色的翅膀）。
  final String role;

  /// 翅膀上的孔位（原生 `inlay` 的 Map 键；旧镜像兼容 `inlayInfo[].pos`）。
  final int pos;

  /// 这根羽毛所在翅膀的稳定标识（`p1:<entityId>` / `p2:<entityId>` / `bag:<entityId>`）。
  final String wingKey;

  /// 这根羽毛所在翅膀的 tab 显示名（p1/p2 与背包一律只写翅膀名；
  /// 用户 2026-10-22：背包翅膀的显示名前不加「背包」二字）。
  final String wingLabel;

  /// 翅膀本身的名字（如 `四阶蝶之翼`），右侧行标题用。
  final String wingName;

  /// 翅膀在存档里的展示顺序（p1=0、p2=1，背包翅膀从 2 起）。
  final int wingIndex;

  int attrValue(String attr) => attrs[attr] ?? 0;

  /// 只写孔位：`第2孔`（左栏已经按翅膀分 tab，不用重复翅膀名）。
  String get slotLabel => pos < 0 ? '未镶嵌' : '第${pos + 1}孔';

  /// 完整位置：`角色1 · 七阶龙之翼 · 第2孔`。
  String get positionLabel {
    if (pos < 0) return '未镶嵌';
    final wing = wingName.isNotEmpty ? wingName : wingLabel;
    if (wing.isNotEmpty) return '$wing · $slotLabel';
    return slotLabel;
  }

  OwnedFeather copyWith({Map<String, int>? attrs}) => OwnedFeather(
    entityId: entityId,
    id: id,
    name: name,
    quality: quality,
    attributeNum: attributeNum,
    attrs: attrs ?? this.attrs,
    role: role,
    pos: pos,
    wingKey: wingKey,
    wingLabel: wingLabel,
    wingName: wingName,
    wingIndex: wingIndex,
  );
}

/// 从整档 `info` 解析**所有已镶嵌**的羽毛。
///
/// 读的是服务端原生存档 `p1/p2.equipments.wing.inlay` 以及 `bag.wing[].inlay`
/// （`{孔位: 条目}`）；兼容旧镜像里的 `inlayInfo`（客户端内部数组，服务端不下发）。
/// 背包里**散装**的羽毛（`bag.feather`）仍然不列 —— 只列已经装进翅膀的。
/// [known] = false 表示存档里没有可识别的翅膀/镶嵌数据（不要据此报「没有羽毛」）。
({List<OwnedFeather> feathers, bool known}) ownedFeathersOf(Object? info) {
  if (info is! Map) {
    return (feathers: const <OwnedFeather>[], known: false);
  }
  final out = <String, OwnedFeather>{};
  var sawWings = false;
  var badShape = false;

  void collect(
    Map wing, {
    required String role,
    required String wingKey,
    required String wingLabel,
    required String wingName,
    required int wingIndex,
  }) {
    final entries = _inlayEntries(wing.cast<Object?, Object?>());
    if (entries == null) {
      badShape = true;
      return;
    }
    for (final e in entries) {
      final f = featherFromNode(
        e.node,
        role: role,
        pos: e.pos,
        wingKey: wingKey,
        wingLabel: wingLabel,
        wingName: wingName,
        wingIndex: wingIndex,
      );
      if (f == null) continue;
      out.putIfAbsent(f.entityId, () => _withBagFallback(info, f));
    }
  }

  var wingIndex = 0;
  for (final roleKey in const <String>['p1', 'p2']) {
    final role = info[roleKey];
    if (role is! Map) continue;
    final equipments = role['equipments'];
    if (equipments is! Map) continue;
    sawWings = true;
    final wing = equipments['wing'];
    if (wing is! Map) {
      wingIndex++;
      continue;
    }
    collect(
      wing,
      role: roleKey,
      wingKey: _wingKeyOf(roleKey, wing, wingIndex),
      wingLabel: _wingNameOf(wing),
      wingName: _wingNameOf(wing),
      wingIndex: wingIndex,
    );
    wingIndex++;
  }

  final bag = info['bag'];
  if (bag is Map && bag.containsKey('wing')) {
    sawWings = true;
    final wings = bagEntriesOfBucket(bag['wing']);
    if (wings == null) {
      badShape = true;
    } else {
      for (final wing in wings) {
        collect(
          wing,
          role: 'bag',
          wingKey: _wingKeyOf('bag', wing, wingIndex),
          wingLabel: _wingNameOf(wing),
          wingName: _wingNameOf(wing),
          wingIndex: wingIndex,
        );
        wingIndex++;
      }
    }
  }

  final list = out.values.toList(growable: false)
    ..sort((a, b) {
      final byWing = a.wingIndex.compareTo(b.wingIndex);
      if (byWing != 0) return byWing;
      final byPos = a.pos.compareTo(b.pos);
      if (byPos != 0) return byPos;
      return a.entityId.compareTo(b.entityId);
    });
  return (feathers: list, known: sawWings && !badShape);
}

String _wingKeyOf(String prefix, Map wing, int index) {
  final eid = '${wing['entityId'] ?? ''}'.trim();
  return '$prefix:${eid.isNotEmpty ? eid : index}';
}

String _wingNameOf(Map wing) {
  final name = '${wing['name'] ?? ''}'.trim();
  if (name.isNotEmpty) return name;
  final id = '${wing['id'] ?? ''}'.trim();
  return id.isNotEmpty ? '翅膀 $id' : '翅膀';
}

/// 按翅膀分组（顺序沿用 [ownedFeathersOf] 的 wingIndex）。
List<({String key, String label, List<OwnedFeather> feathers})>
featherWingGroupsOf(Iterable<OwnedFeather> feathers) {
  final groups = <String, ({String label, List<OwnedFeather> feathers})>{};
  for (final f in feathers) {
    final key = f.wingKey.isNotEmpty ? f.wingKey : f.role;
    final current = groups[key];
    if (current != null) {
      current.feathers.add(f);
    } else {
      groups[key] = (
        label: f.wingLabel.isNotEmpty ? f.wingLabel : f.positionLabel,
        feathers: <OwnedFeather>[f],
      );
    }
  }
  return <({String key, String label, List<OwnedFeather> feathers})>[
    for (final e in groups.entries)
      (key: e.key, label: e.value.label, feathers: e.value.feathers),
  ];
}

typedef _InlayEntry = ({Map<Object?, Object?> node, int pos});

/// 翅膀镶嵌条目：优先读**原生存档** `wing.inlay`，没有才回退到 `inlayInfo`。
///
/// 原生 `inlay` 是 `{孔位: 条目}`：羽毛条目是 Map（带 `type: "feather"`），
/// 灵符等其它镶嵌是 int。客户端 `ItemVo.buildFromObject` 会把 Map 转成
/// `inlayInfo`（`ItemVo.as:252-276`），但**服务端下发的存档里没有 `inlayInfo`**。
///
/// 返回 null = 形状认不出；空列表 = 认得出但没有羽毛（例如只镶了灵符）。
List<_InlayEntry>? _inlayEntries(Map<Object?, Object?> wing) {
  final hasInlay = wing.containsKey('inlay');
  final hasInfo = wing.containsKey('inlayInfo');
  final primary = _entriesOf(wing['inlay']);
  if (primary != null && primary.isNotEmpty) return primary;
  final fallback = _entriesOf(wing['inlayInfo']);
  if (fallback != null && fallback.isNotEmpty) return fallback;
  // 原生 inlay 认得出但为空 / 只有灵符 → 没有羽毛，形状仍算认得。
  if (hasInlay && primary != null) return primary;
  if (hasInfo && fallback != null) return fallback;
  // 两边都没有：翅膀上没有镶嵌数据，也算认得（只是没羽毛）。
  if (!hasInlay && !hasInfo) return const <_InlayEntry>[];
  return null;
}

List<_InlayEntry>? _entriesOf(Object? raw) {
  if (raw == null) return const <_InlayEntry>[];
  final out = <_InlayEntry>[];
  if (raw is List) {
    for (var i = 0; i < raw.length; i++) {
      final v = raw[i];
      if (v is! Map) return null;
      final node = v.cast<Object?, Object?>();
      final pos = asInt(node['pos'], orElse: i);
      if (_isFeatherNode(node)) out.add((node: node, pos: pos));
    }
    return out;
  }
  if (raw is Map) {
    var i = 0;
    for (final e in raw.entries) {
      final v = e.value;
      if (v is Map) {
        final node = v.cast<Object?, Object?>();
        final pos = int.tryParse('${e.key}') ?? asInt(node['pos'], orElse: i);
        if (_isFeatherNode(node)) out.add((node: node, pos: pos));
      } else if (v != null && v is! num && int.tryParse('$v') == null) {
        return null; // 认不出的条目（正常只有羽毛 Map / 灵符 int）
      }
      i++;
    }
    return out;
  }
  return null;
}

bool _isFeatherNode(Map<Object?, Object?> node) {
  final type = '${node['type'] ?? ''}';
  return type.isEmpty || type == 'feather';
}

/// 一只翅膀上**已镶嵌的羽毛**：原始节点 + 孔位（原生 `inlay` 的键）。
///
/// 给「羽毛镶嵌」用：既要看到翅膀上现有的羽毛（比战力、腾孔、挪孔），
/// 又要拿得到原始节点（`entityId` 发请求、属性字段算战力）。
/// 灵符等非羽毛条目（int）自动跳过；形状认不出 → 空表（不猜）。
List<({Map<String, Object?> node, int pos})> inlaidFeatherNodesOf(Object? wing) {
  if (wing is! Map) return const <({Map<String, Object?> node, int pos})>[];
  final entries = _inlayEntries(wing.cast<Object?, Object?>());
  if (entries == null) return const <({Map<String, Object?> node, int pos})>[];
  return <({Map<String, Object?> node, int pos})>[
    for (final e in entries) (node: e.node.cast<String, Object?>(), pos: e.pos),
  ];
}

/// **下一步该往哪个孔镶哪根羽毛** —— 判定与执行共用这一份（2026-11-08）。
///
/// 以前两边各写一套：run 里自己挑「背包最强」，四态规则只数「有没有翅膀」，
/// 于是芯片写着「可镶嵌」、跑起来什么都不做也不说原因（用户 2026-11-08 报的
/// 「提示可镶嵌，日志提示未镶嵌」）。现在「有没有得镶」只有一个答案。
class FeatherInlayStep {
  const FeatherInlayStep({
    required this.pos,
    required this.node,
    required this.power,
    this.evict,
  });

  /// 目标孔位（0 起，= `inlay` 的键 / 请求里的 `i`）。
  final int pos;

  /// 要镶进去的那根（**背包里**的原始条目，带 `entityId`）。
  final Map<String, Object?> node;

  /// 这根的战力（挑的时候已经算过，别重复算）。
  final int power;

  /// 这个孔现在占着的（更弱，要先 `uninlay` 腾出来）；空孔 → null。
  final Map<String, Object?>? evict;

  String get featherEntityId => '${node['entityId'] ?? ''}'.trim();

  String get evictEntityId => evict == null ? '' : '${evict!['entityId'] ?? ''}'.trim();
}

/// 算出**下一件该做的镶嵌动作**；没有可做的 → null。
///
/// 规则（与官方羽毛面板一致，`WingFeatherMediator.as:66-77`：只往空孔镶）：
/// * 候选只取**背包里散装的**羽毛 —— 已镶的绝不参与挑选（否则两个孔会来回搬）；
/// * 孔空着 → 镶；孔里已有更弱的一根 → 先卸再镶；孔里那根不弱于最强候选 → 不动；
/// * [hole] 个孔都「不比候选弱」→ null（= 已经是最优，没有得镶的）。
///
/// [powerOf] 由调用方注入（`PowerCalculator.powerOfItem`），domain 不内置战力表。
FeatherInlayStep? nextFeatherInlayStep({
  required int hole,
  required Object? wing,
  required Iterable<Map<String, Object?>> bagFeathers,
  required int Function(Map<String, Object?> node) powerOf,
}) {
  if (hole <= 0) return null;

  // ① 背包里最强的那根（同战力按 entityId 排，保证判定与执行挑到同一根）。
  Map<String, Object?>? best;
  var bestPower = 0;
  for (final f in bagFeathers) {
    final eid = '${f['entityId'] ?? ''}'.trim();
    if (eid.isEmpty) continue; // 没有 entityId 发不了 inlay，不猜
    final p = powerOf(f);
    if (best == null ||
        p > bestPower ||
        (p == bestPower && eid.compareTo('${best['entityId'] ?? ''}'.trim()) < 0)) {
      best = f;
      bestPower = p;
    }
  }
  if (best == null) return null;

  // ② 按孔位从小到大找第一个「空着 / 比它弱」的孔。
  final inlaid = <int, Map<String, Object?>>{
    for (final f in inlaidFeatherNodesOf(wing)) f.pos: f.node,
  };
  for (var i = 0; i < hole; i++) {
    final cur = inlaid[i];
    if (cur == null) {
      return FeatherInlayStep(pos: i, node: best, power: bestPower);
    }
    if (powerOf(cur) < bestPower) {
      return FeatherInlayStep(pos: i, node: best, power: bestPower, evict: cur);
    }
  }
  return null;
}

/// 全局镶嵌的下一步：目标固定是**角色1当前穿戴的翅膀**，候选来自所有翅膀上
/// 已镶嵌的羽毛 + 背包散装羽毛。
class GlobalFeatherInlayStep {
  const GlobalFeatherInlayStep({
    required this.pos,
    required this.featherEntityId,
    required this.power,
    this.sourceWingEntityId = '',
    this.sourcePos = -1,
    this.evictEntityId = '',
  });

  /// 目标孔位（0 起）。
  final int pos;

  /// 要镶进去的那根羽毛。
  final String featherEntityId;

  final int power;

  /// 来源翅膀的 `entityId`；空串 = 羽毛在背包里，不用先 `uninlay`。
  final String sourceWingEntityId;

  /// 来源孔位；-1 = 背包。
  final int sourcePos;

  /// 目标孔原有、要先卸下的羽毛 `entityId`；空串 = 空孔。
  final String evictEntityId;

  bool get fromBag => sourceWingEntityId.isEmpty;

  bool get evicts => evictEntityId.isNotEmpty;
}

/// 算出**下一件该做的全局镶嵌动作**；没有可做的 → null。
///
/// 规则（用户 2026-11-10）：
/// * 目标翅膀 = `p1.equipments.wing`（当前穿戴），孔数由调用方按 `Wing` 表算好；
/// * 候选池 = p1/p2/背包翅膀上**已镶嵌**的羽毛 + `bag.feather` 散装羽毛；
/// * 按「品质降序 → 战力降序 → entityId」排序，每个孔只认最强的若干根；
///   目标翅膀上已有的羽毛也算候选（用来判「这个孔已经够了」），但**不搬本翅膀
///   别的孔**（同翅膀内挪孔不增加战力，只会来回折腾）；
/// * 目标孔里那根不在最强候选里 → 用最强的外部候选换掉；换之前来源孔要
///   `uninlay`、目标孔原有的更弱羽毛也要先卸下（由调用方按返回结果发包）。
///
/// [powerOf] 由调用方注入（`PowerCalculator.powerOfItem`），domain 不内置战力表。
/// [featherTable] 只用于候选条目没带 `quality` 时补查。
GlobalFeatherInlayStep? nextGlobalFeatherInlayStep({
  required Object? info,
  required int hole,
  required int Function(Map<String, Object?> node) powerOf,
  Object? featherTable,
}) {
  if (info is! Map || hole <= 0) return null;
  final map = info.cast<Object?, Object?>();
  final targetWing = _p1WingOf(map);
  final targetEntityId = '${targetWing['entityId'] ?? ''}'.trim();
  if (targetEntityId.isEmpty) return null;

  final candidates = _inlayCandidatesOf(map, featherTable, powerOf);
  if (candidates.isEmpty) return null;

  final topIds = <String>{
    for (final c in candidates.take(hole)) c.entityId,
  };
  final inlaid = <int, Map<String, Object?>>{
    for (final e in inlaidFeatherNodesOf(targetWing)) e.pos: e.node,
  };

  for (var i = 0; i < hole; i++) {
    final occ = inlaid[i];
    final occEid = occ == null ? '' : '${occ['entityId'] ?? ''}'.trim();
    if (occEid.isNotEmpty && topIds.contains(occEid)) continue; // 这个孔已经够强
    for (final c in candidates) {
      // 目标翅膀上的羽毛不搬（同翅膀挪孔没有收益）。
      if (c.wingEntityId == targetEntityId) continue;
      // 只换更强的；一样强不折腾（避免判定/执行来回乒乓）。
      if (occ != null && !_candidateStronger(c.quality, c.power, occ, featherTable, powerOf)) {
        continue;
      }
      return GlobalFeatherInlayStep(
        pos: i,
        featherEntityId: c.entityId,
        power: c.power,
        sourceWingEntityId: c.wingEntityId,
        sourcePos: c.pos,
        evictEntityId: occEid,
      );
    }
  }
  return null;
}

typedef _GlobalCandidate = ({
  String entityId,
  int quality,
  int power,
  String wingEntityId,
  int pos,
});

Map<String, Object?> _p1WingOf(Map<Object?, Object?> info) {
  final p1 = info['p1'];
  if (p1 is! Map) return const <String, Object?>{};
  final equips = p1['equipments'];
  if (equips is! Map) return const <String, Object?>{};
  final wing = equips['wing'];
  return wing is Map ? wing.cast<String, Object?>() : const <String, Object?>{};
}

/// 存档里所有带镶嵌数据的翅膀（含 `entityId`，供跨翅膀 `uninlay` 用）。
Iterable<({Map<String, Object?> wing, String entityId})> _wingNodesForInlay(
  Map<Object?, Object?> info,
) sync* {
  for (final roleKey in const <String>['p1', 'p2']) {
    final role = info[roleKey];
    if (role is! Map) continue;
    final equips = role['equipments'];
    if (equips is! Map) continue;
    final wing = equips['wing'];
    if (wing is! Map) continue;
    final node = wing.cast<String, Object?>();
    yield (wing: node, entityId: '${node['entityId'] ?? ''}'.trim());
  }
  final bag = info['bag'];
  if (bag is Map) {
    final wings = bagEntriesOfBucket(bag['wing']);
    if (wings != null) {
      for (final wing in wings) {
        yield (wing: wing, entityId: '${wing['entityId'] ?? ''}'.trim());
      }
    }
  }
}

List<_GlobalCandidate> _inlayCandidatesOf(
  Map<Object?, Object?> info,
  Object? featherTable,
  int Function(Map<String, Object?> node) powerOf,
) {
  final out = <_GlobalCandidate>[];
  final seen = <String>{};
  void add(Map<String, Object?> node, String wingEntityId, int pos) {
    final eid = '${node['entityId'] ?? ''}'.trim();
    if (eid.isEmpty || !seen.add(eid)) return;
    var quality = asInt(node['quality'], orElse: 0).clamp(0, 6);
    if (quality <= 0) {
      quality = featherQualityOf(featherRowOf(featherTable, '${node['id'] ?? ''}'));
    }
    out.add((
      entityId: eid,
      quality: quality,
      power: powerOf(node),
      wingEntityId: wingEntityId,
      pos: pos,
    ));
  }

  for (final w in _wingNodesForInlay(info)) {
    for (final e in inlaidFeatherNodesOf(w.wing)) {
      add(e.node, w.entityId, e.pos);
    }
  }
  final bag = info['bag'];
  if (bag is Map) {
    final bagFeathers = bagEntriesOfBucket(bag['feather']);
    if (bagFeathers != null) {
      for (final f in bagFeathers) {
        add(f, '', -1);
      }
    }
  }
  out.sort((a, b) {
    if (a.quality != b.quality) return b.quality.compareTo(a.quality);
    if (a.power != b.power) return b.power.compareTo(a.power);
    return a.entityId.compareTo(b.entityId);
  });
  return out;
}

bool _candidateStronger(
  int quality,
  int power,
  Map<String, Object?> occ,
  Object? featherTable,
  int Function(Map<String, Object?> node) powerOf,
) {
  var occQuality = asInt(occ['quality'], orElse: 0).clamp(0, 6);
  if (occQuality <= 0) {
    occQuality = featherQualityOf(featherRowOf(featherTable, '${occ['id'] ?? ''}'));
  }
  if (quality != occQuality) return quality > occQuality;
  return power > powerOf(occ);
}

/// 把**已经镶进翅膀**的羽毛从背包桶里删掉（官方 `WingProxy.featherInlayBack`
/// 用 `getFeatherData(entityId,'consume')` 在本地扣掉背包那一条）。
///
/// 不回扣的后果：下一轮挑选时那根羽毛还在"背包里"，会被再镶一次
/// （服务端「羽毛不存在」），或者永远排在候选里挤掉真正可用的（2026-11-08）。
/// 返回删掉几条。
int dropBagFeathersInWing(Map<String, Object?> info) {
  final ids = <String>{};
  for (final wing in _wingItemsOf(info)) {
    final entries = _inlayEntries(wing);
    if (entries == null) continue;
    for (final e in entries) {
      final id = '${e.node['entityId'] ?? ''}'.trim();
      if (id.isNotEmpty) ids.add(id);
    }
  }
  if (ids.isEmpty) return 0;
  final bag = info['bag'];
  if (bag is! Map) return 0;
  final bucket = bag['feather'];
  var removed = 0;
  if (bucket is Map) {
    bucket.removeWhere((_, v) {
      final hit = v is Map && ids.contains('${v['entityId'] ?? ''}'.trim());
      if (hit) removed++;
      return hit;
    });
  } else if (bucket is List) {
    final before = bucket.length;
    bucket.removeWhere(
      (v) => v is Map && ids.contains('${v['entityId'] ?? ''}'.trim()),
    );
    removed = before - bucket.length;
  }
  return removed;
}

/// 羽毛回背包（官方 `featherUninlayBack` 的本地 `CMD_GIVE_ITEM`）。
/// 桶不存在就按官方 `BagVO` 的 Map 形态补一个。返回是否写入。
bool addFeatherToBag(Map<String, Object?> info, Object? node) {
  if (node is! Map) return false;
  final eid = '${node['entityId'] ?? ''}'.trim();
  if (eid.isEmpty) return false;
  final patch = Map<String, Object?>.from(node.cast<Object?, Object?>());
  final bag = info['bag'];
  if (bag is! Map) return false;
  final bucket = bag['feather'];
  if (bucket is Map) {
    bucket[eid] = patch;
    return true;
  }
  if (bucket is List) {
    for (var i = 0; i < bucket.length; i++) {
      final v = bucket[i];
      if (v is Map && '${v['entityId'] ?? ''}'.trim() == eid) {
        bucket[i] = patch;
        return true;
      }
    }
    bucket.add(patch);
    return true;
  }
  bag['feather'] = <String, Object?>{eid: patch};
  return true;
}

/// 一个洗练回包 / 镶嵌条目 → [OwnedFeather]；缺 entityId 或 id → null。
OwnedFeather? featherFromNode(
  Object? node, {
  String role = '',
  int pos = -1,
  String wingKey = '',
  String wingLabel = '',
  String wingName = '',
  int wingIndex = 0,
}) {
  if (node is! Map) return null;
  final type = '${node['type'] ?? ''}';
  if (type.isNotEmpty && type != 'feather') return null;
  final entityId = '${node['entityId'] ?? ''}';
  final id = '${node['id'] ?? ''}';
  if (entityId.isEmpty || id.isEmpty) return null;
  final attrs = <String, int>{};
  for (final a in kFeatherAttrs) {
    final v = asInt(node[a], orElse: 0);
    if (v > 0) attrs[a] = v;
  }
  return OwnedFeather(
    entityId: entityId,
    id: id,
    name: '${node['name'] ?? ''}',
    quality: asInt(node['quality'], orElse: 0),
    attributeNum: asInt(node['attributeNum'], orElse: attrs.length),
    attrs: attrs,
    role: role,
    pos: pos,
    wingKey: wingKey,
    wingLabel: wingLabel,
    wingName: wingName,
    wingIndex: wingIndex,
  );
}

/// 背包羽毛条目补全名字 / 词条（只用于已镶嵌羽毛的字段兜底，不把背包羽毛列出来）。
OwnedFeather _withBagFallback(Map<Object?, Object?> info, OwnedFeather f) {
  if (f.name.isNotEmpty && f.attrs.isNotEmpty) return f;
  final bag = info['bag'];
  if (bag is! Map) return f;
  final entries = bagEntriesOfBucket(bag['feather']);
  if (entries == null) return f;
  for (final e in entries) {
    if ('${e['entityId'] ?? ''}' != f.entityId) continue;
    final merged = featherFromNode(
      e,
      role: f.role,
      pos: f.pos,
      wingKey: f.wingKey,
      wingLabel: f.wingLabel,
      wingName: f.wingName,
      wingIndex: f.wingIndex,
    );
    if (merged == null) return f;
    return OwnedFeather(
      entityId: f.entityId,
      id: f.id.isNotEmpty ? f.id : merged.id,
      name: f.name.isNotEmpty ? f.name : merged.name,
      quality: f.quality > 0 ? f.quality : merged.quality,
      attributeNum: f.attributeNum > 0 ? f.attributeNum : merged.attributeNum,
      attrs: f.attrs.isNotEmpty ? f.attrs : merged.attrs,
      role: f.role,
      pos: f.pos,
      wingKey: f.wingKey,
      wingLabel: f.wingLabel,
      wingName: f.wingName,
      wingIndex: f.wingIndex,
    );
  }
  return f;
}

/// 存档里所有带镶嵌数据的翅膀（p1/p2 装备 + 背包翅膀）。
Iterable<Map<Object?, Object?>> _wingItemsOf(Map info) sync* {
  for (final roleKey in const <String>['p1', 'p2']) {
    final role = info[roleKey];
    if (role is! Map) continue;
    final equipments = role['equipments'];
    if (equipments is! Map) continue;
    final wing = equipments['wing'];
    if (wing is! Map) continue;
    yield wing.cast<Object?, Object?>();
  }
  final bag = info['bag'];
  if (bag is Map) {
    final wings = bagEntriesOfBucket(bag['wing']);
    if (wings != null) {
      for (final wing in wings) {
        yield wing.cast<Object?, Object?>();
      }
    }
  }
}

/// 当前存档里某个 `entityId` 的羽毛节点（先找镶嵌，再找背包）；没有 → null。
Map<Object?, Object?>? featherNodeOf(Object? info, String entityId) {
  if (info is! Map || entityId.isEmpty) return null;
  for (final wing in _wingItemsOf(info)) {
    final entries = _inlayEntries(wing);
    if (entries == null) continue;
    for (final e in entries) {
      if ('${e.node['entityId'] ?? ''}' == entityId) return e.node;
    }
  }
  final bag = info['bag'];
  if (bag is Map) {
    final entries = bagEntriesOfBucket(bag['feather']);
    if (entries != null) {
      for (final e in entries) {
        if ('${e['entityId'] ?? ''}' == entityId) {
          return e.cast<Object?, Object?>();
        }
      }
    }
  }
  return null;
}

/// 写回一条羽毛：**回包没带的词条要删掉**，其余身份字段按回包覆盖。
///
/// 不能只 `addAll`：那样旧词条会留在镜像里（雪鸟洗成命中后仍显示韧性）。
void _applyFeatherNode(Map<Object?, Object?> cur, Map<String, Object?> patch) {
  for (final a in kFeatherAttrs) {
    if (!patch.containsKey(a)) cur.remove(a);
  }
  cur.addAll(patch);
}

/// 把洗出的新羽毛写回整档镜像：p1/p2 翅膀的 `inlay`（兼容 `inlayInfo`）+ 背包桶。
///
/// 与官方 `WingManager.updateWashFeather` 同语义：按 `entityId` 找到条目不挪位置，
/// 只合并回包带来的键。返回是否有改动。
bool applyFeatherUpdate(Map<String, Object?> info, Object? node) {
  if (node is! Map) return false;
  final entityId = '${node['entityId'] ?? ''}';
  if (entityId.isEmpty) return false;
  final patch = Map<String, Object?>.from(node);
  if (patch.isEmpty) return false;
  var changed = false;

  for (final wing in _wingItemsOf(info)) {
    final entries = _inlayEntries(wing);
    if (entries == null) continue;
    for (final e in entries) {
      final cur = e.node;
      if ('${cur['entityId'] ?? ''}' != entityId) continue;
      final hadPos = cur.containsKey('pos');
      final pos = cur['pos'];
      // 官方 `WingManager.updateWashFeather` 是整条替换 ItemVo；镜像里至少要做到
      // **词条整组替换**：回包没带的旧词条必须删掉，否则雪鸟会出现「命中 + 韧性」。
      _applyFeatherNode(cur, patch);
      if (hadPos) {
        cur['pos'] = pos;
      } else {
        cur.remove('pos');
      }
      changed = true;
    }
  }

  final bag = info['bag'];
  if (bag is Map) {
    final bucket = bag['feather'];
    if (bucket is Map) {
      for (final e in bucket.entries) {
        final v = e.value;
        if (v is Map && '${v['entityId'] ?? ''}' == entityId) {
          _applyFeatherNode(v.cast<Object?, Object?>(), patch);
          changed = true;
        }
      }
    } else if (bucket is List) {
      for (final v in bucket) {
        if (v is Map && '${v['entityId'] ?? ''}' == entityId) {
          _applyFeatherNode(v.cast<Object?, Object?>(), patch);
          changed = true;
        }
      }
    }
  }

  return changed;
}

/// `Feather` 表查行：先按表键，再按行内 `id`（表键 160000001 / 行 id 80000001 两套并存）。
///
/// 与 [washRowOf] 同一份实现（法宝 / 符魂也这么查）。
Map<Object?, Object?>? featherRowOf(Object? table, String id) =>
    washRowOf(table, id);

/// 某根羽毛某词条的范围（`_VIP` 列 = 官方第三档「凤绒」的高保底范围）。
({int min, int max})? featherRangeOf(
  Object? row,
  String attr, {
  bool phoenix = false,
}) => washRangeOf(row, attr, vip: phoenix);

/// 整根羽毛的普通范围表。
Map<String, ({int min, int max})> featherRangesOf(
  Object? row, {
  bool phoenix = false,
}) => washRangesOf(row, vip: phoenix);

int featherAttributeNumOf(Object? row) => washAttrNumOf(row);

int featherQualityOf(Object? row) => washQualityOf(row);

/// 羽毛自己的品质名（普通…神器）；0 = 未知。
String featherQualityNameOf(Object? row) {
  final q = featherQualityOf(row);
  if (q <= 0) return '未知';
  return kFeatherQualityNames[(q - 1).clamp(
    0,
    kFeatherQualityNames.length - 1,
  )];
}

/// 自动分解的品质上限：1~4 = 普通 / 优秀 / 精良 / 史诗（紫）。
///
/// 与官方可分解标记一致：`Feather.isResolve == 1` 只在品质 1~4，
/// 5（传说）/ 6（神器）不可分解。
const int kFeatherAutoDiscardMaxQuality = 4;

/// 背包羽毛里该自动分解的 entityId（品质 ≤ [maxQuality]、未锁定）。
///
/// 品质读不出（配置行缺失 / quality<=0）→ 不猜、不分解。
List<String> lowFeatherEntityIds(
  Object? bucket,
  Object? featherTable, {
  int maxQuality = kFeatherAutoDiscardMaxQuality,
}) {
  final entries = bagEntriesOfBucket(bucket);
  if (entries == null) return const <String>[];
  final out = <String>[];
  for (final e in entries) {
    if (isLocked(e)) continue;
    final eid = '${e['entityId'] ?? ''}'.trim();
    if (eid.isEmpty) continue;
    final row = featherRowOf(featherTable, '${e['id'] ?? ''}');
    final q = featherQualityOf(row);
    if (q <= 0 || q > maxQuality) continue;
    out.add(eid);
  }
  out.sort();
  return out;
}

/// 某个词条在这根羽毛上，每个品质档实际能取到的数值区间。
///
/// 例：攻击范围 10~65、品质门槛 24/60/111/... →
/// `普通 10~23`、`优秀 24~59`、`精良 60~65`；超出羽毛上限的档位不返回。
typedef FeatherQualityBand = ({int tier, int min, int max});

List<FeatherQualityBand> featherQualityBandsOf(
  Object? row,
  String attr,
  Object? qualityColor,
) => washQualityBandsOf(row, attr, qualityColor);

/// `PowerAttribute` 表 id=1 的 12 属性系数；缺表 / 缺行 → 空表（不猜）。
///
/// domain 不 import 具体配置表，所以任务 / 界面都把这张表原样传进来。
Map<String, int> featherPowerCoefficientsOf(Object? powerTable) {
  if (powerTable is! Map) return const <String, int>{};
  final raw = powerTable['1'] ?? powerTable[1];
  if (raw is! Map) return const <String, int>{};
  return <String, int>{
    for (final a in kFeatherAttrs) a: asInt(raw[a], orElse: 0),
  };
}

/// 某个词条在它能达到的最高品质档上的战力（用于决定洗练保留顺序）。
class FeatherPowerEntry {
  const FeatherPowerEntry({
    required this.attr,
    required this.tier,
    required this.min,
    required this.max,
    required this.power,
  });

  final String attr;

  /// 能达到的最高品质档（0 普通 … 6 上古）。
  final int tier;

  /// 这一档的最低值（含）。
  final int min;

  /// 这个词条在这根羽毛上的最大值（= 最高可达值）。
  final int max;

  /// 最高可达值 × `PowerAttribute` 系数。
  final int power;

  /// 这一档的显示名。
  String get tierName => qualityTierName(tier);
}

/// 一根羽毛 12 个词条按「最高档战力」从高到低排序。
///
/// 算法（用户 2026-11-10 定）：
/// * 最高可达值 = `Feather` 表普通范围（**不用 `_VIP`**）的最大值；
/// * tier = 用 `QualityColor` 门槛算出的最高可达档（`featherQualityBandsOf` 最后一段）；
/// * 战力 = 最高可达值 × `PowerAttribute` id=1 的系数；
/// * 战力相同按 [kFeatherPowerTieOrder] 固定顺序。
///
/// 雪鸟之羽（品质 1）按当前配置表算出来就是回魔 360 > 暴/幸/闪 318 > 攻 312 > 回血 180，
/// 这是算法结果，不是写死的顺序。缺范围 / 缺门槛的词条不参与排序。
List<FeatherPowerEntry> featherPowerRankingOf({
  required Object? row,
  required Object? qualityColor,
  required Map<String, int> coefficients,
}) {
  final out = <FeatherPowerEntry>[];
  final ranges = featherRangesOf(row);
  for (final attr in kFeatherAttrs) {
    final range = ranges[attr];
    if (range == null) continue;
    final bands = featherQualityBandsOf(row, attr, qualityColor);
    if (bands.isEmpty) continue;
    final top = bands.last;
    out.add(
      FeatherPowerEntry(
        attr: attr,
        tier: top.tier,
        min: top.min,
        max: range.max,
        power: range.max * (coefficients[attr] ?? 0),
      ),
    );
  }
  int tie(String attr) => kFeatherPowerTieOrder.indexOf(attr);
  out.sort((a, b) {
    final byPower = b.power.compareTo(a.power);
    if (byPower != 0) return byPower;
    return tie(a.attr).compareTo(tie(b.attr));
  });
  return out;
}

/// 全自动洗练的目标词条（只取「攻/暴/幸/闪 + 回血/回魔」六类）。
///
/// 六类内部**按战力从高到低**排，不再写死「攻爆幸闪在前」：
/// 雪鸟之羽（品质 1）会自然排成「回魔 > 暴/幸/闪 > 攻 > 回血」，
/// 品质 2~6 则排成「攻/暴/幸/闪 > 回血/回魔」。前 4 个作为第一阶段，
/// 后 2 个作为第二阶段。
List<FeatherPowerEntry> featherAutoTargetsOf({
  required Object? row,
  required Object? qualityColor,
  required Map<String, int> coefficients,
}) {
  final ranking = featherPowerRankingOf(
    row: row,
    qualityColor: qualityColor,
    coefficients: coefficients,
  );
  final allow = <String>{
    ...kFeatherAutoPhase1Attrs,
    ...kFeatherAutoPhase2Attrs,
  };
  return <FeatherPowerEntry>[
    for (final e in ranking)
      if (allow.contains(e.attr)) e,
  ];
}

String qualityTierName(int? tier) {
  if (tier == null) return '—';
  if (tier < 0 || tier >= kFeatherQualityNames.length) return '—';
  return kFeatherQualityNames[tier];
}

/// 今日免费洗练额度 + VIP 是否能保留原属性。
class FeatherFreeStatus {
  const FeatherFreeStatus({
    required this.total,
    required this.used,
    required this.left,
    required this.canKeep,
    required this.known,
  });

  final int total;
  final int used;
  final int left;

  /// `VIP.isFeatherResetKeep == 1`（VIP8 起）：免费洗练可以保留原属性。
  final bool canKeep;

  /// VIP 行 / 每日计数是否读得到。
  final bool known;

  static const unknown = FeatherFreeStatus(
    total: 0,
    used: 0,
    left: 0,
    canKeep: false,
    known: false,
  );
}

/// 从 VIP 表 + `everyDaySetting` 算今日免费额度。
///
/// [vipTable] = `ctx.tables('VIP')`；[everyDay] = `ctx.everyDay`。
FeatherFreeStatus featherFreeStatusOf({
  required int vipLevel,
  required Object? everyDay,
  required Object? vipTable,
}) {
  final row = _vipRowOf(vipTable, vipLevel);
  if (row == null) return FeatherFreeStatus.unknown;
  final total = asInt(row['featherResetNum'], orElse: 0);
  final used = everyDay is Map
      ? asInt(everyDay['featherResetNum'], orElse: 0)
      : 0;
  return FeatherFreeStatus(
    total: total,
    used: used,
    left: (total - used).clamp(0, total),
    canKeep: asInt(row['isFeatherResetKeep'], orElse: 0) == 1,
    known: true,
  );
}

Map<Object?, Object?>? _vipRowOf(Object? table, int level) {
  if (table is! Map) return null;
  final direct = table['$level'] ?? table[level];
  if (direct is Map) return direct.cast<Object?, Object?>();
  for (final v in table.values) {
    if (v is Map && asInt(v['id'], orElse: -1) == level) {
      return v.cast<Object?, Object?>();
    }
  }
  return null;
}

/// 羽毛的一条「保留条件」= 通用 [WashKeep]（同形状、同落盘格式）。
///
/// 羽毛 / 法宝 / 符魂都只做「词条 + 最小/最大」，没必要各存一份模型；
/// 旧名保留成别名，调用方不用改。
typedef FeatherKeep = WashKeep;

/// 一根羽毛的洗练配置 = 通用 [WashRule]（锁定 + 保留条件）。
///
/// 法宝 / 符魂专用字段在羽毛这里恒为默认值，读写时会被忽略（见 [FeatherWashConfig]）。
typedef FeatherRule = WashRule;

/// 羽毛洗练的整份配置（存进 `PlanStep.params['config']`）。
///
/// 比通用 [WashConfig] 多一个 `mode`（羽毛有「全自动」策略）。落盘形状与旧版一致：
/// 每条 rule 只写 `id / name / lock / keep`，不把法宝 / 符魂的专用字段带进来。
class FeatherWashConfig {
  const FeatherWashConfig({
    this.mode = FeatherWashMode.custom,
    this.priority = const <String>[],
    this.rules = const <String, WashRule>{},
  });

  /// `custom` = 老配置（按 priority/rules 洗）；`auto` = 全自动。
  final FeatherWashMode mode;

  final List<String> priority;
  final Map<String, WashRule> rules;

  static const empty = FeatherWashConfig();

  FeatherWashConfig copyWith({
    FeatherWashMode? mode,
    List<String>? priority,
    Map<String, WashRule>? rules,
  }) => FeatherWashConfig(
    mode: mode ?? this.mode,
    priority: priority ?? this.priority,
    rules: rules ?? this.rules,
  );

  FeatherWashConfig withRule(String entityId, WashRule rule) =>
      copyWith(rules: <String, WashRule>{...rules, entityId: rule});

  FeatherWashConfig withoutRule(String entityId) {
    final next = <String, WashRule>{...rules}..remove(entityId);
    return copyWith(
      priority: <String>[
        for (final e in priority)
          if (e != entityId) e,
      ],
      rules: next,
    );
  }

  WashRule? ruleOf(String entityId) => rules[entityId];

  Map<String, Object?> toJson() => <String, Object?>{
    'v': 1,
    'mode': mode.name,
    'priority': priority,
    'rules': <String, Object?>{
      for (final e in rules.entries)
        e.key: <String, Object?>{
          'id': e.value.id,
          'name': e.value.name,
          'lock': e.value.lock,
          'keep': <Object?>[for (final k in e.value.keep) k.toJson()],
        },
    },
  };

  static FeatherWashConfig fromJson(Object? raw) {
    if (raw is! Map) return empty;
    final mode = '${raw['mode'] ?? ''}' == FeatherWashMode.auto.name
        ? FeatherWashMode.auto
        : FeatherWashMode.custom;
    final priority = <String>[
      for (final v
          in (raw['priority'] is List
              ? raw['priority'] as List
              : const <Object?>[]))
        if ('$v'.isNotEmpty) '$v',
    ];
    final rules = <String, WashRule>{};
    final rawRules = raw['rules'];
    if (rawRules is Map) {
      for (final e in rawRules.entries) {
        final rule = _readFeatherRule(e.value);
        if (rule != null) rules['${e.key}'] = rule;
      }
    }
    return FeatherWashConfig(mode: mode, priority: priority, rules: rules);
  }

  /// 读一条 rule，并**只保留 12 种羽毛词条**（旧行为：脏词条直接丢掉）。
  static WashRule? _readFeatherRule(Object? raw) {
    final r = WashRule.fromJson(raw);
    if (r == null) return null;
    return WashRule(
      id: r.id,
      name: r.name,
      lock: <String>[
        for (final a in r.lock)
          if (kFeatherAttrs.contains(a)) a,
      ],
      keep: <WashKeep>[
        for (final k in r.keep)
          if (kFeatherAttrs.contains(k.attr)) k,
      ],
    );
  }
}

/// 单条保留条件是否满足（该词条当前存在才算）。
bool featherKeepMeets(OwnedFeather feather, WashKeep keep) =>
    washKeepMeets(feather.attrs, keep);

/// 新结果是否满足**全部**保留条件。
bool featherMeets(OwnedFeather feather, WashRule rule) =>
    washMeets(feather.attrs, rule);

/// 这根羽毛的词条是否已经**全部锁住**（手动 + 自动都算）。
bool featherLockedAll(OwnedFeather feather, WashRule rule) =>
    washLockedAll(feather.attrs, rule);

/// 把「当前已经满足的保留条件」转成 lock，并从保留条件里删掉。
///
/// 这是多目标洗练的核心状态机：目标出现一条 → 锁住 → 不再洗它。
/// 如果保留条件已经清空，或所有词条都锁住了，就把剩余槽位也锁上并清空条件：
/// 「一根羽毛的词条全部锁住 = 洗好了」。
WashRule absorbFeatherMet(OwnedFeather feather, WashRule rule) =>
    absorbWashMet(feather.attrs, rule);

bool featherRuleEquals(WashRule a, WashRule b) => washRuleEquals(a, b);

/// 配置是否**永远不可能达标**；返回第一句人话原因，null = 没问题。
///
/// 只校验“数学上不可能”的部分，不评判用户想洗什么：
/// * 全部词条都锁住 = 完成态（不再要求至少留 1 条）；
/// * 未全锁时，锁定的词条当前值必须已经在保留范围内（否则它永远不变）；
/// * 每个范围必须和该羽毛该词条的普通范围有交集。
///
/// 多条保留条件**不按词条槽位数拦截**：洗练策略是「目标词条出现一条就自动
/// 锁住，再洗其余词条」；即使一根羽毛只有 1 个槽位、却预留了 2 个目标，
/// 也允许保存，运行时锁满槽位就停，不提前报配置错误。
String? featherRuleProblem(
  OwnedFeather feather,
  FeatherRule rule,
  Object? featherTable,
) {
  final row = featherRowOf(featherTable, feather.id);
  if (row == null) return '缺少这根羽毛的配置';
  // 全部词条都锁住 = 已经洗好；此时没有可洗槽位，也没有“必须留 1 条”的说法。
  if (featherLockedAll(feather, rule)) return null;
  if (rule.keep.isEmpty) return '请添加至少一条保留条件';

  final rowAttrNum = featherAttributeNumOf(row);
  final attrNum = rowAttrNum > 0 ? rowAttrNum : feather.attrs.length;
  final effectiveLock = <String>{
    for (final a in rule.lock)
      if (feather.attrs.containsKey(a)) a,
  };
  if (effectiveLock.length > attrNum - 1) {
    return '锁定词条太多，至少要留 1 条参与洗练';
  }

  final ranges = featherRangesOf(row);
  final seen = <String>{};
  for (final k in rule.keep) {
    if (!kFeatherAttrs.contains(k.attr)) return '有未知词条';
    if (!seen.add(k.attr)) return '同一词条只能有一条保留条件';
    if (k.min > k.max) {
      return '「${featherAttrName(k.attr)}」的最小值不能大于最大值';
    }
    final r = ranges[k.attr];
    if (r == null) return '缺少「${featherAttrName(k.attr)}」的范围';
    if (k.min > r.max || k.max < r.min) {
      return '「${featherAttrName(k.attr)}」的范围永远达不到';
    }
    if (effectiveLock.contains(k.attr)) {
      final v = feather.attrValue(k.attr);
      if (v < k.min || v > k.max) {
        return '锁定的「${featherAttrName(k.attr)}」当前值不在保留范围内';
      }
    }
  }
  return null;
}
