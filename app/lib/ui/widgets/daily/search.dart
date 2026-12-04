import 'package:flutter/material.dart';

import '../../../tasks/task.dart';
import '../../theme.dart';
import '../empty_state.dart';

/// 状态档位（**纯函数**，好测）：`0` 可执行 / `1` 待完成 / `2` 已完成 / `3` 不可执行。
///
/// 用户 2026-10-22 拍板的清单顺序：「可执行 → 待执行（待完成）→ 已执行（已完成）→
/// 不可执行」。判定只看 [ExecutabilityResult.state]（引擎给的四态身份），
/// **不在这里再拼 `completed` / `pending` / `reasons`** —— 否则配色、状态词、排序
/// 各判一遍，迟早互相打架（旧版就把「待完成」和「不可执行」混在同一档）。
int dailyStatusRank(ExecutabilityResult e) => switch (e.state) {
      ExecState.executable => 0,
      ExecState.pending => 1,
      ExecState.completed => 2,
      ExecState.blocked => 3,
    };

/// 按状态排序（**纯函数**，好测）：档位来自 [dailyStatusRank]。
///
/// 同一状态档里**保持原顺序**（用原下标稳定收尾）—— 改动前后「同档内」的相对次序
/// 一模一样。（两级分组改版后，一个 L2 列表里的任务本来就同属一层，
/// 不再按分组聚拢。）
///
/// [evals] 由调用方**一次 `evaluate` 算好后传入**（同一份结果既用来排序、又交给每行渲染），
/// 避免排一次、渲染再算一次导致同一行两次判定不一致。
List<DailyTaskInfo> sortDailyByStatus(
  List<DailyTaskInfo> infos,
  Map<String, ExecutabilityResult> evals,
) {
  final at = <String, int>{};
  for (var k = 0; k < infos.length; k++) {
    at[infos[k].type] = k;
  }
  final out = List<DailyTaskInfo>.of(infos);
  out.sort((a, b) {
    final s = dailyStatusRank(evals[a.type] ?? ExecutabilityResult.success)
        .compareTo(dailyStatusRank(evals[b.type] ?? ExecutabilityResult.success));
    if (s != 0) return s;
    return (at[a.type] ?? 0).compareTo(at[b.type] ?? 0);
  });
  return out;
}

/// 搜索匹配（**纯函数**，好测）：任务名 / 一级分组 / 二级分组 / 说明，
/// 任一含关键词即命中，大小写不敏感。空关键词返回空（没输入时不显示结果列表）。
List<DailyTaskInfo> matchDailyTasks(List<DailyTaskInfo> infos, String query) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return const <DailyTaskInfo>[];
  return <DailyTaskInfo>[
    for (final i in infos)
      if (i.title.toLowerCase().contains(q) ||
          i.group.toLowerCase().contains(q) ||
          i.sub.toLowerCase().contains(q) ||
          i.description.toLowerCase().contains(q))
        i,
  ];
}

/// 任务所属的位置标签：`一级 · 二级`（没有二级时只给一级）。搜索结果副标题用它。
String dailyGroupLabel(DailyTaskInfo i) =>
    i.sub.isEmpty ? i.group : '${i.group} · ${i.sub}';

/// 搜索结果列表（浮层）：点一条就**跳到它所在的一级组 + 二级**。
///
/// 空结果与别处**同一形态**（`EmptyState`：图标 + 灰字说明），且不套
/// `maxHeight` —— 没命中时按内容收成一小条，不留一大片空白。
///
/// 命中集合由调用方用 [matchDailyTasks] 算好后传入。
class DailySearchResults extends StatelessWidget {
  const DailySearchResults({
    super.key,
    required this.hits,
    required this.query,
    required this.onTap,
  });

  /// 已命中的任务（调用方用 [matchDailyTasks] 算好）。
  final List<DailyTaskInfo> hits;

  /// 当前关键词（空结果文案用）。
  final String query;

  /// 点某一条 → 跳到它所在的一级组 + 二级。
  final ValueChanged<DailyTaskInfo> onTap;

  @override
  Widget build(BuildContext context) => Material(
        elevation: 4,
        borderRadius: BorderRadius.circular(Radii.field),
        clipBehavior: Clip.antiAlias,
        child: hits.isEmpty
            ? Padding(
                padding: const EdgeInsets.all(Gaps.lg),
                child: EmptyState(
                  message: '没有匹配「${query.trim()}」的日常',
                  icon: Icons.search_off,
                ),
              )
            : ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 280),
                child: ListView(
                  // 安卓 edge-to-edge 下不写 padding 会自动补状态栏高度，浮层第一条
                  // 搜索结果会被推下去（与刷图表头下的空白同一根因）。
                  padding: EdgeInsets.zero,
                  shrinkWrap: true,
                  children: [
                    for (final i in hits)
                      ListTile(
                        key: ValueKey<String>('daily-hit-${i.type}'),
                        dense: true,
                        visualDensity: VisualDensity.compact,
                        leading: const Icon(Icons.task_alt, size: 16),
                        title: Text(i.title,
                            style: const TextStyle(fontSize: Zm5Text.body)),
                        // 副标题 = 任务所在的分组位置（`一级 · 二级`）。
                        subtitle: Text(
                            dailyGroupLabel(i),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: Zm5Text.micro)),
                        onTap: () => onTap(i),
                      ),
                  ],
                ),
              ),
      );
}
