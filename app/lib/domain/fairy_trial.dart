/// 「幻兽派遣」（日常页叫「幻兽试炼」）的纯数据模型与算法（无 IO、无 Flutter）。
///
/// 官方依据（反编译源码 `modules/fairySend/` + 配置表 `FairySend` / `FairySendHelp`，
/// 2026-10-27 挖通）：
/// * **3 个槽**（`FairySendHelp.stallNum = 3`），每槽一条任务；每天 **2 次免费刷新**
///   （`refreshDayNum`，整体重摇空闲槽：`FairySendProxy.as` 的 `refresh({"type":0})` 不带槽位号）、
///   **2 次免费派遣**（`sendDayNum`）。第 3 单只能花点券 `buyCollectCount` —— 不做。
/// * 次数口径（`FSendManager.as:124-137`）：剩余 = 配置值 − `EveryDaySetting.fairySendDayNum`
///   / `.fairyRefreshDayNum`，即**当日清零**。
/// * **4 档任务**（`FairySend` 24 行 = 6 个系列 × 4 档）：等级 4/3/2/1 出现概率
///   0.03 / 0.05 / 0.13 / 0.79（`FairySendHelp.probability`），时长 240/120/60/30 分钟（`cd`）。
/// * **存档** `info.fairyCollectData[pos] = {id, reward, fairy, createTime, expiredTime}`
///   （`FSendManager.as:41` `this.data = param1.fairyCollectData`）：
///   `fairy` 为空 且 `expiredTime == 0` = 空闲待派；`expiredTime > 0` = 已派遣，
///   `> now` 进行中、`<= now` **到点可领**（`FairySendModule.updateTime` 的 `00:00:00` 分支）。
///   `reward` 在**派遣时**就定好了 → 派遣前就能读到这一单给什么（偏好打分靠它）。
/// * **领奖会换一条新任务**（2026-10-27 用户确认）= 一次**免费单片重抽**，不花刷新次数。
/// * **幻兽条件**（`FSendManager.select1/select2`）：`condition_1` = 「种类_阶」按配置顺序
///   逐个试、`step >= 阶` 就选它（所以**低阶优先**）；`condition_2` = 第二只的阶门槛，
///   且**不能与第一只同种类**、不能正在被别的槽占用。
///
/// 策略（DP 推导，复算脚本 `tools/fairy_trial_dp.py`）：派遣一单 = 拿价值 + 领奖时免费重抽
/// 那一槽，所以「派 → 领 → 再派」严格优于「先刷后派」（默认权重下 65.9 vs 55.6）。
/// 阈值不写死：由 [fairyTrialPlanOf] 用当前偏好权重现场算 20 种棋盘 × 3 × 3 的 DP。
library;

import 'dart:math' as math;

import '../core/util.dart';

/// 官方路由（`modules/fairySend/model/FairySendProxy.as:22-48`）。
const String kFairyTrialCollectRoute = 'scene.fairyHandler.collect';
const String kFairyTrialClaimRoute = 'scene.fairyHandler.getCollectReward';
const String kFairyTrialRefreshRoute = 'scene.fairyHandler.refreshCollectTask';

/// 任务会用到的全部路由（`TaskInfo.routes`）。
const List<String> fairyTrialRoutes = <String>[
  kFairyTrialCollectRoute,
  kFairyTrialClaimRoute,
  kFairyTrialRefreshRoute,
];

/// 固定 3 个槽（`FairySendHelp.stallNum`；配置读不到时的兜底）。
const int kFairyTrialSlots = 3;

/// 每天免费派遣 / 刷新次数（`FairySendHelp.sendDayNum` / `refreshDayNum` 兜底）。
const int kFairyTrialSendPerDay = 2;
const int kFairyTrialRefreshPerDay = 2;

/// 活动行（`Activity[96]`「幻兽派遣」，`underTime` 到 2115 年 = 常驻）。
const int kFairyTrialActivityId = 96;

/// 结算（每天 0 点）前留的余量：到点领奖是本地钟推的，差几秒很正常。
const int kFairyTrialClaimMarginMs = 10 * 60 * 1000;

