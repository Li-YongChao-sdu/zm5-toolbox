/// 刷图编辑器的**分层目录**：档位 ▸ 大地图 ▸ 关区 ▸ 关卡行。
///
/// 数据来源（都不硬编码）：
/// * 档位 + 关卡行 + "能不能刷" = **复用现成的关卡选择器**（`dungeonStageParam` /
///   `dungeonStageDisabledReason`，与旧弹窗同一套判定）；
/// * **大地图**（瑶池仙境 / 神雷玉府 / …）= 生成物 `assets/gameinfo/DungeonArea.json`
///   （生成器 `swf/scripts/gen_dungeon_area.py`：从掉落物描述的「来源：X-Y」反推）；
/// * **关区**（每 3~4 关一段，如 `No_5` = 灵蕴境/施雨台/雷鼓台）= 从 `Dungeon.mapURL` 的数字段算。
library;

import '../core/util.dart';
import 'daily_task.dart';
import 'dungeon_defaults.dart';
import 'dungeon_modes.dart';
import 'dungeon_run.dart';

/// 一个大地图（编辑器第二层的一个 tab）。
class DungeonAreaGroup {
  DungeonAreaGroup({required this.name, required this.bandFrom, required this.bandTo});

  final String name;

  /// 覆盖的关区号区间（含端点；0 = 没分类）。
  final int bandFrom;
  final int bandTo;

  /// 按关区分段（表格里每段之间加分隔）。
  final List<DungeonBand> bands = <DungeonBand>[];

  int get levelCount => bands.fold(0, (n, b) => n + b.levels.length);

  bool covers(int band) => band >= bandFrom && band <= bandTo;
}

/// 一个关区（通常 3 关，个别 4 关）。
class DungeonBand {
  DungeonBand(this.band);
  final int band;
  final List<DungeonLevelRow> levels = <DungeonLevelRow>[];
}

/// 表格里的一行。
class DungeonLevelRow {
  const DungeonLevelRow({
    required this.id,
    required this.name,
    required this.tierName,
    required this.areaName,
    required this.band,
    required this.needLevel,
    required this.prevText,
    required this.dailyText,
    required this.disabledReason,
    String? gateReason,
    this.passed = false,
    this.star = 0,
    this.hasStar = false,
    this.defaults = const DungeonLevelDefaults.fallback(),
  }) : gateReason = gateReason ?? disabledReason;

  final int id;
  final String name;

  /// 所在档位名 / 大地图名（搜索结果显示用）。
  final String tierName;
  final String areaName;

  /// 关区号（0 = 认不出）。
  final int band;

  final int needLevel;

  /// 前置文案（`—` = 无前置）。
  final String prevText;

  /// 今日次数文案（`—` = 不限次）。
  final String dailyText;

  /// 空 = 可刷；非空 = 置灰原因。
  ///
  /// **含「今日次数已满 / 今日宝箱已用完」** —— 只用于状态列与「本次运行」。
  final String disabledReason;

  /// **硬门槛**原因（等级 / 前置 / 进入道具）；空 = 这一关本身可以配。
  ///
  /// 与 [disabledReason] 分开的理由：配置行为（加入方案 / 改默认值）跟「今天还能不能打」
  /// 无关。默认取 [disabledReason]（调用方没细分时按全部当硬门槛，保守）。
  final String gateReason;

  /// 存档里是否已通关（大地图标题上用"已通 n/m"）。
  final bool passed;

  /// 存档里这关**已达成的星数**（0 = 未通关 / 无数据）。
  final int star;

  /// 这关**有没有「星级概念」**（`Dungeon.getStar == 1` 且 `DungeonGrade` 有行）。
  /// 只有它决定「星级」列在**这一档**要不要显示（见 `dungeon_editor.dart`）。
  final bool hasStar;

  /// 这一关的**默认刷图参数**（构建目录时一次算好，见 `dungeon_defaults.dart`）。
  ///
  /// 每关都不一样（三星时间 / 玩法档不同）—— 弹窗的初值、执行层缺键回退都读它，
  /// 不再各算一遍。「刷图次数」不在这里（按今日剩余免费次数走，见
  /// `dungeonTimesDefault`）。
  final DungeonLevelDefaults defaults;

  bool get selectable => disabledReason.isEmpty;

