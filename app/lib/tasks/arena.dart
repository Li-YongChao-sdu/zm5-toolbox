import '../core/util.dart';
import '../domain/challenge_target.dart';
import 'dungeon_run_params.dart';
import 'fight_preset.dart';
import 'gain_log.dart';
import 'service/fight_time.dart';
import 'service/rate_limit.dart';
import 'task.dart';

/// **竞技场**（`FunctionOpen name=arena` / `Challenge id=1`）与**报名**。
///
/// ## 打（`arenaHandler`）
/// 官方链路（`modules/arena/model/ArenaProxy.as:164-235` + `controllers/battle/MissonCompleteCmd.as:127-134`）：
/// `scene.arenaHandler.getArenaInfo {}` → 回包 `recommend[]`（每项 `rid`；**玩家点一个**，
/// 我们取最后一个带 `rid` 的项）→ **`scene.arenaHandler.getArenaTargetInfo {targetId}`**
/// （取对手 `userData`，服务端据此记下"这一局打谁"）→ 进战斗 →
/// **`scene.arenaHandler.beginArenaBattle {}`（body 空）** →（打完）→
/// `scene.arenaHandler.endArenaBattle {targetId: targetInfo.userData.rid, win}`。
/// · **只有竞技场有 `getArenaTargetInfo`**；**斗宠直接进战斗**（`startFight` 里 arena 才走它）。
/// · 两条 `beginArenaBattle` 的 body **都是 `{}`** —— 早期我们照第三方脚本发了 `{targetId}`，
///   现按官方改回空 body（2026-10-17）。
/// · 结算 `targetId` 取 **`getArenaTargetInfo` 回包 `userData.rid`**；取不到才退 begin 的
///   `userData.rid`、再退推荐里的 `rid`。
/// · **对手会不会换**：名单按名次/功勋给，**功勋不变 → 名单不变**（我们不报名时功勋不长，
///   故一直打同一个，这与客户端一致；不是 bug）。
/// · **每日免费场次上限**：`Challenge` 表 id=1（竞技场）/ 2（斗宠）的 `jjcChallengeNum`，
///   值是 `"10;5;5;5;5;10;10"`，**按「周日~周六」排列**（`ArenaHomeView.as:75`
///   `split(";")[DateModelManager.week]`，`week` 0=周日…6=周六）。
/// · **已打场次**：存档 `info.everyWeekSetting.arenaSetting.week[星期索引]`
///   （斗宠 `petArenaSetting.week`，`ArenaHomeView.as:86-87`）→
///   **今日剩余 = 上限 − week[同一格]**（缺键 = 0）。
///   **真服实测定案（2026-10-15，`tool/probe_arena.dart`）**：这份计数就在**进档整档**
///   里（entry 回包 `info.everyWeekSetting.arenaSetting.week = {4: 2}`）；
///   而「打开面板」的 `getArenaInfo` 回包**不带** `arenaSetting`（只带
///   `arenaWinNumCurr/Total`）。所以取源 = 会话镜像（= 进档整档 + 回包增量），
///   见 [arenaSettingSource]；**不另发补读请求**（P0 红线②）。
/// · **只走免费**：免费场次用完即停，**绝不**调 `beginArenaBattleWithTicket`（20 点券/场）。
///
/// ⚠️ `getArenaInfo` 是「打开竞技场面板」才发的读取；我们是在跑的时候**替用户点开面板**
/// （与 `docs/DEV.md §0` 偏差登记 #2/#3 同类的触发时机差异），故它在 [TaskInfo.routes] 里。
///
/// ## 报名（`scene.arenaHandler.applyFor {index: 0}`，`ArenaApplyMediator.as:27`）
/// 时段配置 `ChallengeApply` id=1（竞技场）/ 2（斗宠）：`applyStartTime "5-16:00:00"` ～
/// `applyEndTime "7-22:00:00"`（`5`=周五 16:00 → `7`=周日 22:00）。判据复刻
/// `modules/arena/ArenaModule.as:84-118`（用**服务器时间**把两端折成「本周五 16:00 ~
/// 本周日 22:00」连续区间）。**已报名** = `info.everyWeekSetting.applyForArenaTime > 0`
/// （斗宠 `applyForPetArenaTime`；`ArenaModule.as:107-115`，报名回包会更新它）。
const String _routeArenaInfo = 'scene.arenaHandler.getArenaInfo';

