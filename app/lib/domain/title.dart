/// 称号配置的**纯解析**（表 + 存档 → 现状视图）。
///
/// 从 `tasks/title_max_power.dart` 下沉到 domain（2026-11-07 称号拆分）：
/// 「称号进阶 / 称号装备」的配置对话框（ui/）也要用它列称号，
/// 而 A7 禁止 ui/ import tasks/ —— 解析层放 domain，任务与对话框共用一份口径。
///
/// 官方依据：
/// * `TitleOpen` 表：系列（series）内每档一行，`originalId` 指首档、
///   `nextTitleId` 指下一档、`openType/openSubType/openCount` 是解锁条件；
/// * 行内 id（新版 7000xxxx）→ 行 key（稳定 1400xxxx）：服务端
///   `activeTitle` 认稳定的行 key（`TitleProxy.as:140-143`）。
library;

import '../core/util.dart';
import 'bag.dart';
import 'mechanics/stove_catalog.dart' show kNoLimit, StoveCatalog;

/// 一个称号系列的运行时视图：每个系列只暴露**当前阶段**那一档。
class TitleSeriesOption {
  const TitleSeriesOption({
    required this.series,
    required this.name,
    required this.currentId,
    required this.step,
    required this.owned,
  });

  /// 系列号（作为选项存储值）。
  final int series;

  final String name;

  /// 当前阶段档的 TitleOpen 行 key（未解锁时 = 系列首档）。
  final int currentId;

  /// 当前阶段序号（1 起；未解锁 = 0）。
  final int step;

  /// 是否已拥有该系列某档。
  final bool owned;

  String get label => '$name · $step阶';
}

/// 解析全部称号系列：TitleOpen 按系列分组、结合称号背包给当前阶段。
///
/// 入参 [titleOpenTable] = TitleOpen 表，[bagTitles] = 存档 `bag.title`（背包里的称号）；
/// [wornTitleIds] = 已穿戴在角色 `p1/p2.equipments.title` 的称号行 key —— 穿戴中的称号
/// 不在 bag.title，若不并入会被误判为「未拥有」，重复激活首档被服务端拒绝。
List<TitleSeriesOption> titleSeriesOptions(
  Object? titleOpenTable,
  Map<String, Object?> bagTitles, {
  Set<int> wornTitleIds = const <int>{},
}) {
  if (titleOpenTable is! Map) return const <TitleSeriesOption>[];

  // 行内 id（新版 7000xxxx）→ 行 key（稳定 1400xxxx）。
  // 表内 originalId / nextTitleId 都是行内 id，需要靠它转回行 key；
  // 而存档 bag.title 节点的 id 与服务端 activeTitle 都用稳定行 key。
  final configIdToRowKey = <int, int>{};
  final groups = <int, List<Map<String, Object?>>>{};
  for (final entry in titleOpenTable.entries) {
    if (entry.value is! Map) continue;
    final row = (entry.value as Map).cast<String, Object?>();
    configIdToRowKey[asInt(row['id'])] = asInt(entry.key);
    groups.putIfAbsent(asInt(row['series']), () => <Map<String, Object?>>[]).add(row);
  }

  // 已拥有称号的行 key：背包里的 + 已穿戴在角色身上的（穿戴中的不在 bag.title）。
  final ownedRowKeys = <int>{...wornTitleIds};
  for (final raw in bagTitles.values) {
    if (raw is Map) {
      ownedRowKeys.add(asInt(raw.cast<String, Object?>()['id']));
    }
  }

  final out = <TitleSeriesOption>[];
  for (final entry in groups.entries) {
    final steps = entry.value
      ..sort((a, b) => asInt(a['id']).compareTo(asInt(b['id'])));
    final first = steps.first;
    final firstRowKey = configIdToRowKey[asInt(first['id'])] ?? asInt(first['id']);

    // 找该系列当前拥有的那档（按行 key 匹配）。
    int? ownedRowKey;
    int? ownedIdx;
    for (var i = 0; i < steps.length; i++) {
      final rowKey = configIdToRowKey[asInt(steps[i]['id'])];
      if (rowKey != null && ownedRowKeys.contains(rowKey)) {
        ownedRowKey = rowKey;
        ownedIdx = i;
      }
    }

    if (ownedRowKey != null) {
      out.add(TitleSeriesOption(
        series: entry.key,
        name: '${first['name'] ?? ''}',
        currentId: ownedRowKey,
        step: ownedIdx! + 1,
        owned: true,
      ));
    } else {
      // 未拥有：首档行 key（originalId 指向首档，映射成行 key；兜底首行）。
      final origConfigId = asInt(first['originalId'], orElse: asInt(first['id']));
      final origRowKey = configIdToRowKey[origConfigId] ?? firstRowKey;
      out.add(TitleSeriesOption(
        series: entry.key,
        name: '${first['name'] ?? ''}',
        currentId: origRowKey,
        step: 0,
        owned: false,
      ));
    }
  }

  out.sort((a, b) => a.series.compareTo(b.series));
  return List<TitleSeriesOption>.unmodifiable(out);
}

