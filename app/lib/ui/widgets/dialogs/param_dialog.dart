import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../bootstrap.dart';
import '../../../core/util.dart';
import '../../../domain/account.dart' show SlotInfo;
import '../../../domain/challenge_preview.dart';
import '../../../domain/pet_collect.dart' show petCollectPets;
import '../../../services/challenge_preview_ops.dart';
import '../../../services/double11_dog_ops.dart';
import '../../../services/dungeon_item_ui.dart';
import '../../../services/garden_ops.dart';
import '../../../services/pet_collect_ops.dart';
import '../../../services/template_catalog.dart';
import '../../../tasks/task.dart';
import '../../state/dungeon_config_draft.dart';
import '../../tokens.dart';
import '../bag/consumable_editor.dart';
import '../bag/sell_editor.dart';
import '../double11_dog/editor.dart';
import '../dungeon_item/editor.dart';
import '../elite_daily/editor.dart';
import '../empty_state.dart';
import '../fairy_trial/editor.dart';
import '../feather_wash/editor.dart';
import '../formation_wash/editor.dart';
import '../garden/editor.dart';
import '../gem_inlay/editor.dart';
import '../grow/list_picker.dart';
import '../grow/stove_editor.dart';
import '../magic_weapon_ops/editor.dart';
import '../magic_weapon_wash/editor.dart';
import '../param_dialog_shell.dart';
import '../param_form.dart';
import '../pet_collect/editor.dart';
import '../rune_wash/editor.dart';
import '../treasure_shop/editor.dart';
import '../zm5_switch.dart';

/// 参数弹窗的用途（决定标题与确认按钮文案）：
/// * [add]  —— 从右侧「增加」进入，值会写进方案；
/// * [run]  —— 从右侧「运行」进入，只作用于本次，**不落盘**；
/// * [edit] —— 从方案步骤「参数配置」进入，保存写回该步骤。
enum ParamDialogMode { add, run, edit }

extension on ParamDialogMode {
  /// 标题的后缀（也是确认按钮的语义来源）。
  String get titleSuffix => switch (this) {
    ParamDialogMode.add => '加入方案',
    ParamDialogMode.run => '本次运行',
    ParamDialogMode.edit => '参数',
  };

  /// 确认按钮文案。
  String get okLabel => switch (this) {
    ParamDialogMode.add => '加入',
    ParamDialogMode.run => '运行',
    ParamDialogMode.edit => '保存',
  };
}

/// 任务配置对话框的返回值：参数 + 是否后台继续。
class TaskConfigResult {
  const TaskConfigResult({required this.params, required this.autoContinue});

  final Map<String, Object?> params;
  final bool autoContinue;
}

/// 这个任务是否有可配置内容：有参数，或支持候领/循环。
///
/// 无参数但支持候领/循环的任务也要弹配置框，里面只放
/// 「没跑完时自动继续」开关。
///
/// 例外（用户 2026-11-03 三轮）：[taskSkipsConfigDialog] 命中的任务在任务界面
/// 没有任何要填的东西（执行细节全在「刷图设置」），添加 / 直接运行**不弹窗**。
bool taskNeedsConfig(TaskInfo info) =>
    !taskSkipsConfigDialog(info.type) &&
    (info.params.isNotEmpty || info.background != TaskBackgroundMode.none);

/// 任务界面不提供配置界面的任务：添加 / 直接运行直接按默认（启用模板）执行，
/// 不弹「按默认跑」的空配置框。方案里已有步骤仍可从「参数配置」打开编辑。
bool taskSkipsConfigDialog(String type) => type == 'star_maze';

/// 配置弹窗只保留的参数键（用户 2026-11-03 二轮）；null = 不过滤、全显示。
///
/// * 噩梦天树王：只留**次数**；镇妖塔：只留**轮数**（层数不再是参数，2026-11-07
///   取消，自动从「已解锁 ∩ 战力够」的最高层起步、逐局往上爬）；活动 BOSS：**次数 + 挑战噩梦**；
///   藏宝洞：只留**次数**。
///   设置分离的口径（用户 2026-11-03 三轮）：任务弹窗只放简单的「刷什么」，
///   复杂的刷图配置（时长 / 抖动 / 道具消耗）以「刷图设置」为唯一配置界面，
///   两边对话框不复用。
/// * 被滤掉的键运行时由引擎用「刷图设置」启用模板补全
///   （`tasks/task.dart::taskStepParamsWithDefaults`）。
///
/// 活动 BOSS 一族**按 `TaskInfo.sub` 判**（`'活动BOSS'`），不再逐个类型点名：
/// 2026-11-03 新增「挑战GM」时就是漏加类型 → 弹窗又冒出「刷图时间 / 刷图间隔」，
/// 与新刷图设计（执行细节只在刷图设置配）不一致。
/// 用 sub 而不是 `categoryKeyOfTask`：ui/ 只准依赖 `tasks/task.dart` 这个契约
/// （`arch_test.dart::A7`），任务的分类实现留在 tasks/ 里。
Set<String>? _dialogParamAllowlist(TaskInfo info) {
  if (info.sub == '活动BOSS') {
    return const <String>{'times', 'nightmare'};
  }
  return switch (info.type) {
    // 天树王 / 藏宝洞 / 镇妖塔只放「刷什么」；镇妖塔还要保留「出售低战力符魂」
    // （用户 2026-11-11 报开关不见了）与「换几次 / 换满」（与刷图设置同一套）。
    'card_house' => const <String>{
      'opponent',
      'times',
      'exchangeTimes',
      'exchangeFull',
    },
    'sky_tree' => const <String>{'times', 'exchangeTimes', 'exchangeFull'},
    'demon_tower' => const <String>{
      'times',
      'sellLowRunes',
      'exchangeTimes',
      'exchangeFull',
    },
    _ => null,
  };
}

