/// 洗练（Wash）的**通用**规则模型：词条范围、品质档、免费额度、保留条件与自动锁。
///
/// 谁用：羽毛 / 法宝 / 符魂 / 装备洗练的任务与它们的配置界面。三个系统长得不一样
/// （羽毛挂在翅膀孔位上、法宝是背包里的一件、符魂又有自己的词条表），但「保留条件
/// + 命中就锁 + 锁满即洗好」这套判断和落盘格式完全一样，所以抽在 `domain/` 里共用，
/// 每个系统只负责把**对象的当前词条**整理成 `Map<String, int>` 交进来。
///
/// 为什么不直接复用 `feather.dart` 里的同名函数：那套函数都收 `OwnedFeather`（带翅膀 /
/// 孔位 / 镶嵌位置），法宝和符魂的对象没有这些字段；这里只认纯词条字典，与展示层解耦。
///
/// 词条词汇表仍沿用羽毛的 12 种（[kFeatherAttrs]）：`Feather` 表就是这批玩法共用的
/// 属性表，范围列的写法也一样（`"最小;最大"`）。法宝五行之类的额外词条不在 12 种之内，
/// 由调用方自己算 `ranges` 再传进来（[washRuleProblem] 只拦「既不是 12 种、也没给范围」）。
library;

import '../core/util.dart';
import 'feather.dart';

/// `"10;65"` / `10` → 区间；`-1` / 空 / 认不出 → null。
///
/// `-1` 是配置表里「这一列没有值」的写法（例如雪鸟没有凤绒范围），不是合法范围。
({int min, int max})? _rangeOfRaw(Object? raw) {
  if (raw is num) return (min: raw.toInt(), max: raw.toInt());
  if (raw is! String) return null;
  final s = raw.trim();
  if (s.isEmpty || s == '-1') return null;
  final parts = s.split(';');
  final a = int.tryParse(parts[0].trim());
  if (a == null || a < 0) return null;
  final b = parts.length > 1 ? int.tryParse(parts[1].trim()) : a;
  if (b == null || b < 0) return null;
  return (min: a, max: b);
}

/// 某个对象某个词条的取值范围（只认 [kFeatherAttrs] 这 12 种列）。
///
/// [vip] = 走**高保底档**（羽毛的凤绒 / 法宝的付费档）：先读 `"{attr}_VIP"` 列，
/// 该列是 `-1` / 空 / 认不出时回落普通列 —— 雪鸟这种没有高保底范围的照样能算。
({int min, int max})? washRangeOf(
  Object? row,
  String attr, {
  bool vip = false,
}) {
  if (row is! Map || !kFeatherAttrs.contains(attr)) return null;
  if (vip) {
    final upgraded = _rangeOfRaw(row['${attr}_VIP']);
    if (upgraded != null) return upgraded;
  }
  return _rangeOfRaw(row[attr]);
}

/// 整个对象的词条范围表（只收配置里真的有范围的词条）。
Map<String, ({int min, int max})> washRangesOf(
  Object? row, {
  bool vip = false,
}) {
  final out = <String, ({int min, int max})>{};
  for (final a in kFeatherAttrs) {
    final r = washRangeOf(row, a, vip: vip);
    if (r != null) out[a] = r;
  }
  return out;
}

