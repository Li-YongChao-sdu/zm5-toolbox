import 'dart:math';

import '../core/log_events.dart';
import '../core/logger.dart';
import '../core/progress_bar.dart';
import '../core/util.dart';
import '../domain/dungeon_bag.dart' show BagCells;
import '../domain/forum_signin.dart';
import '../domain/run.dart';
import '../domain/run_ledger.dart';
import '../domain/server_code.dart';
import '../domain/spend_decl.dart' show SpendSpec;
import '../domain/stock.dart' show Stock, StockScope;
import '../domain/template.dart' show kSingleLevelKey;
import 'daily_task.dart';
import 'defaults_catalog.dart' show categoryDefaultsOf;
import 'gain_log.dart';
import 'registry.dart';
import 'service/daily_registry.dart';

export '../domain/run.dart' show TaskResult, StepResult;
// `serverError` 本体在 `domain/server_code.dart`（腾位协议也要用，而 domain
// 不许 import tasks）—— 这里转出，老的 `import 'tasks/task.dart'` 一行都不用改。
export '../domain/server_code.dart' show serverError;
export 'daily_task.dart';

/// 任务参数的类型（日常页参数弹窗据此生成控件）。
///
/// * [order] = **有序优先级清单**：值是一组候选值的有序子集（如许愿池的
///   「优先级列表」），控件是「清单列表 + 优先级列表」两栏编辑器；
/// * [exchange] = **时光能量兑换次数**：一行 `次数框 + 换满`（值 = 换几次，
///   0 = 不换；「换满」存在兄弟参数 `exchangeFull` 里，见
///   `ui/widgets/energy_exchange.dart`）。
enum TaskParamKind { int, bool, choice, consumptions, order, custom, exchange }

/// 道具消耗的「使用位置」选项。
///
/// 普通多图任务按**关卡顺序**：key 是 `"1"`、`"2"`…；
/// 镇妖塔按**图类型**：key 是 `DungeonTower.mode`（如「限时战」「妖王战」）。
/// 任务自己解释 key，UI 只负责展示 [label]。
class ConsumptionTarget {
  const ConsumptionTarget(this.key, this.label);

  final String key;
  final String label;
}

/// 一个任务参数的声明。
///
/// choice 动态选项的一项：存储值 + 显示文案 + 禁用原因（空串 = 可选）。
class DynamicOption {
  const DynamicOption(this.value, this.label, {this.disabledReason = ''});
  final Object? value;
  final String label;
  final String disabledReason;
}

/// 任务在 [TaskInfo.params] 里声明；**没有声明的参数不给用户改**（P3：
/// 不做「透传任意参数」这种没边界的口子）。
class TaskParam {
  const TaskParam({
    required this.key,
    required this.label,
    this.kind = TaskParamKind.int,
    this.def,
    this.shortLabel = '',
    this.unit = '',
    this.shortOff = '',
    this.shortOptions = const <String>[],
    this.min = 0,
    this.max = 99,
    this.options = const <String>[],
    this.optionValues,
    this.optionGroups,
    this.optionDisabled,
    this.optionEnabled,
    this.optionsFor,
    this.fitWidth = false,
    this.hint = '',
    this.consumableOptions,
    this.consumableOptionsFor,
    this.consumptionTargets = const <ConsumptionTarget>[],
    this.consumptionTargetsFor,
    this.editor = '',
    this.wide = false,
    this.transient = false,
    this.advanced = false,
    this.toggleOnly = false,
    this.visibleWhen,
    this.enabledWhen,
    this.disabledReason,
    this.validator,
  });

  /// 写进 `PlanStep.params` 的 key。
  final String key;

  /// UI 显示名。
  final String label;

  /// **方案摘要 chip 用的短名**（空 = 用 [label]）。
  ///
  /// 只用于「方案步骤」那一行的小标签；配置弹窗 / 表格仍用 [label]。
  /// 例：「自动挑战下一层」→「自动下一层」，「挑战噩梦」→「噩梦」。
  final String shortLabel;

  /// 数值单位（方案摘要用；空 = 不显示单位）。例：`次` / `秒` / `%`。
  final String unit;

  /// **默认是 `true` 的开关被关掉时**，摘要 chip 显示什么（空 = 不显示）。
  ///
  /// 例：「自动下一层」关掉 →「仅当前层」；「优先速通」关掉 →「手动速刷」。
  /// 默认是 `false` 的开关打开时直接用 [shortLabel] / [label]。
  final String shortOff;

  /// **choice 的短选项**（与 [options] 平行；空 = 直接用 [options]）。
  ///
  /// 只用于方案摘要。例：镇妖塔的 `第 12 层（需战力 75w）` → `第 12 层`。
  final List<String> shortOptions;

  final TaskParamKind kind;

  /// 默认值（缺省时：int→[min]，bool→false，choice→[optionValues] 首项/0）。
  final Object? def;

  /// kind=int 的取值范围（含端点）。
  final int min;
  final int max;

  /// kind=choice 的可选项（显示文案）。
  final List<String> options;

  /// kind=choice 每个选项对应的**存储值**（与 [options] 一一对应）；
  /// 缺省时用下标（0,1,...）。例：联盟捐献 ['灵魂','点券'] → [1,2]。
  final List<Object?>? optionValues;

  /// kind=choice 选项分组名（与 [options] 平行；空串 = 无分组）。
  final List<String>? optionGroups;

  /// kind=choice 选项禁用原因（与 [options] 平行；空串 = 可选，非空 = 置灰并显示原因）。
  final List<String>? optionDisabled;

  /// kind=choice 各选项**能不能选**（与 [options] 平行；`null` = 全部可选）。  ///
  /// `false` = 菜单里**置灰、点了没反应**，原因由选项文案自己写清
  /// （如镇妖塔的 `第 3 层（需战力 40w）`）。与 [optionDisabled] 的分工：
  /// 那个要额外拼一句原因、并且换成另一套下拉控件（`DropdownButtonFormField`）；
  /// 这条只置灰、不动控件，适合「选项本身就把原因说完」的场景。
  final List<bool>? optionEnabled;

  /// kind=choice 的**动态选项**：随表单当前值重算（如「兑换目标」随所选关卡变化），
  /// 优先级高于静态 [options]/[optionValues]。返回的每项带值、文案、禁用原因（空=可选）。
  final List<DynamicOption> Function(Map<String, Object?> values)? optionsFor;

  /// true = 下拉**弹出菜单的宽度按内容自适应**（量最长的那一项）。
  ///
  /// 为什么要它：选项文案长短差一倍时（镇妖塔只有打不了的层带战力门槛），
  /// 固定的 160~320 要么把长句截成省略号、要么给短句留一大截空白
  /// （用户 2026-10-21）。具体宽度由 `ui/widgets/zm5_dropdown.dart::zm5MenuWidth`
  /// 按**本控件的字号**量出来，夹在 `[110, 屏宽*0.9]`。
  final bool fitWidth;

  /// 输入框下面的一句说明。
  ///
  /// **硬规则（2026-11-08 用户拍板）**：提示文案一律**静态**，只讲规则，
  /// 不许拼接任何账号数据（剩余次数 / 战力 / 能打第几层 / 道具数量…），
  /// 也不许拼常量数值（会漂移）。账号相关信息只放「可执行」状态芯片的**后缀**
  /// （规则的 `inlineDetail`）。由 `test/tasks/prompt_copy_test.dart` 钉死：
  /// 源码里不许有插值、换存档上下文后文案必须逐字不变。
  final String hint;

  /// **`kind = consumptions` 用**：道具下拉的**候选清单**。
  ///
  /// * `null`（默认）= 用默认的 `kDungeonConsumables`（老调用方 / 静态声明）；
  /// * 非空 = 任务在 `paramsFor(ctx)` 里按**当前存档背包**算出来的清单 —— 只列
  ///   **背包里真的有的**道具（官方 `RoleSkillView.as:819-824`：道具栏里数量 0 的药格
  ///   直接置灰），并按**这一关的道具栏能不能用**过滤（回元露）；
  /// * **空列表** = 背包里一件可用的都没有（下拉没得选，界面据此刻意提示）。
  final List<String>? consumableOptions;

  /// **`kind = consumptions` 用（动态）**：按当前表单值现算候选清单。
  ///
  /// 为什么需要它：同一任务可能按所选关卡/难度换“能配哪些道具”（活动 boss 普通关
  /// 没有道具栏 → 回元露不可用；噩梦关恢复）。静态 [consumableOptions] 只在打开
  /// 弹窗那一刻算一次，切难度不会变，所以这里给一个**随表单值重算**的钩子。
  ///
  /// 取值优先级：[consumableOptionsFor] → [consumableOptions] → `kDungeonConsumables`。
  final List<String> Function(Map<String, Object?> values)?
  consumableOptionsFor;

  /// **`kind = consumptions` 用**：每条消耗的「使用位置」候选（静态）。
  ///
  /// 普通多图任务按关卡顺序（第 1 关 / 第 2 关…）；镇妖塔按图类型
  /// （生存战 / 限时战 / 妖王战…）。空 = 不显示位置下拉。
  final List<ConsumptionTarget> consumptionTargets;

