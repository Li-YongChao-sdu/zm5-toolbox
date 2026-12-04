import '../domain/account.dart';
import '../domain/fairy.dart';
import '../domain/feather.dart';
import '../domain/forum_signin.dart';
import '../domain/function_open.dart';
import '../domain/panel_facts.dart';
import '../domain/spend_decl.dart' show SpendSpec;
import '../domain/stock.dart' show Stock, StockScope;
import 'fight_preset.dart';
import 'service/gate.dart';
import 'service/online_progress.dart';
import 'task.dart';

/// **六面提示**里的「详情」一面：一行 `标签 / 值`，带色调。
///
/// 详情是**结构化、可多行**的（不像状态后缀只有一句），挂在芯片右侧的 ⓘ 按钮上，
/// 点开是个小弹层（见 `ui/pages/daily_page.dart`）。目前「活跃度」「周末在线奖励」
/// 「龙宫寻宝」「盛典福利」「新手养成」返回详情，其余任务没必要做。
enum DetailTone {
  /// 已完成（已领）。
  done,

  /// 现在就能领。
  claimable,

  /// 还差多少（没到门槛）。
  gap,

  /// 纯说明（不上色）。
  plain,
}

/// 详情里的一行：[label]（如 `30 点`）+ [value]（如 `可领`）+ [tone]（上色）。
///
/// [copy] 非空 = 这一行右侧多一个复制按钮（兑换码这类要转给别人的文本）；
/// 放在第 4 个可选位置参数，老的 `DetailRow(label, value[, tone])` 调用点不受影响。
class DetailRow {
  const DetailRow(
    this.label,
    this.value, [
    this.tone = DetailTone.plain,
    this.copy,
  ]);

  final String label;
  final String value;
  final DetailTone tone;

  /// 复制按钮要写进剪贴板的文本（`null` = 不显示复制按钮）。
  final String? copy;
}

/// 详情里的一张**等宽列表格**：[rows] 每行若干单元格（同表列数一致，行标签就是
/// 每行第一格，不另设字段）；[columns] 表头（空 = 无表头）；[tones] 与 [rows]
/// 同形、可选，为空时所有单元格按 [DetailTone.plain] 上色。
///
/// 渲染只在 `ui/widgets/daily/task_detail_popup.dart` 一处（UI-STYLE §13），
/// 别处不许复制第二份表格。
class DetailTable {
  const DetailTable({
    required this.rows,
    this.columns = const <String>[],
    this.tones,
  });

  final List<List<String>> rows;
  final List<String> columns;
  final List<List<DetailTone>>? tones;
}

/// 详情里的一个分组：[title]（如 `日档位`）+ 若干行，或一张表格。
///
/// `table` 非空时渲染表格、否则照旧渲染 [rows] —— 两者二选一；所以 [table] 做成
/// **可选命名参数**，老的 `DetailGroup(title, rows)` 调用点一行都不用改。
class DetailGroup {
  const DetailGroup(this.title, this.rows, {this.table});

  final String title;
  final List<DetailRow> rows;
  final DetailTable? table;
}

/// 一个任务的**完整详情**：[summary] 一句现状 + 若干 [DetailGroup]。
class TaskDetail {
  const TaskDetail(this.groups, {this.summary});

  final String? summary;
  final List<DetailGroup> groups;
}

/// 一个任务的**三段后缀文案**（状态芯片上「状态词 · 后缀」里那句**后缀**的兜底）。
///
/// 硬规则见 `docs/TASK-FACES.md`：**注册表里每个任务都得给出
/// 这份文案**（漏写 = `status_copy_test.dart` 直接红）。语义：
/// * [ready] —— 🟢 可执行时，规则没给出 inline 后缀（`inlineDetail` 返回 null）就用它；
/// * [done] —— 🔵 已完成时，规则没给出 inline 后缀就用它；
/// * [blocked] —— 🔴 不可执行时，门槛规则没给出更具体 `reasons` 就用它当原因。
///
/// **三段都可以是空串**（= 只显示状态词）：简单任务显式传 [plain] 即可。
/// 每句**一句话、≤14 字**；进度/剩余次数这类数字由规则的 `inlineDetail` 给
///（动态、带数字），别硬塞进这里。
class TaskStatusCopy {
  const TaskStatusCopy({this.ready = '', this.done = '', this.blocked = ''});

  final String ready;
  final String done;
  final String blocked;

  /// 三段皆空：芯片只显示状态词（`可执行` / `已完成` / `不可执行`）。
  static const TaskStatusCopy plain = TaskStatusCopy();
}

/// 扩展的任务信息，包含可执行性规则键名（新日常系统用）。
class DailyTaskInfo {
  const DailyTaskInfo({
    required this.type,
    required this.title,
    required this.description,
    required this.group,
    this.sub = '',
    required this.routes,
    required this.params,
    this.paramsFor,
    this.dungeonConfigFor,
    this.functionOpenName,
    this.isActivity = false,
    this.activityId,
    this.bagRewards,
    this.bagReserve,
    required this.executabilityRules,
    this.statusCopy,
    this.spendScope = StockScope.bagAndWarehouse,
    this.spends,
    this.spendVars,
    this.background = TaskBackgroundMode.none,
    this.backgroundDefault = true,
    this.isFinished,
    this.hideInAll = false,
  });

  /// 从 TaskInfo 创建 DailyTaskInfo（默认无可执行性规则）。
  factory DailyTaskInfo.fromTaskInfo(
    TaskInfo info, {
    List<String> rules = const <String>[],
    TaskStatusCopy? statusCopy,
  }) => DailyTaskInfo(
    type: info.type,
    title: info.title,
    description: info.description,
    group: info.group,
    sub: info.sub,
    routes: info.routes,
    params: info.params,
    paramsFor: info.paramsFor,
    dungeonConfigFor: info.dungeonConfigFor,
    functionOpenName: info.functionOpenName,
    isActivity: info.isActivity,
    activityId: info.activityId,
    bagRewards: info.bagRewards,
    bagReserve: info.bagReserve,
    executabilityRules: rules,
    statusCopy: statusCopy ?? info.statusCopy,
    spendScope: info.spendScope,
    spends: info.spends,
    spendVars: info.spendVars,
    background: info.background,
    backgroundDefault: info.backgroundDefault,
    isFinished: info.isFinished,
    hideInAll: info.hideInAll,
  );

