import '../domain/mirror.dart';
import 'gain_log.dart';
import 'task.dart';

/// 邮件：领取有附件的邮件（**官方「领附件」= 删邮件**，不可逆，用户已知并接受）。
///
/// 官方 `MailProxy.getRewardAndRemoveMail`（`MailProxy.as:35-39`）：
/// `getAndRemoveMail {mailId}`；「有附件」= `vo.subType != ""`
/// （`MailListView.setData:168`）。列表为空 = 「无邮件可领」（等同已完成，不算失败）。
const String _routeAll = 'scene.mailHandler.getAllMail';
const String _routeClaim = 'scene.mailHandler.getAndRemoveMail';
const List<String> _routes = <String>[_routeAll, _routeClaim];

class MailTask implements Task {
  @override
  TaskInfo get info => const TaskInfo(
        type: 'mail',
        title: '邮件',
        description: '只领有附件的邮件；领取后邮件会被删除（不可恢复）',
        group: '每日',
        sub: '每日领取',
        routes: _routes,
        // 附件在 getAllMail 回包里（事前不知道）。
        bagRewards: BagRewards.deferred(),
        statusCopy: TaskStatusCopy(
          // 可执行后缀（`有 N 封待领`）由详情规则给（mailDetail）。
          done: '附件已领完',
          blocked: '无邮件可领',
        ),
        params: <TaskParam>[],
      );

  @override
  Future<TaskResult> run(TaskContext ctx) async {
    final body = successBodyOf(await call(ctx, _routeAll));
    if (body == null) return TaskResult.fail('邮件列表获取失败');
    final ids = mailIdsToClaim(body);
    if (ids.isEmpty) return const TaskResult.ok('无邮件可领');

    for (final id in ids) {
      await call(ctx, _routeClaim, <String, Object?>{'mailId': id});
    }
    // 「领到了什么」由 `TaskContext.request` 单点累加（`ctx.gainedSummary`）——
    // 与其它任务同一套文案（道具查名、币类并成 `+N`）。
    final got = ctx.gainedSummary;
    final detail = got == null ? '' : '：$got';
    if (ctx.failures.isNotEmpty) {
      return TaskResult.fail('${ctx.summarize()}$detail');
    }
    return TaskResult.ok('领取 ${ids.length} 封$detail');
  }
}

/// 有附件（`subType` 非空字符串）的邮件 id（`MailVo.id`）。
List<Object> mailIdsToClaim(Map<String, Object?> body) {
  final mails = body['mails'];
  if (mails is! List) return const <Object>[];
  final out = <Object>[];
  for (final m in mails) {
    if (m is! Map) continue;
    final sub = m['subType'];
    if (sub is String && sub.isNotEmpty) {
      final id = m['id'];
      if (id != null && '$id'.isNotEmpty) out.add(id);
    }
  }
  return out;
}

/// 把回包 `give[]` 说成人话：`宝石结晶×5、灵魂+500`。
///
/// **统一走 [gainsOfResponse]**（`tasks/gain_log.dart` 那套单点收口）：道具查
/// [nameOf]（查不到退回 id），币/经验类合并成 `+N`。这里只是包一层，
/// 让「邮件」与其它任务的措辞一模一样；形状不像 → 空串。
String describeGive(Map<String, Object?>? body, String? Function(String)? nameOf) =>
    gainsOfResponse(body, itemName: nameOf) ?? '';