/// **任务侧**配置对话框（日常页右侧加入 / 直接运行 / 方案步骤编辑）。
///
/// 与「刷图设置」对话框已解耦：本入口固定过滤执行细节（`fullParams: false`）、
/// 带「后台继续」开关、副标题默认显示任务说明（可用 [subtitle] 覆盖）。
/// 复杂的执行细节走 [showDungeonSettingsDialog]，两个入口各管各的。
///
/// 初始值规则由调用方显式传入：
/// * 方案步骤：传已保存的 `step.params` / `step.autoContinue`；
/// * 加入 / 直接运行：不传 `current`，使用任务默认值，`autoContinue` 默认打开。
Future<TaskConfigResult?> showTaskConfigDialog(
  BuildContext context, {
  required TaskInfo info,
  ParamDialogMode mode = ParamDialogMode.edit,
  Map<String, Object?> current = const <String, Object?>{},
  DailyContext? ctx,
  String? subtitle,
  Set<String> hiddenKeys = const <String>{},
  PetCollectOps? petCollectOps,
  GardenOps? gardenOps,
  Double11DogOps? double11DogOps,
  Listenable? refresh,
  bool autoContinue = true,
  String? title,
  String? okLabel,
  bool readOnly = false,
  Map<String, Object?> Function(String categoryKey, String levelKey)?
  levelDefaults,
}) async {
  final auto = info.background == TaskBackgroundMode.none
      ? null
      : ValueNotifier<bool>(autoContinue);
  final params = await showParamDialog(
    context,
    info: info,
    mode: mode,
    current: current,
    ctx: ctx,
    // 任务侧保留任务说明作为副标题（可被 subtitle 覆盖）。
    subtitle: subtitle ?? info.description,
    hiddenKeys: hiddenKeys,
    petCollectOps: petCollectOps,
    gardenOps: gardenOps,
    double11DogOps: double11DogOps,
    refresh: refresh,
    autoContinue: auto,
    title: title,
    okLabel: okLabel,
    readOnly: readOnly,
    levelDefaults: levelDefaults,
    fullParams: false,
  );
  if (params == null) return null;
  return TaskConfigResult(
    params: params,
    autoContinue: auto?.value ?? autoContinue,
  );
}

/// **刷图设置侧**配置对话框（「高级 → 刷图设置」每关配置 + 副本档位编辑器）。
///
/// 与任务侧 [showTaskConfigDialog] 已解耦：本入口固定 `fullParams: true`（全量、
/// 高级平铺）、**不渲染副标题**、**没有后台开关**（返回纯参数 map）。
Future<Map<String, Object?>?> showDungeonSettingsDialog(
  BuildContext context, {
  required TaskInfo info,
  ParamDialogMode mode = ParamDialogMode.add,
  Map<String, Object?> current = const <String, Object?>{},
  DailyContext? ctx,
  Set<String> hiddenKeys = const <String>{},
  PetCollectOps? petCollectOps,
  GardenOps? gardenOps,
  Double11DogOps? double11DogOps,
  Listenable? refresh,
  String? title,
  String? okLabel,
  bool readOnly = false,
  Map<String, Object?> Function(String categoryKey, String levelKey)?
  levelDefaults,
}) async {
  return showParamDialog(
    context,
    info: info,
    mode: mode,
    current: current,
    ctx: ctx,
    // 刷图设置外壳不渲染副标题。
    subtitle: '',
    hiddenKeys: hiddenKeys,
    petCollectOps: petCollectOps,
    gardenOps: gardenOps,
    double11DogOps: double11DogOps,
    refresh: refresh,
    // 刷图设置没有后台开关。
    autoContinue: null,
    title: title,
    okLabel: okLabel,
    readOnly: readOnly,
    levelDefaults: levelDefaults,
    fullParams: true,
  );
}