/// 奖励偏好的**默认**顺序（用户 2026-10-27 拍板）：
/// S-一级宝石盒 / A-妖元 / A-幻之精华 / B-天清气 / B-地浊气 / C-土灵参 / 火灵参 / 风灵参 / 水灵参。
///
/// 分值 = `长度 - 位置`（第 1 位最高），所以「越靠前越值钱」；用户只调顺序、不改数字。
const List<String> kFairyTrialDefaultOrder = <String>[
  '101098001', // S 一级宝石盒
  '101035001', // A 妖元
  '101035002', // A 幻之精华
  '101042005', // B 天清气
  '101042006', // B 地浊气
  '101042001', // C 土灵参
  '101042002', // C 火灵参
  '101042003', // C 风灵参
  '101042004', // C 水灵参
];

/// 道具名兜底（`Prop` 表读不到时用；界面不能露 id）。
const Map<String, String> kFairyTrialPropNames = <String, String>{
  '101098001': '一级宝石盒',
  '101035001': '妖元',
  '101035002': '幻之精华',
  '101042005': '天清气',
  '101042006': '地浊气',
  '101042001': '土灵参',
  '101042002': '火灵参',
  '101042003': '风灵参',
  '101042004': '水灵参',
  '101037001': '速通水晶',
  '101012001': '灵魂药水',
};

/// 道具 → 等级字样兜底（配置表没加载时界面也要显示 S/A/B/C）。
///
/// 官方口径：`Reward[8001~8009].subType` 的第一项是主道具，`FairySend` 里
/// 挂在 `level` 4/3/2/1 的 `rewardId` 上 —— 所以等级是「这条奖励属于哪一档任务」，
/// 不是按数量猜的。配置在的时候走 [fairyTrialGradeOfProp] 现查，这张表只是兜底。
const Map<String, String> kFairyTrialPropGrades = <String, String>{
  '101098001': 'S',
  '101035001': 'A',
  '101035002': 'A',
  '101042005': 'B',
  '101042006': 'B',
  '101042001': 'C',
  '101042002': 'C',
  '101042003': 'C',
  '101042004': 'C',
};

/// 这件奖励属于哪一档（`S`/`A`/`B`/`C`）：先按 `FairySend` + `Reward` 现查
/// （配置改了会自动跟着变），查不到用 [kFairyTrialPropGrades] 兜底，都没有返回 ''。
String fairyTrialGradeOfProp(
  String propId, {
  Object? taskTable,
  Object? rewardTable,
}) {
  for (final t in fairyTrialTasks(taskTable)) {
    for (final rid in t.rewardIds) {
      if (fairyTrialRewardMainProp(rewardTable, rid) == propId) return t.grade;
    }
  }
  return kFairyTrialPropGrades[propId] ?? '';
}

// ---------------------------------------------------------------------------
// 槽位
// ---------------------------------------------------------------------------

/// 一条奖励明细（存档 `reward[]` 里的一项）。
class FairyTrialItem {
  const FairyTrialItem({required this.propId, required this.count});

  final String propId;
  final int count;

  @override
  String toString() => '$propId×$count';
}

/// 一个槽（`info.fairyCollectData[pos]`）。
class FairyTrialSlot {
  const FairyTrialSlot({
    required this.pos,
    required this.taskId,
    required this.items,
    required this.fairyIds,
    required this.expiredTime,
  });

  const FairyTrialSlot.empty(this.pos)
    : taskId = 0,
      items = const <FairyTrialItem>[],
      fairyIds = const <String>[],
      expiredTime = 0;

  final int pos;

  /// `FairySend` 表键（`id`）；0 = 这个位空着（「当前无任务」）。
  final int taskId;
  final List<FairyTrialItem> items;

  /// 已派遣时 = 两只幻兽的 `entityId`。
  final List<String> fairyIds;

  /// 完成时刻（毫秒）；0 = 还没派。
  final int expiredTime;

  bool get hasTask => taskId > 0;
  bool get dispatched => fairyIds.isNotEmpty || expiredTime > 0;

  /// 到点可领（官方 UI：倒计时 `00:00:00` 时只露领取键）。
  bool claimable(int nowMs) => dispatched && expiredTime > 0 && expiredTime <= nowMs;

  /// 正在跑。
  bool running(int nowMs) => dispatched && expiredTime > nowMs;

