import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../domain/fairy_trial.dart';
import '../../../tasks/task.dart';
import '../../theme.dart';
import '../../tokens.dart';
import '../empty_state.dart';
import '../tag.dart';
import '../zm5_icon_button.dart';

/// 「幻兽试炼」的奖励偏好（`TaskParamKind.custom` + `editor: 'fairyTrial'`）。
///
/// 形态照抄仓库里同一个家族的两栏编辑器（`ordered_choice_editor.dart` 的
/// 「清单列表 + 优先级列表」、`feather_wash` 的词条排序）：
/// * **左栏 = 优先级**：从上到下越靠前越想要；拖拽手柄改顺序，`×` 挪到右栏；
/// * **右栏 = 不要的**：不参与打分（这一档奖励就不派了），点 `+` 或整行点一下加回队尾；
/// * 每一行都带 **S/A/B/C 徽章**（等级来自 `FairySend.level`，不是按数量猜的）。
///
/// 两栏各用自己的滚动条、**总高按弹窗真实剩余高度夹紧**（桌面最多 300 / 窄屏上下两段）——
/// 之前 9 行竖排没有滚动，直接把弹窗顶穿、按钮压住最后一行（用户 2026-10-27「显示不全」）。
///
/// 用户只表达「想要什么、多想要」，**派哪一条 / 要不要刷新由 DP 现算**
/// （`domain/fairy_trial.dart::fairyTrialPlanOf`）—— 所以换个顺序，阈值自动跟着变。
class FairyTrialEditor extends StatefulWidget {
  const FairyTrialEditor({
    super.key,
    required this.ctx,
    required this.config,
    required this.onChanged,
  });

  final DailyContext ctx;
  final Map<String, Object?> config;
  final ValueChanged<Map<String, Object?>> onChanged;

  @override
  State<FairyTrialEditor> createState() => _FairyTrialEditorState();
}

class _FairyTrialEditorState extends State<FairyTrialEditor> {
  static const List<String> _all = kFairyTrialDefaultOrder;

  late List<String> _order;
  late List<String> _off;

