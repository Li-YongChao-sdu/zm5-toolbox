/// 炼丹炉基础设施（纯 Dart）。
///
/// 一句话：炼丹炉里每一条能做的东西（丹药、宝石、羽毛材料等）都有一张配方，
/// 写明「要哪些材料、各几个、需要炼丹炉几级、先通关哪一关」。本模块把 `Compose`
/// 配置表解析成好查的配方，并判断「现在能不能做、材料够不够、下一次做哪个」。
///
/// 依据（官方源码）：`StoveProxy.as`（checkOpen / 可炼制判定）、
/// `StoveMakeView.as`（合成请求体 `{composeId}`）、`ComposeVo.as`（配方字段）。
library;

import '../../core/util.dart';
import '../spend_plan.dart' show ItemNeed;
import '../stock.dart' show Stock, kBagWarehouseScope;

/// 官方用 `-1` 表示「无此限制 / 无秘方」；旧解析器把它写成 `268435455`。
/// 判定统一走 [isNoLimit]，两种写法都认。
const int kNoLimit = 268435455;

/// Compose 表 labelType：1 道具 / 2 普通 / 3 丹药 / 4 宝石 / 5 灵魂。
enum ComposeKind {
  item(1),
  normal(2),
  pill(3),
  gem(4),
  soul(5);

  const ComposeKind(this.code);
  final int code;

  static ComposeKind? of(Object? v) {
    final n = asInt(v, orElse: -1);
    for (final k in ComposeKind.values) {
      if (k.code == n) return k;
    }
    return null;
  }
}

/// 一条配方的一种材料需求。
class MaterialNeed {
  const MaterialNeed({required this.type, required this.id, required this.count});

  /// 材料类型（官方一般是 `item`）。
  final String type;

  /// 材料 id（9 位，与背包 `bag.item` 键同一套）。
  final String id;

  /// 每做一次需要的数量。
  final int count;
}

/// 一条炼丹炉配方（Compose 表一行）。
class ComposeRecipe {
  const ComposeRecipe({
    required this.id,
    required this.kind,
    required this.name,
    required this.targetId,
    required this.targetType,
    required this.composeLevel,
    required this.dungeonId,
    required this.mifangId,
    required this.composeExp,
    required this.materials,
  });

  /// composeId（合成请求体用它）。
  final int id;
  final ComposeKind kind;
  final String name;

  /// 产物 id / 类型。
  final String targetId;
  final String targetType;

  /// 需要炼丹炉达到的等级。
  final int composeLevel;

  /// 需要先通关的关卡 id（[kNoLimit] = 无要求）。
  final int dungeonId;

  /// 秘方 id（[kNoLimit] = 无秘方限制）。
  final int mifangId;

  /// 合成一次给炼丹炉加的经验（0 = 不加）。
  final int composeExp;

  final List<MaterialNeed> materials;

  /// 官方 `StoveProxy.checkOpen` 同构：是否开放可做。
  /// 只看「关卡通关 + 炼丹炉等级 + 无秘方限制」，不看材料。
  bool isOpen({required int stoveLevel, required bool Function(int id) cleared}) {
    if (!isNoLimit(mifangId)) return false; // 需要秘方才可，自动流程不碰
    if (composeLevel > stoveLevel) return false;
    if (!isNoLimit(dungeonId) && !cleared(dungeonId)) return false;
    return true;
  }
}

/// 炼丹炉目录：解析整张 Compose 表 + 结合当前存档做判断。
class StoveCatalog {
  StoveCatalog(this._recipes);

