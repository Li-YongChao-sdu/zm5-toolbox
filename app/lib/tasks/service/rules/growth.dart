import '../../../core/util.dart';
import '../../daily_task.dart';
import '../../daily_task_gift.dart';
import '../../growth_blessing.dart';
import '../../liveness_reward.dart';
import '../../reward_text.dart';
import '../../tongtian_blessing.dart';

/// 成长 / 活跃类玩法的可执行性规则（按领域归位，本目录 `lib/tasks/service/rules/`）：
/// 成长之路·活跃度奖励 / 成长祝福 / 永久时装。
///
/// 六面里的四态合成由引擎统一做（见 `executability_engine.dart`）：`check` 返回非空
/// = 「不可执行 + 原因」；`pending` 返回非空 = 「待完成 + 后缀」；`isCompleted` =
/// 「已完成」；`inlineDetail` = 状态后缀那句；`fullDetail` = ⓘ 弹层详情。

/// 成长之路·活跃度奖励。
/// * **还有任务奖励没领**（`Liveness` 表里 `status==2` 的「每日登录」「神秘商店购买3次」…）
///   **或还有档位没领**（日或周任一）→ **可执行**，后缀「可领 N 条任务 · M 档」；
/// * 本周期**所有有效档位都领完了**（日档全领 && 周档全领，且现在一档都不够领）
///   且**没有可领任务** → **已完成**；
/// * 一档都不够领、但**还没全领** → **待完成（黄）：活跃度还差 N 点**
///   （N = 日/周里最近的那个档还差多少）—— 是「还没做完」，**不是「做不了」**
///   （2026-10-15 用户拍板：改成第 4 态，不再走 `check` 的不可执行）。
///   **「没有可领」不等于「已完成」**：周档领到 450 后、日档今天也领过，周 900 还没到、
///   日档明天还会刷新（bug#6）。
/// * **详情**（唯一有详情的任务）：summary = 当前活跃度 + 日/周各已领几档；
///   日/周各一组档位，每档一行（门槛点数 + 该档**奖励内容** + 已领/可领/还差 N）。
class LivenessRewardRule extends ExecutabilityRule {
  @override
  String? pending(DailyContext ctx, DailyTaskInfo task) {
    if (isCompleted(ctx, task)) return null;
    // 有可领任务 = 现在就能领，不能报「还差 N 点」（那会让灯变成黄灯、按钮变成待完成）。
    if (claimableLivenessQuestIds(ctx).isNotEmpty) return null;
    final table = ctx.tables?.call('LivenessReward');
    final ids = _claimable(ctx, table);
    if (ids == null || ids.isNotEmpty) return null;
    final gap = livenessNearestGap(
      table,
      dayPoint: asInt(ctx.everyDay['activePoint']),
      weekPoint: asInt(ctx.everyWeek['activePoint']),
      dayClaimed: claimedIds(ctx.everyDay['livenessReward']),
      weekClaimed: claimedIds(ctx.everyWeek['livenessReward']),
    );
    return gap == null ? null : '活跃度还差 $gap 点';
  }

  /// 判据 = [livenessAllDone]（**和后台续跑 `isFinished` 同一个函数**）：
  /// 没有可领任务、没有可领档位、日档与周档有效档全部已领。认不出 → 不算完成。
  @override
  bool isCompleted(DailyContext ctx, DailyTaskInfo task) =>
      livenessAllDone(ctx) ?? false;

  @override
  String? inlineDetail(DailyContext ctx, DailyTaskInfo task) {
    final quests = claimableLivenessQuestIds(ctx).length;
    final ids = _claimable(ctx, ctx.tables?.call('LivenessReward'));
    final tiers = (ids != null && ids.isNotEmpty) ? ids.length : 0;
    if (quests == 0 && tiers == 0) return null;
    if (quests > 0 && tiers > 0) return '可领 $quests 条任务 · $tiers 档';
    return quests > 0 ? '可领 $quests 条任务' : '可领 $tiers 档';
  }

  /// 有 ⓘ 详情 = `LivenessReward` 表是 Map，且有可生成行的档位
  /// （与 [fullDetail] 里 `_tierGroup` 的行生成条件一致：日/周任一类有有效档即可）。
  @override
  bool hasDetail(DailyContext ctx, DailyTaskInfo task) {
    final table = ctx.tables?.call('LivenessReward');
    if (table is! Map) return false;
    return livenessTiers(table, 0).isNotEmpty ||
        livenessTiers(table, 1).isNotEmpty;
  }

