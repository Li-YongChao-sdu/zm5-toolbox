/// 会话级「面板事实」的**数据载体** —— 纯类型（无 IO、无 Flutter，DEV.md §3.1）。
///
/// 为什么放 `domain/`（2026-10-15 架构审计）：它被 **tasks/**（`daily_task.dart` 的
/// [DailyContext]、各可执行性规则）直接读，而**取数**过程（补拉那 4+1 条路由、
/// 需要 Logger/网络接缝）必须留在 `services/`。接口与纯数据进 domain、取数留 services。
///
/// 取数见 `services/panel_facts.dart` 的 `fetchPanelFacts`（它 re-export 本文件，
/// 原有 `import '.../services/panel_facts.dart'` 的调用方无需改动）。
///
/// 官方依据（`docs/archive/DAILY-PLAN.md` §6.2 / §8.8）：
/// * `controllers/scene/EnterRecordCmd.as:180` 在**进入存档之后**发
///   `CMD_START_REQUEST_DATA`（`controllers/item/StartRequestDataCmd.as`），一次拉：
///   邮件 / 神秘商店 / 双十一 / 师徒简单数据（**官方 4 条**）。
/// * `ServerPushMessageCmd.as:274`：收到 `onNewMail` 推送时再触发一次。
/// * 黑市**官方不在进档时拉**（打开黑市面板才 `getBlackMarket[_activity]`）；
///   我们为了让 UI **跑前**能判黑市状态，**进档多拉 1 条**（P0 偏差，已登记 §8.8）。
/// * 许愿池**官方打开面板才拉**；我们进档多拉 1 条，让日常页打开就能看到
///   「还能许愿几次 / 昨日奖励能不能领」（P0 偏差 DEVIATIONS #14；只读、不落盘）。
library;

import '../core/util.dart';

/// 进档后补拉到的面板数据（一条都拿不到也正常：活动没开 / 没权限）。
///
/// **宠物等级 / 斗宠上阵阵容**这两个字段不是补拉来的：它们是**「进入档」那一份整档**
/// 派生的（`SaveState.enter` 写入），因为日常页只拿得到这个「跑前事实」对象。
class PanelFacts {
  Map<String, Object?>? mail;
  Map<String, Object?>? mysteryShop;
  Map<String, Object?>? double11;
  Map<String, Object?>? apprentice;

  /// 黑市快照（`{blackMarket:{data:{shopId→num}}}`）。
  Map<String, Object?>? blackMarket;

  /// 上面这份快照是不是「活动黑市」（决定用哪张摊位配置表）。
  bool blackMarketIsActivity = false;

  /// 许愿池快照（`getWishPoolInfo` 回包：`{curKey,lastKey,cur,last}`）。
  ///
  /// 官方是**打开许愿池面板**时才拉；我们为了让日常页**打开就能看到**今天
  /// 还能不能许愿 / 昨日奖励能不能领，在进档时补拉一次（只读；不落盘）。
  /// 之后 `wish` / `getWishReward` 回包会就地更新它。
  Map<String, Object?>? wishPool;

  /// 天树王翼链快照（`getDungeonWingId` 回包：`{cnt, dungeonId}`）。
  ///
  /// 官方是**打开天树王面板 / 打赢结算**时才拉；我们为了让日常页**打开就能
  /// 看到**「本周剩余 N 次」（用尽 → 已完成），在进档时补拉一次（只读）。
  /// `beginDungeonWing` 回包（`cnt` 已扣）会就地更新它；**不落盘**（同 #14/#6 口径）。
  Map<String, Object?>? dungeonWing;

  /// 翼链**本周剩余次数**（回包顶层 `cnt`）；`null` = 没拉到 / 不是数字（判不了）。
  ///
  /// 有效性（0..2）由 `sky_tree.dart::skyTreeWeeklyCntOf` 校验，这里只做取值。
  int? get dungeonWingCnt {
    final v = dungeonWing?['cnt'];
    return v is num ? v.toInt() : int.tryParse('$v');
  }

