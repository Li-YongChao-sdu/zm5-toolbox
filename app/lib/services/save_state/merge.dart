part of 'core.dart';

/// 已识别的顶层键（`applyResponse` / `_applyPanel` 会处理）。
///
/// 不在这里、且值是 Map / List 的顶层键 = 疑似「服务端新增数据结构但我们只读不合并」
/// → 报警（见 [_warnUnknownKeys]）。**只挡住「结构化字段静默丢失」**，
/// 标量/普通回显键不报（太吵）。
const Set<String> _knownTopKeys = <String>{
  'code', 'error', 'msg', 'message', // 信封
  'info', 'data', 'user', // 整档 / auth / 面板包装
  'quest', 'newQuest', 'qId', // 任务
  'everyDaySetting', 'everyWeekSetting', // 每日 / 每周设置
  'dungeonTreasure', 'demonTower', 'shop', 'self', // 次数池 / 塔 / 商城 / 联盟自身
  'halo', // 十绝阵次数、结算及领奖回包
  'rebirthTower', // 轮回试炼状态，ActivityManager.updateCyclicTrial 整块替换
  'cloudLadder', // 云梯棋盘（`{pos, event, reward}`）
  'collectData', // 灵宠采集（官方 CollectManager.initData 整块替换）
  'fairyCollectData', // 幻兽派遣（官方 FSendManager.initData 接 3 个槽）
  'petDungeonSetting', // 灵宠试炼（官方 PetTowerManager.updatePetDungeonSetting 整块替换）
  'garden', // 联盟药园（官方 GardenProxy.updateSoil 整块重建 GardenOwnVo）
  'holidayWelfare', 'whiteDragon', 'dailyTaskSpecial', 'gift', // 各面板
  // 月卡（官方 `MonthCardProxy.getRewardBack`：回包整块替换 `monthCardData`）
  'monthCard',
  'serverTime', 'give', 'consume', 'bag', 'dungeon', // 时间 / 奖励 / 背包 / 副本
  'compose', // 炼丹炉合成回包：最新炉状态（level/exp），applyResponse 已合并
  'fairy', // 幻兽喂养回包（官方 FairyManager.updateFairyItemVo）
  'feather', // 羽毛洗练回包（官方 WingProxy / FeatherSureMediator）
  'growthChallenge', // 成长挑战（apply.dart 整块重建 lv/exp/rewards）
  'landingReward', // 新成长登录有礼（apply.dart 整块替换）
  'landingRewardOther', 'relicTreasure', // 当期免费登录与遗迹进度
  'moved', // 仓库互转（applyWarehouseDelta 按本地参数 + moved 合并）
  'equip', // 强化/进阶/镶嵌/锁定的整件回写（apply.dart 分支合并）
  'wing', // 羽毛镶嵌回包的新翅膀 vo（applyWingUpdate 合并）
  // 法宝：升级/进阶/镶嵌回包的整件法宝（`magicWeapon`）、洗练回包的新法宝
  // （`newMagicWeapon`）与符魂洗练候选（`newAttr`）、卸下符魂回包的 `rune`
  // —— apply.dart 都已按路由合并，列在这里免得每次刷「未知顶层键」。
  'magicWeapon', 'newMagicWeapon', 'newAttr', 'rune',
  'curKey', 'lastKey', 'cur', 'last', 'wishData', // 许愿池回包（_applyPanel 已处理）
  'mailId', 'mail', 'mails', 'list', 'record', // 邮件 / 常见列表回显
  // 面板事实（各有**独立路由**去拉；回包也统一按这几条路由写回，不靠整档合并）：
  // `mysteryShop` / `dungeonWing` 由 `_applyPanel` 写入 `PanelFacts`，
  // `blackMarket` 走 `_applyPanel`，`my` / `master` 走登陆 / 师徒面板。
  'mysteryShop', 'blackMarket', 'my', 'master',
};

/// 任务 / 判据**直接读回包**、本来就不进镜像的字段（回显）。
///
/// 这些键不是「漏合并」：对应的任务拿到响应就地消费（见每行出处），
/// 存档镜像里没有它们是设计如此。放行它们，避免把真正的新字段淹在噪音里。
const Set<String> _echoTopKeys = <String>{
  'drops', // 进本回包：掉落清单（battle/drops.dart::dropListOf）
  'drop', // 宝箱回包：掉落清单（同上，key: 'drop'）
  'items', // 领奖回包：本次领到的条目（battle/battle_sim.dart:832）
  'attr', // 洗练回包：新属性（tasks/grow/equip_grow.dart:729）
  'selectMonster', // 快速养成：挑战怪物（battle/select_monster.dart:35）
  'buffs', // 福禄寿 / 扫荡：本次 buff（fu_lu_shou.dart / sweep_guard.dart）
  'recommend', // 竞技场 / 卡牌屋：推荐名单（arena.dart / card_house.dart）
  'userData', // 竞技场：对手信息（arena.dart:558）
  'pos', // 星斗幻境 / 云梯 / 藏宝洞：当前位置（任务就地读）
  'rewardList', // 星斗幻境：战斗候选奖励（star_maze.dart:615）
  'operate', // 镜像操作回显（domain/mirror.dart:108）
  'league', // 联盟回包：判据原地读（game/archive.dart:466）
};