/// **所有任务的配置对话框**（刷图 / 活动 boss / 福禄寿 / 镇妖塔 / 藏宝洞 /
/// 灵宠试炼 / 普通日常共用）。
///
/// 外壳（尺寸 / 标题 / 滚动 / 按钮）与刷图配置弹窗共用 [showTaskParamDialog]；
/// 内容走同一份 [TaskParamForm]。打图类任务额外带 [DungeonConfigSpec]（`ctx` 提供）：
/// 切图/切难度时，可见性、置灰、道具候选和刷图时间默认值都按当前表单值现算。
///
/// [subtitle] 非空时覆盖任务说明（左栏刷图用它显示“关卡摘要”）。
Future<Map<String, Object?>?> showParamDialog(
  BuildContext context, {
  required TaskInfo info,
  Map<String, Object?> current = const <String, Object?>{},
  ParamDialogMode mode = ParamDialogMode.edit,
  DailyContext? ctx,
  String subtitle = '',
  Set<String> hiddenKeys = const <String>{},
  PetCollectOps? petCollectOps,
  GardenOps? gardenOps,
  Double11DogOps? double11DogOps,
  Listenable? refresh,
  ValueNotifier<bool>? autoContinue,
  String? title,
  String? okLabel,
  bool readOnly = false,
  Map<String, Object?> Function(String categoryKey, String levelKey)?
  levelDefaults,

  /// true = 不过滤参数（「刷图设置」用，见 [showTaskConfigDialog] 的同名参数）。
  bool fullParams = false,
}) async {
  final dialogTitle = title ?? '${info.title} · ${mode.titleSuffix}';
  final rawSpec = ctx == null ? null : info.dungeonConfigFor?.call(ctx);
  final dailyCtxForSpec = ctx;
  // 切关卡时联动填的默认值：有模板查询就用模板的（模板是默认值唯一来源），
  // 否则留着任务现算值。
  final spec =
      rawSpec != null && levelDefaults != null && dailyCtxForSpec != null
      ? templateAwareDungeonSpec(
          rawSpec,
          dailyCtxForSpec,
          taskType: info.type,
          defaultsFor: levelDefaults,
        )
      : rawSpec;

  /// 旧方案里的 `10±10` 是历史 bug 默认值，不是用户配置。打开弹窗时直接按
  /// 当前关卡的文档默认档纠正，避免用户再看到/保存这个不合法组合。
  Map<String, Object?> baseCurrent = current;
  if (spec != null &&
      asInt(current['useMagicWeaponCnt'], orElse: -1) == 10 &&
      asInt(current['useMagicWeaponCntJitter'], orElse: -1) == 10) {
    final fixed = spec.combatDefaultsFor?.call(spec.midOf(current));
    if (fixed != null) {
      baseCurrent = <String, Object?>{
        ...current,
        'useMagicWeaponCnt': fixed.magicBase,
        'useMagicWeaponCntJitter': fixed.magicJitter,
      };
    }
  }
  final allow = fullParams ? null : _dialogParamAllowlist(info);
  bool shown(TaskParam p) =>
      !hiddenKeys.contains(p.key) &&
      // 任务弹窗隐藏「怎么跑」的执行细节（刷图设置 fullParams 才显示），避免两边重复。
      (fullParams || !kExecutionDetailKeys.contains(p.key)) &&
      (allow == null || allow.contains(p.key));
  final params = <TaskParam>[
    for (final p in info.params)
      if (shown(p)) p,
  ];
  TaskParam? custom;
  for (final p in params) {
    if (p.kind == TaskParamKind.custom) {
      custom = p;
      break;
    }
  }
  // 「清单列表 + 优先级列表」要两栏并排 → 这个任务的配置弹窗加宽（手机仍按屏宽收窄）。
  final hasOrder = params.any((p) => p.kind == TaskParamKind.order);
  final values = <String, Object?>{
    for (final p in info.params) p.key: baseCurrent[p.key] ?? p.defaultValue,
  };
  final previewRefresh = ValueNotifier<int>(0);
  ChallengePreview? preview;
  final previewSubscriptions = <StreamSubscription<Object?>>[];
  ProviderSubscription<int>? previewMirrorSubscription;
  void Function()? removeRunListener;
  if (!fullParams &&
      !readOnly &&
      const {'arena', 'pet_arena', 'card_house'}.contains(info.type)) {
    void changed() => previewRefresh.value++;
    final accountId = ctx?.accountId;
    final slot = ctx?.slot;
    if (accountId != null && slot is SlotInfo) {
      final container = ProviderScope.containerOf(context, listen: false);
      final runtime = container.read(runtimeProvider);
      final targetPreview = onlineChallengePreview(
        registry: runtime.registry,
        accountId: accountId,
        slot: slot.index,
        type: info.type,
        busy: () => runtime.runs.running || runtime.background.busy,
        changed: changed,
      );
      preview = targetPreview;
      previewMirrorSubscription = container.listen<int>(
        mirrorRevisionProvider,
        (_, _) => targetPreview.recheck(),
      );
      previewSubscriptions.add(
        runtime.registry.events.listen((event) {
          if (event.accountId == accountId) targetPreview.recheck();
        }),
      );
      runtime.runs.trace.addListener(targetPreview.recheck);
      removeRunListener = () =>
          runtime.runs.trace.removeListener(targetPreview.recheck);
    } else {
      preview = ChallengePreview(
        type: info.type,
        send: (_, _) async => null,
        actor: () => null,
        unavailable: () => '请先登录并进入当前存档',
        changed: changed,
      );
    }
    unawaited(preview.select(values['opponent']));
  }
  // 只有一个可见参数的两种「极简弹窗」（用户 2026-11-12）：
  // * 只填次数（噩梦天树王 / 登高采菊 / 斗宠大会）→ 一行 `次数 ? [ 3 ] 次`；
  // * 只有一个开关（灵宠试炼）→ 一行开关。
  // 这两种内容都很短，按老档 280~440 开出来右边全空，专门收窄。
  final shownParams = <TaskParam>[
    for (final p in params)
      if (p.visibleWhen?.call(values) ?? true) p,
  ];
  final timesOnly =
      shownParams.length == 1 && shownParams.first.kind == TaskParamKind.int;
  final singleToggle =
      shownParams.length == 1 &&
      shownParams.first.kind == TaskParamKind.bool &&
      shownParams.first.toggleOnly;
  // 只有一个**带标签的**开关（主线/支线 · 出售进阶材料）→ 比极简开关宽一档，
  // 但用不着 280~400（用户 2026-11-12：主线/支线再窄一点）。
  final singleBool =
      shownParams.length == 1 && shownParams.first.kind == TaskParamKind.bool;

  /// 用户在弹窗里**真改过**的键（打字 / 开关 / 下拉 / 道具表都算）。
  ///
  /// 为什么需要它：`values` 里既有"存过的值"也有"这次的默认值"，光看表单分不出
  /// 哪个是用户的意思。edit 模式保存时**只写这里面的键**（见文件末尾的说明）。
  final touched = <String>{};

  /// 点「确定」时逐项跑 `TaskParam.validator`（用户 2026-10-20：没配优先级 /
  /// 没选幻兽 → 不允许加入方案 / 不允许执行，在点确定那一刻提示）。
  String? validateAll(Map<String, Object?> v) {
    if (preview != null && !preview.readyFor(v['opponent'])) {
      return '请等待对手资料查询成功后再确认';
    }
    for (final p in params) {
      if (!(p.visibleWhen?.call(v) ?? true)) continue;
      final err = p.validator?.call(v);
      if (err != null && err.isNotEmpty) return err;
    }
    // 刷图项：关卡表 / 模式 / 材料都要过一遍次数校验（需求 2：加入方案按每日
    // 上限、本次运行按今日剩余；主线不限和）。
    if (ctx != null && custom?.editor == 'dungeonItem') {
      final item = dungeonItemOf(info.type);
      if (item != null) {
        final err = validateDungeonItemCfg(
          ctx,
          item,
          DungeonItemCfg.fromRaw(v[custom!.key]),
          forRun: mode == ParamDialogMode.run,
        );
        if (err != null) return err;
      }
    }
    return null;
  }

  // 没有任何可填项时**不要弹一个空表单**：给一句「按默认跑」的空状态，
  // 用户点确认仍然拿到空 map（行为不变，只是别对着空气发呆）。
  //
  // 后台开关（`autoContinue`）现在在**按钮栏左侧**，不再占正文 —— 只有它的任务
  // 正文可以是空的，弹窗就剩「标题 + 一行开关 + 两个按钮」。
  final auto = autoContinue;
  final footerSwitch = auto == null
      ? null
      : _AutoContinueTile(auto, mode: info.background);
  if (params.isEmpty) {
    return showTaskParamDialog(
      context,
      title: dialogTitle,
      subtitle: subtitle,
      okLabel: okLabel ?? mode.okLabel,
      // edit：原样返回已存值（这个弹窗没有可填项，不该顺手补默认值）。
      initial: mode == ParamDialogMode.edit
          ? <String, Object?>{...baseCurrent}
          : values,
      cancellable: true,
      validate: null,
      footerLeading: footerSwitch,
      readOnly: readOnly,
      // 只有一行空状态 + 可选的后台开关，不需要大弹窗。
      minWidth: 260,
      maxWidth: 320,
      dense: true,
      body: (_, _, _) =>
          auto == null ? const EmptyParamsHint() : const SizedBox.shrink(),
    );
  }

  final isCustom = custom != null;
  // 灵宠采集是「三个采集位并排」的紧凑编辑器，不用洗练那种 680~860 的大弹窗。
  final editorKey = custom?.editor ?? '';
  final compactCustom =
      editorKey == 'petCollect' ||
      // 神汪卡操作面板：3 列卡片格子 + 两个顶部按钮，560 够用。
      editorKey == 'double11Dog';
  // 药园是「2×2 四宫格」，两列并排即可，用不着 760 那种一排四个的宽度
  // （760 下每格 350+，一个下拉框铺满半屏、四框里全是空白 —— 用户 2026-10-27 嫌丑）。
  final wideCustom = editorKey == 'garden';
  // 背包出售是「左候选 + 右清单」两段，必须用宽弹窗。
  final listCustom = editorKey == 'bagSell';
  // 消耗品使用也是两段，但只有「道具 / 数量」两列，用不着 860 那么宽
  // （用户 2026-11-11：左右两个表格太宽）。
  final consumableCustom = editorKey == 'consumableUse';
  // 幻兽试炼：左右两块（投喂 / 出战），收窄到 460~580。
  final fairyCustom = editorKey == 'fairyTrial';
  // 藏宝洞商店是「勾选 + 名称 + 消耗 + 剩余」四列紧凑表，宽度收窄（不再 560~700）。
  final treasureShopCustom = editorKey == 'treasureShop';
  // 法宝操作只有一列勾选，**宽度交给内容自己决定**（用户 2026-11-04 嫌 860 太宽）。
  final adaptiveCustom = editorKey == 'magicWeaponOps';
  // 养成类（2026-11-07）：只剩炼丹炉合成一个专用面板；
  // 2026-11-07 三轮改版（用户拍板）：宽度减半（280~310），配方行两行紧凑布局。
  // 2026-11-07 晚四轮：用户嫌 280 窄到把「高换低」开关挤到下一行 → 放宽到 340~380。
  final growCustom = editorKey.startsWith('grow');
  // 宝石镶嵌：模式下拉 + 12 行勾选，宽度取养成面板那一档再放宽一点。
  final gemInlayCustom = editorKey == 'gemInlay';
  // 列表单选（称号 / 法宝 / 翅膀，2026-11-07）：一行一个名字。
  // 法宝 2026-11-07 晚：小标只剩「已拥有/未拥有」→ 宽度减半（170~240）。
  final magicPickerCustom = editorKey == 'magicPicker';
  // 翅膀（2026-11-08）：小标同样只有「已拥有/未拥有」，一行一个名字 —— 与法宝
  // 同一档宽度。用户嫌原来的 340~480 太宽（右侧一大片空白），要求整体缩窄一半。
  final wingPickerCustom = editorKey == 'wingPicker';
  final titlePickerCustom = editorKey == 'titlePicker';
  // 刷图项的关卡表：**弹窗宽 = 表格内容宽**（紧凑，用户 2026-11-03 三轮嫌
  // 720~880 的大弹窗右侧全是空白）。
  final itemInfo = editorKey == 'dungeonItem' ? dungeonItemOf(info.type) : null;
  final itemWidth = itemInfo != null && ctx != null
      ? dungeonItemDialogWidth(ctx, itemInfo)
      : 420.0;
  final itemEditor = editorKey == 'dungeonItem';
  // 精英日常的接取清单是「一列勾选 + 一句名额事实」，条目只有四五个字的关卡名，
  // 340~400 就够（2026-10-30 用户两次嫌宽：680 → 460/560 → 这里再收）。
  final narrowCustom = editorKey == 'eliteDaily';
  final dailyCtx = ctx;
  // 灵宠采集没有灵宠时正文只有一句空态，620 会空一大片 → 收到 340。
  final petCollectEmpty =
      editorKey == 'petCollect' &&
      dailyCtx != null &&
      petCollectPets(dailyCtx.rawInfo).isEmpty;
  // **打图类简单弹窗**（藏宝洞 / 镇妖塔 / 噩梦天树王 / 竞技场 / 斗宠 / 活动BOSS）：
  // 有 DungeonConfigSpec、没有专用编辑器、可见参数 ≤3 → 用紧凑单列形态
  // （用户 2026-11-09：现在界面过于空旷）。
  final simpleDungeonTask =
      spec != null && custom == null && !hasOrder && params.length <= 3;
  // 活动 BOSS（次数 + 挑战噩梦）排成**一行**：左边次数、右边噩梦
  // （用户 2026-11-12：两行太松散，一行放完且两半均匀）。
  final activityBoss = info.sub == '活动BOSS';
  // 弹窗宽度：每个专用编辑器一档（宽度依据见上面各条的注释）。
  //
  // 灵宠采集：三个位并排，每个位标题要写「采集位1·采集9个·剩余720分钟」，
  // 560 会把最后一段挤成省略号，固定用 620 的紧凑宽。
  //
  // 拆成局部变量而不是塞进 `showTaskParamDialog(...)` 的参数里：每加一档就要
  // 多一层括号，改一次错一次（2026-11-08 加翅膀档时就漏了一个 `)`）。
  final double dialogMinWidth = isCustom
      ? (itemEditor
            ? itemWidth
            : listCustom
            ? 510
            : consumableCustom
            ? 520
            : fairyCustom
            ? 460
            : adaptiveCustom
            ? 320
            : treasureShopCustom
            ? 320
            : growCustom
            ? 340
            : gemInlayCustom
            ? 300
            : (magicPickerCustom || wingPickerCustom)
            ? 170
            : titlePickerCustom
            ? 230
            : wideCustom
            ? 600
            : narrowCustom
            ? 300
            : petCollectEmpty
            ? 340
            : compactCustom
            ? 620
            : 680)
      : (hasOrder
            ? 400
            : timesOnly
            ? 236
            : singleToggle
            ? 200
            : singleBool
            ? 240
            : (simpleDungeonTask ? 280 : (spec == null ? 280 : 320)));
  final double dialogMaxWidth = isCustom
      ? (itemEditor
            ? itemWidth
            : listCustom
            ? 580
            : consumableCustom
            ? 640
            : fairyCustom
            ? 580
            : adaptiveCustom
            ? 520
            : treasureShopCustom
            ? 360
            : growCustom
            ? 380
            : gemInlayCustom
            ? 360
            : (magicPickerCustom || wingPickerCustom)
            ? 240
            : titlePickerCustom
            ? 320
            : wideCustom
            ? 660
            : narrowCustom
            ? 340
            : petCollectEmpty
            ? 380
            : compactCustom
            ? 620
            : 860)
      : (hasOrder
            ? 480
            : timesOnly
            ? 260
            : singleToggle
            ? 240
            : singleBool
            ? 280
            : (simpleDungeonTask
                  ? (activityBoss ? 340 : 360)
                  : (spec == null ? 400 : 440)));
  Map<String, Object?>? r;
  try {
    r = await showTaskParamDialog(
      context,
      title: dialogTitle,
      subtitle: subtitle,
      okLabel: okLabel ?? mode.okLabel,
      initial: values,
      // 打图类的左侧 label 列按最长标签自适应，弹窗也随内容收窄（比原来的 480~560 窄）。
      minWidth: dialogMinWidth,
      maxWidth: dialogMaxWidth,
      // 法宝操作按内容自适应宽度；其余复杂编辑器固定宽度（它们内部是多栏布局）。
      useIntrinsicWidth: !hasOrder && (!isCustom || adaptiveCustom),
      bodyScrollable: !isCustom,
      validate: validateAll,
      refresh: previewRefresh,
      canSubmit: (v) => preview?.readyFor(v['opponent']) ?? true,
      // 后台开关统一在底部按钮栏（药园也一样，用户 2026-11-12）。
      footerLeading: footerSwitch,
      readOnly: readOnly,
      // 极简弹窗（只有次数 / 只有一个开关）用紧凑行高。
      dense: simpleDungeonTask || timesOnly || singleBool,
      body: (c, values, setD) {
        final cp = custom;
        Widget content;
        if (cp != null) {
          if (dailyCtx == null) {
            return const EmptyState(
              message: '先进入存档再配置',
              icon: Icons.info_outline,
            );
          }
          final raw = values[cp.key];
          // 已经是对的类型就**原样传**（`cast` 会造一个新视图）：编辑器靠
          // 「这份就是我刚发出去的」来判断要不要重读配置表，换成视图就会每帧重读。
          final config = raw is Map<String, Object?>
              ? raw
              : raw is Map
              ? raw.cast<String, Object?>()
              : const <String, Object?>{};
          void onChanged(Map<String, Object?> cfg) {
            values[cp.key] = cfg;
            touched.add(cp.key); // 专用编辑器（洗练 / 灵宠采集）改过也算
            setD(() {});
          }

          // 每个洗练玩法自己的配置界面：`TaskParam.editor` 是任务文件里声明的类型，
          // 认不出（含旧的 `featherWash`）一律回落到羽毛编辑器。
          content = switch (cp.editor) {
            'runeWash' => RuneWashEditor(
              ctx: dailyCtx,
              config: config,
              onChanged: onChanged,
            ),
            'magicWeaponWash' => MagicWeaponWashEditor(
              ctx: dailyCtx,
              config: config,
              onChanged: onChanged,
            ),
            'formationWash' => FormationWashEditor(
              ctx: dailyCtx,
              config: config,
              onChanged: onChanged,
            ),
            'petCollect' => PetCollectEditor(
              ctx: dailyCtx,
              config: config,
              onChanged: onChanged,
              ops: petCollectOps,
              refresh: refresh,
            ),
            'garden' => GardenEditor(
              ctx: dailyCtx,
              config: config,
              onChanged: onChanged,
              ops: gardenOps,
              refresh: refresh,
              // 后台开关在底部按钮栏；这里只传状态给它（仅收菜要跟它互斥）。
              background: auto,
            ),
            'fairyTrial' => FairyTrialEditor(
              ctx: dailyCtx,
              config: config,
              onChanged: onChanged,
            ),
            'eliteDaily' => EliteDailyEditor(
              ctx: dailyCtx,
              config: config,
              onChanged: onChanged,
            ),
            'bagSell' => BagSellEditor(
              ctx: dailyCtx,
              config: config,
              onChanged: onChanged,
            ),
            'consumableUse' => ConsumableUseEditor(
              ctx: dailyCtx,
              config: config,
              onChanged: onChanged,
            ),
            'magicWeaponOps' => MagicWeaponOpsEditor(
              ctx: dailyCtx,
              config: config,
              onChanged: onChanged,
            ),
            // 养成族（2026-11-07 二次拆分）：一步一条，参数都是普通表单项，
            // 只剩「炼丹炉 · 合成」还需要专用面板（配方清单）。
            'growStove' => StoveComposeEditor(
              ctx: dailyCtx,
              config: config,
              onChanged: onChanged,
            ),
            'gemInlay' => GemInlayEditor(
              ctx: dailyCtx,
              config: config,
              onChanged: onChanged,
            ),
            // 神汪卡：纯运行态操作面板（点按钮立刻发包，不落配置；2026-11-11）。
            'double11Dog' => Double11DogEditor(
              ctx: dailyCtx,
              ops: double11DogOps,
              refresh: refresh,
            ),
            // 列表单选（2026-11-07 称号 / 法宝对话框改版）：
            // 「本次运行」列现在能操作的，「加入方案」列全集。
            'titlePicker' => TitlePickerEditor(
              ctx: dailyCtx,
              config: config,
              onChanged: onChanged,
              forRun: mode == ParamDialogMode.run,
            ),
            'magicPicker' => MagicPickerEditor(
              ctx: dailyCtx,
              config: config,
              onChanged: onChanged,
              forRun: mode == ParamDialogMode.run,
              kind: switch (info.type) {
                'magic_compose' => MagicPickerKind.compose,
                'magic_wear' => MagicPickerKind.wear,
                _ => MagicPickerKind.levelup,
              },
            ),
            // 翅膀（2026-11-07 晚）：单选一只翅膀；run 列能操作的，加入列全集。
            'wingPicker' => WingPickerEditor(
              ctx: dailyCtx,
              config: config,
              onChanged: onChanged,
              forRun: mode == ParamDialogMode.run,
              kind: switch (info.type) {
                'wing_unlock' => WingPickerKind.unlock,
                'wing_advance' => WingPickerKind.advance,
                'wing_feather_inlay' => WingPickerKind.inlay,
                _ => WingPickerKind.wear,
              },
            ),
            'treasureShop' => TreasureShopEditor(
              ctx: dailyCtx,
              config: config,
              onChanged: onChanged,
            ),
            // 刷图项（2026-11-03）：模式 + 关卡表 + 材料处理。
            // 「本次运行」按今日剩余收口，加入 / 编辑按每日上限（需求 2）。
            'dungeonItem' when dungeonItemOf(info.type) != null =>
              DungeonItemEditor(
                ctx: dailyCtx,
                item: dungeonItemOf(info.type)!,
                config: config,
                onChanged: onChanged,
                forRun: mode == ParamDialogMode.run,
              ),
            _ => FeatherWashEditor(
              ctx: dailyCtx,
              config: config,
              onChanged: onChanged,
            ),
          };
          // 专用编辑器内部控件不归 TaskParamForm 管 —— 只读时整块不接收点击。
          if (readOnly) {
            content = AbsorbPointer(
              child: Opacity(opacity: 0.62, child: content),
            );
          }
        } else {
          content = _TaskConfigBody(
            params: params,
            values: values,
            spec: spec,
            onCommit: () {
              final targetPreview = preview;
              if (targetPreview != null &&
                  targetPreview.mode != values['opponent']) {
                unawaited(targetPreview.select(values['opponent']));
              }
              setD(() {});
            },
            onTouched: touched.add,
            readOnly: readOnly,
            // 刷图设置里不做「高级」折叠（用户 2026-11-03 五轮）：直接平铺展示。
            advancedInline: fullParams,
            dense: simpleDungeonTask,
            // 任务侧（非刷图设置）一律单列：参数不多，双列会把弹窗撑到 460 宽
            // （用户 2026-11-11：成长之路 / 秋枫盛典等都太宽）。极简弹窗（只有次数 /
            // 只有一个开关）更必须单列 —— 半格放不下「label + 问号 + 输入框」。
            // 活动 BOSS 例外：两项并排一行（见上面的 `activityBoss`）。
            singleColumn:
                (simpleDungeonTask ||
                    timesOnly ||
                    singleBool ||
                    singleToggle) &&
                !activityBoss,
            singleRow: activityBoss,
          );
        }
        final targetPreview = preview;
        if (targetPreview == null || targetPreview.message.isEmpty)
          return content;
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            content,
            const SizedBox(height: Gaps.sm),
            Text(
              targetPreview.message,
              key: const ValueKey('challenge-target-preview'),
              style: const TextStyle(fontSize: Zm5Text.caption),
            ),
          ],
        );
      },
    );
  } finally {
    preview?.dispose();
    previewMirrorSubscription?.close();
    removeRunListener?.call();
    for (final subscription in previewSubscriptions) {
      unawaited(subscription.cancel());
    }
    previewRefresh.dispose();
  }
  if (r == null) return null;
  // 即使旧方案/用户手填把 10±10 带进来，也按文档默认档纠正后再返回；
  // 这是“不是可配置的合法组合”的最终闸门（运行时还会再兜一次）。
  var result = r;
  if (spec != null &&
      asInt(r['useMagicWeaponCnt'], orElse: -1) == 10 &&
      asInt(r['useMagicWeaponCntJitter'], orElse: -1) == 10) {
    final fixed = spec.combatDefaultsFor?.call(spec.midOf(r));
    if (fixed != null) {
      result = <String, Object?>{
        ...r,
        'useMagicWeaponCnt': fixed.magicBase,
        'useMagicWeaponCntJitter': fixed.magicJitter,
      };
    }
  }
  // **保存 = 在已存值上改**（用户 2026-10-25 报的 bug：设置好之后重新打开，内容会变）。
  //
  // 老写法按当前表单"重建"整份参数：只写此刻可见的键、缺值一律用默认值补 ——
  // 于是"上次因为不可见没存进去的键"、"老方案里本来没有的键"，一次 打开→保存 就被
  // 固化成**当时的**默认值（`times` = 今日剩余、`layer` = 当前能打的层、`clearSec` =
  // 该关三星 80%…这些默认值本身会变）→ 重开就看到内容变了。
  //
  // 现在的口径：
  // * **edit**（方案里已有这一步）→ 以 `current` 为底，**只覆盖用户真改过的键**；
  //   不可见的键原样保留（它们只是这一刻用不上，不代表用户不要了）。
  // * **add / run**（新加一步 / 只跑一次，`current` 为空）→ 仍按表单写一份完整参数，
  //   否则"加入方案"会存进一份空配置。
  // **纯运行态参数永不落盘**（如神汪卡操作面板）：方案里存了旧值也顺手清掉。
  final transientKeys = <String>{
    for (final p in info.params)
      if (p.transient) p.key,
  };
  if (mode == ParamDialogMode.edit) {
    final out = <String, Object?>{...baseCurrent};
    for (final k in touched) {
      if (result.containsKey(k) && !transientKeys.contains(k)) {
        out[k] = result[k];
      }
    }
    out.removeWhere((k, _) => transientKeys.contains(k));
    // 被收起的键（如左栏刷图的 `mid`）原样带回，不能因为“不显示”把关卡弄丢。
    for (final k in hiddenKeys) {
      if (result.containsKey(k)) out[k] = result[k];
    }
    // 如果这次结果被归一化（旧 10±10），即使 touched 没包含这两个键也要写回。
    for (final k in const <String>[
      'useMagicWeaponCnt',
      'useMagicWeaponCntJitter',
    ]) {
      if (result[k] != baseCurrent[k]) out[k] = result[k];
    }
    return out;
  }
  final out = <String, Object?>{
    // 用户真改过的键即使「此刻不显示」也要存（如兑换行里的「换满」：
    // 它没有自己的行，只能由兑换行的开关写值）。
    for (final p in info.params)
      if (!p.transient &&
          ((shown(p) && (p.visibleWhen?.call(result) ?? true)) ||
              touched.contains(p.key)))
        p.key: result[p.key] ?? p.defaultValue,
  };
  for (final k in hiddenKeys) {
    if (result.containsKey(k)) out[k] = result[k];
  }
  return out;
}

