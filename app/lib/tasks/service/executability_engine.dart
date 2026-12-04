import '../../domain/function_open.dart';
import '../../tasks/daily_task.dart';
import 'gate.dart';
import 'manual_run.dart';
import 'rules/activity.dart';
import 'rules/arena.dart';
import 'rules/bag_manage.dart';
import 'rules/boss.dart';
import 'rules/card_house.dart';
import 'rules/cloud_ladder.dart';
import 'rules/demon_tower.dart';
import 'rules/double11_dog.dart';
import 'rules/dragon_treasure.dart';
import 'rules/dungeon.dart';
import 'rules/dungeon_item.dart';
import 'rules/elite_daily_quest.dart';
import 'rules/fairy_feed.dart';
import 'rules/fairy_trial.dart';
import 'rules/feather_wash.dart';
import 'rules/formation_wash.dart';
import 'rules/garden.dart';
import 'rules/gem_inlay.dart';
import 'rules/generic.dart';
import 'rules/grow.dart';
import 'rules/growth.dart';
import 'rules/heart_advance.dart';
import 'rules/login_reward.dart';
import 'rules/lottery.dart';
import 'rules/magic_weapon_wash.dart';
import 'rules/mail.dart';
import 'rules/month_card.dart';
import 'rules/pet_collect.dart';
import 'rules/pet_trial.dart';
import 'rules/power_grow.dart';
import 'rules/quest.dart';
import 'rules/rune_wash.dart';
import 'rules/seasonal_claims.dart';
import 'rules/shanfa.dart';
import 'rules/shop.dart';
import 'rules/sky_tree.dart';
import 'rules/social.dart';
import 'rules/star_maze.dart';
import 'rules/treasure_shop.dart';
import 'rules/turkey_bounty.dart';
import 'rules/vip.dart';
import 'rules/wish_pool.dart';

/// 可执行性判断引擎（内置规则在构造时装载）。
///
/// 规则按**领域**拆在 `lib/tasks/service/rules/` 下（`generic` 放通用门槛，
/// 其余按玩法领域，见 `docs/STYLE.md` §1）；本文件只做**四态合成 + 规则注册**。
class ExecutabilityEngine implements ExecutabilityEngineBase {
  ExecutabilityEngine(this.catalog) {
    _registerBuiltins();
  }

  final FunctionOpenCatalogBase catalog;
  final Map<String, ExecutabilityRule> _rules = {};

