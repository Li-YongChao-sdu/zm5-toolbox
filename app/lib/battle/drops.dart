/// 掉落领取 —— 复刻客户端 `PickUpDropItemCmd` / `SyncDropCmd` / `SyncTeamThreeDropCmd`。
///
/// 单人副本**每捡一件掉落要单独发一次路由**，服务端才把东西给到手（实测：不发就一件都
/// 拿不到，连经验/灵魂都没有）。两条链按难度分歧：
///
/// * **普通/精英（`difficult` 0/1）**：每件 `scene.copyHandler.syncDropInfo {index,key}`。
///   `index = (dropIndex + r) ^ (ServerRand ^ MyRand)`，`key = r ^ MyRand`，
///   `r = ceil(random()*10000)`（`PickUpDropItemCmd.as:181-191`）。服务端据此还原是第几件。
/// * **噩梦（`difficult` 2）**：`scene.copyHandler.getDungeonTreasureDrop {}` 取共享宝箱掉落
///   （回包 `drop[]`，每件带 `dropIndex`），再逐件
///   `scene.copyHandler.getDungeonTreasureReward {i: dropIndex}`（`SyncTeamThreeDropCmd.as:43`）；
///   宝箱非空 = 有奖励（`hasReward`，决定是否翻牌）。
///
/// `dropIndex` 取回包里的 `dropIndex` 字段（有就用），否则用**数组下标**
/// （`LevelDropVo.as:54-62`：`DropIndex = 数组下标`，回包显式给 `dropIndex` 才覆盖）。
/// ⚠️ 回包里那个小写 `index` **不是**这个下标（它是"这只怪第几次掉"），别混。
///
/// **地图内临时道具**（`Prop.propType == 1014`：萝卜/蟠桃/蓝瓶/蓝壶）**不发 sync** ——
/// 官方捡到时在地图里本地吃掉（回血/回蓝）就 return（`PickUpDropItemCmd.as:83-117`），
/// 所以它们**不进背包**；我们模拟通关时同样跳过（见 [isMapTempDrop]）。
library;

import '../core/util.dart';

typedef RequestFn = Future<Object?> Function(String route, Object? body);

/// 地图内临时道具的 `propType`（`Prop` 表的大类字段；回血/回蓝补给：萝卜/蟠桃/蓝瓶/蓝壶）。
const int kMapTempPropType = 1014;

/// 回包里的一件掉落：`{dropIndex, raw}`。
typedef DropEntry = ({int dropIndex, Object? raw});

/// 从回包取掉落数组。[key] `drops`（create 回包）或 `drop`（宝箱回包）。
List<DropEntry> dropListOf(Object? resp, {String key = 'drops'}) {
  if (resp is! Map) return const <DropEntry>[];
  final list = resp[key];
  if (list is! List) return const <DropEntry>[];
  final out = <DropEntry>[];
  for (var i = 0; i < list.length; i++) {
    final e = list[i];
    final di = (e is Map && e['dropIndex'] is num)
        ? (e['dropIndex'] as num).toInt()
        : i;
    out.add((dropIndex: di, raw: e));
  }
  return out;
}

/// 道具的 `propType`（**大类**，4 位数字）—— 它藏在 9 位道具 id 的**第 3~6 位**：
/// `101014003` → `1014`、`101002004` → `1002`。
///
/// 依据（不是猜）：`Prop` 表 2225 行里 **2221 行**吻合；4 个例外是 `101098xx`
/// （真 `propType` 是 1097/1099，**与 1014 无关**，不会让我们误判成临时道具）。
/// 客户端自己也这么从 id 取类别：`PropType.getItemClass(id) = int(id.substr(0,2))`（表名）；
/// 这里取的是 id 里的 4 位大类。非 9 位 / 非数字 id → null（认不出就不当临时道具）。
int? propTypeOfId(Object? itemId) {
  final id = '$itemId';
  if (id.length != 9 || int.tryParse(id) == null) return null;
  return int.tryParse(id.substring(2, 6));
}

/// 这件掉落是不是**地图内临时道具**（`propType == [kMapTempPropType]`）。
///
/// 官方依据：`PickUpDropItemCmd.as:83-117` —— 捡到 `propType==1014` 的（回血/回蓝补给）
/// 就在地图里**本地吃掉**（`updateHP`/`updateMp`，然后 `onSyncFinish({code:200})` 直接 `return`），
/// **不发任何请求**。所以真实游戏里这些道具**永远不会进背包**；我们领掉落时必须跳过，
/// 否则服务端会把它们当普通道具塞进背包（偏差）。
///
/// 只有 `type == "item"` 才可能命中（灵魂/经验/宠物经验那些 `coin`/`petAttr` 照领）。
bool isMapTempDrop(Object? raw) {
  if (raw is! Map) return false;
  if ('${raw['type']}' != 'item') return false;
  return propTypeOfId(raw['subType']) == kMapTempPropType;
}

