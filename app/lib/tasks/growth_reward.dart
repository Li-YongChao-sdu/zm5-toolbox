/// 成长有礼（官方 `growthChallenge` 模块）三个页签的配置 / 存档读取。
///
/// 官方 5 页签聚合（见 `docs/GAME-REF.md` §6）：成长祝福 / **登录奖励** /
/// **新手有礼** / 永久时装 / **成长挑战**。本文件只放后三个的数据层
/// （成长祝福与永久时装已有 `growth_blessing` / `daily_task_gift` 两条任务）。
///
/// 全部纯读取：不发包、不猜。表 / 存档缺了就返回 null / 空列表，调用方不表态。
library;

import '../core/util.dart';
import '../game/archive.dart';
import 'daily_task.dart';

// ---------------------------------------------------------------------------
// 成长挑战（官方 `GrowthManager` / `GrowthChallengeReward`）
// ---------------------------------------------------------------------------

/// `GrowthHelper[1]` 行（单行表，表键 `1`）；读不到 → null。
Map? growthHelperRow(Object? table) {
  if (table is! Map) return null;
  final row = table['1'] ?? table[1];
  return row is Map ? row : null;
}

/// 成长挑战等级：`GrowthHelper.oneGrowthMoney`（`;` 分隔的阈值表）按 `exp` 落档，
/// 封顶 `levelMax`。
///
/// 官方 `GrowthManager.updateLevel`：`Unify.getExpIndex(oneGrowthMoney.split(";"), exp)`
/// —— `exp >= 最后一个阈值` → 档数 = 阈值个数；否则第一个 `exp < 阈值` 的下标。
/// 阈值表读不出 → 0（判不了，调用方据此不领）。
int growthChallengeLevel(String oneGrowthMoney, int exp, int levelMax) {
  final list = <int>[];
  for (final s in oneGrowthMoney.split(';')) {
    final v = int.tryParse(s.trim());
    if (v != null) list.add(v);
  }
  if (list.isEmpty) return 0;
  var idx = exp >= list.last
      ? list.length
      : list.indexWhere((v) => exp < v);
  if (idx < 0) idx = list.length;
  if (levelMax > 0 && idx > levelMax) idx = levelMax;
  return idx;
}

/// 成长挑战存档快照（`info.growthChallenge` + `GrowthHelper`）。
class GrowthChallengeSnapshot {
  const GrowthChallengeSnapshot({
    required this.lv,
    required this.exp,
    required this.level,
    required this.levelMax,
    required this.oneGrowthMoney,
    required this.claimed,
    required this.endTimeMs,
  });

  /// 已购档位（`growthChallenge.lv`）：1 = 只有免费档；2 = 付费档也已解锁。
  /// 官方 `GrowthManager.getHasMoreWelfare(type)` 就是 `lv >= type`。
  final int lv;

  /// 当前成长值（`growthChallenge.exp`）。
  final int exp;

  /// 当前等级（按 `oneGrowthMoney` 折算，封顶 [levelMax]）。
  final int level;

  /// 等级上限（`GrowthHelper.levelMax`）。
  final int levelMax;

  /// 每级阈值（`GrowthHelper.oneGrowthMoney`，`;` 分隔原文）。
  final String oneGrowthMoney;

  /// 已领等级奖励 id（`growthChallenge.rewards` 的键）。
  final Set<int> claimed;

  /// 活动截止时间（`growthChallenge.endTime`，毫秒；0 = 没下发）。
  final int endTimeMs;

  /// 换一个成长值重新算等级（同一轮里领完任务后 `give` 涨了 exp 用）。
  GrowthChallengeSnapshot withExp(int newExp) => GrowthChallengeSnapshot(
    lv: lv,
    exp: newExp,
    level: growthChallengeLevel(oneGrowthMoney, newExp, levelMax),
    levelMax: levelMax,
    oneGrowthMoney: oneGrowthMoney,
    claimed: claimed,
    endTimeMs: endTimeMs,
  );
}