/// 增量合并的内部工具：面板事实更新 + 任务/副本记录合并 + 未知顶层键报警。
extension _Merge on SaveState {
  /// 未知顶层键报警：服务端新增了一个**结构化**字段（Map / List）而 `applyResponse`
  /// 没合并它 → 以后就会「静默漏记」（历史上商城 / 共享宝箱数就是这样丢过）。
  /// 只喊一次（`_warnedUnknownKeys`），且**只报结构化键**（标量回显太吵，不报）。
  void _warnUnknownKeys(String route, Map<String, Object?> m) {
    final logger = log;
    if (logger == null) return;
    for (final e in m.entries) {
      final k = e.key;
      if (_knownTopKeys.contains(k) || _echoTopKeys.contains(k)) continue;
      final v = e.value;
      if (v is! Map && v is! List) continue;
      if (!_warnedUnknownKeys.add(k)) continue;
      // **DEBUG 级**（2026-10-16 用户反馈「登录时一堆 warn」）：这是给开发看的
      // 「服务端可能加了新字段」提示，不是故障 —— 降级 + 每个键每个会话只说一次，
      // 既能从日志里发现真漏记，又不会每次登录刷屏吓人。带上路由，便于判断来源。
      logger.debugOnce(
        'mirror:$k',
        'mirror',
        '回包顶层键「$k」既没合并也不是已知回显（$route）—— 可能是新增数据结构；'
            '若属任务/资产状态，请补进 SaveState.applyResponse（否则会静默漏记）',
      );
    }
  }

  /// 把回包里的**单条**副本记录并进 `info.dungeon`
  /// （存档形状可能是 `{id: rec}` 或 `[{id, ...}]`，两种都兼容）。
  ///
  /// **不再回报"变了没"**（2026-10-17）：发不发通知一律由 [SaveState._bump] 说了算，
  /// 这里只负责把记录写进镜像 —— 旧写法在这里逐字段比对、拿比对结果决定通知，
  /// 那正是「漏判 → 界面停旧值」的温床（曾误判「重复刷同一关」为没变，见 commit 6ae8e21）。
  void _mergeDungeonRecord(
    Map<String, Object?> info,
    Map<Object?, Object?> rec,
  ) {
    final key = '${rec['id']}';
    final cur = info['dungeon'];
    if (cur is List) {
      final out = <Object?>[];
      var hit = false;
      for (final e in cur) {
        if (e is Map && '${e['id']}' == key) {
          out.add(rec);
          hit = true;
        } else {
          out.add(e);
        }
      }
      if (!hit) out.add(rec);
      info['dungeon'] = out;
      return;
    }
    final dst = cur is Map ? cur : <Object?, Object?>{};
    dst[key] = rec;
    info['dungeon'] = dst;
  }

  /// 建本成功时把这一关的 `dailyCount` 本地 +1 —— 官方客户端进战斗场景时就是这么做的
  /// （`CreateBattleCmd.as:104-107` → `LevelRecordVO.dailyFight()`：
  /// `_dailyCount = _dailyCount + 1`）。
  ///
  /// 只改**已有的**记录（存档形状两种都兼容）；没记录 = 这一关没有每日次数概念
  /// （配置表判不了）→ 不造一条假记录。`allCount` 不参与任何判断，不镜像。
  void _mirrorDailyFight(Map<String, Object?> info, Object? request) {
    final mid = request is Map ? asInt(request['mid']) : 0;
    if (mid <= 0) return;
    final d = info['dungeon'];
    Object? rec;
    if (d is Map) {
      rec = d['$mid'] ?? d[mid];
    } else if (d is List) {
      for (final e in d) {
        if (e is Map && asInt(e['id']) == mid) {
          rec = e;
          break;
        }
      }
    }
    if (rec is! Map) return;
    rec['dailyCount'] = asInt(rec['dailyCount']) + 1;
  }

