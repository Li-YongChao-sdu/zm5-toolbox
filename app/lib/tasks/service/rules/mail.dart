import '../../daily_task.dart';

/// 邮件领取的可执行性规则（按领域归位，本目录 `lib/tasks/service/rules/`）。

/// 邮件：**没有带附件的邮件** → **不可执行：无邮件可领**（用户拍板）。
/// 注意统计的是**有附件**的邮件（`subType != ""`），不是全部邮件——
/// 全是无附件邮件时，跑任务也领不到东西。
class MailGateRule extends ExecutabilityRule {
  @override
  String? check(DailyContext ctx, DailyTaskInfo task) {
    final p = ctx.panel;
    if (p == null) return null; // 没进档、没补拉 → 不拦
    return p.mailWithAttachmentCount == 0 ? '无邮件可领' : null;
  }
}

/// 邮件后缀：有几封**带附件**的邮件等着领（`panel.mailWithAttachmentCount`）。
/// 没进档（panel 为 null）/ 为 0 → 不说。
class MailDetailRule extends ExecutabilityRule {
  @override
  String? inlineDetail(DailyContext ctx, DailyTaskInfo task) {
    final n = ctx.panel?.mailWithAttachmentCount ?? 0;
    return n > 0 ? '有 $n 封待领' : null;
  }
}
