/// **消耗声明**：把「这一步要花什么」从代码里搬到数据里（2026-11-08）。
///
/// ## 为什么要有它
///
/// 翅膀解锁失败（用户 2026-11-07 报）的根因不是"仓库取不出来"，而是
/// **任务从头到尾没有"材料"这个概念**：`Wing.consume_subType/consume_count`
/// 写得清清楚楚，但全项目没有一处读它，所以既不会先把材料搬进背包，四态也判不了。
///
/// 修法不是再写一个 `if (翅膀) 读 Wing 表`，而是把所有「消耗」收成一张表
/// （`assets/routes/spend.json`）：**哪张表 + 取哪一行 + 哪些字段**。
/// 代码只剩"求值器 + 取料器"两个通用件，新玩法加一行数据即可。
///
/// ## 静态与动态的分界
///
/// * 表名、字段名 → **静态**，写在 JSON 里；
/// * 取哪一行 → 可能依赖运行时（翅膀等级、开格槽位），写成
///   **行模板**：`${arg.cfg.series}_${item.level + 1}`；
/// * 模板里只认白名单命名空间：`arg.*`（步骤参数）、`item.*`（任务给的少量变量）、
///   `info.*`（存档镜像）。**不执行任意代码**；求值失败 = 「数据未就绪」，
///   绝不回退成 0 或猜一个 id。
library;

import 'bag.dart' show BagClass, bagClassOf;
import 'consume_recipe.dart';
import 'stock.dart';

/// 一条消耗声明。
class SpendRule {
  const SpendRule({
    required this.table,
    required this.row,
    this.note = '',
    this.scope = StockScope.bagAndWarehouse,
  });

  /// 配置表名（`Wing` / `OpenPack` / `EquRefine` …）。
  final String table;

  /// 行模板：`${arg.cfg.series}_${item.level + 1}`。
  final String row;

  /// 中文说明（给守卫清单 / 文档用）。
  final String note;

  /// 这份消耗能从哪扣。刷图内喝药那类写 `bag`。
  final StockScope scope;

  factory SpendRule.fromJson(Map<String, Object?> j) => SpendRule(
    table: '${j['table'] ?? ''}',
    row: '${j['row'] ?? ''}',
    note: '${j['note'] ?? ''}',
    scope: switch ('${j['scope'] ?? ''}') {
      'bag' => StockScope.bag,
      'wallet' => StockScope.wallet,
      _ => StockScope.bagAndWarehouse,
    },
  );
}

/// 一张路由 → 消耗声明的表（`assets/routes/spend.json`）。
class SpendCatalog {
  const SpendCatalog(this.rules);

  final Map<String, SpendRule> rules;

  static const SpendCatalog empty = SpendCatalog(<String, SpendRule>{});

  factory SpendCatalog.fromJson(Map<String, Object?> j) {
    final raw = j['routes'];
    if (raw is! Map) return SpendCatalog.empty;
    final out = <String, SpendRule>{};
    raw.forEach((k, v) {
      if (v is Map) out['$k'] = SpendRule.fromJson(v.cast<String, Object?>());
    });
    return SpendCatalog(out);
  }

  SpendRule? ruleOf(String route) => rules[route];

  Iterable<String> get routes => rules.keys;

  bool get isEmpty => rules.isEmpty;
}

/// 当前生效的消耗声明表（启动时由 `bootstrap` 从 `assets/routes/spend.json`
/// 装进来；测试可直接赋一个内存表）。
///
/// 用全局而不是层层传参：引擎、任务辅助、四态规则三处都要读它，传参会把
/// 签名污染到十几个调用点（和 `assetReader` 同一套做法）。
SpendCatalog activeSpendCatalog = SpendCatalog.empty;

/// 一次求值的结果：要花什么（id 已换成存档里的 9 位形态），或**为什么判不了**。
class SpendResolution {
  const SpendResolution({
    this.needs = const <ItemNeed>[],
    this.scope = StockScope.bagAndWarehouse,
    this.reason,
    this.rowKey = '',
  });

  final List<ItemNeed> needs;
  final StockScope scope;

  /// 非空 = 判不了（「数据未就绪」），**不是**"不用花"。
  final String? reason;

  /// 算出来的配置行键（日志用）。
  final String rowKey;

  bool get ok => reason == null;
  bool get isEmpty => needs.isEmpty;

  static const SpendResolution none = SpendResolution();
}

