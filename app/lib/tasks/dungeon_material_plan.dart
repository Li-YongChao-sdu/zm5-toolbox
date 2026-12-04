/// 「材料处理」—— 按**阶段**下决定，对所有刷图模式生效（用户 2026-11-03）。
///
/// 口径（替代原来「每关一个 materialDeal / exchangeStage」的写法）：
/// * 阶段 = 材料在 `PropExchange` 里同一 `type` 下按 `level` 升序的名次
///   （太虚 / 神将 / 摇光 …，见 `StageCatalog` 给的中文名）；
/// * 每个阶段三选一：**不处理 / 出售 / 高换低**（高换低要选换到哪一阶段）；
/// * 同一份决定对「一键通关 / 补强化石 / 自定义」都生效 —— 决策挂在**项**上，
///   与选关模式无关。
///
/// 出售 / 兑换的底层动作复用 `battle/material_deal.dart`（同一批路由与判据）。
library;

import '../battle/battle_sim.dart' show RequestFn;
import '../battle/material_deal.dart';
import '../core/util.dart';
import '../domain/exchange_index.dart' show PropExchangeIndex;

/// 一个阶段的处理动作。
enum MaterialAct {
  /// 原样保留。
  keep,

  /// 通关后卖掉。
  sell,

  /// 换成更低的某一阶段（同类型、1:1，只能高换低）。
  exchange,
}

MaterialAct materialActOf(Object? raw) => switch ('$raw') {
  'sell' => MaterialAct.sell,
  'exchange' => MaterialAct.exchange,
  _ => MaterialAct.keep,
};

String materialActKey(MaterialAct act) => switch (act) {
  MaterialAct.keep => 'keep',
  MaterialAct.sell => 'sell',
  MaterialAct.exchange => 'exchange',
};

/// 一个阶段的规则。
class MaterialRule {
  const MaterialRule(this.act, [this.to]);
  const MaterialRule.keep() : act = MaterialAct.keep, to = null;

  final MaterialAct act;

  /// 高换低的目标阶段（[act] == exchange 时有效）。
  final int? to;

  bool get isKeep => act == MaterialAct.keep;

  Map<String, Object?> toMap() => <String, Object?>{
    'act': materialActKey(act),
    if (act == MaterialAct.exchange && to != null) 'to': to,
  };
}

/// 整套材料处理决定（阶段 → 规则；没写的阶段 = 不处理）。
class MaterialPlan {
  const MaterialPlan(this.rules);

  const MaterialPlan.empty() : rules = const <int, MaterialRule>{};

  final Map<int, MaterialRule> rules;

  bool get isEmpty => rules.values.every((r) => r.isKeep);

  /// 从落盘的 Map 解析（容错：非 Map / 坏值一律按不处理）。
  factory MaterialPlan.from(Object? raw) {
    if (raw is! Map) return const MaterialPlan.empty();
    final out = <int, MaterialRule>{};
    for (final e in raw.entries) {
      final stage = asInt(e.key, orElse: 0);
      if (stage <= 0) continue;
      final v = e.value;
      if (v is String) {
        final act = materialActOf(v);
        if (act != MaterialAct.keep) out[stage] = MaterialRule(act);
        continue;
      }
      if (v is! Map) continue;
      final act = materialActOf(v['act']);
      final to = asInt(v['to'], orElse: 0);
      if (act == MaterialAct.keep) continue;
      out[stage] = MaterialRule(act, act == MaterialAct.exchange && to > 0 ? to : null);
    }
    return MaterialPlan(out);
  }

  Map<String, Object?> toMap() => <String, Object?>{
    for (final e in rules.entries)
      if (!e.value.isKeep) '${e.key}': e.value.toMap(),
  };

  /// 某阶段该怎么做（没配 = 不处理）。
  MaterialRule ruleOf(int stage) => rules[stage] ?? const MaterialRule.keep();

