import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../domain/elite_daily.dart';
import '../../../tasks/task.dart';
import '../../theme.dart';
import '../../tokens.dart';
import '../empty_state.dart';
import '../zm5_checkbox.dart';

/// 「精英日常任务」的接取清单（`TaskParamKind.custom` + `editor: 'eliteDaily'`）。
///
/// 用户 2026-10-30 的口径 + 2026-11-11 对齐官方：
/// 1. **列表 = 现在接得下去的**（官方 `extractTask` 只看等级 / 前置 / 已通关 / 状态，
///    **不看今日次数**）—— 次数用尽的关也能先勾上，执行时再按剩余跳过；
/// 2. **一列、不排优先级**：勾哪条接哪条，执行时按任务 id 降序（= 这里展示的顺序，
///    关号从高到低，奖励随关号变大）；
/// 3. **今日名额勾满就禁止继续勾**：其余行的勾选框直接置灰，不让人配出一个
///    永远接不完的清单。
///
/// 后台开关不在正文里 —— 那是框架的 `autoContinue`（弹窗按钮栏左侧，文案
/// 「后台等候领取」），打开才入队，与成长祝福 / 节日福利那批条件触发任务一致。
class EliteDailyEditor extends StatefulWidget {
  const EliteDailyEditor({
    super.key,
    required this.ctx,
    required this.config,
    required this.onChanged,
  });

  final DailyContext ctx;
  final Map<String, Object?> config;
  final ValueChanged<Map<String, Object?>> onChanged;

  @override
  State<EliteDailyEditor> createState() => _EliteDailyEditorState();
}

class _EliteDailyEditorState extends State<EliteDailyEditor> {
  late Set<int> _picked;

  @override
  void initState() {
    super.initState();
    final saved = elitePickedIds(<String, Object?>{
      kEliteConfigKey: widget.config,
    });
    // 存档里已经接不了的老条目（隔天 / 已接过）**静默剔除**：
    // 列表里根本不显示它们，留着只会让清单和界面不一致。次数用尽的仍保留
    // （官方接取不看次数，执行时再跳过）。缺表 → 判不了，原样保留。
    final state = _stateOf(widget.ctx);
    final open = state == null
        ? null
        : <int>{for (final q in state.candidates) q.id};
    _picked = open == null
        ? saved.toSet()
        : saved.where(open.contains).toSet();
    // 打开就把剔除过失效条目的清单写回对话框：点确定 / 直接运行都沿用这份。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _emit();
    });
  }

  void _emit() => widget.onChanged(<String, Object?>{
    'ids': (_picked.toList()..sort((a, b) => b.compareTo(a))),
  });

  void _toggle(int id) {
    setState(() {
      if (!_picked.remove(id)) _picked.add(id);
    });
    _emit();
  }

  /// 快照（纯函数在 `domain/elite_daily.dart`，UI 不许 import 具体任务 —— 架构断言 A7）。
  EliteDailyState? _stateOf(DailyContext ctx) => eliteDailySnapshot(
    tables: ctx.tables,
    questMap: ctx.questMap,
    passedLevels: ctx.passedLevels,
    dungeonDaily: ctx.dungeonDaily,
    roleLevel: ctx.roleLevel,
    vipLevel: ctx.vipLevel,
    everyDay: ctx.everyDay,
  );

  @override
  Widget build(BuildContext context) {
    final zc = context.zc;
    final state = _stateOf(widget.ctx);
    if (state == null) {
      return const EmptyState(message: '缺 TaskType 配置表，判不了精英任务', icon: Icons.info_outline);
    }
    final rows = state.candidates;
    final left = state.quotaLeft;
    // 勾选上限 = 今日剩余名额（认不出名额 → 不允许勾，避免配出一个必然被拒的清单）。
    final cap = left ?? 0;
    final full = cap <= 0 || _picked.length >= cap;
    final quota = state.quotaTotal == null
        ? '名额未知'
        : '今日名额 ${state.quotaUsed}/${state.quotaTotal}';
    // 名额已经用完 → 什么都不给勾（列一排灰框只是让人对着发呆）。
    final showList = cap > 0 && rows.isNotEmpty;

    return LayoutBuilder(
      builder: (context, c) {
        // 弹窗高度只有屏高的 70%：列表按真正分到的高度收，绝不顶穿对话框。
        final avail = c.maxHeight.isFinite ? c.maxHeight - 40 : double.infinity;
        final listH = math.max(120.0, math.min(340.0, avail));
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    full && showList
                        ? '$quota · 名额已满，不能再勾'
                        : '$quota · 已领 ${state.claimed} 条',
                    style: TextStyle(fontSize: Zm5Text.captionSm, color: zc.muted),
                  ),
                ),
                Text(
                  '已勾 ${_picked.length} 条',
                  style: TextStyle(fontSize: Zm5Text.captionSm, color: zc.muted),
                ),
              ],
            ),
            const SizedBox(height: Gaps.sm),
            if (!showList)
              SizedBox(
                height: 140,
                child: EmptyState(
                  message: (left != null && left <= 0)
                      ? '今日名额已满，没有可接的任务'
                      : '今天没有可接的精英任务',
                  icon: Icons.check_circle_outline,
                ),
              )
            else
              // `shrinkWrap` + 只给最大高度：条目少时窗口贴着内容收，
              // 不再留一大块空底（单行行高约 30，7 条也才 210）。
              ConstrainedBox(
                constraints: BoxConstraints(maxHeight: listH),
                child: ListView.builder(
                  shrinkWrap: true,
                  padding: EdgeInsets.zero,
                  itemCount: rows.length,
                  itemBuilder: (context, i) {
                    final q = rows[i];
                    final checked = _picked.contains(q.id);
                    // 名额勾满后，未勾的行置灰 —— 勾不了。
                    final canCheck = checked || !full;
                    return _row(context, q, checked, canCheck);
                  },
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _row(
    BuildContext context,
    EliteQuestConfig q,
    bool checked,
    bool canCheck,
  ) {
    // 2026-10-30 用户口径：**一行只有一个名字，且不带「精英」前缀**。
    // 77 条任务名全是「精英××」，这个前缀在只列精英任务的列表里没有区分度；
    // 括号里的关卡名（「精英护城弱水（护城弱水）」）重复、奖励串对勾选无帮助 ——
    // 全去掉，一行到底。整行可点（`Zm5CheckRow`），多选框走统一实现。
    return Zm5CheckRow(
      key: ValueKey<String>('elite-pick-${q.id}'),
      value: checked,
      enabled: canCheck,
      onChanged: (_) => _toggle(q.id),
      label: eliteShortName(q.name),
      padding: const EdgeInsets.symmetric(horizontal: 2),
    );
  }
}
