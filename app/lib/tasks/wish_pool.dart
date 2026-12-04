import 'dart:math' as math;

import '../core/util.dart';
import '../domain/mirror.dart';
import 'task.dart';

/// 「许愿池」—— 每天按用户设定的**优先级清单**许愿。
///
/// 官方机制（反编译源码 + `Tips` 表确认，2026-10-20）：
/// * **每天** 24 点结算，奖励只保留一天（`Tips[538]`）；每天可选 **3 个不同池**
///   （`Tips[538]` / `Tips[540]`、`WishCommon.wishMax=3`）。
/// * 客户端打开面板时读 `scene.activityHandler.getWishPoolInfo {}`
///   （`WishPoolProxy.as:266-276`），回包 `{curKey,lastKey,cur,last}`。
/// * 每个池的已许次数在 `everyWeekSetting.wish[curKey].pos{pos:次数}`
///   （`WishPoolProxy.as:73-82`；存储桶名字叫 everyWeek，但 `curKey` 每天换）。
/// * 单池上限 = `ceil(角色等级 / Wish.wishCount) - 2`，夹到 `1..WishCommon.maxLevel`
///   （`WPItem.as:82-88`）；单次消耗 = `consume_count.split(",")[该池已许次数]`
///   （`WPItem.as:95`），扣灵魂。
/// * 许愿 = `scene.activityHandler.wish {wishId}`
///   （`WishPoolProxy.as:278-290`）；回包带最新 `wishData` 与 `everyWeekSetting`。
/// * 昨日奖励 = `lastKey` 的 `pos` 非空且还没有 `reward` 字段
///   （`WishPoolProxy.as:131-143`）→ `scene.activityHandler.getWishReward {}`。
///
/// **用户口径（2026-10-20）**：只许「优先级列表」里的道具；不在列表里的池
/// **即使当天 3 个池没用满也不碰**。优先级按 `Wish.des`（大愿望道具名）匹配。
const List<String> wishPoolRoutes = <String>[
  'scene.activityHandler.getWishPoolInfo',
  'scene.activityHandler.wish',
  'scene.activityHandler.getWishReward',
];

class WishPoolTask implements Task {
  const WishPoolTask();

  @override
  TaskInfo get info => const TaskInfo(
        type: 'wish_pool',
        title: '许愿池',
        description: '按优先级许愿，每天最多3个池，昨日奖励自动领',
        group: '每日',
        sub: '每日玩法',
        routes: wishPoolRoutes,
        // 许愿本身不加背包；昨日奖励由服务端决定发什么。
        bagRewards: BagRewards.deferred(),
        params: <TaskParam>[],
        paramsFor: wishPoolParams,
        // 不做「不可执行」门槛：没配置时在配置弹窗点确定就提示（用户 2026-10-20）。
        statusCopy: TaskStatusCopy.plain,
      );

  @override
  Future<TaskResult> run(TaskContext ctx) => runWishPool(ctx);
}

/// 配置参数：优先级清单（昨日奖励**默认领取**，不做配置项）。
///
/// 左栏「清单列表」= `Wish` 热表里全部可能出现的道具（按池对分组）；
/// 右栏「优先级列表」= 用户选中的顺序。只有右栏里的道具才会被许愿。
List<TaskParam> wishPoolParams(DailyContext ctx) {
  final candidates = wishCandidates(ctx.tables?.call('Wish'));
  final labels = <String>[for (final c in candidates) c.des];
  final values = <Object?>[for (final c in candidates) c.des];
  final groups = <String>[for (final c in candidates) c.group];
  return <TaskParam>[
    TaskParam(
      key: 'priority',
      label: '优先级',
      kind: TaskParamKind.order,
      wide: true,
      options: labels,
      optionValues: values,
      optionGroups: groups,
      hint: '只有加入优先级列表的道具才会许愿；不在列表里的池不碰（哪怕今天 3 个池没用满）',
      validator: (v) =>
          wishPriorityOf(v['priority']).isEmpty ? '请把要许愿的道具加入优先级列表' : null,
    ),
  ];
}

/// 一个「清单候选道具」：`Wish.des`（大愿望道具名）+ 它所在的池对分组。
class WishCandidate {
  const WishCandidate(this.des, this.group);

  final String des;
  final String group;
}