/// 「候领 / 循环」开关：只影响跑完后的后台继续。
///
/// 形态：**按钮栏左侧的一枚窄开关 + 一行小字**（用户 2026-10-27：「后台按钮太大了，
/// 放到取消左边，一个窄的开关+文案即可」）。原来用 `SwitchListTile` 占满整行、
/// 40 多像素高，还要额外吃正文的版面。
class _AutoContinueTile extends StatelessWidget {
  const _AutoContinueTile(this.notifier, {required this.mode});

  final ValueNotifier<bool> notifier;
  final TaskBackgroundMode mode;

  @override
  Widget build(BuildContext context) {
    // 文案统一为「后台」（用户 2026-11-12）；候领 / 循环的差别放进提示。
    final tip = switch (mode) {
      TaskBackgroundMode.waitClaim => '跑完后在后台等候领取，直到领完本任务',
      TaskBackgroundMode.cycle => '跑完后在后台循环领取，直到本任务做完',
      TaskBackgroundMode.none => '跑完后在后台继续，直到本任务做完',
    };
    return ValueListenableBuilder<bool>(
      valueListenable: notifier,
      builder: (context, value, _) => Zm5SlimToggle(
        switchKey: const ValueKey<String>('auto-continue'),
        value: value,
        label: '后台',
        tooltip: tip,
        onChanged: () => notifier.value = !value,
        padHorizontal: 10,
      ),
    );
  }
}

