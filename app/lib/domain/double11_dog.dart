import '../core/util.dart';

/// 双十一「神汪卡」的纯数据层：配置 / 卡状态 / 赠送码的解析。
///
/// 放在 domain/ 是给 `tasks/`（运行时）和 `ui/`（操作面板 `editor: 'double11Dog'`）
/// 共用的 —— ui 不许 import 具体任务（`arch_test.dart::A7`）。

/// 活动 id 的**兜底值**（`Activity 2075`「2026买就送活动」）。
///
/// 返场时以 `FunctionOpen.double11Dog__0` 的当期 `activityId` 为准
/// （见 `service/rules/activity_lookup.dart`）；这里只在 catalog 认不出时兜底。
const int kDouble11DogActivityId = 2075;

/// 双十一神汪卡配置（`Double11Common` 唯一一行）。
class Double11DogConfig {
  const Double11DogConfig({
    required this.dailyDrawNum,
    required this.startActivityId,
    required this.rewardActivityId,
  });

  /// 每天白送的可抽次数（`dailyDrawNum`）。
  final int dailyDrawNum;

  /// 抽卡 / 兑换码归属的活动 id（`startActivityId`）。
  final int startActivityId;

  /// 奖金池领元宝的活动 id（`rewardGetActivityId`）。
  final int rewardActivityId;
}

/// 读 `Double11Common`；**表缺失 / `dailyDrawNum` 不合法** → null（调用方失败，不猜）。
Double11DogConfig? double11DogConfig(Object? table) {
  final row = singleRowOf(table);
  if (row == null) return null;
  final daily = asInt(row['dailyDrawNum'], orElse: -1);
  if (daily < 0) return null;
  return Double11DogConfig(
    dailyDrawNum: daily,
    startActivityId: asInt(row['startActivityId'], orElse: kDouble11DogActivityId),
    rewardActivityId: asInt(row['rewardGetActivityId']),
  );
}

/// 今天**还能抽几次** = `dailyDrawNum + addDouble11LotteryCnt − double11LotteryCnt`。
///
/// 不为负（服务端计数偶发超前时按 0 处理）；配置缺失 → null（判不了）。
int? double11DrawLeft(Object? commonTable, Map<String, dynamic> everyDay) {
  final cfg = double11DogConfig(commonTable);
  if (cfg == null) return null;
  final left = cfg.dailyDrawNum +
      asInt(everyDay['addDouble11LotteryCnt']) -
      asInt(everyDay['double11LotteryCnt']);
  return left < 0 ? 0 : left;
}

/// 今天**赠送换来的额外次数**（`everyDaySetting.addDouble11LotteryCnt`）。
///
/// 服务端只在 `double11Dog2Code` 成功时 +1，所以 > 0 = 今天已经送过。
int double11GiftBonus(Map<String, dynamic> everyDay) =>
    asInt(everyDay['addDouble11LotteryCnt']);

/// 白送的那几次**还剩几次**（面板按钮「免费 x/y」的 x）。
///
/// 服务端只有一个总剩余，分不清某一次抽的是白送还是赠送换来的；这里按
/// 「赠送换来的先用」拆 —— 任务和面板都是送完卡立刻把换来的那次抽掉。
/// 配置缺 → null（判不了）。
int? double11FreeDrawLeft(Object? commonTable, Map<String, dynamic> everyDay) {
  final cfg = double11DogConfig(commonTable);
  if (cfg == null) return null;
  final used = asInt(everyDay['double11LotteryCnt']);
  final left = cfg.dailyDrawNum - (used - double11GiftBonus(everyDay));
  if (left < 0) return 0;
  return left > cfg.dailyDrawNum ? cfg.dailyDrawNum : left;
}

/// 今天**还能赠送几次**（面板按钮「赠送 x/1」的 x）。
///
/// 每天只送 1 次（任务口径）：今天送过、或没有已激活的多余卡可送 → false。
bool double11CanGift(
  Object? table,
  Object? data,
  Map<String, dynamic> everyDay,
) =>
    double11GiftBonus(everyDay) <= 0 &&
    double11GiftCandidate(table, data) != null;

/// 一种神汪卡（`Double11Dog` 一行 + `getDouble11Data` 的存量 / 激活状态）。
class Double11DogCard {
  const Double11DogCard({
    required this.id,
    required this.name,
    required this.count,
    required this.activated,
  });

  /// 配置行 id（送卡请求体里的 `id`）。
  final int id;

  /// 卡名（`Double11Dog.name`，如「博美汪」）。
  final String name;

  /// 存量（回包 `data.dog_N`）。
  final int count;

  /// 是否已激活（回包 `data.dogPos` 里有这个 id）。
  final bool activated;
}