  /// 稳定 key，进日常清单与 `step_results`。
  final String type;
  final String title;

  /// 任务说明（见 [TaskInfo.description]）：任务行问号 + 参数弹窗副标题。
  final String description;

  final String group;
  final String sub;

  /// 这个任务会用到的路由（日常页据此标红危险任务、跑前确认）。
  final List<String> routes;

  /// 可调参数声明（空 = 该任务没有可调参数）。
  final List<TaskParam> params;

  /// 上下文相关参数（见 [TaskInfo.paramsFor]）。
  final List<TaskParam> Function(DailyContext ctx)? paramsFor;

  /// 打图类任务的选图/切图契约（见 [TaskInfo.dungeonConfigFor]）。
  final DungeonConfigSpec? Function(DailyContext ctx)? dungeonConfigFor;

  /// 关联的 FunctionOpen 表 name（如 "teacherStudent"），用于等级/副本/任务门控。
  final String? functionOpenName;

  /// 是否为活动任务（需按 Activity 表时间窗判断）。
  final bool isActivity;

  /// Activity 表 id（isActivity=true 时必填）。
  final int? activityId;

  /// 任务发到背包的奖励声明（三态，见 [BagRewards]）——**必须显式声明**，
  /// 否则运行期没有背包保护、会白烧次数。
  final BagRewards? bagRewards;

  /// 开跑前必须留空的背包格数（见 [BagReserve]）。
  final BagReserve? bagReserve;

  /// 转为 [TaskInfo]（参数弹窗等复用 TaskInfo 接口）。
  TaskInfo toTaskInfo() => TaskInfo(
    type: type,
    title: title,
    description: description,
    group: group,
    sub: sub,
    routes: routes,
    params: params,
    paramsFor: paramsFor,
    dungeonConfigFor: dungeonConfigFor,
    functionOpenName: functionOpenName,
    isActivity: isActivity,
    activityId: activityId,
    bagRewards: bagRewards,
    bagReserve: bagReserve,
    statusCopy: statusCopy,
    spendScope: spendScope,
    background: background,
    backgroundDefault: backgroundDefault,
    isFinished: isFinished,
    hideInAll: hideInAll,
  );

  /// 可执行性规则键名列表，对应 [ExecutabilityEngine] 中注册的规则。
  /// 全部通过才可执行（AND 关系）。
  final List<String> executabilityRules;

  /// **三段后缀文案**（见 [TaskStatusCopy]）；null = 这个任务还没表态 → 架构测试会红。
  final TaskStatusCopy? statusCopy;

  /// 这个任务的消耗能从哪扣（原样取自 [TaskInfo.spendScope]，见那里的边界说明）。
  ///
  /// **判定与执行读同一份**：`SpendPlan` 用它取数、引擎用它决定要不要取料。
  final StockScope spendScope;

  /// 这一步要花什么（见 `TaskInfo.spends`）。
  final SpendSpec? spends;

  /// 声明表里 `item.*` 的取值（见 `TaskInfo.spendVars`）。
  final Map<String, Object?> Function(
    Map<String, Object?> params,
    Object? info,
    Object? Function(String table) tables,
  )?
  spendVars;

  /// 后台队列推进方式（见 [TaskBackgroundMode]；只影响界面字样，不参与判定）。
  final TaskBackgroundMode background;

  /// 后台开关的默认位置（原样取自 [TaskInfo.backgroundDefault]；药园默认关）。
  ///
  /// **必须随 from/toTaskInfo 一起搬** —— 丢了会回落 true，弹窗的后台开关就会
  /// 默认开着（2026-10-27 踩过：`resolveTaskInfo` 漏搬，药园后台默认被打开）。
  final bool backgroundDefault;

  /// 「今天做完了吗」（原样取自 [TaskInfo.isFinished]；后台续跑的唯一判据）。
  final bool? Function(DailyContext ctx, Map<String, Object?> params)?
  isFinished;

  /// 「全部」tab 屏蔽接口：true = 不在聚合视图出现（默认 false）。
  final bool hideInAll;
}

/// 任务的四态身份（**机器可读**）：排序 / 配色 / 状态词全部读它，不再各判一遍 flags。
///
/// 与 [ExecutabilityResult.stateWord] **同序**（`可执行 / 待完成 / 已完成 / 不可执行`），
/// 所以「颜色跟着状态词走」不会漂移 —— 曾经的 bug：`pending` 与 `reasons` 同时成立时，
/// 状态词是「不可执行」而芯片还是黄色沙漏。
enum ExecState { executable, pending, completed, blocked }

/// 可执行性判断结果（**六面**里的四态 + 详情：状态词 + 后缀 + 详情）。
///
/// ⚠️ **对 UI 的契约**：`executable` / `completed` / `reasons` 的含义不变；
/// 芯片直接渲染 [chipText]；[hasDetail] 为真时才显示 ⓘ 详情按钮。
/// **判态只用 [state]**，别再自己组合 `completed` / `pending` / `reasons`。
///
/// **详情按需生成**：判定阶段只问「有没有详情」（[hasDetail]），真正的
/// [fullDetail] 等点开 ⓘ 时才由 [detailBuilder] 现拼 —— 详情要扫配置表 / 拼奖励文案，
/// 每次界面刷新都算一遍是白算。
class ExecutabilityResult {
  const ExecutabilityResult({
    required this.executable,
    required this.reasons,
    this.completed = false,
    this.pending = false,
    this.activityBlocked = false,
    this.stateWord = '可执行',
    this.suffix = '',
    this.hasDetail = false,
    this.detailBuilder,
    this.titleOverride,
    this.nextCheckAt,
    this.manualRunOnCompleted = false,
  });

