import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../bootstrap.dart';
import '../../../services/growth_week.dart';
import '../../../services/reminders.dart';
import 'demon_tower.dart';
import 'dungeon_treasure.dart';
import 'growth_week.dart';
import 'halo.dart';
import 'time_energy.dart';
import 'world_boss.dart';

/// 卡片构建：`(提醒, 动作回调) → 卡片`。
typedef ReminderCardBuilder = Widget Function(
  Reminder r, {
  Key? key,
  VoidCallback? onAction,
});

/// 卡片注册表：`Reminder.id` → 该提醒的卡片构建。
///
/// **加一条提醒 = 加一个文件（`<name>.dart`）+ 这里加一行** —— 其它地方不用动。
final Map<String, ReminderCardBuilder> kReminderCards =
    <String, ReminderCardBuilder>{
  'timeEnergy': buildTimeEnergyCard,
  'dungeonTreasure': buildDungeonTreasureCard,
  'demonTower': buildDemonTowerCard,
  'halo': buildHaloCard,
  'worldBoss': buildWorldBossCard,
  'growthWeek': buildGrowthWeekCard,
};

/// 判据用的配置表读取器（生产 = `GameInfoService.table`；测试 override 注入固定表）。
final remindersTableProvider = Provider<Object? Function(String)>(
  (ref) => ref.watch(runtimeProvider).gameInfo.table,
);

/// 提醒列表（**单点订阅**，P4）：数据只读**当前会话的存档镜像**（§0.3），
/// 不新增任何服务端读取，不逐处 refresh、不自建 Timer 轮询。
///
/// * 返回 `null` = 还没登录 / 没进档 → 页面显示「先登录并进入存档」那张卡。
/// * 监听的 `currentAccountProvider` / `currentSlotProvider` 管的是「看哪个账号的哪个档」；
///   **存档内容变了**由 [mirrorRevisionProvider] 通知（`registry.mirrorChanges` 一处发，
///   读侧一处收）—— 存档镜像本身不是可监听对象，靠这个版本号在读时重取。
final remindersProvider = Provider<List<Reminder>?>((ref) {
  final account = ref.watch(currentAccountProvider);
  final slot = ref.watch(currentSlotProvider);
  // 先订阅版本号再读镜像：任何"改了存档"都会让这里重算（含补拉到的面板事实）。
  ref.watch(mirrorRevisionProvider);
  if (account == null || slot == null) return null;

  final save = ref.read(runtimeProvider).registry.saveState(account.id);
  if (!save.entered) return null;

  final table = ref.watch(remindersTableProvider);
  final out = remindersOf(reminderInputsOf(save.info, table: table));
  // 养成周「留次数」提醒：按当周配置包的 `develop_frame` + 服务器时间判断，
  // 只读**配置表**（不新增任何服务端读取，P0）；算不出来就不加（不猜）。
  final growth = growthWeekReminder(table: table, serverTime: save.serverTime);
  if (growth != null) out.add(growth);
  return out;
});