  /// **能不能配**（加入方案 / 改默认值）：只看硬门槛，今天次数打完照样能配。
  ///
  /// 用户 2026-10-30：精英关今天打满 2 次后，整行连「+」都点不了 —— 那是把
  /// 「今天还能不能打」错当成「能不能配置」。任务行的「+」本来就恒可点，口径统一。
  bool get addable => gateReason.isEmpty;
}

/// 一层档位（编辑器第一层的一个 tab）。
class DungeonTier {
  DungeonTier({required this.name, required this.difficult});
  final String name;
  final int difficult;
  final List<DungeonAreaGroup> areas = <DungeonAreaGroup>[];

  int get levelCount => areas.fold(0, (n, a) => n + a.levelCount);
}

/// 整份目录。
class DungeonCatalog {
  DungeonCatalog(this.tiers);
  final List<DungeonTier> tiers;

  /// 全部关卡行（跨档位，搜索用）。
  List<DungeonLevelRow> get allLevels => <DungeonLevelRow>[
        for (final t in tiers)
          for (final a in t.areas)
            for (final b in a.bands) ...b.levels,
      ];

  /// 按 id 查行（首次 `byId` 时建一次索引，之后 O(1)）。
  late final Map<int, DungeonLevelRow> _byIdIndex = <int, DungeonLevelRow>{
    for (final r in allLevels) r.id: r,
  };

  DungeonLevelRow? byId(int id) => _byIdIndex[id];

  /// 只保留满足 [keep] 的关卡行，返回一份**新的**目录（档位 / 大地图 / 关区层级不变，
  /// 空的层级被裁掉）。模板页按分类过滤刷图目录时用；不改动原目录。
  DungeonCatalog whereLevels(bool Function(DungeonLevelRow row) keep) {
    final tiers = <DungeonTier>[];
    for (final t in this.tiers) {
      final areas = <DungeonAreaGroup>[];
      for (final a in t.areas) {
        final bands = <DungeonBand>[];
        for (final b in a.bands) {
          final levels = <DungeonLevelRow>[
            for (final r in b.levels)
              if (keep(r)) r,
          ];
          if (levels.isEmpty) continue;
          bands.add(DungeonBand(b.band)..levels.addAll(levels));
        }
        if (bands.isEmpty) continue;
        areas.add(
          DungeonAreaGroup(name: a.name, bandFrom: a.bandFrom, bandTo: a.bandTo)
            ..bands.addAll(bands),
        );
      }
      if (areas.isEmpty) continue;
      tiers.add(
        DungeonTier(name: t.name, difficult: t.difficult)..areas.addAll(areas),
      );
    }
    return DungeonCatalog(tiers);
  }
}

/// 从 `mapURL` 取**关区号**（三档共用同一套编号）：
/// * 主线 `No_5-2_V23` → 5（取横杠**前**那节）
/// * 精英 `EASY_5-2` → 5（同上）
/// * 噩梦 `HARD_1-24` → 24（**难度_关区**，取横杠**后**那节；实测 27 关全是 `HARD_1-N`）
///
/// 认不出返回 null（这种关归到"未分类"一组，不猜）。
int? dungeonBandOf(String mapUrl) {
  final m = RegExp(r'^(No|EASY|HARD)_(\d+)(?:-(\d+))?').firstMatch(mapUrl);
  if (m == null) return null;
  final family = m.group(1)!;
  final a = int.tryParse(m.group(2)!);
  final b = m.group(3) == null ? null : int.tryParse(m.group(3)!);
  if (family == 'HARD') return b ?? a;
  return a;
}

/// 读生成物 `DungeonArea.json` → 大地图清单（按关区号升序）。
List<DungeonAreaGroup> dungeonAreasOf(Object? Function(String)? tables) {
  final t = tables?.call('DungeonArea');
  if (t is! Map) return const <DungeonAreaGroup>[];
  final list = t['areas'];
  if (list is! List) return const <DungeonAreaGroup>[];
  final out = <DungeonAreaGroup>[];
  for (final e in list) {
    if (e is! Map) continue;
    final name = '${e['name'] ?? ''}';
    final from = asInt(e['bandFrom'], orElse: 0);
    final to = asInt(e['bandTo'], orElse: from);
    if (name.isEmpty || from <= 0) continue;
    out.add(DungeonAreaGroup(name: name, bandFrom: from, bandTo: to));
  }
  out.sort((a, b) => a.bandFrom.compareTo(b.bandFrom));
  return out;
}