/// 官方 `TitleProxy.checkIsUpdate` 同构：某档称号的解锁条件当前是否满足。
bool titleOpenConditionMet(
  Map<String, Object?> info,
  Map<String, Object?> openRow, {
  required int vipLevel,
  int? Function(String itemId)? bagCount,
}) {
  final openType = '${openRow['openType'] ?? ''}';
  final subType = asInt(openRow['openSubType']);
  switch (openType) {
    case 'dungeonId':
      return StoveCatalog.isDungeonCleared(info, subType);
    case 'itemId':
      final need = asInt(openRow['openCount']);
      final have = bagCount?.call('$subType') ?? 0;
      return have >= need;
    case 'vip':
      return vipLevel >= subType;
    default:
      return false;
  }
}

/// 存档 / 表节点收成 Map；认不出 → 空。
Map<String, Object?> titleMapOf(Object? v) =>
    v is Map ? v.cast<String, Object?>() : const <String, Object?>{};

/// 配置 `id`（新版 7000xxxx）→ 表行 key（稳定的 1400xxxx）映射。
///
/// 服务端 `activeTitle` 认的是稳定的行 key：旧版配置的 `id` 字段本就等于行 key
/// （1400xxxx），后来客户端把 `id`/`originalId`/`nextTitleId` 改成了新的 7000xxxx，
/// 但服务端协议仍按 1400xxxx 查找，直接发新 id 会被回「称号不存在」。
Map<int, int> titleProtocolIdByConfigId(Object? titleOpenTable) {
  final map = <int, int>{};
  if (titleOpenTable is! Map) return map;
  titleOpenTable.forEach((key, raw) {
    if (raw is Map) {
      final row = raw.cast<String, Object?>();
      map[asInt(row['id'])] = asInt(key);
    }
  });
  return map;
}

/// 一个当前可进阶（含未拥有可激活）的称号系列。
class TitleAdvanceable {
  const TitleAdvanceable({
    required this.series,
    required this.name,
    required this.currentStep,
    required this.targetStep,
  });

  final int series;
  final String name;

  /// 当前所处阶数（0 = 未拥有、可激活首档）。
  final int currentStep;

  /// 按当前条件连续进阶，最终能到达的阶数（> [currentStep] 才算可进阶）。
  final int targetStep;
}

/// 纯读：列出当前存档下可连续进阶的称号系列，并算出能一路升到第几阶。
///
/// 口径与 run 里连续进阶一致：从当前档开始，逐档求下一档 →
/// [titleOpenConditionMet] 满足就推进，直到条件不满足或到顶。
List<TitleAdvanceable> titleAdvanceableOf(
  Map<String, Object?> info,
  Object? titleOpenTable, {
  required int vipLevel,
  int? Function(String itemId)? bagCount,
}) {
  if (titleOpenTable is! Map) return const <TitleAdvanceable>[];

  final wornTitleIds = <int>{};
  for (final pk in ['p1', 'p2']) {
    final role = info[pk];
    final equips = role is Map ? role['equipments'] : null;
    final t = equips is Map ? equips['title'] : null;
    if (t is Map && t['id'] != null) wornTitleIds.add(asInt(t['id']));
  }
  final options = titleSeriesOptions(
    titleOpenTable,
    titleMapOf(titleMapOf(info['bag'])['title']),
    wornTitleIds: wornTitleIds,
  );
  final rowKeyByConfigId = titleProtocolIdByConfigId(titleOpenTable);

  Map<String, Object?>? rowByRowKey(int rowKey) {
    final raw = titleOpenTable['$rowKey'];
    return raw is Map ? raw.cast<String, Object?>() : null;
  }

  final out = <TitleAdvanceable>[];
  for (final opt in options) {
    var step = opt.step;
    var currentRowKey = opt.currentId;

    // 逐档模拟：未拥有时首档候选就是 currentId；已拥有则读当前行的 nextTitleId。
    var candidateRowKey = opt.owned ? null : opt.currentId;
    while (true) {
      if (opt.owned || step > opt.step) {
        final curRow = rowByRowKey(currentRowKey);
        final nextConfigId = curRow == null
            ? kNoLimit
            : asInt(curRow['nextTitleId'], orElse: kNoLimit);
        if (isNoLimit(nextConfigId)) break;
        candidateRowKey = rowKeyByConfigId[nextConfigId] ?? nextConfigId;
      }
      final candidateRow = rowByRowKey(candidateRowKey!);
      if (candidateRow == null) break;
      final met = titleOpenConditionMet(
        info,
        candidateRow,
        vipLevel: vipLevel,
        bagCount: bagCount,
      );
      if (!met) break;
      currentRowKey = candidateRowKey;
      step++;
    }

    if (step > opt.step) {
      out.add(
        TitleAdvanceable(
          series: opt.series,
          name: opt.name,
          currentStep: opt.step,
          targetStep: step,
        ),
      );
    }
  }
  return out;
}