/// 按声明表求出一条路由的消耗。
///
/// [args] = 步骤参数（键名就是 `arg.*` 的命名空间；`cfg` 这类嵌套按点号走）。
/// [itemVars] = 任务给的少量运行时变量（`item.level` / `item.name`）。
///
/// 任何一步取不到 → [SpendResolution.reason]，**不回退成"不用花"**。
SpendResolution resolveSpendRule({
  required SpendRule rule,
  required Object? Function(String table) tables,
  required Map<String, Object?> args,
  Map<String, Object?> itemVars = const <String, Object?>{},
  Object? info,
}) {
  if (rule.table.isEmpty || rule.row.isEmpty) {
    return const SpendResolution(reason: '数据未就绪：消耗声明缺 table/row');
  }
  String rowKey;
  try {
    rowKey = evalTemplate(rule.row, <String, Object?>{
      'arg': args,
      'item': itemVars,
      'info': info,
    });
  } on Object catch (e) {
    return SpendResolution(
      reason: '数据未就绪：行模板 ${rule.row} 求值失败（$e）',
    );
  }
  final table = tables(rule.table);
  if (table is! Map) {
    return SpendResolution(rowKey: rowKey, reason: '数据未就绪：缺 ${rule.table} 表');
  }
  final row = table[rowKey] ?? table[int.tryParse(rowKey) ?? -1];
  if (row is! Map) {
    return SpendResolution(
      rowKey: rowKey,
      reason: '数据未就绪：${rule.table} 缺 $rowKey 行',
    );
  }
  final raw = itemNeedsOf(row);
  if (raw.isEmpty) {
    return SpendResolution(rowKey: rowKey, scope: rule.scope);
  }
  final prop = tables('Prop');
  final expectedName = '${itemVars['name'] ?? ''}'.trim();
  final needs = <ItemNeed>[];
  for (final n in raw) {
    final alts = <String>[];
    for (final a in n.alternatives) {
      final id = resolveArchiveId(
        prop,
        a,
        expectedName: expectedName.isEmpty ? null : expectedName,
      );
      if (id == null) {
        return SpendResolution(
          rowKey: rowKey,
          reason: '数据未就绪：${rule.table}.$rowKey 的道具 $a 在 Prop 表里对应不上',
        );
      }
      alts.add(id);
    }
    if (alts.isEmpty) continue;
    needs.add((alternatives: alts, count: n.count));
  }
  return SpendResolution(needs: needs, scope: rule.scope, rowKey: rowKey);
}

/// 把配置里的道具编号换成**存档里的键**（9 位）。
///
/// `Wing.consume_subType = 50515057` 是 `Prop` 行内的 8 位真 id，存档里存的却是
/// 9 位键 `101030001`。反查不到 / 命中多行且名字也不能唯一化 → **null**
/// （调用方判「数据未就绪」）。
///
/// 多行是真实存在的：`50515057` 同时被 `101030001`「燕之翼」和
/// `101030129`「青雀凝华」复用 —— 所以不能"取第一个"。
String? resolveArchiveId(
  Object? propTable,
  String rawId, {
  String? expectedName,
}) {
  final id = rawId.trim();
  if (id.isEmpty) return null;
  if (propTable is! Map) return id; // 没有表 → 原样交给服务端，不静默改写
  if (propTable.containsKey(id)) return id;

  final hits = <String, Map>{};
  for (final e in propTable.entries) {
    final v = e.value;
    if (v is! Map) continue;
    if ('${v['id']}' == id) hits['${e.key}'] = v;
  }
  if (hits.length == 1) return hits.keys.first;
  if (hits.isEmpty) return null;

  final name = (expectedName ?? '').trim();
  if (name.isNotEmpty) {
    final byName = hits.entries
        .where((e) => '${e.value['name'] ?? ''}'.trim() == name)
        .map((e) => e.key)
        .toList();
    if (byName.length == 1) return byName.first;
  }
  return null;
}

/// 道具 id 的「另一种写法」（8 ↔ 9 位）；查不到 → null。
///
/// 白名单匹配用：`spends` 里是 9 位，配置里可能给 8 位，两边都要能认。
String? Function(String itemId) altIdResolver(Object? propTable) =>
    (itemId) {
      if (propTable is! Map) return null;
      if (propTable.containsKey(itemId)) return null; // 本身就是键
      for (final e in propTable.entries) {
        final v = e.value;
        if (v is! Map) continue;
        if ('${v['id']}' == itemId) return null; // 8 位 → 多义，交给 resolveArchiveId
        if ('${e.key}' == itemId) {
          final inner = '${v['id']}';
          return inner == itemId ? null : inner;
        }
      }
      return null;
    };

/// 道具属于材料袋还是消耗品袋（`Prop.isConsume`）；查不到 → null。
BagClass? Function(String itemId) classResolver(Object? propTable) =>
    (itemId) => bagClassOf(propTable, itemId);

