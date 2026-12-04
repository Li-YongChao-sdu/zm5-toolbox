/// 养成任务五个 ⓘ 详情的**数据生成纯函数**（2026-11-08）。
///
/// 规则只回答四态，详情怎么算集中放这里：只读 `ctx.rawInfo` + `ctx.tables` +
/// `ctx.stock`，一个包都不发、不写镜像、不读 stepParams（A31）。点开 ⓘ 时由
/// `withOptionalDetail` 现算；读不到的数据一律给「数据未就绪」，不许编 0。
library;

import '../../core/util.dart' show asInt;
import '../../domain/equipment.dart'
    show WornEquipment, advanceRecipeOf, refineRecipeOf, wornEquipmentsOf;
import '../../domain/exchange_index.dart' show PropExchangeIndex;
import '../../domain/exchange_plan.dart' show exchangeSourceStockOf;
import '../../domain/feather.dart' show featherAttrName, kFeatherAttrs;
import '../../domain/mechanics/medical_catalog.dart' show MedicalCatalog, MedicalInfo;
import '../../domain/stock.dart' show StockScope;
import '../../domain/title.dart' show titleMapOf, titleSeriesOptions;
import '../daily_task.dart'
    show
        DailyContext,
        DailyTaskInfo,
        DetailGroup,
        DetailRow,
        DetailTable,
        DetailTone,
        TaskDetail;

/// 数据没就绪时不编 0：挂一个说明原因的详情，让用户点开 ⓘ 看得到「为什么没有」。
TaskDetail _notReady(String why) => TaskDetail(
      <DetailGroup>[
        DetailGroup('数据未就绪', <DetailRow>[DetailRow('说明', why)]),
      ],
      summary: '数据未就绪：$why',
    );

/// 数量读不到写 `—`，不许把 `null` 当 0（用户 2026-11-06 拍板）。
String _stockText(DailyContext ctx, String id, StockScope scope) {
  final n = ctx.stock.count(id, scope).known;
  return n == null ? '—' : '$n';
}

/// 备选（`a+b` 二选一）取现有最多的那条，与 `planExchange` ① 同口径。
String _stockOfBest(DailyContext ctx, List<String> ids, StockScope scope) {
  int? best;
  for (final id in ids) {
    final n = ctx.stock.count(id, scope).known;
    if (n != null && (best == null || n > best)) best = n;
  }
  return best == null ? '—' : '$best';
}

/// 存档字段可能缺、也可能是字符串数字；认不出 → null（不猜 0）。
int? _intOf(Object? raw) {
  if (raw is num) return raw.toInt();
  if (raw is String) return int.tryParse(raw.trim());
  return null;
}

/// 只认 `"min;max"` 且第二段 > 0 的属性列（配置表其它写法不算一条属性）。
({int min, int max})? _rangeOf(Object? raw) {
  if (raw is! String) return null;
  final parts = raw.split(';');
  if (parts.length < 2) return null;
  final max = int.tryParse(parts[1].trim());
  if (max == null || max <= 0) return null;
  return (min: int.tryParse(parts[0].trim()) ?? 0, max: max);
}

// ---------------------------------------------------------------------------
// 装备强化
// ---------------------------------------------------------------------------

