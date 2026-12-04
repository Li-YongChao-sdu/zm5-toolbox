import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../domain/run.dart' show RunButtonFace, RunControl;
import '../../../services/dungeon_catalog.dart';
import '../../../tasks/task.dart';
import '../../state/dungeon_editor_controller.dart';
import '../../theme.dart';
import '../../tokens.dart';
import '../../window_size.dart';
import '../dialogs/param_dialog.dart';
import '../empty_state.dart';
import '../search_entry.dart';
import '../section_header.dart';
import '../zm5_icon_button.dart';

part 'actions.dart';
part 'table.dart';
part 'tiers.dart';

/// 刷图编辑器要提交的动作（宿主决定显示哪几个按钮）。
enum DungeonEditorSubmit {
  /// 加入方案（新加一步）。
  add,

  /// 只跑这一次，不落盘。
  run,

  /// 只配置（默认值模板页用）：行内只有一枚「配置」按钮，写回模板该关卡档。
  configure,
}

/// **刷图编辑器**：档位 tabs + 关卡表 + 行内「+/▶」。
///
/// 结构（自上而下）：
///   ① 档位 tabs（普通/精英/噩梦/神兽森林/…；新玩法档也是 tab，见 `tasks/dungeon_modes.dart`）
///      —— 两侧常驻**左右翻页箭头**，到头置灰，窄栏也不丢档位
///   ② 关卡表格（按关区加淡分隔；表头**高度固定**，右侧 🔍 就地展开搜索、**只搜当前档位**；
///      档位里有「有星级概念」的关时多一列「星级」）
///   ③ 每行行尾的「+（加入方案）/ ▶（本次运行）」—— 点它**弹配置对话框**
///
/// **默认值的口径（2026-10-25 重构，用户拍板）**：
/// * 「加入方案 / 立即执行」的配置框 **永远从默认值起**：
///   该关卡的 `DungeonLevelDefaults`（时间 / 抖动 / 生命 / 战绩）+ 次数
///   （`dungeonTimesDefault`，按今天剩余免费次数）；
/// * **不记住**上一次填了什么 —— 以前把表单值写回常驻状态，于是"这一次选的"
///   会变成"以后所有刷图的默认"，这是 bug 不是特性；
/// * 编辑**已有**步骤（左栏「参数配置」）不走这个组件，那里传的是落盘值。
///
/// **扫荡开启时**，只保留「刷图次数」「刷图间隔」「扫荡」三个控件可用
/// （由任务 schema 的 `enabledWhen` 表达，弹窗里生效）。
///
/// **数据 + 行为**在 [DungeonEditorController]（只剩"看哪一档、选哪一关"）；
/// 本组件保留纯界面状态（档位横排滚动位置、搜索展开态与关键词）。
/// 渲染按职责拆到 `tiers / table / actions` 分片（同库 `extension`）。
class DungeonRunEditor extends ConsumerStatefulWidget {
  const DungeonRunEditor({
    super.key,
    required this.catalog,
    required this.submitKinds,
    required this.onSubmit,
    required this.configFor,
    this.currentFor,
    this.readOnly = false,
    this.selectedLevelId = 0,
    this.compact = false,
    this.showTierStrip = true,
    this.showStatusColumn = true,
    this.tierIndex,
    this.tierTasks = const <DailyTaskInfo>[],
    this.taskEngine,
    this.taskCtx,
    this.onTaskAdd,
    this.onTaskRun,
    this.onTaskConfigure,
    this.control = RunControl.idle,
    this.onStop,
  });

  /// 分层目录（档位 ▸ 大地图 ▸ 关区 ▸ 关卡行）。
  final DungeonCatalog catalog;

  /// 显示哪些动作按钮（一般 = add + run）。
  final List<DungeonEditorSubmit> submitKinds;

  /// 提交回调：`values` 已经是**完整一份参数**（弹窗按默认值起、用户改了什么就是什么）。
  final void Function(Map<String, Object?> values, DungeonEditorSubmit kind)
  onSubmit;

  /// 点行内 +/▶ 时，按**这一关**给出「任务 schema + 上下文」。
  ///
  /// 为什么按 mid 现取：参数清单的默认值（时间 / 抖动 / 战绩 / 次数）都**跟着关卡走**
  /// （`dungeonRunParams` 读 `ctx.stepParams['mid']`）。宿主传 `{'mid': mid}` 建一个
  /// 只有关卡、没有历史值的上下文 —— 弹窗因此永远从这一关的默认值开始。
  final ({TaskInfo info, DailyContext? ctx}) Function(int mid) configFor;

  /// **这一关当前已存的值**（`configure` 形态用：模板页要显示模板里存的 / 内置的默认值）。
  ///
  /// 返回 null = 照 [configFor] 的 schema 默认值起（日常页不需要它）。
  final Map<String, Object?>? Function(int mid)? currentFor;