  /// 还要几分钟（向上取整，最小 1）。
  int remainMinutes(int nowMs) {
    if (!running(nowMs)) return 0;
    return math.max(1, ((expiredTime - nowMs) / 60000).ceil());
  }
}

/// `info` / 回包整块 → 固定 3 个槽（缺的位补空）。
List<FairyTrialSlot> fairyTrialSlots(Object? info) {
  if (info is Map && info.containsKey('fairyCollectData')) {
    return _slotsOf(info['fairyCollectData']);
  }
  return _slotsOf(info);
}

List<FairyTrialSlot> _slotsOf(Object? data) {
  final out = <FairyTrialSlot>[];
  for (var pos = 0; pos < kFairyTrialSlots; pos++) {
    final v = data is Map ? (data['$pos'] ?? data[pos]) : null;
    if (v is! Map) {
      out.add(FairyTrialSlot.empty(pos));
      continue;
    }
    final raw = v['reward'];
    final items = <FairyTrialItem>[];
    if (raw is List) {
      for (final e in raw) {
        if (e is! Map) continue;
        final id = '${e['subType'] ?? e['itemId'] ?? ''}';
        if (id.isEmpty) continue;
        items.add(FairyTrialItem(propId: id, count: asInt(e['count'], orElse: 1)));
      }
    }
    final fairies = <String>[];
    final f = v['fairy'];
    if (f is List) {
      for (final e in f) {
        final id = '$e';
        if (id.isNotEmpty && id != 'null') fairies.add(id);
      }
    } else if (f is Map) {
      for (final e in f.values) {
        final id = '$e';
        if (id.isNotEmpty && id != 'null') fairies.add(id);
      }
    }
    out.add(
      FairyTrialSlot(
        pos: pos,
        taskId: asInt(v['id']),
        items: items,
        fairyIds: fairies,
        expiredTime: asInt(v['expiredTime'] ?? v['expriedTime']),
      ),
    );
  }
  return out;
}

/// 回包里的 `fairyCollectData` 并进本地：**按位合并，`null` 视为清空该位**。
///
/// 官方 `FSendManager.initData` 是整块替换，但三个回包（派遣 / 领奖 / 刷新）都可能只带
/// 动到的那一位；按位合并对两种形状都对，且**不会因为回包缺键把棋盘擦成空**。
Map<String, Object?> fairyTrialApplyCollectData(
  Object? current,
  Object? incoming,
) {
  final out = <String, Object?>{
    if (current is Map) for (final e in current.entries) '${e.key}': e.value,
  };
  if (incoming is Map) {
    for (final e in incoming.entries) {
      final k = '${e.key}';
      if (e.value == null) {
        out.remove(k);
      } else {
        out[k] = e.value;
      }
    }
  }
  return out;
}

// ---------------------------------------------------------------------------
// 每日次数
// ---------------------------------------------------------------------------

/// 今天还剩几次派遣 / 刷新。
class FairyTrialCounts {
  const FairyTrialCounts({
    required this.send,
    required this.refresh,
    required this.sendMax,
    required this.refreshMax,
  });

  final int send;
  final int refresh;
  final int sendMax;
  final int refreshMax;

  bool get sendUsedUp => send <= 0;
}

/// 读 `FairySendHelp` 的配置值（读不到按 3 / 2 / 2 兜底）。
int _helpInt(Object? helpTable, String key, int fallback) {
  final row = _helpRow(helpTable);
  final v = row?[key];
  final n = asInt(v, orElse: fallback);
  return n > 0 ? n : fallback;
}

Map<String, Object?>? _helpRow(Object? helpTable) {
  if (helpTable is! Map) return null;
  final row = helpTable['1'] ?? (helpTable.isEmpty ? null : helpTable.values.first);
  return row is Map ? row.cast<String, Object?>() : null;
}