/// 一件在穿装备（只 p1）一行：`装备名 → 强化 +N · 需 X / 现有 Y`。
///
/// 灵魂消耗不展示（2026-11-09 用户要求：强化只看材料，一行说完一件）。
/// summary 写清「从哪扣料」这个口径：开关开算背包+仓库，关了只算背包。
TaskDetail? equipStrengthenDetailOf(DailyContext ctx, DailyTaskInfo task) {
  final info = ctx.rawInfo;
  if (info is! Map) return _notReady('未进档，读不到装备');
  final tables = ctx.tables;
  if (tables == null || tables('Equipment') == null) {
    return _notReady('装备配置表未加载');
  }
  if (tables('EquRefine') == null) return _notReady('强化配方表未加载');
  final worn = wornEquipmentsOf(info, tables, role: 1);
  // 槽空 → 没有数据（与四态同一口令：强化 / 进阶 / 洗练只认在穿装备，2026-11-09）。
  if (worn.isEmpty) return null;

  final rows = <DetailRow>[];
  for (final WornEquipment equip in worn) {
    final recipe = refineRecipeOf(tables, equip);
    if (recipe == null) {
      rows.add(DetailRow(equip.name, '强化 +${equip.level} · 已满级'));
      continue;
    }
    final y = _stockOfBest(ctx, recipe.stoneAlternatives, task.spendScope);
    rows.add(
      DetailRow(
        equip.name,
        '强化 +${equip.level} · 需 ${recipe.stoneCount} / 现有 $y',
      ),
    );
  }
  final scopeText = ctx.bagWarehouseEnabled ? '材料按背包+仓库' : '材料按背包';
  return TaskDetail(
    <DetailGroup>[DetailGroup('装备强化', rows)],
    summary: '${worn.length} 件在穿 · $scopeText',
  );
}

// ---------------------------------------------------------------------------
// 装备进阶
// ---------------------------------------------------------------------------

/// 进阶把装备换成新 id，存档里没有「第几阶」这个字段 —— 只能按 `EquAdvance`
/// 链从链头数出来。返回 null = 推算不出（链断 / 表缺 / 不在链里）。
int? equipAdvanceStageOf(
  Object? Function(String table) tables,
  String equipId,
) {
  final raw = tables('EquAdvance');
  if (raw is! Map) return null;
  final nextOf = <String, String>{};
  final targets = <String>{};
  for (final e in raw.entries) {
    final row = e.value;
    if (row is! Map) continue;
    final id = '${row['id'] ?? e.key}';
    final t = '${row['targetId'] ?? ''}';
    if (id.isEmpty || t.isEmpty) continue;
    nextOf[id] = t;
    targets.add(t);
  }
  if (nextOf.isEmpty) return null;

  // 链头 = 没有任何进阶行指向它的装备 id；从它沿 targetId 数第几阶。
  final heads = <String>[
    for (final id in nextOf.keys)
      if (!targets.contains(id)) id,
  ];
  for (final head in heads) {
    var cur = head;
    final seen = <String>{};
    var stage = 1;
    // 脏配置可能成环：seen + 步数上限，别把整档扫描挂死。
    while (seen.add(cur) && stage <= 100) {
      if (cur == equipId) return stage;
      final next = nextOf[cur];
      if (next == null) break;
      cur = next;
      stage++;
    }
  }
  return null;
}

/// 从备选里挑第一个在兑换表查得到的（算「可换 Z」用）；都不在就用第一个显示现有量。
String? _exchangeTargetId(List<String> alternatives, PropExchangeIndex index) {
  String? first;
  for (final raw in alternatives) {
    final id = raw.trim();
    if (id.isEmpty) continue;
    first ??= id;
    final n = int.tryParse(id);
    if (n != null && index.entryOf(n) != null) return id;
  }
  return first;
}

/// 「可换 Z」= 同一兑换链所有更高阶材料的可用总量（B+C+…）；判不了写 `—`。
String _exchangeableText(
  DailyContext ctx,
  String? id,
  PropExchangeIndex index,
  StockScope scope,
) {
  if (id == null) return '—';
  final n = int.tryParse(id);
  if (n == null) return '—';
  final s = exchangeSourceStockOf(
    targetId: n,
    stock: ctx.stock,
    index: index,
    scope: scope,
  );
  return s.unknown ? '—' : '${s.total}';
}

