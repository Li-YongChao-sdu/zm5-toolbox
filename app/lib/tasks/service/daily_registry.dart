import '../daily_task.dart';
import '../registry.dart';

/// 任务构造器。
typedef DailyTaskBuilder = DailyTaskInfo Function();

/// 每个任务的**可执行性规则** —— 这是日常注册表**唯一**需要补的元数据。
///
/// 其余（title / description / group / sub / routes / params / bagRewards / statusCopy）
/// 一律取自任务文件 `TaskInfo`（单一事实源），不再两处各写一遍：手抄的条目一旦漏掉
/// `bagRewards`，运行期的背包保护就会静默失效（见 `engine/pipeline.dart` 的运行期检查）。
///
/// 规则分两类（都在 `lib/tasks/service/rules/` 下，按领域分文件）：
/// * **门槛**：会表态 —— 「已完成」/「不可执行 + 原因」（`livenessReward` `lotteryFree`
///   `monthCard` `mailEmpty` `blackMarket` `vipGift` `climbHighFree` `limitShop`
///   `forumSignin` `alreadyCompleted` `teacherStudent` `functionUnlock` `activityOpen` …）；
/// * **详情**：只给后缀/详情（`mailDetail` `monthCardDetail` 等）—— 挂上它们，
///   状态芯片才写得出「还剩几次」。
const Map<String, List<String>> _rules = <String, List<String>>{
  'union_devote': <String>[
    'functionUnlock',
    // 未加入联盟 → 不可执行（「未加入联盟」，见 `UnionMemberRule`）。缺了这条，
    // 没入盟的账号会被 `functionUnlock` 的等级门槛放过而误显「可执行」（test2 踩到）。
    'inUnion',
    'activityOpen',
    'alreadyCompleted',
  ],
  'apprentice_data': <String>[
    'functionUnlock',
    'teacherStudent',
    'alreadyCompleted',
  ],
  'apprentice_lesson': <String>[
    'functionUnlock',
    'teacherStudent',
    'activityOpen',
    'alreadyCompleted',
  ],
  // 善法堂点赞：等级门槛 + 今日爱心用尽=已完成（rules/shanfa.dart）。
  'shanfa_like': <String>['shanfaLike'],
  'liveness_reward': <String>['livenessReward'],
  'thanksgiving_login': <String>['thanksgivingLogin'],
  'relic_task_reward': <String>['relicTaskReward'],
  'turkey_bounty': <String>['turkeyBounty'],
  // 精英日常任务：四态 = 可领 / 待通关 / 名额用尽 / 一条都接不了（rules/elite_daily_quest.dart）。
  'elite_daily_quest': <String>['eliteDailyQuest'],
  'mail': <String>['mailEmpty', 'mailDetail'],
  'monster_card_lottery': <String>['lotteryFree'],
  'pet_elf_lottery': <String>['lotteryFree'],
  'month_card': <String>['monthCard', 'monthCardDetail'],
  'black_market': <String>['blackMarket'],
  // 神秘商店：额度用完（已完成）/ 无货（不可执行）/ 灵魂不够（待完成）+ 后缀（rules/shop.dart）。
  'mystery_shop': <String>['mysteryShop'],
  'vip_daily_gift': <String>['vipGift'],
  // 刷图项（2026-11-03 重构）：主线 / 精英**不提示剩余次数**（需求 1，
  // rules/dungeon_item.dart）；共享次数的项给「{项名}剩 N 次」。
  // 消耗够不够按整条 item 的总轮数算（cfg.consumptions）。
  'dungeon_main': <String>['dungeonItemDaily', 'dungeonItemConsumable'],
  'dungeon_elite': <String>['dungeonItemDaily', 'dungeonItemConsumable'],
  'dungeon_nightmare': <String>['dungeonItemDaily', 'dungeonItemConsumable'],
  'dungeon_ten_yama': <String>['dungeonItemDaily', 'dungeonItemConsumable'],
  'dungeon_pet_forest': <String>['dungeonItemDaily', 'dungeonItemConsumable'],
  'dungeon_wxsg': <String>['dungeonItemDaily', 'dungeonItemConsumable'],
  'dungeon_nine_tower': <String>['dungeonItemDaily', 'dungeonItemConsumable'],
  'dungeon_tree_king': <String>['dungeonItemDaily', 'dungeonItemConsumable'],
  'climb_high': <String>['functionUnlock', 'activityOpen', 'climbHighFree'],
  // 双十一神汪卡（2026-11-11 合并）：激活 / 赠送 / 抽完当天可抽次数
  // （rules/double11_dog.dart）。活动窗按 `FunctionOpen.double11Dog__0` 现取当期 id。
  'double11_dog': <String>['functionUnlock', 'activityOpen', 'double11Dog'],
  'forum_signin': <String>['forumSignin'],
  // 商店：买满当前窗口的灵魂档 → 已完成（后缀「已买 M/N 档」）；窗口内无上架 → 不可执行。
  'limit_shop': <String>['limitShop'],
  'speed_grow_shop': <String>['limitShop'],
  // 周末在线奖励：档位可领 / 已领完 / 非周末（weekendOnly + activityOpen）。
  // 拆成两条任务：`weekend_online`（其余档）/ `weekend_online_buff`（发 buff 的档），
  // 共用同一条 `weekendOnline` 规则（按 `task.type` 取对应档位子集）。
  'weekend_online': <String>['weekendOnly', 'activityOpen', 'weekendOnline'],
  'weekend_online_buff': <String>[
    'weekendOnly',
    'activityOpen',
    'weekendOnline',
  ],
  // 福禄寿：三关**各一个任务**（2026-10-17 拆分），每关各自的每日免费次数（剩余 / 已用满）
  // + 道具消耗够不够（`dungeonConsumable`，三关各挂一份）。
  // 解锁要求 = `FunctionOpen` 行 `btn_fls`（7 级）。
  'fu_lu_shou_fu': <String>[
    'functionUnlock',
    'fuLuShouFree',
    'dungeonConsumable',
  ],
  'fu_lu_shou_lu': <String>[
    'functionUnlock',
    'fuLuShouFree',
    'dungeonConsumable',
  ],
  'fu_lu_shou_shou': <String>[
    'functionUnlock',
    'fuLuShouFree',
    'dungeonConsumable',
  ],
  // 竞技场 / 斗宠大会：打（免费场次，不可执行看 functionUnlock）+ 报名（时段/已报名）。
  'arena': <String>['functionUnlock', 'arenaFree'],
  'pet_arena': <String>['functionUnlock', 'arenaFree'],
  // 报名：等级门槛（`functionUnlock`：竞技场 30 级 / 斗宠 36 级）+ 报名时段 / 已报名。
  'arena_apply': <String>['functionUnlock', 'arenaApply'],
  'pet_arena_apply': <String>['functionUnlock', 'arenaApply'],
  // 龙宫寻宝：功能解锁（`game45`）+ 有寻宝骰子 / 只剩领奖 / 走完（已领完） / 活动未开 / 没道具 + 详情。
  'dragon_treasure': <String>['functionUnlock', 'dragonTreasure'],
  // 云梯（登云梯）：功能解锁（`cloudLadder` 6 级）+ 活动窗（`activityOpen`）+ 免费步数 /
  // 里程碑可领（rules/cloud_ladder.dart）。
  'cloud_ladder': <String>['functionUnlock', 'activityOpen', 'cloudLadder'],
  // 盛典福利：活动开否 + 领任务/等级奖励的四态 + 详情（rules/activity.dart）。
  'holiday_welfare': <String>['holidayWelfare'],
  // 新手养成：每日任务四态 + 结束时间 + 详情（rules/activity.dart）。
  'white_dragon': <String>['whiteDragonTask'],
  // 成长有礼三件套（2026-11-04）：登录奖励 / 新手有礼 / 成长挑战
  // （rules/activity_growth.dart）。
  'growth_login_reward': <String>['growthLoginReward'],
  'new_player_gift': <String>['newPlayerGift'],
  'growth_challenge': <String>['growthChallenge'],
  // 白龙活动一次性奖励（默认名「九尾奖励」，标题按职业覆写）：
  // rules/activity_nine_tail.dart。
  'nine_tail_reward': <String>['nineTailReward'],
  // 成长祝福：今天未领 / 已领（rules/growth.dart）。
  'growth_blessing': <String>['growthBlessing'],
  // 通天祝福：功能开放（`newPlayerBuff` 3 级 + 第 3 关）+ 礼包表已领（rules/growth.dart）。
  'tongtian_blessing': <String>['functionUnlock', 'tongtianBlessing'],
  // 主线 / 支线领奖（合并任务）：只领 status==2（rules/quest.dart）。
  'quest_claim': <String>['questClaim'],
  // 藏宝洞商店：可换 / 已换完 / 没货 / 乾金玉不足（rules/treasure_shop.dart）。
  'treasure_shop': <String>['treasureShop'],
  // 背包扩容 / 道具出售（rules/bag_manage.dart）。
  'bag_expand': <String>['bagExpand'],
  'bag_sell_items': <String>['bagSell'],
  // 独立清理（2026-11-10，rules/bag_manage.dart）：归入背包。
  'clean_stones': <String>['cleanStones'],
  'clean_materials': <String>['cleanMaterials'],
  // 养成（2026-11-07 二次拆分）：一步一条，规则**只读存档**（rules/grow.dart），
  // 与任务配置无关 —— 四态本来就是没配置时的显示。
  'equip_wear': <String>['equipWear'],
  'equip_strengthen': <String>['equipStrengthen'],
  'equip_advance': <String>['equipAdvance'],
  'equip_wash': <String>['equipWash'],
  // 宝石镶嵌（2026-11-10）：与 run 共用 `planP1GemInlay`，只读存档。
  'gem_inlay': <String>['gemInlayGate'],
  'magic_compose': <String>['magicCompose'],
  'magic_wear': <String>['magicWear'],
  'magic_levelup': <String>['magicLevelup'],
  'magic_rune': <String>['magicRune'],
  'wing_unlock': <String>['wingUnlock'],
  'wing_wear': <String>['wingWear'],
  'wing_advance': <String>['wingAdvance'],
  'wing_feather_inlay': <String>['wingFeatherInlay'],
  // 炼丹炉合成（归「背包」）：**没有四态规则** —— 永远可执行（2026-11-11），
  // 材料够不够由编辑器每行标签回答；服用丹药（归「心法养成」）仍按存档判。
  'pill_use': <String>['pillUseGate'],
  // 初阶心法进阶（归「心法养成」）：表缺 = 数据未就绪；全满 = 已完成。
  'heart_advance': <String>['heartAdvanceGate'],
  // 永久时装：签到 + 在线奖励四态（rules/growth.dart）。
  'daily_task_gift': <String>['dailyTaskGift'],
  // 活动 boss（2026-10-18）：功能解锁（`moLong`/`fightGm`/`fightGm2`/`speedDevelop`）+ 整组共享次数
  // + 本地战力门槛（rules/boss.dart）。
  'challenge_mo_long': <String>[
    'functionUnlock',
    'activityBoss',
    'dungeonConsumable',
  ],
  'gm_spar': <String>['functionUnlock', 'activityBoss', 'dungeonConsumable'],
  'challenge_xing_tian': <String>[
    'functionUnlock',
    'activityBoss',
    'dungeonConsumable',
  ],
  'challenge_bull_king': <String>[
    'functionUnlock',
    'activityBoss',
    'dungeonConsumable',
  ],
  // 挑战GM（2026-11-03）：与上面同构（`fightGm` 解锁 + 整组次数 + 战力门槛）。
  'challenge_gm': <String>[
    'functionUnlock',
    'activityBoss',
    'dungeonConsumable',
  ],
  'speed_grow_boss': <String>[
    'functionUnlock',
    'activityBoss',
    'dungeonConsumable',
  ],
  // 登录有礼：**当期限时登录活动**（`landingReward15`）的「今天领没领」+ 活动窗 + 详情
  // （rules/login_reward.dart）。活动 id 动态取 `LandingReward15Helper[1].activityId`；
  // 活动窗由规则自己按 Activity 表判 → 不另挂 functionUnlock（门槛等级 3 级可忽略）。
  'login_reward': <String>['loginReward'],
  // 镇妖塔：功能解锁（`demonTower`）+ 次数 + 本层战力门槛（rules/demon_tower.dart）
  // + 道具消耗够不够（`dungeonConsumable`）。
  'demon_tower': <String>['functionUnlock', 'demonTower', 'dungeonConsumable'],
  // 藏宝洞：功能解锁（`cardHouse`）+ 每日免费次数（rules/card_house.dart）+ 道具消耗够不够。
  'card_house': <String>['functionUnlock', 'cardHouse', 'dungeonConsumable'],
  // 灵宠试炼：功能解锁（`petTower`）+ 上阵宠物 + 本层进度（rules/pet_trial.dart）+ 道具消耗够不够。
  'pet_trial': <String>['functionUnlock', 'petTrial', 'dungeonConsumable'],
  // 幻兽喂养：只给「剩余 N/M 次 / 今日次数已用尽」的详情，不做不可执行门槛
  // （用户 2026-10-20；没选幻兽在配置弹窗点确定时提示）。
  'fairy_feed': <String>['fairyFeed'],
  // 羽毛洗练：免费次数 + 保留条件 / 完成态（rules/feather_wash.dart）。
  'feather_wash': <String>['featherWash'],
  // 符魂 / 法宝 / 阵法洗练：各自的免费次数 + 保留条件 / 完成态。
  'rune_wash': <String>['runeWash'],
  'magic_weapon_wash': <String>['magicWeaponWash'],
  'formation_wash': <String>['formationWash'],
  // 许愿池：不做不可执行门槛；「今天已跑完」由本机完成标记给（rules/wish_pool.dart）。
  'wish_pool': <String>['wishPool'],
  // 噩梦天树王：功能解锁（`treeKing`）+ 本地战力 / 前置关（rules/sky_tree.dart）。
  // 周次数只有 `getDungeonWingId` 知道 → 不挂次数规则、不判已完成。
  'sky_tree': <String>['functionUnlock', 'skyTree'],
  // 星斗幻境：等级门槛（`MazeDeploy.roleLevel` 三章全通 70 级）+ 本周免费领奖额度。
  'star_maze': <String>['starMaze'],
  // 灵宠采集：功能解锁（`collect`：24 级 + 通关第 12 关）+ 配置 / 剩余分钟
  // （rules/pet_collect.dart）。不设每日完成态（随时可以再开一轮）。
  'pet_collect': <String>['functionUnlock', 'petCollect'],
  // 幻兽试炼：活动窗（`Activity[96]`「幻兽派遣」，常驻）+ 可领 / 可派 / 剩余分钟
  // （rules/fairy_trial.dart）。没有 FunctionOpen 行，门槛只认活动窗。
  'fairy_trial': <String>['activityOpen', 'fairyTrial'],
  // 联盟药园：功能解锁（`union`：1 级 + 通关第 12 关；药园没有自己的 FunctionOpen 行）
  // + 未加入联盟 + 可收 / 可种 / 剩余分钟 / 等盟友（rules/garden.dart）。
  // 循环型，不设每日完成态。
  'garden': <String>['functionUnlock', 'inUnion', 'garden'],
  // 称号（2026-11-07 拆分）：进阶 / 装备两条，门槛与 run 同口径（rules/power_grow.dart）。
  'title_advance': <String>['titleAdvanceGate'],
  'title_wear': <String>['titleWearGate'],
};