/// 官方**进战斗前**先发这条取对手 `userData`（`ArenaProxy.startFight` → `onGetArenaTargetInfo`），
/// 服务端据此记下"这一局打谁"；结算的 `targetId` 也用它（`MissonCompleteCmd.as:127-134`）。
/// **只有竞技场有这一步**，斗宠直接进战斗。
const String _routeArenaTargetInfo = 'scene.arenaHandler.getArenaTargetInfo';
const String _routeArenaBegin = 'scene.arenaHandler.beginArenaBattle';
const String _routeArenaEnd = 'scene.arenaHandler.endArenaBattle';
const String _routeArenaApply = 'scene.arenaHandler.applyFor';

const List<String> kArenaBattleRoutes = <String>[
  _routeArenaInfo,
  _routeArenaTargetInfo,
  _routeArenaBegin,
  _routeArenaEnd,
];
const List<String> kArenaApplyRoutes = <String>[_routeArenaApply];

/// 竞技场 / 斗宠「进图时长 / 时间抖动」的**默认值**（任务参数默认值与执行层缺键回退
/// **同一处给**，防两处漂移）。两处同一个档：**15±3**（用户 2026-10-20 拍板）。
///
/// 为什么是 15±3：服务端对「开战」的限流判据是**两次开战之间 ≥ 10 秒**（探针实测，
/// 见 [kArenaGap]）→ 这里最坏 15−3 = 12 秒，再加 [kArenaGap] 的 1 秒 ≥ 13 秒，稳过。
const int kArenaFightSec = 15;
const int kArenaFightJitter = 3;

/// 服务端对「开战」的硬门槛：两次 `beginArenaBattle` 之间 ≥ 10 秒。
///
/// 依据同 [kArenaGap]（2026-10-20 `tool/probe_arena_gap.dart` 真打实测，账号 `test`）。
/// 所以**内置模板的「快 / 开了」两档不能真按 30% / 1 秒给**，见 [arenaFightDefaults]。
const int kArenaBeginMinGapSec = 10;

/// **内置模板档位下**的进图时长 / 抖动（[DailyContext.preset] 为空 = 原值 15±3）。
///
/// 「快的一批 / 开了」要缩到 30% / 1 秒，但服务端卡「两次开战 ≥ 10 秒」
/// （[kArenaBeginMinGapSec]）→ 缩完会被判「请勿频繁请求」，所以按档保底：
///
/// | 档位 | 进图时长 | 抖动 | 最坏间隔 |
/// |---|---|---|---|
/// | 稳如老狗 | 15 | 3 | 15−3+1 = 13 秒 |
/// | 快的一批 | 12 | 2 | 12−2+1 = 11 秒 |
/// | 开了 | 11 | 0 | 11+1 = 12 秒 |
///
/// 抖动再夹一次：`sec − jitter ≥ 10 − 1`（1 = [kArenaGap] 的缓冲）。
({int sec, int jitter}) arenaFightDefaults(DailyContext ctx) {
  var sec = presetSecOf(ctx.preset, kArenaFightSec);
  var jitter = presetJitterOf(ctx.preset, kArenaFightJitter);
  final preset = ctx.preset;
  if (preset != null) {
    final floor = preset.tier == FightPresetTier.on ? 11 : 12;
    if (sec < floor) sec = floor;
    final maxJitter = sec - (kArenaBeginMinGapSec - 1);
    if (jitter > maxJitter) jitter = maxJitter < 0 ? 0 : maxJitter;
  }
  return (sec: sec, jitter: jitter);
}