/// 今日剩余次数 = 配置值 − `everyDaySetting.fairySendDayNum` / `.fairyRefreshDayNum`。
FairyTrialCounts fairyTrialCounts(Object? info, Object? helpTable) {
  final sendMax = _helpInt(helpTable, 'sendDayNum', kFairyTrialSendPerDay);
  final refreshMax = _helpInt(helpTable, 'refreshDayNum', kFairyTrialRefreshPerDay);
  final eds = info is Map ? info['everyDaySetting'] : null;
  final usedSend = eds is Map ? asInt(eds['fairySendDayNum']) : 0;
  final usedRefresh = eds is Map ? asInt(eds['fairyRefreshDayNum']) : 0;
  return FairyTrialCounts(
    send: math.max(0, sendMax - usedSend),
    refresh: math.max(0, refreshMax - usedRefresh),
    sendMax: sendMax,
    refreshMax: refreshMax,
  );
}

// ---------------------------------------------------------------------------
// 配置行
// ---------------------------------------------------------------------------

/// 一条派遣任务配置（`FairySend` 一行）。
class FairyTrialTaskDef {
  const FairyTrialTaskDef({
    required this.id,
    required this.name,
    required this.level,
    required this.cdMinutes,
    required this.rewardIds,
    required this.needs,
    required this.secondStep,
    this.requirement = '',
  });

  final int id;
  final String name;

  /// 4 = S / 3 = A / 2 = B / 1 = C。
  final int level;
  final int cdMinutes;
  final List<int> rewardIds;

  /// 第一只的条件：`(种类, 最低阶)`，**按配置顺序**（低阶优先）。
  final List<({String species, int step})> needs;
  final int secondStep;

  /// 幻兽要求的人话（`FairySend.describe`，如「3阶莲子幻兽 + 任意4阶幻兽」）。
  ///
  /// 只给日志/提示用：凑不齐时能说清**缺什么**，比「没有能派的幻兽」有用得多。
  final String requirement;

  /// 等级字样（用户只认 S/A/B/C）。
  String get grade => switch (level) {
    4 => 'S',
    3 => 'A',
    2 => 'B',
    _ => 'C',
  };

  int get durationMs => cdMinutes * 60 * 1000;
}

/// `FairySend` 全表（24 行）。
List<FairyTrialTaskDef> fairyTrialTasks(Object? table) {
  if (table is! Map) return const <FairyTrialTaskDef>[];
  final out = <FairyTrialTaskDef>[];
  for (final e in table.entries) {
    final row = e.value;
    if (row is! Map) continue;
    final id = asInt(row['id'], orElse: int.tryParse('${e.key}') ?? 0);
    if (id <= 0) continue;
    final needs = <({String species, int step})>[];
    for (final part in '${row['condition_1'] ?? ''}'.split(';')) {
      final bits = part.split('_');
      final species = bits.isNotEmpty ? bits[0].trim() : '';
      if (species.isEmpty) continue;
      needs.add((species: species, step: bits.length > 1 ? asInt(bits[1], orElse: 1) : 1));
    }
    out.add(
      FairyTrialTaskDef(
        id: id,
        name: '${row['name'] ?? ''}',
        level: asInt(row['level'], orElse: 1),
        cdMinutes: math.max(1, asInt(row['cd'], orElse: 30)),
        rewardIds: <int>[
          for (final s in '${row['rewardId'] ?? ''}'.split(';'))
            if (asInt(s) > 0) asInt(s),
        ],
        needs: needs,
        secondStep: math.max(1, asInt(row['condition_2'], orElse: 1)),
        requirement: _requirementText(row['describe']),
      ),
    );
  }
  out.sort((a, b) => a.id.compareTo(b.id));
  return out;
}

/// 按表键取一行。
FairyTrialTaskDef? fairyTrialTaskOf(Object? table, int id) {
  for (final t in fairyTrialTasks(table)) {
    if (t.id == id) return t;
  }
  return null;
}

/// `FairySend.describe` → 一行（配置里用 `\n` 分行：`3阶莲子幻兽\n任意4阶幻兽`）。
String _requirementText(Object? describe) {
  if (describe == null) return '';
  return '$describe'
      .split(RegExp(r'[\r\n]+'))
      .map((s) => s.trim())
      .where((s) => s.isNotEmpty)
      .join(' + ');
}

/// 等级 → 出现概率（`FairySendHelp.level` 与 `probability` 同序）。
Map<int, double> fairyTrialLevelProbability(Object? helpTable) {
  final row = _helpRow(helpTable);
  if (row == null) return const <int, double>{};
  final levels = '${row['level'] ?? ''}'.split(';');
  final probs = '${row['probability'] ?? ''}'.split(';');
  final out = <int, double>{};
  for (var i = 0; i < levels.length && i < probs.length; i++) {
    final lv = asInt(levels[i]);
    final p = double.tryParse(probs[i].trim()) ?? 0;
    if (lv > 0 && p > 0) out[lv] = p;
  }
  return out;
}