/// 成长挑战快照；缺 `info.growthChallenge` / `GrowthHelper.oneGrowthMoney` → null（不猜）。
GrowthChallengeSnapshot? growthChallengeSnapshot(DailyContext ctx) {
  final gc = ctx.growthChallenge;
  if (gc is! Map) return null;
  final helper = growthHelperRow(ctx.tables?.call('GrowthHelper'));
  if (helper == null) return null;
  final one = '${helper['oneGrowthMoney'] ?? ''}'.trim();
  if (one.isEmpty || one == 'null') return null;
  final levelMax = asInt(helper['levelMax']);
  final exp = asInt(gc['exp']);
  return GrowthChallengeSnapshot(
    lv: asInt(gc['lv']),
    exp: exp,
    level: growthChallengeLevel(one, exp, levelMax),
    levelMax: levelMax,
    oneGrowthMoney: one,
    claimed: _intKeys(gc['rewards']),
    endTimeMs: asInt(gc['endTime']),
  );
}

/// 成长挑战的一条等级奖励（`GrowthChallengeReward` 行）。
class GrowthRewardRow {
  const GrowthRewardRow({
    required this.id,
    required this.level,
    required this.levelType,
    required this.row,
  });

  /// 奖励 id（`levelType*1000 + level`，如 `1001` / `2001`；领奖路由的入参）。
  final int id;

  /// 档位号（第 N 档）。
  final int level;

  /// 档位类型：1 = 免费档；2 = 付费档（官方 `getHasMoreWelfare(2)`）。
  final int levelType;

  /// 配置行（`type/subType/count` 就是奖励内容）。
  final Map row;
}

/// `GrowthChallengeReward` 表全部等级奖励行（按 id 升序）；表缺 → 空。
///
/// 官方 `HW1View` 直接列这张表：`levelType==1` 左列普通、`levelType==2` 右列付费；
/// 档位号取 `HolidayWelfareVo.level`（id 去掉首位，等价于 `id % 1000`）。
List<GrowthRewardRow> growthRewardRows(Object? table) {
  if (table is! Map) return const <GrowthRewardRow>[];
  final out = <GrowthRewardRow>[];
  for (final e in table.entries) {
    final v = e.value;
    if (v is! Map) continue;
    final id = asInt(v['id'], orElse: int.tryParse('${e.key}') ?? -1);
    if (id <= 0) continue;
    final level = asInt(v['level'], orElse: id % 1000);
    final levelType = asInt(v['levelType'], orElse: id ~/ 1000);
    if (level <= 0 || levelType <= 0) continue;
    out.add(
      GrowthRewardRow(id: id, level: level, levelType: levelType, row: v),
    );
  }
  out.sort((a, b) => a.id.compareTo(b.id));
  return out;
}

/// 现在**可领**的等级奖励（只领已解锁档：免费档 `lv>=1`、付费档 `lv>=2`）。
///
/// 一条可领 = 档位号 `<= 当前等级`、`lv >= levelType`（付费未解锁不领）、
/// `rewards` 里没有、且行不是空档（`type`/`subType` 不为 `-1`）。
List<GrowthRewardRow> growthChallengeClaimable(
  Object? table,
  GrowthChallengeSnapshot snap,
) {
  final out = <GrowthRewardRow>[];
  for (final r in growthRewardRows(table)) {
    if (r.level > snap.level) continue;
    if (snap.lv < r.levelType) continue;
    if (snap.claimed.contains(r.id)) continue;
    if (!_hasGift(r.row)) continue;
    out.add(r);
  }
  return out;
}

/// 成长挑战任务（`GrowthChallengeTask` 里 `tabLabel==1` 的行 = 任务页签）。
class GrowthTaskRow {
  const GrowthTaskRow({
    required this.qId,
    required this.altId,
    required this.order,
    required this.row,
  });

  final int qId; // 表键（存档 qId 口径）
  final int altId; // 行内 id（兼容口径）
  final int order;
  final Map row;
}

