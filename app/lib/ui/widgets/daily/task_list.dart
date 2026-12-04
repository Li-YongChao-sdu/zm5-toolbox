import 'package:flutter/material.dart';

import '../../../domain/run.dart' show RunControl;
import '../../../services/task_catalog.dart';
import '../../../tasks/task.dart';
import '../../theme.dart';
import '../../tokens.dart';
import '../empty_state.dart';
import '../search_entry.dart';
import 'search.dart';
import 'task_row.dart';

/// 一个二级分组（L2）的**任务表**：表头（任务 / 状态 / 操作 + 右侧就地搜索）
/// + 一行行 [DailyTaskRow]。
///
/// 形态与关卡表（`dungeon_editor/table.dart`）同视觉：表头灰字、行左侧 3px 竖条、
/// 表头右端是**共用**的搜索入口（`SearchEntry`，只过滤**当前这一组**的任务）。
///
/// 排序：可执行 → 待完成 → 已完成 → 不可执行（`sortDailyByStatus` + `dailyStatusRank`）。
class DailyTaskList extends StatefulWidget {
  const DailyTaskList({
    super.key,
    required this.infos,
    required this.ctx,
    required this.engine,
    required this.canRun,
    this.control = RunControl.idle,
    required this.onAdd,
    required this.onRun,
    this.onStop,
    required this.onDetail,
  });

  /// 当前二级分组下的任务（调用方已按 L1/L2 过滤好）。
  final List<DailyTaskInfo> infos;
  final DailyContext ctx;
  final ExecutabilityEngine engine;
  final bool canRun;

  /// 「执行按钮此刻该长什么样」（`RunService.control`；四态的唯一来源）。
  final RunControl control;
  final ValueChanged<DailyTaskInfo> onAdd;
  final ValueChanged<DailyTaskInfo> onRun;

  /// 停止本次执行（任务行的 ▶ 变 ⏹ 时点它）。
  final VoidCallback? onStop;
  final void Function(BuildContext buttonContext, TaskDetail detail) onDetail;

  @override
  State<DailyTaskList> createState() => _DailyTaskListState();
}

class _DailyTaskListState extends State<DailyTaskList> {
  /// 表头右侧就地搜索的展开态 + 关键词（**纯界面态**，随这一组生灭 ——
  /// 调用方按 L1/L2 换 `key`，换组即全新一份 = 自动清词）。
  bool _searching = false;
  final TextEditingController _search = TextEditingController();

  /// 上一次判定用的入参（**同一个对象**才复用结果）与结果。
  ///
  /// 搜索框每敲一个字都会 `setState`，但关键词只影响「显示哪几行」，
  /// 判定结果只跟「任务清单 + 上下文」有关 —— 入参没换就别再整组重跑引擎。
  List<DailyTaskInfo>? _cachedInfos;
  DailyContext? _cachedCtx;
  ExecutabilityEngine? _cachedEngine;
  Map<String, ExecutabilityResult> _evals = const <String, ExecutabilityResult>{};
  List<DailyTaskInfo> _ordered = const <DailyTaskInfo>[];

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  /// 入参（任务清单 / 上下文 / 引擎）换了才重算一次判定 + 排序；否则用上次的结果。
  void _ensureEvaluated() {
    // 清单按**内容**比：调用方每次 build 都会按分组现过滤出一份新 `List`
    //（`_content` 里那个 `tasks`），按对象身份比就会把「搜索框敲一个字」
    // 「执行进度 ping 一下」也当成清单变了，整组重跑引擎。
    // 元素是注册表里的稳定对象，逐元素 identical 足够表达「这组任务没变」。
    if (_sameInfos(widget.infos, _cachedInfos) &&
        identical(widget.ctx, _cachedCtx) &&
        identical(widget.engine, _cachedEngine)) {
      return;
    }
    _cachedInfos = widget.infos;
    _cachedCtx = widget.ctx;
    _cachedEngine = widget.engine;
    // **一次判定**：排序和每行渲染共用同一份结果。分开算两次的话，两次之间只要
    // 存档/时间有一点变化，同一行的档位和芯片就会对不上（旧版排一次、渲染再算一次）。
    _evals = <String, ExecutabilityResult>{
      for (final i in widget.infos) i.type: widget.engine.evaluate(i, widget.ctx),
    };
    _ordered = sortDailyByStatus(widget.infos, _evals);
  }

  static bool _sameInfos(List<DailyTaskInfo> a, List<DailyTaskInfo>? b) {
    if (identical(a, b)) return true;
    if (b == null || a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!identical(a[i], b[i])) return false;
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    if (widget.infos.isEmpty) {
      return const EmptyState(message: '该分类暂无任务', icon: Icons.inbox_outlined);
    }
    _ensureEvaluated();
    final q = _search.text.trim();
    final visible = q.isEmpty ? _ordered : matchDailyTasks(_ordered, q);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          key: const ValueKey<String>('daily-task-head'),
          height: Rows.tabRow,
          child: Padding(
            padding: const EdgeInsets.only(left: 10, right: Gaps.xs),
            child: Row(
              children: [
                Expanded(flex: kTaskTitleFlex, child: _h(context, '任务')),
                Expanded(flex: kTaskStatusFlex, child: _h(context, '状态')),
                SizedBox(
                  width: kTaskOpsWidth,
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: _h(context, '操作'),
                  ),
                ),
                SearchEntry(
                  keyPrefix: 'daily-task',
                  hint: '搜索本组',
                  tooltip: '搜索这一组的任务',
                  width: 150,
                  controller: _search,
                  open: _searching,
                  onOpenChanged: (v) => setState(() => _searching = v),
                  onChanged: (_) => setState(() {}),
                ),
              ],
            ),
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: visible.isEmpty
              ? EmptyState(
                  message: '没有匹配「$q」的任务',
                  icon: Icons.search_off,
                )
              : ListView.builder(
                  key: const ValueKey<String>('daily-task-list'),
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  itemCount: visible.length,
                  // 按需建行：执行期每 500ms 会有一次刷新，几十行一次性重建
                  // 是任务切换卡顿的一部分（用户 2026-11-11）。
                  itemBuilder: (context, i) {
                    final item = visible[i];
                    return DailyTaskRow(
                      key: ValueKey<String>('daily-task-item-${item.type}'),
                      info: item,
                      // `visible ⊂ _ordered ⊂ infos`，缓存的那份映射一定有它。
                      eval: _evals[item.type] ?? ExecutabilityResult.success,
                      canRun: widget.canRun,
                      control: widget.control,
                      onAdd: () => widget.onAdd(item),
                      onRun: () => widget.onRun(item),
                      onStop: widget.onStop,
                      onDetail: widget.onDetail,
                    );
                  },
                ),
        ),
      ],
    );
  }

  /// 表格列头：与 `dataTableTheme.headingTextStyle`（12 / w600 / 灰）同一口径。
  Widget _h(BuildContext context, String text) => Text(
        text,
        style: TextStyle(
          fontSize: Zm5Text.caption,
          color: context.zc.muted,
          fontWeight: FontWeight.w500,
        ),
      );
}