/// 每组一件（组标题含装备名与**推算**阶数）；按配方实际解析出的材料条数逐条渲染，
/// 不写死 3 种 / 4 种。每种材料一行 `需 X / 背包 Y / 可换 Z`。
TaskDetail? equipAdvanceDetailOf(DailyContext ctx, DailyTaskInfo task) {
  final info = ctx.rawInfo;
  if (info is! Map) return _notReady('未进档，读不到装备');
  final tables = ctx.tables;
  if (tables == null || tables('Equipment') == null) {
    return _notReady('装备配置表未加载');
  }
  if (tables('EquAdvance') == null) return _notReady('进阶配方表未加载');
  final worn = wornEquipmentsOf(info, tables, role: 1);
  // 槽空 → 没有数据（与四态同一口令：只认在穿装备，2026-11-09）。
  if (worn.isEmpty) return null;

  final index = PropExchangeIndex.fromTables(tables);
  final groups = <DetailGroup>[];
  for (final WornEquipment equip in worn) {
    final recipe = advanceRecipeOf(tables, equip.id);
    if (recipe == null || recipe.needs.isEmpty) continue;
    final stage = equipAdvanceStageOf(tables, equip.id);
    final stageText = stage == null ? '' : ' · 第$stage阶';
    final rows = <DetailRow>[];
    for (final need in recipe.needs) {
      final id = _exchangeTargetId(need.alternatives, index);
      final label = ctx.materialLabel(id ?? '');
      final y = id == null ? '—' : _stockText(ctx, id, task.spendScope);
      final z = _exchangeableText(ctx, id, index, task.spendScope);
      rows.add(DetailRow(label, '需 ${need.count} / 背包 $y / 可换 $z'));
    }
    groups.add(DetailGroup('${equip.name}$stageText', rows));
  }
  if (groups.isEmpty) return null;
  // 不写「阶数是推算的」这类说明（2026-11-09 用户要求：详情只给数据，不解释来源）。
  return TaskDetail(groups);
}

// ---------------------------------------------------------------------------
// 装备洗练
// ---------------------------------------------------------------------------

/// 每组一件，2 列无表头表格、2 条属性并一行（奇数最后一格空字符串）。
///
/// 属性条数 = 配置行里真的有 `"min;max"` 且 max>0 的列（通常 1~5 条），
/// 当前值取存档节点同名字段，读不到写 `—` 不猜 0。
TaskDetail? equipWashDetailOf(DailyContext ctx, DailyTaskInfo task) {
  final info = ctx.rawInfo;
  if (info is! Map) return _notReady('未进档，读不到装备');
  final tables = ctx.tables;
  if (tables == null || tables('Equipment') == null) {
    return _notReady('装备配置表未加载');
  }
  final worn = wornEquipmentsOf(info, tables, role: 1);
  // 槽空 → 没有数据（与四态同一口令：只认在穿装备，2026-11-09）。
  if (worn.isEmpty) return null;

  final groups = <DetailGroup>[];
  for (final WornEquipment equip in worn) {
    final cells = <String>[];
    for (final attr in kFeatherAttrs) {
      final r = _rangeOf(equip.row[attr]);
      if (r == null) continue;
      final cur = _intOf(equip.node[attr]);
      if (cur == null) {
        cells.add('—');
      } else {
        final pct = (cur / r.max * 100).round();
        cells.add('${featherAttrName(attr)} $pct% $cur/${r.max}');
      }
    }
    if (cells.isEmpty) continue;
    final rows = <List<String>>[];
    for (var i = 0; i < cells.length; i += 2) {
      rows.add(<String>[
        cells[i],
        i + 1 < cells.length ? cells[i + 1] : '',
      ]);
    }
    groups.add(
      DetailGroup(equip.name, <DetailRow>[], table: DetailTable(rows: rows)),
    );
  }
  if (groups.isEmpty) return null;
  return TaskDetail(groups, summary: '属性为当前值 / 配置上限');
}

// ---------------------------------------------------------------------------
// 称号装备（只 p1）
// ---------------------------------------------------------------------------

const List<String> _cnDigits = <String>[
  '零',
  '一',
  '二',
  '三',
  '四',
  '五',
  '六',
  '七',
  '八',
  '九',
  '十',
];

String _chineseStep(int step) =>
    step >= 1 && step < _cnDigits.length ? _cnDigits[step] : '$step';

/// 穿戴中的称号是稳定的行 key；名字与阶数都从 `TitleOpen` 推，不写死、不碰 2p。
String _titleLabelOf(Object? titleOpen, int rowKey) {
  final options = titleSeriesOptions(
    titleOpen,
    const <String, Object?>{},
    wornTitleIds: <int>{rowKey},
  );
  for (final o in options) {
    if (o.currentId == rowKey && o.owned) {
      return '${o.name}·${_chineseStep(o.step)}阶';
    }
  }
  if (titleOpen is Map) {
    final row = titleOpen['$rowKey'] ?? titleOpen[rowKey];
    if (row is Map) {
      final name = '${row['name'] ?? ''}';
      if (name.isNotEmpty) return name;
    }
  }
  return '称号 $rowKey';
}