  /// 从 Compose 表（运行时 `gi.table('Compose')`）构造；认不出的行跳过。
  factory StoveCatalog.fromTable(Object? table) {
    final list = <ComposeRecipe>[];
    if (table is Map) {
      for (final raw in table.values) {
        if (raw is! Map) continue;
        final kind = ComposeKind.of(raw['labelType']);
        if (kind == null) continue;
        final subs = _split(raw['consume_subType']);
        final counts = _split(raw['consume_count']);
        final types = _split(raw['consume_type']);
        final mats = <MaterialNeed>[];
        for (var i = 0; i < subs.length; i++) {
          mats.add(
            MaterialNeed(
              type: i < types.length ? types[i] : 'item',
              id: subs[i],
              count: i < counts.length ? asInt(counts[i]) : 1,
            ),
          );
        }
        list.add(
          ComposeRecipe(
            id: asInt(raw['id']),
            kind: kind,
            name: '${raw['name'] ?? ''}',
            targetId: '${raw['targetId'] ?? ''}',
            targetType: '${raw['targetType'] ?? 'item'}',
            composeLevel: asInt(raw['composeLevel']),
            dungeonId: asInt(raw['dungeonId'], orElse: kNoLimit),
            mifangId: asInt(raw['mifangId'], orElse: kNoLimit),
            // 配置表字段为大写 `composeEXP`，兼容小写 `composeExp`（热表/版本差异）。
            composeExp: asInt(raw['composeEXP'] ?? raw['composeExp']),
            materials: mats,
          ),
        );
      }
    }
    list.sort((a, b) => a.id.compareTo(b.id));
    return StoveCatalog(list);
  }

  final List<ComposeRecipe> _recipes;

  List<ComposeRecipe> get all => List<ComposeRecipe>.unmodifiable(_recipes);

  List<ComposeRecipe> ofKind(ComposeKind kind) =>
      _recipes.where((r) => r.kind == kind).toList();

  ComposeRecipe? byId(int id) {
    for (final r in _recipes) {
      if (r.id == id) return r;
    }
    return null;
  }

  /// 当前存档下「开放可做」的配方（不含材料判断）。
  List<ComposeRecipe> openRecipes(Map<String, Object?> info) {
    final level = stoveLevel(info);
    bool cleared(int id) => isDungeonCleared(info, id);
    return _recipes.where((r) => r.isOpen(stoveLevel: level, cleared: cleared)).toList();
  }

  /// 某材料当前数量 —— **唯一口径**：交给 [Stock]（默认背包 + 仓库）。
  ///
  /// 2026-11-08：这里以前直接遍历 `bag.item`，于是「一键入库」把炼丹材料存进
  /// 仓库后，炉子一律判「材料不足」（用户报「炼丹炉也一样」）。数量只能来自
  /// [Stock]：开关关着时它自己退化成只看背包，调用方不用再判一次。
  int materialCount(Stock stock, String materialId) =>
      stock.count(materialId, kBagWarehouseScope).floor;

  /// 这条配方按现有材料最多还能做几次（瓶颈材料决定）。
  int affordableTimes(Stock stock, ComposeRecipe r) {
    var times = -1;
    for (final m in r.materials) {
      final can = materialCount(stock, m.id) ~/ m.count;
      if (times < 0 || can < times) times = can;
    }
    return times < 0 ? 0 : times;
  }

  /// 炼丹炉等级（存档 `info.compose.level`）。
  static int stoveLevel(Map<String, Object?> info) =>
      asInt((info['compose'] as Map?)?['level']);

  /// 某关卡是否已通关（存档 `info.dungeon[id].passNum > 0`）。
  static bool isDungeonCleared(Map<String, Object?> info, int id) {
    final d = info['dungeon'];
    if (d is! Map) return false;
    final row = d['$id'] ?? d[id];
    return row is Map && asInt(row['passNum']) > 0;
  }

  /// 拆分多材料字段：官方不同配方分隔符不一致（丹药多材料用逗号 `,`、
  /// 部分配方用分号 `;`），材料 id 为纯数字、不含这两个字符，统一按两者拆。
  static List<String> _split(Object? v) => v == null
      ? const <String>[]
      : '$v'
          .split(RegExp('[;,]'))
          .map((s) => s.trim())
          .where((s) => s.isNotEmpty)
          .toList();
}

/// 一条配方的道具需求（**唯一转换点**：配方 → `planSpend` 的输入）。
///
/// 三个炼丹任务以前各写一遍这段推导（过滤条件还不完全一样）——
/// 现在只此一处，"要几个材料"不会再有三份答案。
List<ItemNeed> composeNeedsOf(ComposeRecipe r) => <ItemNeed>[
  for (final m in r.materials)
    if (m.type == 'item') (alternatives: <String>[m.id], count: m.count),
];
