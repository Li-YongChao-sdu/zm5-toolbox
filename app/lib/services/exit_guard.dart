/// 关闭程序 / 退出登录前的**后台任务**清单。
///
/// **纯读内存**（后台队列 + 定时方案状态），不发任何请求、不落盘 —— 关闭路径上
/// 不能再依赖网络或磁盘。
///
/// 2026-11-09 用户拍板：**不再评估方案里的「未完成任务」**。旧实现会拿当前账号
/// 当前档的方案逐步骤跑一遍可执行性规则，既慢又容易被误读成「这些任务必须现在做」；
/// 退出提示只回答一件事：还有哪些后台任务会被停掉。
library;

import '../data/repos.dart';
import '../domain/account.dart';
import 'background_service.dart';

/// 一个账号（或关闭程序时全部账号）的后台任务清单。
class UnfinishedWork {
  const UnfinishedWork({this.backgroundJobs = const <String>[]});

  /// 还有定时/候领/循环安排的任务名（已去重）。
  final List<String> backgroundJobs;

  /// 给弹窗正文用的人话清单；空清单返回空串。
  String get summary => backgroundJobs.isEmpty
      ? ''
      : '后台任务：${backgroundJobs.join('、')}';
}

/// 关闭 / 退出前的后台任务检测。
class ExitGuard {
  ExitGuard({required this.repos, required this.background});

  /// 定时方案的目标账号在这里查（`Job.targets`）。
  final JsonRepos repos;

  /// 后台队列 + 定时方案状态（唯一数据源）。
  final BackgroundService background;

  /// 某个账号的后台任务：队列项 + 目标含该账号的定时方案。
  UnfinishedWork forAccount(Account a) =>
      UnfinishedWork(backgroundJobs: List<String>.unmodifiable(_names(a.id)));

  /// 关闭程序的清单：关闭会停掉**全部**账号的定时和队列，所以不按账号过滤。
  UnfinishedWork forClose() =>
      UnfinishedWork(backgroundJobs: List<String>.unmodifiable(_names(null)));

  List<String> _names(String? accountId) {
    final out = <String>[];
    final seen = <String>{};
    for (final q in background.queueItems) {
      if (accountId != null && q.accountId != accountId) continue;
      if (q.phase == BackgroundPhase.done ||
          q.phase == BackgroundPhase.disabled) {
        continue;
      }
      final name = q.title.isEmpty ? q.taskType : q.title;
      if (seen.add(name)) out.add(name);
    }
    for (final st in background.scheduleStates) {
      if (st.phase == BackgroundPhase.done ||
          st.phase == BackgroundPhase.disabled) {
        continue;
      }
      if (accountId != null) {
        final matchesPlan = st.accountId == accountId;
        final job = st.jobId == null ? null : repos.job(st.jobId!);
        final matchesJob =
            job?.targets.any((t) => t.accountId == accountId) ?? false;
        if (!matchesPlan && !matchesJob) continue;
      }
      if (seen.add(st.title)) out.add(st.title);
    }
    return out;
  }
}
