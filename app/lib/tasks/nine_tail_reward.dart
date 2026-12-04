import '../core/util.dart';
import '../domain/equipment.dart';
import '../game/archive.dart';
import 'gain_log.dart';
import 'task.dart';
import 'white_dragon.dart';

/// 白龙活动的一次性奖励（官方 `whiteDragonTask` 模块「奖励」页签）。
///
/// **官方怎么跑**（`swf/decompiled/scripts/modules/whiteDragonTask/`）：
/// * 奖励表 = `WhiteDragonTask` 里 **`resetType==0`**（一次性）的行；
///   `taskClass==84` 是普通列、`taskClass==85` 是**高级列**（`WDTRewardView.initData`）；
/// * 每行按 `tabLabel` 分 3 页（1 当前等级 / 2 主线星数 / 3 战力），
///   并按 `roleConditions` 过滤（0 = 通用，否则只给对应职业，`WDTRewardView.as:72`）；
/// * 高级列要 `info.whiteDragon.openTaskType[85]` 有值才解锁
///   （`WDTRewardView.updateBtn`：`openTaskType[85]` 真值 → 隐藏购买按钮、显示高级奖励）；
/// * 领取 = `scene.questHandler.commitQuest {qId}`（单个点格子 / 一键逐条，
///   `GetRewardCommand.as:91-94`；**不是**新路由）。
///
/// **我们的做法（P0 对齐）**：只领**一次性**（`resetType==0`）里 `status==2` 的；
/// **每日任务（`resetType==1`）留给 `white_dragon`**（用户 2026-11-04：不重复）。
/// 高级列：解锁了就领，没解锁不领（也**不买**，购买要花点券）。
///
/// **不猜**：缺 `WhiteDragonTask` 表 / 存档没有 `info.whiteDragon` → 不表态、不发包。
const String kNineTailCommitRoute = 'scene.questHandler.commitQuest';
const List<String> _routes = <String>[kNineTailCommitRoute];

/// 白龙一次性奖励任务（默认名「九尾奖励」，卡片标题按职业覆写）。
class NineTailRewardTask implements Task {
  const NineTailRewardTask();

  @override
  TaskInfo get info => TaskInfo(
    type: 'nine_tail_reward',
    title: '九尾奖励',
    description: '',
    group: '活动',
    sub: '新手福利',
    routes: _routes,
    // 发什么**事前算得出来**：可领那几行的 `rewardId` → `Reward.subType`。
    // 别声明 `deferred` —— 那等于放弃背包判定，包满时照样发，撞服务端
    // 「道具背包空间不足」把整个任务中止（2026-11-09 实测）。
    bagRewards: BagRewards.itemsOf(nineTailRewardItemIds),
    statusCopy: TaskStatusCopy(ready: '可领一次性奖励', done: '已领完', blocked: '活动已结束'),
    params: <TaskParam>[],
  );

  @override
  Future<TaskResult> run(TaskContext ctx) async {
    final daily = ctx.daily;
    if (daily == null) return const TaskResult.fail('缺存档上下文');
    final name = nineTailRewardTitle(daily) ?? '九尾奖励';
    final ids = nineTailClaimableIds(daily);
    if (ids.isEmpty) return TaskResult.ok('没有可领的$name');

    ctx.quietGains = true;
    final tally = ClaimTally();
    for (final id in ids) {
      tally.add(await call(ctx, kNineTailCommitRoute, <String, Object?>{
        'qId': id,
      }));
    }
    final got = ctx.gainedSummary;
    final tail = got == null ? '' : '：$got';
    if (tally.allSilent) {
      return TaskResult.fail(
        ctx.failures.isEmpty
            ? '领取 ${tally.sent} 条$name未生效（回包没有奖励）'
            : '${ctx.summarize()}$tail',
      );
    }
    final head = tally.partlySilent
        ? '领取 ${tally.sent} 条$name（${tally.gave} 条回奖）'
        : '领取 ${tally.sent} 条$name';
    return (ctx.failures.isEmpty && !ctx.aborted)
        ? TaskResult.ok('$head$tail')
        : TaskResult.fail('${ctx.summarize()}$tail');
  }
}

