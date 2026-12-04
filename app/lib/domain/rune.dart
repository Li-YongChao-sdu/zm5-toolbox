/// 符魂（法宝上镶嵌的灵符）的客户端模型。
///
/// 官方依据：
/// * 法宝挂在 `p1/p2.equipments.amulet` 与 `bag.magicWeapon`
///   （`BagModelManager.as:113` 读 `bag.magicWeapon`）。
/// * 法宝的 `inlay` 是 `{孔位: 条目}`；灵符条目带 `type: "rune"`、
///   `entityId`（实例 id）、`id`（`Rune` 配置 id）与 `part`（孔位）
///   （`ItemVo.buildFromObject`，`ItemVo.as:252-276`）。
/// * 洗练面板只列**已镶嵌**的灵符：`RuneWashView.updateInlay` 遍历
///   `magicItemVo.inlayInfo`（`RuneWashView.as`）。
/// * 洗练回包给候选 `newAttr`、确认回包给 `rune`，两者都是**一整条灵符**
///   （`MagicWeaponProxy.washRuneBack` / `washRuneSureBack`）。
///
/// 这里只放纯 Dart（不依赖 Flutter）：任务、可执行性规则、配置界面共用。
library;

import '../core/util.dart';
import 'feather.dart';
import 'wash.dart';

/// 一根已经镶嵌在法宝上的灵符。
class OwnedRune {
  const OwnedRune({
    required this.entityId,
    required this.id,
    required this.name,
    required this.attrs,
    required this.magicEntityId,
    required this.magicName,
    required this.pos,
    required this.slotLabel,
    this.lock = const <String>[],
  });

  /// 服务器分配的实例 id（洗练请求体的 `entityId`）。
  final String entityId;

  /// `Rune` 配置 id（表键）。
  final String id;

  final String name;

  /// 当前词条：属性名 → 数值（只含 > 0 的）。
  final Map<String, int> attrs;

  /// 所在法宝的稳定标识（`p1:<entityId>` / `p2:<entityId>` / `bag:<entityId>`）。
  final String magicEntityId;

  /// 所在法宝显示名（左侧 tab 用）。
  final String magicName;

  /// 法宝上的孔位（`part`）。
  final int pos;

  /// 只写孔位：`第1孔`（左栏已按法宝分 tab，不重复法宝名）。
  final String slotLabel;

  /// 锁定词条。**符魂洗练不支持锁定**（请求体没有 `lock`），这里只做存档兼容。
  final List<String> lock;

  int attrValue(String attr) => attrs[attr] ?? 0;
}

/// 从整档 `info` 解析**所有已镶嵌**的灵符。
///
/// 法宝来源：`p1/p2.equipments.amulet` + `bag.magicWeapon`（Map / List 都兼容）。
/// [known] = false 表示存档里法宝的 `inlay` 形状认不出（不要据此报「没有灵符」）。
({List<OwnedRune> runes, bool known}) runesOf(Object? info) {
  if (info is! Map) {
    return (runes: const <OwnedRune>[], known: false);
  }
  final out = <String, OwnedRune>{};
  var badShape = false;

  var magicIndex = 0;
  void collect(Map magic, {required String prefix, required int index}) {
    final key = _magicKeyOf(prefix, magic, index);
    final name = _magicNameOf(magic);
    final entries = _runeEntries(magic);
    if (entries == null) {
      badShape = true;
      return;
    }
    for (final e in entries) {
      final fallback = OwnedRune(
        entityId: '',
        id: '',
        name: '',
        attrs: const <String, int>{},
        magicEntityId: key,
        magicName: name,
        pos: e.pos,
        slotLabel: e.pos < 0 ? '未镶嵌' : '第${e.pos + 1}孔',
      );
      final rune = runeFromNode(e.node, fallback: fallback);
      if (rune == null) continue;
      out.putIfAbsent(rune.entityId, () => rune);
    }
  }

  for (final roleKey in const <String>['p1', 'p2']) {
    final role = info[roleKey];
    if (role is! Map) continue;
    final equipments = role['equipments'];
    if (equipments is! Map) continue;
    final amulet = equipments['amulet'];
    if (amulet is! Map) {
      magicIndex++;
      continue;
    }
    collect(
      amulet.cast<Object?, Object?>(),
      prefix: roleKey,
      index: magicIndex,
    );
    magicIndex++;
  }

  final bag = info['bag'];
  if (bag is Map && bag.containsKey('magicWeapon')) {
    final items = _magicItemsInBucket(bag['magicWeapon']);
    if (items == null) {
      badShape = true;
    } else {
      for (final magic in items) {
        collect(magic, prefix: 'bag', index: magicIndex);
        magicIndex++;
      }
    }
  }

  // 顺序沿用「p1 → p2 → 背包」和 inlay 孔位顺序（与官方面板一致），不重排。
  return (runes: out.values.toList(growable: false), known: !badShape);
}