/// 对话框里的表单状态：持草稿、按普通/高级分区渲染。
///
/// 草稿由 [DungeonConfigDraft] 管；本控件只把值变化转给外壳（`onCommit`）。
class _TaskConfigBody extends StatefulWidget {
  const _TaskConfigBody({
    required this.params,
    required this.values,
    required this.spec,
    required this.onCommit,
    required this.onTouched,
    this.readOnly = false,

    /// true = 「高级」不分折叠，直接平铺（刷图设置页的完整 schema 用）。
    this.advancedInline = false,

    /// 紧凑形态：行高与上下留白收一档（打图类简单弹窗用）。
    this.dense = false,

    /// true = 强制单列（参数很少时不再空半列）。
    this.singleColumn = false,

    /// true = 所有参数并排一行（活动 BOSS：左边次数、右边挑战噩梦）。
    this.singleRow = false,
  });

  final List<TaskParam> params;
  final Map<String, Object?> values;
  final DungeonConfigSpec? spec;
  final VoidCallback onCommit;

  /// 只读查看：每格置灰不可改，但「高级」折叠仍能展开。
  final bool readOnly;

  /// true = 「高级」不分折叠，直接平铺。
  final bool advancedInline;

  /// 紧凑形态（行高 / 留白收一档）。
  final bool dense;