  /// **`kind = consumptions` 用（动态）**：按当前表单值现算使用位置。
  ///
  /// 换关卡 / 切隐藏关时重新生成；优先级高于 [consumptionTargets]。
  final List<ConsumptionTarget> Function(Map<String, Object?> values)?
  consumptionTargetsFor;

  /// **`kind = custom` 用**：专用编辑器的 key（如 `featherWash`）。
  ///
  /// 参数弹窗按它把整个正文换成任务自己的编辑器；`values` 里仍然只放这个
  /// key 对应的值（默认是一个 Map），保存时不会被“只提交声明键”的逻辑丢掉。
  final String editor;

  /// true = 这个参数在弹窗里**独占一整行**（长下拉/长标签用）。
  final bool wide;

  /// true = **纯运行态**：弹窗里只是操作面板，值不写进方案、不落盘。
  ///
  /// 加入方案 / 本次运行的结果里不出现这个键；方案步骤编辑时也永不写回
  /// （灵宠采集那种「点按钮立刻发包」的面板用它，如神汪卡）。
  final bool transient;

  /// true = 归入弹窗的「高级」分组。
  final bool advanced;

  /// true = 布尔项**只画一枚「字在框里」的开关**（`Zm5SlimToggle`），不带左边标签列。
  ///
  /// 给「开关本身就是全部内容」的项用（挑战噩梦 / 速通 / 不强化饰品…）：
  /// 左边再放一遍标签等于把同一句话写两遍，还把窄弹窗撑出一大片空白
  /// （用户 2026-11-12）。文案取 [shortLabel]，空则取 [label]；[hint] 仍显示为问号。
  final bool toggleOnly;

  /// 条件显示：非空且返回 false 时，弹窗**不显示**这个参数
  /// （按当前已填值判定，如「所选关卡有没有隐藏关」）。
  final bool Function(Map<String, Object?> values)? visibleWhen;

  /// **静默置灰**：返回 false 时控件置灰、但**不补原因**（如扫荡开着时的其余设置）。
  ///
  /// 与 [disabledReason] 分开：那个要显示一句原因；这条只表示“现在用不上”。
  /// 布尔项当前开着时仍可点（只能关掉），见 [disabledReason] 的同款规则。
  final bool Function(Map<String, Object?> values)? enabledWhen;

  /// **置灰原因**：非空 = 这一项现在**不能打开 / 不能改**，界面把它置灰、并在**下面补一行**
  /// 说明（如扫荡的「战力未达标，需 1631000」）。返回 `''` = 可用（与 [optionDisabled] 同口径）。
  ///
  /// **只挡"打开"、不挡"关掉"**：布尔项当前是开着的，仍可点（点它只能关掉它）——
  /// 否则用户一打开就再也关不掉（2026-10-18 实测到的 bug）。
  final String? Function(Map<String, Object?> values)? disabledReason;

  /// **点「确定」时的必填校验**：返回非空 = 这一项还没配好，弹窗**不关闭**并显示
  /// 这句话；返回 null = 通过。
  ///
  /// 用途（用户 2026-10-20）：许愿池没配优先级、幻兽没选幻兽时，不允许加入方案/
  /// 不允许执行 —— 在点确定的那一刻提示，而不是在清单里标「不可执行」。
  final String? Function(Map<String, Object?> values)? validator;

  Object? get defaultValue =>
      def ??
      switch (kind) {
        TaskParamKind.int => min,
        TaskParamKind.bool => false,
        TaskParamKind.exchange => min,
        TaskParamKind.choice =>
          (optionValues?.isNotEmpty ?? false) ? optionValues!.first : 0,
        TaskParamKind.consumptions => const <Object?>[],
        TaskParamKind.order => const <Object?>[],
        TaskParamKind.custom => def ?? const <String, Object?>{},
      };

  /// 第 [i] 个选项的存储值（缺 [optionValues] 时用下标）。
  Object? valueAt(int i) =>
      (optionValues != null && i < optionValues!.length) ? optionValues![i] : i;

  /// 换一个默认值，其余声明原样保留（默认值模板覆盖初值时用）。
  TaskParam withDefault(Object? value) => TaskParam(
    key: key,
    label: label,
    kind: kind,
    def: value,
    shortLabel: shortLabel,
    unit: unit,
    shortOff: shortOff,
    shortOptions: shortOptions,
    min: min,
    max: max,
    options: options,
    optionValues: optionValues,
    optionGroups: optionGroups,
    optionDisabled: optionDisabled,
    optionEnabled: optionEnabled,
    optionsFor: optionsFor,
    fitWidth: fitWidth,
    hint: hint,
    consumableOptions: consumableOptions,
    consumableOptionsFor: consumableOptionsFor,
    consumptionTargets: consumptionTargets,
    consumptionTargetsFor: consumptionTargetsFor,
    editor: editor,
    wide: wide,
    transient: transient,
    advanced: advanced,
    toggleOnly: toggleOnly,
    visibleWhen: visibleWhen,
    enabledWhen: enabledWhen,
    disabledReason: disabledReason,
    validator: validator,
  );
}

/// 任务没跑完时，后台继续的方式（**只影响界面字样，不参与判定**）。
///
/// * [none]      —— 普通一次性任务，不进后台；
/// * [waitClaim] —— 候领：等规则给的 `nextCheckAt`，可领时自动领；
/// * [cycle]     —— 循环：采完/领完还能再来一轮的那类（如灵宠采集）。
///
/// 两者**怎么停**是同一条规则：任务说「今天做完了」（[TaskInfo.isFinished]）就停、
/// 说得出时刻就到点再来、说不出就等信号。第二字面差别只在你看的措辞上：
/// 队列标签写「候领」还是「循环」、开关写「后台等候领取」还是「后台循环领取」。
enum TaskBackgroundMode { none, waitClaim, cycle }

/// 「怎么跑一场」的**执行细节键**：任务弹窗一律隐藏，只在「高级 → 刷图设置」里配
/// （用户 2026-11-05：两边都有的配置算重复，任务弹窗只放「刷什么」）。
///
/// 判定口径：凡是出现在这里的键，任务页（add/run/edit 从任务库/方案步骤打开）都不显示；
/// 「刷图设置」用 `fullParams: true` 打开，不受这份清单限制。
/// 命名分两类：通用键（时长/抖动/战绩/法宝/Boss卡…）+ 各玩法自己的时长键（`*Sec`）。
/// 新增执行细节键时把 key 加进这里，任务弹窗自动隐藏，不必逐个任务点名（旧白名单漏过）。
const Set<String> kExecutionDetailKeys = <String>{
  // 时长 / 节奏（通用）。
  'clearSec', 'jitterSec', 'intervalSec',
  // 战绩 / 模拟上报。
  'maxCombo', 'maxComboJitter',
  'useMagicWeaponCnt', 'useMagicWeaponCntJitter',
  'useBossCardCnt', 'useBossCardCntJitter',
  'bossPct', 'hpPct', 'hpJitterPct', 'killMonsterCnt',
  // 精英关材料处理（执行细节，留在刷图设置）。
  'materialDeal', 'exchangeStage',
  // 镇妖塔各玩法关卡时长。
  'limitedSec', 'chaseSec', 'mirrorSec', 'finalBossSec', 'mechanismSec',
  'survivalSec', 'guardSec', 'envSec',
  // 噩梦天树王阶段时长；星斗幻境战斗时长。
  'stageSec', 'stageJitterSec', 'battleSec', 'battleJitterSec',
};

/// 任务元信息（日常页显示 + 参数弹窗 + 危险标记用）。
class TaskInfo {
  const TaskInfo({
    required this.type,
    required this.title,
    required this.description,
    this.group = '其他',
    this.sub = '',
    this.routes = const <String>[],
    this.params = const <TaskParam>[],
    this.paramsFor,
    this.dungeonConfigFor,
    this.functionOpenName,
    this.isActivity = false,
    this.activityId,
    this.bagRewards,
    this.bagReserve,
    this.paramRisks = const <ParamRisk>[],
    this.summarize,
    this.statusCopy,
    this.spendScope = StockScope.bagAndWarehouse,
    this.spends,
    this.spendVars,
    this.background = TaskBackgroundMode.none,
    this.backgroundDefault = true,
    this.isFinished,
    // 「全部」tab 屏蔽接口：true = 不在聚合视图出现（默认 false 全部显示）。
    this.hideInAll = false,
  });

  /// 稳定 key，进日常清单与 `step_results`。
  final String type;
  final String title;

  /// 任务说明（一句话讲机制 / 策略）。
  ///
  /// **两处同一份**：任务行标题旁的问号 + 参数弹窗标题下的副标题
  /// （`param_dialog` 的 `subtitle ?? info.description`）。空串 = 两处都不显示。
  ///
  /// 与 [TaskParam.hint] 同一条硬规则：**静态**，不拼账号数据、不拼常量数值；
  /// 由 `test/tasks/prompt_copy_test.dart` 钉死。
  final String description;

