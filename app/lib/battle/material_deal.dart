/// 精英关卡「进阶材料处理」—— 识别要处理的小材料 + 通关后出售。
///
/// 材料口径（用户 2026-10-28 拍板，只分两类、不细分）：
/// * **部位材料**：`Prop.propType == 1006`（每阶段防具/头盔/武器 3 种）；
/// * **进阶材料**：`propType == 1002 / 1003 / 1004`（草、矿、布，不细分）。
/// 这四类 `propType` 的材料就是要处理的对象；强化石（`propType == 1005`）不动。
///
/// 出售走官方唯一的材料出售路由 `scene.itemHandler.sellObject`（body
/// `{count, type:"item", id:9位subType}`，同一种材料一条包带 count 全卖，
/// 见 `docs/mech/bag.md`）。材料没有能用的批量路由（装备批量是死代码、
/// 符文/羽毛/精魄批量按品质且对象不对）。
library;

import '../core/util.dart';
import '../domain/exchange_index.dart' show PropExchangeIndex;
import 'drops.dart' show RequestFn, propTypeOfId;

/// 要处理的材料 `propType`：部位(1006) + 草(1002)/矿(1003)/布(1004)。
const Set<int> kUpgradeMaterialPropTypes = <int>{1002, 1003, 1004, 1006};

/// 这个 9 位 subType 是不是要处理的进阶/部位材料。
bool isUpgradeMaterialId(String subType) =>
    kUpgradeMaterialPropTypes.contains(propTypeOfId(subType));

/// 从「获得物」里挑出要处理的材料。
///
/// [gained] 的键是 `item|<subType>`（见 `BattleRunResult.gained`）；
/// 返回 `subType → 数量`，只含本次获得且属于处理范围的材料。
Map<String, int> upgradeMaterialsFromGained(Map<String, int> gained) {
  final out = <String, int>{};
  for (final e in gained.entries) {
    if (!e.key.startsWith('item|')) continue;
    final sub = e.key.substring('item|'.length);
    if (isUpgradeMaterialId(sub)) out[sub] = e.value;
  }
  return out;
}

/// 出售结果：卖掉几种、共几个、几种失败。
typedef MaterialSellResult = ({int soldKinds, int soldCount, int failedKinds});

/// 逐个材料发 `sellObject`（每种一条、带 count）。失败的材料计数、不抛出。
Future<MaterialSellResult> sellUpgradeMaterials(
  RequestFn request,
  Map<String, int> materials,
) async {
  var soldKinds = 0;
  var soldCount = 0;
  var failedKinds = 0;
  for (final e in materials.entries) {
    if (e.value <= 0) continue;
    try {
      final r = await request('scene.itemHandler.sellObject', <String, Object?>{
        'count': e.value,
        'type': 'item',
        'id': e.key,
      });
      if (r is Map && asInt(r['code'], orElse: 200) != 200) {
        failedKinds++;
        continue;
      }
      soldKinds++;
      soldCount += e.value;
    } on Object {
      failedKinds++;
    }
  }
  return (soldKinds: soldKinds, soldCount: soldCount, failedKinds: failedKinds);
}

// ---------------------------------------------------------------------------
// 兑换为「指定阶段」材料
//
// 官方兑换模块（swf 反编译 modules/propExchange/）：
//   路由 scene.itemHandler.propExchange，body = {tId:目标, sId:源, num:数量}；
//   规则 = 同 type、源 level >= 目标 level（高阶段同类型材料换低阶段），比例 1:1。
// type/level 都在 PropExchange 配置表（key 就是 9 位 subType，行带 type/level）。
// 「阶段」= 该 type 下按 level 升序的第 N 个（不硬编码 level 公式，矿有跳号）。
// ---------------------------------------------------------------------------

// 兑换索引 `PropExchangeIndex` 已下沉 `domain/exchange_index.dart`：它的消费方
// 主要是 domain 的判定函数，留在 battle/ 会让 domain 反向依赖 battle。

/// 阶段名的**显示缩短**（用户 2026-11-09：表格里「化气凌云 / 破风流金」太长，
/// 改成「化气 / 破风」后三列才对齐）。只改显示，不改配置与兑换逻辑。
const Map<String, String> _stageShortNames = <String, String>{
  '化气凌云': '化气',
  '破风流金': '破风',
};

/// 材料阶段 → 装备套名（用 EquAdvance 防具行反查：防具部位材料 → 进阶后的防具名）。
///
/// 为什么用防具：每个阶段的防具名去掉后缀（锦衣/袍/衫/裳/铠…）就是该阶段的套名，
/// 比材料本身的名字（水猿鳞/火猴毛…）更像「阶段名」。
class StageCatalog {
  StageCatalog._();
  final Map<int, String> _name = {};

