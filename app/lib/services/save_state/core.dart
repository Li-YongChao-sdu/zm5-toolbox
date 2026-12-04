/// 会话存档镜像 —— 官方客户端本地存档模型的等价物（P0 落地，DEV.md §0.3）。
///
/// 官方依据（反编译源码逐条对照）：
/// * **整档只在「进入档」时读一次**：`EnterRecordCmd.as:88-104` 发
///   `connector.entryHandler.entry(index)`；回包 `info` 经 `StartGameCmd`
///   `updateFromObject` **全量覆盖** `PlayerInfoVO`，并用 `auth.user` 的
///   `ticket/yuanbao/jingshu` 覆盖（`StartGameCmd.as:40-47`）。同档内切
///   p1/p2 不重读；没有手动刷新、没有周期重读。
/// * **之后靠回包字段增量**：`give`/`consume` 的 `coin{subType,count}` →
///   `UserModelManager.updateMoney/addExp`（`:401-490`）加减时光能量/点券/元宝/
///   灵魂；道具走背包增删（`GiveItemCmd`/`ConsumeItemCmd`）；任务与每日设置
///   由 `TaskProxy`/`DailyTaskProxy`/`EveryDaySetting.initData` 覆盖。
/// * **推送补齐事件**：`onQuestFinish`/`onQuestNew`/`onRecharge`/`onVIPUpgrade`
///   （`ServerPushMessageCmd.as:211-296`）。
/// * **按需拉取**：战力由 `FightPowerManager.getPower` 主动请求，不随回包附带。
///
/// 本类持有**在场档**的一份 `info` 镜像（raw），视图（可执行性 ctx、资产快照）都由它算。
/// 「整档解析」与「已镶嵌羽毛」的**派生结果按 revision 缓存**（[_execCache] / [_featherCache]）：
/// 镜像一变就经 [_bump] 置空，下一次读重新解析 —— 缓存不是第二份真相，只是省掉重复解析。
///
/// 生命周期与**在线会话**一致：`SessionRegistry` 持有；退出登录 / 断线 /
/// 应用退出即丢弃（官方断线重连会重新进入档，我们靠 `enter` 重读）。
library;

import '../../core/clock.dart';
import '../../core/logger.dart';
import '../../core/util.dart';
import '../../domain/account.dart';
import '../../domain/bag.dart';
import '../../domain/bag_manage.dart';
import '../../domain/equipment.dart';
import '../../domain/fairy.dart';
import '../../domain/fairy_trial.dart';
import '../../domain/feather.dart';
import '../../domain/formation_flag.dart';
import '../../domain/garden.dart';
import '../../domain/magic_weapon.dart';
import '../../domain/mirror.dart';
import '../../domain/pet_collect.dart';
import '../../domain/pet_training_mirror.dart';
import '../../domain/rune.dart';
import '../../domain/snapshot.dart';
import '../../domain/title.dart';
import '../../domain/wing.dart';
import '../../game/archive.dart';
import '../../tasks/daily_task.dart';
import '../../tasks/service/online_progress.dart';
import '../forum_signin_record.dart';
import '../function_open_catalog.dart';
import '../panel_facts.dart';

part 'apply.dart';
part 'context.dart';
part 'merge.dart';

class SaveState {
  SaveState(
    this.clock, {
    this.log,
    this.onChanged,
    this.tableReader,
    this.accountId,
  });

  final Clock clock;

  /// 这份镜像是哪个账号的（`SessionRegistry` 注入），后台服务据此找回账号对象。
  final String? accountId;

  /// 配置表读取器（组合根注入 `GameInfoService.table`）：经验/等级合并要查
  /// `EXP`（升级阈值）与 `Common`（等级上限），不注入则不更新等级。
  final Object? Function(String table)? tableReader;

  /// 可选日志（`SessionRegistry` 注入）：只为「服务端新增了顶层字段但我们没合并」
  /// 这类**静默漏记**报警用（见 [_warnUnknownKeys]）。null = 不报警（单测便捷构造）。
  final Logger? log;

  /// 内容变更回调（**P4：状态由谁改，通知就由谁发**）—— 权威源自己发通知，
  /// 消费方（`SessionRegistry.mirrorChanges` → `mirrorRevisionProvider`）单点订阅。
  /// 由 [_bump] 统一调用；null = 不通知（单测便捷构造）。
  final void Function()? onChanged;

