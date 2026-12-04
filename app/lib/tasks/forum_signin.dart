import '../domain/forum_signin.dart';
import 'task.dart';

/// 4399 论坛「上古天帝篇」群组签到（tagid=83193）——**任务玩法**本身。
///
/// 端点与回包解析（纯函数）在 `domain/forum_signin.dart`（[SigninOutcome] /
/// [parseSignin]）；「只读查状态 + 写当日记录」的服务编排在
/// `services/forum_signin_service.dart`。此处只剩这一条任务的动作：
///
///  * 签到：`POST kForumSigninUrl` body `sign=1&tagid=83193&_AJAX_=1`；`code==100` = 受理成功。
///  * 加入群组（未成员才需要，每账号一生一次）：`POST kForumJoinUrl` body `tagid=83193&_AJAX_=1`。
///
/// **判重不靠 `result.isSigned`**（已签后它仍是 false），而看回包
/// `result.calendarHtml` 里今天那格的 class（[parseSignin] 的 `todaySigned`）：
///  * `t_today t_signed` = 今日已签；
///  * `t_today t_unsign` = 未签（未加入群组时服务端**静默忽略**签到，
///    回包 code 仍 100，但 continueDay/totalDays=0、今天格仍 t_unsign）。
///  * 认不出今天格（回包没带 `calendarHtml`）→ **不猜**，如实失败，不发 join。
///
/// 稳态：老成员只发一条 grade-signIn；新成员首签 t_unsign → join → 再签一条。
/// 群签到没有进游戏背包的固定奖励 → [BagRewards.none]。
class ForumSigninTask implements Task {
  @override
  TaskInfo get info => const TaskInfo(
        type: 'forum_signin',
        title: '4399论坛群组签到',
        description: '凭网页登录态签到；未加入群组会自动加入一次',
        group: '每日',
        sub: '社交',
        routes: <String>[],
        bagRewards: BagRewards.none(),
        statusCopy: TaskStatusCopy(
          // 已完成后缀（`连续 N 天`）由状态规则读当日记录给（forumSignin）。
          blocked: '网页未登录',
        ),
      );

  @override
  Future<TaskResult> run(TaskContext ctx) async {
    final webPost = ctx.webPost;
    if (webPost == null) {
      return TaskResult.fail('网页登录态失效，请先在账号页登录');
    }

    Future<String> sign() => webPost(kForumSigninUrl, const <String, String>{
          'sign': '1',
          'tagid': '$kForumSigninTagid',
          '_AJAX_': '1',
        });

    String raw;
    try {
      raw = await sign();
    } on Object catch (e) {
      return TaskResult.fail('网页签到请求失败：$e');
    }
    var o = parseSignin(raw);
    if (!o.codeOk) {
      return o.loggedOut
          ? TaskResult.fail('网页登录态失效，请先在账号页登录')
          : TaskResult.fail('群组签到失败：${o.msg}');
    }
    if (o.todaySigned == true) {
      await _markSigned(ctx, o);
      return TaskResult.ok(
          '今日已签到，连续 ${o.continueDay} 天（本月累计 ${o.totalDays} 天）');
    }
    if (o.todaySigned == null) {
      // code 正常但回包没带签到日历 → 认不出今天签没签；**不猜**（P1），
      // 也不去自作主张加入群组（那会多写一次服务端状态）。
      return TaskResult.fail('签到回包没带签到日历，无法确认今日是否已签');
    }

    // t_unsign（未加入群组时服务端静默忽略签到）→ 加入（每账号一次）后再签一条。
    try {
      await webPost(kForumJoinUrl, const <String, String>{
        'tagid': '$kForumSigninTagid',
        '_AJAX_': '1',
      });
      raw = await sign();
    } on Object catch (e) {
      return TaskResult.fail('加入群组后签到失败：$e');
    }
    o = parseSignin(raw);
    if (!o.codeOk) {
      return o.loggedOut
          ? TaskResult.fail('网页登录态失效，请先在账号页登录')
          : TaskResult.fail('群组签到失败：${o.msg}');
    }
    if (o.todaySigned == true) {
      await _markSigned(ctx, o);
      return TaskResult.ok('已加入群组并签到，连续 ${o.continueDay} 天');
    }
    if (o.todaySigned == null) {
      return TaskResult.fail('加入群组后签到回包仍没带签到日历，无法确认');
    }
    return TaskResult.fail('加入群组后今日仍未签到（服务端未确认）');
  }

  /// 把「今天已签」写进**本机当日记录**（`services/forum_signin_record.dart`）——
  /// 这样不重跑任务时，状态芯片也能显示「已完成 · 连续 N 天」。
  ///
  /// **P0**：只写本机、不发任何请求（不额外读服务端）。拿不到账号 id / 记录服务 → 略过。
  Future<void> _markSigned(TaskContext ctx, SigninOutcome o) async {
    final id = ctx.daily?.accountId;
    final rec = ctx.forumSigninRecord;
    if (id == null || rec == null) return;
    await rec.mark(
      accountId: id,
      date: ctx.daily?.serverTime ?? DateTime.now(),
      continueDay: o.continueDay,
      totalDays: o.totalDays,
    );
  }
}