  factory StageCatalog.fromTables(Object? Function(String table)? tables) {
    final cat = StageCatalog._();
    // 装备 id → 名字（材料的阶段名 = 它能进阶成的「目标装备」名，不是源装备名）。
    final idToName = <String, String>{};
    final equipRaw = tables?.call('Equipment');
    if (equipRaw is Map) {
      for (final e in equipRaw.entries) {
        final row = e.value;
        if (row is Map && row['name'] != null) {
          idToName['${row['id']}'] = '${row['name']}';
        }
      }
    }
    String? equipName(String? id) => id == null ? null : idToName[id];

    final raw = tables?.call('EquAdvance');
    if (raw is Map) {
      for (final e in raw.entries) {
        final row = e.value;
        if (row is! Map) continue;
        // 防具行：id 形如 11XX07YZ1（末尾个位=1 是防具；2=头盔、3=武器）。
        final idStr = '${row['id']}';
        if (!RegExp(r'^11\d{2}07\d{2}1$').hasMatch(idStr)) continue;
        final subs = '${row['consume_subType']}';
        // 只认 001~081（27 阶段 × 3 部位）。101006101~144 是另一批各自独立
        // type 的材料，按三位数会被算成「第 34+ 阶段」，把阶段号顶飞。
        final m = RegExp(r'101006(0[0-8]\d)').firstMatch(subs);
        if (m == null) continue;
        final n = int.parse(m.group(1)!);
        final stage = ((n - 1) ~/ 3) + 1;
        // 材料 n 把当前防具进阶成 targetId 防具 → 阶段名取目标防具名。
        final targetName = equipName('${row['targetId']}');
        if (targetName == null) continue;
        final base = targetName.replaceFirst(
            RegExp(r'(锦衣|战袍|袈裟|铠|袍|衫|裳|服|衣)$'), '');
        if (base.isNotEmpty) {
          cat._name[stage] = _stageShortNames[base] ?? base;
        }
      }
    }
    return cat;
  }

  /// 一共有几个阶段。
  int get count => _name.length;

  /// 该阶段的套名；没有返回 null。
  String? nameOf(int stage) => _name[stage];
}

/// 把存档里的「目标阶段」归一化成合法阶段号：下限 1、上限 = 配置里的最大阶段数。
///
/// [maxStage] 传 [PropExchangeIndex.maxStages]（索引为空 / 没配置时退化成 1）。
/// **上限只能来自配置**：2026-11-02 之前这里写死 10，选「神将」（第 20 阶）被压成
/// 第 10 阶，实际换出的是水渝甲/常仪发/羲和环。
int clampExchangeStage(int raw, int maxStage) =>
    raw.clamp(1, maxStage <= 0 ? 1 : maxStage);

/// 兑换结果：换了几种、共几个、失败几种、跳过几种（源比目标低/已是目标/无配置），
/// 以及成功兑换的明细（源→目标、数量），供调用方更新获得物。
typedef MaterialExchangeResult = ({
  int exchangedKinds,
  int exchangedCount,
  int failedKinds,
  int skippedKinds,
  List<({int sSub, int tSub, int count})> exchanged,
});

/// 把材料逐个兑换为 [targetStage] 阶段的同类型材料。失败的材料计数、不抛出。
///
/// 跳过（计入 skippedKinds）：材料不参与兑换、目标阶段越界、源阶段低于目标、
/// 源材料本就是目标阶段。
Future<MaterialExchangeResult> exchangeUpgradeMaterials(
  RequestFn request,
  Map<String, int> materials,
  PropExchangeIndex index,
  int targetStage,
) async {
  var exchangedKinds = 0;
  var exchangedCount = 0;
  var failedKinds = 0;
  var skippedKinds = 0;
  final exchanged = <({int sSub, int tSub, int count})>[];

  if (index.isEmpty) {
    return (
      exchangedKinds: 0,
      exchangedCount: 0,
      failedKinds: 0,
      skippedKinds: materials.length,
      exchanged: exchanged,
    );
  }

  for (final e in materials.entries) {
    if (e.value <= 0) continue;
    final sSub = int.tryParse(e.key);
    if (sSub == null) {
      skippedKinds++;
      continue;
    }
    final src = index.entryOf(sSub);
    if (src == null) {
      skippedKinds++;
      continue;
    }
    final target = index.targetAt(src.type, targetStage);
    if (target == null || src.level < target.level || target.sub == sSub) {
      skippedKinds++;
      continue;
    }
    try {
      final r = await request('scene.itemHandler.propExchange',
          <String, Object?>{
            'tId': target.sub,
            'sId': sSub,
            'num': e.value,
          });
      if (r is Map && asInt(r['code'], orElse: 200) != 200) {
        failedKinds++;
        continue;
      }
      exchangedKinds++;
      exchangedCount += e.value;
      exchanged.add((sSub: sSub, tSub: target.sub, count: e.value));
    } on Object {
      failedKinds++;
    }
  }
  return (
    exchangedKinds: exchangedKinds,
    exchangedCount: exchangedCount,
    failedKinds: failedKinds,
    skippedKinds: skippedKinds,
    exchanged: exchanged,
  );
}
