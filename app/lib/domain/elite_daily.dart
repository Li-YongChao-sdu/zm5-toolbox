import '../core/util.dart';

/// 精英日常任务（`TaskType` 里 `label == 2` 的 77 条）的**纯逻辑**。
///
/// 为什么在 `domain/`：配置解析 / 候选筛选 / 快照聚合都是纯函数（不读 IO、不发包），
/// 任务实现（`tasks/elite_daily_quest.dart`）与配置界面（`ui/widgets/elite_daily/`）
/// 要共用同一份口径；UI 不许 import 具体任务（架构断言 A7），所以落到这里。
///
/// **不含任何方案配置**：清单（[elitePickedIds]）只影响「接哪几条」，
/// 不参与状态判定 —— 右侧任务库是 `taskCatalog` 上下文，读不到也不该读配置。

/// 勾选清单的参数 key：整份配置塞在这个 `custom` 参数里（`{'ids': [...]}`）。
const String kEliteConfigKey = 'config';

/// `TaskType` 里精英日常任务的分桶键（官方 `extractTask(day, 2)` 比的就是 `label`）。
const int kEliteQuestLabel = 2;

/// 任务的四种存档状态（`TaskManager.stateAccept` / `stateGetReward` / `stateGiveup`）。
const int kQuestOpen = 0;
const int kQuestOngoing = 1;
const int kQuestClaimable = 2;
const int kQuestClaimed = 3;

/// 一条精英日常任务的配置行。
class EliteQuestConfig {
  const EliteQuestConfig({
    required this.id,
    required this.name,
    required this.dungeonId,
    required this.level,
    required this.preTaskId,
    required this.rewardId,
  });

  /// 任务 id（= `TaskType` 表键 = 存档 `info.quest` 的 key）。
  final int id;

  /// 任务名（`精英护城弱水`）。
  final String name;

  /// 要通关的精英关（`perDungeonId`，如 30040）。
  final int dungeonId;

  /// 接取所需角色等级（官方 `level`）。
  final int level;

  /// 前置任务（`preTaskId`，-1 = 无；要求 `status == 3` 已领）。
  final int preTaskId;

  /// 奖励行（`Reward[rewardId]`）。
  final int rewardId;
}

/// `TaskType` 里的 77 条精英日常任务（按 id 升序）。
///
/// **只认 `label == 2`**（官方分桶键）；缺表 / 行不合法（没有 `perDungeonId`）→ 跳过。
List<EliteQuestConfig> eliteQuestConfigs(Object? taskTypeTable) {
  if (taskTypeTable is! Map) return const <EliteQuestConfig>[];
  final out = <EliteQuestConfig>[];
  for (final v in taskTypeTable.values) {
    if (v is! Map) continue;
    if (asInt(v['label'], orElse: -1) != kEliteQuestLabel) continue;
    final id = asInt(v['id'], orElse: -1);
    final dungeonId = asInt(v['perDungeonId'], orElse: 0);
    if (id <= 0 || dungeonId <= 0) continue;
    out.add(
      EliteQuestConfig(
        id: id,
        name: _text(v['name']),
        dungeonId: dungeonId,
        level: asInt(v['level']),
        preTaskId: asInt(v['preTaskId'], orElse: -1),
        rewardId: asInt(v['rewardId'], orElse: 0),
      ),
    );
  }
  // 用户 2026-10-30：**从高到低**（关号大的在前 —— 奖励随关号变大）。
  out.sort((a, b) => b.id.compareTo(a.id));
  return out;
}

/// 每天能接几条：`VIP[vipLevel].dailyTaskAccNum`（官方 `TaskManager.dayTaskNum` 的减数）。
/// 缺表 / 缺字段 → null（**不猜**，调用方据此不接）。
int? eliteQuestQuotaTotal(Object? vipTable, int vipLevel) {
  if (vipTable is! Map) return null;
  final row = vipTable['$vipLevel'] ?? vipTable[vipLevel];
  if (row is! Map) return null;
  final v = asInt(row['dailyTaskAccNum'], orElse: -1);
  return v < 0 ? null : v;
}

/// 从参数里取勾选的清单（**去重 + 降序**；认不出的值一律丢掉，不猜）。
///
/// 顺序不是优先级：执行时也按这个降序接，与配置界面的展示顺序一致。
List<int> elitePickedIds(Map<String, Object?> params) {
  final raw = params[kEliteConfigKey];
  final ids = raw is Map ? raw['ids'] : (raw is List ? raw : null);
  if (ids is! List) return const <int>[];
  final out = <int>{};
  for (final v in ids) {
    final id = asInt(v, orElse: -1);
    if (id > 0) out.add(id);
  }
  final list = out.toList()..sort((a, b) => b.compareTo(a));
  return list;
}