/// 某词条在每个品质档**实际能取到**的数值区间。
///
/// 档位门槛来自 `QualityColor` 表的 `v1..v6`（按属性各一套），这里把它和对象自身的
/// 范围求交，只返回有交集的档位 —— 配置界面直接拿它画「普通 10~23 / 优秀 24~59」。
/// 档名 0..6 与 [qualityTierName] 一致（0 普通 … 6 上古）。
List<({int tier, int min, int max})> washQualityBandsOf(
  Object? row,
  String attr,
  Object? qualityTable, {
  bool vip = false,
}) {
  final range = washRangeOf(row, attr, vip: vip);
  final thresholds = qualityThresholdsOf(qualityTable, attr);
  if (range == null || thresholds == null || range.min > range.max) {
    return const <({int tier, int min, int max})>[];
  }
  final out = <({int tier, int min, int max})>[];
  for (var tier = 0; tier <= 6; tier++) {
    final start = tier == 0 ? 0 : thresholds[tier - 1];
    final end = tier == 6 ? null : thresholds[tier] - 1;
    final lo = start < range.min ? range.min : start;
    final hi = end == null || end > range.max ? range.max : end;
    if (lo > hi) continue;
    out.add((tier: tier, min: lo, max: hi));
  }
  return out;
}

/// 这个词条数（洗练时能洗出几条属性）。
///
/// 配置表给了 `attributeNum` 就用它；没给时按品质推（1 条普通 … 6 条神器），
/// 与官方 `Feather.quality` 和 `attributeNum` 一一对应。
int washAttrNumOf(Object? row) {
  if (row is! Map) return 0;
  final n = asInt(row['attributeNum'], orElse: 0);
  if (n > 0) return n;
  return washQualityOf(row);
}

/// 对象本身品质 0..6（夹紧，免得脏配置把下标顶出去）。
int washQualityOf(Object? row) {
  if (row is! Map) return 0;
  return asInt(row['quality'], orElse: 0).clamp(0, 6);
}

/// 配置表查行：先按表键，再按行内 `id` 回退（表键 160000002 / 行 id 80000002 两套并存）。
Map<Object?, Object?>? washRowOf(Object? table, String id) {
  if (table is! Map || id.isEmpty) return null;
  final direct =
      table[id] ?? (int.tryParse(id) == null ? null : table[int.parse(id)]);
  if (direct is Map) return direct.cast<Object?, Object?>();
  for (final v in table.values) {
    if (v is Map && '${v['id'] ?? ''}' == id) {
      return v.cast<Object?, Object?>();
    }
  }
  return null;
}

/// 洗出来的词条能算多少战力。
///
/// 直接复用羽毛的公式（`PowerAttribute` 表 id=1 的系数加权求和）：这批玩法的词条
/// 是同一套 12 种属性，官方 `FightPowerManager` 也只有这一套系数。表没加载 → null。
int? washPowerOf(Map<String, int> attrs, Object? powerTable) =>
    featherPowerOf(attrs, powerTable);

