/// 把「时光能量换次数」接到各个烧次数的任务里（用户 2026-11-11）。
///
/// 原来它是一条独立任务（勾兑换项 + 数量）；现在改成**各任务自己的兑换设置**：
/// 不换照旧只用免费次数；填了「换几次」就「先用完免费次数 → 用时光能量换一次 →
/// 再跑」直到换够；开「换满」则一路换到周额度 / 能量耗尽为止。
///
/// 官方口径仍在 `domain/time_energy.dart`（四条兑换链 + 守卫 + 请求体）；
/// 这里只补三件任务侧的事：
/// 1. 某个关卡 / 关卡组对应哪一行 `TimeEnergy`；
/// 2. 按**实时存档**判周额度 / 能量够不够，并真的发包；
/// 3. [TimeEnergyAttemptSource]：每轮开打前按**实时镜像**算这一轮要不要换
///    （免费次数用完才换，换几次 / 换满由参数定）。
library;

import '../core/util.dart';
import '../domain/time_energy.dart';
import '../game/archive.dart' show dungeonDailyOf;
import 'dungeon_modes.dart' show dungeonTreasureShareId;
import 'task.dart';

export '../domain/time_energy.dart';

/// 任务参数键：「换几次」—— 免费次数跑完后，用时光能量再多跑几次；**0 = 不换**。
///
/// 与「刷图设置」的兑换设置同一套语义（用户 2026-11-12）：不再是一个开关，
/// 而是一个数字 + 一个「换满」。
const String kExchangeTimesKey = 'exchangeTimes';

/// 任务参数键：「换满」—— 免费次数之外一路换到换不动（不看换几次）。
const String kExchangeFullKey = 'exchangeFull';

/// 从任务参数里读「换几次」。
int exchangeTimesOf(Map<String, Object?> params) =>
    asInt(params[kExchangeTimesKey]).clamp(0, 99);

/// 从任务参数里读「换满」。
bool exchangeFullOf(Map<String, Object?> params) =>
    params[kExchangeFullKey] == true;

/// 这一步开没开兑换：换几次 > 0 或 换满。
bool exchangeEnabledOf(Map<String, Object?> params) =>
    exchangeTimesOf(params) > 0 || exchangeFullOf(params);

/// 刷图失败原因是不是「服务端说今日免费次数已用完」（进本前被拦下）。
///
/// 只看服务端原话：前置没通 / 战力不足等别的拒绝不算，不能拿来当兑换信号。
bool timeEnergyFreeExhaustedReject(String? error) =>
    error != null && error.contains('免费次数已用完');

/// 实时存档 `info`（`saveInfo` 优先，其次进档时那份 `daily.rawInfo`）。
Map<String, Object?>? timeEnergyInfoOf(TaskContext ctx) {
  final live = ctx.saveInfo?.call();
  if (live is Map) return live.cast<String, Object?>();
  final raw = ctx.daily?.rawInfo;
  return raw is Map ? raw.cast<String, Object?>() : null;
}

/// 某行 `TimeEnergy.dungeonId` 里列出的关卡 id（分号分隔）。
List<int> timeEnergyRowMids(TimeEnergyRow row) {
  final out = <int>[];
  for (final part in '${row.row['dungeonId'] ?? ''}'.split(';')) {
    final mid = int.tryParse(part.trim());
    if (mid != null && mid > 0 && !out.contains(mid)) out.add(mid);
  }
  return out;
}

/// 一个关卡能用的兑换行：
/// * 先找 `type=0` 且 `dungeonId` 名单里有这一关的；
/// * 再按共享宝箱池（`Dungeon.treasureShareId`）找 `type=4` 的。
///
/// 找不到 → null（这一关没有时光能量换次数的入口）。
TimeEnergyRow? timeEnergyRowForMid(
  Object? Function(String)? tables,
  int mid,
) {
  if (mid <= 0) return null;
  final rows = timeEnergyRows(tables?.call(kTimeEnergyTable));
  for (final row in rows) {
    if (row.type == 0 && timeEnergyRowMids(row).contains(mid)) return row;
  }
  final share = timeEnergyShareOfMid(tables, mid);
  if (share > 0) {
    for (final row in rows) {
      if (row.type == 4 &&
          asInt(row.row['dungeonTreasureShareId']) == share) {
        return row;
      }
    }
  }
  return null;
}