  /// **一级分组**（日常页顶层 tab）—— 顺序见 [kDailyGroups]，名字必须在其列。
  final String group;

  /// **二级分组**（一级分组下面的小片选择器）。空串 = 这一组**不再分层**（如「宠物」）。
  ///
  /// 「副本」的二级是**运行时档位**（普通/精英/噩梦/十殿…），由 UI 现算；这里放的
  /// 是它那个静态子组「其他」（藏宝洞 / 镇妖塔）。
  final String sub;

  /// 这个任务会用到的路由（日常页据此标红危险任务、跑前确认）。
  final List<String> routes;

  /// 可调参数声明（空 = 该任务没有可调参数）。
  final List<TaskParam> params;

  /// **上下文相关参数**（如刷图的关卡选择要读存档+配置表来分组/置灰）：
  /// 非空时优先于静态 [params]。UI 在打开参数弹窗时用当前 `DailyContext` 解析。
  final List<TaskParam> Function(DailyContext ctx)? paramsFor;

  /// **打图类任务的配置元数据**（刷图 / 活动 boss / 福禄寿…）。
  ///
  /// 非空 = 这个任务走统一的「打图配置」：表单按当前关卡（`mid` 或 `nightmare`）
  /// 重算可见性/置灰/道具候选；切图时把没被用户改过的刷图时间/抖动换成新关默认值。
  /// `null` = 普通任务，仍用同一份表单，但没有切图同步。
  final DungeonConfigSpec? Function(DailyContext ctx)? dungeonConfigFor;

  /// 关联的 FunctionOpen 表 name（如 "teacherStudent"），用于等级/副本/任务门控。
  final String? functionOpenName;

  /// 是否为活动任务（需按 Activity 表时间窗判断）。
  final bool isActivity;

  /// Activity 表 id（isActivity=true 时必填）。
  final int? activityId;

  /// 任务会发到背包的奖励 —— **每个任务都必须显式声明**（`registry_test` 守着）。
  /// 引擎据此在跑之前判「放得下吗」（见 [BagRewards]）。
  final BagRewards? bagRewards;

  /// 这一步开跑前必须留空的格数（`null` = 没有额外要求，见 [BagReserve]）。
  final BagReserve? bagReserve;

  /// **按参数才危险**的声明（如联盟贡献选「点券档」才花点券）。默认空。
  ///
  /// 危险路由只按**路由名**匹配，认不出「同一按钮选了花钱那一档」——这类补在这里，
  /// 由 `dangerousStepsOf` 消费（跑前确认会点到它）。
  final List<ParamRisk> paramRisks;

  /// 步骤行「配置摘要 chip」的**自定义文案钩子**（可选）。
  ///
  /// 非空时，日常页步骤摘要优先用它把参数渲染成一句短短语；缺省（null）走通用渲染
  /// （逐个参数 label+value 拼起来）。用途：参数很多的任务（如刷图：关卡/次数/时间/
  /// 抖动/间隔/道具/boss比例…）通用渲染会很长，这里只挑用户最关心的两三类。
  final String Function(Map<String, Object?> params)? summarize;

  /// **三段后缀文案**（可执行 / 已完成 / 不可执行这 3 段，见 `daily_task.dart` 的
  /// [TaskStatusCopy]；第 4 态「待完成」的后缀由规则的 `pending` 给）——
  /// **必须表态**（简单任务显式传 `TaskStatusCopy.plain`），
  /// 否则 `status_copy_test.dart` 直接红（`docs/TASK-FACES.md` 硬规则）。
  final TaskStatusCopy? statusCopy;

  /// **这个任务的消耗能从哪扣**（`StockScope`，默认背包 + 仓库）。
  ///
  /// 这是"背包-仓库算法"的**边界数据**（用户 2026-11-06 拍板），不再是散在各任务里
  /// 的隐含约定：
  /// * 刷图类（`dungeon_run` / `dungeon_items` / 活动 boss / 福禄寿）→ [StockScope.bag]
  ///   —— **副本里打不开背包**，仓库里的回元露取不出来，所以判定与执行都只认背包；
  /// * 主界面类（强化 / 进阶 / 洗练 / 炼丹 / 开格 / 进本前补齐）→
  ///   [StockScope.bagAndWarehouse]（开关关闭时自动退化成只看背包）；
  /// * 纯货币消耗 → [StockScope.wallet]。
  ///
  /// 判定（四态）和执行（取料）**读同一个字段**，所以不会出现"芯片说够、跑起来不够"。
  final StockScope spendScope;

  /// **这一步要花什么**（`null` = 没表态，`registry_test` 会红）。
  ///
  /// `SpendSpec.none()` = 明确不花背包道具；`SpendSpec.table()` = 按
  /// `assets/routes/spend.json` 用本任务的 [routes] 查（引擎在跑之前自动
  /// 从仓库把材料取到背包）。依赖运行时选中值才算得出的任务，在 run 内部调
  /// `ctx.ensureItemNeeds`，走的仍是同一条取料通道。
  final SpendSpec? spends;

  /// 声明表里 `item.*` 的取值（**逃生口**，只有配置行键依赖运行时状态时才用）。
  ///
  /// 例：翅膀的消耗行是 `翅膀id_(当前等级+1)`，等级要读存档 → 这里给
  /// `{'level': wingLevelOf(info, id), 'name': wingNameOf(table, id)}`，
  /// 行模板写成 `${arg.cfg.series}_${item.level + 1}`。
  final Map<String, Object?> Function(
    Map<String, Object?> params,
    Object? info,
    Object? Function(String table) tables,
  )?
  spendVars;

  /// 是否允许进入后台队列；默认 [TaskBackgroundMode.none]（普通任务零改动）。
  ///
  /// **停的条件不在这里**：后台每跑完一趟都问 [isFinished]，由任务自己说
  /// 今天做没做完；这里只决定界面字样（候领 / 循环）。
  final TaskBackgroundMode background;

  /// 后台开关的**默认位置**（药园默认关，见 `garden.dart`；其余任务默认开）。
  ///
  /// 仅影响「新加入 / 直接运行」弹窗的初始开关态；已存方案的 `autoContinue`
  /// 是单独存的，不受影响。
  final bool backgroundDefault;

  /// **今天这个任务做完了吗** —— 后台续跑的唯一判据，由任务自己回答（可空）。
  ///
  /// 后台队列每跑完一趟（以及每次到点评估）都会问一次
  /// （`services/background_service.dart::_nextRunAfter`）：
  /// * `true`  → 今天到此为止，队列条目**出队**；
  /// * `false` → 还没完：任务给了下一次时刻就等到点再来，给不出就等信号
  ///   （存档变化 / 任务结算 / 登录）再看一眼；
  /// * `null`  → **不表态**：服务退回旧口径（引擎的「已完成」说了算）。
  ///
  /// **与四态别混**：`ExecutabilityRule.isCompleted` 是**给你看的状态芯片**（蓝灯
  /// 「已完成」），这里是**给调度看的**「今天还打不打算再跑」。循环型任务（灵宠采集）
  /// 压根没有「今日已完成」这一态，只能由任务自己回答；反过来，活动已经关掉的任务
  /// 虽然没「完成」，也该答 `true`（今天不用再跑了）。
  ///
  /// **硬约束**：纯函数 —— 只读 `DailyContext`（会话镜像 + 进度快照），一个包都不发；
  /// 认不出（缺配置表 / 缺存档）→ 返回 `null`，**不猜**。
  /// 进后台的任务（[background] ≠ none）**必须**实现它 —— `background_is_finished_test`
  /// 遍历注册表守着，漏了直接红。
  final bool? Function(DailyContext ctx, Map<String, Object?> params)?
  isFinished;

  /// 「全部」tab 屏蔽接口：true = 不在聚合视图出现（默认 false）。
  final bool hideInAll;

  /// 只换参数声明、其余原样保留（默认值模板覆盖初值后仍走这一份任务）。
  TaskInfo withParams(List<TaskParam> params) => TaskInfo(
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
    paramRisks: paramRisks,
    summarize: summarize,
    statusCopy: statusCopy,
    background: background,
    backgroundDefault: backgroundDefault,
    isFinished: isFinished,
    hideInAll: hideInAll,
  );
}

/// **打图类任务的选图/切图契约**。
///
/// 只描述“当前选的是哪张图、切图时哪些默认值跟着变”，不碰任何 UI 控件。
/// 刷图的选图键是 `mid`，活动 boss 是 `nightmare`，固定关卡任务没有选图键。
class DungeonConfigSpec {
  const DungeonConfigSpec({
    this.selectionKey,
    required this.midOf,
    required this.targetMids,
    this.defaultsFor,
    this.combatDefaultsFor,
    this.syncKeys = const <String>{
      'clearSec',
      'jitterSec',
      'useMagicWeaponCnt',
      'useMagicWeaponCntJitter',
      'useBossCardCnt',
      'useBossCardCntJitter',
    },
  });

