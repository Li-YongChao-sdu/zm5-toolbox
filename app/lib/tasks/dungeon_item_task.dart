/// 日常页「副本」组的**刷图项任务**：一个项 = 一张关卡表 + 一套模式。
///
/// 与旧的 `dungeon_run` 的关系：
/// * **选关**在项里（自定义 / 一键通关 / 补强化石），见 `dungeon_item_config.dart`；
/// * **跑一关**还是 [runDungeonLevel]（`dungeon_run.dart`），逐轮的战斗模拟 / 材料处理
///   与以前完全一致；
/// * **执行细节**（每轮时长 / 抖动 / 生命 / 战绩 / 间隔）不在方案里，从「刷图设置」
///   （默认值模板，启用中的那一份）按 `分类 + 关卡` 现取 —— 改设置对所有方案同时生效。
library;

import '../battle/battle_sim.dart' show kTurnCardRoute;
import '../battle/item_use.dart' show kFreeResurrectRoute;
import '../domain/bag.dart' show sellBody;
import '../domain/feather.dart' show lowFeatherEntityIds;
import '../domain/ornament_keep.dart';
import '../domain/spend_plan.dart' show ItemNeed;
import '../domain/stock.dart' show StockScope, kBagWarehouseScope;
import 'bag_warehouse_helper.dart';
import 'dungeon_defaults.dart';
import 'dungeon_item_config.dart';
import 'dungeon_items.dart';
import 'dungeon_modes.dart' show dungeonFreeRunsLive;
import 'dungeon_run.dart';
import 'gain_log.dart';
import 'task.dart';
import 'time_energy_buy.dart';

/// 刷图项用到的路由（与 `dungeon_run` 同一条链 + 材料出售 / 兑换）。
const List<String> kDungeonItemRoutes = <String>[
  'scene.copyHandler.createSinglePlayerCopy',
  'scene.copyHandler.getSelectMonster',
  'scene.copyHandler.syncDropInfo',
  'scene.copyHandler.getDungeonTreasureDrop',
  'scene.copyHandler.getDungeonTreasureReward',
  'scene.copyHandler.finishSingleCopy',
  'scene.copyHandler.getCard',
  kTurnCardRoute,
  'scene.itemHandler.useItem',
  'scene.copyHandler.resurrect',
  kFreeResurrectRoute,
  'scene.copyHandler.sweep',
  'scene.itemHandler.sellObject',
  'scene.itemHandler.propExchange',
  // 天树王「自动出售低级羽毛」：官方羽毛面板的分解。
  'scene.wingHandler.discard',
  // 「时光能量换次数」：关卡次数 / 共享宝箱两种兑换链。
  'scene.activityHandler.copyBuyCountByEnergy',
  'scene.activityHandler.buyDungeonTreasureCnt',
];

/// 一个刷图项任务（主线 / 精英 / 噩梦 / 十殿 / … / 天树王）。
class DungeonItemTask implements Task {
  const DungeonItemTask(this.item);

  final DungeonItem item;

  @override
  TaskInfo get info => TaskInfo(
    type: item.type,
    title: item.title,
    description: '',
    group: '副本',
    routes: kDungeonItemRoutes,
    // 掉落来自打关回包，事前不知道要发什么 → 靠公共漏斗兜底。
    bagRewards: const BagRewards.deferred(),
    // 三段后缀不在这里写死：详情由 `DungeonItemDailyRule` 现算（剩几次 / 已用满）。
    statusCopy: TaskStatusCopy.plain,
    // 副本里打不开背包：喝药只能用身上带的（用户 2026-11-06 拍板）。
    spendScope: StockScope.bag,
    params: const <TaskParam>[],
    paramsFor: (ctx) => dungeonItemParams(ctx, item),
    summarize: (params) => dungeonItemSummary(item, params),
  );