  /// 镜像版本号：每发生一次**可能改了内容**的写入就 +1。
  ///
  /// 给读侧的"变了没"判据 —— 镜像是个**可变对象**，读的人自己看不出手里那份过期了没有
  /// （`ui/` 侧见 `mirrorRevisionProvider`）。
  int get revision => _revision;
  int _revision = 0;

  /// 今日已消耗点券（**gross consume**，由 `TicketLedger` 写入的展示副本）。
  ///
  /// 预算判断以按账号的 `TicketLedger` 为准；这里这份用于会话内 UI / 通知。
  /// 每次变化都走 [_bump] → `mirrorRevision` → `stateRevision` 刷到 UI。
  int get ticketSpentToday => _ticketSpentToday;
  int _ticketSpentToday = 0;

  /// 免费次数已被服务端确认用完的关卡（`canEnterCopy == 500`）。
  ///
  /// **只活在本次会话里**（跨天清空、退出登录清空，不落盘）：它只是"服务端最近
  /// 一次这么说"的提示，真正的次数一律按实时镜像里的 `dailyCount` 现算 ——
  /// 兑换次数 / 进本成功都会把它清掉（见 [clearAllFreeExhausted]）。
  Set<int> get freeExhaustedMids =>
      Set<int>.unmodifiable(_freeExhaustedMids);
  final Set<int> _freeExhaustedMids = <int>{};

  String? _ticketDay;

  /// 跨天重置，并返回是否真的跨天（账本据此清掉“意外消耗”标记）。
  ///
  /// 用**服务器日期**（`SaveState.serverTime`），与游戏日常重置一致；
  /// 不能拿本机日期判断，否则跨时区 / 改系统时间会提前清空预算。
  bool rollTicketDayChanged(DateTime serverTime) {
    final changed = _resetTicketDay(serverTime);
    if (changed) _bump();
    return changed;
  }

  /// 实际归零；返回是否发生了变化（enter 内部静默调用，最后统一 `_bump`）。
  bool _resetTicketDay(DateTime serverTime) {
    final day = _ticketDayKey(serverTime);
    if (_ticketDay == day) return false;
    _ticketDay = day;
    _ticketSpentToday = 0;
    _freeExhaustedMids.clear();
    return true;
  }

  void addTicketSpent(int amount) {
    if (amount <= 0) return;
    _ticketSpentToday += amount;
    _bump();
  }

  void markFreeExhausted(int mid) {
    if (mid <= 0 || !_freeExhaustedMids.add(mid)) return;
    _bump();
  }

  void clearFreeExhausted(int mid) {
    if (mid <= 0 || !_freeExhaustedMids.remove(mid)) return;
    _bump();
  }

  /// 清掉**所有**「服务端说过免费次数用完」的关卡。
  ///
  /// 进本成功 / 兑换次数成功后调用：这两件事都会让旧的「用完了」结论过期
  /// （兑换会把 `dailyCount` 减回去、进本说明这会儿真能跑）。界面下一步按
  /// 实时镜像重新算，不再被旧结论压成 0。
  void clearAllFreeExhausted() {
    if (_freeExhaustedMids.isEmpty) return;
    _freeExhaustedMids.clear();
    _bump();
  }

  static String _ticketDayKey(DateTime t) =>
      '${t.year}-${t.month.toString().padLeft(2, '0')}-'
      '${t.day.toString().padLeft(2, '0')}';

  /// **写入收口**（P4）：任何改镜像（整档 / 面板事实 / 回包增量）的动作都经这里。
  ///
  /// 这里**不做"变了没"的判断** —— 旧的 `changed` 自报账本已删：判断权一旦摊给每个
  /// 写点，漏报就是**静默**的（界面停旧值，编译与测试都不报）。2026-10-17 用户报的
  /// 「刷新不及时」正是这个：领取邮件的回包只动了面板事实，而面板更新压根不进那个
  /// 账本（`_applyPanel` 返回 void），于是**一条通知都不发**。
  ///
  /// 现在：改了一定通知；没改也可能通知（白跑一次重算，无害且便宜）。
  void _bump() {
    // 解析缓存与镜像同生共死：每次「可能改了内容」的写入都置空，下一次读重新解析。
    // 放在这里（唯一写入收口）而不是各写点自己清 —— 漏清就会读到旧值，且是静默的。
    _execCache = null;
    _featherCache = null;
    _revision++;
    onChanged?.call();
  }