  /// 哪个参数一改就代表“换图”。null = 固定关卡 / 没有可切换的目标。
  final String? selectionKey;

  /// 当前选中的实际关卡 id（活动 boss 由 `nightmare` 映射到普通/噩梦关）。
  final int Function(Map<String, Object?> values) midOf;

  /// 这次配置会影响到的全部关卡（快速养成可能同时两组 boss）。
  /// 多目标的能力判定取并集；运行时仍按每张图分别兜底。
  final List<int> Function(Map<String, Object?> values) targetMids;

  /// 切图时给“用户没手动改过”的同步键换默认值；null = 不处理默认值。
  final ({int sec, int jitterSec}) Function(int mid)? defaultsFor;

  /// 切图时给“用户没手动改过”的**法宝 / 妖王卡次数**换默认值
  /// （按新图的默认刷图时长分档，见 `dungeon_run_plan.dart::dungeonCombatDefaults`）；
  /// null = 不处理。
  final ({int magicBase, int magicJitter, int bossBase, int bossJitter})
  Function(int mid)?
  combatDefaultsFor;

  /// 跟着所选关卡默认值走的键（默认刷图时间 / 时间抖动 / 法宝与妖王卡次数）。
  final Set<String> syncKeys;
}

/// 「选了某个参数值才危险」的一条声明。
class ParamRisk {
  const ParamRisk(this.key, this.value, this.note);

  /// 参数 key（[TaskParam.key]）。
  final String key;

  /// 取到该值即危险（按字符串比较，兼容数字/字符串）。
  final Object? value;

  /// 中文说明（弹确认时显示）。
  final String note;
}

/// 任务发到背包的奖励声明（三态，**必须有**：漏声明 = 没有背包保护）。
///
/// 用途：引擎逐步执行时判「这次要发的东西放得下吗」→ 放不下就 `⏭ 跳过` 这一步，
/// **一次都不消耗**。官方同款：`GameHighJumpMediator.as:31` 在**开局前**本地判，
/// 不通过就连 `beginClimbHigh` 都不发（见 `docs/GAME-REF.md §6`）。
class BagRewards {
  /// 不发背包道具（捐献、加 buff 之类）。
  const BagRewards.none()
    : kind = BagRewardsKind.none,
      ids = const <String>[],
      idsOf = null;

  /// 事前就能算出会发哪些道具（活动固定奖励等）→ **物品级精确判定**。
  /// id 用 **9 位 subType**（就是回包 `give.subType` 那个；8 位 base id 查不到表）。
  const BagRewards.items(this.ids) : kind = BagRewardsKind.items, idsOf = null;

  /// **只有服务端行动后才知道**发什么：抽卡结果 / 副本掉落 / 邮件附件 /
  /// 黑市购买物品。事前判不了 —— 靠 `TaskContext` 的公共漏斗在服务端拒包时
  /// 中止本任务兜底（这类多是**单包原子**操作：拒了 = 什么都没发生、不烧次数；
  /// 真会烧的是「先扣次数、再结算」的**两段式**，那种必须写 [BagRewards.items]）。
  const BagRewards.deferred()
    : kind = BagRewardsKind.deferred,
      ids = const <String>[],
      idsOf = null;

  /// **事前算得出来、但要读存档才知道是哪些**（如白龙一次性奖励：可领的
  /// `WhiteDragonTask.rewardId` → `Reward.subType`）→ 仍然做**物品级精确判定**。
  ///
  /// 和 [BagRewards.deferred] 的分界线只有一条：**算得出来就别认输**。
  /// 写成 deferred 就等于告诉引擎「放不放得下我不知道」，于是背包明明能腾空
  /// 也会直接跳过、或者在服务端撞「道具背包空间不足」白跑一趟
  /// （2026-11-09 九尾奖励实测）。
  ///
  /// 回调返回 `const []` = 这一刻算不出来（表缺 / 行缺）→ 引擎当「没有道具奖励」
  /// 处理，**不拦**（P0：判不了不猜）。
  BagRewards.itemsOf(this.idsOf)
    : kind = BagRewardsKind.itemsOf,
      ids = const <String>[];

  final BagRewardsKind kind;

  /// 仅 [BagRewardsKind.items] 有意义。
  final List<String> ids;

  /// 仅 [BagRewardsKind.itemsOf] 有意义。
  final List<String> Function(DailyContext ctx)? idsOf;

  /// 这一刻会发哪些道具 id（9 位 subType）；算不出来 → 空。
  List<String> idsFor(DailyContext ctx) => switch (kind) {
    BagRewardsKind.items => ids,
    BagRewardsKind.itemsOf => idsOf?.call(ctx) ?? const <String>[],
    BagRewardsKind.none || BagRewardsKind.deferred => const <String>[],
  };
}

/// 这一步开跑前**必须留空**的背包格数。
///
/// 比 [BagRewards] 更严：后者只判「奖励放得下」，而有些任务服务端还额外要求
/// **袋里留空位**才开始 —— 登云梯掷骰会往材料 / 消耗品袋塞东西，服务端在
/// 掷骰那一刻就检查「材料背包和消耗品背包需各预留一个格子」。事前不知道会发
/// 什么（[BagRewards.deferred]），但这条硬门槛是配置里写死的，声明在这里。
class BagReserve {
  const BagReserve({this.material = 0, this.consume = 0});

  /// 材料背包至少要留几格空格。
  final int material;

  /// 消耗品背包至少要留几格空格。
  final int consume;

  bool get isEmpty => material <= 0 && consume <= 0;
}

/// [BagRewards] 的三种形态。
enum BagRewardsKind {
  /// 不发道具。
  none,

  /// 事前可判（物品级，写死）。
  items,

  /// 事前可判（物品级，**运行时**按存档/配置现算；见 [BagRewards.itemsOf]）。
  itemsOf,

  /// 服务端说了算（事前不可判）。
  deferred,
}

/// 一个日常任务。
///
/// **实现约定（DEV.md P1/P3）**：
///  * `run()` 内部自己兜异常，**永不向上抛**；
///  * 顺序发请求，**不做重试**；
///  * 每个请求的成败都由 [TaskContext] 记进日志。
abstract class Task {
  TaskInfo get info;

  Future<TaskResult> run(TaskContext ctx);
}

/// 执行时给任务用的上下文。
class TaskContext {
  TaskContext({
    required this.onRequest,
    required this.log,
    this.params = const <String, Object?>{},
    this.daily,
    this.tables,
    this.itemName,
    this.bagCount,
    this.bagFree,
    this.saveInfo,
    this.refreshSaveInfo,
    this.onBagFull,
    this.bagWarehouseEnabled = false,
    this.gemAlgoEnabled = false,
    this.spendScope = StockScope.bagAndWarehouse,
    this.dropClaimConcurrency = 256,
    this.dungeonDefaults,
    this.webPost,
    this.forumSigninRecord,
    this.sleep,
    this.clock,
    this.stepTag = '',
    this.shouldStop,
    this.onParamsChanged,
    this.onLivenessPointGained,
    this.onDailyQuestAccepted,
    Random? rng,
  }) : rng = rng ?? Random();

  /// 由引擎注入：已经过 RequestGate（限流 / 熔断 / 危险路由）。
  final Future<Object?> Function(String route, Object? body) onRequest;

  final Logger log;

  /// **用户点了「停止」**吗 —— 由引擎注入（`RunService.stopRequested`）；
  /// `null` = 单测 / 探针（永远不停止）。
  ///
  /// 这是**唯一的中断信号来源**：任务只在「轮边界」问它（见 [stopBeforeNextRound]），
  /// 不自己判断、不自己拼文案。
  final bool Function()? shouldStop;

  /// **层级前缀**（`账号[test] [3/7] ` / `[3/7] ` / `''`）——由引擎按本次触发的
  /// 层级注入（见 `domain/run.dart::RunLevel`），只拼在**定稿行**上：
  /// 瞬时进度行不加（那行已经够挤），任务结束那条定稿行加（让行首对齐）。
  final String stepTag;

  /// 步骤参数（来自 PlanStep.params）。
  final Map<String, Object?> params;

  /// 本次 run 的搬运账本（全程净额 + 回包尚未落地的在途补偿）。
  ///
  /// `warehouseToBag` 是发包，镜像要等回包才更新；回包**没到**那一段需要临时补账，
  /// 否则连续两步用同一种材料会重复搬。但生产链路里回包是同步 `await` 消费的，
  /// `applyWarehouseDelta` 已经把镜像改好 —— 所以 `Stock` 只读账本里的**在途**部分，
  /// 落地后的部分只用于白名单/日志，绝不再叠加到背包上（2026-11-08 修双计）。
  ///
  /// 一次 run 一个 [TaskContext]，跑完即丢；不落盘、不跨步骤共享。
  /// **只此一份**（A30）：任务不许再自建 `Map<String,int>` 记账。
  final RunLedger ledger = RunLedger();