  @override
  TaskDetail? fullDetail(DailyContext ctx, DailyTaskInfo task) {
    final table = ctx.tables?.call('LivenessReward');
    if (table is! Map) return null;
    final dayPoint = asInt(ctx.everyDay['activePoint']);
    final weekPoint = asInt(ctx.everyWeek['activePoint']);
    final dayClaimedIds = claimedIds(ctx.everyDay['livenessReward']);
    final weekClaimedIds = claimedIds(ctx.everyWeek['livenessReward']);
    final day = _tierGroup(ctx, table, 0, dayPoint, dayClaimedIds);
    final week = _tierGroup(ctx, table, 1, weekPoint, weekClaimedIds);
    if (day.rows.isEmpty && week.rows.isEmpty) return null;
    // summary 里补「日/周各已领几档」：一条任务同时管天礼包和周礼包，只说点数看不出
    // 是哪一半没做完（用户 2026-10-25 报「周礼包领完就提示已完成」，这里给个对照）。
    final dayTiers = livenessTiers(table, 0);
    final weekTiers = livenessTiers(table, 1);
    final dayClaimed = dayTiers
        .where((r) => dayClaimedIds.contains(asInt(r['id'])))
        .length;
    final weekClaimed = weekTiers
        .where((r) => weekClaimedIds.contains(asInt(r['id'])))
        .length;
    // 今日任务：可见性 = 官方 `GrowthActiveView.createItem` 那套
    // （等级 / 副本通关 / 前置任务 / 等级上限，或存档已有这条任务，见
    // `livenessTaskVisible`）。**存档里没有记录的也不列** —— 官方 `Item.update`
    // 把「没数据」当「完成」（文案「完成」+ 打勾、不给按钮），界面上根本不会出现
    // 「未开始」这种行（用户 2026-10-25 报「怎么显示一堆未开始的」就是这个）。
    // 每条都带积分，这样能一眼看出「再做哪几条能凑到下一档」。
    final tasks = livenessTasks(ctx.tables?.call('Liveness'))
        .where((t) => livenessTaskVisible(ctx, t))
        .where((t) => ctx.questMap.containsKey(t.id))
        .toList(growable: false);
    final taskRows = <DetailRow>[];
    var doneTasks = 0;
    var donePoints = 0;
    for (final t in tasks) {
      final q = ctx.questMap[t.id];
      final status = q is Map ? asInt(q['status']) : 0;
      if (status == 3) {
        doneTasks++;
        donePoints += t.points;
      }
      final label =
          '${t.describe.isEmpty ? t.name : t.describe} · +${t.points} 点';
      taskRows.add(
        DetailRow(
          label,
          switch (status) {
            3 => '已完成',
            2 => '可领',
            1 => '进行中',
            _ => '未开始',
          },
          switch (status) {
            3 => DetailTone.done,
            2 => DetailTone.claimable,
            1 => DetailTone.gap,
            _ => DetailTone.plain,
          },
        ),
      );
    }
    final taskGroup = taskRows.isEmpty
        ? null
        : DetailGroup(
            '今日任务（$doneTasks/${tasks.length} · +$donePoints 点）',
            taskRows,
          );
    // 「可领 N 条任务」放进 summary：任务那几条的奖励也得跑一趟才领得到（2026-10-25）。
    final claimableTasks = claimableLivenessQuestIds(ctx).length;
    return TaskDetail(
      <DetailGroup>[
        ?taskGroup,
        if (day.rows.isNotEmpty) day,
        if (week.rows.isNotEmpty) week,
      ],
      summary:
          '日 $dayPoint 点 / 周 $weekPoint 点 · '
          '日 $dayClaimed/${dayTiers.length} · 周 $weekClaimed/${weekTiers.length}'
          '${claimableTasks > 0 ? ' · 可领 $claimableTasks 条任务' : ''}',
    );
  }

  /// 一类档位（日/周）的一行行详情：已领 → 灰蓝；够领 → 绿「可领」；不够 → 黄「还差 N」。
  /// 每行左侧在门槛前补该档**奖励内容**（`LivenessReward` 行自带的 `type/subType/count`）。
  DetailGroup _tierGroup(
    DailyContext ctx,
    Map table,
    int type,
    int point,
    Set<int> claimed,
  ) {
    final rows = <DetailRow>[];
    for (final r in livenessTiers(table, type)) {
      final id = asInt(r['id']);
      final threshold = asInt(r['activePoint']);
      final String value;
      final DetailTone tone;
      if (claimed.contains(id)) {
        value = '已领';
        tone = DetailTone.done;
      } else if (point >= threshold) {
        value = '可领';
        tone = DetailTone.claimable;
      } else {
        value = '还差 ${threshold - point}';
        tone = DetailTone.gap;
      }
      // 该档**奖励内容**；缺表 / 缺字段 → 只给门槛（不编）。
      final reward = rewardText(r, itemName: ctx.itemName, tables: ctx.tables);
      rows.add(
        DetailRow(
          reward == null ? '$threshold 点' : '$threshold 点 · $reward',
          value,
          tone,
        ),
      );
    }
    return DetailGroup(type == 0 ? '日档位' : '周档位', rows);
  }