  final bool executable;
  final List<String> reasons;

  /// 当日已完成的动作（联盟捐献/学艺/授课…）—— UI 单独显示「已完成」。
  final bool completed;

  /// **第 4 态「待完成」**（黄，`2026-10-15` 新增）：活动 / 成长类**今天还有没做完**，
  /// 所以暂时还领不了奖（如活跃度差 N 点、在线时长不够）。它**不是**「做不了」
  /// （不可执行 = 活动没开 / 未达等级 / 未购买 / 未入盟这类真门槛）。
  /// **龙宫寻宝是周任务，不用这一态**。
  final bool pending;

  /// 活动窗判死（`活动已结束` / `活动未开放` / `仅周末开放` / `活动配置加载失败`）。
  ///
  /// 活动窗不是「今天做没做完」，而是**这个玩法已经不存在了** → 它**压过完成态**
  /// （理由见 `executability_engine.dart` 的 `_isActivityGateReason`）。引擎给
  /// [completed] 时已按这条算过，这里再留一份原始标记，供 [state] 表达「压过」的顺序。
  final bool activityBlocked;

  /// 状态词，固定 `可执行` / `已完成` / `不可执行` / `待完成`。
  final String stateWord;

  /// 状态词后的后缀（可为空 = 只显示状态词）。
  final String suffix;

  /// 这个任务**有没有** ⓘ 详情 —— 判定阶段据此决定是否显示按钮。
  ///
  /// 它是轻量判断的结果（只看所需数据/表在不在），**不等于** [fullDetail] 一定拼得出来；
  /// 极端情况下声明了详情却拼不出来时，UI 拿到 null 直接不弹（见 `task_row.dart`）。
  final bool hasDetail;

  /// 详情生成器：**按需调用**，每次 [fullDetail] 都现拼一份。
  ///
  /// 返回 `TaskDetail?`：规则声明了 [hasDetail] 却拼不出来时按 null 处理（不弹）。
  final TaskDetail? Function()? detailBuilder;

  /// 结构化详情；null = 这个任务没有详情（或拼不出来）。
  ///
  /// **getter 现算**（不缓存）：只有真正点开 ⓘ 的调用方才会触发 [detailBuilder]。
  TaskDetail? get fullDetail => detailBuilder?.call();

  /// **标题覆写**（可空）：任务名随账号/职业变的那些任务用（如「新手养成」在孙悟空号上
  /// 叫「斗战胜佛」）。由规则 [ExecutabilityRule.displayTitle] 给；UI 渲染卡片标题时
  /// **优先用它，拿不到才退回任务自己的 `TaskInfo.title`**。
  final String? titleOverride;

  /// **下一次值得检查的时刻**（服务器时间；null = 算不出/不需要）。
  ///
  /// 后台队列用它排闹钟：到点再检查一次，不轮询服务器。由规则的
  /// [ExecutabilityRule.nextCheckAt] 给，引擎取最早的非空值。
  final DateTime? nextCheckAt;

  /// 已完成态下**仍允许手动「运行一次」**（用户 2026-11-11）。
  ///
  /// 纯 UI 许可：动作类任务（出售 / 用药 / 合成 / 狗卡）与能兑换次数的副本，
  /// 做完了也让人再点 ▶；四态、方案跳过、后台排队都不读它。
  final bool manualRunOnCompleted;

  /// 四态身份 —— **排序 / 配色 / 芯片文案的唯一来源**。
  ///
  /// 顺序照抄引擎的合成顺序（`executability_engine.dart` 的 `evaluate`，与
  /// `docs/TASK-FACES.md`「判定顺序」同一句话）：
  /// ① 已完成（且活动窗没判死）→ [ExecState.completed]；
  /// ② 有任何原因 → [ExecState.blocked]（真门槛压过待完成）；
  /// ③ 待完成 → [ExecState.pending]；
  /// ④ 其余 → [ExecState.executable]。
  ///
  /// ①里的「活动窗没判死」是唯一例外：活动已结束不该再显示「已完成」（2026-10-20 拍板）。
  ExecState get state {
    if (completed && !activityBlocked) return ExecState.completed;
    if (reasons.isNotEmpty) return ExecState.blocked;
    if (pending) return ExecState.pending;
    return ExecState.executable;
  }

  /// **跳过原因**（`runPlan` 用）：按 [state] 给一句「这一步为什么不该跑」。
  /// `executable` → null（照跑）；其余三态各一句，分隔符与流水线日志一致。
  String? get skipReason {
    switch (state) {
      case ExecState.blocked:
        return reasons.join('; ');
      case ExecState.completed:
        return '已完成';
      case ExecState.pending:
        return suffix.isEmpty ? '待完成' : '待完成：$suffix';
      case ExecState.executable:
        return null;
    }
  }

  /// 芯片上显示的那句：`状态词` 或 `状态词 · 后缀`。
  String get chipText => suffix.isEmpty ? stateWord : '$stateWord · $suffix';

  static const ExecutabilityResult success = ExecutabilityResult(
    executable: true,
    reasons: <String>[],
  );
  static ExecutabilityResult fail(List<String> reasons) {
    // 与引擎一致：同一条原因可能被多条规则各报一次，保序去重后只显示一句。
    final unique = <String>{...reasons}.toList(growable: false);
    return ExecutabilityResult(
      executable: false,
      reasons: unique,
      stateWord: '不可执行',
      suffix: unique.join('；'),
    );
  }
}