/// VIP 表查某等级的行（键是等级，也兼容行内 `id`）。
Map<Object?, Object?>? washVipRowOf(Object? table, int level) {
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

/// VIP 表里 [totalField] 第一次 > 0 的等级；整张表都没有 → null。
///
/// 用途：洗练界面提示「VIP N 起才有免费次数」—— 这个 N 不写死，按当前配置表算，
/// 免得版本更新后文案和实际不符。
int? washMinVipLevelFor(Object? vipTable, String totalField) {
  if (vipTable is! Map) return null;
  int? best;
  for (final e in vipTable.entries) {
    final row = e.value;
    if (row is! Map) continue;
    if (asInt(row[totalField], orElse: 0) <= 0) continue;
    final level = int.tryParse('${e.key}') ?? asInt(row['id'], orElse: -1);
    if (level < 0) continue;
    if (best == null || level < best) best = level;
  }
  return best;
}

/// 今日免费洗练额度 + 能不能保留原属性。
class WashFreeStatus {
  const WashFreeStatus({
    required this.total,
    required this.used,
    required this.left,
    required this.canKeep,
    required this.known,
  });

  /// VIP 表给这一级的免费次数上限。
  final int total;

  /// 今日已用次数（`everyDaySetting` 里的计数）。
  final int used;

  /// 还能用的次数（`total - used`，夹在 0..total）。
  final int left;

  /// 免费洗练能不能保留原属性（羽毛是 VIP8 起 `isFeatherResetKeep == 1`）。
  final bool canKeep;

  /// VIP 表 / 这一级读得到吗。false = 未知，**不要**当成「0 次」显示成用完。
  final bool known;

  static const unknown = WashFreeStatus(
    total: 0,
    used: 0,
    left: 0,
    canKeep: false,
    known: false,
  );
}

/// 从 VIP 表 + `everyDaySetting` 算今日免费额度。
///
/// [totalField] / [usedField] 是各自系统的字段名（羽毛都是 `featherResetNum`，
/// 法宝 / 符魂用自己的），[canKeepField] 为空表示这个系统没有「保留原属性」的概念。
WashFreeStatus washFreeStatusOf({
  required int vipLevel,
  required Object? everyDay,
  required Object? vipTable,
  required String totalField,
  required String usedField,
  String? canKeepField,
}) {
  final row = washVipRowOf(vipTable, vipLevel);
  if (row == null) return WashFreeStatus.unknown;
  final total = asInt(row[totalField], orElse: 0);
  final used = everyDay is Map ? asInt(everyDay[usedField], orElse: 0) : 0;
  return WashFreeStatus(
    total: total,
    used: used,
    // total 为 0 时 clamp 的上界等于下界，单独挡一下避免 `clamp(0, 0)` 之外的怪值。
    left: total <= 0 ? 0 : (total - used).clamp(0, total),
    canKeep:
        canKeepField != null &&
        canKeepField.isNotEmpty &&
        asInt(row[canKeepField], orElse: 0) == 1,
    known: true,
  );
}

/// 一条「保留条件」：词条 + 允许的最小 / 最大数值（含两端）。
class WashKeep {
  const WashKeep({required this.attr, required this.min, required this.max});

  final String attr;
  final int min;
  final int max;

  WashKeep copyWith({String? attr, int? min, int? max}) => WashKeep(
    attr: attr ?? this.attr,
    min: min ?? this.min,
    max: max ?? this.max,
  );

  Map<String, Object?> toJson() => <String, Object?>{
    'attr': attr,
    'min': min,
    'max': max,
  };

  /// 存档里的旧数据可能缺键 / 类型不对：认不出 → null，其余缺省按 0。
  ///
  /// 词条名不在这里拦：不同洗练系统的词条表不一样，合法性交给 [washRuleProblem]
  /// （它有当前对象和范围可对照）。
  static WashKeep? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final attr = '${raw['attr'] ?? ''}'.trim();
    if (attr.isEmpty) return null;
    return WashKeep(
      attr: attr,
      min: asInt(raw['min'], orElse: 0),
      max: asInt(raw['max'], orElse: 0),
    );
  }
}

/// 一个洗练对象的配置（用户存的「想洗成什么样」）。
class WashRule {
  const WashRule({
    required this.id,
    required this.name,
    this.lock = const <String>[],
    this.keep = const <WashKeep>[],
    this.checkGrowth = false,
    this.growthMin = 0,
    this.checkFive = false,
    this.fiveElements = const <int>[],
    this.runeAttr = '',
    this.runeMin = 0,
  });

  /// 配置表 id（`Feather` 行 / 法宝配置行…），只用于显示与查范围。
  final String id;

  /// 显示名（羽毛名 / 法宝名）。
  final String name;

  /// 要锁定的词条（洗练请求里的 `lock`，锁定后这条数值不再变）。
  final List<String> lock;

  /// 保留条件；**全部满足**才算达标（用户 2026-10-21 拍板只做全部保留）。
  final List<WashKeep> keep;

  /// 法宝专用：是否要求成长率达到 [growthMin]（其它系统忽略）。
  final bool checkGrowth;

  /// 法宝专用：成长率门槛（`checkGrowth` 为真时才有意义）。
  final int growthMin;

  /// 法宝专用：是否要求带指定五行（其它系统忽略）。
  final bool checkFive;

