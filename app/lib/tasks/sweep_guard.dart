/// 扫荡的**花钱闸门**（`docs/mech/dungeon.md §5`）。
///
/// 扫荡是「一次请求一轮」的单包原子操作，但**它会在两种情况下静默花钱**：
///
/// 1. **速通能量不足**：官方 `SweepModule.as:283-285` ——
///    `consumeMoney += CommonConfig.sweepEnergyTicket * (单次消耗 − 当前能量)`，
///    也就是按 **1 点能量 = 2 点券** 折算成点券扣（`Common.sweepEnergyTicket=2`）。
/// 2. **次数用完**：`:286-311` —— `剩余==0` 时 `consumeMoney += Dungeon.consume_count`
///    （买次数，`consume_type=coin`）；`Sweep.type==4`（噩梦）再加
///    `DungeonTreasureShare[1400200].purchaseTicket`（200 票/次）。
///
/// 我们的扫荡循环原先**这两件都不看**，也不核对回包扣了什么 ——
/// 真号实测（2026-10-31 日志）就是「扫 1 轮成功 → 第 2 轮 500 点券不足」，
/// 这次是号上点券不够才没扣成，够的话就扣掉了。
///
/// **本文件的定位**：开跑前逐轮判（能量 / 次数 / 宝箱池），任一道不满足就**停下**并
/// 说清原因；再加一道兜底 —— 每轮回包只要出现 `coin` 消耗就立刻收手。
library;

import '../core/util.dart';
import '../domain/mirror.dart' show successBodyOf, ticketConsumeOf;
import 'dungeon_modes.dart';

/// 扫荡**单次**要几点速通能量（`Sweep.consumeId → ConsumeConfig.consume_count`）。
///
/// `null` = 判不了（这一关没法扫荡 / 配置缺 / 消耗段里没有 `sweepEnergy`）。
/// `0` = 官方配置里这一关不耗能量。
int? sweepEnergyPerRun(Object? Function(String)? tables, int mid) {
  final row = _sweepRowOf(tables, mid);
  if (row == null) return null;
  final consumeId = asInt(row['consumeId'], orElse: -1);
  if (consumeId <= 0) return null;
  final table = tables?.call('ConsumeConfig');
  if (table is! Map) return null;
  final raw = table['$consumeId'] ?? table[consumeId];
  if (raw is! Map) return null;
  if ('${raw['consume_subType'] ?? ''}' != 'sweepEnergy') return null;
  return asInt(raw['consume_count'], orElse: 0);
}

/// 当前速通能量（存档 `info.sweepEnergy`，官方 `Unify.sweepEnergy` = `player.sweepEnergy`）。
///
/// `null` = 存档里没有这个字段（**未知**，不是 0）—— 调用方据此决定不砍。
int? sweepEnergyLeftOf(Object? info) {
  if (info is! Map) return null;
  final v = info['sweepEnergy'];
  if (v == null) return null;
  return asInt(v);
}

/// 有没有「月卡免速通能量」的 buff。
///
/// 官方 `BuffSceneManager.hasMonthCardBuff:118-131`：`vos` 里任一条 `type == 999` 即为真；
/// `vos` 由 `initData(resp.buffs)` 逐条 `BuffServerVo.buildFromObject` 建出来
/// （`ExitBattleServerCmd.as:260` / `PutonItemCmd.as:94` / `GiveItemCmd.as:102`），
/// 所以数据源就是存档 `info.buffs`。
///
/// **读不到 → false（不减免）**。理由：减免会让我们**少拦一次可能的花钱**，
/// 按「宁可拦错」的方向，读不到就当没有月卡。
bool monthCardFreeSweepOf(Object? info) {
  if (info is! Map) return false;
  final buffs = info['buffs'];
  if (buffs is! Map) return false;
  for (final v in buffs.values) {
    if (v is Map && asInt(v['type']) == 999) return true;
  }
  return false;
}