  int? _slot;
  Map<String, Object?>? _info;

  /// 领到**活跃度任务**奖励后，把这条任务的 `activePoint` 加进当日 + 当周活跃度。
  ///
  /// 官方就是这么做的（`GrowthProxy.as:35-41` `commitBack`：
  /// `EveryDaySetting.activePoint += vo.activePoint` 且 `EveryWeekSetting` 同样加），
  /// 属于 P0「客户端本地会算出来的结果，我们照做都算对齐」。
  ///
  /// **为什么必须本地加**：`scene.questHandler.commitQuest` 的回包**不带**
  /// `everyDaySetting`（服务端只在自己那边记点数），不本地累加就要等**重登**才看到
  /// 新点数 —— 用户 2026-10-25 报的「任务奖励明明领了、日档位还提示差 30，重登才能领」
  /// 就是这个。加了之后同一趟 run 里刚够门槛的档位当场就能领。
  ///
  /// 只该在**确认领取成功**（`code == 200`）后调用，[points] 取自 `Liveness` 表那一行。
  void addLivenessPoint(int points) {
    if (points <= 0) return;
    final info = _info;
    if (info == null) return;
    for (final key in const <String>['everyDaySetting', 'everyWeekSetting']) {
      final cur = info[key];
      final dst = cur is Map ? cur : <String, Object?>{};
      dst['activePoint'] = asInt(dst['activePoint']) + points;
      info[key] = dst;
    }
    _bump();
  }

  /// 成功**接取**一条日常任务后，把 `everyDaySetting.dailyQuestCnt` 本地 +1。
  ///
  /// 官方 `TaskProxy.acceptBack` → `updateDayNum(resp)`：回包带 `everyDaySetting`
  /// 才整块更新（`TaskProxy.as:69-76,133-140`）；`dailyQuestCnt` 就是「今天已接几条」，
  /// 客户端拿它算剩余名额（`TaskManager.dayTaskNum`）。回包**没带**时由调用方补这一下，
  /// 否则第二趟会按旧名额继续接 → 服务端拒包（任务标红）。
  ///
  /// 只在**确认接取成功**（`code == 200`）后调用，且回包确实没带该字段时调用。
  void addDailyQuestCnt() {
    final info = _info;
    if (info == null) return;
    final cur = info['everyDaySetting'];
    final dst = cur is Map ? cur : <String, Object?>{};
    dst['dailyQuestCnt'] = asInt(dst['dailyQuestCnt']) + 1;
    info['everyDaySetting'] = dst;
    _bump();
  }

  /// 整档解析结果缓存（[execContextOf]）：日常页一次构建最多拼 3 份 `DailyContext`，
  /// 原先每份都整档重解析一遍（任务表 / 副本记录 / 面板字段…）。
  ///
  /// **失效只经 [_bump]**（进档 / 离开 / 回包 / 推送 / 面板事实）—— 那些之外镜像不会变，
  /// 缓存内容也就一直有效。**不含活的 `serverTime`**：`buildContext` 仍把
  /// [SaveState.serverTime] 的当前值传给 [DailyContext]（这里 record 里的那份不是权威）。
  ExecContext? _execCache;

  /// 「已镶嵌羽毛」解析结果缓存（[ownedFeathersOf]），失效同样只经 [_bump]。
  ({List<OwnedFeather> feathers, bool known})? _featherCache;

  /// 整档解析（命中缓存则直接复用）。
  ExecContext _execContext() => _execCache ??= execContextOf(_info);

  /// 已镶嵌羽毛解析（命中缓存则直接复用）。
  ({List<OwnedFeather> feathers, bool known}) _feathers() =>
      _featherCache ??= ownedFeathersOf(_info);

  DateTime _timeBase = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime _timeLocal = DateTime.fromMillisecondsSinceEpoch(0);
  PanelFacts? _panel;

