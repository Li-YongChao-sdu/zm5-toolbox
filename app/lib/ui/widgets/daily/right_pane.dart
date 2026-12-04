import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';

import '../../../domain/account.dart';
import '../../../domain/run.dart' show RunControl;
import '../../../services/task_catalog.dart';
import '../../../tasks/task.dart';
import '../../state/daily_page_controller.dart';
import '../../theme.dart';
import '../../tokens.dart';
import '../empty_state.dart';
import '../search_entry.dart';
import '../zm5_icon_button.dart';
import 'search.dart';
import 'task_list.dart';

/// 虚拟一级分组「全部」：自动聚合所有任务的只读视图，不对应任何任务的真实 group。
const String kAllTab = '全部';

/// 右栏：**两级分组**（L1 顶层 TabBar + L2 小片选择器）+ L1 行右侧的全局搜索入口
///
/// 2026-11-03 重构：「副本」组不再有二级 tab（刷图档位条）—— 每个刷图项就是
/// 一条普通任务行，与其它任务同一张表；需要配置的走参数弹窗（`editor: 'dungeonItem'`）。
/// + 结果浮层。
///
/// * **L1**（一级分组）= `kDailyGroups`（副本 / 竞技 / 宠物 / 活动 / 福利 / 其他）。
/// * **L2**（二级分组）= 该一级组下面的小片选择器；**只有 1 个 L2（或没有）时整行不画**
///   （如「宠物」不分层、「竞技」只有「竞技场」一个子组）。
/// * 「**副本**」的 L2 = **刷图档位**（普通 / 精英 / 噩梦 / 十殿…，运行时从配置表现算）
///   + 「其他」（藏宝洞 / 镇妖塔）；选中档位时右侧是**刷图编辑器**（档位条外置到这里），
///   选中「其他」时是一张普通任务表。
/// * 其余组选中某个 L2 → 一张**统一任务表**（表头灰字 + 行左 3px 竖条 + 表头右端就地搜索）。
///
/// 右侧全部为临时态：增加才写进方案，运行只跑一次，不落盘。
///
/// 需要 `context` 的弹框 / 轻提示（参数弹窗 / 详情弹层 / 加入 / 运行）都**留在页面**，
/// 由回调上抛；本控件只渲染。
class DailyRightPane extends StatefulWidget {
  const DailyRightPane({
    super.key,
    required this.slot,
    required this.infos,
    required this.engine,
    required this.ctx,
    required this.st,
    required this.searchController,
    required this.onSearchChanged,
    required this.onSearchOpenChanged,
    required this.onSearchJump,
    required this.onAdd,
    required this.onRun,
    required this.onStop,
    required this.control,
    required this.onDetail,
  });

  final SlotInfo? slot;

  /// 全部日常任务（外层算好传入；也是搜索命中的来源）。
  final List<DailyTaskInfo> infos;
  final ExecutabilityEngine engine;

  /// 右栏任务行统一的可执行性上下文（外层按「当前账号 · 当前存档 · 刷图参数」构造）。
  final DailyContext ctx;

  /// 页面状态（搜索关键词 / 展开态 / 跳转序号）。
  final DailyPageState st;

  /// 搜索输入框（`TextEditingController` 由页面持有）。
  final TextEditingController searchController;

  final ValueChanged<String> onSearchChanged;
  final ValueChanged<bool> onSearchOpenChanged;

  /// 点搜索结果某一条 → 页面清空关键词并跳到它所在的一级组 + 二级。
  final ValueChanged<DailyTaskInfo> onSearchJump;
  final ValueChanged<DailyTaskInfo> onAdd;
  final ValueChanged<DailyTaskInfo> onRun;

  /// 停止本次执行（行内 ▶ 变 ⏹ 时点它）。
  final VoidCallback onStop;

  /// 「执行按钮此刻该长什么样」（`RunService.control`；四态的唯一来源）。
  final RunControl control;

