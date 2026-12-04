import '../../../domain/forum_signin.dart';
import '../../daily_task.dart';

/// 社交类玩法（联盟捐献 / 论坛群组签到）的可执行性规则（按领域归位，
/// 本目录 `lib/tasks/service/rules/`）。

/// 联盟捐献：**不在联盟里 → 不可执行**（原因用任务自己声明的 `blocked`）。
///
/// 官方 `FunctionOpenManager.isOpenByVo` 只在「已在联盟」时免去 `union` 的副本/等级门槛
///（`function_open_catalog.dart` 同款）；没入盟也捐不了 —— 所以要显式表态，免得被
/// 等级门槛那串原因盖过去。
class UnionMemberRule extends ExecutabilityRule {
  @override
  String? check(DailyContext ctx, DailyTaskInfo task) {
    if (ctx.inUnion) return null;
    final blocked = task.statusCopy?.blocked;
    return (blocked != null && blocked.isNotEmpty) ? blocked : '未加入联盟';
  }
}

/// 论坛群组签到（4399「上古天帝篇」群组，tagid=83193）。
///
/// * 账号**没有网页登录态**（`webCookies` 空）→ **不可执行：网页登录态失效**；
/// * **当日状态记录**里今天已签 → **已完成**，后缀「连续 N 天」（记录由任务跑成功时
///   写入本机，见 `services/forum_signin_record.dart`；不额外读服务端）；
/// * 其余 → 可执行。
class ForumSigninRule extends ExecutabilityRule {
  @override
  String? check(DailyContext ctx, DailyTaskInfo task) {
    if (!ctx.hasWebLogin) return '网页未登录';
    return null;
  }

  @override
  bool isCompleted(DailyContext ctx, DailyTaskInfo task) {
    final r = _day(ctx);
    return r != null && r.signed;
  }

  @override
  String? inlineDetail(DailyContext ctx, DailyTaskInfo task) {
    final r = _day(ctx);
    if (r != null && r.signed) return '连续 ${r.continueDay} 天';
    return null;
  }

  ForumSigninDay? _day(DailyContext ctx) {
    final id = ctx.accountId;
    if (id == null) return null;
    return ctx.forumSigninRecord?.on(id, ctx.serverTime);
  }
}