/// 某个 `type` 的第一行（藏宝洞 `type=1` / 镇妖塔 `type=2`）。
TimeEnergyRow? timeEnergyRowForType(
  Object? Function(String)? tables,
  int type,
) {
  for (final row in timeEnergyRows(tables?.call(kTimeEnergyTable))) {
    if (row.type == type) return row;
  }
  return null;
}

/// 一关的共享宝箱池 id（`Dungeon.treasureShareId`，缺则回 `DungeonGrade`）。
int timeEnergyShareOfMid(Object? Function(String)? tables, int mid) {
  final row = _dungeonRowOf(tables, mid);
  return row == null ? 0 : dungeonTreasureShareId(tables, row);
}

/// 一组关卡里有没有可用的兑换行（编辑器决定显不显示开关）。
TimeEnergyRow? timeEnergyRowForMids(
  Object? Function(String)? tables,
  Iterable<int> mids,
) {
  for (final mid in mids) {
    final row = timeEnergyRowForMid(tables, mid);
    if (row != null) return row;
  }
  return null;
}

/// 规则侧口径：还换不换得动一次（周额度没用完 + 能量够）。
///
/// 规则只拿得到 [DailyContext]（没有发包通道），所以这里只看进档镜像；
/// 镜像读不到时退回 `ctx.energy`（周已用按 0 算）—— 判不出来就按「换不动」，
/// 让芯片退回「已完成」而不是许一个做不到的承诺。
bool timeEnergyCanBuyAttempts(DailyContext ctx, TimeEnergyRow? row) {
  if (row == null) return false;
  final info = ctx.rawInfo is Map
      ? (ctx.rawInfo! as Map).cast<String, Object?>()
      : null;
  final energy = info == null ? ctx.energy : timeEnergyBalance(info);
  final used = info == null ? 0 : timeEnergyWeeklyUsed(info, row.id);
  return used < row.weeklyMax && energy >= row.cost;
}

/// 一组关卡里能换次数的那一行，且**现在还换得动**；否则 null。
TimeEnergyRow? timeEnergyExchangeRow(
  DailyContext ctx,
  Iterable<int> mids,
) {
  if (!ctx.buyAttemptsWithEnergy) return null;
  final row = timeEnergyRowForMids(ctx.tables, mids);
  return timeEnergyCanBuyAttempts(ctx, row) ? row : null;
}

/// 这一行**本周还能换几次**（`weekChangeNum − 已用`，下界 0）。
///
/// 「换满」的总轮数 = **免费剩余 + 这个值**：时光能量买来的是**免费次数之外**
/// 的额外次数，`Dungeon.dailyCountMax`（比如九宫塔 3 次）只是免费额度，
/// 拿它当兑换上限会让“换满”只跑完免费那几次就停（用户 2026-11-13 报）。
///
/// 判不了（没进档 / 缺行）→ null，调用方按“不知道还能换几次”处理。
int? timeEnergyWeeklyLeft(DailyContext ctx, TimeEnergyRow? row) {
  if (row == null) return null;
  final info = ctx.rawInfo is Map
      ? (ctx.rawInfo! as Map).cast<String, Object?>()
      : null;
  if (info == null) return null;
  final left = row.weeklyMax - timeEnergyWeeklyUsed(info, row.id);
  return left > 0 ? left : 0;
}

/// 一次兑换的结果。
class TimeEnergyBuyResult {
  const TimeEnergyBuyResult.ok({
    required this.weeklyUsed,
    required this.weeklyMax,
    required this.energy,
  }) : error = null;

  const TimeEnergyBuyResult.fail(this.error)
      : weeklyUsed = 0,
        weeklyMax = 0,
        energy = 0;

  /// null = 成功；非空 = 给用户看的人话。
  final String? error;
  final int weeklyUsed;
  final int weeklyMax;
  final int energy;