/// 成长挑战任务行（按 `order` 升序）；表缺 → 空。
List<GrowthTaskRow> growthTaskRows(Object? table) {
  if (table is! Map) return const <GrowthTaskRow>[];
  final out = <GrowthTaskRow>[];
  for (final e in table.entries) {
    final v = e.value;
    if (v is! Map) continue;
    if (asInt(v['tabLabel'], orElse: 1) != 1) continue;
    final qId = int.tryParse('${e.key}') ?? -1;
    if (qId <= 0) continue;
    out.add(
      GrowthTaskRow(
        qId: qId,
        altId: asInt(v['id']),
        order: asInt(v['order']),
        row: v,
      ),
    );
  }
  out.sort((a, b) {
    final o = a.order.compareTo(b.order);
    return o != 0 ? o : a.qId.compareTo(b.qId);
  });
  return out;
}

/// 存档里某条成长挑战任务的状态（先按表键查，再按行内 id 查）；没记录 → 0（未开始）。
int growthTaskStatus(DailyContext ctx, GrowthTaskRow r) {
  for (final id in <int>[r.qId, r.altId]) {
    if (id <= 0) continue;
    final q = ctx.questMap[id];
    if (q is Map) return asInt(q['status']);
  }
  return 0;
}

/// 现在可领的成长挑战**任务** qId（`status==2`，升序）。
List<int> growthChallengeTaskClaimIds(DailyContext ctx) {
  final out = <int>[];
  for (final r in growthTaskRows(ctx.tables?.call('GrowthChallengeTask'))) {
    if (growthTaskStatus(ctx, r) != 2) continue;
    out.add(r.qId);
  }
  return out;
}

/// 成长挑战是不是**今天全领完**了（状态芯片的「已完成」与后台 `isFinished` 同一判据）。
///
/// 判据：没有可领的等级奖励、没有可领的任务、没有进行中的任务，且**确实领过**
/// （任务已领 或 奖励已领）——付费档未解锁的不算「没领」（官方 `allRewardGet` 同样
/// 把未购档位排除在外，否则永远完成不了）。
bool growthChallengeAllDone(DailyContext ctx, GrowthChallengeSnapshot snap) {
  final table = ctx.tables?.call('GrowthChallengeReward');
  if (growthChallengeClaimable(table, snap).isNotEmpty) return false;
  final tasks = growthTaskRows(ctx.tables?.call('GrowthChallengeTask'));
  if (tasks.any((r) => growthTaskStatus(ctx, r) == 1)) return false;
  return tasks.any((r) => growthTaskStatus(ctx, r) == 3) ||
      snap.claimed.isNotEmpty;
}

// ---------------------------------------------------------------------------
// 新成长登录有礼（官方 `LoginReward` 表 `landingType==100`）
// ---------------------------------------------------------------------------

/// 新成长登录有礼的 `LandingReward` 行类型（官方 `GCLoginView.getDatas(100)`）。
const int kGrowthLandingType = 100;

/// 当期活动 id：`GrowthHelper[1].growthLandingReward`；缺 → `LandingReward` 行里的
/// `activityId`。都读不到 → null（不猜）。
int? growthLandingActivityId(Object? Function(String)? tables) {
  final helper = growthHelperRow(tables?.call('GrowthHelper'));
  final v = asInt(helper?['growthLandingReward'], orElse: -1);
  if (v > 0) return v;
  final table = tables?.call('LandingReward');
  if (table is! Map) return null;
  for (final e in table.values) {
    if (e is! Map) continue;
    if (asInt(e['landingType'], orElse: -1) != kGrowthLandingType) continue;
    final act = asInt(e['activityId'], orElse: -1);
    if (act > 0) return act;
  }
  return null;
}

/// 登录奖励的一档（[index] = 第几天，1 起）。
class GrowthLandingRow {
  const GrowthLandingRow(this.index, this.row);

  final int index;
  final Map row;
}