/// `Wish` 热表 → 去重后的道具清单（按池对分组）。
///
/// 只收 `unionType == 0`（世界池）或 `11..14`（阵营池）的行；`des` 为空跳过。
/// 当前版本 210 行 → 34 个不同道具名。
List<WishCandidate> wishCandidates(Object? table) {
  if (table is! Map) return const <WishCandidate>[];
  final byDes = <String, String>{}; // des -> group
  for (final v in table.values) {
    if (v is! Map) continue;
    final des = '${v['des'] ?? ''}'.trim();
    if (des.isEmpty) continue;
    final unionType = asInt(v['unionType'], orElse: 0);
    if (unionType != 0 && (unionType < 11 || unionType > 14)) continue;
    byDes.putIfAbsent(des, () => _poolPairGroup('${v['name'] ?? ''}'));
  }
  const order = <String>['明目 · 因缘', '清心 · 善果', '彻悟 · 轮回', '无量 · 圆满', '其他'];
  final out = <WishCandidate>[
    for (final e in byDes.entries) WishCandidate(e.key, e.value),
  ];
  out.sort((a, b) {
    final ga = order.indexOf(a.group);
    final gb = order.indexOf(b.group);
    final g = (ga < 0 ? order.length : ga).compareTo(
      gb < 0 ? order.length : gb,
    );
    return g != 0 ? g : a.des.compareTo(b.des);
  });
  return out;
}

String _poolPairGroup(String pool) => switch (pool) {
      '明目池' || '因缘池' => '明目 · 因缘',
      '清心池' || '善果池' => '清心 · 善果',
      '彻悟池' || '轮回池' => '彻悟 · 轮回',
      '无量池' || '圆满池' => '无量 · 圆满',
      _ => '其他',
    };

/// 参数里的优先级清单（`List<String>`）；认不出 → 空。
List<String> wishPriorityOf(Object? value) {
  if (value is! List) return const <String>[];
  return <String>[
    for (final e in value)
      if ('$e'.trim().isNotEmpty) '$e'.trim(),
  ];
}

/// 今日开放的一个许愿池格子。
class WishCell {
  const WishCell({
    required this.id,
    required this.pos,
    required this.des,
    required this.pool,
    required this.row,
  });

  /// 服务端格子 id（`wish` 请求体的 `wishId`）。
  final Object? id;
  final int pos;

  /// 大愿望道具名（`Wish.des`），优先级按它匹配。
  final String des;
  final String pool;

  /// 对应的 `Wish` 配置行。
  final Map<Object?, Object?> row;
}

/// `cur` 回包 → 可见池（世界池 + 本阵营池），每页最多 4 个（对齐 `WPWorldView`）。
///
/// `cur` 可能是 List，也可能是 `{pos: cell}` 的 Map（服务端两种都出现过）。
List<WishCell> wishVisibleCells(Object? cur, Object? cfg, int camp) {
  if (cfg is! Map) return const <WishCell>[];
  final raw = _rawCells(cur);
  final world = <WishCell>[];
  final ownCamp = <WishCell>[];
  final seen = <int>{};
  for (final c in raw) {
    final wish = wishRowOf(cfg, c.id);
    if (wish == null) continue;
    final unionType = asInt(wish['unionType'], orElse: 0);
    final isWorld = unionType == 0;
    final isCamp = camp > 0 && unionType > 10 && unionType - 10 == camp;
    if (!isWorld && !isCamp) continue;
    final pos = asInt(wish['wishPos'], orElse: -1);
    if (pos < 0 || !seen.add(pos)) continue;
    final cell = WishCell(
      id: c.id,
      pos: pos,
      des: '${wish['des'] ?? ''}',
      pool: '${wish['name'] ?? ''}',
      row: wish,
    );
    if (isWorld) {
      world.add(cell);
    } else {
      ownCamp.add(cell);
    }
  }
  world.sort((a, b) => a.pos.compareTo(b.pos));
  ownCamp.sort((a, b) => a.pos.compareTo(b.pos));
  return <WishCell>[...world.take(4), ...ownCamp.take(4)];
}

/// `Wish` 表查行：优先按**表键**（官方 `Unify.vo(id,"Wish")` 就是按字典键取），
/// 查不到再按行内 `id` 兜底（新版本两套 id 并存）。
Map<Object?, Object?>? wishRowOf(Object? table, Object? id) {
  if (table is! Map || id == null) return null;
  final direct = table['$id'] ?? table[id];
  if (direct is Map) return direct.cast<Object?, Object?>();
  for (final v in table.values) {
    if (v is Map && '${v['id'] ?? ''}' == '$id') {
      return v.cast<Object?, Object?>();
    }
  }
  return null;
}