String _magicKeyOf(String prefix, Map magic, int index) {
  final eid = '${magic['entityId'] ?? ''}'.trim();
  return '$prefix:${eid.isNotEmpty ? eid : index}';
}

String _magicNameOf(Map magic) {
  final name = '${magic['name'] ?? ''}'.trim();
  if (name.isNotEmpty) return name;
  final id = '${magic['id'] ?? ''}'.trim();
  return id.isNotEmpty ? '法宝 $id' : '法宝';
}

typedef _RuneEntry = ({Map<Object?, Object?> node, int pos});

/// 法宝 `inlay` 里的灵符条目。
///
/// `inlay` 是 `{孔位: 条目}`（Map）或条目数组（List）。其它镶嵌（int / 别的
/// `type`）跳过。返回 null = 形状认不出；空列表 = 认得出但没有灵符。
List<_RuneEntry>? _runeEntries(Map<Object?, Object?> magic) {
  final raw = magic['inlay'];
  if (raw == null) return const <_RuneEntry>[];
  final out = <_RuneEntry>[];
  if (raw is Map) {
    var i = 0;
    for (final e in raw.entries) {
      final value = e.value;
      if (value is Map) {
        final node = value.cast<Object?, Object?>();
        final pos = int.tryParse('${e.key}') ?? asInt(node['part'], orElse: i);
        if (_isRuneNode(node)) out.add((node: node, pos: pos));
      } else if (value is! num) {
        return null; // 正常只有灵符 Map / 其它镶嵌 int
      }
      i++;
    }
    return out;
  }
  if (raw is List) {
    for (var i = 0; i < raw.length; i++) {
      final value = raw[i];
      if (value is! Map) return null;
      final node = value.cast<Object?, Object?>();
      final pos = asInt(node['part'], orElse: i);
      if (_isRuneNode(node)) out.add((node: node, pos: pos));
    }
    return out;
  }
  return null;
}

bool _isRuneNode(Map<Object?, Object?> node) =>
    '${node['type'] ?? ''}' == 'rune';

/// 存档里的法宝条目（保留原 Map 引用，供写回用）。
Iterable<Map<Object?, Object?>> _magicItemsOf(Map info) sync* {
  for (final roleKey in const <String>['p1', 'p2']) {
    final role = info[roleKey];
    if (role is! Map) continue;
    final equipments = role['equipments'];
    if (equipments is! Map) continue;
    final amulet = equipments['amulet'];
    if (amulet is Map) yield amulet.cast<Object?, Object?>();
  }
  final bag = info['bag'];
  if (bag is Map) {
    final items = _magicItemsInBucket(bag['magicWeapon']);
    if (items != null) yield* items;
  }
}

List<Map<Object?, Object?>>? _magicItemsInBucket(Object? bucket) {
  if (bucket == null) return const <Map<Object?, Object?>>[];
  final out = <Map<Object?, Object?>>[];
  if (bucket is Map) {
    for (final v in bucket.values) {
      if (v is! Map) return null;
      out.add(v.cast<Object?, Object?>());
    }
    return out;
  }
  if (bucket is List) {
    for (final v in bucket) {
      if (v is! Map) return null;
      out.add(v.cast<Object?, Object?>());
    }
    return out;
  }
  return null;
}