/// 运行时上下文，供规则判断使用。
class DailyContext {
  DailyContext({
    required this.slot,
    required this.serverTime,
    this.recordCreatedAt,
    required this.catalog,
    required this.questMap,
    this.progressSnaps = const <int, QuestProgressSnapshot>{},
    this.liveQuestMap,
    required this.passedLevels,
    this.dungeonDaily,
    this.dungeonStars,
    this.dungeonTreasure,
    this.freeExhaustedMids = const <int>{},
    required this.monthCardData,
    required this.liveness,
    this.inUnion = false,
    this.everyDay = const <String, dynamic>{},
    this.everyWeek = const <String, dynamic>{},
    this.leagueDevote,
    this.roleIndex = 0,
    this.roleLevel = 0,
    this.leagueCamp = 0,
    this.fairies = const <OwnedFairy>[],
    this.feathers = const <OwnedFeather>[],
    this.feathersKnown = true,
    this.shopBuy,
    this.energy = 0,
    this.demonTowerCount = 0,
    this.haloRewardCnt = 0,
    this.worldBossCount = 0,
    this.dragonTreasure,
    this.cloudLadder,
    this.actOpen,
    this.arenaSetting,
    this.petArenaSetting,
    this.applyForArenaTime = 0,
    this.applyForPetArenaTime = 0,
    this.holidayWelfare,
    this.whiteDragon,
    this.growthChallenge,
    this.dailyTaskSpecial,
    this.gift,
    this.landingReward,
    this.summerLogin,
    this.demonTower,
    this.petDungeonSetting,
    this.petDungeonTeam,
    this.hasTeacher = false,
    this.hasStudent = false,
    this.vipLevel = 0,
    this.spirit = 0,
    this.spiritKnown = true,
    this.power = 0,
    this.panel,
    this.rawInfo,
    this.wishPool,
    this.tables,
    this.bagCount,
    this.itemName,
    this.accountId,
    this.hasWebLogin = false,
    this.forumSigninRecord,
    this.stepParams = const <String, Object?>{},
    this.stepParamsByType = const <String, Map<String, Object?>>{},
    this.taskCatalog = false,
    this.warehouseCount,
    this.bagWarehouseEnabled = false,
    this.gemAlgoEnabled = false,
    this.preset,
  });

  /// **只有配置表、没有账号状态**的上下文（模板编辑 / 默认值预览用）。
  ///
  /// 角色等级按 0、通关 / 次数 / 背包全为空 —— 依赖存档的分支都会走「判不了」，
  /// 不崩也不误报；模板只拿它算**与账号无关**的那部分 schema（时间 / 抖动 / 战绩…）。
  factory DailyContext.tablesOnly(
    Object? Function(String)? tables, {
    Map<String, Object?> stepParams = const <String, Object?>{},
    FightPreset? preset,
  }) => DailyContext(
    slot: const _TablesOnlySlot(),
    serverTime: DateTime.now(),
    catalog: const _NoFunctionOpenCatalog(),
    questMap: const <int, dynamic>{},
    passedLevels: const <int, int>{},
    monthCardData: null,
    liveness: 0,
    tables: tables,
    stepParams: stepParams,
    preset: preset,
  );

  /// 进档后补拉的面板事实（官方 `CMD_START_REQUEST_DATA`）；未进档 = null。
  final PanelFacts? panel;

  /// 当前档的原始 `info` 镜像（只读）。
  ///
  /// 给「还没有专门结构化字段」的玩法用（法宝 / 灵符 / 阵法旗洗练）。
  /// 读的时候只读、不写；null = 未进档 / 测试没给。
  final Object? rawInfo;

  /// 许愿池快照（`getWishPoolInfo` 回包：`{curKey,lastKey,cur,last}`）。
  ///
  /// **会话内存，不落盘**：进档补拉 / 许愿回包更新；日常页据此显示「还能许愿 N 次 /
  /// 可领昨日奖励 / 已完成」。null = 还没读到（不判完成）。
  final Map<String, Object?>? wishPool;

  /// 配置表查询（`runtime.gameInfo.table`）：可执行性规则据此算「还有没有得领」。
  /// null = 无配置源（规则不拦，交给任务自己判）。
  final Object? Function(String table)? tables;

  /// 背包里某道具的数量（进档镜像 `info.bag.item[id].count`）；
  /// null = 没拿到背包（调用方别据此判「没有」），0 = 确实没有。
  /// 用于「进入关卡要消耗道具」这类本地判定（官方 `getHasEnoughConsume`）。
  final int? Function(String itemId)? bagCount;

  /// 道具 id → 仓库里的数量（`bag.warehouseItem`）；null = 没拿到仓库。
  final int? Function(String itemId)? warehouseCount;

  /// 存档级开关：背包-仓库算法是否开启（默认关）。
  final bool bagWarehouseEnabled;

  /// 存档级开关：装备-宝石算法是否开启（默认关）。
  ///
  /// 开启后宝石合成/镶嵌的统计范围扩到全身（1p/2p 在穿、背包装备、宠物装备、
  /// 背包/仓库散装），并可对指定宝石做精确卸下。
  final bool gemAlgoEnabled;

  /// **唯一库存入口**（2026-11-06 架构收口，见 `domain/stock.dart`）。
  ///
  /// 老代码用 `int?` 表示"可用量"（`effectiveCount`），把「判不了」和「没有」
  /// 混成一个值，于是每个调用点自己决定要不要 `?? 0`；Stock 返回 `StockCount`，
  /// 把**已知量**和**完整性**分开，`SpendPlan` 才能给出「够 / 不够 / 判不了」
  /// 三种答案。`effectiveCount` 已删（2026-11-07 无人调用）。
  ///
  /// 构造只走 [Stock.of]（A29：`Stock(` 只许出现在 `stock.dart`）。调用方没注入
  /// `bagCount` / `warehouseCount` 时由工厂自己从 [rawInfo] 的桶里数 —— 单测与
  /// "只给了 rawInfo"的调用点因此也能得到与生产一致的库存口径。
  late final Stock stock = Stock.of(
    rawInfo,
    bagCount: bagCount,
    warehouseCount: warehouseCount,
    walletOf: _walletCount,
    warehouseEnabled: bagWarehouseEnabled,
    propTable: tables?.call('Prop'),
  );

