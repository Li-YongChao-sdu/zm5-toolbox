import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/domain/plan.dart';
import 'package:zm5/engine/gate.dart';
import 'package:zm5/tasks/registry.dart';
import 'package:zm5/tasks/service/dangerous_routes.dart';
import 'package:zm5/tasks/task.dart';

import '../gameinfo/local_config.dart';

/// 新日常任务系统的示例任务用到的路由。
const Set<String> _newRoutes = <String>{
  'scene.leagueHandler.leagueDevote',
  'scene.apprenticeshipHandler.getApprenticeshipData',
  'scene.apprenticeshipHandler.getBuffer',
  'scene.apprenticeshipHandler.giveLessons',
  'scene.livenessHandler.getReward',
  'scene.mailHandler.getAllMail',
  'scene.mailHandler.getAndRemoveMail',
  'scene.monsterCardHandler.lottery',
  'scene.petHandler.petElfLottery',
  'scene.activityHandler.getMonthCardReward',
  'scene.shopHandler.getBlackMarket',
  'scene.shopHandler.getBlackMarket_activity',
  'scene.shopHandler.buyBlackMarket',
  'scene.shopHandler.buyBlackMarket_activity',
  'scene.shopHandler.freeForceRefreshBlackMarket',
  'scene.shopHandler.freeForceRefreshBlackMarket_activity',
  'scene.shopHandler.getMysteryShop',
  'scene.shopHandler.buyMysteryShop',
  'scene.giftHandler.getGift',
  'scene.copyHandler.createSinglePlayerCopy',
  'scene.copyHandler.syncDropInfo',
  'scene.copyHandler.getDungeonTreasureDrop',
  'scene.copyHandler.getDungeonTreasureReward',
  'scene.copyHandler.finishSingleCopy',
  'scene.copyHandler.getCard',
  'scene.copyHandler.turnCard',
  'scene.itemHandler.useItem',
  'scene.questHandler.commitQuest',
  'scene.copyHandler.sweepBuffCopy',
  'scene.dragonTreasureHandler.goNext',
  'scene.dragonTreasureHandler.guessChoose',
  'scene.activityHandler.getHolidayWelfare',
  'scene.dailyTaskHandler.dailyTaskSignIn',
  // 双十一神汪卡（2026-11-10）：抽卡 + 送卡换抽奖次数。
  'scene.activityHandler.double11Lottery',
  'scene.activityHandler.double11Dog2Code',
  // 噩梦天树王（`Dungeon.type==12` 的翼链族，每周 2 次）。
  'scene.copyHandler.getDungeonWingId',
  'scene.copyHandler.beginDungeonWing',
  'scene.copyHandler.getDungeonWingReward',
  'scene.copyHandler.endDungeonWing',
  // 星斗幻境（三章走格子；上周旧图用 reset 换新图，只走免费领奖，不含 resurrect / 点券档）。
  'scene.mazeHandler.getMapData',
  'scene.mazeHandler.goto',
  'scene.mazeHandler.enterDungeon',
  'scene.mazeHandler.finishDungeon',
  'scene.mazeHandler.getRewardList',
  'scene.mazeHandler.chooseReward',
  'scene.mazeHandler.selectOption',
  'scene.mazeHandler.getShopData',
  'scene.mazeHandler.buy',
  'scene.mazeHandler.nextChapter',
  'scene.mazeHandler.reset',
  'scene.mazeHandler.getFinishRewardFree',
};