  void _registerBuiltins() {
    // 通用门槛（`rules/generic.dart`）：周末 / 功能解锁 / 活动窗 / 活跃度 / 已完成 / 师徒。
    _rules['weekendOnly'] = WeekendOnlyRule(catalog);
    _rules['functionUnlock'] = FunctionUnlockRule(catalog);
    _rules['activityOpen'] = ActivityOpenRule(catalog);
    _rules['activityLevel'] = ActivityLevelRule();
    _rules['alreadyCompleted'] = AlreadyCompletedRule();
    _rules['teacherStudent'] = TeacherStudentRule();
    // 各玩法的门槛 / 详情规则（按领域分文件，见 `rules/` 目录）。
    _rules['livenessReward'] = LivenessRewardRule();
    // 精英日常任务（`rules/elite_daily_quest.dart`）：可领 / 待通关 / 名额用尽 / 接不了。
    _rules['eliteDailyQuest'] = EliteDailyRule();
    _rules['lotteryFree'] = LotteryFreeRule();
    _rules['monthCard'] = MonthCardGateRule();
    _rules['mailEmpty'] = MailGateRule();
    _rules['blackMarket'] = BlackMarketGateRule();
    // 神秘商店（`rules/shop.dart`）：额度用完 → 已完成；无货 → 不可执行；买不起 → 待完成。
    _rules['mysteryShop'] = MysteryShopGateRule();
    _rules['vipGift'] = VipGiftRule();
    _rules['climbHighFree'] = ClimbHighFreeRule();
    _rules['inUnion'] = UnionMemberRule();
    _rules['limitShop'] = LimitShopRule();
    _rules['forumSignin'] = ForumSigninRule();
    // 竞技场 / 斗宠大会（`rules/arena.dart`）：免费场次 + 报名时段。
    _rules['arenaFree'] = ArenaFreeRule();
    _rules['arenaApply'] = ArenaApplyRule();
    // 只给数字、不表态的「详情」规则（挂上它们，状态芯片才写得出进度）。
    _rules['mailDetail'] = MailDetailRule();
    _rules['monthCardDetail'] = MonthCardDetailRule();
    // 周末在线奖励 / 福禄寿（`rules/activity.dart`）。
    _rules['weekendOnline'] = WeekendOnlineRule();
    _rules['fuLuShouFree'] = FuLuShouFreeRule();
    // 龙宫寻宝（`rules/dragon_treasure.dart`）：寻宝骰子 / 走完（已领完）/ 活动未开 / 详情。
    _rules['dragonTreasure'] = DragonTreasureRule();
    // 云梯（`rules/cloud_ladder.dart`）：免费步数 / 里程碑可领 / 详情。
    _rules['cloudLadder'] = CloudLadderRule();
    // 双十一神汪卡（`rules/double11_dog.dart`）：剩余次数 / 未激活 / 今天送没送。
    _rules['double11Dog'] = Double11DogRule();
    // 刷图（`rules/dungeon.dart`）：按当前方案选中的关卡给「今日剩 N 次 / 已刷满」。
    // **普通关不限次**（用户拍板）→ 不表态；只给有每日上限的关数字。
    _rules['dungeonDaily'] = DungeonDailyRule();
    // 刷图「道具消耗」够不够（`rules/dungeon.dart`）：按「刷图次数 × 数量抖动上限」
    // 算最坏用量，背包不够 → **不可执行**（用户 2026-10-18）。
    _rules['dungeonConsumable'] = DungeonConsumableRule();
    // 刷图项（2026-11-03 重构，`rules/dungeon_item.dart`）：整条 item 的四态
    // （主线 / 精英不提示剩余次数，共享次数的给「{项名}剩 N 次」）+ 道具消耗够不够
    // （按整条 item 的总轮数算，cfg.consumptions）。
    _rules['dungeonItemDaily'] = DungeonItemDailyRule();
    _rules['dungeonItemConsumable'] = DungeonItemConsumableRule();
    // 盛典福利 / 新手养成（`rules/activity.dart`）：领任务 + 领等级奖励 / 领每日任务 + 详情。
    _rules['holidayWelfare'] = HolidayWelfareRule();
    _rules['whiteDragonTask'] = WhiteDragonRule();
    // 成长有礼 / 九尾奖励（`rules/activity_growth.dart` / `activity_nine_tail.dart`）：
    // 新成长登录有礼、新手有礼、成长挑战（一次性 + 等级奖励）、白龙一次性奖励。
    _rules['growthLoginReward'] = GrowthLoginRewardRule();
    _rules['newPlayerGift'] = NewPlayerGiftRule();
    _rules['growthChallenge'] = GrowthChallengeRule();
    _rules['nineTailReward'] = NineTailRewardRule();
    // 成长祝福 / 永久时装（`rules/growth.dart`）：今天未领 / 签到 + 在线奖励（四态）。
    _rules['growthBlessing'] = GrowthBlessingRule();
    _rules['thanksgivingLogin'] = ThanksgivingLoginRule();
    _rules['relicTaskReward'] = RelicTaskRewardRule();
    _rules['turkeyBounty'] = TurkeyBountyRule();
    _rules['dailyTaskGift'] = DailyTaskGiftRule();
    // 通天祝福 / 主线支线领奖（`rules/growth.dart`、`rules/quest.dart`）。
    _rules['tongtianBlessing'] = TongtianBlessingRule();
    _rules['questClaim'] = QuestClaimRule();
    // 藏宝洞商店：按可见商品 + 限购 + 余额判四态。
    _rules['treasureShop'] = TreasureShopRule();
    // 背包扩容 / 道具出售（`rules/bag_manage.dart`）。
    _rules['bagExpand'] = BagExpandRule();
    _rules['bagSell'] = BagSellRule();
    _rules['cleanStones'] = CleanStonesRule();
    _rules['cleanMaterials'] = CleanMaterialsRule();
    // 养成（2026-11-07 二次拆分，rules/grow.dart）：一步一条，规则只读存档。
    _rules['equipWear'] = EquipWearRule();
    _rules['equipStrengthen'] = EquipStrengthenRule();
    _rules['equipAdvance'] = EquipAdvanceRule();
    _rules['equipWash'] = EquipWashRule();
    // 宝石镶嵌（2026-11-10）：只读存档，与 run 共用 `planP1GemInlay`。
    _rules['gemInlayGate'] = GemInlayRule();
    _rules['magicCompose'] = MagicComposeRule();
    _rules['magicWear'] = MagicWearRule();
    _rules['magicLevelup'] = MagicLevelupRule();
    _rules['magicRune'] = MagicRuneRule();
    _rules['wingUnlock'] = WingUnlockRule();
    _rules['wingWear'] = WingWearRule();
    _rules['wingAdvance'] = WingAdvanceRule();
    _rules['wingFeatherInlay'] = WingInlayRule();
    _rules['pillUseGate'] = PillUseGateRule();
    _rules['heartAdvanceGate'] = HeartAdvanceGateRule();
    // 称号（2026-11-07 拆分）：进阶 / 装备门槛（rules/power_grow.dart）。
    _rules['titleAdvanceGate'] = TitleAdvanceGateRule();
    _rules['titleWearGate'] = TitleWearGateRule();
    // 活动 boss（`rules/boss.dart`）：挑战魔龙 / GM切磋 / 快速养成·挑战 ——
    // 整组共享次数 + 本地战力门槛（`Dungeon.powerMin2`）。
    _rules['activityBoss'] = ActivityBossRule();
    // 登录有礼（`rules/login_reward.dart`）：只有「今天领没领」这一态。
    _rules['loginReward'] = LoginRewardRule();
    // 镇妖塔（`rules/demon_tower.dart`）：次数 + 本层战力门槛。
    _rules['demonTower'] = DemonTowerRule();
    // 藏宝洞（`rules/card_house.dart`）：每日免费次数（用尽 → 已完成）。
    _rules['cardHouse'] = CardHouseRule();
    // 灵宠试炼（`rules/pet_trial.dart`）：上阵宠物 + 本层进度。
    _rules['petTrial'] = PetTrialRule();
    // 灵宠采集（`rules/pet_collect.dart`）：配置完整性 + 剩余分钟（不设每日完成态）。
    _rules['petCollect'] = PetCollectRule();
    // 幻兽喂养（`rules/fairy_feed.dart`）：只给剩余次数 / 完成态，不做不可执行门槛。
    _rules['fairyFeed'] = FairyFeedRule();
    // 幻兽试炼（`rules/fairy_trial.dart`）：可领 / 可派 / 剩余分钟 + 次数用尽即完成。
    _rules['fairyTrial'] = FairyTrialRule();
    // 羽毛洗练（`rules/feather_wash.dart`）：免费次数 + 保留条件 / 完成态。
    _rules['featherWash'] = FeatherWashRule();
    // 符魂 / 法宝 / 阵法洗练：各自的免费额度 + 目标条件 / 完成态。
    _rules['runeWash'] = RuneWashRule();
    _rules['magicWeaponWash'] = MagicWeaponWashRule();
    _rules['formationWash'] = FormationWashRule();
    // 许愿池（`rules/wish_pool.dart`）：只认本机「今天已完成」标记，不做不可执行门槛。
    // 善法堂点赞（`rules/shanfa.dart`）：等级门槛 / 今日爱心用尽 = 已完成 / 剩几次。
    _rules['shanfaLike'] = ShanfaLikeRule();
    _rules['wishPool'] = WishPoolRule();
    // 噩梦天树王（`rules/sky_tree.dart`）：本地战力门槛 + 前置关；
    // 周次数在服务端（`getDungeonWingId`）→ 不判已完成、不给数字。
    _rules['skyTree'] = SkyTreeRule();
    // 星斗幻境（`rules/star_maze.dart`）：三章等级门槛（MazeDeploy.roleLevel）
    // + 本周免费领奖额度（everyWeekSetting 的 mazeCnt / rewardMazeCnt）。
    _rules['starMaze'] = StarMazeRule();
    // 联盟药园（`rules/garden.dart`）：可收 / 可种 / 剩余分钟 / 等盟友，
    // 以及「每 10 分钟回来看盟友浇到哪了」的下次时刻。
    _rules['garden'] = GardenRule();
  }