/// 搭出整份目录（档位 → 大地图 → 关区 → 行）。
///
/// 关卡集合与置灰判定**直接复用** `dungeonStageParam`（唯一事实源，避免两套规则打架）。
///
/// [ignoreGates] = 模板页用：没有账号存档，等级 / 前置 / 次数一律不判（行不置灰）。
DungeonCatalog buildDungeonCatalog(DailyContext ctx, {bool ignoreGates = false}) {
  final param = dungeonStageParam(ctx);
  final areas = dungeonAreasOf(ctx.tables);
  final dungeons = ctx.tables?.call('Dungeon');
  final byId = <int, Map<Object?, Object?>>{
    for (final r in _rows(dungeons)) asInt(r['id']): r,
  };

  final tiers = <String, DungeonTier>{};
  final tierOrder = <String>[];
  // 大地图分组：'tier|area' → group
  final groups = <String, DungeonAreaGroup>{};

  for (var i = 0; i < param.options.length; i++) {
    final id = asInt(param.valueAt(i));
    final row = byId[id];
    if (row == null) continue;
    final tierName = (param.optionGroups != null && i < param.optionGroups!.length)
        ? param.optionGroups![i]
        : '普通';
    final difficult = asInt(row['difficult']);
    final tier = tiers.putIfAbsent(tierName, () {
      tierOrder.add(tierName);
      return DungeonTier(name: tierName, difficult: difficult);
    });

    final band = dungeonBandOf('${row['mapURL'] ?? ''}') ?? 0;
    DungeonAreaGroup? found;
    for (final a in areas) {
      if (a.covers(band)) {
        found = a;
        break;
      }
    }
    final area = found ?? DungeonAreaGroup(name: '其它', bandFrom: 0, bandTo: 0);
    final key = '$tierName|${area.name}|${area.bandFrom}';
    final group = groups.putIfAbsent(key, () {
      final g = DungeonAreaGroup(
          name: area.name, bandFrom: area.bandFrom, bandTo: area.bandTo);
      tier.areas.add(g);
      return g;
    });

    final bandGroup = group.bands.firstWhere(
      (b) => b.band == band,
      orElse: () {
        final b = DungeonBand(band);
        group.bands.add(b);
        return b;
      },
    );
    final reason = ignoreGates
        ? ''
        : (param.optionDisabled != null && i < param.optionDisabled!.length)
            ? param.optionDisabled![i]
            : '';
    // **硬门槛**单独留一份：等级 / 前置 / 进入道具 —— 决定「加入方案 / 配置」能不能点。
    // [reason] 里还含「今日次数已满 / 宝箱用完」，那只影响今天这一次跑不跑
    // （用户 2026-10-30：精英打满 2 次后「+」被错置灰）。
    final gateReason = ignoreGates ? '' : dungeonLevelGateReason(ctx, row);
    bandGroup.levels.add(DungeonLevelRow(
      id: id,
      name: param.options[i],
      tierName: tierName,
      areaName: group.name,
      band: band,
      needLevel: asInt(row['needLevel']),
      prevText: _prevText(row, byId),
      dailyText: ignoreGates ? '—' : _dailyText(ctx, row, id),
      disabledReason: reason,
      gateReason: gateReason,
      passed: (ctx.passedLevels?[id] ?? 0) > 0,
      star: ctx.dungeonStars?[id] ?? 0,
      hasStar: dungeonHasStar(ctx.tables, id),
      // 默认值**预先算好**挂在行上：这一关的三星时间 / 玩法档决定它，
      // 与存档无关，所以构建目录时算一次就够。
      defaults: dungeonLevelDefaults(ctx.tables, id),
    ));
  }

  // 组内按关区/关卡号排好
  for (final t in tiers.values) {
    t.areas.sort((a, b) => a.bandFrom.compareTo(b.bandFrom));
    for (final a in t.areas) {
      a.bands.sort((x, y) => x.band.compareTo(y.band));
      for (final b in a.bands) {
        b.levels.sort((x, y) => x.id.compareTo(y.id));
      }
    }
  }
  return DungeonCatalog(<DungeonTier>[
    for (final n in tierOrder) tiers[n]!,
  ]);
}