  @override
  void initState() {
    super.initState();
    final saved = fairyTrialOrderOf(
      widget.config,
    ).where((id) => _all.contains(id)).toList();
    _order = saved.isEmpty ? _all.toList() : saved;
    _off = <String>[
      for (final id in _all)
        if (!_order.contains(id)) id,
    ];
    // 打开就把当前清单写回对话框：点确定 / 直接运行都沿用这份，不会「没配过」。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _emit();
    });
  }

  void _emit() => widget.onChanged(<String, Object?>{
    'order': List<String>.of(_order),
  });

  String _name(String propId) {
    final table = widget.ctx.tables?.call('Prop');
    if (table is Map) {
      final row = table[propId];
      final name = row is Map ? '${row['name'] ?? ''}' : '';
      if (name.isNotEmpty) return name;
    }
    return kFairyTrialPropNames[propId] ?? propId;
  }

  String _grade(String propId) => fairyTrialGradeOfProp(
    propId,
    taskTable: widget.ctx.tables?.call('FairySend'),
    rewardTable: widget.ctx.tables?.call('Reward'),
  );

  /// 等级色用**游戏品质色板**（`Zm5Colors.quality*`）：S 金 / A 紫 / B 蓝 / C 灰，
  /// 和背包、洗练那些地方的品质观感一致，不再自造一套。
  Color _gradeColor(String grade, Zm5Colors zc) => switch (grade) {
    'S' => zc.warn,
    'A' => zc.quality3,
    'B' => zc.quality2,
    'C' => zc.quality0,
    _ => zc.muted,
  };

  void _move(int from, int to) {
    if (to < 0 || to >= _order.length) return;
    setState(() {
      final id = _order.removeAt(from);
      _order.insert(to, id);
    });
    _emit();
  }

  void _drop(int i) {
    setState(() => _off.add(_order.removeAt(i)));
    _emit();
  }

  void _restore(String id) {
    setState(() {
      _off.remove(id);
      _order.add(id);
    });
    _emit();
  }

  void _reorder(int oldIndex, int newIndex) {
    if (oldIndex < 0 || oldIndex >= _order.length) return;
    if (newIndex < 0 || newIndex >= _order.length) return;
    _move(oldIndex, newIndex);
  }

  @override
  Widget build(BuildContext context) {
    final zc = context.zc;
    return LayoutBuilder(
      builder: (context, c) {
        // 按**对话框正文实际宽度**判，而不是整个窗口（桌面窄窗口下窗口仍 >600）。
        final compact = c.maxWidth < 420;
        // 弹窗高度只有屏高的 70%：两栏高度按**真正分到的高度**收，绝不顶穿对话框。
        // 下限给得很低（100 / 80）—— 宁可两栏挤成两行，也不能溢出把按钮压住。
        final avail = c.maxHeight.isFinite ? c.maxHeight - 26 : double.infinity;
        final columnH = math.max(100.0, math.min(300.0, avail));
        final shortH = math.max(80.0, math.min(170.0, avail / 2 - 6));
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(
              '拖拽改顺序，越上面越想要；× 掉的不再派。',
              style: TextStyle(fontSize: Zm5Text.captionSm, color: zc.muted),
            ),
            const SizedBox(height: Gaps.sm),
            if (compact) ...<Widget>[
              SizedBox(height: shortH, child: _priority(context)),
              const SizedBox(height: Gaps.xs),
              SizedBox(height: shortH, child: _unwanted(context)),
            ] else
              SizedBox(
                height: columnH,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    // 左右等宽：两栏都只是「名字 + 一个 ×」，没有谁更需要宽度
                    // （用户 2026-11-11：原来的 5:4 让整框偏宽）。
                    Expanded(child: _priority(context)),
                    const VerticalDivider(width: 1),
                    Expanded(child: _unwanted(context)),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }

  /// 左上角那撮「小标题 + 数量」（两栏共用同一口径）。
  Widget _sectionHeader(BuildContext context, String title, int count) => Padding(
    padding: const EdgeInsets.fromLTRB(2, 0, 2, Gaps.xs),
    child: Row(
      children: <Widget>[
        Text(
          title,
          style: const TextStyle(
            fontSize: Zm5Text.bodySm,
            fontWeight: FontWeight.w500,
          ),
        ),
        const SizedBox(width: 6),
        Text(
          '$count 项',
          style: TextStyle(fontSize: Zm5Text.captionSm, color: context.zc.muted),
        ),
      ],
    ),
  );

  Widget _priority(BuildContext context) {
    final zc = context.zc;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _sectionHeader(context, '优先级', _order.length),
        Expanded(
          child: _order.isEmpty
              ? const EmptyState(
                  message: '一个都不要？至少留一项',
                  icon: Icons.playlist_add,
                )
              : ReorderableListView.builder(
                  buildDefaultDragHandles: false,
                  padding: const EdgeInsets.only(right: 2),
                  itemCount: _order.length,
                  onReorderItem: _reorder,
                  itemBuilder: (context, i) {
                    final id = _order[i];
                    return KeyedSubtree(
                      key: ValueKey<String>('fairy-priority-$id'),
                      child: ListTile(
                        dense: true,
                        visualDensity: VisualDensity.compact,
                        contentPadding: const EdgeInsets.only(
                          left: 2,
                          right: 2,
                        ),
                        leading: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            ReorderableDragStartListener(
                              key: ValueKey<String>('fairy-drag-$id'),
                              index: i,
                              child: SizedBox(
                                width: 22,
                                height: 30,
                                child: Icon(
                                  Icons.drag_indicator,
                                  size: 17,
                                  color: zc.muted,
                                ),
                              ),
                            ),
                            const SizedBox(width: 2),
                            CircleAvatar(
                              radius: 8.5,
                              child: Text(
                                '${i + 1}',
                                style: const TextStyle(fontSize: 10),
                              ),
                            ),
                          ],
                        ),
                        title: Row(
                          children: <Widget>[
                            _gradeTag(context, _grade(id)),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                _name(id),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: Zm5Text.bodySm,
                                ),
                              ),
                            ),
                          ],
                        ),
                        trailing: zm5IconButton(
                          key: ValueKey<String>('fairy-drop-$id'),
                          tooltip: '不要了 —— 这一档奖励以后不派',
                          icon: Icons.close,
                          size: 16,
                          onPressed: () => _drop(i),
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _unwanted(BuildContext context) {
    final zc = context.zc;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _sectionHeader(context, '不要的', _off.length),
        Expanded(
          child: _off.isEmpty
              ? const EmptyState(
                  message: '九种奖励都留着',
                  icon: Icons.check_circle_outline,
                )
              : ListView(
                  padding: const EdgeInsets.only(right: 2),
                  children: <Widget>[
                    for (final id in _off)
                      ListTile(
                        key: ValueKey<String>('fairy-off-$id'),
                        dense: true,
                        visualDensity: VisualDensity.compact,
                        contentPadding: const EdgeInsets.only(
                          left: 8,
                          right: 2,
                        ),
                        title: Row(
                          children: <Widget>[
                            _gradeTag(context, _grade(id)),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                _name(id),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: Zm5Text.bodySm,
                                  color: zc.muted,
                                ),
                              ),
                            ),
                          ],
                        ),
                        trailing: zm5IconButton(
                          key: ValueKey<String>('fairy-restore-$id'),
                          tooltip: '加回优先级',
                          icon: Icons.add_circle_outline,
                          size: 17,
                          onPressed: () => _restore(id),
                        ),
                        onTap: () => _restore(id),
                      ),
                  ],
                ),
        ),
      ],
    );
  }

  /// S / A / B / C 徽章；查不到等级就不画（不编）。
  Widget _gradeTag(BuildContext context, String grade) {
    if (grade.isEmpty) return const SizedBox.shrink();
    return Zm5Tag(
      grade,
      color: _gradeColor(grade, context.zc),
      bold: true,
    );
  }
}