  final void Function(BuildContext buttonContext, TaskDetail detail) onDetail;

  @override
  State<DailyRightPane> createState() => _DailyRightPaneState();
}

class _DailyRightPaneState extends State<DailyRightPane>
    with SingleTickerProviderStateMixin {
  late TabController _tab;

  /// 当前选中的一级分组下标（与 [_tab.index] 保持同步）。
  int _groupIndex = 0;

  /// 当前选中的二级下标。
  int _subIndex = 0;

  /// 二级小片的横向滚动位置（左右箭头靠它判断「到头没」）。
  final ScrollController _subScroll = ScrollController();

  /// 一次横向拖动累计的位移（用来判定「算不算翻页」，见 [_onSwipeEnd]）。
  double _dragDx = 0;

  /// 这次拖动来自什么设备 —— 鼠标拖拽**不翻页**（Windows 上保持原来的操作习惯）。
  PointerDeviceKind? _dragKind;

  /// 二级箭头当前的可用态（只在**真的变了**时才重建整栏）。
  bool _subCanLeft = false;
  bool _subCanRight = false;

  // 「全部」固定在最前，后面是各任务真实分组（新增任务自动进全部，无需手动登记）。
  List<String> get _groups => <String>[
    kAllTab,
    ...dailyGroupsOf(widget.infos),
  ];

  @override
  void initState() {
    super.initState();
    _tab = TabController(
      length: _groups.isEmpty ? 1 : _groups.length,
      vsync: this,
    );
    _tab.addListener(_onGroupChanged);
    _applyJump();
  }

  @override
  void dispose() {
    _tab.removeListener(_onGroupChanged);
    _tab.dispose();
    _subScroll.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(DailyRightPane old) {
    super.didUpdateWidget(old);
    // 搜索结果点了一条 → 跳到它所在的一级组 + 二级（序号变了才动）。
    if (widget.st.jump?.seq != old.st.jump?.seq) _applyJump();
  }

  /// TabController 变了 → 只有**下标真的换了**才重建（动画每帧都通知，别每帧重建）。
  void _onGroupChanged() {
    if (_tab.index == _groupIndex) return;
    if (!mounted) return;
    setState(() {
      _groupIndex = _tab.index;
      _subIndex = 0; // 换一级组 → 二级回到第一个
    });
  }

  /// 全局搜索点了一条 → 把一级组 + 二级切到该任务所在位置。
  void _applyJump() {
    final jt = widget.st.jump;
    if (jt == null) return;
    DailyTaskInfo? info;
    for (final i in widget.infos) {
      if (i.type == jt.type) {
        info = i;
        break;
      }
    }
    if (info == null) return;
    final groups = _groups;
    final gi = groups.indexOf(info.group);
    if (gi < 0) return;
    _groupIndex = gi;
    _tab.index = gi;
    _subIndex = _subIndexOf(info.group, info.sub);
  }

  /// 某一级组下一个二级名的下标（认不出 → 0）。
  int _subIndexOf(String group, String sub) {
    final i = _subsOf(group).indexOf(sub);
    return i < 0 ? 0 : i;
  }

  /// 某一级组的二级清单（任务的 sub）。
  ///
  /// 「副本」组 2026-11-03 起**没有二级**：每个刷图项就是一行，不再分档位 tab。
  List<String> _subsOf(String group) => switch (group) {
    kAllTab || '副本' => const <String>[],
    _ => dailySubsOf(group, widget.infos),
  };

  // --------------------------------------------------------------- 左右滑翻页
  //
  // 手机上左右滑切 tab（用户 2026-10-19）。把「一级分组 × 二级」摊平成**一串叶子**：
  // 副本里依次是 普通 / 精英 / … / 其他，滑过该组最后一个就自然进到下一个一级分组。
  // 这样不用纠结「这一次滑的是一级还是二级」—— 顺序和屏幕上看到的选中顺序一致。

  /// 手势结束：慢拖看累计位移，快甩看速度；都没有就不翻页。
  void _onSwipeEnd(DragEndDetails d) {
    final dx = _dragDx;
    final kind = _dragKind;
    _dragDx = 0;
    _dragKind = null;
    // 鼠标拖拽（桌面上框选 / 拖动）不参与翻页 —— Windows 行为零变化。
    if (kind == PointerDeviceKind.mouse) return;
    if (dx.abs() >= 48) {
      _moveLeaf(dx < 0 ? 1 : -1);
      return;
    }
    final v = d.primaryVelocity ?? 0;
    if (v.abs() >= 250) _moveLeaf(v < 0 ? 1 : -1);
  }

  /// 摊平后的叶子序列（`sub = -1` = 这一级分组没有二级）。
  List<({int group, int sub})> _leaves(List<String> groups) {
    final out = <({int group, int sub})>[];
    for (var g = 0; g < groups.length; g++) {
      final subs = _subsOf(groups[g]);
      if (subs.isEmpty) {
        out.add((group: g, sub: -1));
      } else {
        for (var s = 0; s < subs.length; s++) {
          out.add((group: g, sub: s));
        }
      }
    }
    return out;
  }

  /// 当前 (分组, 二级) 在叶子序列里的下标（找不到 → -1）。
  int _leafIndexOf(List<({int group, int sub})> leaves) {
    for (var i = 0; i < leaves.length; i++) {
      final l = leaves[i];
      if (l.group != _groupIndex) continue;
      if (l.sub == _subIndex || (l.sub < 0 && _subIndex == 0)) return i;
    }
    return -1;
  }

  /// 沿叶子序列前/后走一格（到头不动）。
  void _moveLeaf(int dir) {
    final leaves = _leaves(_groups);
    if (leaves.isEmpty) return;
    final cur = _leafIndexOf(leaves);
    if (cur < 0) return;
    final next = cur + dir;
    if (next < 0 || next >= leaves.length) return;
    final leaf = leaves[next];
    if (leaf.group == _groupIndex) {
      // 同一级分组内：只换二级（-1 = 没有二级，无需动作）。
      if (leaf.sub >= 0 && leaf.sub != _subIndex) {
        setState(() => _subIndex = leaf.sub);
      }
      return;
    }
    // 跨一级分组：先把 TabBar 指到目标组（它的监听器会把二级归零），
    // 再用目标叶子覆盖二级 —— 否则跨组后总是落在该组第一个二级。
    _tab.index = leaf.group;
    setState(() {
      _groupIndex = leaf.group;
      _subIndex = leaf.sub < 0 ? 0 : leaf.sub;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (widget.infos.isEmpty) {
      return const Card(
        child: EmptyState(message: '还没有可用的日常任务', icon: Icons.inbox_outlined),
      );
    }
    final groups = _groups;
    if (groups.isEmpty) {
      return const Card(
        child: EmptyState(message: '还没有可用的日常任务', icon: Icons.inbox_outlined),
      );
    }
    final gi = _groupIndex.clamp(0, groups.length - 1);
    final group = groups[gi];
    final subs = _subsOf(group);
    final si = subs.isEmpty ? -1 : _subIndex.clamp(0, subs.length - 1);
    final sub = si < 0 ? null : subs[si];

    final curSlot = widget.slot;
    final canRun = curSlot != null && curSlot.status != 0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _groupRow(context, groups, gi),
        const Divider(height: 1),
        // 只有 1 个二级（或没有）时**整行不画**。
        if (subs.length > 1) ...[
          _subRow(context, subs, si),
          const Divider(height: 1),
        ],
        Expanded(
          // 左右滑切 tab（手机上）；竖向滚动 / 表内点按都不受影响。
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onHorizontalDragStart: (d) {
              _dragDx = 0;
              _dragKind = d.kind;
            },
            onHorizontalDragUpdate: (d) => _dragDx += d.delta.dx,
            onHorizontalDragEnd: _onSwipeEnd,
            // 全局搜索结果**浮在**内容上（不顶掉下面的表）。
            child: Stack(
              children: [
                _content(group, sub, si, canRun),
                if (widget.st.searchOpen && widget.st.search.trim().isNotEmpty)
                  Positioned(top: 0, left: 0, right: 0, child: _searchResults()),
              ],
            ),
          ),
        ),
      ],
    );
  }

  /// 当前二级下的内容：统一任务表（「副本」组不按 sub 过滤 —— 每个刷图项都是一行）。
  Widget _content(String group, String? sub, int subIndex, bool canRun) {
    // 用 spread + 显式括号分组，避免 collection 里的 else 被悬空绑定到内层 if。
    final tasks = <DailyTaskInfo>[
      if (group == kAllTab)
        ...<DailyTaskInfo>[
          // 全部：聚合所有未屏蔽任务（hideInAll=true 的排除），不按真实分组过滤。
          for (final i in widget.infos)
            if (!i.hideInAll) i,
        ]
      else
        ...<DailyTaskInfo>[
          for (final i in widget.infos)
            if (i.group == group &&
                (group == '副本' || sub == null || i.sub == sub))
              i,
        ],
    ];
    // **与「副本」档位的编辑器同一个容器**（`Card(margin: zero)`）：两级分组切来切去
    // 时背景一致，不会看着像两块不同的东西（用户 2026-10-18）。
    return Card(
      margin: EdgeInsets.zero,
      child: DailyTaskList(
        // key 带分组位置：换二级 = 全新一份（表头就地搜索自动清词）。
        key: ValueKey<String>('daily-task-table-$group-$sub'),
        infos: tasks,
        ctx: widget.ctx,
        engine: widget.engine,
        canRun: canRun,
        control: widget.control,
        onAdd: widget.onAdd,
        onRun: widget.onRun,
        onStop: widget.onStop,
        onDetail: widget.onDetail,
      ),
    );
  }

  /// L1 行：左右箭头 + 可滚动 TabBar + 右侧全局搜索入口。
  Widget _groupRow(BuildContext context, List<String> groups, int gi) => Padding(
        padding: const EdgeInsets.only(right: Gaps.xs),
        child: SizedBox(
          key: const ValueKey<String>('daily-tab-head'),
          height: Rows.tabRow,
          child: Row(
            children: [
              _groupArrow(context, Icons.chevron_left, '往左翻分组', -1,
                  gi > 0),
              Expanded(
                child: TabBar(
                  controller: _tab,
                  isScrollable: true,
                  tabAlignment: TabAlignment.start,
                  tabs: [
                    for (final g in groups) Tab(height: Rows.tab, text: g),
                  ],
                ),
              ),
              _groupArrow(context, Icons.chevron_right, '往右翻分组', 1,
                  gi < groups.length - 1),
              _searchEntry(),
            ],
          ),
        ),
      );

  /// 分组两侧的翻页箭头：一次一格（到头置灰）。
  Widget _groupArrow(
    BuildContext context,
    IconData icon,
    String tooltip,
    int dir,
    bool enabled,
  ) =>
      zm5IconButton(
        key: ValueKey<String>('daily-group-${dir < 0 ? 'left' : 'right'}'),
        tooltip: tooltip,
        icon: icon,
        size: 18,
        color: enabled ? context.zc.muted : context.zc.muted.withValues(alpha: 0.3),
        onPressed: enabled
            ? () => _tab.animateTo((_tab.index + dir).clamp(0, _tab.length - 1))
            : null,
      );

  /// L2 行：左右箭头 + 可滚动的小片选择器（选中填色、无下划线）。
  Widget _subRow(BuildContext context, List<String> subs, int selected) => SizedBox(
        key: const ValueKey<String>('daily-sub-row'),
        height: Rows.tabRow,
        child: Row(
          children: [
            _subArrow(context, Icons.chevron_left, '往左翻二级', -1),
            Expanded(
              child: NotificationListener<ScrollMetricsNotification>(
                // 内容宽度变了（换组 / 换档位）→ 箭头可用态可能翻转。滚动度量在
                // **每次布局**都会通知，无条件 `setState` 会把整栏跟着重画；只在
                // 真的翻转时才重建（箭头自身另有 `ListenableBuilder` 跟滚动）。
                onNotification: (_) {
                  final left = _canScrollSub(-1);
                  final right = _canScrollSub(1);
                  if (left == _subCanLeft && right == _subCanRight) return false;
                  if (mounted) {
                    setState(() {
                      _subCanLeft = left;
                      _subCanRight = right;
                    });
                  }
                  return false;
                },
                child: SingleChildScrollView(
                  controller: _subScroll,
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Row(
                    children: [
                      for (var i = 0; i < subs.length; i++)
                        _subChip(context, i, subs[i], i == selected),
                    ],
                  ),
                ),
              ),
            ),
            _subArrow(context, Icons.chevron_right, '往右翻二级', 1),
          ],
        ),
      );

  Widget _subChip(BuildContext context, int i, String label, bool on) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 3),
        child: InkWell(
          borderRadius: BorderRadius.circular(Radii.field),
          onTap: () => setState(() => _subIndex = i),
          child: Container(
            padding: const EdgeInsets.fromLTRB(8, 2, 8, 2),
            decoration: BoxDecoration(
              color: on ? context.zc.info.withValues(alpha: 0.12) : Colors.transparent,
              borderRadius: BorderRadius.circular(Radii.field),
            ),
            child: Text(
              label,
              style: TextStyle(
                fontSize: Zm5Text.bodySm,
                fontWeight: on ? FontWeight.w500 : FontWeight.w400,
                color: on ? context.zc.info : context.zc.muted,
              ),
            ),
          ),
        ),
      );

  /// 二级两侧的翻页箭头（到头置灰；自己 `ListenableBuilder`，只有箭头跟着滚动重建）。
  Widget _subArrow(BuildContext context, IconData icon, String tooltip, int dir) =>
      ListenableBuilder(
        listenable: _subScroll,
        builder: (context, _) {
          final can = _canScrollSub(dir);
          return zm5IconButton(
            key: ValueKey<String>('daily-sub-${dir < 0 ? 'left' : 'right'}'),
            tooltip: tooltip,
            icon: icon,
            size: 18,
            color: can ? context.zc.muted : context.zc.muted.withValues(alpha: 0.3),
            onPressed: can ? () => _scrollSub(dir) : null,
          );
        },
      );

  bool _canScrollSub(int dir) {
    if (!_subScroll.hasClients) return false;
    final p = _subScroll.position;
    if (!p.hasPixels || !p.hasContentDimensions) return false;
    return dir < 0 ? p.pixels > 0.5 : p.maxScrollExtent - p.pixels > 0.5;
  }

  void _scrollSub(int dir) {
    if (!_subScroll.hasClients) return;
    final p = _subScroll.position;
    if (!p.hasPixels) return;
    final to = (p.pixels + p.viewportDimension * 0.7 * dir)
        .clamp(p.minScrollExtent, p.maxScrollExtent);
    _subScroll.jumpTo(to);
  }

  /// 搜索入口（嵌进 L1 行右侧）：**共用控件** `SearchEntry`。
  Widget _searchEntry() => SearchEntry(
        keyPrefix: 'daily',
        hint: '搜索日常',
        controller: widget.searchController,
        open: widget.st.searchOpen,
        onOpenChanged: widget.onSearchOpenChanged,
        onChanged: widget.onSearchChanged,
      );

  /// 结果列表（浮层）：点一条就跳到它所在的一级组 + 二级。
  Widget _searchResults() => DailySearchResults(
        hits: matchDailyTasks(widget.infos, widget.st.search),
        query: widget.st.search,
        onTap: widget.onSearchJump,
      );
}