/// 存档里这条任务的状态（没有记录 = 未接取 0）。
int eliteQuestStatus(Map<int, dynamic> questMap, int id) {
  final q = questMap[id];
  return q is Map ? asInt(q['status']) : kQuestOpen;
}

/// 这条任务现在**接得下去**吗 —— 照官方 `TaskManager.extractTask`（`:350-407`）：
/// 等级、前置已领、这张精英关已通关过、存档里没有它。
///
/// **认不出就不拦**（等级 0 / 没有通关数据 → 当作满足），宁可多一条候选，
/// 也不能把真能接的漏掉；接不动的那些服务端会拒，运行时按失败报出来。
bool eliteQuestAcceptable(
  EliteQuestConfig q, {
  required Map<int, dynamic> questMap,
  required Map<int, int>? passedLevels,
  required int roleLevel,
}) {
  if (eliteQuestStatus(questMap, q.id) != kQuestOpen) return false; // 已接/可领/已领
  if (roleLevel > 0 && roleLevel < q.level) return false;
  if (q.preTaskId > 0 &&
      eliteQuestStatus(questMap, q.preTaskId) != kQuestClaimed) {
    return false;
  }
  if (passedLevels != null && (passedLevels[q.dungeonId] ?? 0) <= 0) return false;
  return true;
}

/// 清单里某条**现在接不了**的原因（只用于运行日志，不进状态芯片）。
String eliteQuestSkipReason(int status) => switch (status) {
  kQuestClaimable => '已完成待领，先领不算接',
  kQuestOngoing => '已经接过了，等通关',
  kQuestClaimed => '今天已经领过了',
  _ => '条件不满足或本关次数已用尽',
};

/// 某个精英关今天还剩几次（`Dungeon.dailyCountMax` − 存档 `dungeon[mid].dailyCount`）。
/// 认不出 → null（不拿它拦）。
int? eliteDungeonRemain(
  Object? Function(String)? tables,
  Map<int, int>? used,
  int dungeonId,
) {
  if (dungeonId <= 0) return null;
  final t = tables?.call('Dungeon');
  if (t is! Map) return null;
  final row = t['$dungeonId'] ?? t[dungeonId];
  if (row is! Map) return null;
  final max = asInt(row['dailyCountMax'], orElse: -1);
  if (max < 0) return null;
  final u = used?[dungeonId] ?? 0;
  return (max - u).clamp(0, max);
}

/// 清单里显示的名字：**去掉「精英」前缀**（`精英护城弱水` → `护城弱水`）。
///
/// 77 条任务名清一色「精英××」，而这个清单本来就只列精英任务 —— 前缀没有区分度，
/// 只是一行多两个字、把弹窗撑宽（2026-10-30 用户口径）。
String eliteShortName(String name) {
  const prefix = '精英';
  final t = name.trim();
  if (t.length <= prefix.length || !t.startsWith(prefix)) return t;
  return t.substring(prefix.length).trim();
}

/// 关卡名（`Dungeon[id].name`）；查不到 → null。
String? eliteDungeonName(Object? Function(String)? tables, int dungeonId) {
  final t = tables?.call('Dungeon');
  if (t is! Map) return null;
  final row = t['$dungeonId'] ?? t[dungeonId];
  if (row is! Map) return null;
  final name = _text(row['name']);
  return name.isEmpty ? null : name;
}

/// 精英日常的只读快照（判定 / 状态芯片 / 配置界面 / 后台续跑**共用这一份**）。
///
/// **不含任何方案配置**：清单只影响「接哪几条」，不参与这里的事实。
class EliteDailyState {
  const EliteDailyState({
    required this.quests,
    required this.claimable,
    required this.ongoing,
    required this.acceptable,
    required this.candidates,
    required this.exhausted,
    required this.quotaTotal,
    required this.quotaUsed,
    required this.claimed,
    required this.remain,
  });

  /// 全部 77 条配置。
  final List<EliteQuestConfig> quests;

  /// 已完成、可领（`status==2`）。
  final List<EliteQuestConfig> claimable;

  /// 已接、还没完成（`status==1`）。
  final List<EliteQuestConfig> ongoing;

  /// 现在接得下去、且**今天还打得完**的（按任务 id 升序 = 关卡顺序）。
  ///
  /// 执行时的接取清单**就是这一份**：接不了的一条都不接。
  final List<EliteQuestConfig> acceptable;