  /// **只读**（内置模板「稳如老狗」）：参数弹窗控件全禁用、只有「关闭」。
  final bool readOnly;

  /// 初始选中的关卡（0 = 自动选第一个可刷的）。
  final int selectedLevelId;

  /// **紧凑形态**：塞进「参数配置」小对话框时用 —— 关卡行、关卡表头行、档位横排
  /// 都更矮，字号与留白也收一档。
  final bool compact;

  /// **是否在组件内部画档位条**。日常页右侧把档位条**外置成二级小片选择器**，
  /// 那里传 false、并通过 [tierIndex] 受控切换档位。
  final bool showTierStrip;

  /// **是否显示「状态」列**（可刷 / 不可刷原因）。默认值模板页传 false：
  /// 那里只是配置默认参数，没有「今天还能刷几次」这回事（用户 2026-10-29）。
  final bool showStatusColumn;

  /// **外部受控的档位下标**（配合 [showTierStrip] = false 用）。
  final int? tierIndex;

  /// **挂在该档位下的独立任务**（如「天树王」档的噩梦天树王）。
  final List<DailyTaskInfo> tierTasks;

  /// 对 [tierTasks] 逐个 `evaluate` 出状态文案的引擎 + 上下文（宿主传入）。
  final ExecutabilityEngineBase? taskEngine;
  final DailyContext? taskCtx;

  /// 任务行的行内「+（加入方案）/ ▶（本次运行）」回调（宿主绑 `onAdd` / `onRun`，
  /// 它们自带参数弹窗与轻提示）。null = 对应按钮置灰。
  final void Function(DailyTaskInfo)? onTaskAdd;
  final void Function(DailyTaskInfo)? onTaskRun;

  /// 任务行的「配置」回调（默认值模板页的只配置形态用；null = 按钮置灰）。
  final void Function(DailyTaskInfo)? onTaskConfigure;

  /// 「执行按钮此刻该长什么样」（`RunService.control`；四态的唯一来源）。
  ///
  /// 由宿主（日常页右栏）传进来：编辑器本身**不读运行时**（模板页 / 单测里没有它）。
  final RunControl control;

  /// 停止本次执行（行内 ▶ 变 ⏹ 时点它）；null = 不显示停止（只读形态 / 单测）。
  final VoidCallback? onStop;

  @override
  ConsumerState<DungeonRunEditor> createState() => _DungeonRunEditorState();
}

class _DungeonRunEditorState extends ConsumerState<DungeonRunEditor> {
  /// 控制器的构造输入 —— 在 `initState` 里建**一次**，作为 family key 保持稳定
  /// （父级重建不会换 key 把控制器 / 状态重置）。
  late final DungeonEditorConfig _editorConfig;

  // --------------------------------------------------- 纯界面状态（留在 widget）
  //
  // 按 P3：档位横排的滚动位置、搜索框展开态与关键词都要 `State` 生命周期 ——
  // 不抽进控制器。

  /// 搜索框展开态（`SearchEntry.open` 由它驱动）。
  bool _searching = false;
  final TextEditingController _search = TextEditingController();

  /// 档位横排的滚动位置（左右箭头要靠它判断「到头没」，见 [_canScrollTiers]）。
  final ScrollController _tierScroll = ScrollController();

  @override
  void initState() {
    super.initState();
    _editorConfig = DungeonEditorConfig(
      catalog: widget.catalog,
      selectedLevelId: widget.selectedLevelId,
      initialTierIndex: widget.tierIndex,
    );
  }

  @override
  void didUpdateWidget(DungeonRunEditor old) {
    super.didUpdateWidget(old);
    // 目录换了（存档 / 配置表更新）→ 只换目录，**不动选中的关卡**。
    // （不持有任何表单值，所以没有"要把外部参数吸收进表单"这回事。）
    if (!identical(old.catalog, widget.catalog)) {
      _c.updateCatalog(widget.catalog);
    }
    // 外部受控档位（日常页右侧的二级小片选择器）变了 → 控制器跟着切档。
    final ext = widget.tierIndex;
    if (ext != null && ext != old.tierIndex) _c.selectTier(ext);
  }

  @override
  void dispose() {
    _tierScroll.dispose();
    _search.dispose();
    super.dispose();
  }

  /// 控制器（改数据 / 行为都经它）。`ref.read` 取 notifier：值稳定，build 内外都能用。
  DungeonEditorController get _c =>
      ref.read(dungeonEditorControllerProvider(_editorConfig).notifier);

  /// 控制器状态（build 期读 —— `ref.watch` 驱动重建）。
  DungeonEditorState get _s =>
      ref.watch(dungeonEditorControllerProvider(_editorConfig));