  /// **过渡适配器**：把 [stock] 包成老式 `int? Function(String)`（读不到 → null）。
  ///
  /// 只给**还没迁到 `planSpend`** 的领域函数用（如 `magicWeaponSeriesStatesOf`、
  /// `titleAdvanceableOf`）。它至少保证"从哪扣"是同一份答案，不再各处 `bagItemCount`。
  /// 迁完之后这个适配器就该删掉。
  int? Function(String itemId) counterOf([StockScope scope = StockScope.bag]) =>
      (itemId) => stock.count(itemId, scope).known;

  /// 货币余额（`coin` / `ticket` / `spirit`…）。
  ///
  /// 目前只有**灵魂**有可靠的存档字段（[spirit] + [spiritKnown]）；`coin` / `ticket`
  /// 还没有余额来源，一律返回 `null`（= 判不了，**不是** 0）——
  /// 所以进本货币那 181 关的门槛暂时不参与四态判定，避免误报。
  int? _walletCount(String id) {
    if (id == 'spirit' && spiritKnown) return spirit;
    return null;
  }

  /// 道具 id → 中文名（`PropsCatalog`）；查不到 → null（调用方退回 id）。
  final String? Function(String propId)? itemName;

  /// 道具的**显示名**：查得到用中文名，查不到退回「道具 `id`」。
  ///
  /// `SpendPlan` 的 reason 直接拼这个（不再现拼「×n（当前 m）」那种格式），
  /// 所以"名字查不到时吐裸数字 id"这种小毛病也在这里一次性收口。
  String materialLabel(String itemId) => itemName?.call(itemId) ?? '道具 $itemId';

  final SlotInfoRef slot;
  final DateTime serverTime;

  /// 当前存档的创建时间（登录回包 records[].createTime）；旧数据缺失时保持未知。
  final DateTime? recordCreatedAt;
  final FunctionOpenCatalogBase catalog;
  final Map<int, dynamic> questMap;

  /// **「累计在线时长」各任务的进度底数**：quest id → (上次读到的 progress 字典,
  /// 那刻的服务器时间)。由会话镜像 [SaveState.progressSnaps] 现带进来；
  /// 求值一律走 `tasks/service/online_progress.dart` 那份**唯一模型** ——
  /// **不直接读会变的 `quest[].progress`**（那格会被无关回包合并弄乱）。
  final Map<int, QuestProgressSnapshot> progressSnaps;

  /// **实时任务表访问器**：每次调用都从在场镜像**现算**最新 `questMap`。
  ///
  /// 供「边领边看最新状态」的任务用（周末在线的累计档 `960006` 会在领完前 5 档后
  /// **当场**变可领，要同一轮 run 内反复取最新）；null = 无镜像（单测 / 离线）→
  /// 退回 [questMap]（进档那一刻的快照）。
  final Map<int, dynamic> Function()? liveQuestMap;

  /// 已通关副本（`levelId → passNum`）；null = 没有 entry 数据。
  final Map<int, int>? passedLevels;

  /// 各副本**当日已刷次数**（`levelId → dailyCount`）；null = 没有 entry 数据。
  final Map<int, int>? dungeonDaily;

  /// 各副本**已达成的星数**（`levelId → star`）；null = 没有 entry 数据。
  /// 编辑器表格的「星级」列（仅对有星级概念的关卡显示）读它。
  final Map<int, int>? dungeonStars;

  /// 共享宝箱次数池（`shareId → remainCnt`）；噩梦 27 关共用 `1400200`（每天 2 次）。
  final Map<int, int>? dungeonTreasure;

  /// 今日已被服务端确认「免费次数用完」的关卡（`canEnterCopy == 500`）。
  ///
  /// 这是准入层写入的本地事实，不是服务端存档里的 dailyCount；但 UI 判据
  /// 必须认它，否则会一直显示「可执行」并再次尝试付费入口。
  final Set<int> freeExhaustedMids;

  final Map<String, dynamic>? monthCardData;
  final int liveness;

  /// VIP 等级（官方 `VipModelManager.vipLevel` = `info.vip.level`）：
  /// 免费抽卡次数按它取 `vipFreeNum` 下标。
  final int vipLevel;

  /// 灵魂（`info.spirit`）：黑市灵魂档购买余额判定用。
  final int spirit;

  /// [spirit] 是否**已知**（`info.spirit` 存在）。false = 判不了，商店类规则
  /// 不据此报「灵魂不足」；直接构造 `DailyContext` 时默认 true（测试/旧调用兼容）。
  final bool spiritKnown;

  /// **角色战力**（`info.power`；官方客户端用 `scene.characterHandler.getPower`
  /// 拿同一值，`FightPowerManager.as:112-129`）。活动 boss 类的本地门槛
  /// `Dungeon[mid].powerMin2` 拿它比（`FightPowerManager.as:89-98` 的
  /// `checkFightPowerById`：`当前战力 < powerMin2` → 「战力不足」不放行）。
  final int power;

  /// 是否在联盟里（`info.league.leagueId` 非空）：官方 `union` 功能据此免副本解锁。
  final bool inUnion;

  /// `info.everyDaySetting`：当日动作计数（联盟捐献、学艺/授课次数等）。
  final Map<String, dynamic> everyDay;

  /// `info.everyWeekSetting`：本周动作计数（联盟捐献 `devote` 在这里，官方
  /// `EveryWeekSetting.devote`）。
  final Map<String, dynamic> everyWeek;