/// 一行 `角色1 → 称号·阶`；没穿写 `未穿戴`。绝不读 `p2`，也不写「只看角色1」这种说明
/// （2026-11-09 用户要求）。
TaskDetail? titleWearDetailOf(DailyContext ctx, DailyTaskInfo task) {
  final info = ctx.rawInfo;
  if (info is! Map) return _notReady('未进档，读不到称号');
  final titleOpen = ctx.tables?.call('TitleOpen');
  if (titleOpen is! Map) return _notReady('称号配置表未加载');

  final p1 = titleMapOf(info['p1']);
  final worn = titleMapOf(titleMapOf(p1['equipments'])['title']);
  final id = asInt(worn['id'], orElse: -1);
  final value = id <= 0 ? '未穿戴' : _titleLabelOf(titleOpen, id);
  return TaskDetail(
    <DetailGroup>[
      DetailGroup('称号装备', <DetailRow>[DetailRow('角色1', value)]),
    ],
  );
}

// ---------------------------------------------------------------------------
// 服用丹药
// ---------------------------------------------------------------------------

/// 10 行 × 6 心法列表格（表头 7 列 = 行标签 + 6 种心法名，名字从 `Heart` 表取）。
///
/// 单元格 `已吃/上限`，吃满用 `DetailTone.done`；summary 给 `已吃满 N/60 种` 总览。
TaskDetail? pillUseDetailOf(DailyContext ctx, DailyTaskInfo task) {
  final tables = ctx.tables;
  final catalog = MedicalCatalog.fromTable(tables?.call('Medical'));
  if (catalog.all.isEmpty) return _notReady('丹药配置表未加载');
  final heart = tables?.call('Heart');
  if (heart is! Map) return _notReady('心法配置表未加载');
  final info = ctx.rawInfo;
  final p1 = info is Map ? info['p1'] : null;
  if (p1 is! Map) return _notReady('未进档，读不到丹药');

  // 列由 Medical 表里实际出现的 heartId 决定（一行一种），不写死 6 个名字。
  final heartIds = <int>{for (final m in catalog.all) m.heartId}.toList()
    ..sort();
  if (heartIds.isEmpty) return _notReady('丹药没有对应心法');
  final names = <String>[];
  for (final id in heartIds) {
    final row = heart['$id'] ?? heart[id];
    final name = row is Map ? '${row['name'] ?? ''}' : '';
    if (name.isEmpty) return _notReady('心法配置表未加载');
    names.add(name);
  }

  final role = p1.cast<String, Object?>();
  final rows = <List<String>>[];
  final tones = <List<DetailTone>>[];
  var full = 0;
  for (var grade = 1; grade <= 10; grade++) {
    final row = <String>['$grade 品'];
    final toneRow = <DetailTone>[DetailTone.plain];
    for (final hid in heartIds) {
      MedicalInfo? found;
      for (final m in catalog.all) {
        if (m.grade == grade && m.heartId == hid) {
          found = m;
          break;
        }
      }
      if (found == null) {
        row.add('—');
        toneRow.add(DetailTone.plain);
        continue;
      }
      final used = catalog.usedCount(role, found);
      final isFull = used >= found.numMax;
      if (isFull) full++;
      row.add('$used/${found.numMax}');
      toneRow.add(isFull ? DetailTone.done : DetailTone.plain);
    }
    rows.add(row);
    tones.add(toneRow);
  }
  return TaskDetail(
    <DetailGroup>[
      DetailGroup(
        '服用进度',
        <DetailRow>[],
        table: DetailTable(
          rows: rows,
          columns: <String>['品', ...names],
          tones: tones,
        ),
      ),
    ],
    summary: '已吃满 $full/${catalog.all.length} 种',
  );
}