/// 从 `Double11Dog` 配置 + `getDouble11Data` 回包读全部卡（按 id 升序）。
///
/// [data] = `PanelFacts.double11`（整包）；真正的卡状态在 `data['data']` 里
/// （官方 `D11DProxy.initData`：`param1.data` → `DoubleDogVo`）。
/// 表缺 / 回包缺 → null（判不了，不猜「没有卡」）。
List<Double11DogCard>? double11DogCards(Object? table, Object? data) {
  if (table is! Map || data is! Map) return null;
  final payload = data['data'];
  if (payload is! Map) return null;
  final dogPos = payload['dogPos'];

  final rows = <Map<Object?, Object?>>[
    for (final v in table.values)
      if (v is Map) v.cast<Object?, Object?>(),
  ]..sort((a, b) => asInt(a['id']).compareTo(asInt(b['id'])));

  final out = <Double11DogCard>[];
  for (final r in rows) {
    final id = asInt(r['id'], orElse: -1);
    final subType = '${r['consume_subType'] ?? ''}';
    if (id < 0 || subType.isEmpty) continue;
    out.add(Double11DogCard(
      id: id,
      name: '${r['name'] ?? ''}',
      count: asInt(payload[subType]),
      activated: _dogActivated(dogPos, id),
    ));
  }
  return out;
}

/// `dogPos` 里有没有这个 id（JSON 解码后键是字符串；单测可能给 int 键）。
bool _dogActivated(Object? dogPos, int id) {
  if (dogPos is! Map) return false;
  return dogPos['$id'] != null || dogPos[id] != null;
}

/// 挑**这次要送**的卡：已激活 + 还有存量，取存量最多的；一样多取 id 小的。
///
/// 没有可送的 → null（任务正常收尾，不算失败）。
Double11DogCard? double11GiftCandidate(
  Object? table,
  Object? data,
) {
  final cards = double11DogCards(table, data);
  if (cards == null) return null;
  Double11DogCard? best;
  for (final c in cards) {
    if (!c.activated || c.count <= 0) continue;
    if (best == null || c.count > best.count) best = c;
  }
  return best;
}

/// **激活之后**能送出的卡：已激活的直接算存量；未激活的会先扣 1 张再算。
///
/// 四态判据用它 —— 否则「有 5 张未激活的卡」会被误报成「没有可赠送」，
/// 而任务实际会先激活、再送出剩下的那几张。
Double11DogCard? double11GiftCandidateAfterActivation(
  Object? table,
  Object? data,
) {
  final cards = double11DogCards(table, data);
  if (cards == null) return null;
  Double11DogCard? best;
  var bestLeft = 0;
  for (final c in cards) {
    final left = c.activated ? c.count : c.count - 1;
    if (left <= 0) continue;
    if (best == null ||
        left > bestLeft ||
        (left == bestLeft && c.id < best.id)) {
      best = c;
      bestLeft = left;
    }
  }
  return best;
}

/// 还没激活、但还有存量的卡（激活时按存量多 → id 小依次处理）。
List<Double11DogCard>? double11ActivateTargets(Object? table, Object? data) {
  final cards = double11DogCards(table, data);
  if (cards == null) return null;
  return <Double11DogCard>[
    for (final c in cards)
      if (!c.activated && c.count > 0) c,
  ]..sort((a, b) {
      final byCount = b.count.compareTo(a.count);
      return byCount != 0 ? byCount : a.id.compareTo(b.id);
    });
}

/// 一条已生成的赠送码（`data.codeLog` 的 `[?, dogId, cdkey]`）。
class Double11CodeEntry {
  const Double11CodeEntry({
    required this.dogId,
    required this.name,
    required this.code,
  });

  final int dogId;
  final String name;
  final String code;
}

/// 已生成的赠送码；**没读到卡数据 → null**，读到但没有码 → 空表。
List<Double11CodeEntry>? double11Codes(Object? table, Object? data) {
  final cards = double11DogCards(table, data);
  if (cards == null) return null;
  final payload = (data as Map)['data'];
  if (payload is! Map) return null;
  final raw = payload['codeLog'];
  final names = <int, String>{for (final c in cards) c.id: c.name};
  final out = <Double11CodeEntry>[];
  if (raw is! List) return out;
  for (final e in raw) {
    if (e is! List || e.length < 3) continue;
    final id = asInt(e[1], orElse: -1);
    final code = '${e[2] ?? ''}'.trim();
    if (code.isEmpty) continue;
    out.add(Double11CodeEntry(
      dogId: id,
      name: names[id] ?? '神汪卡',
      code: code,
    ));
  }
  return out;
}