/// 穿上称号的回包增量 —— 官方 `PutonItemCmd.backFunction` 的 `type == "title"` 情形
/// （`PutonItemCmd.as:109-117`）：
/// `removeItemByEntityId(equipEntityId)`（从**当前袋** `bag.title` 拿走）→
/// `equipments.addItem(itemVo)`（槽位 `part == "title"`）；旧称号
/// `removeItemByEntityId(oldEntityId)` 从在穿位摘下来 → `addItem` 回背包。
///
/// **为什么不复用 `applyPutOnEquip`**：那一支写死两件事 —— `bag.equip` 桶、条目必须
/// 自带 `part` 字段。称号两条都不满足（桶是 `bag.title`，槽位固定 `equipments.title`）
/// → 穿完直接 `return false`，镜像里称号**既没离开背包也没进在穿位**；下一次门槛
/// 就读到「一个称号都没有」，界面上反而显示「已完成·已穿戴」（2026-11-09 用户截图）。
///
/// 认不出来（没有 entityId / 桶里找不到节点）→ `false`（不猜，等跑后 entry 兜底）。
bool applyTitlePutOn(
  Map<String, Object?> info,
  Object? request,
  Object? response,
) {
  final req = request is Map ? request.cast<String, Object?>() : const <String, Object?>{};
  final resp = response is Map
      ? response.cast<String, Object?>()
      : const <String, Object?>{};
  // 路由是通用的 `putOnEquip`（翅膀 / 装备 / 称号共用），靠 `type` 分流。
  if ('${req['type'] ?? ''}' != 'title' && '${resp['type'] ?? ''}' != 'title') {
    return false;
  }
  final newEid = '${resp['equipEntityId'] ?? req['entityId'] ?? ''}';
  if (newEid.isEmpty) return false;

  final index = asInt(req['index'], orElse: 0);
  final role = info['p${index == 0 ? 1 : 2}'];
  if (role is! Map) return false;
  final equipments = role['equipments'];
  if (equipments is! Map) return false;
  final bag = info['bag'];
  if (bag is! Map) return false;

  // 新称号节点：回包带 `equip` 就以它为准（官方 petHorse 分支的写法），
  // 否则就地取背包里那条（官方背包分支不建新 vo，直接把袋里的拿出来）。
  Map<String, Object?>? node;
  final fromResp = resp['equip'];
  if (fromResp is Map) {
    node = Map<String, Object?>.from(fromResp.cast<Object?, Object?>());
  } else {
    for (final e
        in bagEntriesOfBucket(bag['title']) ?? const <Map<String, Object?>>[]) {
      if ('${e['entityId'] ?? ''}' == newEid) {
        node = e;
        break;
      }
    }
  }
  if (node == null) return false;

  // ① 从背包拿掉这条（谁穿上谁离开背包）。
  removeBagNodeByEntityId(bag['title'], newEid);

  // ② 换下来的旧称号回背包 —— 官方 `BagModelManager.addItem` 用的是**当前袋**
  //    （回包 `type` 已把 `currentBag` 设成 `card`/`title` 那只）。
  final oldEid = '${resp['oldEntityId'] ?? ''}';
  if (oldEid.isNotEmpty) {
    final cur = equipments['title'];
    if (cur is Map && '${cur['entityId'] ?? ''}' == oldEid) {
      final back = Map<String, Object?>.from(cur.cast<Object?, Object?>());
      equipments.remove('title');
      bag['title'] ??= <String, Object?>{};
      addBagNode(bag['title'], back);
    }
  }

  // ③ 穿上（槽位名就是 `title`，官方 `Equipment.addItem` 按 `part` 归档）。
  equipments['title'] = node;
  return true;
}

/// 存档里已拥有的称号行 key：背包 `bag.title` + 穿戴中的（p1/p2）。
Set<int> ownedTitleRowKeysOf(Map<String, Object?> info) {
  final worn = <int>{};
  for (final pk in ['p1', 'p2']) {
    final role = info[pk];
    final equips = role is Map ? role['equipments'] : null;
    final t = equips is Map ? equips['title'] : null;
    if (t is Map && t['id'] != null) worn.add(asInt(t['id']));
  }
  final out = <int>{...worn};
  for (final raw in titleMapOf(titleMapOf(info['bag'])['title']).values) {
    if (raw is Map) out.add(asInt(raw.cast<String, Object?>()['id']));
  }
  return out;
}