  /// 联盟药园快照（`getGardenInfo` 回包：`{garden:{uid, soilCnt, serverTime, soil}}`）。
  ///
  /// 官方是**打开药园面板**时才拉；我们为了让日常页**打开就能看到**
  /// 「可收 N 块 / 还剩 N 分钟」，在进档时补拉一次（只读；偏差见 DEVIATIONS #19）。
  /// 任务 / 弹窗每次跑前会再读一次，回包经 `SaveState.applyResponse` 写进
  /// `info.garden` —— 所以规则读的是 `ctx.rawInfo`，这份只作「进档那一眼」的兜底。
  Map<String, Object?>? garden;

  /// 背包里宠物的**最高等级**（斗宠大会「宠物上阵门槛」判据，`ChallengeApply[id=2]
  /// .level = 24`）。
  ///
  /// **来源是「进入档」那一份整档**（`info.bag.pet`，官方 `PetHorseManager.initData`
  /// 的唯一来源），由 `SaveState.enter` 派生写进本对象 —— 不是补拉出来的：
  /// 日常页跑前只拿得到这个「跑前事实」对象（`ui/pages/daily_page.dart` 只传它，
  /// 不传整档），规则要读宠物等级就只能从这里读。
  /// `null` = 判不了（未进档）；`0` = 有宠物背包但一只都没有。
  int? petMaxLevel;

  /// 斗宠大会**上阵阵容**里的宠物条数（存档 `info.petTeam`，斗宠可执行判据）。
  ///
  /// 来源同 [petMaxLevel]：**「进入档」那一份整档**派生（`SaveState.enter`），不是补拉。
  /// `null` = 判不了（未进档 / 读不到）；`0/1/2` = **不足 3 只**；`>=3` = 够上阵。
  int? petLineupCount;

  DateTime? fetchedAt;

  /// 徒弟数（`getApprenticeshipSimpleData` 的 `my.apprenticeCnt`）；`null` = 没拉到。
  ///
  /// **为什么必须读 `apprenticeCnt`**：进档只发 `getApprenticeshipSimpleData`，那条回包
  /// **只有 `{my:{isGiveLesson, apprenticeCnt}, master:{...}}`、根本没有 `userdata`**
  /// （真号抓包实测）——`userdata` 要打开师徒面板拉完整数据才有。旧的 `hasStudent`
  /// 只认 `userdata` → 有徒弟也判成「未收徒」，授课任务一直点不动（2026-10-27 用户报）。
  int? get apprenticeCount {
    final my = apprentice?['my'];
    if (my is! Map) return null;
    final n = my['apprenticeCnt'];
    if (n is num) return n.toInt();
    // 兜底：完整数据里的徒弟列表（官方 `TSManager.hasStudent` 的口径）。
    final ud = my['userdata'];
    if (ud is List) return ud.length;
    if (ud is Map) return ud.length;
    return null;
  }

  /// 有徒弟（`my.apprenticeCnt > 0`，官方红点判据 `TSManager.as:399` 同一条）。
  bool get hasStudent => (apprenticeCount ?? 0) > 0;

  /// 邮件条数（0 = 没有邮件）。
  int get mailCount => _listOf(mail, const ['mails', 'mail', 'data']);

  /// **有附件**的邮件条数（`subType != ""`，官方 `MailListView.setData:168`）：
  /// 只有它 > 0，邮件任务才真的领得到东西。
  int get mailWithAttachmentCount {
    final list = mail?['mails'];
    if (list is! List) return 0;
    var n = 0;
    for (final m in list) {
      if (m is Map) {
        final sub = m['subType'];
        if (sub is String && sub.isNotEmpty) n++;
      }
    }
    return n;
  }

  /// 神秘商店的 `mysteryShop` 节点（`{count, time, stall}`）；null = 没拉到。
  ///
  /// 官方读的是**回包的 `mysteryShop` 子对象**（`ShopProxy.getMysteryShopBack`：
  /// `param1.mysteryShop.count` / `param1.mysteryShop.stall`，`ShopProxy.as:245-246`），
  /// 而这里存的是整包 —— 所以必须下钻一层，别在顶层找 `count`（旧写法读错过）。
  Map<String, Object?>? get mysteryShopData => mysteryShopOf(mysteryShop);