// ---------------------------------------------------------------------------
// 幻兽池与配对
// ---------------------------------------------------------------------------

/// 一只可用幻兽（`info.bag.fairy` 的一项）。
class FairyTrialFairy {
  const FairyTrialFairy({
    required this.entityId,
    required this.species,
    required this.step,
    required this.name,
  });

  final String entityId;

  /// 种类（`FairySend.condition_1` 里的第一个数字，如 `190040001`）。
  final String species;

  /// 阶数（官方 `select1` 比的就是 `ItemVo.step`）。
  final int step;
  final String name;
}

/// 可派遣的幻兽：`bag.fairy` + 1p/2p 身上的（官方 `getAllActiveFairy`），
/// **排除已经被某个槽占用的**。
List<FairyTrialFairy> fairyTrialPool(Object? info, {Object? collectData}) {
  if (info is! Map) return const <FairyTrialFairy>[];
  final occupied = <String>{
    for (final s in _slotsOf(collectData ?? info['fairyCollectData'])) ...s.fairyIds,
  };
  final out = <FairyTrialFairy>[];
  final seen = <String>{};
  void addOne(Object? v, [String eid = '']) {
    if (v is! Map) return;
    final id = '${v['entityId'] ?? eid}';
    if (id.isEmpty || !seen.add(id) || occupied.contains(id)) return;
    out.add(
      FairyTrialFairy(
        entityId: id,
        species: '${v['id'] ?? ''}',
        step: asInt(v['step'], orElse: 1),
        name: '${v['name'] ?? ''}',
      ),
    );
  }

  final bag = info['bag'];
  final fairy = bag is Map ? bag['fairy'] : null;
  if (fairy is Map) {
    for (final e in fairy.entries) {
      addOne(e.value, '${e.key}');
    }
  } else if (fairy is List) {
    for (final v in fairy) {
      addOne(v);
    }
  }
  for (final roleKey in const <String>['p1', 'p2']) {
    final role = info[roleKey];
    final equipments = role is Map ? role['equipments'] : null;
    addOne(equipments is Map ? equipments['fairy'] : null);
  }
  out.sort((a, b) => a.step.compareTo(b.step));
  return out;
}

/// 给一条任务挑两只幻兽（第一只按 `condition_1` 顺序挑**刚够用的低阶**，第二只种类不同）。
///
/// 返回 `[第一只, 第二只]` 的 `entityId`；挑不出来返回 null（= 这条任务**当没有**）。
List<String>? fairyTrialPair(
  FairyTrialTaskDef task,
  List<FairyTrialFairy> pool, {
  Set<String> used = const <String>{},
}) {
  final free = <FairyTrialFairy>[
    for (final f in pool)
      if (!used.contains(f.entityId)) f,
  ]..sort((a, b) => a.step.compareTo(b.step));
  FairyTrialFairy? first;
  for (final need in task.needs) {
    for (final f in free) {
      if (f.species == need.species && f.step >= need.step) {
        first = f;
        break;
      }
    }
    if (first != null) break;
  }
  if (first == null) return null;
  for (final f in free) {
    if (f.entityId == first.entityId) continue;
    if (f.species == first.species) continue;
    if (f.step < task.secondStep) continue;
    return <String>[first.entityId, f.entityId];
  }
  return null;
}

/// 这只幻兽池够不够接这条任务（不看占用，只看种类 / 阶）。
bool fairyTrialFeasible(FairyTrialTaskDef task, List<FairyTrialFairy> pool) =>
    fairyTrialPair(task, pool) != null;

// ---------------------------------------------------------------------------
// 奖励偏好
// ---------------------------------------------------------------------------

/// 方案里的偏好顺序（`{'order': [...]}`；没配过 = 默认顺序）。
List<String> fairyTrialOrderOf(Object? cfg) {
  final v = cfg is Map ? cfg['order'] : null;
  final out = <String>[];
  if (v is List) {
    for (final e in v) {
      final id = '$e';
      if (id.isNotEmpty && !out.contains(id)) out.add(id);
    }
  }
  return out.isEmpty ? List<String>.of(kFairyTrialDefaultOrder) : out;
}