// ---------------------------------------------------------------------------
// 行模板求值（只支持 `${...}` 插值 + 加减 + 字符串拼接）
// ---------------------------------------------------------------------------

/// 模板求值：`${2000 + info.bag.itemBagMax}` → `2018`。
///
/// 支持：点号路径（`arg.cfg.series`）、整数字面量、`+` / `-`、
/// 以及"有字符串参与就拼串"（`${a}_${b}` 里的 `_` 是模板字面量）。
/// 其它语法（括号、乘除、函数调用）一律抛错 —— **宁可判不了也不猜**。
String evalTemplate(String tpl, Map<String, Object?> vars) {
  final buf = StringBuffer();
  var i = 0;
  while (i < tpl.length) {
    final start = tpl.indexOf(r'${', i);
    if (start < 0) {
      buf.write(tpl.substring(i));
      break;
    }
    buf.write(tpl.substring(i, start));
    final end = tpl.indexOf('}', start);
    if (end < 0) throw FormatException('模板 \$ 大括号未闭合：$tpl');
    final expr = tpl.substring(start + 2, end);
    final v = evalExpr(expr, vars);
    buf.write(v is num ? '$v' : '$v');
    i = end + 1;
  }
  return buf.toString();
}

/// 求一个简单表达式：若干个「数字 / 路径」用 `+` / `-` 连接。
Object? evalExpr(String expr, Map<String, Object?> vars) {
  final terms = _splitTerms(expr);
  if (terms.isEmpty) throw FormatException('空表达式：$expr');
  Object? acc;
  for (final t in terms) {
    final v = _valueOf(t.text, vars);
    final sign = t.sign;
    if (acc == null) {
      acc = sign < 0 ? _neg(v) : v;
      continue;
    }
    if (acc is num && v is num) {
      acc = sign < 0 ? acc - v : acc + v;
    } else {
      // 有字符串参与 → 拼接（`-` 对字符串无意义，按 + 处理并保留符号）
      acc = '$acc${sign < 0 ? '-' : ''}$v';
    }
  }
  return acc;
}

Object? _neg(Object? v) {
  if (v is num) return -v;
  final s = '$v';
  final n = int.tryParse(s);
  return n == null ? '-$s' : -n;
}

List<({int sign, String text})> _splitTerms(String expr) {
  final out = <({int sign, String text})>[];
  final buf = StringBuffer();
  var sign = 1;
  var started = false;
  void flush() {
    final t = buf.toString().trim();
    if (t.isNotEmpty) out.add((sign: sign, text: t));
    buf.clear();
  }

  for (var i = 0; i < expr.length; i++) {
    final c = expr[i];
    if ((c == '+' || c == '-') && started) {
      flush();
      sign = c == '-' ? -1 : 1;
      continue;
    }
    if (c == '-' && !started) {
      sign = -1;
      continue;
    }
    buf.write(c);
    if (c.trim().isNotEmpty) started = true;
  }
  flush();
  return out;
}

Object? _valueOf(String text, Map<String, Object?> vars) {
  final t = text.trim();
  final asNumber = int.tryParse(t);
  if (asNumber != null) return asNumber;
  final parts = t.split('.');
  Object? cur = vars;
  for (final p in parts) {
    if (cur is Map) {
      cur = cur.containsKey(p) ? cur[p] : null;
    } else {
      cur = null;
    }
    if (cur == null) throw FormatException('变量 $t 取不到（缺 $p）');
  }
  if (cur is num) return cur;
  final s = '$cur';
  if (s.isEmpty) throw FormatException('变量 $t 为空');
  return s;
}

/// 消耗声明的两种形态（`TaskInfo.spends`）。
///
/// 只分两种：**表驱动**（引擎在跑之前统一取料）和**明确不花**（守卫放行）。
/// 依赖运行时选中值才拿得到的需求，任务在 run 内部调 `ctx.ensureItemNeeds`
/// —— 走的仍是同一条取料通道，只是由任务按自己的时机发起。
enum SpendKind {
  /// 显式表态：不花背包道具。
  none,

  /// 表驱动：按 `routes` 去 `spend.json` 查。
  table,

  /// 运行时算：数量取决于"背包 + 仓库现在有多少"（消耗品使用 / 开格 / 药园），
  /// 由任务在 run 内部调 `ctx.ensureItemNeeds` —— 走的仍是同一条取料通道。
  runtime,
}

/// 一个任务「要花什么」的声明（`null` = 没表态，守卫会红）。
class SpendSpec {
  const SpendSpec.none() : kind = SpendKind.none;

  const SpendSpec.table() : kind = SpendKind.table;

  const SpendSpec.runtime() : kind = SpendKind.runtime;

  final SpendKind kind;
}