  /// true = 强制单列（参数少时不留半列空白）。
  final bool singleColumn;

  /// true = 所有参数并排一行、各占一半（活动 BOSS 用）。
  final bool singleRow;

  /// 用户改动了某个键（edit 模式保存时只写这些键，见 [showParamDialog] 末尾）。
  final ValueChanged<String> onTouched;

  @override
  State<_TaskConfigBody> createState() => _TaskConfigBodyState();
}

class _TaskConfigBodyState extends State<_TaskConfigBody> {
  late final DungeonConfigDraft _draft = DungeonConfigDraft(
    params: widget.params,
    values: widget.values,
    spec: widget.spec,
  );

  /// 写一个值并记一笔"用户改过"。
  ///
  /// 选择关卡 / 活动难度时，[DungeonConfigDraft] 会顺带刷新刷图时间、法宝次数等
  /// 联动默认值；这些**联动值也算这次保存的结果**，否则 edit 模式只保存选择键，
  /// 重开时会出现「关卡是新的、刷图时间还是旧的」。
  void _changed(String key, Object? value) {
    final spec = widget.spec;
    final before = spec == null
        ? null
        : <String, Object?>{for (final k in spec.syncKeys) k: _draft.values[k]};
    _draft.setValue(key, value);
    widget.onTouched(key);
    if (spec == null || key != spec.selectionKey || before == null) return;
    for (final k in spec.syncKeys) {
      if (_draft.values[k] != before[k]) widget.onTouched(k);
    }
  }

