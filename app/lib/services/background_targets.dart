/// 把 Job 的目标解析成「账号 · 存档 · 方案」——后台队列与一键页共用这一处。
library;

import '../domain/account.dart';
import '../domain/job.dart';
import '../domain/plan.dart';

/// 一个解析后的 Job 目标。
class ResolvedJobTarget {
  const ResolvedJobTarget({
    required this.account,
    required this.slot,
    required this.plan,
  });

  final Account account;
  final SlotInfo slot;
  final SlotPlan plan;

  String get key => '${account.id}|${slot.index}|${plan.id}';
}

/// 解析目标：账号 / 槽 / 方案不存在的跳过；空清单也保留（由调用方决定是否跑）。
List<ResolvedJobTarget> resolveJobTargets(Job job, List<Account> accounts) {
  final byId = <String, Account>{for (final a in accounts) a.id: a};
  final out = <ResolvedJobTarget>[];
  final seen = <String>{};
  for (final t in job.targets) {
    final a = byId[t.accountId];
    if (a == null) continue;
    final s = a.slotOrNull(t.slot);
    if (s == null || s.status == 0) continue;
    SlotPlan? p;
    for (final x in s.plans) {
      if (x.id == t.planId) p = x;
    }
    if (p == null) continue;
    final r = ResolvedJobTarget(account: a, slot: s, plan: p);
    if (seen.add(r.key)) out.add(r);
  }
  return out;
}