/// 竞技场 / 斗宠「打」的参数：**刷图次数**（默认 = `min(今日上限, 今日剩余)`）+ 进图时长 / 抖动。
///
/// 用户 2026-10-18：与其它刷图类活动统一 —— 默认把今天还剩的免费场次打满，可调小。
List<TaskParam> arenaBattleParams(DailyContext ctx, {required bool pet}) {
  final st = arenaFreeState(
    ctx.tables?.call('Challenge'),
    ctx.serverTime,
    pet: pet,
    setting: arenaSettingSource(ctx, pet: pet),
  );
  final timesDef = timesParamDefault(st?.limit ?? 0, st?.left);
  final fight = arenaFightDefaults(ctx);
  return <TaskParam>[
    const TaskParam(
      key: 'opponent',
      label: '挑战对手',
      kind: TaskParamKind.choice,
      def: 'recommend',
      options: ['推荐对手', '默认对手', '备用对手', '备用对手2'],
      optionValues: ['recommend', 'default', 'backup', 'backup2'],
      hint: '固定对手在开战前核对身份，只使用免费次数',
    ),
    TaskParam(
      key: 'times',
      label: '次数',
      kind: TaskParamKind.int,
      def: timesDef,
      min: 1,
      max: 99,
      hint: '最多打几场（默认 = 今日剩余免费场次；受免费场次上限限制，取较小值）',
    ),
    TaskParam(
      key: 'clearSec',
      label: '刷图时间',
      def: fight.sec,
      min: kFightSecMin,
      max: kFightSecMax,
      hint: '每场「开打 → 结算」之间在关卡里耗的秒数；每场各抽一次抖动（默认 15±3 秒）',
    ),
    TaskParam(
      key: 'jitterSec',
      label: '时间抖动',
      def: fight.jitter,
      min: 0,
      max: kJitterSecMax,
      // 与其它打图任务一致：抖动归入「高级」。
      advanced: true,
      hint: '实际用时在「刷图时间 ±N 秒」之间随机（0 = 每次一样长）；默认 3 秒',
    ),
  ];
}

/// 竞技场（打）。
class ArenaTask implements Task {
  @override
  TaskInfo get info {
    return TaskInfo(
      type: 'arena',
      title: '竞技场',
      description: '打今日剩余免费场次，不花点券',
      group: '竞技',
      sub: '竞技场',
      routes: kArenaBattleRoutes,
      functionOpenName: 'arena',
      // 战后奖励由服务端结算回包给（`endArenaBattle.give`），事前不可判。
      bagRewards: BagRewards.deferred(),
      // 四态：🟢「今日剩余 N 场」（规则给）、🔵「今日免费场次已打完」、
      // 🔴「功能未开启（等级不足）」（`functionUnlock` 给）。
      statusCopy: const TaskStatusCopy(done: '今日次数已用尽'),
      // 「刷图次数」（默认 = 今日剩余免费场次）+ 进图时长 / 抖动（**每个方案各存一份**，
      // 默认值见 [arenaFightDefaults]）；参数要读存档算默认值 → 走 `paramsFor`。
      params: const <TaskParam>[],
      paramsFor: (ctx) => arenaBattleParams(ctx, pet: false),
      // 走统一的配置对话框（自适应左侧标签 + 高级区）。
      // 竞技场结算路由 `endArenaBattle` 只带 `{targetId, win}`：
      // 道具 / 法宝 / Boss卡 / 战绩都没有字段可发，所以这里不声明那些参数。
      dungeonConfigFor: (_) =>
          DungeonConfigSpec(midOf: (_) => 0, targetMids: (_) => const <int>[]),
    );
  }

  @override
  Future<TaskResult> run(TaskContext ctx) =>
      runArenaBattles(ctx, pet: false, label: '竞技场');
}

/// 竞技场报名。
class ArenaApplyTask implements Task {
  @override
  TaskInfo get info => const TaskInfo(
    type: 'arena_apply',
    title: '竞技场报名',
    description: '报名参加下一届竞技场（报名时段：周五 16:00 至周日 22:00）',
    group: '竞技',
    sub: '竞技场',
    routes: kArenaApplyRoutes,
    // 等级门槛（`FunctionOpen` 行 `arena`：30 级，与竞技场本体同一道门）。
    functionOpenName: 'arena',
    // 报名只登记名次、不发背包道具。
    bagRewards: BagRewards.none(),
    // 四态：🟢「可报名」、🔵「已报名」、🔴「不在报名时段」。
    // 「报名时段：周五 16:00 至周日 22:00 + 当前状态」放**详情**（ⓘ 小弹层，
    // 由 `ArenaApplyRule.fullDetail` 给），芯片只留一句短后缀。
    statusCopy: TaskStatusCopy(ready: '可报名', done: '已报名', blocked: '不在报名时段'),
  );

  @override
  Future<TaskResult> run(TaskContext ctx) =>
      runArenaApply(ctx, pet: false, label: '竞技场报名');
}

// ---------------------------------------------------------------------------
// 共用的算法（任务与状态规则**同一处实现**，防两处漂移）

/// 竞技场 / 斗宠的星期索引：**0=周日 … 6=周六**（官方 `DateModelManager.week`
/// = `serveDate.day`，`DateModelManager.as:420-424`）。
/// Dart 的 `weekday` 是 1=周一 … 7=周日 → `% 7` 后周日=0。
int arenaWeekIndex(DateTime serverTime) => serverTime.weekday % 7;