  @override
  Widget build(BuildContext context) {
    final visible = _draft.visibleParams;
    final ordinary = <TaskParam>[
      for (final p in visible)
        if (!p.advanced) p,
    ];
    final advanced = <TaskParam>[
      for (final p in visible)
        if (p.advanced) p,
    ];
    // 普通区 / 高级区共用同一个 label 宽（按全部可见参数算），两区才对得齐。
    final lw = paramLabelWidthOf(context, visible, widget.values);
    // 只有一个参数时不排定宽 label 列：问号要**贴着标签**（用户 2026-11-12，
    // 只填次数的弹窗）；定宽列会在「次数」和「?」之间撑出一段空白。
    final fixedLabel = widget.spec != null && visible.length > 1;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        TaskParamForm(
          params: ordinary,
          values: widget.values,
          onChanged: _changed,
          onCommit: widget.onCommit,
          fixedLabel: fixedLabel,
          labelWidth: lw,
          readOnly: widget.readOnly,
          dense: widget.dense,
          singleColumn: widget.singleColumn,
          singleRow: widget.singleRow,
        ),
        if (advanced.isNotEmpty && !widget.advancedInline) ...<Widget>[
          const SizedBox(height: Gaps.sm),
          TaskAdvancedSection(
            children: <Widget>[
              TaskParamForm(
                params: advanced,
                values: widget.values,
                onChanged: _changed,
                onCommit: widget.onCommit,
                fixedLabel: fixedLabel,
                labelWidth: lw,
                readOnly: widget.readOnly,
                dense: widget.dense,
                singleColumn: widget.singleColumn,
              ),
            ],
          ),
        ],
        if (advanced.isNotEmpty && widget.advancedInline) ...<Widget>[
          const SizedBox(height: Gaps.sm),
          TaskParamForm(
            params: advanced,
            values: widget.values,
            onChanged: _changed,
            onCommit: widget.onCommit,
            fixedLabel: fixedLabel,
            labelWidth: lw,
            readOnly: widget.readOnly,
            dense: widget.dense,
            singleColumn: widget.singleColumn,
          ),
        ],
      ],
    );
  }
}