/// 一关的**击杀怪物数**（不含 boss）：从进本回包 `drops` 里实算。
///
/// 客户端同源算法 —— `LevelDropVo.as:75-99` 的 `hasDropByMonsterId`：按
/// `monsterId` 归堆，再数**不同的 `index`**。回包里 `index` = "这只怪第几次死"
/// （`LevelDropVo.as:54-73`），所以**不同 `index` 的个数 = 这只怪被打死了几次**。
/// 数据来源与客户端一致：进本回包的 `drops[].monsterId` / `drops[].index`。
///
/// **排除 boss**（[bossMonsters] 里的怪 id，见 `bossMonsterIdsOf`）：我们只报小怪击杀数。
/// `monsterId <= 0` 的条目（认不出是哪只怪）不计。
///
/// [onlyMonsters] 非空 = **只数这些怪**。用途：神兽森林一关只打「本轮选中那只」，
/// 回包的 `drops` 却带着整关每只怪各一份，直接全数会把没上场的怪也算成击杀
/// （官方只打死过那一只，见 `battle/select_monster.dart`）。
int killCountOfDrops(
  List<DropEntry> drops,
  Set<int> bossMonsters, {
  Set<int>? onlyMonsters,
}) {
  final byMonster = <int, Set<int>>{};
  for (final d in drops) {
    final raw = d.raw;
    if (raw is! Map) continue;
    final id = asInt(raw['monsterId'], orElse: 0);
    if (id <= 0 || bossMonsters.contains(id)) continue;
    if (onlyMonsters != null && !onlyMonsters.contains(id)) continue;
    final idx = asInt(raw['index'], orElse: 0);
    byMonster.putIfAbsent(id, () => <int>{}).add(idx);
  }
  var n = 0;
  for (final s in byMonster.values) {
    n += s.length;
  }
  return n;
}

/// 领**一组**掉落（同一拨怪掉的那些）。返回领到的件数。
///
/// `index` 用的是**条目自己的 `dropIndex`**（回包里的数组下标），不是组内位置 ——
/// 服务端靠它定位到具体那一件。
Future<int> claimDropGroup(
  RequestFn request,
  List<DropEntry> group, {
  required int serverRnd,
  required int myRand,
  required double Function() rand01,
  bool Function(Object? raw)? claimable,
}) async {
  final xor = serverRnd ^ myRand;
  var claimed = 0;
  for (final d in group) {
    if (claimable != null && !claimable(d.raw)) continue;
    final r = (rand01() * 10000).ceil();
    await request('scene.copyHandler.syncDropInfo', <String, Object?>{
      'index': (d.dropIndex + r) ^ xor,
      'key': r ^ myRand,
    });
    claimed++;
  }
  return claimed;
}

/// 把掉落清单按**「一拨」**分组。
///
/// 回包里每条带的 `index` = **这只怪第几次死**（0 起；与 `Dungeon.monsterNum` 对得上：
/// `14 施雨台` 三个怪 `50214/50314/50414` 的 `index` 各是 `0..2 / 0..17 / 0..14`，
/// 正好等于它的 `monsterNum = 3;18;15`）。
/// 同一拨怪会被同一波 AOE 一起打死 → 它们的 `index` 相同、死亡时间接近，
/// 所以**按 `index` 分组**：一组 = 一拨怪掉的东西（灵魂+经验+宠物经验+道具）。
///
/// 组按 `index` 升序（= 击杀先后）；组内保持回包原顺序。
List<List<DropEntry>> groupDrops(List<DropEntry> drops) {
  final byKill = <int, List<DropEntry>>{};
  for (final d in drops) {
    final raw = d.raw;
    final k = (raw is Map && raw['index'] is num) ? (raw['index'] as num).toInt() : 0;
    byKill.putIfAbsent(k, () => <DropEntry>[]).add(d);
  }
  final keys = byKill.keys.toList()..sort();
  return <List<DropEntry>>[for (final k in keys) byKill[k]!];
}

/// 第 [i] 拨（共 [n] 拨）落在整段战斗时长的**百分之几**：各拨均匀铺开，
/// 末拨约在 90%（留 10% 收尾 —— 走门/结算）。
double waveAtPct(int i, int n) => waveAtPctIn(i, n, 0, _kLastWavePct);

/// 同上，但铺在自定义区间 `[fromPct, toPct]` 里。
///
/// 用途：**混合房**（同一张图既有小怪又有 boss）要把小怪拨和 boss 拨分成两段
/// —— 小怪拨铺 `[0, 1-share]`、boss 拨铺 `[1-share, 1]`，段内各自均匀铺开。
double waveAtPctIn(int i, int n, double fromPct, double toPct) {
  if (n <= 0) return toPct;
  return fromPct + (i + 1) / n * (toPct - fromPct);
}

