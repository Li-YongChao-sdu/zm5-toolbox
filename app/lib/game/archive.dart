import '../core/util.dart' show asInt;
import '../domain/fairy.dart';

/// `records[i].createTime`（官方 `RecordUserVo.createTime:Number`，epoch 毫秒）。
/// `0`/缺失/非数字 → null。
DateTime? _createdAtOf(Object? v) {
  final ms = asInt(v);
  return ms > 0 ? DateTime.fromMillisecondsSinceEpoch(ms) : null;
}

/// 存档槽位（来自 `connector.entryHandler.auth` 的 `user.records`）。
class SaveSlot {
  const SaveSlot({
    required this.index,
    required this.status,
    this.roleName = '',
    this.roleLevel = 0,
    this.roleName2 = '',
    this.roleLevel2 = 0,
    this.createdAt,
    this.blockTime,
  });

  final int index;

  /// `0` = 空槽，  `1` = 有存档，`3` = 已封号（官方 `RecordUserVo.status`）。
  final int status;

  /// 存档创建时间（`records[i].createTime`，官方 `RecordUserVo`，epoch 毫秒）；
  /// `0`/缺失 → null（空槽或未下发）。仅运行时元数据，不进 `SlotInfo.toJson`。
  final DateTime? createdAt;

  /// 封号到期时间（`records[i].blockTime`，官方 `RecordUserVo`，epoch 毫秒）；
  /// 官方对全区封停下发 `32503651200000`（3000-01-01，等价永久）。
  final DateTime? blockTime;

  /// 槽内角色（`records[i].p1`）：探测时就有，不用等 entry。
  final String roleName;
  final int roleLevel;

  /// 第二角色（`records[i].p2`，如档 0 的「瑶瑶 + 二郎神」）；没有则空。
  final String roleName2;
  final int roleLevel2;

  bool get isEmpty => status == 0;

  /// 槽内角色汇总文案（`p1、p2`，只列非空）。
  String get rolesLabel =>
      [roleName, roleName2].where((n) => n.isNotEmpty).join('、');

  Map<String, Object?> toJson() => {
        'index': index,
        'status': status,
        if (roleName.isNotEmpty || roleLevel > 0)
          'p1': {'name': roleName, 'level': roleLevel},
        if (roleName2.isNotEmpty || roleLevel2 > 0)
          'p2': {'name': roleName2, 'level': roleLevel2},
      };

  factory SaveSlot.fromJson(Map<String, Object?> j) {
    final p1 =
        j['p1'] is Map ? Map<String, Object?>.from(j['p1'] as Map) : null;
    final p2 =
        j['p2'] is Map ? Map<String, Object?>.from(j['p2'] as Map) : null;
    return SaveSlot(
      index: asInt(j['index']),
      status: asInt(j['status']),
      roleName: '${p1?['name'] ?? j['roleName'] ?? ''}',
      roleLevel: p1 == null ? asInt(j['roleLevel']) : asInt(p1['level']),
      roleName2: '${p2?['name'] ?? ''}',
      roleLevel2: asInt(p2?['level']),
      createdAt: _createdAtOf(j['createTime']),
      blockTime: _createdAtOf(j['blockTime']),
    );
  }
}

/// `connector.entryHandler.auth` 的返回（用户 + 存档列表）。
class AuthPayload {
  AuthPayload({
    required this.raw,
    required this.uid,
    required this.name,
    required this.slots,
  });

  final Object? raw;
  final int uid;
  final String name;
  final List<SaveSlot> slots;