/// 单池可许次数：`ceil(角色等级 / wishCount) - 2`，夹到 `1..maxLevel`。
int wishPerPoolLimit(int roleLevel, int wishCount, int maxLevel) {
  final divisor = wishCount > 0 ? wishCount : 10;
  final raw = (roleLevel / divisor).ceil() - 2;
  final cap = maxLevel > 0 ? maxLevel : 10;
  return raw.clamp(1, cap);
}

/// 某池第 [used] 次许愿的灵魂消耗；配置缺这一档 → null。
int? wishCostAt(Map<Object?, Object?> row, int used) {
  final parts = '${row['consume_count'] ?? ''}'
      .split(',')
      .map((s) => int.tryParse(s.trim()))
      .whereType<int>()
      .toList(growable: false);
  if (used < 0 || used >= parts.length) return null;
  return parts[used];
}

/// 某一期的许愿记录节点（`everyWeekSetting.wish[key]`）；没有 → null。
Map<Object?, Object?>? wishNodeOf(Object? everyWeekSetting, String key) {
  if (everyWeekSetting is! Map || key.isEmpty) return null;
  final wish = everyWeekSetting['wish'];
  if (wish is! Map) return null;
  final node =
      wish[key] ?? (int.tryParse(key) != null ? wish[int.parse(key)] : null);
  return node is Map ? node.cast<Object?, Object?>() : null;
}

/// 某一期已许的池：`pos → 次数`。没有该期记录 → null（不是空 map）。
Map<int, int>? wishPosCountsOf(Object? everyWeekSetting, String key) {
  final node = wishNodeOf(everyWeekSetting, key);
  if (node == null) return null;
  final pos = node['pos'];
  final out = <int, int>{};
  if (pos is Map) {
    for (final e in pos.entries) {
      final p = int.tryParse('${e.key}');
      if (p != null) out[p] = asInt(e.value);
    }
  }
  return out;
}

/// 某一期是否已经领过奖励（节点里有 `reward` 键）。
bool wishHasReward(Object? everyWeekSetting, String key) =>
    wishNodeOf(everyWeekSetting, key)?.containsKey('reward') ?? false;

/// 今日许愿状态（**只读服务端快照**，不落盘）。
///
/// 依据：`ctx.wishPool`（`getWishPoolInfo` 的 `curKey/lastKey/cur/last`）+
/// 存档镜像 `everyWeekSetting.wish`（已许次数 / 昨日是否已领）。
///
/// * [remaining] = 今天还能许的次数（有优先级清单就只算清单命中的池；没有清单
///   就按今日开放的全部池算，至少让芯片能提示「还能许几次」）；
/// * [claimable] = 昨日有许愿记录且还没领奖；
/// * [completed] = 有快照，且既没有可许次数也没有可领奖励。
({bool known, bool completed, int remaining, bool claimable}) wishPoolStatus(
  DailyContext ctx,
) {
  final fact = ctx.wishPool;
  final cfg = ctx.tables?.call('Wish');
  if (fact == null || cfg is! Map) {
    return (
      known: false,
      completed: false,
      remaining: 0,
      claimable: false,
    );
  }
  final curKey = '${fact['curKey'] ?? ''}';
  final cur = fact['cur'];
  if (curKey.isEmpty || (cur is! List && cur is! Map)) {
    return (
      known: false,
      completed: false,
      remaining: 0,
      claimable: false,
    );
  }
  final params = ctx.stepParamsByType['wish_pool'] ??
      (ctx.stepParams.isNotEmpty ? ctx.stepParams : const <String, Object?>{});
  final priority = wishPriorityOf(params['priority']);
  final lastKey = '${fact['lastKey'] ?? ''}';
  final everyWeek = <String, Object?>{'wish': ctx.everyWeek['wish']};
  final counts = wishPosCountsOf(everyWeek, curKey) ?? <int, int>{};
  final commonRaw = ctx.tables?.call('WishCommon');
  final common = commonRaw is Map ? commonRaw['1'] : null;
  final wishMax = asInt(common is Map ? common['wishMax'] : null, orElse: 3);
  final maxLevel = asInt(common is Map ? common['maxLevel'] : null, orElse: 10);

  final lastNode = wishNodeOf(everyWeek, lastKey);
  final lastPos = lastNode?['pos'];
  final claimable = lastKey.isNotEmpty &&
      lastPos is Map &&
      lastPos.isNotEmpty &&
      !wishHasReward(everyWeek, lastKey);

  final visible = wishVisibleCells(fact['cur'], cfg, ctx.leagueCamp);
  final rank = <String, int>{
    for (var i = 0; i < priority.length; i++) priority[i]: i,
  };
  final matched = priority.isEmpty
      ? visible
      : <WishCell>[
          for (final c in visible)
            if (rank.containsKey(c.des)) c,
        ];
  var slotsLeft = math.max(0, wishMax - counts.length);
  var remaining = 0;
  for (final c in matched) {
    final limit = wishPerPoolLimit(
      ctx.roleLevel > 0 ? ctx.roleLevel : ctx.slot.roleLevel,
      asInt(c.row['wishCount'], orElse: 10),
      maxLevel,
    );
    final used = counts[c.pos] ?? 0;
    if (used > 0) {
      remaining += math.max(0, limit - used);
    } else if (slotsLeft > 0) {
      remaining += limit;
      slotsLeft--;
    }
  }
  return (
    known: true,
    completed: remaining == 0 && !claimable,
    remaining: remaining,
    claimable: claimable,
  );
}