  /// **「累计在线时长」各任务的进度底数**：quest id → (上次读到的 progress 字典,
  /// 那刻的服务器时间)。由 [enter] 种下、由「回包/推送真的带来新进度」时刷新；
  /// **读不到 / 空 / 值没变 → 保留旧的**（防被无关回包擦掉底数）。
  /// 求值一律走 [online_progress.dart] 那份唯一模型（不碰会变的 `quest[]`）。
  final Map<int, QuestProgressSnapshot> _progressSnaps =
      <int, QuestProgressSnapshot>{};

  /// 本次回包 / 推送里被合并过的 quest id —— 收尾时据此**只刷新真正变了**的快照。
  final Set<int> _touchedQuestIds = <int>{};

  /// 洗练的**待确认**结果：`{entityId, old, new}`。
  ///
  /// 官方材料/凤绒档洗完一定弹「保留/替换」（`WingProxy.as:155-161`），
  /// `featherSureRest` 才决定写哪一份（`FeatherSureMediator.as:22-43`）。
  /// 这里照做：洗练回包先记着，确认回包再按 `replace` 写镜像。
  Map<String, Object?>? _pendingFeather;

  /// 符魂洗练的**待确认**结果：`{entityId, old, new}`。
  ///
  /// 官方洗练回包只给候选 `newAttr`（`MagicWeaponProxy.washRuneBack`），
  /// **不发 `confirmResetRuneAttr` 就等于服务端保留原属性** —— 照做：先记着，
  /// 确认回包回来再写（回包带 `rune` 用它，没带就用这份 `new`）。
  Map<String, Object?>? _pendingRune;

  /// 阵法洗练的**待确认**结果：`{entityId, old, new}`。
  ///
  /// 官方洗完一定弹「保留 / 替换」（`ForProxy.as:96-109`），
  /// `formationFlagSureRest` 的 `replace` 才决定写哪一份。
  Map<String, Object?>? _pendingFormation;

  /// 已经报警过的未知顶层键（每个键只喊一次，免得刷屏）。
  final Set<String> _warnedUnknownKeys = <String>{};

  /// 在场档号（`null` = 未进入任何档）。
  int? get slot => _slot;

  /// 是否已进入某档（有整档镜像）。
  bool get entered => _slot != null && _info != null;

  /// 是否**正处在** [index] 档。
  bool isIn(int index) => _slot == index && _info != null;

  /// 在场档的整档镜像（`null` = 未进入）。
  Map<String, Object?>? get info => _info;

  /// 在场档的背包子树（`info.bag`：`item/equip/warehouseItem/...` 各分类 +
  /// `*BagMax` 容量；官方 `EnterRecordCmd.as:120` 同源）。
  ///
  /// **UI 读背包的唯一入口** —— 不再经 `SlotInfo.bag` 那份副本
  /// （2026-10-17 收口，§0.3）。`null` = 未进档 / 整档里没有背包。
  Map<String, Object?>? get bag {
    final b = _info?['bag'];
    return b is Map ? b.cast<String, Object?>() : null;
  }

  /// 进档后补拉的面板事实（官方 `CMD_START_REQUEST_DATA`，见 `panel_facts.dart`）。
  ///
  /// 懒建空对象：未进档 / 没拉到任何一条时也给调用方一个可读的空事实。
  PanelFacts get panel => _panel ??= PanelFacts();

  void setPanelFacts(PanelFacts facts) {
    // 进档时写进旧事实对象的**整档派生值**要带到新对象上（补拉会替换整个对象，
    // 否则 `enter` 那一步算的宠物等级 / 斗宠上阵阵容会被冲掉）。
    facts.petMaxLevel ??= _panel?.petMaxLevel;
    facts.petLineupCount ??= _panel?.petLineupCount;
    _panel = facts;
    // 补拉是**进档之后**异步到的（`slot_ops.enterSlot`）：面板事实进镜像了就得通知，
    // 否则「师父/徒弟、邮件、黑市」这类判据要等下一次别的事件才刷新。
    _bump();
  }

  /// 当前服务器时间（官方 `setTimeOnline`：基准 + 本地流逝，无定时器）。
  DateTime get serverTime => _timeBase.add(clock.now().difference(_timeLocal));

