import '../../../domain/wash.dart';
import 'memo_rule.dart';

/// 单池洗练的「今天还有没有免费次数」判定（任务库 / 模板行只看这个）。
///
/// 羽毛 / 法宝 / 符魂三条规则的判断顺序与文案完全一致，只是两句兜底
/// 文案各自不同，所以用参数传进来：
/// * 读不到额度 → [unknownBlocked]（羽毛 / 法宝「免费次数未读取」，符魂「配置未加载」）；
/// * 这一级额度是 0 → 「VIP N 才有免费次数」（N 按 [vipTable] 的 [totalField] 现算），
///   查不到 N → [noQuotaFallback]（羽毛 / 法宝「今日免费次数已用尽」，符魂「配置未加载」）；
/// * 今天已用完 → 「今日免费次数已用尽」；
/// * 还有 → 「剩 N 次免费」。
///
/// 调用方仍要自己先挡「VIP 表为 null → 配置未加载」，本函数不改变那条路径。
RuleStatus washQuotaStatus({
  required WashFreeStatus free,
  required Object? vipTable,
  required String totalField,
  String unknownBlocked = '免费次数未读取',
  String noQuotaFallback = '今日免费次数已用尽',
}) {
  if (!free.known) {
    return (
      known: true,
      completed: false,
      blocked: unknownBlocked,
      inline: null,
    );
  }
  if (free.total <= 0) {
    // 这一级没有额度 = VIP 等级不够，提示几级起有。
    final minLevel = washMinVipLevelFor(vipTable, totalField);
    return (
      known: true,
      completed: false,
      blocked: minLevel == null ? noQuotaFallback : 'VIP$minLevel 才有免费次数',
      inline: null,
    );
  }
  if (free.left <= 0) {
    return (known: true, completed: false, blocked: '今日免费次数已用尽', inline: null);
  }
  return (
    known: true,
    completed: false,
    blocked: null,
    inline: '剩 ${free.left} 次免费',
  );
}

/// 单池洗练的收尾判定：没找到对象 / 全部达标 / 次数用尽 / 剩 N 次免费。
///
/// [present] = 配置里在当前存档找得到的对象数；[noMatchBlocked] = 一个都找不到时
/// 那句原因（各系统文案不同：羽毛「找不到羽毛」、法宝「找不到法宝」、
/// 符魂「找不到灵符」）；[allMet] = 找到的对象是否全部达标。
///
/// 羽毛还有个「词条已全部锁定」分支，优先级高于「全部达标」，由调用方在
/// 调用本函数之前先判掉，不放在这里。
RuleStatus washProgressStatus({
  required int present,
  required String noMatchBlocked,
  required bool allMet,
  required WashFreeStatus free,
}) {
  if (present == 0) {
    return (
      known: true,
      completed: false,
      blocked: noMatchBlocked,
      inline: null,
    );
  }
  if (allMet) {
    return (known: true, completed: true, blocked: null, inline: '全部达标');
  }
  if (free.left <= 0) {
    return (known: true, completed: true, blocked: null, inline: '今日次数已用尽');
  }
  return (
    known: true,
    completed: false,
    blocked: null,
    inline: '剩 ${free.left} 次免费',
  );
}