/// 执行入口（导出给单测）。
Future<TaskResult> runWishPool(TaskContext ctx) async {
  final priority = wishPriorityOf(ctx.params['priority']);
  if (priority.isEmpty) {
    return TaskResult.fail('未设置优先级清单，无法许愿');
  }
  final cfgRaw = ctx.tables?.call('Wish');
  if (cfgRaw is! Map) return TaskResult.fail('缺 Wish 配置表');
  final cfg = cfgRaw.cast<Object?, Object?>();
  final commonRaw = ctx.tables?.call('WishCommon');
  final common = commonRaw is Map ? commonRaw['1'] : null;
  final wishMax = asInt(common is Map ? common['wishMax'] : null, orElse: 3);
  final maxLevel = asInt(common is Map ? common['maxLevel'] : null, orElse: 10);
  final roleLevel = (ctx.daily?.roleLevel ?? 0) > 0
      ? ctx.daily!.roleLevel
      : (ctx.daily?.slot.roleLevel ?? 0);
  final camp = ctx.daily?.leagueCamp ?? 0;

  final raw = await call(ctx, 'scene.activityHandler.getWishPoolInfo');
  final body = successBodyOf(raw);
  if (body == null) {
    return TaskResult.fail('许愿池信息获取失败（${serverError(raw) ?? '无有效回包'}）');
  }
  final curKey = '${body['curKey'] ?? ''}';
  final lastKey = '${body['lastKey'] ?? ''}';
  if (curKey.isEmpty) return TaskResult.fail('许愿池信息不完整（缺 curKey）');

  var everyWeek = body['everyWeekSetting'];
  if (everyWeek is! Map) {
    everyWeek = <String, Object?>{'wish': ctx.daily?.everyWeek['wish']};
  }
  var counts = wishPosCountsOf(everyWeek, curKey) ?? <int, int>{};
  var usedPools = counts.length;
  var spirit = ctx.daily?.spirit ?? 0;
  final spiritKnown = ctx.daily?.spiritKnown ?? false;

  final cells = wishVisibleCells(body['cur'], cfg, camp);
  final rank = <String, int>{
    for (var i = 0; i < priority.length; i++) priority[i]: i,
  };
  final ranked = <WishCell>[
    for (final c in cells)
      if (rank.containsKey(c.des)) c,
  ]..sort((a, b) {
      final d = rank[a.des]!.compareTo(rank[b.des]!);
      return d != 0 ? d : a.pos.compareTo(b.pos);
    });

  if (ranked.isEmpty) {
    final claimed = await _claimPrev(ctx, everyWeek, lastKey);
    final msg = '今日开放池中没有优先道具，未许愿'
        '${claimed ? '；已领昨日奖励' : ''}';
    if (ctx.failures.isNotEmpty) {
      return TaskResult.fail('$msg；${ctx.summarize()}');
    }
    return TaskResult.ok(msg);
  }

  var wished = 0;
  final done = <String, int>{};
  String? stop;

  outer:
  for (final c in ranked) {
    final already = counts.containsKey(c.pos);
    if (!already && usedPools >= wishMax) {
      stop ??= '今日已选满 $wishMax 个池';
      continue;
    }
    final limit = wishPerPoolLimit(
      roleLevel,
      asInt(c.row['wishCount'], orElse: 10),
      maxLevel,
    );
    var used = counts[c.pos] ?? 0;
    while (used < limit) {
      final cost = wishCostAt(c.row, used);
      if (cost == null) {
        stop ??= '${c.des} 缺少第 ${used + 1} 档消耗配置';
        break;
      }
      if (spiritKnown && spirit < cost) {
        stop ??= '灵魂不足（下一次需 $cost）';
        break;
      }
      final rbRaw = await call(
        ctx,
        'scene.activityHandler.wish',
        <String, Object?>{'wishId': c.id},
      );
      final rb = successBodyOf(rbRaw);
      if (rb == null) {
        final why = serverError(rbRaw) ?? '无有效回包';
        ctx.failures.add('scene.activityHandler.wish(${c.id}) → $why');
        stop = '许愿被拒：$why';
        // 被拒后不再发下一条许愿，但**先领昨日奖励**（奖励过期作废）。
        break outer;
      }
      final fresh = wishPosCountsOf(rb['everyWeekSetting'], curKey);
      if (fresh != null && fresh.isNotEmpty) {
        counts = fresh;
        used = counts[c.pos] ?? used + 1;
        counts[c.pos] = used;
      } else {
        used += 1;
        counts[c.pos] = used;
      }
      usedPools = counts.length;
      final spent = -coinDeltaOf(rb, 'spirit');
      spirit = spent > 0 ? spirit - spent : spirit - cost;
      wished++;
      done[c.des] = (done[c.des] ?? 0) + 1;
      everyWeek = rb['everyWeekSetting'] ?? everyWeek;
      ctx.progress(
        label: '许愿池',
        scope: c.des,
        done: usedPools,
        total: wishMax,
        phase: '许愿 $wished 次',
      );
    }
    if (usedPools >= wishMax) stop ??= '今日已选满 $wishMax 个池';
  }

  // 许愿结束（不管有没有许满）：删掉瞬时行，结果由引擎那一条结果行统一报。
  ctx.finishProgress();
  // 领昨日奖励（奖励只保留一天；官方 `hasMyPrevReward`）。
  final claimed = await _claimPrev(ctx, everyWeek, lastKey);

  if (wished == 0) {
    final why = stop ?? '今日没有可继续许愿的优先池';
    if (ctx.failures.isNotEmpty) {
      return TaskResult.fail('未许愿：$why；${ctx.summarize()}');
    }
    return TaskResult.ok('未许愿：$why');
  }
  final detail = done.entries.map((e) => '${e.key} ${e.value} 次').join('、');
  final gain = ctx.gainedSummary;
  final msg = '许愿 $wished 次（${done.length} 池）：$detail'
      '${stop == null ? '' : '；$stop'}'
      '${claimed ? '；已领昨日奖励' : ''}'
      '${gain == null || gain.isEmpty ? '' : '；获得 $gain'}';
  if (ctx.failures.isNotEmpty) {
    return TaskResult.fail('$msg；${ctx.summarize()}');
  }
  return TaskResult.ok(msg);
}