/// 一个灵符节点 → [OwnedRune]；缺 entityId 或 id → null。
///
/// [fallback] 提供孔位 / 法宝标识 / 名字（洗练回包里的 `newAttr` 可能没有
/// `part`，此时沿用原孔位）。
OwnedRune? runeFromNode(Object? node, {OwnedRune? fallback}) {
  if (node is! Map) return null;
  final type = '${node['type'] ?? ''}';
  if (type.isNotEmpty && type != 'rune') return null;
  final entityId = '${node['entityId'] ?? ''}'.trim();
  final id = '${node['id'] ?? ''}'.trim();
  if (entityId.isEmpty || id.isEmpty) return null;
  final attrs = <String, int>{};
  for (final a in kFeatherAttrs) {
    final v = asInt(node[a], orElse: 0);
    if (v > 0) attrs[a] = v;
  }
  final pos = node.containsKey('part')
      ? asInt(node['part'], orElse: fallback?.pos ?? -1)
      : (fallback?.pos ?? -1);
  final name = '${node['name'] ?? ''}'.trim();
  return OwnedRune(
    entityId: entityId,
    id: id,
    name: name.isNotEmpty ? name : (fallback?.name ?? ''),
    attrs: attrs,
    magicEntityId: fallback?.magicEntityId ?? '',
    magicName: fallback?.magicName ?? '',
    pos: pos,
    slotLabel: pos < 0 ? '未镶嵌' : '第${pos + 1}孔',
    lock: fallback?.lock ?? const <String>[],
  );
}

/// `Rune` 表查行（与通用洗练表同一套键 / 行 id 兼容规则）。
Map<Object?, Object?>? runeRowOf(Object? table, String id) =>
    washRowOf(table, id);

/// 读符魂洗练配置的**唯一入口**：旧配置（只有 `keep` 区间）迁成**单条条件**
/// （取第一条保留条件当「词条 > N」，`keep` 清空）后再返回。
///
/// 为什么在这里迁而不在 `WashRule.fromJson`：`keep` 阵法洗练也在用，通用
/// `fromJson` 分不出这条配置是符魂还是阵法的 —— 只有符魂自己的读取入口
/// 知道该迁（用户 2026-10-22 拍板改单条条件）。
WashConfig runeWashConfigOf(Object? raw) {
  final cfg = WashConfig.fromJson(raw);
  if (cfg.rules.isEmpty) return cfg;
  final rules = <String, WashRule>{};
  var changed = false;
  for (final e in cfg.rules.entries) {
    final r = e.value;
    if (r.runeAttr.isEmpty && r.keep.isNotEmpty) {
      final first = r.keep.first;
      rules[e.key] = r.copyWith(
        runeAttr: first.attr,
        runeMin: first.min,
        keep: const <WashKeep>[],
      );
      changed = true;
    } else {
      rules[e.key] = r;
    }
  }
  return changed ? cfg.copyWith(rules: rules) : cfg;
}

/// 单条条件是否满足：该词条**存在且严格大于** `runeMin`。
///
/// 没配条件（`runeAttr` 为空）→ 不达标（不能当成「无条件满足」）。
bool runeKeepMeets(Map<String, int> attrs, WashRule rule) {
  if (rule.runeAttr.isEmpty) return false;
  final v = attrs[rule.runeAttr];
  return v != null && v > rule.runeMin;
}

/// 单条条件的人话校验；null = 可以保存。
///
/// 只校验「数学上不可能」的部分：词条要有范围、门槛必须小于范围上限
/// （严格大于，等于上限也永远洗不出来）。
String? runeRuleProblem({
  required WashRule rule,
  required Map<String, ({int min, int max})> ranges,
}) {
  if (rule.runeAttr.isEmpty) return '请设置一条达标条件';
  if (!kFeatherAttrs.contains(rule.runeAttr) && !ranges.containsKey(rule.runeAttr)) {
    return '有未知词条';
  }
  final r = ranges[rule.runeAttr];
  if (r == null) return '缺少「${featherAttrName(rule.runeAttr)}」的范围';
  if (rule.runeMin >= r.max) {
    return '「${featherAttrName(rule.runeAttr)}」的范围永远达不到';
  }
  return null;
}

/// 这根灵符**可能出现**的词条：配置 `attributes`（`"hit;dodge"`）优先，
/// 再补当前词条里已有的；顺序按官方 12 种词条。
List<String> runeAttrKeysOf(Object? row, Map<String, int> currentAttrs) {
  final keys = <String>{};
  if (row is Map) {
    final raw = '${row['attributes'] ?? ''}';
    for (final part in raw.split(';')) {
      final a = part.trim();
      if (kFeatherAttrs.contains(a)) keys.add(a);
    }
  }
  for (final a in currentAttrs.keys) {
    if (kFeatherAttrs.contains(a)) keys.add(a);
  }
  return <String>[
    for (final a in kFeatherAttrs)
      if (keys.contains(a)) a,
  ];
}

