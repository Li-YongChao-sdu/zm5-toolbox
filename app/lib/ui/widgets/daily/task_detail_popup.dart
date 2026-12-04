import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../tasks/task.dart';
import '../../theme.dart';
import '../dialogs.dart';
import '../toast.dart';
import '../zm5_icon_button.dart';

/// 状态芯片右侧 ⓘ 点开后的小弹层：渲染 [TaskDetail]（summary + 各组标题 + 行 / 表格）。
///
/// 复用现有的「跟随点击位置的小弹层」（`showAnchoredPopup`，宽度**按内容实测**，
/// 见 [_detailWidth]）。
/// [at] = ⓘ 图标下方的全局坐标（见 `_DailyPageState._showDetailPopup`）。
///
/// **内容超长（如盛典）时可下滑查看**：内部滚动区封顶 [_kDetailScrollMaxHeight]，
/// 外层 padding / 字号 / 配色 / 行距**完全不变**；`estimatedHeight`（决定上下翻转）
/// 收敛到这个上限，免得长内容把浮层顶出屏幕。
Future<void> showTaskDetailPopup(
  BuildContext context,
  Offset at,
  TaskDetail detail,
) {
  // 表格行也算内容行：不这么算，有表格的分组会被按 0 行低估，上下翻转错位。
  final est = 56.0 +
      detail.groups.fold<double>(
          0,
          (a, g) =>
              a + 22 + (g.table?.rows.length ?? g.rows.length) * 22.0);
  return showAnchoredPopup<void>(
    context,
    globalPosition: at,
    estimatedHeight: math.min(est, _kDetailScrollMaxHeight + 24),
    width: _detailWidth(context, detail),
    builder: (_) => _TaskDetailPanel(detail: detail),
  );
}

/// 详情滚动区的最大高度（内容超出则内部滚动；不改变任何视觉样式）。
const double _kDetailScrollMaxHeight = 320.0;

/// 详情弹层内边距（左右各一份，与 `_TaskDetailPanel` 的 `padding` 一致）。
const double _kDetailPadding = 12.0;

/// 标签与右侧状态之间的间距。
const double _kDetailLabelGap = 12.0;

/// 详情弹层宽度下限（内容短也不至于太窄）。
const double _kDetailMinWidth = 300.0;

/// 表格**每列**的最小实测宽度（UI-STYLE §13）：列数 × 它纳入 [_detailWidth]。
///
/// 取 56 的 why：7 列宽表在宽屏撑到接近 `Density.dialogContentMaxWidth`（420），
/// 411dp 窄屏按屏宽收窄后每列仍有约 53dp，配 `Expanded` 等宽放得下短单元格、
/// 不触发 `RenderFlex overflowed`。
const double _kDetailTableMinColumnWidth = 56.0;

/// 行尾复制按钮占的宽度（图标 14 + 间距；只用来算弹层宽度）。
const double _kDetailCopyButtonWidth = 22.0;

/// 详情弹层宽度 = **按内容实测自适应**（分组标题 / 每行「标签 + 状态」/ 表格列数 /
/// summary 取最宽），再夹到 [`_kDetailMinWidth`, `Density.dialogContentMaxWidth`]，
/// 并按屏宽夹紧（411dp 竖屏不许溢出）。
///
/// 为什么量宽度：行长差异极大（「第 1 档 · 普通奖励：2026烟花×1」很短，
/// 「挑战福星1/2/4次 · 秋枫积分+30」很长），固定宽要么折行要么两侧空一大片。
double _detailWidth(BuildContext context, TaskDetail detail) {
  const labelStyle = TextStyle(fontSize: Zm5Text.caption);
  const valueStyle =
      TextStyle(fontSize: Zm5Text.caption, fontWeight: FontWeight.w500);
  var widest = 0.0;
  for (final g in detail.groups) {
    widest = math.max(widest, _textWidth(g.title, valueStyle));
    final table = g.table;
    if (table != null) {
      // 有表格就不渲染 rows —— 宽度也按表格算（列数 × 每列最小宽度）。
      widest = math.max(widest, _tableWidth(table));
    } else {
      for (final r in g.rows) {
        widest = math.max(
          widest,
          _textWidth(r.label, labelStyle) +
              _kDetailLabelGap +
              _textWidth(r.value, valueStyle) +
              (r.copy == null ? 0 : _kDetailCopyButtonWidth),
        );
      }
    }
  }
  final summary = detail.summary;
  if (summary != null) widest = math.max(widest, _textWidth(summary, valueStyle));
  final maxWidth = math.min(
    Density.dialogContentMaxWidth,
    MediaQuery.sizeOf(context).width - 2 * 8,
  );
  return (widest + 2 * _kDetailPadding)
      .clamp(_kDetailMinWidth, math.max(_kDetailMinWidth, maxWidth));
}

/// 表格参加宽度实测的最小值（UI-STYLE §13）。
///
/// 列数取「表头列数」与「最长数据行」的较大者 —— 短行缺的格留空补位也占一列，
/// `Expanded` 等宽才对齐。
double _tableWidth(DetailTable table) {
  final columnCount = math.max(
    table.columns.length,
    table.rows.fold<int>(0, (m, r) => math.max(m, r.length)),
  );
  return columnCount * _kDetailTableMinColumnWidth;
}