/// `LandingReward` 里 `landingType==100` 的 8 档（按 id 升序）。
///
/// 行里带 `activityId` 且能对上 [activityId] 时只取该活动的行（配置里若同时挂着
/// 别的登录活动，不能混进来）；对不上则退回全部同类行。
List<GrowthLandingRow> growthLandingRows(Object? table, int activityId) {
  if (table is! Map) return const <GrowthLandingRow>[];
  final all = <Map>[];
  for (final e in table.values) {
    if (e is! Map) continue;
    if (asInt(e['landingType'], orElse: -1) != kGrowthLandingType) continue;
    all.add(e);
  }
  final same = <Map>[
    for (final e in all)
      if (asInt(e['activityId'], orElse: -1) == activityId) e,
  ];
  final use = same.isEmpty ? all : same;
  use.sort((a, b) => asInt(a['id']).compareTo(asInt(b['id'])));
  return <GrowthLandingRow>[
    for (var i = 0; i < use.length; i++) GrowthLandingRow(i + 1, use[i]),
  ];
}

/// 登录有礼存档快照（`info.landingReward` = `{day, lastGetTime, activeId}`）。
class GrowthLandingSnapshot {
  const GrowthLandingSnapshot({
    required this.activityId,
    required this.day,
    required this.lastGetTimeMs,
    required this.rows,
  });

  final int activityId;

  /// 已领到第几天（0 = 一天都没领）。
  final int day;

  /// 上次领取的毫秒时间戳（官方 `todayIsGetReward` 按「月-日」比较）。
  final int lastGetTimeMs;

  /// 8 档配置行（index = 第几天）。
  final List<GrowthLandingRow> rows;

  int get totalDays => rows.length;
}

/// 登录有礼快照；缺存档 / 活动 id / 配置行 → null（不猜）。
GrowthLandingSnapshot? growthLandingSnapshot(DailyContext ctx) {
  final lr = ctx.landingReward;
  if (lr is! Map) return null;
  final actId = growthLandingActivityId(ctx.tables);
  if (actId == null) return null;
  final rows = growthLandingRows(ctx.tables?.call('LandingReward'), actId);
  if (rows.isEmpty) return null;
  return GrowthLandingSnapshot(
    activityId: actId,
    day: asInt(lr['day']),
    lastGetTimeMs: asInt(lr['lastGetTime']),
    rows: rows,
  );
}

/// 今天领没领（`lastGetTime` 与服务器时间同年同月同日）。
///
/// 官方 `LoginRewardManager.todayIsGetReward` 用 `getMonthDateNum` 比「月-日」，
/// 我们的服务器时间就是唯一时钟，直接比日期等价（且跨年不会误判）。
bool growthLandingTodayClaimed(
  GrowthLandingSnapshot snap,
  DateTime serverTime,
) {
  if (snap.lastGetTimeMs <= 0) return false;
  final t = DateTime.fromMillisecondsSinceEpoch(snap.lastGetTimeMs);
  return t.year == serverTime.year &&
      t.month == serverTime.month &&
      t.day == serverTime.day;
}

/// 现在可领的天号（最多 1 个）：今天没领、且没领满时 = `day + 1`；否则 null。
int? growthLandingClaimableDay(
  GrowthLandingSnapshot snap,
  DateTime serverTime,
) {
  if (growthLandingTodayClaimed(snap, serverTime)) return null;
  if (snap.day >= snap.totalDays) return null;
  return snap.day + 1;
}

// ---------------------------------------------------------------------------
// 新手有礼（官方 `NewPlayerTask`（label 98）+ `GrowthNewPlayerTask`（label 83））
// ---------------------------------------------------------------------------

/// 新手任务表里「没有礼包」的哨兵：真值 `-1`（旧解析器导出成 `268435455`）。
///
/// 官方 `NewPlayerTaskProxy.getDataByDay` 写的是 `shopId == -1`，配置包也是 `-1`；
/// 常量保留旧写法只为兼容旧快照，判定走 `shopId > 0`，两种写法都会被排除。
const int kNewPlayerNoShopId = 268435455;