  /// 法宝专用：要的五行，1 白虎 / 2 青龙 / 3 玄武 / 4 朱雀 / 5 黄麟。
  final List<int> fiveElements;

  /// 符魂专用：单条固定条件的词条（其它系统忽略；空 = 未配置）。
  ///
  /// 用户 2026-10-22 拍板：符魂条件配置改为**单条**「词条 > [runeMin]」，
  /// 不做可叠加增加的多条 —— 官方灵符两个词条之和有上限、两词条间有比例
  /// 范围，一条「词条 > N」就足以确定洗练结果。旧配置（`keep` 区间）在
  /// 符魂自己的读取入口迁到这两个字段上（见 `domain/rune.dart`）。
  final String runeAttr;

  /// 符魂专用：单条固定条件的门槛（`runeAttr` 非空时才有意义）。
  /// 命中 = 该词条**存在且严格大于**这个值。
  final int runeMin;

  WashRule copyWith({
    String? id,
    String? name,
    List<String>? lock,
    List<WashKeep>? keep,
    bool? checkGrowth,
    int? growthMin,
    bool? checkFive,
    List<int>? fiveElements,
    String? runeAttr,
    int? runeMin,
  }) => WashRule(
    id: id ?? this.id,
    name: name ?? this.name,
    lock: lock ?? this.lock,
    keep: keep ?? this.keep,
    checkGrowth: checkGrowth ?? this.checkGrowth,
    growthMin: growthMin ?? this.growthMin,
    checkFive: checkFive ?? this.checkFive,
    fiveElements: fiveElements ?? this.fiveElements,
    runeAttr: runeAttr ?? this.runeAttr,
    runeMin: runeMin ?? this.runeMin,
  );

  Map<String, Object?> toJson() => <String, Object?>{
    'id': id,
    'name': name,
    'lock': lock,
    'keep': <Object?>[for (final k in keep) k.toJson()],
    'checkGrowth': checkGrowth,
    'growthMin': growthMin,
    'checkFive': checkFive,
    'fiveElements': fiveElements,
    'runeAttr': runeAttr,
    'runeMin': runeMin,
  };

  /// 旧存档 / 别的系统写下的配置都要能读进来：缺字段一律给默认值。
  ///
  /// `fiveElements` 只收 1..5 的整数（去重升序）：0 / 6 / 字符串是脏数据，留着只会在
  /// 匹配时永远不成立。
  static WashRule? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final lock = <String>[];
    final rawLock = raw['lock'];
    if (rawLock is List) {
      for (final v in rawLock) {
        if (v is! String) continue;
        final a = v.trim();
        if (a.isEmpty || lock.contains(a)) continue;
        lock.add(a);
      }
    }
    final keep = <WashKeep>[];
    final rawKeep = raw['keep'];
    if (rawKeep is List) {
      for (final v in rawKeep) {
        final k = WashKeep.fromJson(v);
        if (k != null) keep.add(k);
      }
    }
    final elements = <int>{};
    final rawFive = raw['fiveElements'];
    if (rawFive is List) {
      for (final v in rawFive) {
        if (v is int && v >= 1 && v <= 5) elements.add(v);
      }
    }
    final sorted = elements.toList()..sort();
    return WashRule(
      id: '${raw['id'] ?? ''}',
      name: '${raw['name'] ?? ''}',
      lock: lock,
      keep: keep,
      checkGrowth: raw['checkGrowth'] == true || asInt(raw['checkGrowth']) == 1,
      growthMin: asInt(raw['growthMin'], orElse: 0),
      checkFive: raw['checkFive'] == true || asInt(raw['checkFive']) == 1,
      fiveElements: sorted,
      runeAttr: '${raw['runeAttr'] ?? ''}'.trim(),
      runeMin: asInt(raw['runeMin'], orElse: 0),
    );
  }
}

