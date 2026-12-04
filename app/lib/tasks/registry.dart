import 'activity_boss.dart';
import 'apprentice_data.dart';
import 'apprentice_lesson.dart';
import 'arena.dart';
import 'bag_expand.dart';
import 'bag_sell_items.dart';
import 'black_market.dart';
import 'card_house.dart';
import 'cleanup_junk.dart';
import 'climb_high.dart';
import 'cloud_ladder.dart';
import 'consumable_use.dart';
import 'daily_task_gift.dart';
import 'demon_tower.dart';
import 'double11_dog.dart';
import 'dragon_treasure.dart';
import 'dungeon_item_task.dart';
import 'dungeon_items.dart';
import 'elite_daily_quest.dart';
import 'fairy_feed.dart';
import 'fairy_trial.dart';
import 'feather_wash.dart';
import 'formation_wash.dart';
import 'forum_signin.dart';
import 'fu_lu_shou.dart';
import 'garden.dart';
import 'gem_inlay.dart';
import 'grow/equip_grow.dart';
import 'grow/magic_weapon_grow.dart';
import 'grow/pill_use.dart';
import 'grow/stove_compose.dart';
import 'grow/wing_grow.dart';
import 'growth_blessing.dart';
import 'growth_challenge.dart';
import 'growth_login_reward.dart';
import 'heart_advance.dart';
import 'holiday_welfare.dart';
import 'limit_shop.dart';
import 'liveness_reward.dart';
import 'login_reward.dart';
import 'magic_weapon_wash.dart';
import 'mail.dart';
import 'monster_card_lottery.dart';
import 'month_card.dart';
import 'mystery_shop.dart';
import 'new_player_gift.dart';
import 'nine_tail_reward.dart';
import 'pet_arena.dart';
import 'pet_collect.dart';
import 'pet_elf_lottery.dart';
import 'pet_trial.dart';
import 'quest_claim.dart';
import 'relic_task_reward.dart';
import 'rune_wash.dart';
import 'shanfa_like.dart';
import 'sky_tree.dart';
import 'star_maze.dart';
import 'task.dart';
import 'thanksgiving_login.dart';
import 'title_max_power.dart';
import 'tongtian_blessing.dart';
import 'treasure_shop.dart';
import 'turkey_bounty.dart';
import 'union_devote.dart';
import 'vip_gift.dart';
import 'weekend_online.dart';
import 'white_dragon.dart';
import 'wish_pool.dart';

/// 任务构造器。
typedef TaskBuilder = Task Function();

