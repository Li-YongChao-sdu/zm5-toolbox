part of 'core.dart';

/// 由「一份整档 `info` + 面板事实」拼出 [DailyContext] —— **全项目唯一的构造入口**。
///
/// 为什么必须唯一：引擎侧（[SaveState.buildContext]）与日常页侧
/// （`ui/pages/daily_page.dart`）原先各拼一份，任何一处漏传字段，规则读到的就是
/// [DailyContext] 的默认值 —— 竞技场 / 斗宠报名的 `isCompleted` 读
/// `applyForArenaTime`，页面上漏传 → 「已报名」永远显示不出来（2026-10-15 修）。
/// **以后加减字段只改这里**（两处各写一份 = 必然会再漂一次）。
///
/// [serverTime] 由调用方给：镜像用「基准 + 本地流逝」的活时间，离线（未进档）时用
/// 整档里那份（`execContextOf(info).serverTime`）。[progressSnaps] = 「累计在线时长」
/// 各任务的进度底数（见 [DailyContext.progressSnaps]）；[liveQuestMap] = 实时任务表访问器。
///
/// [exec] / [feathers] = 调用方**已经解析好**的整档结果（[SaveState] 有缓存，见
/// `core.dart::_execContext`）：传了就直接用，不传就当场解析 —— 离线 / 单测调用
/// 维持原行为，不必关心缓存。
DailyContext dailyContextOf({
  required Object? info,
  required PanelFacts? panel,
  required DateTime serverTime,
  required SlotInfoRef slotInfo,
  required FunctionOpenCatalogBase catalog,
  required bool hasStudent,
  Object? Function(String table)? tables,
  int? Function(String itemId)? bagCount,
  String? Function(String propId)? itemName,
  String? accountId,
  bool hasWebLogin = false,
  ForumSigninRecordBase? forumSigninRecord,
  Map<String, Object?> stepParams = const <String, Object?>{},
  Map<String, Map<String, Object?>> stepParamsByType =
      const <String, Map<String, Object?>>{},
  Map<int, QuestProgressSnapshot> progressSnaps =
      const <int, QuestProgressSnapshot>{},
  Map<int, dynamic> Function()? liveQuestMap,
  bool taskCatalog = false,
  Set<int> freeExhaustedMids = const <int>{},
  ExecContext? exec,
  ({List<OwnedFeather> feathers, bool known})? feathers,
}) {
  final ctx = exec ?? execContextOf(info);
  final featherState = feathers ?? ownedFeathersOf(info);
  final recordTime = info is Map ? asInt(info['createTime']) : 0;
  return DailyContext(
    slot: slotInfo,
    serverTime: serverTime,
    recordCreatedAt: recordTime > 0
        ? DateTime.fromMillisecondsSinceEpoch(recordTime)
        : slotInfo is SlotInfo
        ? slotInfo.createdAt
        : null,
    progressSnaps: progressSnaps,
    liveQuestMap: liveQuestMap,
    catalog: catalog,
    questMap: ctx.questMap,
    passedLevels: ctx.passedLevels,
    dungeonDaily: ctx.dungeonDaily,
    dungeonStars: ctx.dungeonStars,
    dungeonTreasure: ctx.dungeonTreasure,
    freeExhaustedMids: freeExhaustedMids,
    monthCardData: ctx.monthCardData,
    liveness: ctx.liveness,
    vipLevel: ctx.vipLevel,
    spirit: ctx.spirit,
    spiritKnown: ctx.spiritKnown,
    power: ctx.power,
    inUnion: ctx.inUnion,
    everyDay: ctx.everyDay,
    everyWeek: ctx.everyWeek,
    leagueDevote: ctx.leagueDevote,
    roleIndex: ctx.roleIndex,
    roleLevel: ctx.roleLevel,
    leagueCamp: ctx.leagueCamp,
    fairies: ctx.fairies,
    feathers: featherState.feathers,
    feathersKnown: featherState.known,
    shopBuy: ctx.shopBuy,
    energy: ctx.energy,
    demonTowerCount: ctx.demonTowerCount,
    demonTower: ctx.demonTower,
    petDungeonSetting: ctx.petDungeonSetting,
    petDungeonTeam: ctx.petDungeonTeam,
    haloRewardCnt: ctx.haloRewardCnt,
    worldBossCount: ctx.worldBossCount,
    dragonTreasure: ctx.dragonTreasure,
    cloudLadder: ctx.cloudLadder,
    actOpen: ctx.actOpen,
    arenaSetting: ctx.arenaSetting,
    petArenaSetting: ctx.petArenaSetting,
    applyForArenaTime: ctx.applyForArenaTime,
    applyForPetArenaTime: ctx.applyForPetArenaTime,
    holidayWelfare: ctx.holidayWelfare,
    whiteDragon: ctx.whiteDragon,
    growthChallenge: ctx.growthChallenge,
    dailyTaskSpecial: ctx.dailyTaskSpecial,
    gift: ctx.gift,
    landingReward: ctx.landingReward,
    summerLogin: ctx.summerLogin,
    hasTeacher: ctx.hasTeacher,
    hasStudent: hasStudent,
    panel: panel,
    rawInfo: info,
    wishPool: panel?.wishPool,
    tables: tables,
    bagCount: bagCount,
    warehouseCount: (id) => warehouseItemCount(info, id),
    bagWarehouseEnabled:
        slotInfo is SlotInfo && slotInfo.slotSettings.bagWarehouse,
    gemAlgoEnabled: slotInfo is SlotInfo && slotInfo.slotSettings.gemAlgo,
    itemName: itemName,
    accountId: accountId,
    hasWebLogin: hasWebLogin,
    forumSigninRecord: forumSigninRecord,
    stepParams: stepParams,
    stepParamsByType: stepParamsByType,
    taskCatalog: taskCatalog,
  );
}