  /// 测试专用：追加一条规则（生产不调用）。`evaluate` 的键名守卫照样生效。
  void registerRuleForTest(String key, ExecutabilityRule rule) =>
      _rules[key] = rule;

  /// 判断任务是否可执行（**六面**里的四态 + 详情：状态词 + 后缀 + 详情）。
  ///
  /// 合成规则（`docs/TASK-FACES.md`）— **判定顺序**：
  /// * ① **已完成**（[ExecutabilityResult.completed]）→ 状态词「已完成」；后缀优先取各规则
  ///   给的 **inline**（`inlineDetail`），没有就用任务声明的 `statusCopy.done`，都没有就空。
  ///   **完成态压过待完成 / 不可执行**：像联盟捐献这类「今天做过了」，芯片先显示「已完成」。
  /// * ② 否则**不可执行**（某条规则 `check` 返回了原因）→ 状态词「不可执行」；后缀 = 各
  ///   `reasons` 用「；」连接（更具体、带数字），都没有才退回 `statusCopy.blocked`。
  ///   **真门槛压过待完成**：活动没开 / 未达等级 / 未购买 / 未入盟 一律先报不可执行。
  /// * ③ 否则**待完成**（某条规则 `pending` 返回非空）→ 状态词「待完成」；后缀取那条
  ///   `pending` 的返回值，没有才退回 `statusCopy.ready`。含义 = 今天还有没做完的（活动/成长类）。
  /// * ④ 否则**可执行** → 状态词「可执行」；后缀优先 inline，其次 `statusCopy.ready`。
  /// * **详情**（`fullDetail`）= 各规则里第一个声明有详情（`hasDetail`）的那个，
  ///   **到点开 ⓘ 时才现拼**（判定阶段只记住那条规则，不调 `fullDetail`）。
  /// **活动窗口类原因**：活动结束后不该再显示「已完成」。
  ///
  /// 普通门槛仍让完成态优先（例如「今日次数已用完」和「已完成」同时成立时显示已完成）；
  /// 但活动窗不是「今天做没做完」，而是**这个玩法已经不存在了** —— 必须压过完成态，
  /// 否则龙宫寻宝这类「今天领过 + 活动已过期」会一直显示「已完成」，用户看不出活动结束。
  ///
  /// 认两种写法：统一文案（见 `docs/TASK-FACES.md`）和「新手活动已结束」这类带前缀的变体。
  static bool _isActivityGateReason(String reason) =>
      isActivityEndedReason(reason) ||
      reason == '活动未开放' ||
      reason == '仅周末开放' ||
      reason == '活动配置加载失败';

