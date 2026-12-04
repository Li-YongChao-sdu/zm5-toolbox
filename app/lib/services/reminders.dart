/// 提醒页的判据与文案 —— **纯函数**（无 Flutter 依赖，便于单测；UI 只负责画卡片）。
///
/// 数据只来自**当前会话的存档镜像**（`services/save_state.dart`，进入档时整档读取，
/// 之后靠回包增量，§0.3）；各判据的**上限**从内置配置表取
/// （`Common` / `DungeonTreasureShare` / `WorldBossHelper`）—— **表或字段取不到
/// 就不显示，不猜、不编数字**（P0：不凭空多读服务端）。
library;

import '../core/util.dart';
import '../game/archive.dart';

/// 卡片上可选的动作（页面据此接按钮；这里只给语义，不碰导航）。
enum ReminderAction {
  /// 无动作。
  none,

  /// 跳到「背包」页（时光能量兑换面板在那边）。
  openBag,
}

/// 一条提醒（图标由 UI 侧按 [id] 决定）。
class Reminder {
  const Reminder({
    required this.id,
    required this.title,
    required this.message,
    this.action = ReminderAction.none,
  });

  /// 稳定标识（UI 用它找卡片构建 / 图标）。
  final String id;

  /// 一句话标题。
  final String title;

  /// 一句话说明。
  final String message;

  /// 可选动作。
  final ReminderAction action;
}

/// 十绝阵（光环）可领次数上限。
///
/// **来源未钉死**：存档里没有"上限"字段，官方只有默认值（`Game.as:1572` 的 5）
/// 与 `HaloManager.rewardRemain` 的算法；**待探针确认后回来改这一处** ——
/// 现在收成一处常量，别再散落硬编码。
const int kHaloRewardCntMax = 5;

/// **时光能量即将溢出**：`energy > 10` 就提示尽快兑换；
/// `/上限` 取 `Common.timeEnergyMax`（**别硬编码**）。
Reminder? timeEnergyReminder({required int energy, required int? max}) {
  if (max == null || max <= 0) return null;
  if (energy <= 10) return null;
  return Reminder(
    id: 'timeEnergy',
    title: '时光能量即将溢出',
    message: '时光能量 $energy/$max，建议尽快兑换',
    action: ReminderAction.openBag,
  );
}

/// **蛮荒次数已满**：共享宝箱池 `dungeonTreasure[1400100].remainCnt`
/// 达到 `DungeonTreasureShare[1400100].challengeNumMax`（= 10）。
Reminder? dungeonTreasureReminder({required int? remainCnt, required int? max}) {
  if (remainCnt == null || max == null || max <= 0) return null;
  if (remainCnt < max) return null;
  return Reminder(
    id: 'dungeonTreasure',
    title: '蛮荒次数已满',
    message: '蛮荒次数已满（$remainCnt/$max），请及时使用',
  );
}

/// **镇妖塔次数已满**：`info.demonTower.count` 达到
/// `Common.demonTowerChallengeNumMax`（= 5）。
Reminder? demonTowerReminder({required int count, required int? max}) {
  if (max == null || max <= 0) return null;
  if (count < max) return null;
  return Reminder(
    id: 'demonTower',
    title: '镇妖塔次数已满',
    message: '镇妖塔次数已满（$count/$max），请及时使用',
  );
}

/// **十绝阵次数已满**：`info.halo.haloRewardCnt` 达到 [kHaloRewardCntMax]（= 5）。
Reminder? haloReminder({required int cnt, required int? max}) {
  if (max == null || max <= 0) return null;
  if (cnt < max) return null;
  return Reminder(
    id: 'halo',
    title: '十绝阵次数已满',
    message: '十绝阵次数已满（$cnt/$max），请及时使用',
  );
}

/// **世界 boss 次数已满**：`info.worldBoss.count` 达到
/// `WorldBossHelper[1].challengeNumMax`（= 5）。
Reminder? worldBossReminder({required int count, required int? max}) {
  if (max == null || max <= 0) return null;
  if (count < max) return null;
  return Reminder(
    id: 'worldBoss',
    title: '世界 boss 次数已满',
    message: '世界 boss 次数已满（$count/$max），请及时使用',
  );
}

/// 判据所需的全部值（从存档镜像 + 配置表**一处抽好**，便于单测与复用）。
class ReminderInputs {
  const ReminderInputs({
    required this.energy,
    required this.timeEnergyMax,
    required this.dungeonTreasureRemain,
    required this.dungeonTreasureMax,
    required this.demonTowerCount,
    required this.demonTowerMax,
    required this.haloRewardCnt,
    required this.haloMax,
    required this.worldBossCount,
    required this.worldBossMax,
  });

  final int energy;
  final int? timeEnergyMax;
  final int? dungeonTreasureRemain;
  final int? dungeonTreasureMax;
  final int demonTowerCount;
  final int? demonTowerMax;
  final int haloRewardCnt;
  final int? haloMax;
  final int worldBossCount;
  final int? worldBossMax;
}

/// 从存档镜像 `info` + 配置表读取判据所需的全部值。
///
/// [table] 是「表名 → 表」的读取器（生产 = `GameInfoService.table`）。
ReminderInputs reminderInputsOf(
  Object? info, {
  required Object? Function(String table) table,
}) {
  final m = info is Map ? info : const <String, Object?>{};
  return ReminderInputs(
    energy: asInt(m['energy']),
    timeEnergyMax: _tableInt(table('Common'), '1', 'timeEnergyMax'),
    dungeonTreasureRemain: dungeonTreasureOf(info)?[1400100],
    dungeonTreasureMax:
        _tableInt(table('DungeonTreasureShare'), '1400100', 'challengeNumMax'),
    demonTowerCount: _intFieldOf(m['demonTower'], 'count'),
    demonTowerMax: _tableInt(table('Common'), '1', 'demonTowerChallengeNumMax'),
    haloRewardCnt: _intFieldOf(m['halo'], 'haloRewardCnt'),
    haloMax: kHaloRewardCntMax,
    worldBossCount: _intFieldOf(m['worldBoss'], 'count'),
    worldBossMax: _tableInt(table('WorldBossHelper'), '1', 'challengeNumMax'),
  );
}

/// 按**展示顺序**汇总（同一份数据 + 同一份表 → 同一份结果，无副作用）。
List<Reminder> remindersOf(ReminderInputs x) {
  final out = <Reminder>[];
  void add(Reminder? r) {
    if (r != null) out.add(r);
  }

  add(timeEnergyReminder(energy: x.energy, max: x.timeEnergyMax));
  add(dungeonTreasureReminder(
      remainCnt: x.dungeonTreasureRemain, max: x.dungeonTreasureMax));
  add(demonTowerReminder(count: x.demonTowerCount, max: x.demonTowerMax));
  add(haloReminder(cnt: x.haloRewardCnt, max: x.haloMax));
  add(worldBossReminder(count: x.worldBossCount, max: x.worldBossMax));
  return out;
}

/// 读 `表[rowKey][field]` 的整数值；表 / 行 / 字段缺任一层 → `null`（不猜）。
int? _tableInt(Object? table, String rowKey, String field) {
  if (table is Map) {
    final row = table[rowKey];
    if (row is Map && row[field] != null) return asInt(row[field]);
  }
  return null;
}

/// 读子对象的整数字段（服务端可能下发成字符串，一律 [asInt]）；
/// 不是 Map / 没这个键 → 0。
int _intFieldOf(Object? obj, String key) => obj is Map ? asInt(obj[key]) : 0;