  @override
  Future<TaskResult> run(TaskContext ctx) async {
    // 选关要读存档事实（已通 / 今日剩余 / 在穿装备），没进档 → 如实说。
    final dctx = ctx.daily;
    if (dctx == null) {
      return TaskResult.fail('${item.title}：未进档，读不到存档事实（已通关卡 / 今日次数）');
    }
    final cfg = DungeonItemCfg.fromParams(ctx.params);
    // 时光能量兑换只在指定模式生效（噩梦 / 十殿养心法 / 九宫塔 / 天树王支线）。
    final exchangeOn =
        cfg.exchangeActive && dungeonItemModeAllowsExchange(item, cfg.mode);
    final plan = dungeonItemTargets(dctx, item, cfg, forRun: true);
    if (plan.isEmpty) {
      final featherSold = await _discardLowFeathersIfOn(ctx, item, cfg);
      final featherText = featherSold > 0 ? '；分解羽毛 $featherSold 根' : '';
      return TaskResult.ok(
        '${item.title}：${plan.note ?? '没有要跑的关卡'}$featherText',
      );
    }
    // 一键通关被门槛拦住时不必单独刷一行：结果句里已经写明「停在…」
    // （用户 2026-11-12：一个任务只留一条结果行）。

    var totalRounds = 0;
    for (final t in plan.targets) {
      totalRounds += t.times;
    }

    // 支线任务：每跑一关都可能把编号最小的那条支线翻成已完成，
    // 所以**每跑完一次就重新读存档、重新规划**（同一轮可跨阶段推进）。
    final branch = cfg.mode == DungeonItemMode.branchQuest;
    var branchRemain = branch ? totalRounds : 0;
    final branchMids = <int>{};
    final branchRan = <int>{}; // 本次**真跑成**的关（下一条支线进不去时回落用）
    final branchTally = <String, int>{};

    // 关卡名（结果句要写清**是哪一关**没跑成）。选关时已经算过一遍，这里再取一份
    // 只为拼名字；配置表读不出就退化成 id，不影响执行。
    final labels = <int, String>{};
    try {
      for (final r in dungeonItemLevels(dctx, item)) {
        labels[r.id] = dungeonItemLevelLabel(item, r);
      }
    } on Object {
      labels.clear();
    }

    // 刷饰品：**每局后自动清包**（用户 2026-11-11 拍板，不再要开关）。
    // 只比背包里的饰品，同种类只留战力最高的一件。
    final cleanOrnaments = cfg.mode == DungeonItemMode.ornament;
    // 「只留最高战力装备」只在主线 / 精英用得上（用户 2026-11-11）：
    // 其余玩法不需要这件设置，老方案里残留的 true 也一律不执行。
    final keepBest = cfg.keepBestEquipment &&
        (item.flavor == DungeonItemFlavor.main ||
            item.flavor == DungeonItemFlavor.elite);
    // 「出售掉落装备」（主线 / 精英）：与「只留最高战力装备」互斥 ——
    // 开了就整包清空，一件不留（用户 2026-11-11）。
    final sellDropped = !keepBest &&
        cfg.sellDroppedEquipment &&
        (item.flavor == DungeonItemFlavor.main ||
            item.flavor == DungeonItemFlavor.elite);
    // 神兽森林「保留装备数量」：背包全清，每组（部位 + 种类）只留战力最高的前 N 件。
    final petKeep = item.flavor == DungeonItemFlavor.mode &&
            item.type == 'dungeon_pet_forest'
        ? cfg.keepEquipmentCount
        : null;
    // 每关跑完清一次包：keep = 每组保留几件（0 = 全清）。
    // 神兽森林的装备没有系列，只按部位分组。
    Future<int> cleanupBag(int keep, {bool groupBySeries = true}) async {
      final plan = ornamentCleanupPlan(
        ctx.saveInfo?.call(),
        ctx.tables,
        keepPerGroup: keep,
        groupBySeries: groupBySeries,
      );
      return _sellEquipments(ctx, plan.sellEntityIds);
    }

    final gained = <String, int>{};
    var done = 0; // 成功轮数（跨关累计）
    var sold = 0;
    var sellFailed = 0;
    var exchanged = 0;
    var exchangeFailed = 0;
    var ornamentSold = 0;
    var bought = 0; // 用时光能量换到的次数
    var claimed = 0;
    var rejected = 0;
    var cleared = 0; // 成功的关数
    var failStreak = 0; // 连续没跑成的关数（一键通关用）
    String? lastNote;
    var stopped = false;

    // 兑换计数器**整趟共用一份**：免费额度按整组算，一关一个计数器会把同一份
    // 额度每关重新算一遍，该换的时候反而不换（用户 2026-11-13 九宫塔实测）。
    TimeEnergyAttemptSource? attempt;
    int? attemptMid; // 当前这一关（兑换 `type=0` 请求里的 `dungeonId` 优先用它）

    var index = 0;
    // 进度行按**这一张图**算：`凌霄宝殿 3/10 · 第 2/5 关`（用户 2026-11-12）。
    // 支线是动态规划的，关数给不出 → 只写「第 N 关」。
    final staticLevels = branch ? null : plan.targets.length;
    var levelNo = 0;
    while (true) {
      if (ctx.aborted) break;
      if (ctx.stopRequested) {
        stopped = true;
        break;
      }
      DungeonTarget t;
      String? branchName;
      if (branch) {
        if (branchRemain <= 0) break;
        final pick = branchQuestPick(
          dctx,
          item,
          forRun: true,
          remain: branchRemain,
          clearedThisRun: branchMids,
          ranThisRun: branchRan,
        );
        if (pick.isEmpty) {
          lastNote = pick.note;
          break;
        }
        t = DungeonTarget(mid: pick.mid, times: 1);
        branchName = pick.questName;
        branchMids.add(pick.mid);
      } else {
        if (index >= plan.targets.length) break;
        t = plan.targets[index++];
      }
      levelNo++;
      // 这一关的执行细节：**刷图设置**（启用中的那一份）优先，缺项按该关默认值。
      final settings = dungeonItemLevelSettings(ctx, item, cfg, t.mid);
      final def = dungeonLevelDefaults(ctx.tables, t.mid);
      final label = branchName == null ? item.title : '${item.title}·$branchName';
      // 进度行用**地图名**，并标出「第几关/共几关」——一眼看出整趟走到哪了。
      final mapName = labels[t.mid] ?? item.title;
      final scope = staticLevels == null ? '第 $levelNo 关' : '第 $levelNo/$staticLevels 关';
      // 开了「时光能量换次数」：免费次数用完就换一次，再继续跑（用户 2026-11-11）。
      // 计数器**整项共用一份**（「换几次」是这一项的上限）；这一关没有兑换入口
      // （不在任何兑换行的名单里）→ 本关不换，交给服务端裁决。
      attemptMid = null;
      if (exchangeOn) {
        final row = timeEnergyRowForMid(ctx.tables, t.mid);
        if (row != null) {
          attemptMid = t.mid;
          attempt ??= TimeEnergyAttemptSource(
            ctx: ctx,
            row: row,
            // **每轮现算**实时镜像里的免费剩余（兑换 / 扫荡 / 结算都会改
            // `dailyCount`，任务开始那份快照跑几轮就不准了）。
            freeRuns: () => dungeonFreeRunsLive(
              ctx.tables,
              ctx.saveInfo?.call(),
              attemptMid ?? 0,
            ),
            mid: t.mid,
            label: label,
            // 「换几次」= 这趟最多花几次能量；「换满」= 只受周额度 / 能量限制。
            maxBuys: cfg.exchangeFull ? null : cfg.exchangeTimes,
          );
          attempt.row = row;
          attempt.mid = t.mid;
        }
      }
      final opts = dungeonRoundOptsOf(
        settings,
        def,
        material: item.material && !cfg.material.isEmpty ? cfg.material : null,
        sweep: t.sweep,
        hidden: t.hidden,
        // 噩梦「一键通关」：**不领共享宝箱**一路通关（保住每日次数）——
        // 用户 2026-11-03 四轮的口径。
        skipTreasure:
            cfg.mode == DungeonItemMode.clearAll &&
            item.flavor == DungeonItemFlavor.nightmare,
        label: mapName,
        progressScope: scope,
        // **每轮结束清一次包**：等整关跑完再清来不及 —— 隐藏 BOSS 每轮固定掉
        // 装备（凤麟洲隐藏 1073 每轮 2 件），装备背包只有十几格，8 轮就满了，
        // 清理永远等不到（用户 2026-11-15：600 轮隐藏关跑到第 9 轮就停）。
        afterRound: (cleanOrnaments || keepBest || sellDropped || petKeep != null)
            ? () async {
                var n = 0;
                if (cleanOrnaments) n += await sellWeakOrnaments(ctx);
                if (keepBest) {
                  n += await cleanupBag(1);
                } else if (sellDropped) {
                  n += await cleanupBag(0);
                } else if (petKeep != null) {
                  n += await cleanupBag(petKeep, groupBySeries: false);
                }
                ornamentSold += n;
                return n;
              }
            : null,
        ensureAttempt: attemptMid == null ? null : attempt?.ensureOrReason,
      );
      var r = await runDungeonLevel(ctx, t.mid, wantTimes: t.times, opts: opts);
      // 服务端在进本前说「今日免费次数已用完」，而实时镜像还以为有（`dailyCount`
      // 滞后）→ 换一次再把这一关重跑，别把「明明还有能量却没兑换」变成白白失败
      // （用户 2026-11-13 九宫塔报）。换过之后镜像会由兑换回包 / 建本回包刷新。
      if (attemptMid != null &&
          attempt != null &&
          r.ok == 0 &&
          timeEnergyFreeExhaustedReject(r.error)) {
        if (await attempt.forceBuy()) {
          r = await runDungeonLevel(ctx, t.mid, wantTimes: t.times, opts: opts);
        }
      }
      if (attempt != null) {
        bought = attempt.bought;
        // 兑换停手（周额度 / 能量不足）：这一关不能继续，后面的关也别再空跑。
        if (attempt.stopReason != null) lastNote = attempt.stopReason;
      }

      // 主线 / 精英：「只留最高战力装备」（每组留 1 件）或「出售掉落装备」（全清）；
      // 神兽森林：每组留 N 件（0 = 全清）。跨组不比较。
      // 每轮已由 `afterRound` 清过；这里兜底一次（一轮都没跑成时它不会触发）。
      if (keepBest) {
        ornamentSold += await cleanupBag(1);
      } else if (sellDropped) {
        ornamentSold += await cleanupBag(0);
      } else if (petKeep != null) {
        ornamentSold += await cleanupBag(petKeep, groupBySeries: false);
      }
      claimed += r.claimed;
      rejected += r.rejected;
      sold += r.sold;
      sellFailed += r.sellFailed;
      exchanged += r.exchanged;
      exchangeFailed += r.exchangeFailed;
      done += r.ok;
      for (final e in r.gained.entries) {
        gained[e.key] = (gained[e.key] ?? 0) + e.value;
      }
      // 兑换停手（周额度用完 / 能量不足）→ 这一关跑不动，后面的关也别空跑。
      if (attempt?.stopReason != null) break;
      final direct = r.direct;
      if (direct != null) {
        // 预检跳过 / 扫荡自己收尾：记一句，自定义模式继续下一关；
        // 一键通关 / 补强化石是**顺次解锁**的，这一关没过就没必要再往后跑。
        lastNote = direct.message;
        if (cfg.mode != DungeonItemMode.custom) break;
        continue;
      }
      if (r.ok > 0) {
        cleared++;
        failStreak = 0;
        if (branch) {
          branchRan.add(t.mid);
          if (branchName != null) {
            branchTally[branchName] = (branchTally[branchName] ?? 0) + r.ok;
          }
        }
      }
      if (branch) {
        // 支线整组共享次数：成功跑掉几轮就减几次；没跑成 → 这一关现在过不去，
        // 再规划还是同一关，直接收手（不空转）。
        branchRemain -= r.ok;
        if (r.ok == 0 && !ctx.aborted && !ctx.stopRequested) {
          lastNote =
              '${labels[t.mid] ?? '关卡 ${t.mid}'}没跑成：${r.error ?? '未知原因'}';
          break;
        }
      }
      if (r.aborted) break;
      if (r.bagPaused > 0) {
        // 停下 = 这一关和**后面还没跑的关**都不跑了，剩余轮次一起算
        // （用户 2026-11-15：隐藏关停了，结果行只报当前关的 592 轮，
        // 后面 60/61 的轮次没算进去）。支线的剩余次数在 `branchRemain` 里。
        var left = r.bagPaused;
        if (branch) {
          left = branchRemain;
        } else {
          for (final rest in plan.targets.skip(index)) {
            left += rest.times;
          }
        }
        lastNote = '背包已满，剩 $left 轮没跑';
        break;
      }
      // 一键通关 / 补强化石：用户点了停止 → 立刻收手。
      if (cfg.mode != DungeonItemMode.custom && r.stopped) {
        stopped = true;
        break;
      }
      // 一键通关 / 补强化石：这一关**没跑成** → 写清是哪一关、为什么，然后继续往后。
      // 以前是一失败就整趟收手：噩梦第一关翻牌报错，后面 17 关直接不跑了
      // （用户 2026-11-03 实测「0/18 轮」）。一路通关本来就该尽量打完，
      // 一关的偶发失败不该把后面全丢掉；但**连续 3 关**跑不成基本是系统性原因
      // （没解锁 / 掉线），这时才收手，别白发注定被拒的请求。
      if (cfg.mode != DungeonItemMode.custom && r.ok == 0) {
        failStreak++;
        lastNote =
            '${labels[t.mid] ?? '关卡 ${t.mid}'}没跑成：${r.error ?? '未知原因'}';
        if (failStreak >= 3) {
          lastNote = '$lastNote（连续 $failStreak 关没跑成，已停下）';
          break;
        }
        continue;
      }
    }

    ctx.finishProgress();

    // 天树王：跑完后把背包里紫及以下的散装羽毛全部分解（用户 2026-11-18）。
    final featherSold = await _discardLowFeathersIfOn(ctx, item, cfg);

    // 养心法：十殿阎罗跑完后按开关出售「已满品阶」的心法材料。
    // 出售失败只记 warn，不影响整个十殿任务的结果。
    var heartMatsSold = 0;
    if (cfg.mode == DungeonItemMode.heartMethod && cfg.sellFullHeartMats) {
      heartMatsSold = await _sellFullHeartMats(ctx);
    }

    final gainedText = formatGains(gained, itemName: ctx.itemName);
    final head = <String>[
      item.title,
      '${branch ? branchMids.length : plan.targets.length} 关',
      '$done/$totalRounds 轮',
      if (cfg.mode == DungeonItemMode.clearAll) '通关 $cleared 关',
      if (branch && branchTally.isNotEmpty)
        branchTally.entries
            .map((e) => '${e.key} ${e.value} 次')
            .join('、'),
    ].join(' · ');
    final matText = <String>[
      if (sold > 0) '出售材料 $sold 个${sellFailed > 0 ? '（$sellFailed 种失败）' : ''}',
      if (exchanged > 0)
        '兑换材料 $exchanged 个${exchangeFailed > 0 ? '（$exchangeFailed 种失败）' : ''}',
      if (sellFailed > 0 && sold == 0) '出售失败 $sellFailed 种',
      if (exchangeFailed > 0 && exchanged == 0) '兑换失败 $exchangeFailed 种',
      if (ornamentSold > 0) '清理装备 $ornamentSold 件',
      if (featherSold > 0) '分解羽毛 $featherSold 根',
      if (bought > 0) '时光能量兑换次数 $bought 次',
      if (heartMatsSold > 0) '出售满阶心法材料 $heartMatsSold 个',
    ].join(' · ');
    final gainText = gainedText == null
        ? ''
        : ' · 领 $claimed 件${rejected > 0 ? '（被拒 $rejected 件）' : ''}：$gainedText';
    final noteText = <String>[
      ?lastNote,
      // 配了但这次进不去的关（前面的步骤可能还没解锁它）——照跑能跑的，日志写清跳过。
      ?plan.note,
      // 「停在哪一关」也进结果句：只打了 1 关时用户能知道是哪关没解锁。
      if (plan.stoppedAt != null) '停在${plan.stoppedAt}',
    ].join(' · ');
    final notePart = noteText.isEmpty ? '' : ' · $noteText';
    final stopText = stopped || ctx.stopped ? '（已停止）' : '';
    if (done == 0 && !stopped && !ctx.stopped) {
      if (ctx.aborted) {
        return TaskResult.fail('${item.title} 已中止（${ctx.abortReason}）：0/$totalRounds 轮');
      }
      return TaskResult.ok('$head$notePart');
    }
    return TaskResult.ok('$head$stopText$notePart$matText$gainText');
  }