  @override
  ExecutabilityResult evaluate(DailyTaskInfo task, DailyContext ctx) {
    // ① 收集：每条规则**一次求值**，得到一个 GateOutcome。
    //    已迁到 `gate()` 的规则直接用它；没迁的仍走 5 个老钩子（逐条迁移中）。
    final outcomes = <GateOutcome>[];
    String? legacyInline;
    TaskDetail? Function()? detailBuilder;
    ExecutabilityRule? legacyDetailRule;
    String? title;
    DateTime? nextCheckAt;

    for (final ruleKey in task.executabilityRules) {
      final rule = _rules[ruleKey];
      // 注册表里把键名写错 / 忘了挂 → 这条判据会被**无声丢弃**（该拦不拦，用户点了才知道）。
      // 开发期（assert 开着，含 `flutter test`）直接炸出来；
      // 还有 `test/tasks/executability_test.dart` 的「键名守卫」逐一校验注册表。
      assert(rule != null, '未注册的可执行性规则：$ruleKey（任务 ${task.type}）');
      if (rule == null) continue;

      if (rule.usesGate) {
        final o = rule.gate(ctx, task);
        if (o != null) {
          outcomes.add(o);
          if (detailBuilder == null && o.detailBuilder != null) {
            detailBuilder = o.detailBuilder;
          }
        }
        // 已迁判定的规则可能还没迁详情（如 `MemoStatusRule` 的子类）——
        // 仍允许它用旧的详情钩子，避免"迁了四态、丢了 ⓘ"。
        if (detailBuilder == null &&
            legacyDetailRule == null &&
            rule.hasDetail(ctx, task)) {
          legacyDetailRule = rule;
        }
      } else {
        if (rule.isCompleted(ctx, task)) {
          outcomes.add(const GateOutcome(Verdict.done));
        }
        final reason = rule.check(ctx, task);
        if (reason != null && reason.isNotEmpty) {
          outcomes.add(GateOutcome.block(reason));
        }
        final p = rule.pending(ctx, task);
        if (p != null && p.isNotEmpty) {
          outcomes.add(GateOutcome.pending(p));
        }
        final i = rule.inlineDetail(ctx, task);
        if (legacyInline == null && i != null && i.isNotEmpty) legacyInline = i;
        if (legacyDetailRule == null && rule.hasDetail(ctx, task)) {
          legacyDetailRule = rule;
        }
      }
      title ??= rule.displayTitle(ctx, task);
      final next = rule.nextCheckAt(ctx, task);
      if (next != null && (nextCheckAt == null || next.isBefore(nextCheckAt))) {
        nextCheckAt = next;
      }
    }

    final doneOutcome = _firstWhereOrNull(
      outcomes,
      (o) => o.verdict == Verdict.done,
    );
    final pendingOutcome = _firstWhereOrNull(
      outcomes,
      (o) => o.verdict == Verdict.pending,
    );
    final passOutcome = _firstWhereOrNull(
      outcomes,
      (o) => o.verdict == Verdict.pass && o.suffix != null,
    );

    final blockReasons = <String>[
      for (final o in outcomes)
        if (o.verdict == Verdict.block &&
            o.reason != null &&
            o.reason!.isNotEmpty)
          o.reason!,
    ];
    // **判不了**也要显示成红色，但文案必须与"确实不够"分开写（用户 2026-11-06 拍板）：
    // 老代码把 `null` 当通过，于是"没进档 / 缺表 / 桶认不出"全被当成绿灯。
    final unknownReasons = <String>[
      for (final o in outcomes)
        if (o.verdict == Verdict.unknown) _unknownText(o.reason),
    ];

    final completed = doneOutcome != null;
    final activityBlocked = blockReasons.any(_isActivityGateReason);

    // 多条规则可能给同一句原因（例如龙宫寻宝同时挂 `functionUnlock` 与
    // `dragonTreasure`，两边都由活动窗判「活动已结束」）→ 保序去重，芯片上只出现一次。
    var uniqueReasons = <String>{...blockReasons}.toList(growable: false);
    // 活动窗一旦判死，其他门槛（次数用尽 / 战力不足 / 没骰子…）都不再是今天的重点：
    // 只保留活动原因，避免出现「活动已结束；今日次数已用尽」这种叠句。
    if (activityBlocked) {
      uniqueReasons = <String>[
        for (final r in uniqueReasons)
          if (_isActivityGateReason(r)) r,
      ];
    }
    // 判不了排在真原因之后：能说清的优先说清。
    final reasons = <String>[...uniqueReasons, ...unknownReasons];
    if (activityBlocked) {
      reasons.removeWhere((r) => r.startsWith('数据未就绪：'));
    }

    final copy = task.statusCopy ?? TaskStatusCopy.plain;
    // 后缀优先取**同一次求值**给出的那一句（新规则），再退回老钩子的 inline。
    final inline = doneOutcome?.suffix ?? passOutcome?.suffix ?? legacyInline;
    final pending = pendingOutcome != null;
    // 「待完成」不算可执行（暂时还领不了奖，「运行」应置灰）；真门槛（reasons）优先。
    final executable = reasons.isEmpty && !pending;
    // 活动已结束 / 未开放 / 仅周末 / 配置加载失败 → 压过完成态（见 [_isActivityGateReason]）。
    final completedNow = completed && !activityBlocked;
    final String stateWord;
    final String suffix;
    if (completedNow) {
      stateWord = '已完成';
      suffix = inline ?? copy.done;
    } else if (reasons.isNotEmpty) {
      stateWord = '不可执行';
      suffix = reasons.join('；');
    } else if (pending) {
      stateWord = '待完成';
      final p = pendingOutcome.suffix;
      suffix = (p == null || p.isEmpty) ? copy.ready : p;
    } else {
      stateWord = '可执行';
      suffix = inline ?? copy.ready;
    }

    final detail =
        detailBuilder ??
        (legacyDetailRule == null
            ? null
            : () => legacyDetailRule!.fullDetail(ctx, task));

    // **只放开按钮**：四态仍是「已完成」，方案跳过 / 后台排队照旧读 `state`。
    final manualRunOnCompleted =
        completedNow && manualRunAllowedOnCompleted(task, ctx);

    return ExecutabilityResult(
      executable: executable,
      reasons: reasons,
      completed: completedNow,
      pending: pending,
      // 只是把上面算好的标记带出去（UI 的 `state` 要用它表达「活动窗压过完成态」），
      // 判定逻辑本身一行没改。
      activityBlocked: activityBlocked,
      stateWord: stateWord,
      suffix: suffix,
      hasDetail: detail != null,
      detailBuilder: detail,
      titleOverride: title,
      nextCheckAt: nextCheckAt,
      manualRunOnCompleted: manualRunOnCompleted,
    );
  }
}

/// 这句话是不是「活动**已经结束**」。
///
/// 只认结束，不认「未开放 / 仅周末 / 配置加载失败」—— 那些是**暂时做不了**，
/// 不是玩法已经不存在（方案里的新手福利只按「已结束」自删）。
bool isActivityEndedReason(String reason) =>
    reason == '活动已结束' || reason.endsWith('活动已结束');

/// 取第一个满足条件的元素（不引 `package:collection`，就这一个用处）。
T? _firstWhereOrNull<T>(Iterable<T> items, bool Function(T item) test) {
  for (final item in items) {
    if (test(item)) return item;
  }
  return null;
}

/// 「判不了」的统一文案：只加一次前缀（`SpendPlan.reason` 里可能已经带了）。
String _unknownText(String? why) {
  final text = (why ?? '').trim();
  if (text.isEmpty) return '数据未就绪：读取失败';
  if (text.startsWith('数据未就绪')) return text;
  return '数据未就绪：$text';
}