  /// `info.league.leagueDevote`：本周捐献计数（官方 `UnionManager.leagueDevote`）。
  final Object? leagueDevote;

  /// 当前操作的角色槽位（官方 `ClickRoleHead.index`，0/1）：幻兽喂养的
  /// `everyDaySetting.feedDayNum_<index>` 与请求体 `index` 用它。
  final int roleIndex;

  /// 当前角色等级（`info.p1.level`）：许愿单池上限、幻兽等级硬上限。
  final int roleLevel;

  /// **判等级门槛唯一该读的值**：存档等级（[roleLevel]，`info.p1.level`）优先，
  /// 读不到才退回账号栏位元数据（[slot] 的 `roleLevel`）；两处都没有 → `0` = 判不了。
  ///
  /// 为什么不能只读栏位：栏位是**登录探测时**记的元数据，会过期 / 读成 1
  /// （2026-11-09 实测：同一账号 10:21 记成 `Lv.1`、10:49 又记成 `Lv.93`）。
  /// 拿它判「需 55 级」→ 九十多级的号被跳过，还报一个假原因。
  int get effectiveRoleLevel => roleLevel > 0 ? roleLevel : slot.roleLevel;

  /// 当前联盟阵营（`info.league.camp`，0 = 无阵营）：许愿池只认本阵营的池。
  final int leagueCamp;

  /// 已拥有的幻兽（背包 + p1/p2 装备中的；见 `domain/fairy.dart`）。
  final List<OwnedFairy> fairies;

  /// **已镶嵌**在 p1/p2 翅膀上的羽毛（洗练面板能看到的对象；见
  /// `domain/feather.dart`）。背包里没镶嵌的羽毛不在这个列表里。
  final List<OwnedFeather> feathers;

  /// [feathers] 是否**读到了**（false = 存档里没有可识别的翅膀/镶嵌数据，
  /// 规则不要据此报「没有羽毛」）。
  final bool feathersKnown;

  /// `info.shop`：**永久限购**的已购计数（官方 `ShopMallManager` 的第三级桶，
  /// `info.shop[id].buyCount`）。限时商店判「买满没」要用它 —— 实测（2026-10-14
  /// 真服）已购次数据落这里，而 `everyDay/everyWeek.shopBuyCount` 是空的。
  final Object? shopBuy;

  /// **时光能量**（`info.energy`；官方金币子类型 `coin:energy`，上限 `Common.timeEnergyMax`）。
  /// 注意：**不是"体力"**（旧注释写错，依据 `TimeEnergyView.as:54,93` + `UserModelManager.as:436`）。
  /// 默认 0（未进档 / 单测直接构造）。
  final int energy;

  /// 镇妖塔计数（`info.demonTower.count`）。默认 0。
  final int demonTowerCount;

  /// 镇妖塔整块（`info.demonTower`）**原样透传**；null = 存档没这个字段。
  /// 形状 `{count, cur: {layer, index, towerIds}, bestRecord: {...}}`
  /// （官方 `DTManager.initData`，`DTManager.as:42-75`）。镇妖塔任务读 `cur.layer`
  /// 拿当前层（每层的战力门槛 `DemonTowerChallenge[layer].needPower`）。
  final Object? demonTower;

  /// 灵宠试炼（`info.petDungeonSetting`）**原样透传**；null = 存档没这个字段。
  /// 形状 `{layerId, dungeonHistory: {关卡id: {dailyCnt,...}}, trialStone}`
  /// （官方 `PetTowerManager.updatePetDungeonSetting`，`PetTowerManager.as:65-86`）。
  /// 当前周天 = `layerId`（缺省 1）、本层进度 = `dungeonHistory`（`dailyCnt > 0` = 今天已通）。
  final Object? petDungeonSetting;

  /// 灵宠试炼上阵宠物（`info.petDungeonTeam`，entityId 列表）**原样透传**；
  /// null = 存档没这个字段（规则据此**不表态**，不乱报「没上阵」）。
  final Object? petDungeonTeam;

  /// 光环可领次数（`info.halo.haloRewardCnt`）。默认 0。
  final int haloRewardCnt;

  /// 世界 boss 计数（`info.worldBoss.count`）。默认 0。
  final int worldBossCount;

  /// 龙宫寻宝（`info.dragonTreasure`）**原样透传**；null = 存档没这个字段。
  final Object? dragonTreasure;

  /// 云梯（`info.cloudLadder` = `{pos, event, reward}`）**原样透传**；
  /// null / 空 = 存档没这个字段（`pos` 缺省按 0 算）。
  final Object? cloudLadder;

  /// 活动已开开关（`info.actOpen`）**原样透传**；null = 存档没这个字段。
  final Object? actOpen;

  /// 竞技场每周设置（`info.everyWeekSetting.arenaSetting`）**原样透传**；null = 没拿到。
  final Object? arenaSetting;

  /// 斗宠大会每周设置（`info.everyWeekSetting.petArenaSetting`）**原样透传**；null = 没拿到。
  /// 形状与 [arenaSetting] 相同（`{week: {星期: 已打场次}, rewardTime: N}`）。
  final Object? petArenaSetting;

  /// 竞技场申请次数（`info.everyWeekSetting.applyForArenaTime`）。默认 0。
  final int applyForArenaTime;

  /// 宠物竞技场申请次数（`info.everyWeekSetting.applyForPetArenaTime`）。默认 0。
  final int applyForPetArenaTime;

  /// 盛典福利（`info.holidayWelfare`）**原样透传**；null = 存档没这个字段。
  /// 形状 `{holidayMoney, rewardHistory, open}`（官方 `HWManager.initData`）。
  final Object? holidayWelfare;

  /// 新手养成（`info.whiteDragon`）**原样透传**；null = 存档没这个字段。
  /// 形状 `{activityId, enable, expiredTime, openTaskType}`（官方 `WhiteDragonTaskModule`）。
  final Object? whiteDragon;

