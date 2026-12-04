/// 「累计在线时长」型任务的**唯一进度模型**（2026-10-17 立规）。
///
/// ## 它解决什么
/// 「在线满 N 分钟可领」这类任务，**服务端不每秒推送进度** —— 官方做法是：
/// 读一次服务端给的 `progress` 当**底数**，之后客户端**自己往上倒计时**
/// （官方 `com/ywxgame/controller/OnlineTaskCmd.as:39-44`：`time = targetNum −
/// progress[targetId]`，再 `createDownTime` 本地推进）。**不轮询服务器**。
///
/// 我们照做：**快照（上次读到的 progress + 那一刻的服务器时间）+ 本地流逝** → 纯函数求值。
/// 好处：① 永远算得出「还差几分钟」（不用退化成笼统的"时长不足"）；② 不新增读取路由。
///
/// ## 谁走这条路（硬规则，见 `docs/TASK-FACES.md`）
/// **凡配置 `taskType==27`（`targetNum` 单位是秒）的累计型任务，一律走本模型；
/// 禁止任何任务 / 规则自己再写第二套推导。** 目前实际存在：
/// * `OnlineReward`（taskClass 96，周末在线奖励 `960001..960005`）；
/// * `DailyTask`（taskClass 97，永久时装在线 `970002`）；
/// * `HolidayWelfareTask`（taskClass 95，"累计在线 15 分钟" `9552001/9553001/9554001`）；
/// * `GrowthChallengeTask`（taskClass 83，`839001`）。
///
/// 本文件**不绑定任何具体任务 id**：只吃「配置行的 `targetId/targetNum`」+「该任务的快照」，
/// 所以新任务接进来零改动。
library;

import '../../core/util.dart';

/// **一份进度快照**：某任务上次被服务端下发时的 `progress` 字典 + **那一刻的服务器时间**。
///
/// 由数据层（`services/save_state`）在「进档」和「回包真的带来新进度」时记录，
/// 读不到 / 空 → **保留旧的**（防被无关回包擦掉）。见 [SaveState.progressSnaps]。
class QuestProgressSnapshot {
  const QuestProgressSnapshot(this.progress, this.at);

  /// 服务端 `quest[id].progress` 字典（键 = `targetId`，值 = 累计秒数）。
  final Map<Object?, Object?> progress;

  /// 这份进度对应的**服务器时刻**（本地据此按流逝秒数往前推）。
  final DateTime at;
}

/// 是否「累计在线时长」型：官方 `taskType==27`，且 `targetNum>0`（秒）。
/// （`targetNum==0` 的是累计档 —— 如 `960006`「累计领 5 档」，没有时间差可算。）
bool isTimeAccumulating(int taskType, int targetNum) =>
    taskType == 27 && targetNum > 0;

/// 快照里 `targetId` 对应的**累计秒数**；快照缺 / 键缺 → null（不猜）。
int? snapshotSec(QuestProgressSnapshot? snap, int targetId) {
  if (snap == null) return null;
  final v = snap.progress[targetId] ?? snap.progress['$targetId'];
  return v == null ? null : asInt(v);
}

/// 领取到点的**漂移余量**（见 [derivedStatus] 的注释）。
///
/// 「在线满 N 秒可领」的到点时刻是**本地按快照 + 流逝推出来的**，与服务器真正翻
/// `status` 的时刻差几秒很正常（快照落地的本机钟、系统校时、回包延迟都会带来偏差）。
/// 抢跑的代价是发一条注定被拒的领取 —— 回包没有奖励 → 任务报「领取未生效」。
/// 所以**到点判定**与**下次时刻**统一加这 5 秒：宁可晚 5 秒领，也不要白发一条包。
const Duration kClaimMargin = Duration(seconds: 5);

/// 推导累计秒数（**不封顶**）= 快照进度 + 自快照时刻起流逝的秒数。
///
/// 快照缺 / 进度缺 → null（算不出，别编）。`targetNum<=0`（累计档）由调用方自己排除。
int? _derivedRawSec(
  QuestProgressSnapshot? snap,
  int targetId,
  DateTime serverTime,
) {
  if (snap == null) return null;
  // 快照在 = 锚点在；该 targetId 缺读数（空 progress）按 0 起算，倒计时才会随流逝下降。
  final raw = snapshotSec(snap, targetId) ?? 0;
  final elapsed = serverTime.difference(snap.at).inSeconds;
  return raw + (elapsed > 0 ? elapsed : 0);
}

/// **推导「当前累计秒数」** = 快照里的进度 + 自快照时刻起流逝的秒数，封顶 [targetNum]。
///
/// `targetNum<=0`（累计档）/ 快照缺 / 进度缺 → null（算不出，别编）。
int? derivedSec(
  QuestProgressSnapshot? snap,
  int targetId,
  int targetNum,
  DateTime serverTime,
) {
  if (targetNum <= 0) return null;
  final v = _derivedRawSec(snap, targetId, serverTime);
  if (v == null) return null;
  return v >= targetNum ? targetNum : v;
}

/// 某档「本地到点 + 领取余量」的**服务器时刻**（算不出 → null）。
///
/// 后台队列的「下次什么时候」用它，而不是 `now`：这样拿到的永远是**未来时刻**，
/// 调度器准点唤醒，不用靠 30 秒兜底反复重查。
DateTime? claimDueAt(
  QuestProgressSnapshot? snap,
  int targetId,
  int targetNum,
) {
  if (targetNum <= 0 || snap == null) return null;
  final raw = snapshotSec(snap, targetId);
  if (raw == null) return null;
  final remain = targetNum - raw;
  final base = remain < 0 ? 0 : remain;
  return snap.at.add(
    Duration(seconds: base) + kClaimMargin,
  );
}

/// **推导状态**：服务端 `status` 优先；只有 `status==1` 且推导进度已达标 → 抬成 `2`（可领）。
///
/// 只把「进行中且本地已够」抬成可领（`2`/`3` 原样）—— 与官方本地倒计时一致。
int derivedStatus(
  int rawStatus,
  QuestProgressSnapshot? snap,
  int targetId,
  int targetNum,
  DateTime serverTime,
) {
  if (rawStatus != 1) return rawStatus;
  if (targetNum <= 0) return rawStatus;
  final p = _derivedRawSec(snap, targetId, serverTime);
  // 到点 = 达到**门槛 + 领取余量**（见 [kClaimMargin]）：早这几秒去领也会被服务端拒。
  if (p != null && p >= targetNum + kClaimMargin.inSeconds) return 2;
  return rawStatus;
}

/// **离可领还差多少分钟**（向上取整）。累计档 / 算不出 → null。
///
/// 这是给状态后缀用的**确定数字**来源 —— 只要能推导出秒数就一定有分钟数，
/// 所以「待完成」态**永远给数字**，不再退化成"在线时长不足"。
int? gapMinutes(
  QuestProgressSnapshot? snap,
  int targetId,
  int targetNum,
  DateTime serverTime,
) {
  if (targetNum <= 0) return null; // 累计档没有「时间差」可算
  final p = _derivedRawSec(snap, targetId, serverTime);
  if (p == null) return null;
  final remain = targetNum - p;
  // 已到门槛、正在等领取余量的那几秒：按「1 分钟内」说，别显示「还差 0 分钟」。
  if (remain <= 0) return 1;
  return (remain / 60).ceil();
}