/// `Challenge` 表里**当天**的免费场次上限（`jjcChallengeNum` 按星期索引取）。
/// 表缺失 / 串不符 / 索引越界 → null（调用方别据此判「没有」）。
int? arenaDailyLimit(Object? table, DateTime serverTime, {required bool pet}) {
  final row = _rowById(table, pet ? 2 : 1);
  if (row == null) return null;
  final s = row['jjcChallengeNum'];
  if (s is! String || s.isEmpty) return null;
  final parts = s.split(';');
  final i = arenaWeekIndex(serverTime);
  if (i < 0 || i >= parts.length) return null;
  final v = int.tryParse(parts[i].trim());
  return (v == null || v < 0) ? null : v;
}

/// 本周该星期的**已打场次**（存档 `arenaSetting.week[星期]` / `petArenaSetting.week[星期]`）；
/// 缺键 / 形状不符 → 0。
int arenaWeekUsed(Object? setting, int weekIndex) {
  if (setting is! Map) return 0;
  final week = setting['week'];
  if (week is! Map) return 0;
  return asInt(week[weekIndex] ?? week['$weekIndex']);
}

/// 竞技场/斗宠「本周已打」的**数据源收口**（任务与状态规则共用这一处，防两处漂移）。
///
/// 来源**只有一个**：官方「进入档」整档的 `info.everyWeekSetting.arenaSetting`
/// （斗宠 `petArenaSetting`），斗宠/竞技场的 `getArenaInfo` 回包**不带**它
/// （真服实测定案 2026-10-15，见文件头）。取源顺序（都是同一份存档数据，不是两次读取）：
/// * `ctx.arenaSetting` / `ctx.petArenaSetting` —— 会话镜像（跑完 begin/end 回包还会就地更新，最新）；
/// * `ctx.everyWeek['arenaSetting' | 'petArenaSetting']` —— 原始 `everyWeekSetting` 桶。
///   日常页跑前只传了 `everyWeek`（没传 `arenaSetting` 字段），这条兜底正是给它用的；
/// * 都没有 → `null`：**已进档**（`everyWeek` 桶非空）时 = 本周没打过（服务端省略零值 key）
///   → 已打记 0，照常给「剩余 N 场」；**没进档**（桶为空）才是判不了 → 不显示数字（不谎报满场）。
Object? arenaSettingSource(DailyContext ctx, {required bool pet}) {
  final key = pet ? 'petArenaSetting' : 'arenaSetting';
  final mirror = pet ? ctx.petArenaSetting : ctx.arenaSetting;
  if (mirror != null) return mirror;
  final week = ctx.everyWeek[key];
  if (week != null) return week;
  return null;
}

/// 今日剩余免费场次 = 上限 − 已打（不为负）。
int arenaFreeLeft({required int limit, required int used}) {
  final left = limit - used;
  return left < 0 ? 0 : left;
}

/// 今日「剩余 / 上限 / 已打」（**任务与状态规则共用这一处算法**）；
/// 配置表缺失 / 索引越界 → null（不猜）。
({int left, int limit, int used})? arenaFreeState(
  Object? challengeTable,
  DateTime serverTime, {
  required bool pet,
  required Object? setting,
}) {
  final limit = arenaDailyLimit(challengeTable, serverTime, pet: pet);
  if (limit == null) return null;
  final used = arenaWeekUsed(setting, arenaWeekIndex(serverTime));
  return (
    left: arenaFreeLeft(limit: limit, used: used),
    limit: limit,
    used: used,
  );
}

/// 报名时段：把 `applyStartTime/applyEndTime`（如 `"5-16:00:00"`）折成
/// 「本周五 16:00 ~ 本周日 22:00」连续区间，`now` 落在区间内 = 可报名。
///
/// 复刻 `ArenaModule.as:84-118`：只用**服务器时间**；星期用「周日~周六」口径
/// （`weekChange` = `day==0 ? 7 : day` = Dart `weekday`）。配置缺失 / 串不符 → **true**
/// （判不了就不拦，由调用方决定）。
bool arenaApplyOpen(DateTime now, Object? table, {required bool pet}) {
  final row = _rowById(table, pet ? 2 : 1);
  if (row == null) return true;
  final start = parseApplyTime('${row['applyStartTime']}');
  final end = parseApplyTime('${row['applyEndTime']}');
  if (start == null || end == null) return true;
  final wd = now.weekday; // 1=周一 … 7=周日，恰是官方 `weekChange` 的取值域
  // 官方先在「周五~周日」这个数值区间内筛一次（`start.dow <= weekChange <= end.dow`）。
  if (wd < start.dow || wd > end.dow) return false;
  final base = DateTime(now.year, now.month, now.day);
  final sd = base.add(Duration(days: start.dow - wd));
  final ed = base.add(Duration(days: end.dow - wd));
  final s = DateTime(sd.year, sd.month, sd.day, start.h, start.m, start.s);
  final e = DateTime(ed.year, ed.month, ed.day, end.h, end.m, end.s);
  return !now.isBefore(s) && !now.isAfter(e);
}