  /// 成长挑战（`info.growthChallenge`）**原样透传**；null = 存档没这个字段。
  /// 形状 `{lv, exp, rewards, endTime}`（官方 `GrowthManager.initData`：
  /// `lv` = 已购档位（1 免费 / 2 付费）、`rewards` 里有的 id = 已领档、
  /// `exp` 按 `GrowthHelper.oneGrowthMoney` 折算等级，`endTime` = 毫秒）。
  final Object? growthChallenge;

  /// 每日任务得时装（`info.dailyTaskSpecial`）**原样透传**；null = 存档没这个字段。
  /// 形状 `{day, dailyTaskExp, dailyTaskMoney, lastSignInTime, reward, startTime}`
  /// （官方 `DailyTaskManager.initData`）。
  final Object? dailyTaskSpecial;

  /// 已领礼包（`info.gift`）**原样透传**；null = 存档没这个字段。
  /// 形状 `{giftId: 领取时间戳}`（官方 `GiftBagManager.initData`）。
  final Object? gift;

  /// 登录有礼（`info.landingReward`）**原样透传**；null = 存档没这个字段。
  /// 形状 `{day, lastGetTime}`（官方 `LoginRewardManager`：`day` = 已领到第几天、
  /// `lastGetTime` = 上次领取的毫秒时间戳；`todayIsGetReward` 比它与服务器时间是否同月同日）。
  final Object? landingReward;

  /// **登录有礼·限时 15 天**（`info.summerLogin`）**原样透传**；null = 存档没这个字段。
  /// 形状 `{ [activityId]: {days, zhizun, endTime, totalReward: {第几天: 1}} }`
  /// （官方 `LR15Manager.initData`：领取路由 `scene.activityHandler.getSummerLoginReward(s)`）。
  /// 当前活动 id 取 `LandingReward15Helper[1].activityId`。
  final Object? summerLogin;

  /// 是否有师父（`info.masterUid` 非空）→ 能否学艺。
  final bool hasTeacher;

  /// 是否有徒弟（`SlotInfo.hasStudent`）→ 能否授课。
  final bool hasStudent;

  /// 当前账号的本地 id（`Account.id`）——论坛签到的当日记录按它区分账号。
  /// null = 没拿到账号（规则对论坛签到这类「按账号记录」的判定退回「不拦」）。
  final String? accountId;

  /// 这个账号是否有 4399 网页登录态（`Account.webCookies` 非空）。
  /// 论坛群组签到凭它鉴权；false = 判定为「不可执行：网页登录态失效」。
  final bool hasWebLogin;

  /// 论坛群组签到的**当日状态记录**（本机落盘，见 `services/forum_signin_record.dart`）。
  /// null = 不可用（规则退回「今天没记录 → 未签」）。
  final ForumSigninRecordBase? forumSigninRecord;

  /// **本次评估对应的步骤参数值**（`PlanStep.params`）。
  ///
  /// 只有「**按参数才判得了**」的状态规则会读它 —— 目前只有刷图的「今日次数」：
  /// 要直到**选的是哪个关**（`mid`）才算得出「还剩几次」。空 map = 判不了
  /// （规则据此**不表态**，不猜）。
  ///
  /// 谁注入：日常页按当前方案的刷图步骤给；引擎按**正在跑的那一步**给。
  final Map<String, Object?> stepParams;

  /// **这一步是否配了「时光能量换次数」**（任务弹窗里的换几次 / 换满，
  /// 用户 2026-11-11）。
  ///
  /// 普通任务放顶层键 `exchangeTimes` / `exchangeFull`；刷图项放 `cfg` 里的
  /// 同名字段。两处都认。
  /// 规则只认这个布尔，再自己去查 `TimeEnergy` 表判断「还换不换得动」。
  ///
  /// 方案清单的四态本来不读配置（2026-11-07 拍板）；**这一项是例外** ——
  /// 开了它，免费的次数用完也该显示「可执行」，否则芯片会和执行结果矛盾。
  bool get buyAttemptsWithEnergy {
    bool on(Map<Object?, Object?> m) {
      if (m['exchangeFull'] == true) return true;
      final times = m['exchangeTimes'];
      return times is num && times > 0;
    }

    if (on(stepParams)) return true;
    final cfg = stepParams['cfg'];
    return cfg is Map && on(cfg);
  }

  /// **按任务类型索引的步骤参数**（日常页把当前方案各步骤都塞进来）。
  ///
  /// 与 [stepParams] 的区别：引擎跑某一步时 [stepParams] 就是那一步；但**日常页
  /// 看清单/任务列表**时手上是一整个方案，状态规则要知道「许愿池那一步配了什么
  /// 优先级」只能按任务类型查。空 = 没有方案 / 单测。
  final Map<String, Map<String, Object?>> stepParamsByType;

  /// true = 当前上下文用于**右侧任务库 / 模板**（不是方案里的实际步骤）。
  ///
  /// 模板行不该去读「这个账号/这套方案有没有配置某个任务」；例如羽毛洗练只按
  /// 今日免费次数表态：有免费次数 = 可执行，没有 = 不可执行。方案左侧的步骤
  /// 仍然可以按自己的配置判完成态。
  final bool taskCatalog;

  /// **内置模板档位预设**（稳如老狗 / 快的一批 / 开了）。
  ///
  /// ⚠️ 只在**离线生成内置模板**时有值（`tool/gen_builtin_defaults.dart`），
  /// 运行时构造的上下文**恒为 null** —— 用户启用哪份模板就取哪份 JSON 的落盘值，
  /// 运行时不再按档现算。任务参数（`paramsFor`）读它来把「时间 / 抖动」按档给：
  /// 刷图走 `dungeonFightDefaults(preset:)`，其它玩法走 `presetSecOf / presetJitterOf`。
  final FightPreset? preset;
}