/// 写回一条灵符：法宝 `inlay`（Map / List）+ 背包 `bag.rune`。
///
/// 与官方 `RuneWashView.updateNewItem` 同语义：按 `entityId` 找到条目不挪位置，
/// 回包没带的旧词条必须删掉（否则旧属性会残留），`part` 保留。返回是否有改动。
bool applyRuneUpdate(Map<String, Object?> info, Object? node) {
  if (node is! Map) return false;
  final entityId = '${node['entityId'] ?? ''}'.trim();
  if (entityId.isEmpty) return false;
  final patch = Map<String, Object?>.from(node);
  if (patch.isEmpty) return false;
  var changed = false;

  for (final magic in _magicItemsOf(info)) {
    final raw = magic['inlay'];
    if (raw is Map) {
      for (final e in raw.entries) {
        final value = e.value;
        if (value is! Map) continue;
        final cur = value.cast<Object?, Object?>();
        final match =
            '${cur['entityId'] ?? ''}' == entityId ||
            ('${cur['entityId'] ?? ''}'.isEmpty &&
                int.tryParse('${e.key}') == asInt(patch['part'], orElse: -1));
        if (!match) continue;
        _applyRuneNode(cur, patch);
        changed = true;
      }
    } else if (raw is List) {
      for (final value in raw) {
        if (value is! Map) continue;
        final cur = value.cast<Object?, Object?>();
        final match =
            '${cur['entityId'] ?? ''}' == entityId ||
            ('${cur['entityId'] ?? ''}'.isEmpty &&
                asInt(cur['part'], orElse: -1) ==
                    asInt(patch['part'], orElse: -2));
        if (!match) continue;
        _applyRuneNode(cur, patch);
        changed = true;
      }
    }
  }

  final bag = info['bag'];
  if (bag is Map) {
    final runeBag = bag['rune'];
    for (final cur in _rawEntriesOf(runeBag)) {
      if ('${cur['entityId'] ?? ''}' != entityId) continue;
      _applyRuneNode(cur, patch);
      changed = true;
    }
  }
  return changed;
}

/// 背包桶里的原 Map 引用（`bag.rune` 是 `Map<id, Map>` 或 `List<Map>`）。
Iterable<Map<Object?, Object?>> _rawEntriesOf(Object? bucket) sync* {
  if (bucket is Map) {
    for (final v in bucket.values) {
      if (v is Map) yield v.cast<Object?, Object?>();
    }
  } else if (bucket is List) {
    for (final v in bucket) {
      if (v is Map) yield v.cast<Object?, Object?>();
    }
  }
}

/// 合并一条灵符；回包没带的旧词条要删掉，`part` 保留。
void _applyRuneNode(Map<Object?, Object?> cur, Map<String, Object?> patch) {
  final hadPart = cur.containsKey('part');
  final part = cur['part'];
  for (final a in kFeatherAttrs) {
    if (!patch.containsKey(a)) cur.remove(a);
  }
  cur.addAll(patch);
  if (hadPart && !patch.containsKey('part')) cur['part'] = part;
}

/// 当前存档里某个 `entityId` 的灵符节点（先找法宝镶嵌，再找背包灵符）。
Map<Object?, Object?>? runeNodeOf(Object? info, String entityId) {
  if (info is! Map || entityId.isEmpty) return null;
  for (final magic in _magicItemsOf(info.cast<Object?, Object?>())) {
    final raw = magic['inlay'];
    if (raw is Map) {
      for (final v in raw.values) {
        if (v is Map && '${v['entityId'] ?? ''}' == entityId) {
          return v.cast<Object?, Object?>();
        }
      }
    } else if (raw is List) {
      for (final v in raw) {
        if (v is Map && '${v['entityId'] ?? ''}' == entityId) {
          return v.cast<Object?, Object?>();
        }
      }
    }
  }
  final bag = info['bag'];
  if (bag is Map) {
    for (final cur in _rawEntriesOf(bag['rune'])) {
      if ('${cur['entityId'] ?? ''}' == entityId) return cur;
    }
  }
  return null;
}