/// 一件道具的分值：位置越靠前越高（第 1 位 = 列表长度，不在列表 = 0 = 不要）。
int fairyTrialScoreOfProp(String propId, List<String> order) {
  final i = order.indexOf(propId);
  return i < 0 ? 0 : order.length - i;
}

/// 一条任务的分值 = 它给的道具里**最高**的那个分值（主奖励定调，副道具不叠）。
int fairyTrialScoreOf(List<FairyTrialItem> items, List<String> order) {
  var best = 0;
  for (final it in items) {
    final s = fairyTrialScoreOfProp(it.propId, order);
    if (s > best) best = s;
  }
  return best;
}

/// `Reward` 表一行的主道具 id（`subType` 逗号串的第 1 个，如 8001 → 一级宝石盒）。
String fairyTrialRewardMainProp(Object? rewardTable, int rewardId) {
  if (rewardTable is! Map) return '';
  final row = rewardTable['$rewardId'];
  if (row is! Map) return '';
  final sub = '${row['subType'] ?? ''}'.split(',');
  return sub.isEmpty ? '' : sub[0].trim();
}

// ---------------------------------------------------------------------------
// 抽到「多少分」的分布（DP 的输入）
// ---------------------------------------------------------------------------

/// 下一次刷新 / 领奖重抽会抽到什么分值的概率分布（只统计**这只号接得住**的任务行）。
///
/// 用户口径（2026-10-27）：**条件不满足的任务直接当没有**，哪怕是 S —— 所以这里先把
/// `condition_1` / `condition_2` 凑不齐的行剔掉，再按 `level` 概率归一化。
Map<int, double> fairyTrialDraw({
  required Object? taskTable,
  required Object? rewardTable,
  required Object? helpTable,
  required List<FairyTrialFairy> pool,
  required List<String> order,
}) {
  final probs = fairyTrialLevelProbability(helpTable);
  final out = <int, double>{};
  var total = 0.0;
  for (final t in fairyTrialTasks(taskTable)) {
    final p = probs[t.level] ?? 0;
    if (p <= 0 || t.rewardIds.isEmpty) continue;
    if (!fairyTrialFeasible(t, pool)) continue;
    final per = p / t.rewardIds.length;
    for (final rid in t.rewardIds) {
      final prop = fairyTrialRewardMainProp(rewardTable, rid);
      final score = fairyTrialScoreOfProp(prop, order);
      if (score <= 0) continue;
      out[score] = (out[score] ?? 0) + per;
      total += per;
    }
  }
  if (total <= 0) return const <int, double>{};
  return <int, double>{for (final e in out.entries) e.key: e.value / total};
}

// ---------------------------------------------------------------------------
// 决策（DP）
// ---------------------------------------------------------------------------

/// 一次决策：`refresh` = 该刷新；否则 `score > 0` = 派这个分值的任务；都为 0 = 别动。
class FairyTrialPlan {
  const FairyTrialPlan({
    required this.refresh,
    required this.score,
    required this.value,
  });

  static const FairyTrialPlan idle = FairyTrialPlan(
    refresh: false,
    score: 0,
    value: 0,
  );

  final bool refresh;
  final int score;
  final double value;

  bool get shouldDispatch => !refresh && score > 0;
}

class _Node {
  const _Node(this.value, this.refresh, this.score);

  final double value;
  final bool refresh;
  final int score;
}