  // ------------------------------------------------------- 紧凑形态的几何
  //
  // 对话框形态（`Density.dungeonEditorDialog` = 620×460）里空间小，字号 / 行高 /
  // 留白**整体收一档**，而右侧「刷图」tab 铺满时（compact = false）保持原样。
  // 收一档而不是收两档：再多表格里就只看得到三行了。

  /// 档位横排 + 关卡表头那一行的高度。
  double get _tabRowH => widget.compact ? Rows.tab - 2 : Rows.tabRow;

  /// 关卡行的上下留白。
  double get _rowPadY => widget.compact ? 1.0 : 5.0;

  /// 关卡名字号。
  double get _nameFont => widget.compact ? 12.0 : 12.5;

  /// 其余格子里（星级 / 状态 / 表头）的字号。
  double get _cellFont => widget.compact ? 11.5 : 12.0;

  /// 档位片上的字号。
  double get _tierFont => widget.compact ? 12.0 : 12.5;

  /// 档位片上下留白（配合更矮的 [_tabRowH]）。
  EdgeInsets get _tierPad => widget.compact
      ? const EdgeInsets.fromLTRB(8, 1, 8, 1)
      : const EdgeInsets.fromLTRB(8, 2, 8, 2);

  // ------------------------------------------------------- 纯界面动作（State 方法）
  //
  // 这些只碰纯界面状态 —— **分片里的 `extension` 不直接调 `setState`**（`setState` 是
  // `State` 的 `@protected` 成员，扩展调它会触发 `invalid_use_of_protected_member`），
  // 一律经下面这几个 `State` 方法转一手。

  /// 换档位：控制器换档 + 收掉搜索（见 [_searchResults] 的说明）。
  void _onTierPick(int i) {
    _c.selectTier(i);
    _clearSearch();
  }

  /// 选一关：控制器记 mid / 切档 / 换默认时间，界面收掉搜索。
  void _pick(DungeonLevelRow r) {
    _c.selectLevel(r);
    _clearSearch();
  }

  void _clearSearch() {
    setState(() {
      _searching = false;
      _search.clear();
    });
  }

  /// 搜索框展开 / 收起（`SearchEntry.open`）。
  void _setSearching(bool v) => setState(() => _searching = v);

  /// 关键词变了 → 重算结果（就地过滤）。
  void _refreshSearch() => setState(() {});

  /// 滚动范围 / 视口变了（首帧布局、窗口改宽）→ 重画两个翻页箭头的可用状态。
  void _refreshTierArrows() {
    if (mounted) setState(() {});
  }

  /// 搜索命中**只限当前档位**。
  ///
  /// 以前是全局搜（跨档位/跨大地图），于是搜出来的行可能根本不在当前 tab 里，
  /// 点它还会顺手把档位切走 —— 用户看到的是「搜出来一个别的档的关卡」，歧义很大。
  /// 现在只过滤当前 tab；换 tab 时搜索词一并清掉（见 [_onTierPick]），
  /// 否则上一个档的关键词会把新档的列表滤空，看起来像「这一档没有关卡」。
  ///
  /// 不再拿 `tierName` 参与匹配：同档内每行的 `tierName` 都一样，用档位名去搜
  /// 会把整档全命中，等于没过滤。
  List<DungeonLevelRow> get _searchResults {
    final q = _search.text.trim().toLowerCase();
    if (q.isEmpty) return const <DungeonLevelRow>[];
    return <DungeonLevelRow>[
      for (final r in _c.tierLevels)
        if (r.name.toLowerCase().contains(q) ||
            '${r.id}'.contains(q) ||
            r.areaName.toLowerCase().contains(q))
          r,
    ];
  }

  @override
  Widget build(BuildContext context) {
    final tier = _c.tier;
    if (tier == null) {
      return const Card(
        child: EmptyState(message: '没有可选的关卡', icon: Icons.inbox_outlined),
      );
    }
    return Card(
      margin: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.showTierStrip) ...[
            _tabStrip<int>(
              context,
              items: <({int value, String label})>[
                for (var i = 0; i < _c.tiers.length; i++)
                  (
                    value: i,
                    label: '${_c.tiers[i].name} ${_c.tiers[i].levelCount}',
                  ),
              ],
              selected: _s.tierIndex,
              onPick: _onTierPick,
            ),
            const Divider(height: 1),
          ],
          // 关卡表铺满；配置全部在行内「+/▶」弹出的对话框里（组件不再内联表单，
          // 也没有底部全局动作条 —— 2026-10-25 重构删掉了那条死路径）。
          Expanded(child: _table(context)),
        ],
      ),
    );
  }
}