  static AuthPayload parse(Object? body) {
    final m = body is Map ? body : const <String, Object?>{};
    final u = m['user'];
    final user = u is Map ? u : const <String, Object?>{};
    final recs = (user['records'] as List?) ?? const [];
    // 官方 `RecordUserManager.init`：auth 的 `user.status == 0` = 全区封停，
    // **所有档位**强制 status=3、blockTime=3000-01-01（永久）。
    final bannedAll =
        user.containsKey('status') && asInt(user['status'], orElse: -1) == 0;
    final slots = <SaveSlot>[];
    for (var i = 0; i < recs.length; i++) {
      final r = recs[i];
      if (r is Map) {
        final m = Map<String, Object?>.from(r);
        if (asInt(m['index'], orElse: -1) < 0) m['index'] = i;
        final slot = SaveSlot.fromJson(m);
        slots.add(
          bannedAll
              ? SaveSlot(
                  index: slot.index,
                  status: 3,
                  roleName: slot.roleName,
                  roleLevel: slot.roleLevel,
                  roleName2: slot.roleName2,
                  roleLevel2: slot.roleLevel2,
                  createdAt: slot.createdAt,
                  blockTime: DateTime.fromMillisecondsSinceEpoch(
                    32503651200000,
                  ),
                )
              : slot,
        );
      }
    }
    return AuthPayload(
      raw: body,
      uid: asInt(user['uid']),
      name: '${user['name'] ?? ''}',
      slots: slots,
    );
  }
}

/// 从 entry `info` 提取**已通关副本**记录（`levelId → passNum`）。
///
/// 官方客户端同源（P0）：
///  * `StartGameCmd.as:84` → `LevelModelManager.updateLevelHistory(info.dungeon)`；
///  * `ChapterRoleManager.as:48` → `updateLevelHistory(chapter.dungeon)`；
///  * `Unify.checkOpen` 的 `dungeonId` 分支用 `isPassLevel` → `passNum > 0`。
///
/// **不是** `chapter.levelType`（那是章节福利的 levelType 集合，不是通关记录）。
/// 两个 dungeon 字段都可能是 `{id:{passNum:..}}`（新）或 `[{id,passNum}]`（旧）。
///
/// 返回 `null` = 没有 entry 数据（未知）；空 map = 确实一个副本都没打过。
Map<int, int>? passedLevelsOf(Object? info) {
  if (info == null) return null;
  if (info is! Map) return const <int, int>{};
  final out = <int, int>{};
  void addEach(Object? m) {
    if (m is Map) {
      for (final e in m.entries) {
        final id = int.tryParse('${e.key}');
        if (id == null) continue;
        final v = e.value;
        out[id] = v is Map ? asInt(v['passNum']) : asInt(v);
      }
    } else if (m is List) {
      for (final e in m) {
        if (e is Map) {
          final id = asInt(e['id'], orElse: -1);
          if (id >= 0) out[id] = asInt(e['passNum']);
        }
      }
    }
  }

  addEach(info['dungeon']);
  final chapter = info['chapter'];
  if (chapter is Map) addEach(chapter['dungeon']);
  return out;
}

/// 各副本**已达成的星数**（`levelId → star`）；无 info 时 null。
///
/// 形状同 [passedLevelsOf]（Map/List 两种）：`{id: {star, passNum, ...}}` 或
/// `[{id, star, ...}]`。`star` = 该关已达到的星数（未通关 / 无星级概念 = 0）。
Map<int, int>? dungeonStarsOf(Object? info) {
  if (info == null) return null;
  if (info is! Map) return const <int, int>{};
  final out = <int, int>{};
  void addEach(Object? m) {
    if (m is Map) {
      for (final e in m.entries) {
        final id = int.tryParse('${e.key}');
        if (id == null) continue;
        final v = e.value;
        out[id] = v is Map ? asInt(v['star']) : 0;
      }
    } else if (m is List) {
      for (final e in m) {
        if (e is Map) {
          final id = asInt(e['id'], orElse: -1);
          if (id >= 0) out[id] = asInt(e['star']);
        }
      }
    }
  }

  addEach(info['dungeon']);
  final chapter = info['chapter'];
  if (chapter is Map) addEach(chapter['dungeon']);
  return out;
}