/// 白龙一次性奖励的一行（普通 / 高级两列共用）。
class NineTailRewardRow {
  const NineTailRewardRow({
    required this.qId,
    required this.altId,
    required this.taskClass,
    required this.tabLabel,
    required this.order,
    required this.row,
  });

  final int qId; // 表键（存档 qId 口径）
  final int altId; // 行内 id（兼容口径）

  /// 84 = 普通奖励列；85 = 高级奖励列（官方 `WDTRewardView.taskData2s`）。
  final int taskClass;

  /// 1 当前等级 / 2 主线星数 / 3 战力（官方 `WDTRewardView.onTabbarChange`）。
  final int tabLabel;
  final int order;
  final Map row;
}

/// 当前职业的白龙一次性奖励行（`resetType==0`，普通 84 / 高级 85）。
///
/// 职业口径 = `Unify.getRoleConditions()`（`charId` 第 4 位，`Unify.as:2177-2194`）；
/// 读不到职业时只收 `roleConditions==0` 的通用行（**不猜**，不把别职业的行领了）。
List<NineTailRewardRow> nineTailRewardRows(DailyContext ctx) {
  final table = ctx.tables?.call('WhiteDragonTask');
  if (table is! Map) return const <NineTailRewardRow>[];
  final role = roleConditionOf(ctx.rawInfo);
  final out = <NineTailRewardRow>[];
  for (final e in table.entries) {
    final v = e.value;
    if (v is! Map) continue;
    if (asInt(v['resetType'], orElse: -1) != 0) continue;
    final cls = asInt(v['taskClass'], orElse: -1);
    if (cls != 84 && cls != 85) continue;
    final rc = asInt(v['roleConditions']);
    if (rc != 0 && (role == null || rc != role)) continue;
    final tab = asInt(v['tabLabel'], orElse: 1);
    // 官方奖励页只显示 3 列（`WDTRewardView.initData`：`tabLabel - 1` 必须在 0..2）；
    // `tabLabel == 4` 是「登录即可领取 buff」那列，不归一次性奖励（用户 2026-11-04）。
    if (tab < 1 || tab > 3) continue;
    final qId = int.tryParse('${e.key}') ?? -1;
    if (qId <= 0) continue;
    out.add(
      NineTailRewardRow(
        qId: qId,
        altId: asInt(v['id']),
        taskClass: cls,
        tabLabel: tab,
        order: asInt(v['order']),
        row: v,
      ),
    );
  }
  out.sort((a, b) {
    final t = a.tabLabel.compareTo(b.tabLabel);
    if (t != 0) return t;
    final o = a.order.compareTo(b.order);
    return o != 0 ? o : a.qId.compareTo(b.qId);
  });
  return out;
}

/// 高级列解锁了吗：`info.whiteDragon.openTaskType[85]` 有真值（官方 `updateBtn`）。
bool nineTailSuperUnlocked(DailyContext ctx) {
  final wd = ctx.whiteDragon;
  if (wd is! Map) return false;
  final open = wd['openTaskType'];
  if (open is! Map) return false;
  final v = open['85'] ?? open[85];
  if (v == null) return false;
  if (v is bool) return v;
  final n = asInt(v, orElse: -1);
  if (n >= 0) return n != 0;
  final s = '$v'.trim();
  return s.isNotEmpty && s != 'false' && s != 'null';
}

/// 存档里某行一次性奖励的状态（先查表键，再查行内 id）；没记录 → 0（未开始）。
int nineTailStatus(DailyContext ctx, NineTailRewardRow r) {
  for (final id in <int>[r.qId, r.altId]) {
    if (id <= 0) continue;
    final q = ctx.questMap[id];
    if (q is Map) return asInt(q['status']);
  }
  return 0;
}