/// 可执行性规则接口。
abstract class ExecutabilityRule {
  /// **这条规则是否已经迁到 [gate]**（2026-11-06 架构收口）。
  ///
  /// 迁过的规则覆写它为 `true` 并只实现 [gate]；没迁的继续走下面 5 个老钩子。
  /// 引擎按这一个布尔决定用哪条路 —— 迁移可以逐条进行，不必一次性改完 47 条。
  ///
  /// **迁移清单只许变短**（架构测试守）：
  bool get usesGate => false;

  /// **一次求值**：判定 + 后缀 + 详情**同一份结果**（见 `service/gate.dart`）。
  ///
  /// 这是新规则唯一的实现入口。老钩子（[check] / [isCompleted] / [inlineDetail] /
  /// [hasDetail] / [fullDetail]）各算一遍，正是"芯片说材料不足、详情说 3 件可进阶"
  /// 的成因；迁到这里的规则不能再覆写它们。
  GateOutcome? gate(DailyContext ctx, DailyTaskInfo task) => null;

  /// 返回非空 = **不可执行 + 原因**。
  ///
  /// 默认「不拦」（null）：**只给数字的「详情规则」刻意不表态**（见
  /// `rules/` 目录里的 `*DetailRule` / `*CountRule`）。要表态的规则
  /// **必须**覆写它 —— 门槛规则（能不能做）与详情规则（还剩几次）是两件事。
  String? check(DailyContext ctx, DailyTaskInfo task) => null;

  /// 该任务当日是否已完成（用于 UI「已完成」标记，不代表可执行）。默认否。
  bool isCompleted(DailyContext ctx, DailyTaskInfo task) => false;

  /// **第 4 态「待完成」**（黄）：活动 / 成长类**今天还有没做完**、暂时还领不了奖，
  /// 返回非空 = 该任务应显示「待完成」，返回值就是**后缀**那一句（如「活跃度还差 N 点」）；
  /// 返回 null = 不用这一态（默认）。
  ///
  /// **判定顺序**（引擎，见 [ExecutabilityEngineBase] / `executability_engine.dart`）：
  /// ① [isCompleted] → 已完成；② [check] 非空 → 不可执行（原因）；
  /// ③ 本钩子非空 → **待完成**；④ 否则 → 可执行。
  /// 所以**待完成压不过已完成、也压不过 check**（真门槛优先）。
  /// **只给「还没做完」，别拿它代替真门槛**（活动没开 / 未达等级 / 未购买 / 未入盟仍走 [check]）。
  String? pending(DailyContext ctx, DailyTaskInfo task) => null;

  /// **状态后缀**里那句「有信息量」的话（可执行 / 已完成态都取它，优先于
  /// `TaskStatusCopy` 的 ready/done）。默认无 —— 只有能简洁说清的才放这里
  ///（如「剩余免费 1 次」「今日已授课 2 次」）；说不清就返回 null，交给三段文案。
  String? inlineDetail(DailyContext ctx, DailyTaskInfo task) => null;

  /// 这个任务有没有 ⓘ 详情。**轻量判断**：只看所需数据/表在不在，
  /// 不要为了回答这个问题去拼详情内容。默认无。
  ///
  /// 条件必须与 [fullDetail] 返回 null 的条件**等价** —— 有测试守着两边不漂移。
  bool hasDetail(DailyContext ctx, DailyTaskInfo task) => false;

  /// **结构化详情**（挂在芯片右侧的 ⓘ 按钮上，点开小弹层）。默认无。
  ///
  /// **按需调用**：判定阶段只问 [hasDetail]，引擎把这里包成结果里的 `detailBuilder`，
  /// 用户点开 ⓘ 才现拼。「详情只给真信息」——算不出的档位不要编。
  TaskDetail? fullDetail(DailyContext ctx, DailyTaskInfo task) => null;

  /// **标题覆写**（可空）：任务名随账号 / 职业变的那些任务用（默认无 = 用任务自己的
  /// `TaskInfo.title`）。第一个返回非空的规则生效（见 `executability_engine.dart`）。
  /// 只有能算准的才返回，算不出 → null（**不猜**，退回通用名）。
  String? displayTitle(DailyContext ctx, DailyTaskInfo task) => null;

  /// **下一次值得检查的服务器时刻**（可空）：后台队列据此排闹钟。
  ///
  /// 默认 null（不参与后台推进）。只有能算准“到点后会从待完成变可执行”的规则才覆写；
  /// 判不了就返回 null，由后台队列按兜底间隔重查，**不猜具体时间**。
  DateTime? nextCheckAt(DailyContext ctx, DailyTaskInfo task) => null;
}

/// 可执行性判断引擎接口（引擎层依赖此接口，不依赖具体实现）。
abstract class ExecutabilityEngineBase {
  ExecutabilityResult evaluate(DailyTaskInfo task, DailyContext ctx);
}

/// [DailyContext.tablesOnly] 的假存档位：没有角色数据（等级 0）。
class _TablesOnlySlot implements SlotInfoRef {
  const _TablesOnlySlot();

  @override
  int get roleLevel => 0;
}

/// [DailyContext.tablesOnly] 的假功能开放表：一律「已开放」，没有活动窗配置。
class _NoFunctionOpenCatalog implements FunctionOpenCatalogBase {
  const _NoFunctionOpenCatalog();

  @override
  Future<void> load() async {}

  @override
  UnlockResult checkUnlocked({
    required String? functionOpenName,
    required int? activityId,
    required int roleLevel,
    required Map<String, dynamic>? monthCardData,
    required DateTime serverTime,
    required Map<int, dynamic>? questMap,
    required Map<int, int>? passedLevels,
    required bool inUnion,
  }) => UnlockResult.success();

  @override
  ActivityEntry? getActivity(int activityId) => null;
}
