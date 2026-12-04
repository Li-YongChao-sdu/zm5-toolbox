/// 「获得了什么」的工具入口（**任务日志规则**，见 `docs/STYLE.md` §9）。
///
/// 解析与排版本体在 `domain/gain_entries.dart`（2026-11-12 下移 —— 背包页也要用，
/// 而 `ui/` 不许 import `tasks/`，arch A7）。本文件保留 re-export，任务里
/// `import 'gain_log.dart'` 的调用零改动；[ClaimTally] 是任务侧的回执统计，留在这里。
library;

import '../domain/gain_entries.dart';

export '../domain/gain_entries.dart';

/// 领取回执：**发出几条领取、其中几条真的回了奖励**。
///
/// 后台队列靠它判「领取有没有生效」：`sent > 0 && gave == 0` = 这一趟等于白跑
/// （本地倒计时抢跑几秒 / 服务端认为已领）。任务据此返回 `TaskResult.fail`，
/// 后台会暂停标红等你处理，而不是一遍遍静默重领。
class ClaimTally {
  int sent = 0;
  int gave = 0;

  /// 记一条领取回包。[rewardInBody] = 奖励记在别的字段里（如采集的 `collectData`）。
  void add(Object? resp, {bool rewardInBody = false}) {
    sent++;
    if (rewardInBody || responseGaveReward(resp)) gave++;
  }

  /// 领了却一条奖励都没回 —— 领取未生效。
  bool get allSilent => sent > 0 && gave == 0;

  /// 部分没回奖（不算失败，日志提示）。
  bool get partlySilent => gave > 0 && gave < sent;
}