/// **任务注册表（`engine/` 唯一可 import 的 `tasks/` 入口）。**
///
/// 架构测试 A2：`lib/engine/**` 只能 import `tasks/task.dart` 与
/// `tasks/registry.dart`。加任务 = 写一个文件 + 加一行（流程见 docs/skills/zm5-new-task.md）。
///
/// 仅保留 3 个示例任务：联盟贡献、师徒学艺、师徒授课。
final Map<String, TaskBuilder> taskRegistry = <String, TaskBuilder>{
  'union_devote': UnionDevoteTask.new,
  'apprentice_data': ApprenticeDataTask.new,
  'apprentice_lesson': ApprenticeLessonTask.new,
  'liveness_reward': LivenessRewardTask.new,
  'thanksgiving_login': ThanksgivingLoginTask.new,
  'relic_task_reward': RelicTaskRewardTask.new,
  'turkey_bounty': TurkeyBountyTask.new,
  'mail': MailTask.new,
  'monster_card_lottery': MonsterCardLotteryTask.new,
  'pet_elf_lottery': PetElfLotteryTask.new,
  'month_card': MonthCardTask.new,
  'black_market': BlackMarketTask.new,
  // 神秘商店：用尽每日免费购买额度，按格位从高到低买（只花灵魂、永不买次数）。
  'mystery_shop': MysteryShopTask.new,
  'vip_daily_gift': VipDailyGiftTask.new,
  // 刷图项（2026-11-03 重构）：主线 / 精英 / 噩梦 / 十殿 / … / 天树王各一条任务，
  // 全部对齐其他任务的样子（一个弹窗配完模式 + 关卡表 + 材料处理）。
  // 旧的 `dungeon_run`（档位三级 tab + 每关一份配置）随版本升级移除，不做迁移。
  for (final item in kDungeonItems) item.type: () => DungeonItemTask(item),
  // 精英日常任务（2026-10-30）：只接取 + 领取，不打副本（通关交给刷图/手动）。
  'elite_daily_quest': EliteDailyQuestTask.new,
  'climb_high': ClimbHighTask.new,
  'forum_signin': ForumSigninTask.new,
  'limit_shop': LimitShopTask.new,
  'speed_grow_shop': SpeedGrowShopTask.new,
  'weekend_online': WeekendOnlineTask.new,
  // 周末在线·buff 档（与上一条同源，按奖励类型拆分；见 `tasks/weekend_online.dart`）。
  'weekend_online_buff': WeekendOnlineBuffTask.new,
  // 福禄寿三关**各一个任务**（2026-10-17 用户要求「三个活动分开」）。
  'fu_lu_shou_fu': () => const FuLuShouTask(0),
  'fu_lu_shou_lu': () => const FuLuShouTask(1),
  'fu_lu_shou_shou': () => const FuLuShouTask(2),
  'arena': ArenaTask.new,
  'arena_apply': ArenaApplyTask.new,
  'pet_arena': PetArenaTask.new,
  'pet_arena_apply': PetArenaApplyTask.new,
  'dragon_treasure': DragonTreasureTask.new,
  // 云梯（登云梯）：掷骰走云梯 + 到里程碑领奖（每日免费次数）。见 `tasks/cloud_ladder.dart`。
  'cloud_ladder': CloudLadderTask.new,
  // 双十一神汪卡（2026-11-11 合并）：激活 + 每天赠送一次 + 抽完当天可抽次数。
  'double11_dog': Double11DogTask.new,
  'holiday_welfare': HolidayWelfareTask.new,
  'white_dragon': WhiteDragonTask.new,
  // 成长有礼三件套（2026-11-04）：新成长登录有礼（1840）/ 新手有礼（活动 173）/
  // 成长挑战；以及白龙活动的一次性奖励（默认名「九尾奖励」，标题随职业）。
  'growth_login_reward': GrowthLoginRewardTask.new,
  'new_player_gift': NewPlayerGiftTask.new,
  'growth_challenge': GrowthChallengeTask.new,
  'nine_tail_reward': NineTailRewardTask.new,
  'growth_blessing': GrowthBlessingTask.new,
  'daily_task_gift': DailyTaskGiftTask.new,
  // 活动 boss（2026-10-18）：`DungeonHelper` 分组，组内 [普通;噩梦] 两关，
  // 走普通单人副本链（进本前 `canEnterCopy`）。见 `tasks/activity_boss.dart`。
  'challenge_mo_long': () => const ActivityBossTask(
    type: 'challenge_mo_long',
    title: '挑战魔龙',
    helperType: 7,
    functionOpenName: 'moLong',
  ),
  'gm_spar': () => const ActivityBossTask(
    type: 'gm_spar',
    title: 'GM切磋',
    helperType: 20,
    functionOpenName: 'fightGm2',
  ),
  // 挑战刑天（activityAlone 壳，`XingTian.getRemain() = getDungeonHelperNumRemain(10)`）。
  'challenge_xing_tian': () => const ActivityBossTask(
    type: 'challenge_xing_tian',
    title: '挑战刑天',
    helperType: 10,
    functionOpenName: 'xingTian',
  ),
  // 挑战牛魔（与刑天同源：`BullKing.getRemain() = getDungeonHelperNumRemain(9)`，
  // 两关 `500104;500110`）。
  'challenge_bull_king': () => const ActivityBossTask(
    type: 'challenge_bull_king',
    title: '挑战牛魔',
    helperType: 9,
    functionOpenName: 'bullKing',
  ),
  // 挑战GM（2026-11-03）：`FunctionOpen.fightGm`（30 级解锁），DungeonHelper type 12
  // 组 `500112;500113`、每日 3 次。名字与「GM切磋」像但不是同一个。
  'challenge_gm': () => const ActivityBossTask(
    type: 'challenge_gm',
    title: '挑战GM',
    helperType: 12,
    functionOpenName: 'fightGm',
  ),
  // 快速养成：当周 `SpeedDevelop.dungeonHelperType` 列出的两个 boss（每周轮换）。
  'speed_grow_boss': SpeedGrowBossTask.new,
  // 登录有礼（活动期每日一领，路由 body 为空）。
  'login_reward': LoginRewardTask.new,
  // 镇妖塔（每层 5 座塔，每座塔有自己的倒计时）。
  'demon_tower': DemonTowerTask.new,
  // 藏宝洞（挑战推荐图，每日免费 5 次，70 秒推荐缓存照客户端）。
  'card_house': CardHouseTask.new,
  // 灵宠试炼（宠物爬塔：打满本层 → 进下一周天 → 最后免费重置）。
  'pet_trial': PetTrialTask.new,
  // 幻兽喂养（每天按选中的幻兽喂到指定等级 / 次数上限）。
  'fairy_feed': FairyFeedTask.new,
  // 羽毛洗练（只用免费次数，按顺序逐根洗到保留条件达标）。
  'feather_wash': FeatherWashTask.new,
  // 符魂洗练（灵符免费洗练，只替换命中的结果）。
  // 法宝洗练（免费重洗成长率 / 五行，命中门槛才留）。
  // 阵法洗练（普通精魄 / 阵眼免费洗练，命中目标自动锁定）。
  'formation_wash': FormationWashTask.new,
  'magic_weapon_wash': MagicWeaponWashTask.new,
  'rune_wash': RuneWashTask.new,
  // 许愿池（每天按优先级清单许愿；只碰清单里的道具）。
  // 善法堂点赞：每天 1 颗爱心，随机给一位各职业战力榜首（点完回原场景）。
  'shanfa_like': ShanfaLikeTask.new,
  'wish_pool': WishPoolTask.new,
  // 噩梦天树王（`Dungeon.type==12` 的 3 张周轮换图，每周 2 次；关卡由服务端下发）。
  'sky_tree': SkyTreeTask.new,
  // 星斗幻境（三章全通才领最高档灵玉；路线一次规划、秘宝按优先级自动选）。
  'star_maze': StarMazeTask.new,
  // 灵宠采集（3 个采集位；先领已结束的，再按配置开启新一轮）。
  'pet_collect': PetCollectTask.new,
  // 幻兽试炼（3 个槽、每天 2 派 2 刷；先派再刷，领奖换新任务当免费重抽）。
  'fairy_trial': FairyTrialTask.new,
  // 联盟药园（自己那座药园的 4 块地：成熟 → 收干净琼浆 → 收保底 → 铲 → 种）。
  'garden': GardenTask.new,
  // 2026-11-03 新增：通天祝福 / 主线支线领奖 / 时光能量 / 背包管理 / 法宝操作。
  'tongtian_blessing': TongtianBlessingTask.new,
  'quest_claim': QuestClaimTask.new,
  // 藏宝洞商店（官方「藏宝商店」）：按勾选逐条兑换，只碰乾金玉 / 灵魂 / 仙魄。
  'treasure_shop': TreasureShopTask.new,
  'bag_expand': BagExpandTask.new,
  'bag_sell_items': BagSellItemsTask.new,
  'clean_stones': CleanStonesTask.new,
  'clean_materials': CleanMaterialsTask.new,
  'consumable_use': ConsumableUseTask.new,
  'heart_advance': HeartAdvanceTask.new,
  // 称号（2026-11-07 拆分）：进阶 / 装备两条；原 title_max_power 删除，旧配置失效。
  'title_advance': TitleAdvanceTask.new,
  'title_wear': TitleWearTask.new,
  // 养成（2026-11-07 二次拆分）：任务就是任务，一步一条。
  // 装备四条 / 法宝四条（升级进阶已合并）/ 翅膀四条（羽毛合成已删）；服用丹药归心法养成。
  'equip_wear': EquipWearTask.new,
  'equip_strengthen': EquipStrengthenTask.new,
  'equip_advance': EquipAdvanceTask.new,
  'equip_wash': EquipWashTask.new,
  // 宝石镶嵌（2026-11-10）：把最高战力宝石镶到 1p 在穿装备上。
  'gem_inlay': GemInlayTask.new,
  'magic_compose': MagicComposeTask.new,
  'magic_wear': MagicWearTask.new,
  'magic_levelup': MagicLevelupTask.new,
  'magic_rune': MagicRuneTask.new,
  'wing_unlock': WingUnlockTask.new,
  'wing_wear': WingWearTask.new,
  'wing_advance': WingAdvanceTask.new,
  'wing_feather_inlay': WingFeatherInlayTask.new,
  'stove_compose': StoveComposeTask.new,
  'pill_use': PillUseTask.new,
};

/// 清单编辑器的候选列表（保持注册顺序）。
List<TaskInfo> allTaskInfos() =>
    taskRegistry.values.map((b) => b().info).toList(growable: false);

/// 按 type 取任务；未知 type 返回 null（执行器会跳过并记一条日志）。
Task? buildTask(String type) => taskRegistry[type]?.call();