  /// 「累计在线时长」各任务的进度底数（只读视图）；未进档 / 无 → 空表。
  /// 规则/任务据此经 `online_progress.dart` 纯函数推导（不直接读会变的 `quest[]`）。
  Map<int, QuestProgressSnapshot> get progressSnaps => _progressSnaps;

  // ------------------------------------------------------------------
  // 进入 / 离开档（官方选档进入 / 断线丢弃）
  // ------------------------------------------------------------------

  /// 进入档：整档覆盖（官方 `StartGameCmd.updateFromObject`）+
  /// `auth.user` 的 `ticket/yuanbao/jingshu` 覆盖（官方 `:40-47`）。
  void enter(int index, Object? entryBody, {Object? authBody}) {
    final info = Map<String, Object?>.from(SaveData(entryBody).info);
    final user = (authBody is Map) ? authBody['user'] : null;
    if (user is Map) {
      for (final k in const ['ticket', 'yuanbao', 'jingshu']) {
        final v = user[k];
        if (v is num) info[k] = v.toInt();
      }
    }
    _info = info;
    _slot = index;
    // 宠物「跑前事实」（整档派生）：日常页只拿得到 `panel` 对象（不传整档），
    // 所以进档时就在这里现算一份 ——
    //  * 宠物最高等级（`info.bag.pet`）；
    //  * 斗宠上阵阵容条数（`info.petTeam`，斗宠可执行判据）。
    panel.petMaxLevel = petMaxLevelOf(info);
    panel.petLineupCount = petArenaLineupOf(info);
    final now = clock.now();
    _timeBase = execContextOf(info, now: now).serverTime;
    _timeLocal = now;
    // 进档只静默重置账本日期；通知由本方法末尾的统一 `_bump` 发一次。
    _resetTicketDay(serverTime);
    // 「累计在线时长」底数：整档里凡是带可解析 `progress` 的任务 → 各记一份快照
    // （锚点 = 这份整档的服务器时刻）。之后就靠回包增量刷新（见 [_flushProgressSnaps]）。
    _progressSnaps.clear();
    _touchedQuestIds.clear();
    _pendingFeather = null;
    _pendingRune = null;
    _pendingFormation = null;
    _seedProgressSnaps(info);
    _bump();
  }

  /// 离开档（退出登录 / 断线）：镜像清空（下次进入重读整档）。
  void leave() {
    _slot = null;
    _info = null;
    _panel = null;
    _progressSnaps.clear();
    _touchedQuestIds.clear();
    _pendingFeather = null;
    _pendingRune = null;
    _pendingFormation = null;
    _ticketDay = null;
    _ticketSpentToday = 0;
    _freeExhaustedMids.clear();
    _bump();
  }

  // ------------------------------------------------------------------
  // 增量（官方 RequestProxy.updateSaveData + 各 proxy initData）
  // ------------------------------------------------------------------

  /// 消费一条**成功**回包（总闸：无 code 丢弃、非 200 不动，
  /// 官方 `RequestServerCmd.as:74-99`）。整档 `entry`/`auth` 走 [enter]，这里跳过。
  void applyResponse(String route, Object? resp, {Object? request}) {
    if (route == 'connector.entryHandler.entry' ||
        route == 'connector.entryHandler.auth') {
      return;
    }
    final m = successBodyOf(resp);
    if (m == null) return;

    // 面板事实（官方各 proxy 的 `initData` / `backData` / `removeData`）：
    // 用回包更新本地 → 跑完 UI 判据自动是对的，**不需重拉**。
    _applyPanel(route, m, request);
    _warnUnknownKeys(route, m);

    final info = _info;
    if (info == null) {
      // 还没进档：整档增量无处可并，但**面板事实刚被更新**（补拉 / 回包带面板数据）
      // —— 照样通知，让读侧自己决定要不要重算。
      _bump();
      return;
    }

    // 按数据家族分块合并（实现在 `apply.dart`）；**顺序与原实现一致**，别随意重排。
    _applyQuestBlock(info, m, route);
    _applyPetAndWingBlock(info, m, route, request);
    _applyWeaponAndFormationBlock(info, m, route, request);
    _applyWorldSettingsBlock(info, m);
    _applyWorldPanelsBlock(info, m, route);
    _applyAssetBlock(info, resp, route, request);
    _applyCharacterBlock(info, m, resp, route, request);
    _applyWeaponTailBlock(info, m, route);
    _applyDungeonBlock(info, m, route, request);
    applyPetTrainingResponse(info, route, resp, request);

    // 「累计在线时长」底数：只刷新**本次真的变了**的任务快照（读不到/没变 → 保留）。
    _flushProgressSnaps();

    // 收口（P4）：**一律**经 [_bump] 发通知 + 版本号 +1 —— 上面这些合并分支
    // 一律不报"变了没"（旧 `changed` 账本已删），漏报在结构上不再可能。
    _bump();
  }