  /// 出售「已满品阶」的心法材料（养心法模式，默认关闭）。
  ///
  /// 卖哪些由 [fullHeartMatsToSell] 一次算清；这里只管执行：
  /// * 开了背包-仓库算法 → 先把这些材料从仓库取到背包；
  /// * **每卖一种都重读实时存档**，按背包里的真实数量发包；
  /// * 失败只记 warn，**不让整个十殿任务失败**。
  Future<int> _sellFullHeartMats(TaskContext ctx) async {
    final info = ctx.saveInfo?.call();
    if (info is! Map) return 0;
    final ids = fullHeartMatsToSell(
      info.cast<String, Object?>(),
      ctx.tables,
    );
    if (ids.isEmpty) return 0;
    var sold = 0;
    for (final id in ids) {
      if (ctx.aborted || ctx.stopRequested) break;
      final total = ctx.stock.count(id, kBagWarehouseScope).known ?? 0;
      if (total <= 0) continue;
      if (ctx.bagWarehouseEnabled) {
        final moved = await ctx.ensureItemNeeds(
          <ItemNeed>[(alternatives: <String>[id], count: total)],
        );
        if (!moved) continue; // 取料失败已经记过 warn
      }
      // 实时读一次：取料后背包数量才是真正能卖的数量。
      final inBag = ctx.stock.count(id, StockScope.bag).known ?? 0;
      if (inBag <= 0) continue;
      final resp = await ctx.request(
        'scene.itemHandler.sellObject',
        sellBody('item', <String, Object?>{'id': id}, inBag),
      );
      final err = serverError(resp);
      if (err != null) {
        final name = ctx.itemName?.call(id) ?? '心法材料';
        ctx.log.debug('task', '出售「$name」失败：$err');
        continue;
      }
      sold += inBag;
    }
    return sold;
  }