  /// **执行期库存**：唯一口径（A29）。
  ///
  /// 每次访问都按**当前镜像**造一份：`saveInfo` 是实时的（回包已经并进去了），
  /// 所以搬完料再读就能看到、材料被前面的步骤耗掉也能看到。
  ///
  /// 仓库那一半是否参与由 [bagWarehouseEnabled] 决定（[Stock] 自己判）；
  /// 只有「回包还没落地」的在途搬运才由 [ledger] 临时补（背包 +、仓库 −）。
  Stock get stock => Stock.of(
    saveInfo?.call(),
    bagCount: bagCount,
    warehouseEnabled: bagWarehouseEnabled,
    propTable: tables?.call('Prop'),
    ledger: ledger,
    walletOf: _walletOf,
  );

  /// 货币余额（目前只有「灵魂」有可靠来源）。
  ///
  /// 与 `equip_ops.equipSpiritOf` **同一取数顺序**：镜像里的 `info.spirit` 优先，
  /// 没有才用进档时的快照（`DailyContext.spirit` + `spiritKnown`）。
  /// 读不到 → `null`（判不了，不是 0）。
  int? _walletOf(String id) {
    if (id != 'spirit') return null;
    final info = saveInfo?.call();
    if (info is Map && info['spirit'] != null) {
      return asInt(info['spirit'], orElse: 0);
    }
    final d = daily;
    if (d == null || !d.spiritKnown) return null;
    return d.spirit;
  }

  /// 把 [params] 写回当前方案步骤并落盘（由执行引擎注入；单测可空）。
  ///
  /// 只有少数任务会**在运行中改自己的配置**（如羽毛洗练：目标词条洗出来后
  /// 从条件列表移到 lock）。返回的 Future 完成 = 已写回账号存储。
  final Future<void> Function(Map<String, Object?> params)? onParamsChanged;

  /// 保存当前步骤参数（无回调时只改内存里的 [params]）。
  Future<void> saveParams() async {
    final cb = onParamsChanged;
    if (cb != null) await cb(params);
  }

  /// 领到**活跃度任务**奖励后上报这条任务的点数（由引擎接
  /// `SaveState.addLivenessPoint`）。
  ///
  /// 官方 `GrowthProxy.commitBack` 是**客户端本地**把 `activePoint` 加上去的
  /// （`swf/decompiled/.../GrowthProxy.as:35-41`），因为 `commitQuest` 回包不带
  /// `everyDaySetting`。不这么做就要等重登才看到新点数 —— 用户 2026-10-25 报的
  /// 「任务领了、档位还差 30，重登才能领」。null = 没有镜像可写（单测 / 无存档）。
  final void Function(int points)? onLivenessPointGained;

  /// 成功**接取**一条日常任务后上报（由引擎接 `SaveState.addDailyQuestCnt`）。
  ///
  /// 官方 `TaskProxy.acceptBack` 走 `updateDayNum(resp)`：回包带 `everyDaySetting`
  /// 就整块更新、`dailyQuestCnt` 随之 +1（`TaskProxy.as:69-76,133-140`）。
  /// 回包**没带**时（实测 `commitQuest` 就不带）我们本地补一次，否则「今天已接几条」
  /// 会一直停在旧值，第二趟还会按旧名额继续接 → 服务端拒包。
  /// null = 没有镜像可写（单测 / 无存档）。
  final void Function()? onDailyQuestAccepted;

  /// 存档事实（进档即得，**不现拉**）：`everyDaySetting` / `everyWeekSetting` /
  /// 面板事实（[DailyContext.panel]）等，供任务用「配置上限 − 存档已用」算参数。
  /// null = 引擎没注入（旧调用方 / 单测）。
  final DailyContext? daily;

  /// 配置表查询（`runtime.gameInfo.table('X')`）：任务一律从这里取配置，
  /// **不硬编码 id/上限**。null = 没有配置源（调用方应失败，不猜）。
  final Object? Function(String table)? tables;

  /// 道具 id → 中文名（`PropsCatalog`）；用于把回包里的 `give` 说人话。
  /// null / 查不到 → 调用方退回 id 原样。
  final String? Function(String propId)? itemName;

  /// 背包里某道具的数量（`info.bag.item[id].count`）；null = 拿不到背包。
  final int? Function(String itemId)? bagCount;

  /// **实时**读各背包剩余空格（`SaveState.info` → `domain/dungeon_bag.dart::bagCellsOf`）。
  ///
  /// 与 [bagCount] 的区别：那个按 id 查单件数量，这个看**整桶还剩几格**。
  /// 刷图每轮结束靠它判断「下一轮还放得下吗」（见 `tasks/bag_watch.dart`）。
  /// null = 引擎没注入（单测 / 探针）→ 不做轮后背包检查。
  final BagCells? Function()? bagFree;

  /// 该存档的「背包-仓库算法」是否开启（来自 `SlotInfo.slotSettings.bagWarehouse`）。
  ///
  /// false（默认）时，背包-仓库辅助不发任何仓库路由，任务行为与原来一致。
  final bool bagWarehouseEnabled;

  /// 该存档的「装备-宝石算法」是否开启（来自 `SlotInfo.slotSettings.gemAlgo`）。
  ///
  /// 开启后宝石合成/镶嵌可统计全身宝石，并对指定宝石精确卸下。
  final bool gemAlgoEnabled;

  /// 这个任务的消耗**从哪扣**（原样取自 `TaskInfo.spendScope`）。
  ///
  /// 判定侧（`ExecutabilityRule.gate` 读 `DailyTaskInfo.spendScope`）与执行侧
  /// （`SpendOnTask.planFor` 读这里）**必须是同一个值** —— 这是「四态绿了、
  /// 跑起来说不足」的根因之一（2026-11-07 收口）。所以由引擎从同一个
  /// `taskInfo.spendScope` 拷过来，任务自己不写 if。
  final StockScope spendScope;

  /// **实时**存档镜像（`SaveState.info` 原对象）—— 给需要读"原始字段"的判据用
  /// （速通能量 `info.sweepEnergy`、月卡 buff `info.buffs`，见 `tasks/sweep_guard.dart`）。
  ///
  /// 只读：谁都不许在这里改镜像（改动一律走回包增量，P4）。
  final Object? Function()? saveInfo;

  /// 仅用于已登记的执行前后整档核查；绑定调用方真实选择的账号与槽位。
  final Future<Object?> Function()? refreshSaveInfo;

  /// **背包满 → 挂起等用户清理**（返回 `true` = 用户清完了、继续；`false` = 放弃本次）。
  ///
  /// 由 `RunService` 接到 `BagPauseCenter`（UI 常驻浮层 + 继续/放弃按钮）。
  /// null = 没有界面（单测 / 探针 / 后台无 UI）→ 直接按「放弃」处理，**不空等**。
  final Future<bool> Function(String title, String detail)? onBagFull;

  /// **掉落领取并发**（同一时刻最多几件在飞）：设置页可调，引擎从
  /// `SettingsRepo.dropClaimConcurrency` 注入。默认 256（与 `battle/battle_sim.dart` 的
  /// `kDropClaimConcurrency` **同值**，`store_test` 有断言守着，别改单边）；1 = 官方严格串行。
  final int dropClaimConcurrency;

  /// **「刷图设置」某分类某关卡的执行细节**（`clearSec / jitterSec / hpPct / 战绩 / 间隔`）。
  ///
  /// 由引擎从启用中的默认值模板注入（`TemplateService.defaultsFor`）。刷图项任务
  /// 只拿它当"怎么跑这一场"的唯一来源 —— 方案里不再存第二份，改设置对所有方案生效。
  /// null = 没注入（单测 / 探针）→ 全部按 `dungeonLevelDefaults` 回退。
  final Map<String, Object?> Function(String categoryKey, String levelKey)?
  dungeonDefaults;

  /// 网页（4399 web）签到类任务的取数接缝：POST 一个表单到网页活动接口，
  /// 返回响应体字符串。
  ///
  /// 生产由 `RunService` 用账号 `Account.webCookies` 播种一个 `HttpSession` 实现；
  /// 单测注入假实现（**不联网**，断言 url/body/解析/流程）。
  /// **null = 账号没有网页登录态** → 这类任务必须友好失败
  /// （"网页登录态失效，请先在账号页登录"），不崩溃。
  ///
  /// 与 [onRequest]（游戏 pomelo 路由）是两条独立通道：这里走 4399 网页活动
  /// （`huodong*.4399.com`），凭网页 cookie 鉴权。
  final Future<String> Function(String url, Map<String, String> form)? webPost;

  /// 论坛群组签到的**当日状态记录**（本机落盘；见 `services/forum_signin_record.dart`）。
  /// 任务跑成功后把「今天已签 + 连续 N 天」写进去；null = 没注入（旧调用方 / 单测）。
  final ForumSigninRecordBase? forumSigninRecord;

  /// 一段等待的**接缝**（同 `battle/battle_sim.dart:111-122` 的 `sleep`）。
  /// 生产传 null = 真 `Future.delayed`；单测注入假实现 → 能断言「等了多少」，不真等。
  final Future<void> Function(Duration)? sleep;