/// 报名时段配置 → `(start: "周五 16:00", end: "周日 22:00")`，供详情弹层显示
/// （`ArenaApplyRule.fullDetail`）。表 / 串缺失 → null（**不编**）。
({String start, String end})? arenaApplyWindow(
  Object? table, {
  required bool pet,
}) {
  final row = _rowById(table, pet ? 2 : 1);
  if (row == null) return null;
  final s = parseApplyTime('${row['applyStartTime']}');
  final e = parseApplyTime('${row['applyEndTime']}');
  if (s == null || e == null) return null;
  return (start: _momentText(s), end: _momentText(e));
}

/// `(dow: 5, h: 16, m: 0)` → `"周五 16:00"`（星期口径同配置：1=周一 … 7=周日）。
String _momentText(({int dow, int h, int m, int s}) t) =>
    '周${_weekName(t.dow)} ${_two(t.h)}:${_two(t.m)}';

String _weekName(int dow) => switch (dow) {
  1 => '一',
  2 => '二',
  3 => '三',
  4 => '四',
  5 => '五',
  6 => '六',
  7 => '日',
  _ => '？',
};

String _two(int v) => v < 10 ? '0$v' : '$v';

/// `"5-16:00:00"` → `(星期: 5, 时: 16, 分: 0, 秒: 0)`；串不符 → null。
({int dow, int h, int m, int s})? parseApplyTime(String s) {
  if (s.isEmpty || s == 'null') return null;
  final parts = s.split('-');
  if (parts.length != 2) return null;
  final dow = int.tryParse(parts[0].trim());
  if (dow == null) return null;
  final t = parts[1].split(':').map((x) => int.tryParse(x.trim())).toList();
  if (t.length < 2 || t[0] == null || t[1] == null) return null;
  return (dow: dow, h: t[0]!, m: t[1]!, s: t.length > 2 ? (t[2] ?? 0) : 0);
}