/// **还没把三段后缀文案写进自己任务文件**的任务，在这里明确表态用空文案。
///
/// `docs/TASK-FACES.md` 硬规则：注册表里每个任务都得有 [TaskStatusCopy]。任务文件里写了
/// `TaskInfo.statusCopy` 就不用来这里；这里的每一条都是**迁移期占位**——
/// `status_copy_test.dart` 把这个清单**冻结**住（新任务不许再往里加，
/// 要么在自己的任务文件里给文案，要么在这里显式写一份）。
const Map<String, TaskStatusCopy> _statusCopyFallback =
    <String, TaskStatusCopy>{
      'limit_shop': TaskStatusCopy.plain,
      'speed_grow_shop': TaskStatusCopy.plain,
    };

/// 日常任务注册表（新日常系统专用）。
///
/// 元数据 = 任务文件（`TaskInfo`）+ 本文件的 [_rules] / [_statusCopyFallback]；
/// 顺序沿用 [taskRegistry]。
final Map<String, DailyTaskBuilder> dailyTaskRegistry =
    <String, DailyTaskBuilder>{
      for (final e in taskRegistry.entries)
        e.key: () => DailyTaskInfo.fromTaskInfo(
          e.value().info,
          rules: _rules[e.key] ?? const <String>[],
          statusCopy: _statusCopyFallback[e.key],
        ),
    };
