/// 养成周（`SpeedDevelop`）「留次数」提醒 —— **纯逻辑**（无 Flutter 依赖，便于单测；UI 只画卡片）。
///
/// 机制：**养成周**每周二随游戏更新轮换，**四行循环**。当周类型 = 当周配置包里
/// `SpeedDevelop` 那张表（只有 1 行，键 `'1'`）的 `develop_frame`；**下周 = frame + 1（4 → 1）**。
///
/// 数据来源**只有配置表**（读 `runtime.gameInfo.table`，不新增任何服务端读取，P0）；
/// `serverTime` 取会话存档镜像的服务器时间。
///
/// ⚠️ 我们的配置包只在**版本变化**时才刷新（`data/gameinfo/v<版本>/`），游戏每周二更新会
/// 带新版本 → 正常能拿到当周的 `develop_frame`；**拿不到就当周不显示提醒**（不猜、不编）。
library;

import '../core/util.dart';
import 'reminders.dart';

/// 当周养成周类型：读 `SpeedDevelop`（键 `'1'`）的 `develop_frame`；
/// 非 1..4（读不到 / 非法）→ `null`（不猜）。
int? growthWeekFrame(Object? speedDevelopTable) {
  if (speedDevelopTable is Map) {
    final row = speedDevelopTable['1'];
    if (row is Map && row['develop_frame'] != null) {
      final f = asInt(row['develop_frame']);
      if (f >= 1 && f <= 4) return f;
    }
  }
  return null;
}

/// 下周养成周类型 = 当周 frame + 1（四行循环，4 → 1）。
int nextGrowthWeekFrame(int frame) => frame == 4 ? 1 : frame + 1;

/// 养成周里要留次数的**玩法**。
class GrowthPlay {
  const GrowthPlay(this.id, this.name);

  /// 稳定标识（内部用，决定「每日恢复 / 上限」从哪张表读）。
  final String id;

  /// 用户叫法（写进文案）。
  final String name;
}

/// 一个养成周：用户叫法 + 那周要留次数的玩法。
class GrowthWeek {
  const GrowthWeek(this.name, this.plays);

  /// 用户叫法（「周」之前那段，用于标题「下周为{name}周」）。
  final String name;

  /// 那周要留次数的玩法；**空 = 这周不用留**（不产生卡片）。
  final List<GrowthPlay> plays;
}

/// `develop_frame` → （用户叫法, 那周要留次数的玩法）。
///
/// **这张映射就是游戏截图的结论**（用户提供的截图里每行是一圈"本周提升项"），
/// 两处配置快照已对上：
///   * `develop_frame=1` + `name=装备宝石养成`（图第 1 行）= **蛮荒周**（提升「蛮荒材料」）→ 蛮荒
///   * `develop_frame=2` + `name=幻兽法宝养成`（图第 2 行）= **镇妖塔周**（提升「镇妖塔符魂」）→ 镇妖塔
///   * `develop_frame=3` + `name=灵宠宝石养成`（图第 3 行）= **空周** → 无（这周不用留）
///   * `develop_frame=4` + `name=翅膀光环养成`（图第 4 行）= **十绝和世界boss周** → 十绝阵 + 世界 boss
const Map<int, GrowthWeek> kGrowthWeeks = {
  1: GrowthWeek('蛮荒', [GrowthPlay('dungeonTreasure', '蛮荒')]),
  2: GrowthWeek('镇妖塔', [GrowthPlay('demonTower', '镇妖塔')]),
  3: GrowthWeek('空', []),
  4: GrowthWeek('十绝和世界boss', [
    GrowthPlay('halo', '十绝阵'),
    GrowthPlay('worldBoss', '世界boss'),
  ]),
};

/// 十绝阵（光环）的**每日恢复次数**。
///
/// **来源未钉死**：存档里没有字段，客户端配置表里也查不到 —— 与
/// `reminders.dart` 的 `kHaloRewardCntMax`（上限 5）一样收在一处常量，
/// **待真服确认后回来改**。别散落硬编码。
const int kHaloChallengeNumDaily = 1;

