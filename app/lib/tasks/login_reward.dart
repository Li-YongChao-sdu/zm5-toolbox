import '../core/util.dart';
import 'gain_log.dart';
import 'task.dart';

/// 「登录有礼」——**当期限时登录活动**（官方模块 `landingReward15`）的每日一领。
///
/// ⚠️ 2026-10-18 用户纠正：**不是**官方「新成长登录有礼」（活动 1840，
/// `GrowthHelper.growthLandingReward` 指向、常驻到 2125）—— 那条属于新成长体系；
/// 「登录有礼」是**当期限时活动**「登录15天领好礼」（本期 = 活动 2042，
/// `FunctionOpen` 行 `landingReward15`，2026/9/22 ~ 10/31）。
///
/// 官方链路（`swf/decompiled/scripts/modules/landingReward15/`，2026-10-18 反编译源码）：
/// * **一键领全部可领** = `scene.activityHandler.getSummerLoginRewards {}`（空 body；
///   `LandingReward15Mediator.as:41-43` 的 `btnGetReward` → `LR15Proxy.rewardMore({})`）。
/// * 领单日 = `scene.activityHandler.getSummerLoginReward {id}`（点格子，`LR15Proxy.rewardOne`）。
/// * 高级档 = `openSummerHighLvLogin`（花点券，**我们不发**）。
/// * 回包 → `LR15Manager.initData`：存档 `info.summerLogin[当前活动id]` =
///   `{days, zhizun, endTime, totalReward}`（`LR15Manager.as:28-47`）。
/// * 当前活动 id / 天数 = `LandingReward15Helper[1]` 的 `activityId` / `day`（`LR15Manager.as:31`）；
///   逐天礼包 = `LandingReward15`（每行 `day` + `levelType` 1 免费 / 2 高级 + `subType`/`count`）。
/// * 可领（免费）= `day <= days` 且 `levelType==1` 且 `totalReward[day]` 未记
///   （官方 `LR15Manager.canGetVos:93-120`）。
///
/// P1：**只发一次**、成败都写日志、不重试。
class LoginRewardTask implements Task {
  const LoginRewardTask();

  static const String routeClaimAll = 'scene.activityHandler.getSummerLoginRewards';

  @override
  TaskInfo get info => const TaskInfo(
        type: 'login_reward',
        title: '登录有礼',
        // 用户 2026-10-18：不要问号提示。
        description: '',
        group: '活动',
        sub: '活动福利',
        routes: <String>[routeClaimAll],
        // 领到什么是领取回包说了算 → deferred。
        bagRewards: BagRewards.deferred(),
        // 不可执行原因（活动未开放）由规则给（rules/login_reward.dart）。
        statusCopy: TaskStatusCopy(blocked: '活动未开放'),
      );

  @override
  Future<TaskResult> run(TaskContext ctx) async {
    final raw = await ctx.request(routeClaimAll, const <String, Object?>{});
    final err = serverError(raw);
    if (err != null) {
      return TaskResult.fail('登录有礼领取失败：$err');
    }
    // 「获得」只报在**结果行**（引擎的 ✅ 行）—— 不再单独补一条同样的 info 行。
    final gain = gainsOfResponse(raw, itemName: ctx.itemName);
    return TaskResult.ok(gain == null ? '已领取' : '获得 $gain');
  }
}

// ---------------------------------------------------------------------------
// 配置 / 存档读取（**不硬编码活动 id、天数**）
// ---------------------------------------------------------------------------

/// `LandingReward15Helper[1]` 那张单行表（表键 `1`）；读不到 → null。
Map<Object?, Object?>? _lr15Helper(Object? Function(String)? tables) {
  final t = tables?.call('LandingReward15Helper');
  if (t is! Map) return null;
  final row = t['1'] ?? t[1];
  return row is Map ? row.cast<Object?, Object?>() : null;
}

/// 当前在开的**限时登录活动 id**（`LandingReward15Helper[1].activityId`，实测 2042）；
/// 读不到 → null（**不猜**）。
int? loginRewardActivityId(Object? Function(String)? tables) {
  final row = _lr15Helper(tables);
  if (row == null) return null;
  final v = asInt(row['activityId'], orElse: -1);
  return v <= 0 ? null : v;
}

/// 这个登录活动一共几天（`LandingReward15Helper[1].day`，实测 15）；读不到 → null。
int? loginRewardDayMax(Object? Function(String)? tables) {
  final row = _lr15Helper(tables);
  if (row == null) return null;
  final v = asInt(row['day'], orElse: -1);
  return v <= 0 ? null : v;
}

/// `LandingReward15` 全部行，按 `id` 升序（同一天内 `levelType==1` 先出现）。
/// 表缺失 / 不是 Map → 空列表（调用方据此**不表态**）。
List<Map<Object?, Object?>> loginRewardRows(Object? table) {
  if (table is! Map) return const <Map<Object?, Object?>>[];
  final out = <Map<Object?, Object?>>[
    for (final v in table.values)
      if (v is Map) v.cast<Object?, Object?>(),
  ];
  out.sort((a, b) => asInt(a['id']).compareTo(asInt(b['id'])));
  return out;
}

/// 存档里当前活动的登录数据（`info.summerLogin[activityId]`）→
/// `days`（已累计登录天数）/ `zhizun`（是否已激活高级档）/ `claimed`（已领的天号集合，
/// 由 `totalReward` 的键解析而来）。认不出 → null（**不猜**）。
({int days, bool zhizun, Set<int> claimed})? loginRewardData(
  Object? summerLogin,
  int activityId,
) {
  if (summerLogin is! Map) return null;
  final d = summerLogin['$activityId'] ?? summerLogin[activityId];
  if (d is! Map) return null;
  final claimed = <int>{};
  final total = d['totalReward'];
  if (total is Map) {
    for (final e in total.entries) {
      final day = int.tryParse('${e.key}');
      if (day != null && asInt(e.value) != 0) claimed.add(day);
    }
  }
  return (days: asInt(d['days']), zhizun: asInt(d['zhizun']) != 0, claimed: claimed);
}

/// 今天**可领**的免费档天号（升序）：`levelType==1`、`day<=days`、`totalReward[day]` 未记
/// （官方 `LR15Manager.canGetVos`）。
List<int> loginRewardClaimableDays(
  List<Map<Object?, Object?>> rows,
  int days,
  Set<int> claimed,
) {
  final out = <int>[];
  for (final r in rows) {
    if (asInt(r['levelType']) != 1) continue;
    final day = asInt(r['day']);
    if (day <= 0 || day > days) continue;
    if (claimed.contains(day)) continue;
    out.add(day);
  }
  out.sort();
  return out;
}

/// 一行礼包的**物品文案** = `<道具真名>×<数量>`（`subType` 9 位 id → `Prop` 真名）；
/// 名字查不到 → null（**不吐裸 id**）。
String? loginRewardGiftText(
  Map<Object?, Object?> row,
  String? Function(String id)? itemName,
) {
  final sub = '${row['subType'] ?? ''}'.trim();
  if (sub.isEmpty || sub == '-1') return null;
  final name = itemName?.call(sub);
  if (name == null || name.isEmpty) return null;
  final n = asInt(row['count'], orElse: 1);
  return '$name×${n <= 0 ? 1 : n}';
}