  /// 一段等待用的**单调时钟**（返回「本次 run 内」单调递增的秒数）；与
  /// `battle/battle_sim.dart` 的 `BattleSim.clock` **同一口径**。
  ///
  /// 为什么需要它：整轮的「超支扣减」（`tasks/dungeon_run_sim.dart`，把进本/结算/领取的
  /// 真实开销从后面几关的时长里扣掉）读的是**真实时间** —— 只注入 [sleep] 而不注入时钟时，
  /// 假 sleep 不推进真秒表，「超支」会算成负数、反而给后面几关**加**时间（实测把 3 秒设定
  /// 跑成 6 秒）。生产传 null = 真秒表，行为不变；测试注入虚拟时间即可完全确定。
  final double Function()? clock;

  /// **可注入的随机源**：默认 `Random()` = **生产照旧随机**；测试传 `Random(种子)`
  /// 就能拿到确定性结果（把「落在区间内」的断言收成具体值）。
  ///
  /// 用法：等待抖动、随机房间抽取、登高采菊分数……这类「这一抽归哪儿」的地方
  /// 一律走它，**别在任务内部 `new Random()`** —— 否则同一份代码每次结果不同，
  /// 测试只敢写宽区间、边界值测不到，还会偶发红。
  /// 唯一构造点 `engine/pipeline.dart` 默认不传（= 随机）；注入方（测试）按需传。
  final Random rng;

  /// 等一段时长（走 [sleep] 接缝）。`<= 0` 直接返回，不惊动注入方。
  Future<void> wait(Duration d) async {
    if (d <= Duration.zero) return;
    final s = sleep;
    if (s != null) {
      await s(d);
      return;
    }
    await Future<void>.delayed(d);
  }

  /// **分片等待 + 每秒刷新「进行中」行** —— 等待型任务（打图/扫荡间隔…）**统一走它**。
  ///
  /// 用户 2026-10-20 反馈：等待型任务「都用上了进度条但会卡顿、有些还不显示秒」。
  /// 根因是它们原来都**一次性睡完整段**（`await ctx.wait(总时长)`）——等待期间那条
  /// 进度行一动不动，看着像卡死、也看不到秒在跳。这里把「按整秒切片、每片刷一次进度」
  /// 收口成**唯一实现**（对齐 DEV.md P4「一个功能只有一个实现」）：
  ///
  /// * 每片给出 `已用/总时长` + **时间比例条** → 一眼看出在动、秒在跳；
  /// * **片粒度 ≤ 1 秒**：整秒部分按 1 秒切，不足 1 秒的余数单独等；
  /// * 到整秒边界回调 [onSecond]（给「在整局第几秒用药」这类时间线用）；
  /// * 走 [wait] 分片（`sleep` 接缝）—— 单测注入假 sleep **不真等**，且能断言片数；
  /// * **不引入任何后台 Timer** —— 沿用 [progress] 的既有规矩：进度只由任务自己推。
  ///
  /// [duration] 本片段要等的时长；[baseElapsed] 本片段之前**整局**已用掉的时长
  /// （跨片段累计，让条反映整局而不是这一段）；[totalTime] 整局总时长（缺省 = 本段结束）；
  /// [done]/[rounds] 次数型（第几轮 / 共几轮）；[scope] 更大一圈的进度（多图任务）。
  ///
  /// 返回 `false` = 等待期间用户点了「停止」，本段没等完；调用方**别再发下一包**。
  Future<bool> waitWithProgress({
    required String label,
    required Duration duration,
    String? scope,
    int? done,
    int? rounds,
    String? phase,
    Duration baseElapsed = Duration.zero,
    Duration? totalTime,
    void Function(int elapsedSec)? onSecond,
  }) async {
    if (duration <= Duration.zero) return !stopRequested;
    final total = totalTime ?? (baseElapsed + duration);
    final whole = duration.inSeconds;
    for (var t = 0; ; t++) {
      final elapsed = baseElapsed + Duration(seconds: t);
      progress(
        label: label,
        scope: scope,
        phase: phase,
        done: done,
        total: rounds,
        elapsed: elapsed,
        totalTime: total,
        fraction: total.inMilliseconds <= 0
            ? null
            : (elapsed.inMilliseconds / total.inMilliseconds).clamp(0.0, 1.0),
      );
      onSecond?.call(elapsed.inSeconds);
      if (t >= whole) break;
      if (stopRequested) return false;
      await wait(const Duration(seconds: 1));
    }
    // duration 不是整秒时，把不足 1 秒的余数补上（否则会少等）。
    final rem = duration - Duration(seconds: whole);
    if (rem > Duration.zero) {
      if (stopRequested) return false;
      await wait(rem);
    }
    return !stopRequested;
  }

  // ------------------------------------------------------------------
  // 「进行中」行（用户 2026-10-15 拍板，2026-11-12 改成跑完即消失）
  // ------------------------------------------------------------------
  //
  // 日志里**只有一条**「进行中」行会原地刷新（UI 按 id 替换，不追加历史行），
  // 任务结束 [finishProgress] 把它**删掉** —— 整趟只留引擎写的那一条结果行。
  // 规矩（`core/progress_bar.dart`）：
  // * 只报**当前进度**（哪个图、第几轮/共几轮、阶段、时间），不掺掉落/消耗；
  // * 给不出 [total] / [totalTime] 的那一段**就不画**（宁可少显示，不编造比例）；
  // * **不新增轮询 / Timer**（P4）—— 进度只由**任务自己推**（等待期间按秒调 [progress]）。

  /// 同一次任务共用一行 —— UI 靠这个稳定 id 原地替换、最后删除。
  String? _progressKey;
  static int _progressSeq = 0;
  String _nextProgressKey() => _progressKey ??= 'run${++_progressSeq}';

  /// 这条「进行中」行出现过没有 / 收尾没有（引擎据此兜底删除，见 [finishProgressFallback]）。
  bool _progressTouched = false;

  /// 「结算行」（用户 2026-11-12）：跟进度行同屏、排在它**下面**，随获得 / 消耗 /
  /// 失败实时刷新；与进度行同生同灭（收尾时一起删，由引擎写唯一那条结果行）。
  bool _settleTouched = false;

  /// 这一趟的两条瞬时行收尾没有（同一 ctx 连跑多个任务时在 [progress] 里复位）。
  bool _liveEnded = false;

  /// 刷新「进行中」那一行（**只画不落盘**；等待期间按秒调，不引入后台定时器）。
  ///
  /// [label] = 当前在跑什么（刷图任务用**地图名**）；[scope] = 更大一圈的进度
  /// （多图任务 `第 2/5 关`、活动 boss `第 1/3 组`）；[fraction] = 条的当前进度
  /// （如本轮 `已用/单局时长`），null = 不画条。
  void progress({
    String? label,
    String? scope,
    String? phase,
    int? done,
    int? total,
    Duration? elapsed,
    Duration? totalTime,
    double? fraction,
  }) {
    final text = progressLine(
      label: label ?? '',
      scope: scope,
      done: done,
      total: total,
      elapsed: elapsed,
      totalTime: totalTime,
      phase: phase,
      fraction: fraction,
    );
    if (text.isEmpty) return;
    _progressTouched = true;
    // 同一 ctx 连跑多个任务时，上一任务收尾过的行可以重新开始（新 id 仍复用，
    // 但收尾标记要复位，否则后面的任务永远不会再发 `ended`）。
    _liveEnded = false;
    log.progress(_nextProgressKey(), text);
  }

  /// 刷新「结算行」：这一趟到目前为止**攒到了什么**（获得 / 消耗 / 失败数）。
  ///
  /// 与进度行共用一个 id、排在它下面；还没攒到东西就不发（别留一条空行）。
  void _refreshSettle() {
    final gain = gainedSummary;
    final parts = <String>[
      if (gain != null) '获得 $gain',
      ?usedSummary,
      if (failures.isNotEmpty) '失败 ${failures.length} 项',
    ];
    if (parts.isEmpty) return;
    _settleTouched = true;
    _liveEnded = false;
    log.settle(_nextProgressKey(), parts.join(' · '));
  }

  /// 收尾：把「进行中」两条瞬时行（进度 + 结算）**都删掉**（不进历史、不落盘）。
  ///
  /// 一个任务只在结束时调一次；结果由引擎写进**唯一**的结果行。
  void finishProgress() {
    if (_liveEnded) return;
    _liveEnded = true;
    final id = _nextProgressKey();
    if (_progressTouched) log.progressEnd(id);
    if (_settleTouched) log.settleEnd(id);
  }

  /// **兜底收尾**：任务异常 / 提前 `return` 时，那两条瞬时行也必须删掉，
  /// 否则界面上会永远停着一条"进行中"。任务自己收尾过就不管。
  ///
  /// 引擎在每步 `run()` 返回后**无条件**调它（`engine/pipeline.dart`）。
  void finishProgressFallback() {
    if (_liveEnded || (!_progressTouched && !_settleTouched)) return;
    finishProgress();
  }