/// 各副本**当日已刷次数**（`levelId → dailyCount`）；无 info 时 null。
/// 形状同 [passedLevelsOf]（Map/List 两种）。
Map<int, int>? dungeonDailyOf(Object? info) {
  if (info == null) return null;
  if (info is! Map) return const <int, int>{};
  final out = <int, int>{};
  void addEach(Object? m) {
    if (m is Map) {
      for (final e in m.entries) {
        final id = int.tryParse('${e.key}');
        if (id == null) continue;
        final v = e.value;
        out[id] = v is Map ? asInt(v['dailyCount']) : 0;
      }
    } else if (m is List) {
      for (final e in m) {
        if (e is Map) {
          final id = asInt(e['id'], orElse: -1);
          if (id >= 0) out[id] = asInt(e['dailyCount']);
        }
      }
    }
  }

  addEach(info['dungeon']);
  final chapter = info['chapter'];
  if (chapter is Map) addEach(chapter['dungeon']);
  return out;
}

/// 共享宝箱次数池（`info.dungeonTreasure`，`{shareId: {remainCnt, t}}` → `shareId → remainCnt`）。
///
/// 噩梦 27 关共用 `DungeonTreasureShare 1400200`（每天 2 次）；精英/普通不用它。
/// 无 info 时 null。
Map<int, int>? dungeonTreasureOf(Object? info) {
  if (info == null) return null;
  if (info is! Map) return const <int, int>{};
  final dt = info['dungeonTreasure'];
  if (dt is! Map) return const <int, int>{};
  final out = <int, int>{};
  dt.forEach((k, v) {
    final id = int.tryParse('$k');
    if (id == null) return;
    out[id] = v is Map ? asInt(v['remainCnt']) : asInt(v);
  });
  return out;
}

/// 背包里宠物的**最高等级**（斗宠大会「宠物上阵门槛」判据）。
///
/// 官方依据：
///  * 宠物列表来自整档 `info.bag.pet` —— `PetHorseManager.initData:55-74`
///    读的正是 `param1.bag.pet`（`{entityId: {level: N, ...}}`，真服实测形状）；
///  * 斗宠上阵等级门槛 = `ChallengeApply[id=2].level`（`ArenaLayoutView.as:41-45`
///    文案「宠物等级达到 24 级后才可上阵」）。
///
/// 返回 `null` = **判不了**（存档没有 `bag` / `bag.pet`）；`0` = 有宠物背包但一只都没有。
/// 兼容 Map（真服）与 List（旧形状）两种存储。
int? petMaxLevelOf(Object? info) {
  if (info is! Map) return null;
  final bag = info['bag'];
  if (bag is! Map) return null;
  final pet = bag['pet'];
  if (pet is! Map && pet is! List) return null;
  final count = pet is Map ? pet.length : (pet as List).length;
  if (count == 0) return 0;
  var maxLv = 0;
  void addOne(Object? v) {
    if (v is! Map) return;
    final lv = asInt(v['level']);
    if (lv > maxLv) maxLv = lv;
  }

  if (pet is Map) {
    for (final v in pet.values) {
      addOne(v);
    }
  } else {
    for (final v in pet as List) {
      addOne(v);
    }
  }
  return maxLv;
}

/// 斗宠大会**上阵阵容**里的宠物条数（存档 `info.petTeam`）。
///
/// 官方依据（斗宠上阵的数据就在这）：
///  * 阵容编辑在 `modules/arenaPet/view/ArenaLayoutView.as`（3 个上阵位 `p1..p3`），
///    点确定 → `ArenaLayoutMediator.as:29` 把上阵的 `entityId` 落盘成 `petTeam`，
///    并调 `ArenaProxy.saveTeam` → `scene.petArenaHandler.savePetTeam`；
///  * 进档时 `PetHorseManager.initData` 读的正是**整档顶层**的 `param1.petTeam`
///    （`PetHorseManager.as:73/100-108`），`petTeams` / `canFight`（要求 3 只）都由它派生；
///  * 开局默认 `petTeam = []`（`Game.as:1146`）。
///  * ⚠️ `petDungeonTeam` 是**宠物塔**阵容、`petAlbum` 是**图鉴** —— 都不是斗宠阵容。
///
/// 返回 `null` = **判不了**（无整档 / `petTeam` 不是数组）；`0/1/2` = **不足 3 只**
/// （斗宠不可执行，服务端开战要求正好 3 只）；`>=3` = 够上阵。
int? petArenaLineupOf(Object? info) {
  if (info is! Map) return null;
  final team = info['petTeam'];
  if (team is! List) return null;
  return team.length;
}