/// 最优决策：棋盘 = 若干个**可派任务的分值**，[draw] = 抽到各分值的概率。
///
/// * [sends] / [refreshes] = 今天剩余次数；
/// * [freeReroll] = 这一单派出去之后，**领奖换新任务**这条免费重抽能不能吃到
///   （能等 = 串行 = true；时间不够得并行 / 关了后台 = false）。
///
/// 这套状态只有 20 种棋盘 × 3 × 3，纯内存算，毫秒级 —— 所以阈值不写死，
/// 偏好顺序一改、某档奖励被拉黑，阈值自动跟着变。
FairyTrialPlan fairyTrialPlanOf({
  required List<int> board,
  required Map<int, double> draw,
  required int sends,
  required int refreshes,
  required bool freeReroll,
}) {
  if (board.isEmpty && (refreshes <= 0 || draw.isEmpty)) {
    return FairyTrialPlan.idle;
  }
  final solver = _TrialSolver(draw, freeReroll);
  final node = solver.solve(board, math.max(0, sends), math.max(0, refreshes));
  if (node == null) return FairyTrialPlan.idle;
  if (node.refresh) {
    return FairyTrialPlan(refresh: true, score: 0, value: node.value);
  }
  if (node.score <= 0) return FairyTrialPlan.idle;
  return FairyTrialPlan(refresh: false, score: node.score, value: node.value);
}

class _Triple {
  const _Triple(this.board, this.p);

  final List<int> board;
  final double p;
}

class _TrialSolver {
  _TrialSolver(Map<int, double> draw, this.freeReroll)
    : _draw = Map<int, double>.unmodifiable(draw) {
    _buildTriples();
  }

  final Map<int, double> _draw;
  final bool freeReroll;
  final Map<String, _Node?> _memo = <String, _Node?>{};
  final List<_Triple> _triples = <_Triple>[];

  void _buildTriples() {
    final keys = _draw.keys.toList()..sort();
    for (var i = 0; i < keys.length; i++) {
      for (var j = i; j < keys.length; j++) {
        for (var k = j; k < keys.length; k++) {
          final a = _draw[keys[i]]!;
          final b = _draw[keys[j]]!;
          final c = _draw[keys[k]]!;
          final double p;
          if (i == j && j == k) {
            p = a * b * c;
          } else if (i == j) {
            p = 3 * a * b * c;
          } else if (j == k) {
            p = 3 * a * b * c;
          } else {
            p = 6 * a * b * c;
          }
          _triples.add(_Triple(<int>[keys[i], keys[j], keys[k]], p));
        }
      }
    }
  }

  static String _key(List<int> board, int d, int r) =>
      '${board.join(',')}|$d|$r';

  _Node? solve(List<int> board, int d, int r) {
    final b = List<int>.of(board)..sort();
    if (d <= 0) return const _Node(0, false, 0);
    if (b.isEmpty && r <= 0) return const _Node(0, false, 0);
    final key = _key(b, d, r);
    if (_memo.containsKey(key)) return _memo[key];

    _Node? best;
    for (final v in b.toSet()) {
      final rest = List<int>.of(b)..remove(v);
      var value = v.toDouble();
      if (freeReroll) {
        for (final e in _draw.entries) {
          final next = List<int>.of(rest)..add(e.key);
          value += e.value * (solve(next, d - 1, r)?.value ?? 0);
        }
      } else {
        value += solve(rest, d - 1, r)?.value ?? 0;
      }
      if (best == null || value > best.value) {
        best = _Node(value, false, v);
      }
    }
    if (r > 0) {
      var value = 0.0;
      for (final t in _triples) {
        value += t.p * (solve(t.board, d, r - 1)?.value ?? 0);
      }
      if (best == null || value > best.value) {
        best = _Node(value, true, 0);
      }
    }
    _memo[key] = best;
    return best;
  }
}

// ---------------------------------------------------------------------------
// 时间
// ---------------------------------------------------------------------------

/// 当日结算时刻（用户口径：**每天 0 点**）= 服务器时间所在自然日的次日零点。
DateTime fairyTrialDayEnd(DateTime serverTime) =>
    DateTime(serverTime.year, serverTime.month, serverTime.day)
        .add(const Duration(days: 1));

/// 现在派出这条任务，还来不来得及在结算前领到（留 [kFairyTrialClaimMarginMs] 余量）。
bool fairyTrialEnoughTime(DateTime serverTime, int durationMs) =>
    serverTime.millisecondsSinceEpoch + durationMs + kFairyTrialClaimMarginMs <=
    fairyTrialDayEnd(serverTime).millisecondsSinceEpoch;

/// 还能不能走「派一单 → 等它领完（吃免费重抽）→ 再派第二单」的串行路线。
bool fairyTrialCanWait(DateTime serverTime, int durationMs) =>
    fairyTrialEnoughTime(serverTime, durationMs);