  /// 关掉"每个回包补一行 `获得：…`"（见 [request]）——**任务自己会汇总**时才用。
  ///
  /// 例：刷图逐件领取掉落，回包几百个；中间刷屏没意义，它只在最后报一行总账。
  bool quietGains = false;

  /// 本次任务里失败/异常的调用，引擎据此汇总一行日志。
  final List<String> failures = <String>[];

  /// **环境不满足 → 本次任务立刻中止**（公共层判定，任务不必自己写特例）。
  ///
  /// 目前只有一种：服务端说**背包空间不足**（`isBagFullError`）。背包不会自己腾出
  /// 空位，再发下一包只是白烧次数（真服 2026-10-13 事故：登高采菊三连 begin 全扣）。
  /// 置位后 [request] **不再发网络请求**，直接返回中止哨兵 —— 任务的既有写法
  /// （「这一包被拒 → 收尾」）自然就会停手。
  bool aborted = false;

  /// 中止原因（写进日志/结果，[aborted] 为 true 时有值）。
  String abortReason = '';

  /// **本任务是否已被用户停止收掉**（引擎据此把结果行标成 `⏹`、把 `Run.stopped` 置位）。
  ///
  /// 与 [aborted] 分开：`aborted` 是「环境不满足」（背包满，再发也是白烧次数），
  /// 这里是「用户不想跑了」—— 两件事的原因、文案、后续都不同，不能合用一个 bool。
  bool stopped = false;

  /// 用户是否已请求停止（读引擎注入的 [shouldStop]；未注入 = false）。
  bool get stopRequested => shouldStop?.call() ?? false;

  /// **「本轮跑完就停」的唯一检查点** —— 每个多轮任务在**自己的一轮结束时**调用。
  ///
  /// 「一轮」由任务自己定义（刷图 = 一次进本；镇妖塔 = 5 座塔全跑完），
  /// 调用方只需要在自己的循环边界问一句：
  ///
  /// ```dart
  /// for (var i = 0; i < times; i++) {
  ///   if (ctx.stopBeforeNextRound('刷图', done: ok, total: times)) break;
  ///   ...
  /// }
  /// ```
  ///
  /// 返回 `true` = 别再开下一轮（已停止也会返回 true，方便循环直接 `break`）。
  /// 日志与 `stopped` 置位都收在这里（P4：一个功能只有一个实现）。
  bool stopBeforeNextRound(String label, {int done = 0, int? total}) {
    if (!stopRequested && !stopped) return false;
    markStopped(label, done: done, total: total);
    return true;
  }

  /// 标记「因用户停止而提前结束」，并落**一行**日志（幂等：只落一次）。
  ///
  /// [exited] = 这一轮是**中途退出地图**（普通关），不是跑完一轮 —— 句子不同。
  void markStopped(
    String label, {
    int done = 0,
    int? total,
    bool exited = false,
  }) {
    if (stopped) return;
    stopped = true;
    log.warn(
      'task',
      exited
          ? exitMapLine(stepTag, label)
          : roundStopLine(stepTag, label, done: done, total: total),
    );
  }

  /// 中止后 [request] 返回的哨兵：非 200 + 明确原因，任务的
  /// `serverError()`/失败分支照常识别，但**一个包都不会发出去**。
  Map<String, Object?> get _abortSentinel => <String, Object?>{
    'code': -2,
    'error': stopped ? '已停止' : '已中止：$abortReason',
  };

  /// 本次任务累计的获得物（键 = `type|subType` → 数量）—— 由 [request] **单点**收口，
  /// 所有任务自动覆盖（刷图那种逐件领取的例外自己汇总，不看这个）。
  final Map<String, int> _gained = <String, int>{};

  /// 本次任务**累计领到了什么**（一句人话，如 `血荆棘×2、灵魂+500`）。
  ///
  /// 任务收尾时把它拼进 [TaskResult]（`领取 3 个档位：血荆棘×2、灵魂+500`），
  /// 这样「跑了什么任务 → 领到了什么」在步骤结果里一眼可见。
  /// **认不出就不说**（返回 null）—— 不编。
  String? get gainedSummary => formatGains(_gained, itemName: itemName);

  /// 本次任务**实际用掉的消耗品**（id → 次数，用户 2026-11-12）。
  final Map<String, int> _usedItems = <String, int>{};

  /// 配了但一次没用上的消耗品（id → 原因，如 `本关无道具栏`）。
  final Map<String, String> _unusedItems = <String, String>{};

  /// 记一次消耗品使用（`dungeonConsume` / 各任务在**真正发出去并成功**时调）。
  void noteUsed(String itemId, int n) {
    if (n <= 0) return;
    _usedItems[itemId] = (_usedItems[itemId] ?? 0) + n;
    _unusedItems.remove(itemId);
    _refreshSettle();
  }

  /// 记一次「配了但没用上」；同一道具只留第一条原因，真用上了就不再报。
  void noteUnused(String itemId, String reason) {
    if (_usedItems.containsKey(itemId)) return;
    _unusedItems.putIfAbsent(itemId, () => reason);
  }

  String _itemLabel(String id) => itemName?.call(id) ?? id;

  /// `消耗 回元露×2、还魂丹×1`；没消耗 / 认不出就是 null。
  String? get usedSummary {
    if (_usedItems.isEmpty) return null;
    final parts = <String>[
      for (final e in _usedItems.entries) '${_itemLabel(e.key)}×${e.value}',
    ];
    return '消耗 ${parts.join('、')}';
  }

  /// `未用 还魂丹（本关无道具栏）`；全都用上了就是 null。
  String? get unusedSummary {
    final parts = <String>[
      for (final e in _unusedItems.entries)
        if (!_usedItems.containsKey(e.key)) '${_itemLabel(e.key)}（${e.value}）',
    ];
    return parts.isEmpty ? null : '未用 ${parts.join('、')}';
  }

  /// 发一个业务请求。服务端 `code != 200` 也记为失败，但**不中断**；
  /// 只有**环境不满足**（见 [aborted]）才中止整个任务。
  ///
  /// 成功时顺带看一眼"获得了什么"（[gainsOfResponseEntries]）并补一行日志 ——
  /// **单点收口**，所有任务自动覆盖（规则见 `docs/STYLE.md` §9）。
  Future<Object?> request(String route, [Object? body]) async {
    if (aborted || stopped) {
      log.debug('task', '$route → 跳过（${stopped ? '已停止' : '已中止：$abortReason'}）');
      return _abortSentinel;
    }
    final resp = await onRequest(route, body ?? const <String, Object?>{});
    final err = serverError(resp);
    if (err != null) {
      failures.add('$route → $err');
      log.debug('task', '$route → $err');
      // 背包满 = 环境不满足 → **本次任务到此为止**（公共层收口，见 [aborted]）。
      if (isBagFullError(resp)) {
        aborted = true;
        abortReason = err;
        log.warn('task', '背包已满，本次任务中止');
      }
      _refreshSettle();
    } else {
      // 成功**不单独记一行**路由：`gate._audit` 已经把每一包记成
      // `{route} → code=200 170ms（n/上限）`，这里再来一行是同一条事记两遍
      // （用户 2026-10-20：日志冗余）。失败仍记 —— 那行带**人话原因**，审计里没有。
      // 累计「领到了什么」：**每种来源只取一个键**（保守，见 gain_log.dart）。
      final gained = gainsOfResponseEntries(resp);
      if (gained.isNotEmpty) {
        for (final e in gained.entries) {
          _gained[e.key] = (_gained[e.key] ?? 0) + e.value;
        }
        if (!quietGains) {
          final text = formatGains(gained, itemName: itemName);
          if (text != null) log.debug('task', '获得：$text');
        }
        _refreshSettle();
      }
    }
    return resp;
  }

  /// 发一个**协议义务包**（结算 / 退本），**不看 [aborted] / [stopped]**。
  ///
  /// 为什么需要一条独立通道（W-04 的正面修复）：[request] 在「环境不满足」后
  /// **一律返回哨兵、一包不发**，连 `finishSingleCopy` 也被拦掉 ——
  /// 结果就是「本关次数已扣、奖励没结算、人还留在副本里」。
  ///
  /// 结算/退本不是「又产生一次新操作」，而是**把已经发生的这一局收尾**：
  /// 背包满时更应该发，否则人卡在副本里、后续任务全撞「副本中」。
  ///
  /// **仍然记账**：失败照样进 [failures]（但不改变 [aborted]），成功照样累计获得物。
  Future<Object?> requestEssential(String route, [Object? body]) async {
    final resp = await onRequest(route, body ?? const <String, Object?>{});
    final err = serverError(resp);
    if (err != null) {
      failures.add('$route → $err');
      log.debug('task', '$route → $err（收尾包，已记录但不再中止）');
    }
    return resp;
  }