/// 是否在联盟里：`info.league.leagueId` 非空。
/// 官方 `FunctionOpenManager.isOpenByVo` 用 `UnionManager.myUnionId != ""`
/// 让 `union` 功能免副本/等级解锁。
bool inUnionOf(Object? info) {
  if (info is! Map) return false;
  final league = info['league'];
  if (league is! Map) return false;
  final id = league['leagueId'];
  return id != null && '$id'.isNotEmpty;
}

/// `info.quest` 里一条任务（`taskClass` 已在调用处筛过）。
class SavedQuest {
  const SavedQuest(this.id, this.status);

  /// 任务 id（存档行的 `id`，与 `HolidayWelfareTask` / `DailyTask` 表键一致）。
  final int id;

  /// 状态：1 进行中 / 2 可领 / 3 已领（0 未开始）。
  final int status;
}

/// `info.quest` 里 `taskClass == [taskClass]` 的任务（按 id 升序）；拿不到 → 空列表。
///
/// 官方的任务族一律按 `TaskDataVo.label`（= 存档里的 `taskClass`）分桶
/// （`TaskManager.initData`：95 → 盛典、97 → 每日任务、84 → 新手养成…）。
/// **`label` 是 getter、存不住**，所以只能按 `taskClass` 筛（同 `dragon_treasure.dart`）。
List<SavedQuest> questsOfClass(Map<int, dynamic>? questMap, int taskClass) {
  if (questMap == null) return const <SavedQuest>[];
  final out = <SavedQuest>[];
  for (final e in questMap.entries) {
    final q = e.value;
    if (q is! Map) continue;
    if (asInt(q['taskClass'], orElse: -1) != taskClass) continue;
    out.add(SavedQuest(asInt(q['id'], orElse: e.key), asInt(q['status'])));
  }
  out.sort((a, b) => a.id.compareTo(b.id));
  return out;
}

/// `taskClass == [taskClass] && status == [status]` 的任务 id（按 id 升序）。
List<int> questIdsWithStatus(
  Map<int, dynamic>? questMap,
  int taskClass,
  int status,
) =>
    <int>[
      for (final q in questsOfClass(questMap, taskClass))
        if (q.status == status) q.id,
    ];