  /// 照官方 `extractTask` 的口径**现在接得下去**的全部任务（不管今天还打不打得完）。
  ///
  /// 配置界面的勾选列表用这一份（用户 2026-11-11：「增加」按钮对齐官方 ——
  /// 官方接任务不看每日次数，次数用尽也能先接下来）；执行仍只认 [acceptable]，
  /// 选了但今天打不完的会在运行时跳过并记日志。
  final List<EliteQuestConfig> candidates;

  /// 条件够、但**这张关今天次数已用尽**的条数（用于「待完成 · 精英次数已用尽」）。
  final int exhausted;

  /// 每天可接条数（`VIP.dailyTaskAccNum`）；null = 缺表认不出。
  final int? quotaTotal;

  /// 今天已接条数（`everyDaySetting.dailyQuestCnt`）。
  final int quotaUsed;

  /// 今天已领条数（存档里 `status==3` 的，按已接名额封顶 —— 防止跨天残留把数字撑大）。
  final int claimed;

  /// 每条任务对应关卡的**今日剩余次数**（`null` = 认不出）。
  final Map<int, int?> remain;

  /// 还能接几个；认不出名额 → null。
  int? get quotaLeft {
    final total = quotaTotal;
    if (total == null) return null;
    final left = total - quotaUsed;
    return left < 0 ? 0 : left;
  }

  /// **今天实际接得到几条**（候选数受剩余名额封顶）。
  ///
  /// 状态芯片报的就是它 —— 「今天还能接 2 条」，比「77 条里满足条件的有 3 条」
  /// 更贴近真会发生的事，而且只需要存档事实（名额 + 候选），不读方案配置。
  int get acceptableNow {
    final left = quotaLeft;
    if (left == null || left <= 0) return 0;
    return acceptable.length < left ? acceptable.length : left;
  }

  /// 这张关今天还剩几次（null = 认不出）。
  int? remainOf(int dungeonId) => remain[dungeonId];
}

/// 攒出 [EliteDailyState]；缺 `TaskType` 表 → null（**认不出**，不猜）。
///
/// 只吃「配置表 + 存档字段」，不认 `DailyContext` —— 这样任务层与配置界面
/// 都能用同一份实现（UI 不许 import 具体任务）。
EliteDailyState? eliteDailySnapshot({
  required Object? Function(String)? tables,
  required Map<int, dynamic> questMap,
  required Map<int, int>? passedLevels,
  required Map<int, int>? dungeonDaily,
  required int roleLevel,
  required int vipLevel,
  required Map<String, Object?> everyDay,
}) {
  final table = tables?.call('TaskType');
  if (table is! Map) return null;
  final quests = eliteQuestConfigs(table);
  if (quests.isEmpty) return null;

  final claimable = <EliteQuestConfig>[];
  final ongoing = <EliteQuestConfig>[];
  final acceptable = <EliteQuestConfig>[];
  final candidates = <EliteQuestConfig>[];
  final remain = <int, int?>{};
  var claimed = 0;
  var exhausted = 0;
  for (final q in quests) {
    final status = eliteQuestStatus(questMap, q.id);
    final left = eliteDungeonRemain(tables, dungeonDaily, q.dungeonId);
    remain[q.dungeonId] = left;
    switch (status) {
      case kQuestClaimable:
        claimable.add(q);
      case kQuestOngoing:
        ongoing.add(q);
      case kQuestClaimed:
        claimed++;
      case kQuestOpen:
        if (eliteQuestAcceptable(
          q,
          questMap: questMap,
          passedLevels: passedLevels,
          roleLevel: roleLevel,
        )) {
          candidates.add(q);
          if (left != null && left <= 0) {
            exhausted++;
          } else {
            acceptable.add(q);
          }
        }
    }
  }
  // 展示/接取顺序 = 任务 id **降序**（2026-10-30 用户口径：关号从高到低，
  // 奖励随关号变大；仍**没有优先级**，勾哪条接哪条）。
  acceptable.sort((a, b) => b.id.compareTo(a.id));
  candidates.sort((a, b) => b.id.compareTo(a.id));

  final quotaTotal = eliteQuestQuotaTotal(tables?.call('VIP'), vipLevel);
  final quotaUsed = asInt(everyDay['dailyQuestCnt']);
  return EliteDailyState(
    quests: quests,
    claimable: claimable,
    ongoing: ongoing,
    acceptable: acceptable,
    candidates: candidates,
    exhausted: exhausted,
    quotaTotal: quotaTotal,
    quotaUsed: quotaUsed,
    claimed: quotaTotal == null
        ? claimed
        : (claimed > quotaUsed ? quotaUsed : claimed),
    remain: remain,
  );
}

/// 配置里的文案字段：`null` / `"null"` / 空白 → 空串。
String _text(Object? v) {
  final t = '${v ?? ''}'.trim();
  return t == 'null' ? '' : t;
}