/// 现在可领的一次性奖励会发**哪些道具**（9 位 subType）—— 给
/// `BagRewards.itemsOf` 用的取值器（引擎逐步执行前判背包用）。
///
/// 数据链：`WhiteDragonTask[].rewardId` → `Reward[rewardId]` 的 `subType`
/// （逗号分隔的 9 位道具 id，实测 `11192 → 101022075,101001001,101022076`）。
/// 只算**这一刻真能领的**行（`status==2`、高级列已解锁）—— 与
/// [nineTailClaimableIds] 同一口径，多算会虚报占格、少算会漏拦。
///
/// 算不出来（缺表 / 缺 `Reward` 行）→ 空，引擎当「没有道具奖励」**不拦**
/// （P0：判不了不猜，宁可交给服务端）。
List<String> nineTailRewardItemIds(DailyContext ctx) {
  final tables = ctx.tables;
  if (tables == null) return const <String>[];
  final rewardTable = tables('Reward');
  if (rewardTable is! Map) return const <String>[];
  final superOn = nineTailSuperUnlocked(ctx);
  final out = <String>[];
  for (final r in nineTailRewardRows(ctx)) {
    if (nineTailStatus(ctx, r) != 2) continue;
    if (r.taskClass == 85 && !superOn) continue;
    final raw = rewardTable['${asInt(r.row['rewardId'])}'];
    if (raw is! Map) return const <String>[]; // 缺行 → 这条奖励判不了
    if ('${raw['type'] ?? ''}' != 'item') continue; // 货币 / 非道具奖励不占背包
    for (final part in '${raw['subType'] ?? ''}'.split(',')) {
      final id = part.trim();
      if (id.isEmpty || id == '-1' || id == 'null') continue;
      if (!out.contains(id)) out.add(id);
    }
  }
  return out;
}

/// 现在可领的一次性奖励 qId（`status==2`；高级列未解锁不领）。
List<int> nineTailClaimableIds(DailyContext ctx) {
  final rows = nineTailRewardRows(ctx);
  if (rows.isEmpty) return const <int>[];
  final superOn = nineTailSuperUnlocked(ctx);
  final byId = <int, NineTailRewardRow>{};
  for (final r in rows) {
    byId[r.qId] = r;
    if (r.altId > 0) byId[r.altId] = r;
  }
  final out = <int>[];
  for (final q in <SavedQuest>[
    ...questsOfClass(ctx.questMap, 84),
    ...questsOfClass(ctx.questMap, 85),
  ]) {
    if (q.status != 2) continue;
    final r = byId[q.id];
    if (r == null) continue;
    if (r.taskClass == 85 && !superOn) continue;
    out.add(q.id);
  }
  return out;
}

/// 卡片标题覆写 = 当前活动「奖励」页签名（如「九尾奖励」；其他职业不同）。
///
/// 名字取 `WhiteDragonHelper` 行 `titleName` 按 `;` 分段后的**第 3 段**
/// （官方 `WhiteDragonTaskModule.createBtnText` 用它当页签文字，第 1 段隐藏）。
/// 拿不到 → null（UI 退回静态名「九尾奖励」，**不猜**）。
String? nineTailRewardTitle(DailyContext ctx) {
  final table = ctx.tables?.call('WhiteDragonHelper');
  final actId = whiteDragonActivityId(ctx.whiteDragon);
  Map? helper = actId == null ? null : whiteDragonHelperRow(table, actId);
  helper ??= _helperByRole(table, roleConditionOf(ctx.rawInfo));
  if (helper == null) return null;
  final parts = '${helper['titleName'] ?? ''}'
      .split(';')
      .map((s) => s.trim())
      .toList();
  if (parts.length < 3) return null;
  final t = parts[2];
  return (t.isEmpty || t == 'null') ? null : t;
}

/// `tabLabel` → 详情分组名（官方 `WDTRewardView.onTabbarChange` 的三个页签名）。
String nineTailTabName(int tabLabel) => switch (tabLabel) {
  1 => '当前等级',
  2 => '主线星数',
  3 => '战力',
  _ => '奖励',
};

/// `WhiteDragonHelper` 按**职业序号**取行（表键 = `Unify.getRoleConditions()`，
/// 见 `WDTProxy.help`）；认不出 → null。
Map? _helperByRole(Object? table, int? role) {
  if (table is! Map || role == null) return null;
  final row = table['$role'] ?? table[role];
  return row is Map ? row : null;
}