/// 新手有礼的一条配置行。
class NewPlayerRow {
  const NewPlayerRow({
    required this.qId,
    required this.altId,
    required this.day,
    required this.order,
    required this.gift,
    required this.row,
  });

  final int qId; // 表键（存档 qId 口径）
  final int altId; // 行内 id（兼容口径）
  final int day; // belongDay（第几天）
  final int order;
  final bool gift; // shopId != -1 = 礼包购买行（不领）
  final Map row;
}

/// 新手有礼的配置行（两张表合并，按 `belongDay` / `order` / qId 升序）。
///
/// `NewPlayerTask` 是活动 173 页面的普通版，`GrowthNewPlayerTask` 是成长有礼页签的
/// 成长版；账号存档里是哪套就领哪套 —— 调用方用 [newPlayerRows] 里的 id 集合筛存档。
List<NewPlayerRow> newPlayerRows(DailyContext ctx) {
  final out = <NewPlayerRow>[];
  for (final name in const <String>['NewPlayerTask', 'GrowthNewPlayerTask']) {
    final table = ctx.tables?.call(name);
    if (table is! Map) continue;
    for (final e in table.entries) {
      final v = e.value;
      if (v is! Map) continue;
      final qId = int.tryParse('${e.key}') ?? -1;
      if (qId <= 0) continue;
      final shopId = asInt(v['shopId'], orElse: -1);
      out.add(
        NewPlayerRow(
          qId: qId,
          altId: asInt(v['id']),
          day: asInt(v['belongDay']),
          order: asInt(v['order']),
          // 任务行 = `shopId` 是「无」哨兵；礼包购买行才是 `18001..` 这串真实 shopId
          // （官方 `getDataByDay:126-140` 的 `shopId == -1` 分支，按配置口径换算）。
          gift: shopId > 0 && shopId != kNewPlayerNoShopId,
          row: v,
        ),
      );
    }
  }
  out.sort((a, b) {
    final d = a.day.compareTo(b.day);
    if (d != 0) return d;
    final o = a.order.compareTo(b.order);
    return o != 0 ? o : a.qId.compareTo(b.qId);
  });
  return out;
}

/// 配置行的 id 集合（表键 + 行内 id，两种编号都认）。
Set<int> newPlayerIds(List<NewPlayerRow> rows) => <int>{
  for (final r in rows)
    if (!r.gift) ...<int>[r.qId, if (r.altId > 0) r.altId],
};

/// 存档里的新手有礼任务（`taskClass` 98 / 83 中 id 属于两张新手表的那批）。
List<SavedQuest> newPlayerQuests(DailyContext ctx) {
  final ids = newPlayerIds(newPlayerRows(ctx));
  if (ids.isEmpty) return const <SavedQuest>[];
  return <SavedQuest>[
    for (final q in <SavedQuest>[
      ...questsOfClass(ctx.questMap, 98),
      ...questsOfClass(ctx.questMap, 83),
    ])
      if (ids.contains(q.id)) q,
  ];
}

/// 现在可领的新手有礼任务 qId（`status==2`，升序）。
List<int> newPlayerClaimableIds(DailyContext ctx) => <int>[
  for (final q in newPlayerQuests(ctx))
    if (q.status == 2) q.id,
];

/// 一天的毫秒数（官方 `DateModelManager.oneDayMillisecond`）。
const int kOneDayMilliseconds = 86400000;

/// 新手有礼当前是第几天（对齐官方 `TaskManager.getNewPlayerCurrDay`）。
///
/// 起始时间（镜像顶层 `newPlayerStartTime`）为 0 → 第 1 天；否则按服务器时间
/// 与起始时间的差向上取整。官方界面只显示当天任务，我们批量领要自己算这道闸。
int newPlayerCurrDayOf(DailyContext ctx) {
  final info = ctx.rawInfo;
  final start = info is Map ? asInt(info['newPlayerStartTime'], orElse: 0) : 0;
  if (start <= 0) return 1;
  final diff = ctx.serverTime.millisecondsSinceEpoch - start;
  if (diff <= 0) return 1;
  return (diff / kOneDayMilliseconds).ceil();
}