  /// **背包满了 → 挂起等用户清理**，返回 `true` = 继续，`false` = 放弃本次。
  ///
  /// 收口三件事，任务不要各写一份：
  /// * 还没挂起且没超时 → 交给人（[onBagFull]）；
  /// * 没有界面（[onBagFull] 为 null）→ 直接返回 false，**不空等**；
  /// * 已经把 [aborted] 置位（服务端明确回「背包满」）→ 用户清理后要**清掉中止标记**，
  ///   否则后面的请求还会被 [request] 拦。
  Future<bool> pauseForBag({
    required String what,
    required String detail,
  }) async {
    final cb = onBagFull;
    if (cb == null) {
      log.debug('task', '背包已满（$detail）：没有界面，按放弃处理');
      return false;
    }
    if (aborted) {
      aborted = false;
      abortReason = '';
    }
    // [what] 由调用方给（地图名一般已带「」）—— 只补一次括号，免得「「凤麟洲」」。
    final name = what.startsWith('「') && what.endsWith('」') ? what : '「$what」';
    log.info('task', '暂停$name等清背包（$detail）');
    final ok = await cb('背包已满', detail);
    if (!ok) {
      log.warn('task', '已放弃，本次$name结束');
      return false;
    }
    log.info('task', '继续$name');
    return true;
  }

  /// 任务结束时的一句话汇总。
  String summarize() {
    // 用户停止优先：它不是失败，也不是「环境不满足」，别混进下面两句里。
    if (stopped) {
      return '已停止${failures.isEmpty ? '' : '；失败 ${failures.length} 项'}';
    }
    if (aborted) {
      return '已中止（$abortReason）'
          '${failures.isEmpty ? '' : '；失败 ${failures.length} 项'}';
    }
    if (failures.isEmpty) return '全部成功';
    return '失败 ${failures.length} 项：'
        '${failures.take(3).map(_stripRoute).join('；')}'
        '${failures.length > 3 ? ' …' : ''}';
  }
}

/// 去掉失败项里的「路由名 → 」前缀 —— 路由名（`scene.xxx`）是内部说法，
/// 用户看不懂；只留后面那句人话（`docs/STYLE.md` §9）。
String _stripRoute(String s) {
  final i = s.indexOf(' → ');
  return i < 0 ? s : s.substring(i + 3);
}

/// 与 [safeRequest] 同语义的便捷别名，任务里写起来短一点。
Future<Object?> call(TaskContext ctx, String route, [Object? body]) =>
    safeRequest(ctx, route, body);

/// 发请求但**把异常吃掉**，记进 [TaskContext.failures] 后返回 null。
///
/// 这是「失败也继续跑」的落点。
Future<Object?> safeRequest(
  TaskContext ctx,
  String route, [
  Object? body,
]) async {
  try {
    return await ctx.request(route, body);
  } on Object catch (e) {
    ctx.failures.add('$route → $e');
    ctx.log.debug('task', '$route 异常：$e');
    return null;
  }
}

/// 「背包空间不足」判定 —— **这类错重试也不会变好**（背包不会自己腾出空位），
/// 所以碰到它必须**立刻停**，别拿每日次数去赌。
///
/// 真服两种表现（2026-10-13 账号 test/档0 日志实证）：
/// * `endClimbHigh` → `code=500` `error=道具背包空间不足`；
/// * 刷图 `syncDropInfo` → `code=201`（背包满，该件没领到）。
///
/// 判不出来（回包不是 Map / 没带 code）→ false（照常处理，**不猜**）。
bool isBagFullError(Object? resp) {
  if (resp is! Map) return false;
  if (codeOf(resp, orElse: -1) == 201) return true;
  final text = '${resp['error'] ?? ''}';
  if (text.isEmpty) return false;
  return text.contains('背包') &&
      (text.contains('空间不足') || text.contains('已满') || text.contains('不足'));
}

/// 从新日常注册表获取 DailyTaskInfo（UI 门面）。
DailyTaskInfo? getDailyTaskInfo(String type) => dailyTaskRegistry[type]?.call();

/// 获取所有 DailyTaskInfo（UI 门面）。
List<DailyTaskInfo> allDailyTaskInfos() =>
    dailyTaskRegistry.values.map((b) => b()).toList(growable: false);

/// 构建新日常任务执行器（引擎按 type 取任务；单一事实源 = [taskRegistry]）。
Task? buildDailyTask(String type) => taskRegistry[type]?.call();

// ---------------------------------------------------------------------------
// 日常页的两级分组（顶层 tab + 小片选择器）
// ---------------------------------------------------------------------------

/// **一级分组**（日常页顶层 tab）的固定顺序。真出现未知组时按首现顺序接在后面。
const List<String> kDailyGroups = <String>['副本', '竞技', '宠物', '活动', '每日', '操作'];

/// 各一级分组下**二级分组**（小片选择器）的固定顺序。
///
/// 没列到的一级组（如「宠物」）按任务首现顺序排；「副本」的**档位**是运行时从配置表
/// 现算的（见 `ui/widgets/daily/right_pane.dart`），这里只列它那个静态子组「其他」。
const Map<String, List<String>> kDailySubs = <String, List<String>>{
  // 「天树王」声明在案，但它与刷图档位同名 → `dailySubsOf` 会把它过滤掉
  //（任务挂在天树王档位 tab 里，与编辑器同屏；不再铺同名小片）。
  '副本': <String>['其他', '天树王'],
  // 活动 tab 同时收纳活动性质的福利与新手线福利。
  '活动': <String>['活动BOSS', '活动玩法', '活动福利', '新手福利'],
  // 原「福利」「其他」两个 tab 合并为「每日」：所有每天/每周重复的常规内容都在这里。
  '每日': <String>['每日领取', 'Buff祝福', '洗练', '商店', '社交', '每日玩法', '任务'],
  // 「操作」= 非日常的手动操作，按**游戏对象**分片（用户 2026-11-07 拍板）：
  // 装备养成（穿戴/强化/进阶/洗练）/ 称号（进阶+装备两个任务同片，
  // 2026-11-07 晚拍板）/ 法宝养成 / 翅膀养成 / 心法养成（初阶心法进阶/服用丹药）/
  // 背包（出售/消耗品/扩容/炼丹炉合成）。
  '操作': <String>['装备养成', '称号', '法宝养成', '翅膀养成', '心法养成', '背包'],
};

/// 某个一级分组下的**二级分组清单**（按 [kDailySubs] 的顺序，缺省追加首现顺序；
/// 空 sub 不算二级；没有二级的组返回空）。
///
/// [tierNames]（仅「副本」传）：**刷图档位名**。任务 sub 与档位同名的（如「天树王」）
/// **不算独立二级** —— 它挂在该档位 tab 里、和编辑器同屏展示（`right_pane.dart`），
/// 再铺一个同名小片会出现两个「天树王」tab。
List<String> dailySubsOf(
  String group,
  List<DailyTaskInfo> infos, {
  List<String> tierNames = const <String>[],
}) {
  final present = <String>[];
  for (final i in infos) {
    if (i.group == group &&
        i.sub.isNotEmpty &&
        !tierNames.contains(i.sub) &&
        !present.contains(i.sub)) {
      present.add(i.sub);
    }
  }
  final declared = kDailySubs[group] ?? const <String>[];
  final out = <String>[
    for (final s in declared)
      if (present.contains(s)) s,
  ];
  for (final s in present) {
    if (!out.contains(s)) out.add(s);
  }
  return out;
}

/// **一级分组清单**（按 [kDailyGroups] 的顺序；只留有任务的组）。
List<String> dailyGroupsOf(List<DailyTaskInfo> infos) {
  final present = <String>{for (final i in infos) i.group};
  final out = <String>[
    for (final g in kDailyGroups)
      if (present.contains(g)) g,
  ];
  for (final g in present) {
    if (!out.contains(g)) out.add(g);
  }
  return out;
}

/// 方案步骤参数缺的「执行细节」键，用**「刷图设置」启用模板**补上
/// （**不覆盖**步骤里已存的键）。引擎建 [TaskContext] 前调（`pipeline.dart`）。
///
/// 2026-11-03 二轮起，星斗幻境 / 噩梦天树王 / 镇妖塔 / 活动 BOSS 的配置弹窗
/// 只留「刷什么」的键（次数 / 层数 / 噩梦开关）——「怎么跑」（时长 / 抖动 /
/// 战绩 / 间隔）以刷图设置为唯一来源，运行时在这里并进任务上下文。
/// 旧方案里已固化的键原样保留，不会被模板悄悄改掉。
///
/// 不在默认值范围的任务（`categoryDefaultsOf` → null，如洗练类 / 刷图项）
/// 原样返回 [stepParams]。
Map<String, Object?> taskStepParamsWithDefaults(
  Map<String, Object?> stepParams,
  String taskType,
  Object? Function(String table)? configOf,
  Map<String, Object?> Function(String categoryKey, String levelKey)?
  dungeonDefaults,
) {
  if (dungeonDefaults == null) return stepParams;
  final category = categoryDefaultsOf(taskType, stepParams, configOf);
  if (category == null) return stepParams;
  final overrides = dungeonDefaults(category, kSingleLevelKey);
  if (overrides.isEmpty) return stepParams;
  return <String, Object?>{...overrides, ...stepParams};
}