  /// 消费一条服务端推送（官方 `ServerPushMessageCmd.as:211-296`）。
  ///
  /// 载荷既可能是裸对象/数组，也可能是 `{type, message}` 信封 —— 两种都接受。
  void applyPush(Object? route, Object? body) {
    final info = _info;
    if (info == null) return;
    var type = '$route';
    var payload = body;
    if (body is Map && body['type'] is String && body.containsKey('message')) {
      type = body['type'] as String;
      payload = body['message'];
    }
    // 推送同样走收口（[_bump]）：认得的事件写进镜像、认不得的**什么都没写**，
    // 两种情况都发一次通知 —— 不在这里判断"变了没"（判断权不给写点，见 [_bump]）。
    applyPetTrainingPush(info, type, payload);
    switch (type) {
      case 'onQuestFinish':
      case 'onQuestNew':
        _mergeQuests(info, payload); // TaskManager.updateTask/pushTask
      case 'onRecharge':
        // ServerPushMessageCmd.as:236-245：playerInfo.pointTicket = message.remain
        if (payload is Map && payload['remain'] is num) {
          info['ticket'] = (payload['remain'] as num).toInt();
        }
      case 'onVIPUpgrade':
        // :293-296 VipModelManager.initData(message.vip)
        final vip = payload is Map ? payload['vip'] : null;
        if (vip is Map) {
          info['vip'] = Map<String, Object?>.from(vip);
        }
    }
    // 「累计在线时长」底数：推送里的任务更新同样刷新快照（只对真的变了的）。
    _flushProgressSnaps();
    _bump();
  }

  // ------------------------------------------------------------------
  // 「累计在线时长」进度底数（唯一模型见 `tasks/service/online_progress.dart`）
  // ------------------------------------------------------------------

  /// 进档整档：把每一条带**可解析 `progress`** 的任务记成初始快照（锚点 = 进档时刻）。
  void _seedProgressSnaps(Map<String, Object?> info) {
    final quests = info['quest'];
    if (quests is! List) return;
    for (final q in quests) {
      if (q is! Map) continue;
      final id = asInt(q['id'], orElse: -1);
      if (id < 0) continue;
      final snap = _snapOf(q);
      if (snap != null) _progressSnaps[id] = snap;
    }
  }

  /// 从一条任务行取快照；`progress` 缺字段 / 空字典 → 按**空底数**建锚点
  /// （在线任务进档那一刻可能还没下发 progress，不建锚点会让倒计时永远不动）。
  QuestProgressSnapshot? _snapOf(Object? row) {
    if (row is! Map) return null;
    final p = row['progress'];
    final progress = p is Map ? p : const <Object?, Object?>{};
    return QuestProgressSnapshot(Map<Object?, Object?>.from(progress), serverTime);
  }

  /// 回包 / 推送收尾：只对**本次被合并过、且进度真的变了**的任务刷新快照。
  ///
  /// **读不到 / 值没变 → 一律保留旧快照** —— 这是"表被擦、账不动"的落点（见模型文件头）：
  /// 无关回包把 `quest[].progress` 冲掉时，推导仍能从旧底数 + 流逝继续算出数字。
  void _flushProgressSnaps() {
    if (_touchedQuestIds.isEmpty) return;
    final quests = _info == null ? null : _info!['quest'];
    for (final id in _touchedQuestIds) {
      final fresh = _snapOf(_questRowOf(quests, id));
      if (fresh == null) continue; // 读不到 → 保留旧的
      final old = _progressSnaps[id];
      // 回包把 progress 冲空：空底数不覆盖已有底数（保留旧锚点继续倒计时）。
      if (fresh.progress.isEmpty && old != null) continue;
      if (old != null && _sameProgress(old.progress, fresh.progress)) {
        continue; // 值没变 → 不挪锚点（挪了会把"已流逝"清零）
      }
      _progressSnaps[id] = fresh;
    }
    _touchedQuestIds.clear();
  }