/// 末拨默认落点（留 10% 给走门 / 结算）。
const double _kLastWavePct = 90;

/// 这一拨掉落算不算 **boss 拨**：只要拨里有**一件**来自 boss 怪就算。
///
/// 依据是回包自带的 `drops[].monsterId`（客户端 `CreateBattleServerCmd.randMonster`
/// 也在读这个字段）。同一拨怪被同一波 AOE 一起打死，所以「拨里有 boss」≈
/// 「这一拨是 boss 带着小怪一起死」。
///
/// 认不出（老数据、或测试没填 `monsterId`）→ 不算 boss，全铺在前半段 ——
/// 宁可当小怪，也不要把整个关的时间算成 boss 段。
bool isBossWave(List<DropEntry> wave, Set<int> bossMonsters) {
  if (bossMonsters.isEmpty) return false;
  for (final d in wave) {
    final raw = d.raw;
    if (raw is! Map) continue;
    final id = asInt(raw['monsterId'], orElse: 0);
    if (id > 0 && bossMonsters.contains(id)) return true;
  }
  return false;
}

/// 按「小怪段 / boss 段」把各拨的落点算出来（**纯函数**，好测）。
///
/// * [bossShare] = boss 段占整关时长的比例（0..1）。
/// * 返回 **null** = 不切分（调用方回退到 [waveAtPct] 的老铺法）。三种情况：
///   1. `bossShare` 不在 (0,1) 内（没设或极值）；
///   2. 全是 boss 拨或全是小怪拨 —— 纯房切了也是 0/100，没意义
///      （这也是 UI 只对混合房显示占比设置的原因）；
///   3. 拨数为 0。
List<double>? wavePctsWithBossSplit(
  List<bool> bossWave,
  double bossShare, {
  double endPct = _kLastWavePct,
}) {
  if (bossWave.isEmpty) return null;
  if (!(bossShare > 0) || !(bossShare < 1)) return null;
  final anyBoss = bossWave.any((b) => b);
  final anyMob = bossWave.any((b) => !b);
  if (!anyBoss || !anyMob) return null;

  final boundary = endPct * (1 - bossShare);
  final mobIdx = <int>[];
  final bossIdx = <int>[];
  for (var i = 0; i < bossWave.length; i++) {
    (bossWave[i] ? bossIdx : mobIdx).add(i);
  }
  final out = List<double>.filled(bossWave.length, 0);
  for (var k = 0; k < mobIdx.length; k++) {
    out[mobIdx[k]] = waveAtPctIn(k, mobIdx.length, 0, boundary);
  }
  for (var k = 0; k < bossIdx.length; k++) {
    out[bossIdx[k]] = waveAtPctIn(k, bossIdx.length, boundary, endPct);
  }
  return out;
}

/// 普通/精英：逐件 `syncDropInfo`（= 把整份清单当**一拨**一次领完）。返回领取件数。
///
/// [claimable] 返回 false 的条目**跳过不领**（如地图内临时道具，见 [isMapTempDrop]）；
/// 传 null = 全都领。
Future<int> claimDropsSync(
  RequestFn request,
  Object? created, {
  required int serverRnd,
  required int myRand,
  required double Function() rand01,
  bool Function(Object? raw)? claimable,
}) =>
    claimDropGroup(
      request,
      dropListOf(created),
      serverRnd: serverRnd,
      myRand: myRand,
      rand01: rand01,
      claimable: claimable,
    );

/// 噩梦：取共享宝箱 → 逐件 `getDungeonTreasureReward {i}`。
/// 返回**是否有奖励**（`hasReward`，非空才翻牌，`MissonCompleteCmd.as:402-410`）。
///
/// **不过滤地图内临时道具**：共享宝箱（`DungeonTreasureShare`）**百分百不出** `propType==1014`
/// 的回血/回蓝补给（只会出宝箱池里的正货），所以这条链不需要 `claimable`。
///
/// [onClaim]：**每领完一件**回调一次 `(已领件数, 本箱总件数)` —— 宝箱一次给整箱，逐件领完
/// 才到手（官方 `SyncTeamThreeDropCmd.as:43` 就是一件一包），进度行要按件推进；
/// 空箱（`drop[]` 为空）一次都不回调。
Future<bool> claimDropsTreasure(
  RequestFn request, {
  void Function(List<DropEntry> drops)? onDrop,
  void Function(int sent, int total)? onClaim,
}) async {
  final td = await request(
    'scene.copyHandler.getDungeonTreasureDrop',
    const <String, Object?>{},
  );
  final drops = dropListOf(td, key: 'drop');
  onDrop?.call(drops);
  var sent = 0;
  for (final d in drops) {
    await request(
      'scene.copyHandler.getDungeonTreasureReward',
      <String, Object?>{'i': d.dropIndex},
    );
    sent++;
    onClaim?.call(sent, drops.length);
  }
  return drops.isNotEmpty;
}