/// 新手有礼一共几天（官方 `NewPlayerTaskProxy.totalDay` =
/// `Common.newPlayerTask + newPlayerTaskAdd + 1`）；缺配置 → null（判不了）。
int? newPlayerTotalDaysOf(Object? Function(String table)? tables) {
  final row = singleRowOf(tables?.call('Common'));
  if (row == null) return null;
  final base = asInt(row['newPlayerTask'], orElse: 0);
  final add = asInt(row['newPlayerTaskAdd'], orElse: 0);
  final total = base + add + 1;
  return total > 1 ? total : null;
}

/// 新手有礼是否已整体结束：`serverTime > newPlayerStartTime + 总天数 × 一天`。
///
/// 官方入口窗口由 `ToolProxy.as` 现算：[起始时间, 起始时间 + totalDay 天 - 1 秒]，
/// 这里按同一口径判（忽略最后 1 秒）。`getOverMinScoend` 只是界面倒计时，
/// 不用于判定。缺少起始时间 / 总天数 → null（**不猜、不删**）。
bool? newPlayerGiftExpired(DailyContext ctx) {
  final info = ctx.rawInfo;
  if (info is! Map) return null;
  final start = asInt(info['newPlayerStartTime'], orElse: 0);
  if (start <= 0) return null;
  final total = newPlayerTotalDaysOf(ctx.tables);
  if (total == null) return null;
  final end = start + total * kOneDayMilliseconds;
  return ctx.serverTime.millisecondsSinceEpoch > end;
}

/// 真正到了可领取时间的新手任务：[due] 可发包，[locked] 未到天数/等级不够（跳过）。
///
/// 过滤口径对齐官方 `getDataByDay`：配置行 `belongDay ≤ 当前天数` 且
/// 角色等级 ≥ 任务要求等级。配置认不出来的不拦（交给服务端，不凭空丢任务）。
({List<int> due, int locked}) newPlayerDueClaimableIds(DailyContext ctx) {
  final currDay = newPlayerCurrDayOf(ctx);
  final rows = newPlayerRows(ctx);
  final due = <int>[];
  var locked = 0;

  NewPlayerRow? rowOf(int qid) {
    for (final r in rows) {
      if (!r.gift && (r.qId == qid || (r.altId > 0 && r.altId == qid))) {
        return r;
      }
    }
    return null;
  }

  for (final q in newPlayerQuests(ctx)) {
    if (q.status != 2) continue;
    final r = rowOf(q.id);
    if (r == null) {
      due.add(q.id);
      continue;
    }
    if (r.day > currDay) {
      locked++;
      continue;
    }
    final needLevel = asInt(r.row['level'], orElse: 0);
    if (needLevel > 0 && ctx.effectiveRoleLevel < needLevel) {
      locked++;
      continue;
    }
    due.add(q.id);
  }
  return (due: due, locked: locked);
}

// ---------------------------------------------------------------------------

/// 奖励行有没有实际奖励（`type` / `subType` 不为 `-1`、`subType` 非空）。
bool _hasGift(Map row) {
  final type = '${row['type'] ?? ''}'.trim();
  final sub = '${row['subType'] ?? ''}'.trim();
  if (type == '-1' || sub == '-1' || sub.isEmpty || sub == 'null') return false;
  return true;
}

/// `{id: …}` → id 集合（键名宽容解析；非 Map → 空）。
Set<int> _intKeys(Object? v) {
  if (v is! Map) return const <int>{};
  final out = <int>{};
  for (final k in v.keys) {
    final id = int.tryParse('$k');
    if (id != null) out.add(id);
  }
  return out;
}