/// 一个洗练面板的整份配置（存进 `PlanStep.params['config']`）。
///
/// JSON 形状与现有羽毛配置一致（`{"v":1,"priority":[...],"rules":{...}}`）：
/// 三个新洗练任务和旧羽毛配置共用同一套读写，用户升级后旧配置照样能打开。
class WashConfig {
  const WashConfig({
    this.priority = const <String>[],
    this.rules = const <String, WashRule>{},
  });

  /// 洗练顺序（对象标识：羽毛是 `entityId`，法宝/符魂是各自实例 id）。
  final List<String> priority;

  /// 对象标识 → 配置。
  final Map<String, WashRule> rules;

  static const empty = WashConfig();

  WashConfig copyWith({List<String>? priority, Map<String, WashRule>? rules}) =>
      WashConfig(
        priority: priority ?? this.priority,
        rules: rules ?? this.rules,
      );

  WashConfig withRule(String entityId, WashRule rule) =>
      copyWith(rules: <String, WashRule>{...rules, entityId: rule});

  WashConfig withoutRule(String entityId) {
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
    'priority': priority,
    'rules': <String, Object?>{
      for (final e in rules.entries) e.key: e.value.toJson(),
    },
  };

  static WashConfig fromJson(Object? raw) {
    if (raw is! Map) return empty;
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
        final rule = WashRule.fromJson(e.value);
        if (rule != null) rules['${e.key}'] = rule;
      }
    }
    return WashConfig(priority: priority, rules: rules);
  }
}

/// 单条保留条件是否满足（**该词条当前存在**才算，数值 0 / 缺词条一律不满足）。
bool washKeepMeets(Map<String, int> attrs, WashKeep keep) {
  final v = attrs[keep.attr];
  return v != null && v >= keep.min && v <= keep.max;
}

/// 是否**全部**保留条件都满足；没配条件 → false（不能当成「无条件达标」）。
bool washMeets(Map<String, int> attrs, WashRule rule) {
  if (rule.keep.isEmpty) return false;
  for (final k in rule.keep) {
    if (!washKeepMeets(attrs, k)) return false;
  }
  return true;
}

/// 当前词条是否已经**全部锁住**（手动锁 + 自动锁都算）。
///
/// 一个词条都没有时返回 false：否则「空对象」会被当成洗好了。
bool washLockedAll(Map<String, int> attrs, WashRule rule) =>
    attrs.isNotEmpty && attrs.keys.every(rule.lock.contains);

/// 把「已经满足的保留条件」转成锁定，并从条件里删掉。
///
/// 这是多目标洗练的核心状态机：目标出现一条 → 锁住 → 不再洗它。
/// 条件清空（目标全中）/ 所有词条都已锁住 → 把剩余词条也锁上并清空条件：
/// 「这个词条全锁 = 洗好了」。
///
/// 一开始就没配目标时不能因为「条件为空」就把所有词条锁上。
WashRule absorbWashMet(Map<String, int> attrs, WashRule rule) {
  final keep = <WashKeep>[];
  final locks = <String>{...rule.lock};
  for (final k in rule.keep) {
    if (washKeepMeets(attrs, k)) {
      locks.add(k.attr);
    } else {
      keep.add(k);
    }
  }
  final lockedAll = attrs.isNotEmpty && attrs.keys.every(locks.contains);
  if ((rule.keep.isNotEmpty && keep.isEmpty) || lockedAll) {
    locks.addAll(attrs.keys);
    keep.clear();
  }
  return rule.copyWith(
    // 12 种词条按官方表顺序排（落盘稳定）；法宝五行这类额外词条排在后面。
    lock: <String>[
      for (final a in kFeatherAttrs)
        if (locks.contains(a)) a,
      for (final a in locks)
        if (!kFeatherAttrs.contains(a)) a,
    ],
    keep: keep,
  );
}