  bool get ok => error == null;
}

/// 用时光能量换**一次**次数（先过守卫，再发包；回包出现非时光能量消耗立刻报错）。
///
/// [mid] 只对 `type=0` 有意义（请求体要带 `dungeonId`）：官方 `TimeBoatProxy.buy`
/// 在 `dungeonId` 名单里找**第一个今天真用过次的关卡**，一个都没有才发 `0`。
/// 我们按**实时镜像**做同一件事（[usedDaily] 只是测试注入，生产恒读 `ctx.saveInfo`）。
Future<TimeEnergyBuyResult> buyTimeEnergyAttempt(
  TaskContext ctx,
  TimeEnergyRow row, {
  int? mid,
  Map<int, int>? usedDaily,
}) async {
  final route = kTimeEnergyRoutes[row.type];
  if (route == null) {
    return const TimeEnergyBuyResult.fail('这种兑换类型暂不支持');
  }
  final info = timeEnergyInfoOf(ctx);
  final energy = timeEnergyBalance(info);
  final used = timeEnergyWeeklyUsed(info, row.id);
  if (used >= row.weeklyMax) {
    return TimeEnergyBuyResult.fail('本周时光能量兑换额度已用尽（$used/${row.weeklyMax}）');
  }
  if (energy < row.cost) {
    return TimeEnergyBuyResult.fail('时光能量不足（需 ${row.cost}，当前 $energy）');
  }
  final requestMid = row.type == 0
      ? _pickMid(row, mid, usedDaily ?? dungeonDailyOf(info))
      : null;
  final resp = await ctx.request(
    route,
    timeEnergyBody(row, mid: requestMid),
  );
  final err = serverError(resp);
  if (err != null) {
    return TimeEnergyBuyResult.fail('兑换 ${row.name} 次数失败：$err');
  }
  // 保命闸：兑换只该花时光能量。回包出现点券 / 元宝等消耗 → 立即停手。
  final bad = nonEnergyConsumeOf(resp);
  if (bad != null) {
    ctx.log.warn('task', '兑换「${row.name}」回包出现非时光能量消耗（$bad），已停止');
    return const TimeEnergyBuyResult.fail('兑换回包出现非时光能量消耗，已停止');
  }
  final after = timeEnergyInfoOf(ctx);
  final usedAfter = timeEnergyWeeklyUsed(after, row.id);
  final energyAfter = timeEnergyBalance(after);
  ctx.log.info(
    'task',
    row.type == 0 && requestMid != null
        ? '${row.name}：用 ${row.cost} 时光能量兑换 1 次（关卡 $requestMid，'
            '周 $usedAfter/${row.weeklyMax}，能量 $energyAfter）'
        : '${row.name}：用 ${row.cost} 时光能量兑换 1 次'
            '（周 $usedAfter/${row.weeklyMax}，能量 $energyAfter）',
  );
  return TimeEnergyBuyResult.ok(
    weeklyUsed: usedAfter,
    weeklyMax: row.weeklyMax,
    energy: energyAfter,
  );
}

/// `type=0` 请求体里的 `dungeonId`（官方 `TimeBoatProxy.buy:34-55`）：
///
/// 在名单里找**第一个今天真用过次的关卡**（`dailyCount > 0`），优先用户正在跑的
/// 那一关；**一个都没有 → null**（官方此时发 `dungeonId: 0`，由服务端裁决）。
///
/// **不能**退回「名单第一关」或「正在跑的关」凑数：服务端只会把**真用过的那一关**
/// `dailyCount` 减回去（`buyBack`），拿一关没用过的去换，换来的是一个
/// 和服务端对不上的次数（用户 2026-11-13 九宫塔「换完还是没次数」的根因之一）。
int? _pickMid(TimeEnergyRow row, int? prefer, Map<int, int>? usedDaily) {
  final mids = timeEnergyRowMids(row);
  if (mids.isEmpty) return null;
  if (prefer != null &&
      mids.contains(prefer) &&
      ((usedDaily?[prefer] ?? 0) > 0)) {
    return prefer;
  }
  for (final m in mids) {
    if ((usedDaily?[m] ?? 0) > 0) return m;
  }
  return null;
}