  /// 天树王「自动出售低级羽毛」：每次任务执行后，把背包里品质 ≤4（紫及以下）、
  /// 未锁定的散装羽毛逐根分解。
  ///
  /// 官方羽毛没有出售入口，只有羽毛面板的「分解」（`WingProxy.featherDiscard` →
  /// `scene.wingHandler.discard {entityId}`），回包 `featherEntityId` 由
  /// `apply.dart` 扣背包。品质读不出 / 失败只记 warn，不让天树王任务本身失败。
  Future<int> _discardLowFeathersIfOn(
    TaskContext ctx,
    DungeonItem item,
    DungeonItemCfg cfg,
  ) async {
    if (item.type != 'dungeon_tree_king' || !cfg.sellWeakFeathers) return 0;
    final info = ctx.saveInfo?.call();
    final bag = info is Map ? info['bag'] : null;
    if (bag is! Map) return 0;
    final ids = lowFeatherEntityIds(
      bag['feather'],
      ctx.tables?.call('Feather'),
    );
    var sold = 0;
    for (final eid in ids) {
      if (ctx.aborted || ctx.stopRequested) break;
      final r = await ctx.request(
        'scene.wingHandler.discard',
        <String, Object?>{'entityId': eid},
      );
      final err = serverError(r);
      if (err != null) {
        ctx.log.warn('task', '天树王：分解低级羽毛失败：$err');
      } else {
        sold++;
      }
    }
    return sold;
  }
}