  /// 面板事实更新（官方各 proxy：`MailManager.initData/removeData`、
  /// 神秘商店 `getMysteryShopBack`、天树王翼链、黑市 `backData`）。只认这几条
  /// 路由；其余回包不动面板。
  void _applyPanel(String route, Map<String, Object?> body, Object? request) {
    final p = panel;
    if (route == 'scene.mailHandler.getAllMail') {
      p.mail = body;
    } else if (route == 'scene.mailHandler.getAndRemoveMail') {
      // 官方 `MailManager.removeData(mailVo.id)`：用**本地发出去的** mailId。
      final mailId = request is Map ? request['mailId'] : body['mailId'];
      p.removeMail(mailId);
    } else if (route == 'scene.shopHandler.getMysteryShop' ||
        route == 'scene.shopHandler.buyMysteryShop') {
      // 官方 `ShopProxy.getMysteryShopBack` / `buyMysteryShopBack`：回包里的
      // `mysteryShop` 整块就是本地最新状态（读/买同形）。
      p.mysteryShop = body;
    } else if (route == kDungeonWingRoute) {
      // 官方打开天树王面板 / 打赢结算时读；回包顶层 `cnt` 是本周剩余次数。
      p.dungeonWing = body;
    } else if (route.startsWith('scene.shopHandler.getBlackMarket') ||
        route.startsWith('scene.shopHandler.buyBlackMarket') ||
        route.startsWith('scene.shopHandler.freeForceRefreshBlackMarket') ||
        route.startsWith('scene.shopHandler.forceRefreshBlackMarket')) {
      p.blackMarket = body;
      p.blackMarketIsActivity = route.endsWith('_activity');
    } else if (route == kWishPoolRoute) {
      p.wishPool = body;
    } else if (route == kDouble11DataRoute ||
        route == kDouble11ActivateRoute ||
        route == kDouble11LotteryRoute ||
        route == kDouble11Dog2CodeRoute ||
        route == kDouble11Code2DogRoute) {
      // 官方 `D11DProxy.initData`：读 / 激活 / 抽 / 送卡 / 兑换激活码回包顶层
      // `data` 都是最新卡状态（存量 / 已激活 / 兑换码记录），读到就整块替换。
      p.double11 = body;
    } else if (route == 'scene.activityHandler.wish') {
      // 许愿回包带最新 `wishData`（当天池子）；已选次数由 `everyWeekSetting`
      // 合并进存档镜像，状态规则从镜像 `everyWeek` 读。
      final old = p.wishPool;
      final cur = body['wishData'];
      if (cur != null) {
        p.wishPool = <String, Object?>{...?old, 'cur': cur};
      }
    }
  }

  void _mergeQuests(Map<String, Object?> info, Object? payload) {
    if (payload is List) {
      for (final q in payload) {
        _mergeQuest(info, q);
      }
    } else {
      _mergeQuest(info, payload);
    }
  }

  /// 按 id 覆盖一条任务（官方 `TaskManager.updateTask/pushTask` 整块覆盖
  /// `progress`/`status`）；镜像里没有该 id 就**追加**（`onQuestNew`）。
  void _mergeQuest(Map<String, Object?> info, Object? q, {int? forceStatus}) {
    if (q is! Map) return;
    final id = asInt(q['id'], orElse: -1);
    if (id < 0) return;

    // 统一成 `List<Object?>`（JSON 解码给 List<dynamic>，字面量可能给
    // List<Map<String, Object>> —— 后者的元素类型会在 add 时拒绝新 Map）。
    final raw = info['quest'];
    final list = <Object?>[...(raw is List ? raw : const <Object?>[])];
    // `cur` 用 dynamic：列表元素在 JSON 解码后是 dynamic，字面量里可能是
    // `Map<String, Object?>` —— dynamic 两边都安全。
    dynamic cur;
    for (final e in list) {
      if (e is Map && asInt(e['id'], orElse: -1) == id) {
        cur = e;
        break;
      }
    }
    if (cur == null) {
      cur = <String, Object?>{'id': id};
      list.add(cur);
    }
    for (final e in q.entries) {
      cur[e.key] = e.value;
    }
    if (forceStatus != null) cur['status'] = forceStatus;
    info['quest'] = list;
    // 记下"这条被合并过"—— 收尾据此**只刷新真的变了**的进度底数（见 `_flushProgressSnaps`）。
    _touchedQuestIds.add(id);
  }

  void _setQuestStatus(Map<String, Object?> info, int id, int status) {
    final list = info['quest'];
    if (list is! List) return;
    for (final e in list) {
      if (e is Map && asInt(e['id'], orElse: -1) == id) {
        e['status'] = status;
        _touchedQuestIds.add(id);
        return;
      }
    }
  }
}
