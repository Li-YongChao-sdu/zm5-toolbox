import 'package:flutter/material.dart';

import '../../../tasks/task.dart';
import '../../theme.dart';
import '../../window_size.dart';
import '../dialogs/anchored_popup.dart';
import '../tag.dart';

/// 状态芯片：渲染 `eval.chipText`（`状态词 · 后缀`），按态配色 + 图标。
///
/// 四态：可执行（绿）/ 已完成（蓝，对勾）/ **待完成（黄，沙漏）** / 不可执行（红，禁行）。
/// **被省略的长原因**不再挂 Tooltip（手机上长按才出，不直观），改成**点一下**芯片
/// 弹出全文小浮层（用户 2026-10-20：日常界面状态栏显示不全，要能点开看）。
///
/// 对外可见（不 `_` 前缀）以便 `test/ui/daily_page_test.dart` 直接验证待完成的配色 / 图标。
class StatusChip extends StatelessWidget {
  const StatusChip({super.key, required this.eval});

  final ExecutabilityResult eval;

  @override
  Widget build(BuildContext context) {
    final zc = context.zc;
    // 配色**只听 `eval.state`**（引擎给的四态身份）：先前的顺序判断会在
    // 「pending 与 reasons 同时成立」时画出黄色沙漏，而文案是红色的「不可执行」。
    final (Color color, Color bg, IconData? icon) = switch (eval.state) {
      ExecState.completed => (zc.info, zc.info.withValues(alpha: 0.14),
          Icons.check_circle),
      // 第 4 态「待完成」（黄）：今天还有没做完（活跃度差 N 点 / 在线时长不够）。
      // 图标用沙漏（别用对勾 / 禁行 —— 它既没完成、也不是「做不了」）。
      ExecState.pending => (zc.warn, zc.warn.withValues(alpha: 0.14),
          Icons.hourglass_empty),
      ExecState.executable => (zc.ok, zc.ok.withValues(alpha: 0.12), null),
      ExecState.blocked => (zc.danger, zc.danger.withValues(alpha: 0.12),
          Icons.block),
    };
    final text = eval.chipText;
    // 手机（<600dp）：状态固定单行，长原因省略（用户 2026-10-19）；
    // 桌面保持原来的「按需换行」，Windows 显示不受影响。
    final compact = MediaQuery.sizeOf(context).width < kCompactMaxWidth;
    final chip = Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(Radii.pill),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 12, color: color),
            const SizedBox(width: Gaps.xs),
          ],
          Flexible(
            child: Text(
              text,
              // **固定单行**：不可执行的长原因以前会把整行撑到三四行高
              // （用户 2026-10-19）。超长省略，点一下看全文。
              maxLines: compact ? 1 : null,
              softWrap: compact ? false : null,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: Zm5Text.micro,
                color: color,
                // 不可执行只做提示色、不加粗；其余三态都是「今天的结论」，加粗。
                fontWeight: eval.state == ExecState.blocked
                    ? null
                    : FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
    // 长原因（芯片上放不下）→ 点一下弹全文；短文案点了也没新内容，不挂手势。
    // 桌面沿用旧条件（只有不可执行的长文案才挂），手机对省略后的长文案都挂。
    final needTip =
        compact ? text.length > 8 : (!eval.executable && text.length > 10);
    if (!needTip) return chip;
    return Semantics(
      button: true,
      hint: '点一下查看完整状态',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => _showTip(context, text, color, icon),
        child: chip,
      ),
    );
  }

  /// 点一下芯片：在芯片下方弹出全文小浮层（复用「跟随点击位置的小弹层」）。
  void _showTip(
    BuildContext context,
    String text,
    Color color,
    IconData? icon,
  ) {
    final box = context.findRenderObject();
    final at = box is RenderBox
        ? box.localToGlobal(Offset(box.size.width / 2, box.size.height))
        : const Offset(160, 160);
    showAnchoredPopup<void>(
      context,
      globalPosition: at,
      estimatedHeight: 56,
      width: _tipWidth(context, text, icon),
      builder: (_) => _StatusTipPanel(text: text, color: color, icon: icon),
    );
  }

  /// 弹层宽度：按全文实测，夹到 [140, min(300, 屏宽-16)]（短文案不显太窄、长文案不溢出屏）。
  double _tipWidth(BuildContext context, String text, IconData? icon) {
    var w = _textWidth(
      text,
      const TextStyle(fontSize: Zm5Text.micro, fontWeight: FontWeight.w500),
    );
    if (icon != null) w += 14 + Gaps.xs;
    final maxW = (MediaQuery.sizeOf(context).width - 16).clamp(140.0, 300.0);
    return w.clamp(140.0, maxW);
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
}

/// 状态芯片「点一下」弹出的全文小浮层：图标（若有）+ 完整状态文案（按态着色）。
///
/// 内容超高（极少见的超长原因）则内部滚动，不改变字号 / 配色 / 行距。
class _StatusTipPanel extends StatelessWidget {
  const _StatusTipPanel({required this.text, required this.color, this.icon});

  final String text;
  final Color color;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: const BoxConstraints(maxHeight: 240),
      child: SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 14, color: color),
                const SizedBox(width: Gaps.xs),
              ],
              Flexible(
                child: Text(
                  text,
                  style: TextStyle(
                    fontSize: Zm5Text.micro,
                    color: color,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 「已完成」小片（方案步骤行用；判定与右栏一致）。
class CompletedChip extends StatelessWidget {
  const CompletedChip({super.key});

  @override
  Widget build(BuildContext context) =>
      Zm5Tag('已完成', color: context.zc.info, bold: true);
}