  /// 按**阶段区间**批量改：`[from, to]` 闭区间内的每一阶段都套同一个动作。
  ///
  /// 语义（用户例子）：全阶段「高换低 → 神将」时，**低于神将的阶段一律不处理**
  /// （换不过去，也不该被卖掉）；高于神将的换成神将。
  MaterialPlan applyRange({
    required int from,
    required int to,
    required MaterialAct act,
    int? target,
  }) {
    final lo = from <= to ? from : to;
    final hi = from <= to ? to : from;
    final out = <int, MaterialRule>{...rules};
    for (var s = lo; s <= hi; s++) {
      switch (act) {
        case MaterialAct.keep:
          out.remove(s);
        case MaterialAct.sell:
          out[s] = const MaterialRule(MaterialAct.sell);
        case MaterialAct.exchange:
          final t = target ?? 0;
          if (t <= 0 || s <= t) {
            out.remove(s); // 低于 / 等于目标 → 不处理
          } else {
            out[s] = MaterialRule(MaterialAct.exchange, t);
          }
      }
    }
    return MaterialPlan(out);
  }

  /// 一句话摘要（配置弹窗按钮上显示：「出售 3 阶 · 高换低 5 阶」）；空 = 不处理。
  String summarize(StageNamer namer) {
    var sell = 0;
    final exchange = <int>{};
    for (final e in rules.entries) {
      if (e.value.act == MaterialAct.sell) sell++;
      if (e.value.act == MaterialAct.exchange) exchange.add(e.value.to ?? 0);
    }
    final parts = <String>[
      if (sell > 0) '出售 $sell 阶',
      for (final t in exchange)
        if (t > 0) '高换低→${namer.nameOf(t)}',
    ];
    if (parts.isEmpty) return '';
    return parts.join(' · ');
  }
}

/// 阶段名查询的接缝（`StageCatalog` 实现；测试可传假实现）。
abstract class StageNamer {
  String? nameOf(int stage);
}

/// 一次通关后的材料处理结果。
typedef MaterialDealResult = ({
  int soldCount,
  int sellFailed,
  int exchangedCount,
  int exchangeFailed,
});

/// 按 [plan] 处理本轮获得物，并**就地更新** [gained]（卖掉的移除、换掉的换键）。
///
/// 只处理 `propType` 命中部位/进阶材料的掉落（与旧口径一致）；强化石不动。
Future<MaterialDealResult> applyMaterialPlan(
  RequestFn request,
  Map<String, int> gained,
  MaterialPlan plan,
  PropExchangeIndex index,
) async {
  if (plan.isEmpty) {
    return (soldCount: 0, sellFailed: 0, exchangedCount: 0, exchangeFailed: 0);
  }
  final mats = upgradeMaterialsFromGained(gained);
  if (mats.isEmpty) {
    return (soldCount: 0, sellFailed: 0, exchangedCount: 0, exchangeFailed: 0);
  }
  final toSell = <String, int>{};
  final toExchange = <String, int>{};
  final exchangeTarget = <String, int>{};
  for (final e in mats.entries) {
    final sub = int.tryParse(e.key);
    if (sub == null) continue;
    final stage = index.stageOfSub(sub);
    if (stage == null) continue;
    final rule = plan.ruleOf(stage);
    if (rule.act == MaterialAct.sell) {
      toSell[e.key] = e.value;
    } else if (rule.act == MaterialAct.exchange) {
      final src = index.entryOf(sub);
      final target = rule.to == null ? null : index.targetAt(src?.type ?? 0, rule.to!);
      if (target == null) continue;
      toExchange[e.key] = e.value;
      exchangeTarget[e.key] = target.sub;
    }
  }

  var sold = 0;
  var sellFailed = 0;
  if (toSell.isNotEmpty) {
    final r = await sellUpgradeMaterials(request, toSell);
    sold = r.soldCount;
    sellFailed = r.failedKinds;
    for (final k in toSell.keys) {
      gained.remove('item|$k');
    }
  }

  var exchanged = 0;
  var exchangeFailed = 0;
  for (final e in toExchange.entries) {
    final target = exchangeTarget[e.key]!;
    try {
      final resp = await request('scene.itemHandler.propExchange', <String, Object?>{
        'tId': target,
        'sId': int.tryParse(e.key),
        'num': e.value,
      });
      if (resp is Map && asInt(resp['code'], orElse: 200) != 200) {
        exchangeFailed++;
        continue;
      }
      exchanged += e.value;
      gained.remove('item|${e.key}');
      gained['item|$target'] = (gained['item|$target'] ?? 0) + e.value;
    } on Object {
      exchangeFailed++;
    }
  }

  return (
    soldCount: sold,
    sellFailed: sellFailed,
    exchangedCount: exchanged,
    exchangeFailed: exchangeFailed,
  );
}