/// 日常可执行性上下文（entry `info` → 规则判断需要的字段）。
///
/// 服务端会把数值字段下发成**字符串**（线上已踩坑），一律用 [asInt] 容错，
/// 不允许 `as int` 硬转换（否则 frame 里直接抛 `String is not int`）。
typedef ExecContext = ({
  DateTime serverTime,
  Map<int, dynamic> questMap,
  Map<int, int>? passedLevels,
  Map<int, int>? dungeonDaily,
  Map<int, int>? dungeonStars,
  Map<int, int>? dungeonTreasure,
  Map<String, dynamic>? monthCardData,
  int liveness,
  int vipLevel,
  int spirit,

  /// `info.spirit` 是否存在（缺失 = 真实值未知，不能拿 0 当「确实 0 灵魂」）。
  bool spiritKnown,
  int power,
  bool inUnion,
  bool hasTeacher,
  Map<String, dynamic> everyDay,
  Map<String, dynamic> everyWeek,
  Object? leagueDevote,

  /// 当前操作的角色槽位（官方 `ClickRoleHead.index`，0/1）；读取
  /// `everyDaySetting.feedDayNum_<index>` 与喂养请求体的 `index`。
  int roleIndex,

  /// 当前角色等级（`info.p1.level`）：许愿单池上限、幻兽等级硬上限都读它。
  int roleLevel,

  /// 所在联盟阵营（`info.league.camp`，0 = 无阵营）：许愿池只显示本阵营池。
  int leagueCamp,

  /// 已拥有的幻兽（背包 + p1/p2 装备中的；见 `domain/fairy.dart`）。
  List<OwnedFairy> fairies,
  Object? shopBuy,
  int energy,
  int demonTowerCount,
  int haloRewardCnt,
  int worldBossCount,
  Object? dragonTreasure,

  /// 云梯（`info.cloudLadder`）**原样透传**：官方 `CloudLadderProxy.cloudLadder`
  /// 读的就是整档里这个对象（`{pos, event, reward}`）。
  Object? cloudLadder,
  Object? actOpen,
  Object? arenaSetting,
  Object? petArenaSetting,
  int applyForArenaTime,
  int applyForPetArenaTime,
  Object? holidayWelfare,
  Object? whiteDragon,

  /// 成长挑战（`info.growthChallenge`）**原样透传**：官方 `GrowthManager.initData`
  /// 读的就是 `{lv, exp, rewards, endTime}`（`lv` = 已购档位 1 免费 / 2 付费，
  /// `rewards` 里有的 id 是已领档，`exp` 按 `GrowthHelper.oneGrowthMoney` 折算等级）。
  Object? growthChallenge,
  Object? dailyTaskSpecial,
  Object? gift,
  Object? landingReward,

  /// 登录有礼·**限时 15 天**（`info.summerLogin`）**原样透传**：官方
  /// `LR15Manager.initData` 读 `info.summerLogin[LandingReward15Helper[1].activityId]`
  /// = `{days, zhizun, endTime, totalReward: {第几天: 1}}`（`LR15Manager.as:28-120`）。
  Object? summerLogin,
  Object? demonTower,

  /// 灵宠试炼（`info.petDungeonSetting` / `info.petDungeonTeam`）**原样透传**：
  /// 官方 `PetTowerManager.initData` 读的就是这两个字段（`PetTowerManager.as:56-63`）。
  /// `petDungeonSetting` = `{layerId, dungeonHistory: {关卡id: {dailyCnt,...}}, trialStone}`；
  /// `petDungeonTeam` = 上阵宠物的 entityId 列表。
  Object? petDungeonSetting,
  Object? petDungeonTeam,
});

/// 取子对象的某个整数字段（服务端会把数字下发成字符串，一律 [asInt] 容错）；
/// 不是 Map / 没这个键 → 0（默认值）。
int _intFieldOf(Object? obj, String key) => obj is Map ? asInt(obj[key]) : 0;