/// 竞技场 / 斗宠「打」的完整流程（两条任务共用；[pet] 区分 handler 与存档字段）。
Future<TaskResult> runArenaBattles(
  TaskContext ctx, {
  required bool pet,
  required String label,
}) async {
  final String targetMode;
  try {
    targetMode = challengeTargetMode(ctx.params['opponent']);
  } on FormatException catch (e) {
    return TaskResult.fail(e.message);
  }
  final preset = kChallengeOpponents[targetMode];
  final d = ctx.daily;
  if (d == null) {
    return TaskResult.fail('$label：缺存档上下文（判不了日期/已打场次）');
  }
  final limit = arenaDailyLimit(
    ctx.tables?.call('Challenge'),
    d.serverTime,
    pet: pet,
  );
  if (limit == null) {
    return TaskResult.fail('$label：缺 Challenge 配置表（判不了免费上限）');
  }
  // 斗宠：斗宠阵容里**不足 3 只**（服务端真正开打要求正好 3 只，拒绝文案
  // 「请前往布阵界面上阵3只宠物」）→ 一包都不发（服务端会拒、白挨一次；与芯片
  // 「不可执行」同判据，见 `ArenaFreeRule.check`）。
  // 读不到阵容（未进档）→ 判不了不拦（**不谎报**）。
  if (pet) {
    final lineup = d.panel?.petLineupCount;
    if (lineup != null && lineup < 3) {
      return TaskResult.fail('$label：阵容不足 3 只');
    }
  }
  final h = pet ? 'petArenaHandler' : 'arenaHandler';
  // 场与场之间的间隔**按任务各自给**（斗宠 / 竞技场各一份，不共用兜底值）。
  final gap = pet ? kPetArenaGap : kArenaGap;
  final idx = arenaWeekIndex(d.serverTime);
  // 已打场次：会话镜像 / 进档整档（同一份数据，见 arenaSettingSource）。
  var used = arenaWeekUsed(arenaSettingSource(d, pet: pet), idx);

  // 「刷图次数」参数（默认 = 今日剩余免费场次）作为可调上限；执行层再按剩余兜底
  // （填大了也只会按剩余生效）。
  final left0 = arenaFreeLeft(limit: limit, used: used);
  final want = asInt(ctx.params['times'], orElse: 0);
  var planned = left0;
  if (want > 0 && want < planned) planned = want;
  if (planned <= 0) {
    return TaskResult.ok('$label：今日免费场次已打完（$used/$limit）');
  }

  // 每场「开打 → 结算」之间的等待 = **本任务的进图时长 ± 时间抖动**（任务参数，
  // 每个方案各存一份；缺键 → 该任务默认档，见 [kArenaFightSec]）；
  // **每场各抽一次**抖动（不是整轮一次）。
  final fightSec = asInt(ctx.params['clearSec'], orElse: kArenaFightSec);
  final fightJitter = asInt(ctx.params['jitterSec'], orElse: kArenaFightJitter);
  final rng = ctx.rng;

  // 每场获得物**并进本场那一行**（别让单点「获得：…」跑到结算行之前）。
  ctx.quietGains = true;
  var done = 0;
  String? actorRid;
  for (var i = 0; i < planned; i++) {
    // **停止的唯一检查点**：上一场（开打→结算）打完，下一场不再开。
    if (ctx.stopBeforeNextRound(label, done: done, total: planned)) break;
    // 每轮读当前存档镜像；不能把上一档的次数或开始时的快照当作剩余额度。
    final liveInfo = ctx.saveInfo?.call();
    if (ctx.saveInfo != null && liveInfo is! Map) {
      return TaskResult.fail('存档数据未就绪，已停止');
    }
    if (liveInfo is Map) {
      final weekly = liveInfo['everyWeekSetting'];
      if (weekly is! Map) return TaskResult.fail('挑战次数未就绪，已停止');
      final liveUsed = arenaWeekUsed(
        weekly[pet ? 'petArenaSetting' : 'arenaSetting'],
        idx,
      );
      if (liveUsed > used) used = liveUsed;
    }
    if (arenaFreeLeft(limit: limit, used: used) <= 0) break;
    // **每场重新取一次推荐对手**：官方在游戏里每打一场会自动刷新对手（用户拍板：
    // 每场都刷新、每场取 `recommend` 末位）。轮内首包不需等间隔 → gap=0。
    final infoResp = await callWithThrottle(
      ctx,
      'scene.$h.getArenaInfo',
      const <String, Object?>{},
      gap: Duration.zero,
    );
    // **取 recommend 最后一个带 rid 的项**作为对手（不是第一个）：竞技场 begin/结算
    // 用它，斗宠 begin 不带参数但结算 targetId 与日志也用它。
    if (preset != null && (infoResp is! Map || serverError(infoResp) != null)) {
      return TaskResult.fail('读取挑战状态失败，已停止');
    }
    final self = infoResp is Map ? infoResp['self'] : null;
    if (preset != null && (self is! Map || self['rid'] is! String)) {
      return TaskResult.fail('当前存档身份未就绪，已停止');
    }
    if (preset != null && self is Map) {
      final currentRid = self['rid'] as String;
      if (actorRid != null && actorRid != currentRid) {
        return TaskResult.fail('出战存档已变化，已停止');
      }
      actorRid = currentRid;
    }
    if (preset != null && self is Map && self['rid'] == preset.rid) {
      return TaskResult.fail('不能挑战当前存档，请选择备用对手');
    }
    final rid =
        preset?.rid ??
        _targetRid(infoResp is Map ? infoResp['recommend'] : null);
    if (rid == null) {
      if (i == 0) {
        return TaskResult.fail('$label：没有推荐对手（getArenaInfo 未返回 recommend）');
      }
      // 循环中途某场取不到对手 → 停手（不空转、不烧次数）。
      ctx.log.warn('task', '$label：第 ${i + 1} 场取不到推荐对手，停止');
      break;
    }
    // **竞技场：官方进战斗前先发 `getArenaTargetInfo {targetId}`** 取对手 `userData`
    //（服务端据此记下"这一局打谁"，结算的目标也用它）。**斗宠没有这一步**（直接进战斗）。
    String? targetInfoRid;
    if (preset != null) {
      final route = pet
          ? 'scene.petArenaHandler.getArenaUserData'
          : _routeArenaTargetInfo;
      final ti = await safeRequest(ctx, route, <String, Object?>{
        'targetId': rid,
      });
      final data = verifiedChallengeOpponent(ti, rid, pet: pet);
      if (data == null) {
        return TaskResult.fail('${preset.label}资料核对失败，已停止');
      }
      targetInfoRid = rid;
      ctx.log.debug('task', '$label ${preset.label} · ${data['name']} · $rid');
    } else if (!pet) {
      final ti = await callWithThrottle(
        ctx,
        'scene.$h.getArenaTargetInfo',
        <String, Object?>{'targetId': rid},
        gap: Duration.zero,
      );
      targetInfoRid = _userDataRid(ti);
    }
    // **开战 = 每场与上一场之间的节流点**：第 1 场不用等，之后每场开打前先等
    // 各自的间隔（竞技场 [kArenaGap] / 斗宠 [kPetArenaGap]；限流挂在「真正开战」上，
    // 见 `service/rate_limit.dart`）。
    // 推荐模式沿用空 body；指定斗宠按 Python 已有实现显式传目标（DEVIATIONS）。
    final Object? begin;
    if (preset != null) {
      if (i > 0) await ctx.wait(gap);
      // Python 的指定斗宠入口显式传目标；竞技场由查询步骤选择，仍用空 body。
      begin = await safeRequest(
        ctx,
        'scene.$h.beginArenaBattle',
        pet ? <String, Object?>{'targetId': rid} : const <String, Object?>{},
      );
    } else {
      begin = await callWithThrottle(
        ctx,
        'scene.$h.beginArenaBattle',
        const <String, Object?>{},
        gap: i == 0 ? Duration.zero : gap,
      );
    }
    if (preset != null && !challengeSucceeded(begin)) {
      return TaskResult.fail('开战未确认成功，已停止');
    }
    if (preset != null && begin is Map && serverError(begin) == null) {
      final actual = challengeResponseRid(begin);
      if ((actual != null && actual != rid) || challengeHasConsumption(begin)) {
        return TaskResult.fail('开战目标或消耗异常，已停止');
      }
    }
    if (begin == null || serverError(begin) != null) {
      ctx.log.warn('task', '$label：第 ${i + 1} 场开战被拒，停止（免费段不外呼点券）');
      break;
    }
    // begin 回包带最新已打场次（官方 `EveryWeekSetting.initData`）→ 就地更新。
    final nu = _usedFromResponse(begin, pet, idx);
    // 无权威计数时也占用本轮名额，绝不因回包省略次数而重复开局。
    used = nu != null && nu > used ? nu : used + 1;

    // 每场各抽一次抖动（任务参数现取）；等待走**公共分片等待器** —— 条按时间推进、
    // 秒在跳（用户 2026-10-20：竞技场 / 斗宠原来**完全没有进度行**，等 47 秒一片空白）。
    await ctx.waitWithProgress(
      label: label,
      duration: Duration(
        seconds: fightSleepSeconds(fightSec, fightJitter, rng.nextDouble()),
      ),
      done: i,
      rounds: planned,
      phase: '打图中',
    );

    // 结算 `targetId`：**官方取 `getArenaTargetInfo` 回包的 `userData.rid`**
    //（`MissonCompleteCmd.as:130` 的 `BattleLevelParam(...).Response.rid`）；
    // 取不到才退回 begin 的 `userData.rid`、再退回推荐里的 `rid`。
    final target = targetInfoRid ?? _userDataRid(begin) ?? rid;
    final end = preset != null
        ? await safeRequest(ctx, 'scene.$h.endArenaBattle', <String, Object?>{
            'targetId': target,
            'win': 1,
          })
        : await callWithThrottle(
            ctx,
            'scene.$h.endArenaBattle',
            <String, Object?>{'targetId': target, 'win': 1},
            gap: Duration.zero,
          );
    if (preset != null && !challengeSucceeded(end)) {
      return TaskResult.fail('结算未确认成功，已停止');
    }
    if (preset != null && challengeHasConsumption(end)) {
      return TaskResult.fail('结算出现非预期消耗，已停止');
    }
    final ok = end != null && serverError(end) == null;
    if (ok) {
      done++;
    }
    final nu2 = _usedFromResponse(end, pet, idx);
    if (nu2 != null) used = nu2;
    final gain = ok ? gainsOfResponse(end, itemName: ctx.itemName) : null;
    if (ok) {
      // 每场明细只进 debug（含对手 id）；获得由结果行统一汇总。
      ctx.log.debug(
        'task',
        '$label 第 ${i + 1}/$planned 场 · 对手 $target · ${gain == null ? '完成' : '获得 $gain'}',
      );
      ctx.progress(
        label: label,
        done: done,
        total: planned,
        phase: '完成',
        fraction: planned > 0 ? done / planned : null,
      );
    } else {
      ctx.log.debug('task', '$label 第 ${i + 1}/$planned 场 · 对手 $target · 结算失败');
      ctx.progress(
        label: label,
        done: done,
        total: planned,
        phase: '第 ${i + 1} 场失败',
        fraction: planned > 0 ? done / planned : null,
      );
    }

    // 结算失败 = 这一场的次数已经白扣了 → 停手（不再烧剩余次数）。
    if (!ok) break;
    if (i >= planned - 1) break;
    // 免费次数用完 → 不再开下一场（**绝不自动转点券那条**）。
    if (arenaFreeLeft(limit: limit, used: used) <= 0) break;
    // （场与场之间的空等由**下一场 begin 前的各自间隔**承担，不在这里重复等。）
  }

  // 收尾：删掉瞬时行（结果由引擎写的那一条统一报）。
  ctx.finishProgress();
  final got = ctx.gainedSummary;
  final tail = got == null ? '' : ' · 领取 $got';
  if (ctx.aborted) {
    final left = arenaFreeLeft(limit: limit, used: used);
    return TaskResult.fail('已中止（${ctx.abortReason}）：$done 场，剩 $left 场');
  }
  return ctx.failures.isEmpty
      ? TaskResult.ok(
          '${preset == null ? '' : '${preset.label} · '}$done/$planned 场$tail',
        )
      : TaskResult.fail('${ctx.summarize()}（$done 场）$tail');
}