/// 领昨日奖励：`lastKey` 有许愿记录且还没领过（官方 `hasMyPrevReward`）才发。
/// 返回是否真的领取成功；失败只记 [TaskContext.failures]，不抛。
Future<bool> _claimPrev(
  TaskContext ctx,
  Object? everyWeek,
  String lastKey,
) async {
  if (lastKey.isEmpty) return false;
  final node = wishNodeOf(everyWeek, lastKey);
  final pos = node?['pos'];
  final hasPos = pos is Map && pos.isNotEmpty;
  if (!hasPos || wishHasReward(everyWeek, lastKey)) return false;
  final crRaw = await call(ctx, 'scene.activityHandler.getWishReward');
  final cr = successBodyOf(crRaw);
  if (cr == null) {
    ctx.failures.add(
      'scene.activityHandler.getWishReward → ${serverError(crRaw) ?? '无有效回包'}',
    );
    return false;
  }
  return true;
}

/// `cur` → `(格子 id, 服务端格子对象)`；兼容 List / `{pos: cell}` Map。
List<({Object? id, Map<Object?, Object?> row})> _rawCells(Object? cur) {
  final out = <({Object? id, Map<Object?, Object?> row})>[];
  void add(Object? key, Object? value) {
    if (value is! Map) return;
    final row = value.cast<Object?, Object?>();
    final id = row['id'] ?? key;
    out.add((id: id, row: row));
  }

  if (cur is List) {
    for (final v in cur) {
      add(null, v);
    }
  } else if (cur is Map) {
    for (final e in cur.entries) {
      add(e.key, e.value);
    }
  }
  return out;
}
