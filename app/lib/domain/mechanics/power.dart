/// 战力计算基础设施（纯 Dart，无 Flutter 依赖）。
///
/// 一句话：游戏里一件东西（装备、符魂、羽毛、称号）加多少战力，官方是把它
/// 提供的 12 种属性各自乘一个固定系数，再加起来。这里就是这套系数和算法的唯一
/// 实现，称号/符魂/羽毛等任务都从这里取，不各自估。
///
/// 依据（官方源码）：`FightPowerManager.as` —— 系数表 `PowerAttribute`
/// （id=1 普通系数，id=2 竞技系数），12 属性字段 hpMax/mpMax/atk/phyDef/
/// reHP/reMP/critical/dodge/hit/lucky/toughness/guardian。
library;

import '../../core/util.dart';

/// 参与战力计算的 12 个属性字段（顺序无意义，名字与官方存档/配置一致）。
const List<String> kPowerAttrs = <String>[
  'hpMax',
  'mpMax',
  'atk',
  'phyDef',
  'reHP',
  'reMP',
  'critical',
  'dodge',
  'hit',
  'lucky',
  'toughness',
  'guardian',
];

/// 官方 `PowerAttribute` id=1（普通）的默认系数 —— 配置表缺行时的兜底，
/// 与 V47.9 表内数值一致。
const Map<String, int> kDefaultPowerIndex = <String, int>{
  'hpMax': 1,
  'mpMax': 2,
  'atk': 12,
  'phyDef': 40,
  'reHP': 180,
  'reMP': 360,
  'critical': 6,
  'dodge': 6,
  'hit': 4,
  'lucky': 6,
  'toughness': 4,
  'guardian': 4,
};

/// 战力计算器：构造一次，反复用。
///
/// [powerAttrTable] 为运行时 `PowerAttribute` 表；传 null 或认不出时用
/// [kDefaultPowerIndex]（与官方同值），保证不因为缺表而算不出。
/// [pvp] 为 true 时取 id=2 的竞技系数（本任务族用普通系数，预留）。
class PowerCalculator {
  PowerCalculator({Object? powerAttrTable, this.pvp = false})
      : _index = _readIndex(powerAttrTable, pvp: pvp);

  final bool pvp;
  final Map<String, int> _index;

  /// 一件已实例化物品（存档 ItemVo / EquipmentVo 的 Map）的战力：
  /// 读它身上 12 属性字段，乘系数求和。
  ///
  /// 物品字段是数值才计；字符串数值（服务端偶尔下发数字串）也认；
  /// 带 `;` 的区间串不属于实例化物品，忽略（不猜取哪一段）。
  int powerOfItem(Map<String, Object?> item) {
    var total = 0;
    for (final attr in kPowerAttrs) {
      final v = _num(item[attr]);
      if (v != null) total += v * _index[attr]!;
    }
    return total;
  }

  /// 一组显式属性值（字段名 → 数值）的战力；供只有部分属性、或自己组装属性的
  /// 场景使用（如对比单个称号）。
  int powerOfAttrs(Map<String, num> attrs) {
    var total = 0;
    for (final e in attrs.entries) {
      final coef = _index[e.key];
      if (coef != null) total += e.value.toInt() * coef;
    }
    return total;
  }

  /// 某属性当前生效系数（诊断/测试用）。
  int coefficientOf(String attr) => _index[attr] ?? 0;

  static Map<String, int> _readIndex(Object? table, {required bool pvp}) {
    final id = pvp ? 2 : 1;
    if (table is Map) {
      final row = table['$id'] ?? table[id];
      if (row is Map) {
        final out = <String, int>{};
        for (final attr in kPowerAttrs) {
          final v = asInt(row[attr], orElse: kDefaultPowerIndex[attr]!);
          out[attr] = v;
        }
        return out;
      }
    }
    return Map<String, int>.from(kDefaultPowerIndex);
  }

  /// 实例化物品上的属性数值：num 直取；纯数字串解析；其余（含区间串）→ null。
  static int? _num(Object? v) {
    if (v is num) return v.toInt();
    if (v is String && !v.contains(';')) return int.tryParse(v.trim());
    return null;
  }
}
