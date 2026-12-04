/// 幻兽（`Fairy`）的客户端模型。
///
/// 官方依据：
/// * 背包里的幻兽在 `info.bag.fairy`（Map/List 两种形态），条目带
///   `entityId / id / level / exp / step`（真服存档；`FairyManager.fairys` 同源）。
/// * 已装备的幻兽**不在背包桶里**，在 `info.p1/p2.equipments.fairy`
///   （官方 `FairyManager.getAllActiveFairy`：先遍历背包，再把 p1/p2 身上的补进来）。
/// * 喂养回包带 `fairy` 节点，官方 `FairyManager.updateFairyItemVo(data.fairy)`
///   按 `entityId` 写回背包 / 装备条目。
///
/// 这里做成**纯 Dart**（不依赖 Flutter），任务、状态规则、背包页共用同一份解析。
library;

import '../core/util.dart';

/// 一只已拥有的幻兽（背包里或装备中）。
class OwnedFairy {
  const OwnedFairy({
    required this.entityId,
    required this.id,
    required this.level,
    required this.step,
    this.name = '',
    this.exp = 0,
    this.equipped = false,
  });

  /// 服务器分配的实例 id（喂养请求体的 `entityId`）。
  final String entityId;

  /// 配置 id（`Fairy` 表的本体 id；查名时配合 [step]）。
  final String id;

  /// 昵称 / 配置名（存档里可能没有；没有时由 UI 查配置表）。
  final String name;

  final int level;
  final int exp;

  /// 阶（官方 `Fairy` 表键是 `id_step`）。
  final int step;

  /// 是否正装备在角色身上（p1/p2）。
  final bool equipped;

  OwnedFairy copyWith({bool? equipped, String? name}) => OwnedFairy(
        entityId: entityId,
        id: id,
        name: name ?? this.name,
        level: level,
        exp: exp,
        step: step,
        equipped: equipped ?? this.equipped,
      );

  /// 转成背包条目形状（背包页的「幻兽」二级 tab 用；带 [equipped] 标记）。
  Map<String, Object?> toEntry() => <String, Object?>{
        'entityId': entityId,
        if (id.isNotEmpty) 'id': id,
        if (name.isNotEmpty) 'name': name,
        'level': level,
        'exp': exp,
        'step': step,
        if (equipped) 'equipped': true,
      };
}

/// 从整档 `info` 解析**全部已拥有**的幻兽：背包桶 + p1/p2 装备中的。
///
/// 同一 `entityId` 只留一条（装备中的优先，标 [OwnedFairy.equipped]）。
/// 读不到 / 形状认不出 → 空列表（不猜）。
List<OwnedFairy> ownedFairiesOf(Object? info) {
  if (info is! Map) return const <OwnedFairy>[];
  final out = <String, OwnedFairy>{};

  void add(Object? node, {required bool equipped}) {
    final f = _parse(node);
    if (f == null) return;
    final prev = out[f.entityId];
    if (prev == null) {
      out[f.entityId] = f.copyWith(equipped: equipped);
      return;
    }
    out[f.entityId] = prev.copyWith(
      equipped: prev.equipped || equipped,
      // 背包条目没有昵称、装备条目有时有：保留非空的那个。
      name: prev.name.isNotEmpty ? prev.name : f.name,
    );
  }

  final bag = info['bag'];
  final bucket = bag is Map ? bag['fairy'] : null;
  for (final node in _nodesOf(bucket)) {
    add(node, equipped: false);
  }

  for (final roleKey in const <String>['p1', 'p2']) {
    final role = info[roleKey];
    final equipments = role is Map ? role['equipments'] : null;
    final node = equipments is Map ? equipments['fairy'] : null;
    add(node, equipped: true);
  }

  final list = out.values.toList(growable: false)
    ..sort((a, b) {
      final byLevel = b.level.compareTo(a.level);
      if (byLevel != 0) return byLevel;
      final byId = a.id.compareTo(b.id);
      if (byId != 0) return byId;
      return a.entityId.compareTo(b.entityId);
    });
  return list;
}

/// 回包里的 `fairy` 节点 → 写回整档镜像：背包桶 + p1/p2 装备中的同 `entityId`。
///
/// 官方 `FairyManager.updateFairyItemVo(data.fairy)` 同一语义。返回是否有改动。
/// **只合并回包带来的键**（等级/经验等），不删原有字段。
bool applyFairyUpdate(Map<String, Object?> info, Object? node) {
  final f = _parse(node);
  if (f == null) return false;
  final patch =
      node is Map ? Map<String, Object?>.from(node) : <String, Object?>{};
  if (patch.isEmpty) return false;
  var changed = false;

  final bag = info['bag'];
  if (bag is Map) {
    final bucket = bag['fairy'];
    if (bucket is Map) {
      Object? key;
      for (final e in bucket.entries) {
        final v = e.value;
        if (v is Map && '${v['entityId'] ?? ''}' == f.entityId) {
          key = e.key;
          break;
        }
      }
      key ??= f.entityId;
      final cur = bucket[key];
      if (cur is Map) {
        cur.addAll(patch);
      } else {
        bucket[key] = patch;
      }
      changed = true;
    } else if (bucket is List) {
      Map<Object?, Object?>? hit;
      for (final e in bucket) {
        if (e is Map && '${e['entityId'] ?? ''}' == f.entityId) {
          hit = e;
          break;
        }
      }
      if (hit != null) {
        hit.addAll(patch);
        changed = true;
      } else {
        bucket.add(patch);
        changed = true;
      }
    } else if (bucket == null) {
      // 存档只有 bag 没有 fairy 桶：按官方袋子的 Map 形态补一条。
      bag['fairy'] = <String, Object?>{f.entityId: patch};
      changed = true;
    }
  }

  for (final roleKey in const <String>['p1', 'p2']) {
    final role = info[roleKey];
    final equipments = role is Map ? role['equipments'] : null;
    final cur = equipments is Map ? equipments['fairy'] : null;
    if (cur is Map && '${cur['entityId'] ?? ''}' == f.entityId) {
      cur.addAll(patch);
      changed = true;
    }
  }
  return changed;
}

/// 某个桶（`Map<key, Map>` / `List<Map>`）里的所有节点；认不出 → 空。
Iterable<Object?> _nodesOf(Object? bucket) {
  if (bucket is List) return bucket;
  if (bucket is Map) return bucket.values;
  return const <Object?>[];
}

OwnedFairy? _parse(Object? node) {
  if (node is! Map) return null;
  final entityId = '${node['entityId'] ?? ''}';
  if (entityId.isEmpty) return null;
  final level = asInt(node['level'], orElse: 1);
  return OwnedFairy(
    entityId: entityId,
    id: '${node['id'] ?? ''}',
    name: '${node['name'] ?? node['nickName'] ?? ''}',
    level: level > 0 ? level : 1,
    exp: asInt(node['exp']),
    step: asInt(node['step'], orElse: 1),
  );
}
