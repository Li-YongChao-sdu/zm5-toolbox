/// 洗练类玩法共用的**词条词汇表 + 品质/战力纯函数**。
///
/// 谁用：羽毛 / 法宝 / 符魂 / 装备洗练 —— 它们共用 `Feather` 表的 12 种属性列
/// （官方 `AttrManager` 同一套），品质门槛在 `QualityColor` 表，战力系数在
/// `PowerAttribute` id=1。
///
/// 单独成文件的原因：`wash.dart`（通用洗练模型）与 `feather.dart`（羽毛模型）
/// 都要用这批词汇；若留在 `feather.dart`，通用模型就会反向依赖羽毛，两个文件成环。
/// `feather.dart` 已 `export` 本文件，所以原有 `import 'feather.dart'` 的代码不受影响。
library;

import '../core/util.dart';

/// 洗练可出的 12 种词条（顺序与官方 `AttrManager` / `Feather` 表一致）。
const List<String> kFeatherAttrs = <String>[
  'hpMax',
  'mpMax',
  'atk',
  'phyDef',
  'hit',
  'dodge',
  'critical',
  'toughness',
  'lucky',
  'guardian',
  'reHP',
  'reMP',
];

/// 官方词条名（`AttrManager.attributeToName`）。
String featherAttrName(String attr) => switch (attr) {
  'hpMax' => '生命',
  'mpMax' => '魔法',
  'atk' => '攻击',
  'phyDef' => '防御',
  'hit' => '命中',
  'dodge' => '闪避',
  'critical' => '暴击',
  'toughness' => '韧性',
  'lucky' => '幸运',
  'guardian' => '守护',
  'reHP' => '回血',
  'reMP' => '回魔',
  _ => attr,
};

/// `QualityColor[属性]` 的 v1..v6 门槛；缺失 → null。
List<int>? qualityThresholdsOf(Object? qualityColor, String attr) {
  if (qualityColor is! Map) return null;
  final row = qualityColor[attr];
  if (row is! Map) return null;
  final out = <int>[];
  for (final k in const <String>['v1', 'v2', 'v3', 'v4', 'v5', 'v6']) {
    final v = int.tryParse('${row[k] ?? ''}');
    if (v == null) return null;
    out.add(v);
  }
  return out;
}

/// 数值落在哪一档（0 普通 … 6 上古）；门槛缺失 → null。
int? qualityTierOf(Object? qualityColor, String attr, int value) {
  final ts = qualityThresholdsOf(qualityColor, attr);
  if (ts == null) return null;
  var tier = 0;
  for (final t in ts) {
    if (value >= t) {
      tier++;
    } else {
      break;
    }
  }
  return tier.clamp(0, 6);
}

/// 按官方 `FightPowerManager.getFightPowerByItemVo` 算出的战斗力。
///
/// `PowerAttribute` 表 id=1 是角色装备 / 羽毛 / 法宝用的系数；缺表 → null（不显示）。
int? featherPowerOf(Map<String, int> attrs, Object? powerTable) {
  if (powerTable is! Map) return null;
  final raw = powerTable['1'] ?? powerTable[1];
  if (raw is! Map) return null;
  var sum = 0.0;
  for (final a in kFeatherAttrs) {
    sum += (attrs[a] ?? 0) * asDouble(raw[a]);
  }
  return sum.round();
}