/// 表格"前置"列：把 `prevId` 换成关卡名（多个用 `、`；`—` = 无）。
///
/// 关名**带难度前缀**（[dungeonTieredLevelName]）—— 与选择器的置灰提示同一口径：
/// 精英/噩梦的 `prevId` 会跨难度（例 `Dungeon[30210].prevId == "30200;21"`），
/// 而精英与普通关同名，不带前缀分不清。
String _prevText(Map<Object?, Object?> row, Map<int, Map<Object?, Object?>> byId) {
  final prev = '${row['prevId'] ?? ''}';
  if (prev.isEmpty || prev == '-1') return '—';
  final names = <String>[];
  for (final part in prev.split(';')) {
    final pid = int.tryParse(part.trim());
    if (pid == null || pid <= 0) continue;
    names.add(dungeonTieredLevelName(byId[pid], pid));
  }
  return names.isEmpty ? '—' : names.join('、');
}

/// 表格「状态」列在**可刷**时要给的**次数提示**（`—` = 不给数字，调用方只显示「可刷」）：
/// * **精英 / 普通**（逐关 `Dungeon.dailyCountMax`）：有上限 →「剩余 N」；无上限 →「不限次」；
/// * **噩梦**：次数在**共享宝箱池**（`DungeonGrade.treasureShareId`）→「剩余 N」；
/// * **新玩法档**（`DungeonHelper` 分组）= 整组共享剩余 →「剩余 N」（见 `dungeon_modes.dart`）；
/// * 池还没读到 / 判不了 → `—`（**不猜**）。
String _dailyText(DailyContext ctx, Map<Object?, Object?> row, int id) {
  final difficult = asInt(row['difficult']);
  // 噩梦：次数不在 `Dungeon.dailyCountMax`（哨兵），而是共享宝箱池（27 关共用 `1400200`）。
  if (difficult == 2) {
    return _treasureRemainText(ctx, row);
  }
  // 新玩法档：次数是**整组共享**的（如九宫塔 4 组 25 关共用 3 次），逐关的
  // `dailyCountMax`/`dailyCount` 代表不了剩余 —— 要显示共享剩余才不误导。
  // 万象古树（`difficult==41`）不共享次数，走共享宝箱，这里单独给。
  final mode = dungeonModeOfLevel(ctx.tables, id);
  if (mode != null) {
    final remain = dungeonSharedRemain(ctx, mode);
    if (remain != null) return '剩余 $remain';
    return _treasureRemainText(ctx, row);
  }
  final max = asInt(row['dailyCountMax']);
  // 哨兵 `268435455` / 空 = 不限次。
  if (max <= 0 || max >= 268435455) return '不限次';
  final used = ctx.dungeonDaily?[id] ?? 0;
  final left = max - used;
  return '剩余 ${left < 0 ? 0 : left}';
}

/// 共享宝箱池的剩余文案（噩梦 / 万象古树同族）；池没读到 → `—`（判不了，不猜）。
String _treasureRemainText(DailyContext ctx, Map<Object?, Object?> row) {
  final share = dungeonTreasureShareId(ctx.tables, row);
  if (share <= 0 || ctx.dungeonTreasure == null) return '—';
  return '剩余 ${ctx.dungeonTreasure?[share] ?? 0}';
}

List<Map<Object?, Object?>> _rows(Object? table) {
  final src = switch (table) {
    Map() => table.values,
    List() => table,
    _ => const <Object?>[],
  };
  return <Map<Object?, Object?>>[
    for (final v in src)
      if (v is Map) v.cast<Object?, Object?>(),
  ];
}

/// 取 `Dungeon` 里 `id == mid` 的行（表可能 Map 或 List）。
Map<Object?, Object?>? _dungeonRowOf(Object? Function(String)? tables, int mid) {
  if (mid <= 0) return null;
  for (final r in _rows(tables?.call('Dungeon'))) {
    if (asInt(r['id']) == mid) return r;
  }
  return null;
}

/// 取 `DungeonGrade` 里 `id == mid` 的行（表可能 Map 或 List）。
Map<Object?, Object?>? _gradeRowOf(Object? Function(String)? tables, int mid) {
  if (mid <= 0) return null;
  for (final r in _rows(tables?.call('DungeonGrade'))) {
    if (asInt(r['id']) == mid) return r;
  }
  return null;
}

/// 这关**有没有「星级概念」**：`Dungeon.getStar == 1` 且 `DungeonGrade` 里有这一关的行。
///
/// 只有这类关才该显示「星级」列 —— 噩梦（`getStar=0`）/ 神兽森林等**没有星级**的关
/// 不显示、也不报错。判据取自配置，不看关卡难度名。
bool dungeonHasStar(Object? Function(String)? tables, int mid) {
  final row = _dungeonRowOf(tables, mid);
  if (row == null || asInt(row['getStar']) != 1) return false;
  return _gradeRowOf(tables, mid) != null;
}