  List<int>? _claimable(DailyContext ctx, Object? table) =>
      claimableLivenessIds(
        table,
        dayPoint: asInt(ctx.everyDay['activePoint']),
        weekPoint: asInt(ctx.everyWeek['activePoint']),
        dayClaimed: claimedIds(ctx.everyDay['livenessReward']),
        weekClaimed: claimedIds(ctx.everyWeek['livenessReward']),
      );
}

/// 成长祝福（`scene.questHandler.commitQuest {qId: GrowthHelper[1].buffTaskId}`）：
/// * 🔴 **不可执行** —— 已超过建档后的祝福领取窗口；缺建档时间时不推测过期。
/// * 🔵 **已完成** —— 存档 `info.quest[qId].status == 3`（**服务端说了算**）；
/// * 🟢 **可执行** —— 还没领到（`status == 2` 或服务端还没下发该任务）。
/// * **不做 ⓘ 详情**（一句「已领 / 未领」说得清）。
///
/// **不猜**：读不到 `GrowthHelper` 行（缺表）→ qId 取不到，按「未完成」处理、不拦。
class GrowthBlessingRule extends ExecutabilityRule {
  @override
  String? check(DailyContext ctx, DailyTaskInfo task) =>
      growthBlessingExpired(ctx, ctx.tables) == true ? '活动已结束' : null;

  @override
  bool isCompleted(DailyContext ctx, DailyTaskInfo task) =>
      growthBlessingClaimed(ctx, ctx.tables);
}

/// 永久时装（`dailyTask` 面板）：
/// * 🟡 **待完成** —— 今天**已签到**、在线任务仅 `status==1`（在线时长没够），
///   且一时没有可领的（能算出来就给后缀「在线还差 N 分钟」，算不出退回「在线时长不足」）；
/// * 🟢 **可执行** —— 今天**可签到**（后缀「今日可签到」），或在线任务 `status==2`
///   （后缀「可领在线奖励」）；
/// * 🔵 **已完成** —— 今天**已签到**且在线任务 `status==3`（后缀「今日已签到，在线已领」）；
/// * 🔴 **不可执行** —— 存档没有 `info.dailyTaskSpecial`（面板未开）→「未开启每日任务」；
///   或算得出截止时间且已过期 →「活动已结束」。
/// * **详情**（ⓘ）：面板剩余时间、今日签到、在线奖励，以及 `DailyTaskReward`
///   6 档各自的「已领 / 可领 / 未达成」。**四态结论不变** —— 阶段奖励只进详情，
///   不参与绿 / 黄 / 蓝 / 红判定。
///
/// 在线 `status` 走**本地推导**（`onlineSyncedAt` + `serverTime`，官方
/// `OnlineTaskCmd` 的本地倒计时同源，见 `daily_task_gift.dart`）。
/// **不猜**：算不出截止时间（缺 `DailyTaskHelper` / `startTime`）→ 不按过期拦。
class DailyTaskGiftRule extends ExecutabilityRule {
  @override
  String? check(DailyContext ctx, DailyTaskInfo task) {
    if (ctx.dailyTaskSpecial is! Map) return '每日任务未开';
    if (dailyTaskExpired(ctx) == true) return '活动已结束';
    return null;
  }

  @override
  bool isCompleted(DailyContext ctx, DailyTaskInfo task) {
    // 今天还能签到 → 还有活干，不能叫「已完成」。
    if (dailyTaskCanSignIn(ctx) != false) return false;
    return dailyOnlineQuestStatusDerived(ctx) == 3;
  }

  @override
  String? pending(DailyContext ctx, DailyTaskInfo task) {
    // 与 `check` 同一道过期门（同一来源 `dailyTaskExpired`，P4 单一来源）：
    // 活动已结束 = 玩法不存在，再报「还差 N 分钟」会误导用户以为今天还能攒。
    // 过期判据是官方口径：`DailyTaskManager.as:137-139` `overTime = startTime + continueTime`。
    if (dailyTaskExpired(ctx) == true) return null;
    if (isCompleted(ctx, task)) return null;
    if (dailyTaskCanSignIn(ctx) != false) return null; // 还能签到 → 可执行
    final online = dailyOnlineQuestStatusDerived(ctx);
    if (online == 2) return null; // 在线奖励可领 → 可执行
    if (online == 1) {
      // 还差 N 分钟能算出来就给数字；算不出（缺表 / 缺进度 / 缺锚点）退回定性说法
      // （**不猜**具体分钟数）。
      final gap = dailyOnlineGapMinutesDerived(ctx);
      return gap == null ? '在线时长不足' : '还差 $gap 分钟';
    }
    return null;
  }