/// 「这一关 / 这一项还能跑几次」的**实时**判定 + 兑换器。
///
/// 建的时候给一个**现算免费剩余**的回调（[freeRuns]，读 `ctx.saveInfo` 实时镜像），
/// 每轮开始前调 [ensure]：
/// * 免费次数还有 → 直接放行；
/// * 用完了 → 用时光能量换一次（周额度 / 能量 / 「换几次」上限不够就返回 false，
///   原因进 [stopReason]）。
///
/// **不用计数器**：以前按「开局剩余 + 已开跑轮数」记账，镜像里换了次数 / 扫荡 /
/// 结算都会改 `dailyCount`，账本一偏就每轮都去换（2026-11-13 日志：6 轮换了 6 次），
/// 而且免费用完时也看不出来。现在每轮都问镜像要真值。
class TimeEnergyAttemptSource {
  TimeEnergyAttemptSource({
    required this.ctx,
    required this.row,
    required this.freeRuns,
    required this.label,
    this.maxBuys,
    this.mid,
  });

  final TaskContext ctx;

  /// 当前这一项用的兑换行；同一项跨关时可能换行（关卡名单 / 宝箱池不同）。
  TimeEnergyRow row;

  /// **现算**这一关 / 这一项的免费剩余（读实时镜像；`null` = 不限次 / 判不了）。
  final int? Function() freeRuns;

  /// 当前正在跑的关卡（`type=0` 兑换请求里的 `dungeonId` 优先用它）。
  int? mid;

  /// 最多兑换几次（= 用户配的「换几次」）；`null` = 不设上限（换满口径）。
  final int? maxBuys;

  /// 给日志 / 结果句用的名字（任务名或关卡名）。
  final String label;

  int bought = 0;
  String? stopReason;

  /// 已经换到、但镜像还没反映出来的次数。
  ///
  /// 兑换回包正常会把那一关的 `dailyCount` 减回去（官方 `buyBack`），减了我们就能
  /// 在 [freeRuns] 里看到；万一回包形状变了 / 镜像没跟上，这一笔不能白花 ——
  /// 记一笔让下一轮直接放行，绝不重复兑换。
  int _credit = 0;

  /// 这一轮可以开跑吗；false = 停下（[stopReason] 有给用户看的原因）。
  Future<bool> ensure() async {
    final left = freeRuns();
    if (left == null) return true; // 不限次 / 判不了：不干预
    if (left > 0) return true;
    if (_credit > 0) {
      _credit--;
      return true;
    }
    return _buy();
  }

  /// 强制换一次（服务端已确认免费用完、要把这一关重跑时用）。
  ///
  /// 周额度 / 能量 / 「换几次」上限照旧管着；失败原因进 [stopReason]。
  Future<bool> forceBuy() => _buy();

  Future<bool> _buy() async {
    final cap = maxBuys;
    if (cap != null && bought >= cap) {
      stopReason = '按配置只换 $cap 次';
      return false;
    }
    final r = await buyTimeEnergyAttempt(ctx, row, mid: mid);
    if (!r.ok) {
      stopReason = r.error;
      ctx.log.warn('task', '$label：$stopReason');
      return false;
    }
    bought++;
    final after = freeRuns();
    if (after != null && after <= 0) _credit++;
    return true;
  }

  /// 给 `DungeonRoundOpts.ensureAttempt` 用的形式：`null` = 这一轮可以开跑。
  Future<String?> ensureOrReason() async => await ensure() ? null : stopReason;

  /// 结果句里的尾巴（` · 兑换 N 次`）；没换过 → 空串。
  String get summary => bought > 0 ? '兑换 $bought 次' : '';
}

Map<Object?, Object?>? _dungeonRowOf(Object? Function(String)? tables, int mid) {
  if (mid <= 0) return null;
  final t = tables?.call('Dungeon');
  if (t is! Map) return null;
  final r = t['$mid'] ?? t[mid];
  return r is Map ? r.cast<Object?, Object?>() : null;
}