void main() {
  final routesDoc = jsonDecode(
    File('../tools/routes/routes_prod.json').readAsStringSync(),
  ) as Map<String, Object?>;
  final knownRoutes = ((routesDoc['routes'] as Map?) ?? const {}).keys
      .map((e) => '$e')
      .toSet();

  final guardDoc = jsonDecode(
    File('assets/routes/guard.json').readAsStringSync(),
  ) as Map<String, Object?>;
  final guard = GuardRules.fromJson(guardDoc);

  group('任务注册表（示例任务）', () {
    test('示例任务都注册了', () {
      expect(taskRegistry.keys.toList(), [
        'union_devote',
        'apprentice_data',
        'apprentice_lesson',
        'liveness_reward',
        'thanksgiving_login',
        'relic_task_reward',
        'turkey_bounty',
        'mail',
        'monster_card_lottery',
        'pet_elf_lottery',
        'month_card',
        'black_market',
        'mystery_shop',
        'vip_daily_gift',
        // 刷图项（2026-11-03 重构）：主线…天树王各一条，按 kDungeonItems 顺序。
        'dungeon_main',
        'dungeon_elite',
        'dungeon_nightmare',
        'dungeon_ten_yama',
        'dungeon_pet_forest',
        'dungeon_wxsg',
        'dungeon_nine_tower',
        'dungeon_tree_king',
        'elite_daily_quest',
        'climb_high',
        'forum_signin',
        'limit_shop',
        'speed_grow_shop',
        'weekend_online',
        'weekend_online_buff',
        'fu_lu_shou_fu',
        'fu_lu_shou_lu',
        'fu_lu_shou_shou',
        'arena',
        'arena_apply',
        'pet_arena',
        'pet_arena_apply',
        'dragon_treasure',
        'cloud_ladder',
        // 双十一神汪卡（2026-11-11 合并）：激活 + 每天赠送一次 + 抽完当天次数。
        'double11_dog',
        'holiday_welfare',
        'white_dragon',
        // 成长有礼三件套 + 白龙一次性奖励（2026-11-04）。
        'growth_login_reward',
        'new_player_gift',
        'growth_challenge',
        'nine_tail_reward',
        'growth_blessing',
        'daily_task_gift',
        // 活动 boss（2026-10-18）
        'challenge_mo_long',
        'gm_spar',
        'challenge_xing_tian',
        // 挑战牛魔（2026-11-17）：`bullKing`，DungeonHelper type 9
        'challenge_bull_king',
        // 挑战GM（2026-11-03）：`fightGm`，DungeonHelper type 12
        'challenge_gm',
        'speed_grow_boss',
        // 登录有礼 / 镇妖塔 / 藏宝洞 / 灵宠试炼（2026-10-18）
        'login_reward',
        'demon_tower',
        'card_house',
        'pet_trial',
        // 幻兽喂养 / 羽毛洗练 / 许愿池（2026-10-20 / 10-21）
        'fairy_feed',
        'feather_wash',
        // 符魂 / 法宝 / 阵法洗练（2026-10-22）
        'formation_wash',
        'magic_weapon_wash',
        'rune_wash',
        // 善法堂点赞（2026-10-30）：进场景 → 读榜单 → 随机送爱心 → 回原场景。
        'shanfa_like',
        'wish_pool',
        // 噩梦天树王（2026-10-22）：`Dungeon.type==12`，每周 2 次、关卡由服务端下发。
        'sky_tree',
        // 星斗幻境（2026-10-26）：三章全通才领最高档灵玉（每周 3 次）。
        'star_maze',
        // 灵宠采集（2026-10-23）：3 个采集位，先领后开。
        'pet_collect',
        // 幻兽试炼（2026-10-27）：3 个槽、每天 2 派 2 刷，先派再刷。
        'fairy_trial',
        // 联盟药园（2026-10-27）：自己那座药园的 4 块地，收干净琼浆后收保底再铲再种。
        'garden',
        // 2026-11-03 新增：通天祝福 / 主线支线领奖 / 背包管理。
        'tongtian_blessing',
        'quest_claim',
        'treasure_shop',
        'bag_expand',
        'bag_sell_items',
        // 2026-11-10：清理强化石 / 进阶材料独立成任务（背包 tab）。
        'clean_stones',
        'clean_materials',
        'consumable_use',
        'heart_advance',
        // 2026-11-07 拆分：称号进阶 / 称号装备两条（原 title_max_power 删除）。
        'title_advance',
        'title_wear',
        // 2026-11-07 二次拆分：养成一步一条（装备四 / 法宝四（升级进阶合并）/
        // 翅膀四（羽毛合成已删））+ 炼丹炉合成（归背包）/ 服用丹药、
        // 初阶心法进阶（归心法养成）。
        'equip_wear',
        'equip_strengthen',
        'equip_advance',
        'equip_wash',
        'gem_inlay',
        'magic_compose',
        'magic_wear',
        'magic_levelup',
        'magic_rune',
        'wing_unlock',
        'wing_wear',
        'wing_advance',
        'wing_feather_inlay',
        'stove_compose',
        'pill_use',
      ]);
    });

    test('一级分组 group 都在 kDailyGroups 里，二级 sub 与声明一致', () {
      final infos = allTaskInfos();
      for (final i in infos) {
        expect(
          kDailyGroups.contains(i.group),
          isTrue,
          reason: '${i.type} 的 group「${i.group}」不在 kDailyGroups 里',
        );
        // 声明了二级的组里（除刷图任务本身，它的二级是运行时档位），sub 必须落在
        // 声明清单里 —— 免得哪条任务写了个没人认识的二级、在页面上永远不出现。
        final subs = kDailySubs[i.group];
        if (subs != null && i.group != '副本') {
          expect(i.sub.isNotEmpty, isTrue, reason: '${i.type} 缺二级 sub');
          expect(
            subs.contains(i.sub),
            isTrue,
            reason: '${i.type} 的 sub「${i.sub}」不在「${i.group}」的声明里：$subs',
          );
        }
      }
      // 每个一级组都必须至少有一条任务（否则顶层会缺 tab）。
      for (final g in kDailyGroups) {
        expect(infos.any((i) => i.group == g), isTrue, reason: '缺「$g」组');
      }
    });

    test('每个任务都能构造，type/title 不为空且唯一', () {
      final seen = <String>{};
      for (final info in allTaskInfos()) {
        expect(info.type, isNotEmpty);
        expect(info.title, isNotEmpty);
        // description（任务提示）**可以为空** —— 只有需要补充说明的任务才写，
        // 白名单在 `status_copy_test.dart` 里守着。
        expect(seen.add(info.type), isTrue, reason: '${info.type} 重复');
      }
      expect(seen.length, taskRegistry.length);
    });

    test('任务用到的路由全部存在于路由表（防止拼错/被删）', () {
      final missing = <String>[];
      for (final info in allTaskInfos()) {
        for (final r in info.routes) {
          if (!knownRoutes.contains(r)) missing.add('${info.type} → $r');
        }
      }
      expect(
        missing,
        isEmpty,
        reason:
            '这些路由不在 tools/routes/routes_prod.json 里：\n'
            '${missing.join('\n')}',
      );
    });

    test('新任务路由全部覆盖', () {
      final now = <String>{for (final info in allTaskInfos()) ...info.routes};
      final missing = _newRoutes.difference(now);
      expect(missing, isEmpty, reason: '缺失这些路由：$missing');
    });

    test('dangerousStepsOf 识别危险路由', () {
      final plan = Plan(
        id: 'p',
        name: 'P',
        steps: [
          PlanStep(taskType: 'union_devote'),
          PlanStep(taskType: 'apprentice_data'),
        ],
      );
      final hits = dangerousStepsOf(
        plan,
        spendTicket: guard.spendTicket,
        irreversible: guard.irreversible,
      );
      // union_devote 用 leagueDevote，不在危险路由里；apprentice_data 也不在
      // 所以期望为空
      expect(hits, isEmpty);
    });

    test('dangerousStepsOf 命中危险路由时标红（非空即报）', () {
      final plan = Plan(
        id: 'p',
        name: 'P',
        steps: [PlanStep(taskType: 'union_devote')],
      );
      final hits = dangerousStepsOf(
        plan,
        // 借用任务真实路由，验证比较逻辑本身（示例任务无危险路由）。
        spendTicket: const {'scene.leagueHandler.leagueDevote'},
        irreversible: const {},
      );
      expect(hits, hasLength(1));
      expect(hits.single, contains('联盟贡献'));
    });
  });

  // 「发道具的任务必须声明奖励」—— 否则运行期就没有背包保护，会白烧次数
  // （真服 2026-10-13 事故：登高采菊三连 begin 全扣）。
  // 声明 `const []` = **明确决定不发道具**；`null` = 还没想过 → 直接红。
  group('任务元数据 —— 背包保护', () {
    test('每个任务都必须声明 bagRewards（三态：items / none / deferred）', () {
      final undecided = <String>[
        for (final info in allTaskInfos())
          if (info.bagRewards == null) info.type,
      ];
      expect(
        undecided,
        isEmpty,
        reason:
            '这些任务没声明背包奖励：$undecided\n'
            "发道具且**事前能算出**的写 BagRewards.items(['<9 位 subType>'])，"
            '不发道具写 BagRewards.none()，'
            '发什么由服务端定的写 BagRewards.deferred()',
      );
    });

    test('items 声明的 id 是 9 位 subType（8 位 base id 查不到表）', () {
      for (final info in allTaskInfos()) {
        final r = info.bagRewards;
        if (r?.kind != BagRewardsKind.items) continue;
        for (final id in r!.ids) {
          expect(
            id.length,
            9,
            reason: '${info.type} 的 $id：背包/Prop 表都用 9 位 subType',
          );
        }
      }
    });

    // 声明了却判不了 = **假装有保护**（判不了 → 放行 → 照样烧次数）。
    // 我们的物品级判定只认 `Prop` 表里的道具（材料/消耗品两袋），
    // 所以声明的 id 必须能在 Prop 表里查到、且带 isConsume。
    test('items 声明的 id 必须在 Prop 表里能查到（否则等于没有保护）', () async {
      final prop = (await loadLocalConfig()).table('Prop') as Map;
      for (final info in allTaskInfos()) {
        final r = info.bagRewards;
        if (r?.kind != BagRewardsKind.items) continue;
        for (final id in r!.ids) {
          final row = prop[id];
          expect(
            row,
            isA<Map>(),
            reason:
                '${info.type} 声明了 $id，但 Prop 表里没有 → '
                '判不了背包（等于没保护）。装备/卡片等其它袋还没建模，'
                '要么补袋子建模，要么别声明。',
          );
          expect(
            (row! as Map)['isConsume'],
            isA<num>(),
            reason: '${info.type} 的 $id 缺 isConsume，分不了材料/消耗品袋',
          );
        }
      }
    });

    test('itemsOf 清单 = 运行时能算出道具的那几种（别退回 deferred）', () {
      final runtime = <String>[
        for (final info in allTaskInfos())
          if (info.bagRewards?.kind == BagRewardsKind.itemsOf) info.type,
      ]..sort();
      expect(runtime, <String>[
        // 白龙一次性奖励（九尾）：可领行 `WhiteDragonTask.rewardId` →
        // `Reward.subType`（9 位道具 id）。以前声明 deferred → 包满不拦，
        // 撞服务端「道具背包空间不足」整任务中止（2026-11-09）。
        //
        // 2026-11-18 起这一组扩大：奖励同样事前算得出来，但以前都声明 deferred
        // → 包满照发 → 服务端「道具背包空间不足」整任务中止。
        'growth_login_reward', // 当天那一档 `LandingReward` 行自己的 type/subType
        'holiday_welfare', // 可领盛典任务的 Reward + 够档 `HolidayWelfare` 行自己的 subType
        'liveness_reward', // 可领活跃度任务的 Reward + 够档 `LivenessReward` 行自己的 subType
        'new_player_gift', // 可领任务 `NewPlayerTask.rewardId` → `Reward.subType`
        'nine_tail_reward',
        'relic_task_reward', // 本期RelicTask.rewardId对应的物品
        'thanksgiving_login', // 当天LandingRewardOther行里的物品
        'white_dragon', // 每日那批可领任务 `WhiteDragonTask.rewardId` → `Reward.subType`
      ]);
    });

    test('deferred 清单 = 已复核过的这几种（新增必须是有意为之）', () {
      final deferred = <String>[
        for (final info in allTaskInfos())
          if (info.bagRewards?.kind == BagRewardsKind.deferred) info.type,
      ]..sort();
      expect(deferred, <String>[
        'arena', // 竞技场：战后奖励由 endArenaBattle 结算回包给（单包原子）
        'black_market', // 买到的道具服务端说了算（单包原子）
        'card_house', // 藏宝洞：挑战推荐图，奖励来自 endBattle 回包的 give
        'challenge_bull_king', // 挑战牛魔：掉落来自打关回包
        'challenge_gm', // 挑战GM：掉落来自打关回包
        'challenge_mo_long', // 挑战魔龙：掉落来自打关回包
        'challenge_xing_tian', // 挑战刑天：掉落来自打关回包
        'cloud_ladder', // 云梯：掷骰落点 / 领奖的 give 由服务端回包给
        'daily_task_gift', // 永久时装：签到 / 在线奖励回包给
        'demon_tower', // 镇妖塔：endChallenge.give 是掉落清单，还要逐件 getReward
        'double11_dog', // 双十一神汪卡：抽到什么由 double11Lottery 回包给
        'dragon_treasure', // 龙宫寻宝：掷骰落点 / 答题 / 领奖的 give 由服务端回包给
        'dungeon_elite',
        'dungeon_main', // 刷图项：掉落来自打关回包
        'dungeon_nightmare',
        'dungeon_nine_tower',
        'dungeon_pet_forest',
        'dungeon_ten_yama',
        'dungeon_tree_king',
        'dungeon_wxsg',
        'elite_daily_quest', // 精英日常：奖励是任务配置的 Reward，领取回包才给
        'fairy_trial', // 幻兽试炼：领到的道具由 getCollectReward 回包的 give 决定
        'fu_lu_shou_fu', // 福禄寿福星：速通/挑战回包发 buff + 未知掉落（两段式，靠「结算失败即停手」兜底）
        'fu_lu_shou_lu', // 福禄寿禄星：同上
        'fu_lu_shou_shou', // 福禄寿寿星：同上
        'garden', // 联盟药园：收的果实由 pick 回包的 give 决定（一包一颗，单包原子）
        'gm_spar', // GM切磋：掉落来自打关回包
        'growth_blessing', // 成长祝福：buff / 奖励在领取回包里
        'growth_challenge', // 成长挑战：任务 / 等级奖励都由回包 give 给
        'limit_shop', // 限时折扣商店：买到的道具随上架包轮换，回包才知道（单包原子）
        'login_reward', // 登录有礼：发什么只有回包（landingReward/give）才知道
        'magic_compose', // 法宝合成：新法宝由 compose 回包的 give[].data 给
        'mail', // 附件在 getAllMail 回包里
        'monster_card_lottery', // 抽到什么服务端定
        'month_card', // 领取回包
        'mystery_shop', // 神秘商店：买到的道具由 buyMysteryShop 回包的 give 决定（单包原子）
        'pet_arena', // 斗宠大会：同竞技场，结算回包才知道
        'pet_collect', // 灵宠采集：领到的材料由 getCollectReward 回包的 give 决定
        'pet_elf_lottery',
        'pet_trial', // 灵宠试炼：奖励来自 endChallengeDugeon 回包的 give
        'quest_claim', // 主线/支线任务：领奖回包才给道具
        'shanfa_like', // 善法堂点赞：回礼是掉落表随机出的，只有回包 give 说了算
        'sky_tree', // 噩梦天树王：宝箱 drop 只是清单，逐件领取的 give 才是到手
        'speed_grow_boss', // 快速养成·挑战：掉落来自打关回包
        'speed_grow_shop', // 快速养成每周灵魂礼包：同上，随轮换
        'star_maze', // 星斗幻境：秘宝 / 商店货 / 领奖全由回包 give 决定
        'stove_compose', // 炼丹炉合成：产物由 compose 回包给（冲三级那档也一样）
        'treasure_shop', // 藏宝洞商店：买到的道具由 buy 回包 give 决定（单包原子）
        'turkey_bounty', // 活动怪实际掉落由本次开局清单与领取回包决定
        'vip_daily_gift', // 礼包内容在回包里
        'weekend_online', // 周末在线奖励：领取回包（give，末项可能是 buff）才知道给什么
        'weekend_online_buff', // 周末在线·buff 档：同上（领取回包才知道发什么）
        // 许愿池：昨日奖励由 `getWishReward` 回包的 give 决定（许愿本身不加背包）。
        'wish_pool',
      ]);
    });
  });
}