/// 单行文字宽度（量宽用的字号必须与渲染一致；不换行）。
double _textWidth(String text, TextStyle style) {
  final tp = TextPainter(
    text: TextSpan(text: text, style: style),
    textDirection: TextDirection.ltr,
    maxLines: 1,
  )..layout();
  return tp.width;
}

/// 组内顺序：**已完成（`DetailTone.done`）沉到本组最后**，其余行保持原顺序。
///
/// 用户 2026-11-09 口径：只在「本任务区」内沉底，不是把整个弹层里的已完成项
/// 全堆到最后（成长之路的「今日任务」做完后沉到该栏下面，其它组不动）。
List<DetailRow> _rowsDoneLast(List<DetailRow> rows) => <DetailRow>[
  ...rows.where((r) => r.tone != DetailTone.done),
  ...rows.where((r) => r.tone == DetailTone.done),
];

/// 详情小弹层内容：[summary] 一句现状 + 每个 group 的标题与其行 / 表格。
///
/// 行值按 [DetailTone] 上色：done=蓝(info)、claimable=绿(ok)、gap=黄(warn)、plain=灰(muted)。
/// 内容超过 [_kDetailScrollMaxHeight] 时**内部滚动**（样式与短内容时一致）。
class _TaskDetailPanel extends StatelessWidget {
  const _TaskDetailPanel({required this.detail});

  final TaskDetail detail;

  Color _toneColor(Zm5Colors zc, DetailTone tone) => switch (tone) {
        DetailTone.done => zc.info,
        DetailTone.claimable => zc.ok,
        DetailTone.gap => zc.warn,
        DetailTone.plain => zc.muted,
      };

  /// 取单元格色调：tones 与 rows 同形、可选；缺行 / 缺格一律 plain。
  DetailTone _toneAt(DetailTable table, int r, int c) {
    final tones = table.tones;
    if (tones == null || r >= tones.length || c >= tones[r].length) {
      return DetailTone.plain;
    }
    return tones[r][c];
  }

  /// 表格**唯一渲染处**（UI-STYLE §13）：等宽列、无竖线、仅表头下一条细线。
  Widget _detailTable(BuildContext context, Zm5Colors zc, DetailTable table) {
    final columnCount = math.max(
      table.columns.length,
      table.rows.fold<int>(0, (m, r) => math.max(m, r.length)),
    );
    final divider = Theme.of(context).dividerColor;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (table.columns.isNotEmpty) ...[
          Row(
            children: [
              for (final c in table.columns)
                Expanded(
                  child: Text(
                    c,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: Zm5Text.caption,
                      fontWeight: FontWeight.w500,
                      color: zc.muted,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: Gaps.xs),
          Container(height: 1, color: divider),
          const SizedBox(height: Gaps.xs),
        ],
        for (var r = 0; r < table.rows.length; r++)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 1.5),
            child: Row(
              children: [
                for (var c = 0; c < columnCount; c++)
                  Expanded(
                    child: Text(
                      c < table.rows[r].length ? table.rows[r][c] : '',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: Zm5Text.captionSm,
                        color: _toneColor(zc, _toneAt(table, r, c)),
                      ),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final zc = context.zc;
    return Padding(
      padding: const EdgeInsets.all(12),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: _kDetailScrollMaxHeight),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (detail.summary != null && detail.summary!.isNotEmpty) ...[
                Text(
                  detail.summary!,
                  style: TextStyle(
                    fontSize: Zm5Text.caption,
                    fontWeight: FontWeight.w500,
                    color: zc.muted,
                  ),
                ),
                const SizedBox(height: Gaps.sm),
              ],
              for (final g in detail.groups) ...[
                Text(
                  g.title,
                  style: const TextStyle(fontSize: Zm5Text.caption, fontWeight: FontWeight.w500),
                ),
                const SizedBox(height: Gaps.xs),
                if (g.table != null)
                  _detailTable(context, zc, g.table!)
                else
                  for (final r in _rowsDoneLast(g.rows))
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 1.5),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(r.label, style: const TextStyle(fontSize: Zm5Text.caption)),
                          ),
                          Text(
                            r.value,
                            style: TextStyle(
                              fontSize: Zm5Text.caption,
                              fontWeight: FontWeight.w500,
                              color: _toneColor(zc, r.tone),
                            ),
                          ),
                          if (r.copy != null)
                            Padding(
                              padding: const EdgeInsets.only(left: 4),
                              child: zm5IconButton(
                                tooltip: '复制',
                                icon: Icons.copy,
                                size: 14,
                                onPressed: () async {
                                  await Clipboard.setData(
                                    ClipboardData(text: r.copy!),
                                  );
                                  if (!context.mounted) return;
                                  showTopToast(context, '已复制');
                                },
                              ),
                            ),
                        ],
                      ),
                    ),
                const SizedBox(height: Gaps.sm),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