/// 竞技场 / 斗宠「报名」的完整流程。
Future<TaskResult> runArenaApply(
  TaskContext ctx, {
  required bool pet,
  required String label,
}) async {
  final resp = await call(
    ctx,
    'scene.${pet ? 'petArenaHandler' : 'arenaHandler'}.applyFor',
    const <String, Object?>{'index': 0},
  );
  final err = serverError(resp);
  if (resp == null || err != null) {
    return TaskResult.fail('$label未成功：${err ?? '无响应'}');
  }
  return TaskResult.ok('$label：已报名（第 1 角色）');
}

// ------------------------------------------------------------------ 内部

/// `recommend[]` 里**最后一个**带 `rid` 的对手 rid；没有 → null
/// （竞技场与斗宠同口径：取推荐列表末位）。
String? _targetRid(Object? recommend) {
  if (recommend is! List) return null;
  String? out;
  for (final e in recommend) {
    if (e is! Map) continue;
    final rid = e['rid'];
    if (rid != null && '$rid'.isNotEmpty) out = '$rid';
  }
  return out;
}

/// begin 回包 `userData.rid`（官方 `onGetArenaTargetInfo` 用它做结算目标）；取不到 → null。
String? _userDataRid(Object? begin) {
  if (begin is! Map) return null;
  final ud = begin['userData'];
  if (ud is! Map) return null;
  final rid = ud['rid'];
  return (rid == null || '$rid'.isEmpty) ? null : '$rid';
}

/// 从回包 `everyWeekSetting.{arena|petArena}Setting.week[idx]` 读最新已打场次；
/// 回包没带这个键 → null（不动本地计数，**不猜**）。
int? _usedFromResponse(Object? resp, bool pet, int idx) {
  if (resp is! Map) return null;
  final ew = resp['everyWeekSetting'];
  if (ew is! Map) return null;
  final setting = ew[pet ? 'petArenaSetting' : 'arenaSetting'];
  if (setting is! Map) return null;
  final week = setting['week'];
  if (week is! Map) return null;
  if (!week.containsKey(idx) && !week.containsKey('$idx')) return null;
  return arenaWeekUsed(setting, idx);
}

/// 按 id 取配置行（容忍 `'1'` / `1` 两种键）。
Map? _rowById(Object? table, int id) {
  if (table is! Map) return null;
  final v = table['$id'] ?? table[id];
  return v is Map ? v : null;
}