ExecContext execContextOf(Object? info, {DateTime? now}) {
  final m = info is Map ? info : const <String, Object?>{};
  final at = now ?? DateTime.now();
  final serverTime = m['serverTime'] != null
      ? DateTime.fromMillisecondsSinceEpoch(
          asInt(m['serverTime'], orElse: at.millisecondsSinceEpoch),
        )
      : at;

  final questMap = <int, dynamic>{};
  final quests = m['quest'];
  if (quests is List) {
    for (final q in quests) {
      if (q is Map) {
        final id = asInt(q['id'], orElse: -1);
        if (id >= 0) questMap[id] = q;
      }
    }
  }

  final mc = m['monthCard'];
  final ed = m['everyDaySetting'];
  final ew = m['everyWeekSetting'];
  final league = m['league'];
  final vip = m['vip'];
  final p1 = m['p1'];
  return (
    serverTime: serverTime,
    questMap: questMap,
    passedLevels: passedLevelsOf(info),
    dungeonDaily: dungeonDailyOf(info),
    dungeonStars: dungeonStarsOf(info),
    dungeonTreasure: dungeonTreasureOf(info),
    monthCardData: mc is Map ? Map<String, dynamic>.from(mc) : null,
    liveness: asInt(m['liveness']),
    // 官方 `VipModelManager.vipLevel` = `VIP[info.vip.level].id`（即 level，`VipModelManager.as:43-99`）。
    vipLevel: vip is Map ? asInt(vip['level']) : 0,
    spirit: asInt(m['spirit']),
    // `info.spirit` 缺失 = 真实余额未知（不是「0 灵魂」）。商店门槛据此决定
    // 要不要报「灵魂不足」，避免把判不了说成买不起。
    spiritKnown: m['spirit'] != null,
    // 战力（`info.power`）：官方客户端用 `scene.characterHandler.getPower` 拿
    // p1 战力（`FightPowerManager.as:112-129`），而整档 `info.power` 就是同一个值
    // （2026-10-18 真服探针实测：`info.power` == `getPower` 回包的 `p1`）。
    // 活动 boss 的本地门槛 `Dungeon.powerMin2` 拿它比（`FightPowerManager.as:89-98`）。
    power: asInt(m['power']),
    inUnion: inUnionOf(info),
    hasTeacher: asInt(m['masterUid']) > 0,
    everyDay:
        ed is Map ? Map<String, dynamic>.from(ed) : const <String, dynamic>{},
    everyWeek:
        ew is Map ? Map<String, dynamic>.from(ew) : const <String, dynamic>{},
    leagueDevote: league is Map ? league['leagueDevote'] : null,
    // 当前角色槽位（官方 `ClickRoleHead.index`，0 = p1 / 1 = p2）。
    // **不是** `info.index`：那是 entry 请求里的**存档槽号**（`_r2` → 2），
    // 而 `EveryDaySetting` 只有 `feedDayNum_0/1` 两格。本应用只操作 p1 → 0。
    roleIndex: 0,
    // 当前角色等级（`info.p1.level`；缺失时退回顶层 `level`）。
    roleLevel: p1 is Map ? asInt(p1['level']) : asInt(m['level']),
    // 联盟阵营（`info.league.camp`；0 = 无阵营）。许愿池只显示本阵营的池。
    leagueCamp: league is Map ? asInt(league['camp']) : 0,
    // 已拥有的幻兽（背包 + p1/p2 装备中的；`domain/fairy.dart`）。
    fairies: ownedFairiesOf(info),
    // 官方「永久限购」的已购计数：`info.shop[id].buyCount`（`ShopMallManager.getShopLimitNumById`
    // 的第三级桶；第一二级是 `everyWeekSetting`/`everyDaySetting` 的 `shopBuyCount`）。
    shopBuy: m['shop'],
    // **时光能量**（`info.energy`；官方金币子类型 `coin:energy`，上限 `Common.timeEnergyMax`）。
    // 注意：不是"体力"（旧注释写错，依据 `TimeEnergyView.as:54,93` + `UserModelManager.as:436`）。
    energy: asInt(m['energy']),
    // 镇妖塔计数（`info.demonTower.count`）。
    demonTowerCount: _intFieldOf(m['demonTower'], 'count'),
    // 光环可领次数（`info.halo.haloRewardCnt`，官方 `HaloManager.as:164,169`）。
    haloRewardCnt: _intFieldOf(m['halo'], 'haloRewardCnt'),
    // 世界 boss 计数（`info.worldBoss.count`）。
    worldBossCount: _intFieldOf(m['worldBoss'], 'count'),
    // 龙宫寻宝（`info.dragonTreasure`，官方 `Game45Manager.as:32-34`）**原样透传**。
    dragonTreasure: m['dragonTreasure'],
    // 云梯（`info.cloudLadder`，官方 `CloudLadderProxy.cloudLadder`）**原样透传**。
    cloudLadder: m['cloudLadder'],
    // 活动已开开关（官方 `info.actOpen`，`RecordUserVo.as:26`）**原样透传**；
    // 存档若只带 `info.activity` 也一并兼容。
    actOpen: m['actOpen'] ?? m['activity'],
    // 竞技场每周设置（`info.everyWeekSetting`，官方 `EveryWeekSetting.as:12,16,28`）：
    // 原样透传的 `arenaSetting` + 申请次数（整型默认 0）。
    arenaSetting: ew is Map ? ew['arenaSetting'] : null,
    petArenaSetting: ew is Map ? ew['petArenaSetting'] : null,
    applyForArenaTime: ew is Map ? asInt(ew['applyForArenaTime']) : 0,
    applyForPetArenaTime: ew is Map ? asInt(ew['applyForPetArenaTime']) : 0,
    // 盛典福利（官方 `HWManager.initData`：`info.holidayWelfare` = `{holidayMoney,
    // rewardHistory, open}`，`HolidayWelfareModule`）。
    holidayWelfare: m['holidayWelfare'],
    // 新手养成（官方 `WhiteDragonTaskModule` / `WDTProxy`：`info.whiteDragon` =
    // `{activityId, enable, expiredTime, openTaskType}`）。
    whiteDragon: m['whiteDragon'],
    // 成长挑战（官方 `GrowthManager.initData`：`info.growthChallenge` =
    // `{lv, exp, rewards, endTime}`，`GrowthManager.as:56-72`）。
    growthChallenge: m['growthChallenge'],
    // 每日任务得时装（官方 `DailyTaskManager.initData(info.dailyTaskSpecial)`：
    // `{day, dailyTaskExp, dailyTaskMoney, lastSignInTime, reward, startTime}`）。
    dailyTaskSpecial: m['dailyTaskSpecial'],
    // 已领礼包（官方 `GiftBagManager.initData`：`info.gift` = `{giftId: 领取时间戳}`；
    // 通天 buff 的 giftId = `Common.tongtianBuffGiftId`）。
    gift: m['gift'],
    // 登录有礼（官方 `LoginRewardManager.initData(info.landingReward)`：
    // `{day, lastGetTime}`；`todayIsGetReward` 比 `lastGetTime` 与服务器时间是否同月同日，
    // 见 `LoginRewardManager.as:29-71`）。真服 2026-10-18 探针实测字段名就是 `landingReward`。
    landingReward: m['landingReward'],
    // 登录有礼·限时 15 天（官方 `LR15Manager.initData(info.summerLogin)`；
    // 按当前活动 id 取 `info.summerLogin[activityId]`，见 `LR15Manager.as:28-47`）。
    summerLogin: m['summerLogin'],
    // 镇妖塔（官方 `DTManager.initData(param1.demonTower)`，`DTManager.as:42-75`）**原样透传**：
    // `{count, cur: {layer, index, towerIds}, bestRecord: {...}}`。`count` 另在
    // [ExecContext.demonTowerCount] 给（提醒页在用）；这里给整块，供镇妖塔任务读
    // 「当前层」（每层的战力门槛 `DemonTowerChallenge[layer].needPower`）。
    demonTower: m['demonTower'],
    // 灵宠试炼（官方 `PetTowerManager.initData(param1.petDungeonTeam)` +
    // `updatePetDungeonSetting(param1.petDungeonSetting)`）**原样透传**：
    // 当前周天 = `petDungeonSetting.layerId`（缺省 1）、本层进度 = `dungeonHistory`
    // （`{关卡id: {dailyCnt}}`，`dailyCnt > 0` = 今天已通这一关）。
    petDungeonSetting: m['petDungeonSetting'],
    petDungeonTeam: m['petDungeonTeam'],
  );
}

/// `connector.entryHandler.entry` 返回的整份存档。
class SaveData {
  SaveData(this.raw) : info = _infoOf(raw);

  final Object? raw;
  final Map<String, Object?> info;

  static Map<String, Object?> _infoOf(Object? body) {
    if (body is Map) {
      final i = body['info'];
      if (i is Map) return Map<String, Object?>.from(i);
    }
    return const <String, Object?>{};
  }

  bool get valid => info.isNotEmpty;

  /// 已通关副本（`levelId → passNum`）；无 info 时 null。
  Map<int, int>? get passedLevels => passedLevelsOf(info);

  String get roleName => '${(info['p1'] as Map?)?['name'] ?? ''}';

  int get roleLevel => asInt(((info['p1'] as Map?) ?? const {})['level']);

  /// 第二角色（`info.p2`；没有则空）。
  String get roleName2 => '${(info['p2'] as Map?)?['name'] ?? ''}';

  int get roleLevel2 => asInt(((info['p2'] as Map?) ?? const {})['level']);

  Map<String, Object?>? mapOf(String key) {
    final v = info[key];
    return v is Map ? Map<String, Object?>.from(v) : null;
  }
}