  @override
  String? inlineDetail(DailyContext ctx, DailyTaskInfo task) {
    if (isCompleted(ctx, task)) return null;
    if (dailyTaskCanSignIn(ctx) == true) return '可签到';
    if (dailyOnlineQuestStatusDerived(ctx) == 2) return '可领在线奖励';
    return null;
  }

  /// 有面板数据就有详情（三条现状 + 6 档进度奖励）。
  @override
  bool hasDetail(DailyContext ctx, DailyTaskInfo task) =>
      ctx.dailyTaskSpecial is Map;

  @override
  TaskDetail? fullDetail(DailyContext ctx, DailyTaskInfo task) {
    final d = ctx.dailyTaskSpecial;
    if (d is! Map) return null;
    final exp = dailyTaskExpOf(d);
    final money = asInt(d['dailyTaskMoney']);

    final remain = dailyTaskRemainDays(ctx);
    final canSign = dailyTaskCanSignIn(ctx);
    final rows = <DetailRow>[
      DetailRow(
        '面板剩余',
        remain == null ? '算不出' : (remain <= 0 ? '已结束' : '$remain 天'),
      ),
      DetailRow(
        '今日签到',
        canSign == null ? '判不了' : (canSign ? '可签到' : '已签到'),
        canSign == true
            ? DetailTone.claimable
            : (canSign == false ? DetailTone.done : DetailTone.plain),
      ),
      _onlineRewardRow(ctx),
    ];

    final tiers = dailyTaskStageRewardsOf((t) => ctx.tables?.call(t));
    final tierRows = <DetailRow>[
      for (final tier in tiers)
        DetailRow(
          tier.coinAmount > 0
              ? '累计 ${tier.id} · 玉珠×${tier.coinAmount}'
              : '累计 ${tier.id}',
          dailyTaskStageClaimed(d, tier.id)
              ? '已领'
              : (exp >= tier.id ? '可领' : '未达成'),
          dailyTaskStageClaimed(d, tier.id)
              ? DetailTone.done
              : (exp >= tier.id ? DetailTone.claimable : DetailTone.gap),
        ),
    ];
    return TaskDetail(<DetailGroup>[
      DetailGroup('面板', rows),
      if (tierRows.isNotEmpty) DetailGroup('进度奖励', tierRows),
    ], summary: '进度 $exp${money > 0 ? ' · 玉珠 $money' : ''}');
  }

  DetailRow _onlineRewardRow(DailyContext ctx) {
    final status = dailyOnlineQuestStatusDerived(ctx);
    if (status == 3) return const DetailRow('在线奖励', '已领', DetailTone.done);
    if (status == 2) return const DetailRow('在线奖励', '可领', DetailTone.claimable);
    if (status == 1) {
      final gap = dailyOnlineGapMinutesDerived(ctx);
      return DetailRow(
        '在线奖励',
        gap == null ? '未达成' : '还差 $gap 分钟',
        DetailTone.gap,
      );
    }
    return const DetailRow('在线奖励', '未达成', DetailTone.gap);
  }

  @override
  DateTime? nextCheckAt(DailyContext ctx, DailyTaskInfo task) {
    if (dailyTaskExpired(ctx) == true) return null;
    if (isCompleted(ctx, task)) return null;
    return dailyOnlineNextCheckAt(ctx);
  }
}

/// 通天祝福（`scene.giftHandler.getTongTianBuff`，**一次性**）：
/// * 🔵 **已完成** —— `info.gift` / `everyDaySetting.gift` / `everyWeekSetting.gift`
///   任一含 `Common.tongtianBuffGiftId`（官方 `GiftBagManager.initData` 三处并）；
/// * 🔴 **不可执行** —— 缺 `Common.tongtianBuffGiftId`（「缺通天祝福配置」）；
/// * 🟢 **可执行** —— 其余情况。
/// * **不做 ⓘ 详情**（一句话说得清）。
class TongtianBlessingRule extends ExecutabilityRule {
  TongtianBlessingRule();

  @override
  bool isCompleted(DailyContext ctx, DailyTaskInfo task) =>
      tongtianClaimed(ctx, ctx.tables);

  @override
  String? check(DailyContext ctx, DailyTaskInfo task) =>
      tongtianGiftId(ctx.tables?.call('Common')) == null ? '缺通天祝福配置' : null;
}