  /// 今日**已购买次数**（`mysteryShop.count`）。
  ///
  /// 不是「剩余刷新次数」——这玩法**没有刷新**；上限 = `Common.mysteryShopNum`
  /// 按 VIP 等级分段（`ShopMysteryView.as:87-92`）。null = 回包里没有该字段（判不了）。
  int? get mysteryBoughtCount => mysteryShopBoughtOf(mysteryShop);

  /// 当前还在售的格子：`槽位 → MysteryShop 表键`（`mysteryShop.stall`）。
  /// 不在字典里 = 已买走 / 未开放（官方按它填 5 个格子，`ShopMysteryView.as:100-123`）。
  Map<String, int> get mysteryStall => mysteryShopStallOf(mysteryShop);

  /// 官方 `MailManager.removeData(mailId)`：领完邮件把它从列表里删掉。
  void removeMail(Object? mailId) {
    final m = mail;
    final list = m?['mails'];
    if (m == null || list is! List) return;
    m['mails'] = [
      for (final x in list)
        if (!(x is Map && '${x['id']}' == '$mailId')) x,
    ];
  }

  int _listOf(Map<String, Object?>? m, List<String> keys) {
    if (m == null) return 0;
    for (final k in keys) {
      final v = m[k];
      if (v is List) return v.length;
      if (v is Map) return v.length;
    }
    return 0;
  }
}

/// 双十一神汪卡（官方 `D11DProxy`）的五条路由。
///
/// 读 / 激活 / 抽 / 送兑换码 / 兑换码换卡的回包**同形**：顶层 `data`（11 种卡存量
/// + `dogPos` + `codeLog`）+ `cnt` / `yuanbao`，送卡回包另带 `cdkey`
/// （`D11DProxy.as:25-37,113-168`）。
/// 读卡在官方 `CMD_START_REQUEST_DATA` 里本来就会发（见 `services/panel_facts.dart`）。
const String kDouble11DataRoute = 'scene.activityHandler.getDouble11Data';
const String kDouble11ActivateRoute = 'scene.activityHandler.activeDouble11Dog';
const String kDouble11LotteryRoute = 'scene.activityHandler.double11Lottery';
const String kDouble11Dog2CodeRoute = 'scene.activityHandler.double11Dog2Code';

/// 使用好友给的兑换码换神汪卡（`D11DProxy.as:136-145`，`D11DCodeView` 的
/// 「使用」按钮发 `{cdkey}`；回包同形整包）。
const String kDouble11Code2DogRoute = 'scene.activityHandler.double11Code2Dog';

/// 神秘商店回包的 `mysteryShop` 节点（`{count, time, stall}`）。
///
/// 读/买两条路由的回包**同形**，官方还把买完的回包当整份本地状态用
/// （`ShopProxy.buyMysteryShopBack → getMysteryShopBack`，`ShopProxy.as:265-271`），
/// 所以任务和可执行性规则共用这一份解析，别各写一套。
Map<String, Object?>? mysteryShopOf(Object? body) {
  if (body is! Map) return null;
  final m = body['mysteryShop'];
  return m is Map ? m.cast<String, Object?>() : null;
}

/// 今日**已购买次数**（`mysteryShop.count`）；null = 回包里没这个字段（判不了）。
int? mysteryShopBoughtOf(Object? body) {
  final m = mysteryShopOf(body);
  return m == null || !m.containsKey('count') ? null : asInt(m['count']);
}

/// 当前还在售的格子：`槽位 → MysteryShop 表键`。
///
/// 官方 `ShopProxy.getMysteryShopBack` 按值取配置行（`getConfigVoById(id,"MysteryShop")`，
/// 表键 = 行内 `id`），**不在 `stall` 里就是已买 / 未开放**。
Map<String, int> mysteryShopStallOf(Object? body) {
  final s = mysteryShopOf(body)?['stall'];
  if (s is! Map) return const <String, int>{};
  return <String, int>{for (final e in s.entries) '${e.key}': asInt(e.value)};
}