/// 两份配置是否完全一样（id / 名称 / 锁定 / 保留条件 / 法宝字段 / 符魂字段）。
///
/// 用于「保存按钮要不要亮」和「运行期改动要不要写回方案」。
bool washRuleEquals(WashRule a, WashRule b) {
  if (a.id != b.id || a.name != b.name) return false;
  if (a.checkGrowth != b.checkGrowth || a.growthMin != b.growthMin) {
    return false;
  }
  if (a.checkFive != b.checkFive) return false;
  if (a.fiveElements.length != b.fiveElements.length) return false;
  for (var i = 0; i < a.fiveElements.length; i++) {
    if (a.fiveElements[i] != b.fiveElements[i]) return false;
  }
  if (a.runeAttr != b.runeAttr || a.runeMin != b.runeMin) return false;
  if (a.lock.length != b.lock.length || a.keep.length != b.keep.length) {
    return false;
  }
  for (var i = 0; i < a.lock.length; i++) {
    if (a.lock[i] != b.lock[i]) return false;
  }
  for (var i = 0; i < a.keep.length; i++) {
    final x = a.keep[i];
    final y = b.keep[i];
    if (x.attr != y.attr || x.min != y.min || x.max != y.max) return false;
  }
  return true;
}

/// 配置是否**永远不可能达标**；返回第一句人话原因，null = 没问题。
///
/// 只校验「数学 / 逻辑上不可能」的部分，不评判用户想洗什么：
/// * [allowKeepEmpty]（法宝）为真时允许不配条件 —— 法宝的「成长率 / 五行」是另外
///   两项要求，没有保留条件也能洗；
/// * 词条全部锁住 = 完成态（洗完自动锁满、条件清空），不再要求留 1 条；
/// * [allowLock] 为真（羽毛 / 法宝）时锁条数不能超过「当前词条数 − 1」，
///   且锁定的词条当前值必须已经在保留范围内（否则它永远不变，等不到）；
/// * [allowLock] 为假（符魂）时不看锁定，只校验保留条件本身。
/// * 每个条件都必须和该对象的范围有交集。
///
/// 多条条件不按词条槽位数拦截：策略是「目标出现一条就自动锁住，再洗其余词条」，
/// 槽位不够时运行时锁满就停，不提前报配置错误。
String? washRuleProblem({
  required Map<String, int> attrs,
  required WashRule rule,
  required Map<String, ({int min, int max})> ranges,
  bool allowLock = true,
  bool allowKeepEmpty = false,
}) {
  // 全锁 = 已经洗好（absorbWashMet 会把条件清空，这时不该再报「没配条件」）。
  if (allowLock && washLockedAll(attrs, rule)) return null;
  if (rule.keep.isEmpty) {
    return allowKeepEmpty ? null : '请添加至少一条保留条件';
  }

  final effectiveLock = <String>{
    for (final a in rule.lock)
      if (attrs.containsKey(a)) a,
  };
  if (allowLock && effectiveLock.length > attrs.length - 1) {
    return '锁定词条太多，至少要留 1 条参与洗练';
  }

  final seen = <String>{};
  for (final k in rule.keep) {
    // 12 种之外的词条（法宝五行等）只要有范围就算认得。
    if (!kFeatherAttrs.contains(k.attr) && !ranges.containsKey(k.attr)) {
      return '有未知词条';
    }
    if (!seen.add(k.attr)) return '同一词条只能有一条保留条件';
    if (k.min > k.max) {
      return '「${featherAttrName(k.attr)}」的最小值不能大于最大值';
    }
    final r = ranges[k.attr];
    if (r == null) return '缺少「${featherAttrName(k.attr)}」的范围';
    if (k.min > r.max || k.max < r.min) {
      return '「${featherAttrName(k.attr)}」的范围永远达不到';
    }
    if (allowLock && effectiveLock.contains(k.attr)) {
      final v = attrs[k.attr];
      if (v == null || v < k.min || v > k.max) {
        return '锁定的「${featherAttrName(k.attr)}」当前值不在保留范围内';
      }
    }
  }
  return null;
}