/// 某玩法「（每日恢复, 上限）」。**读配置**，取不到 → `null`（不猜）。
///
/// * 蛮荒 → `DungeonTreasureShare['1400100']`（`challengeNumDaily` / `challengeNumMax`）
/// * 镇妖塔 → `Common['1']`（`demonTowerChallengeNumDaily` / `demonTowerChallengeNumMax`）
/// * 世界 boss → `WorldBossHelper['1']`（`challengeNumDaily` / `challengeNumMax`）
/// * 十绝阵 → 客户端配置里查不到，用 [kHaloChallengeNumDaily] / [kHaloRewardCntMax]
({int daily, int cap})? growthWeekPlayNums(
  String id,
  Object? Function(String table) table,
) {
  switch (id) {
    case 'dungeonTreasure':
      return _nums(
          table('DungeonTreasureShare'), '1400100',
          'challengeNumDaily', 'challengeNumMax');
    case 'demonTower':
      return _nums(
          table('Common'), '1',
          'demonTowerChallengeNumDaily', 'demonTowerChallengeNumMax');
    case 'worldBoss':
      return _nums(
          table('WorldBossHelper'), '1',
          'challengeNumDaily', 'challengeNumMax');
    case 'halo':
      return (daily: kHaloChallengeNumDaily, cap: kHaloRewardCntMax);
  }
  return null;
}

/// 今天需要「留」的次数：只在**周五 / 周六 / 周日 / 周一**有值，其余（周二 / 三 / 四）→ `null`。
///
/// 天数系数 k（**用服务器时间**，Dart `DateTime.weekday`：1=周一 … 7=周日）：
/// 周五 = 1、周六 = 2、周日 = 3、周一 = 4；`N = min(cap, daily × k)`。
/// 于是蛮荒 = 2/4/6/8、镇妖塔 / 十绝阵 / 世界 boss = 1/2/3/4；
/// **周二起不给"留"的提示**（周二那天由已有的"次数已满"卡片负责）。
int? growthWeekSaveTarget({
  required int daily,
  required int cap,
  required DateTime serverTime,
}) {
  final k = _savingK(serverTime.weekday);
  if (k == null) return null;
  final n = daily * k;
  return n < cap ? n : cap;
}

/// 当日留次数系数：周五 1 / 周六 2 / 周日 3 / 周一 4；周二 / 三 / 四 → `null`。
int? _savingK(int weekday) => switch (weekday) {
  DateTime.friday => 1,
  DateTime.saturday => 2,
  DateTime.sunday => 3,
  DateTime.monday => 4,
  _ => null,
};

/// 养成周「留次数」提醒。任何一项算不出来（frame 读不到 / 当日不算"留" /
/// 玩法上限或每日恢复读不到）→ `null`（**卡片不出现**，不猜）。
Reminder? growthWeekReminder({
  required Object? Function(String) table,
  required DateTime serverTime,
}) {
  final frame = growthWeekFrame(table('SpeedDevelop'));
  if (frame == null) return null;
  final next = kGrowthWeeks[nextGrowthWeekFrame(frame)];
  if (next == null || next.plays.isEmpty) return null; // 空周：不产生卡片

  final parts = <String>[];
  for (final p in next.plays) {
    final nums = growthWeekPlayNums(p.id, table);
    if (nums == null) return null;
    final n = growthWeekSaveTarget(
        daily: nums.daily, cap: nums.cap, serverTime: serverTime);
    if (n == null) return null;
    parts.add('$n 次${p.name}次数');
  }

  final tomorrow = serverTime.weekday == DateTime.monday;
  return Reminder(
    id: 'growthWeek',
    title: '${tomorrow ? '明天' : '下周'}为${next.name}周',
    message: '今日需要留 ${parts.join('、')}',
  );
}

/// 读 `表[rowKey][dailyField]` 与 `[capField]` 两个整数；缺任一层 → `null`（不猜）。
({int daily, int cap})? _nums(
  Object? table,
  String rowKey,
  String dailyField,
  String capField,
) {
  if (table is Map) {
    final row = table[rowKey];
    if (row is Map && row[dailyField] != null && row[capField] != null) {
      return (daily: asInt(row[dailyField]), cap: asInt(row[capField]));
    }
  }
  return null;
}