  Map<Object?, Object?>? _questRowOf(Object? quests, int id) {
    if (quests is! List) return null;
    for (final q in quests) {
      if (q is Map && asInt(q['id'], orElse: -1) == id) return q;
    }
    return null;
  }

  /// 两份 `progress` 字典键值是否一致（值按字符串比，兼容数字/字符串）。
  bool _sameProgress(Map<Object?, Object?> a, Map<Object?, Object?> b) {
    if (a.length != b.length) return false;
    for (final e in a.entries) {
      if (!b.containsKey(e.key)) return false;
      if ('${b[e.key]}' != '${e.value}') return false;
    }
    return true;
  }

  // ------------------------------------------------------------------
  // 视图（现算，不缓存）
  // ------------------------------------------------------------------

  /// 当前可执行性上下文（pipeline 每步调用）。
  ///
  /// **唯一构造入口**在 [dailyContextOf]：日常页也走同一处，避免两处各拼一份、
  /// 漏传字段导致规则判据恒取默认值（竞技场报名「已报名」就是这样丢过的）。
  /// 这里只负责把**镜像 + 面板 + 权威服务器时间**喂进去。
  DailyContext buildContext({
    required SlotInfoRef slotInfo,
    required FunctionOpenCatalogBase catalog,
    required bool hasStudent,
    Object? Function(String table)? tables,
    String? accountId,
    bool hasWebLogin = false,
    ForumSigninRecordBase? forumSigninRecord,
    int? Function(String itemId)? bagCount,
    String? Function(String propId)? itemName,
    Map<String, Object?> stepParams = const <String, Object?>{},
    Map<String, Map<String, Object?>> stepParamsByType =
        const <String, Map<String, Object?>>{},
    bool taskCatalog = false,
  }) {
    // 整档解析 / 羽毛解析各取一次（同一 revision 内复用，见 [_execContext] / [_feathers]）。
    final exec = _execContext();
    return dailyContextOf(
      info: _info,
      panel: panel,
      // 镜像的服务器时间 = 基准 + 本地流逝（比整档里那份固定的 `serverTime` 新）。
      // **活的**，不走缓存（缓存里那份 record 只用于静态字段）。
      serverTime: serverTime,
      exec: exec,
      freeExhaustedMids: _freeExhaustedMids,
      feathers: _feathers(),
      // 「累计在线时长」各任务的进度底数 —— 规则/任务据此经 `online_progress.dart`
      // 纯函数推导（不直接读会被回包改动的 `quest[].progress`）。
      progressSnaps: _progressSnaps,
      // 实时任务表访问器：任务可在一轮 run 内反复取最新（如周末在线累计档）。
      // 同样走缓存：回包 → [_bump] 置空，下一次调用拿到的是新解析。
      liveQuestMap: () => _execContext().questMap,
      slotInfo: slotInfo,
      catalog: catalog,
      hasStudent: hasStudent,
      tables: tables,
      bagCount: bagCount,
      itemName: itemName,
      accountId: accountId,
      hasWebLogin: hasWebLogin,
      forumSigninRecord: forumSigninRecord,
      stepParams: stepParams,
      stepParamsByType: stepParamsByType,
      taskCatalog: taskCatalog,
    );
  }

  /// 当前资产快照（进入档 = 开局状态；跑完 = 由增量消费后的镜像产出）。
  Snapshot snapshot() => Snapshot.fromEntry({'info': _info}, at: clock.now());
}

/// 从整档 `info` 取服务器时间（**离线 / 未进档时的兜底**）—— 转发
/// `game/archive.dart` 的 `execContextOf`，UI 不必直接 import `game/`。
///
/// 在线（已进档）用镜像的活时间（[SaveState.serverTime]）；离线时整档里那份
/// `serverTime` 就是可用的最新值 —— `dailyContextOf(serverTime:)` 据此入参。
DateTime serverTimeOf(Object? info) => execContextOf(info).serverTime;