/// 刷饰品每局跑完后：只比**背包里的饰品**，同种类只留战力最高的一件，其余出售。
///
/// 不带开关（用户 2026-11-11）—— 刷饰品就是为了饰品，留着低战力的只占格子。
/// 武器 / 防具不参与（顺手刷到的别的装备不卖）；在穿的、锁定的也不动。
Future<int> sellWeakOrnaments(TaskContext ctx) async {
  final plan = ornamentCleanupPlan(
    ctx.saveInfo?.call(),
    ctx.tables,
    onlyPart: 'ornament',
  );
  return _sellEquipments(ctx, plan.sellEntityIds);
}

/// 逐个出售装备（背包 entityId），返回卖成功的件数。
Future<int> _sellEquipments(TaskContext ctx, List<String> entityIds) async {
  var sold = 0;
  for (final eid in entityIds) {
    final resp = await ctx.request(
      'scene.itemHandler.sellObject',
      sellBody('equipment', <String, Object?>{'entityId': eid}, 1),
    );
    if (serverError(resp) == null) sold++;
  }
  return sold;
}

/// 这一关的**执行细节**：刷图设置（启用中的默认值模板）优先，缺项回落该关默认值；
/// 道具消耗是**项配置**（`cfg.consumptions`，整条 item 一份），覆盖设置里的同键。
///
/// 抽成纯函数便于单测：刷图设置到底有没有被用上，看这里返回的 `clearSec` 就知道
/// （用户 2026-11-03 七轮报的 bug 正是 `dungeonDefaults` 没接线 → 这里恒为空）。
Map<String, Object?> dungeonItemLevelSettings(
  TaskContext ctx,
  DungeonItem item,
  DungeonItemCfg cfg,
  int mid,
) {
  final category = dungeonItemCategoryOf(ctx.tables, item, mid);
  final fromSettings = category == null
      ? const <String, Object?>{}
      : ctx.dungeonDefaults?.call(category, '$mid') ??
          const <String, Object?>{};
  return <String, Object?>{
    ...fromSettings,
    if (cfg.consumptions.isNotEmpty) 'consumptions': cfg.consumptions,
  };
}

/// 配置参数：整份配置塞进一个 `custom` 参数（`cfg`），由专用编辑器画表格。
List<TaskParam> dungeonItemParams(DailyContext ctx, DungeonItem item) =>
    <TaskParam>[
      TaskParam(
        key: kDungeonItemCfgKey,
        label: item.title,
        kind: TaskParamKind.custom,
        editor: 'dungeonItem',
        def: const <String, Object?>{},
        wide: true,
      ),
    ];