/// 扫荡**还能不能再扫一轮**；`null` = 可以，非空 = 停下的原因（给用户看的人话）。
///
/// [done] 已经扫成功几轮（本任务内）。判据顺序 = 「先免费、再可能收费」：
///
/// 1. 速通能量（有月卡 buff 直接跳过）：`剩余 < 单次` → 停，说明「只够 N 次」；
/// 2. 剩余次数（`dungeonFreeRunsOf` 三道闸）：`done >= 剩余` → 停，说明是什么池子用完；
///    [ignoreAttempts] = 开了时光能量换次数 → 这道交给兑换计数器，不在这里拦；
/// 3. 任一条判不了 → **不砍**（不猜）。
///
/// [usedDaily] / [treasure] 传**实时镜像**时，`done` 传 **0**：扫荡回包本身就会
/// 改 `dungeon.dailyCount`（官方 `SweepProxy.startBack`），已经扣过的不能再减一次。
/// 只有拿**进档快照**（回包不保证更新镜像）时才需要 `done` 补偿。
String? sweepStopReason({
  required Object? Function(String)? tables,
  required Object? info,
  required int mid,
  required Map<int, int>? usedDaily,
  required Map<int, int>? treasure,
  required int done,
  bool ignoreAttempts = false,
}) {
  final row = _sweepRowOf(tables, mid);
  if (row == null) return null; // 这不是可扫荡关 —— 上层不该走到这里，不表态

  // ① 速通能量
  if (!monthCardFreeSweepOf(info)) {
    final perRun = sweepEnergyPerRun(tables, mid);
    final left = sweepEnergyLeftOf(info);
    if (perRun != null && perRun > 0 && left != null && left < perRun) {
      final canRun = left ~/ perRun;
      return '速通能量只够 $canRun 次（每次 $perRun，当前 $left）；'
          '继续扫会按 ${_ticketRate(tables)} 点券/点能量折算扣点券';
    }
  }

  // ② 剩余次数（三道闸取最小）；开了时光能量换次数 → 由兑换计数器管，跳过这一道。
  if (ignoreAttempts) return null;
  final left = dungeonFreeRunsOf(tables, usedDaily, treasure, mid);
  if (left != null && done >= left) {
    final what = _exhaustedPoolOf(tables, mid);
    return '今日$what已用完（扫了 $done 次）；继续扫官方会买次数并扣钱';
  }
  return null;
}

/// 回包里**实际扣掉的点券/元宝**（保命闸：>0 立刻收手）。
///
/// 扫荡本该只花速通能量；一旦回包出现点券消耗，说明前面的判断漏了某种情况
/// （月卡读不到 / 次数被别的任务用掉 / 配置改了）。这时最多只烧了这一轮。
int sweepPaidConsumeOf(Object? resp) {
  final ticket = ticketConsumeOf(resp);
  if (ticket > 0) return ticket;
  final body = successBodyOf(resp);
  if (body == null) return 0;
  final list = body['consume'];
  if (list is! List) return 0;
  var sum = 0;
  for (final e in list) {
    if (e is! Map) continue;
    if ('${e['type']}' != 'coin') continue;
    final sub = '${e['subType'] ?? ''}';
    if (sub == 'yuanbao' || sub == 'ticket') sum += asInt(e['count'], orElse: 0);
  }
  return sum;
}

/// 「哪一道闸用完了」—— 给用户看的话术（不猜：认不出就说「次数」）。
String _exhaustedPoolOf(Object? Function(String)? tables, int mid) {
  final row = _sweepRowOf(tables, mid);
  final type = row == null ? -1 : asInt(row['type'], orElse: -1);
  if (type == 4) return '噩梦宝箱';
  final drow = _dungeonRowOf(tables, mid);
  final share = drow == null ? 0 : dungeonTreasureShareId(tables, drow);
  if (share > 0) return '宝箱';
  return '次数';
}

/// 点券折算率（`Common.sweepEnergyTicket`，官方 2 点券 / 点能量）。
int _ticketRate(Object? Function(String)? tables) {
  final common = tables?.call('Common');
  if (common is Map) {
    final row = common['1'] ?? common[1];
    if (row is Map) {
      final v = asInt(row['sweepEnergyTicket'], orElse: 0);
      if (v > 0) return v;
    }
  }
  return 2; // 官方配置当前值；读不到时用同一档，只为把话说准
}

Map<Object?, Object?>? _sweepRowOf(Object? Function(String)? tables, int mid) {
  if (mid <= 0) return null;
  final t = tables?.call('Sweep');
  if (t is! Map) return null;
  final r = t['$mid'] ?? t[mid];
  return r is Map ? r.cast<Object?, Object?>() : null;
}

Map<Object?, Object?>? _dungeonRowOf(Object? Function(String)? tables, int mid) {
  if (mid <= 0) return null;
  final t = tables?.call('Dungeon');
  if (t is! Map) return null;
  final r = t['$mid'] ?? t[mid];
  return r is Map ? r.cast<Object?, Object?>() : null;
}
