/// 「联盟药园」的纯数据模型与判定（无 IO、无 Flutter）。
///
/// 官方依据（反编译源码 `modules/garden/` + 配置表 `Garden` / `GardenLand` /
/// `GardenPlant`，2026-10-27 挖通）：
///
/// * **4 块地**：`Garden.landMaxNum = 4`、`GardenSoilView.as:33`（`total = 4`）；
///   默认开 1 块（`Garden.landFreeNum = 1`），第 2~4 块要**联盟等级 + 个人贡献**
///   （`GardenLand.unionLev = 2/4/6/8`、`consume_count = 90/180/360`）。
/// * **地块记录** `SoilVo`：`{plantId, createTime, finishTime, needTime, pickNum,
///   fertilizeNum, wateringNum, waterUser}`，`info.garden.soil` 的键是**地块号字符串**
///   （`GardenOwnVo.buildFromObject:33-42`）。
/// * **状态判据**（`Soil.as:127-148`）：`isPick` = 到点且 `pickNum == 0`；
///   `isRemove` = 到点看 `pickNum > 0`；`noRipeNum = fruiCount - fertilizeNum - 1`
///   （这块地还能被「浇琼浆」收几次）。
/// * **自己的药园没有浇水**：官方右键菜单按归属分支 —— 自己的地只有
///   收获 / 浇琼浆 / 铲除，浇水是盟友给你的地做的（`GardenSoilView.setMenuBtn:229-244`）。
///   「等盟友浇满琼浆」这条策略就是从这里来的。
///
/// 服务端只认**表键**：`sow` 的 `plantId` 是 `GardenPlant` 表键（如 `180000001`），
/// 不是行内 `id`（`90000001`）—— `GardenBagMediator:26-39` 直接把表 VO 的 `id` 塞进
/// body，而 `GardenPlantVo.id` 来自表键。
library;

import '../core/util.dart';

/// 固定 4 块地（`Garden.landMaxNum = 4`；`GardenSoilView.as:33`）。
const int kGardenSlots = 4;

/// 后台「回头看盟友有没有动作」的间隔（用户 2026-10-27 拍板：**内置 10 分钟、不做成配置**）。
///
/// 两种情况都用它，每 10 分钟发一次 `getGardenInfo`（官方打开面板就发的只读路由）：
/// * **地块已成熟、但盟友还没把琼浆浇满** —— 回来看 `fertilizeNum` 有没有涨；
/// * **地块还在长** —— 盟友浇仙露会把成熟时间提前（每人每天 5 次、每次 −2 小时，
///   可对同一块地连浇，极端情况刚种下就熟），所以不能按当前 `finishTime` 一觉睡到点，
///   否则会空出「被提前的那几个小时」。
const int kGardenRecheckMinutes = 10;

/// 官方路由（`modules/garden/model/GardenProxy.as`）。
const String kGardenInfoRoute = 'scene.gardenHandler.getGardenInfo';
const String kGardenSowRoute = 'scene.gardenHandler.sow';
const String kGardenPickRoute = 'scene.gardenHandler.pick';
const String kGardenUprootRoute = 'scene.gardenHandler.uproot';
const String kGardenPulpRoute = 'scene.gardenHandler.fertilization';

/// 参数 `pulp`（存在 `params.garden` 里，与四个坑位同一份配置）：用琼浆收干净。
///
/// 关（默认）：成熟后**不动**，等盟友把琼浆浇满（`fertilizeNum` 涨到 `fruiCount-1`）
/// 才收保底、铲除、重种 —— 每 [`kGardenRecheckMinutes`] 分钟回头看一次。
/// 开：不等盟友，成熟后自己把琼浆浇满（消耗琼浆道具）→ 收保底 → 铲除 → 重种。
/// 道具不够时**停在原地不铲**（用户 2026-10-27 拍板：卡着不动不吃亏）。
const String kGardenPulpParam = 'pulp';

/// 参数 `onlyHarvest`（存在 `params.garden` 里，与四个坑位、琼浆开关同一份配置）：
/// 仅收菜、不重种。
///
/// 默认开（true）：药园只收菜，后台自动化不可用 —— 后台循环的要义就是
/// 「收、铲、**重种**」（见 [runGarden]），不重种就没有意义跑后台循环，所以开启时
/// 后台开关置灰。手动「种植」按钮不受此开关影响（仅限制自动 / 方案执行里的重种）。
/// 关：后台循环可以开启，成熟后收、铲、重种。
const String kGardenOnlyHarvestParam = 'onlyHarvest';

/// `GardenPlant` 表的一行（作物配置）。
class GardenPlantRow {
  const GardenPlantRow({
    required this.key,
    required this.rowId,
    required this.name,
    required this.seedPropId,
    required this.fruiCount,
    required this.fertilizePropId,
    required this.fertilizePropNum,
    required this.order,
  });

  /// `GardenPlant` 表键 —— **服务端认这个**（`sow.plantId`）。
  final int key;

  /// 行内 `id`（如 `90000001`），仅留作对照。
  final int rowId;

  final String name;

  /// 种子道具 id（背包里数它够不够种）。
  final int seedPropId;

  /// 这块地产出的果实总数（= 保底 1 + 琼浆 `fruiCount-1` 次）。
  final int fruiCount;

  /// 浇一次琼浆消耗的道具 id / 个数。
  final int fertilizePropId;
  final int fertilizePropNum;

  final int order;

  /// 最多能被浇几次琼浆（= `fruiCount - 1`，`Soil.noRipeNum` 的上限）。
  int get maxPulpTimes => fruiCount > 0 ? fruiCount - 1 : 0;
}

/// 一块地的作物记录（`info.garden.soil[pos]`）。
class GardenSoil {
  const GardenSoil({
    required this.pos,
    required this.plantId,
    required this.createTime,
    required this.finishTime,
    required this.needTime,
    required this.pickNum,
    required this.fertilizeNum,
    required this.wateringNum,
  });

  /// 地块号（0~3）。
  final int pos;

  /// 作物 = `GardenPlant` 表键。
  final int plantId;

  final int createTime;

  /// 成熟时刻（毫秒时间戳；`remainTime = finishTime - serverTime`）。
  final int finishTime;

  /// 总生长时长（毫秒）。
  final int needTime;

  /// 保底收获次数：0 = 还没收，>0 = 已收（`Soil.isPick` / `isRemove`）。
  final int pickNum;

  /// 已被浇琼浆的次数（盟友浇的算在内）。
  final int fertilizeNum;

  /// 已被浇仙露的次数（盟友浇的，只影响成长时长）。
  final int wateringNum;

  /// 还有作物（`plantId > 0`）。
  bool get hasPlant => plantId > 0;

  /// 到点没到（成长中）。
  bool growing(int nowMs) => hasPlant && finishTime > nowMs;

  /// 到点了（可以收 / 可以被浇琼浆）。
  bool mature(int nowMs) => hasPlant && finishTime <= nowMs;

  /// 保底已收。
  bool get picked => pickNum > 0;

  /// 剩余分钟（不足 1 分钟按 1 分钟；已到点 / 空位 = 0）。
  ///
  /// 与灵宠采集同一口径：**四舍五入到最近分钟**，抹掉服务端时间差几秒造成的
  /// 「3 小时显示 181 分钟」那种毛刺。
  int remainMinutes(int nowMs) {
    if (!growing(nowMs)) return 0;
    final m = ((finishTime - nowMs) / 60000).round();
    return m <= 0 ? 1 : m;
  }
}

/// 一座药园（`info.garden` / `getGardenInfo` 回包的 `garden` 节点）。
class GardenState {
  const GardenState({
    required this.uid,
    required this.soilCnt,
    required this.serverTime,
    required this.soils,
  });

  /// 药园主人 uid（每个动作的 `targetId` 带它）。
  final int uid;

  /// 已开垦的地块数（0~4）。
  final int soilCnt;

  /// 回包里的服务器时间（毫秒）。
  final int serverTime;

  /// 4 个地块（下标 = 地块号；null = 空地）。
  final List<GardenSoil?> soils;

  /// 已开垦的块数（夹在 0..4）。
  int get opened => soilCnt < 0 ? 0 : (soilCnt > kGardenSlots ? kGardenSlots : soilCnt);

  GardenSoil? at(int pos) =>
      pos >= 0 && pos < soils.length ? soils[pos] : null;

  /// 第 [pos] 块是否已开垦。
  bool isOpened(int pos) => pos >= 0 && pos < opened;

  /// 还长着的块（按地块号顺序）。
  List<GardenSoil> get growingSoils =>
      <GardenSoil>[for (final s in soils) if (s != null && s.hasPlant) s];
}

/// `GardenPlant` 表 → 作物清单（按 `order` 升序，与官方背包页一致）。
List<GardenPlantRow> gardenPlants(Object? table) {
  if (table is! Map) return const <GardenPlantRow>[];
  final out = <GardenPlantRow>[];
  for (final e in table.entries) {
    final row = e.value;
    if (row is! Map) continue;
    final key = int.tryParse('${e.key}');
    if (key == null || key <= 0) continue;
    out.add(
      GardenPlantRow(
        key: key,
        rowId: asInt(row['id']),
        name: '${row['name'] ?? ''}',
        seedPropId: asInt(row['seedPropId']),
        fruiCount: asInt(row['fruiCount']),
        fertilizePropId: asInt(row['fertilizePropId']),
        fertilizePropNum: asInt(row['fertilizePropNum']),
        order: asInt(row['order']),
      ),
    );
  }
  out.sort((a, b) => a.order.compareTo(b.order));
  return out;
}

/// 按表键找作物。
GardenPlantRow? gardenPlantOf(List<GardenPlantRow> plants, int key) {
  for (final p in plants) {
    if (p.key == key) return p;
  }
  return null;
}

/// `info.garden` / `getGardenInfo` 回包 → [GardenState]。
///
/// [source] 可以是整份 `info`（里面有 `garden`），也可以是 `garden` 节点本身
/// （有 `soil` / `soilCnt`）。读不到 → null（**不猜**）。
GardenState? gardenStateOf(Object? source) {
  if (source is! Map) return null;
  final raw = source.containsKey('garden') ? source['garden'] : source;
  if (raw is! Map) return null;
  if (!raw.containsKey('soilCnt') && !raw.containsKey('soil')) return null;
  final soilMap = raw['soil'];
  final soils = <GardenSoil?>[];
  for (var pos = 0; pos < kGardenSlots; pos++) {
    final v = soilMap is Map ? soilMap['$pos'] ?? soilMap[pos] : null;
    if (v is! Map) {
      soils.add(null);
      continue;
    }
    final plantId = asInt(v['plantId']);
    if (plantId <= 0) {
      soils.add(null);
      continue;
    }
    soils.add(
      GardenSoil(
        pos: pos,
        plantId: plantId,
        createTime: asInt(v['createTime']),
        finishTime: asInt(v['finishTime']),
        needTime: asInt(v['needTime']),
        pickNum: asInt(v['pickNum']),
        fertilizeNum: asInt(v['fertilizeNum']),
        wateringNum: asInt(v['wateringNum']),
      ),
    );
  }
  return GardenState(
    uid: asInt(raw['uid']),
    soilCnt: asInt(raw['soilCnt']),
    serverTime: asInt(raw['serverTime']),
    soils: soils,
  );
}

/// 把回包里的 `garden` 并进本地那一份（**整块换，不按位拼**）。
///
/// 官方 `GardenProxy.updateSoil` 每次都用回包重建 `GardenOwnVo`
/// （`GardenProxy.as:263-268` → `buildFromObject` 对该字段整体赋值），
/// 服务端下发的就是这座药园的**全量现状** —— 包括铲掉之后少了的位。
/// 所以这里照做：`soil` 给了就换掉，没给（只带 `serverTime` 之类）就只并标量。
Map<String, Object?> gardenApplyGarden(Object? current, Object? incoming) {
  final out = <String, Object?>{
    if (current is Map)
      for (final e in current.entries) '${e.key}': e.value,
  };
  if (incoming is! Map) return out;
  for (final e in incoming.entries) {
    final k = '${e.key}';
    final v = e.value;
    if (k == 'soil') {
      if (v is Map || v is List) {
        out[k] = v;
      } else if (v == null) {
        out[k] = <String, Object?>{};
      }
      continue;
    }
    out[k] = v;
  }
  return out;
}

/// 把某个地块从 `garden.soil` 里清掉（**铲除成功后客户端本地会做的事**）。
///
/// 官方 `uprootBack` 除了并回包，还发 `REMOVE_PLANT` 让界面把这块地清空
/// （`GardenProxy.as:90-94` → `GardenSoilView.removeData` → `Soil.removeData`），
/// 所以「铲掉了」这件事在客户端本地是**明确成立**的，不依赖回包有没有带上新 `soil`。
/// 回包已经把这位移掉时这里什么也不做。
Object? gardenRemoveSoil(Object? garden, int pos) {
  if (garden is! Map) return garden;
  final soil = garden['soil'];
  if (soil is! Map) return garden;
  final key = soil.containsKey('$pos') ? '$pos' : pos;
  if (!soil.containsKey(key)) return garden;
  final out = <String, Object?>{};
  for (final e in soil.entries) {
    if ('${e.key}' == '$pos') continue;
    out['${e.key}'] = e.value;
  }
  return <String, Object?>{
    for (final e in garden.entries) '${e.key}': e.value,
    'soil': out,
  };
}

/// 一块地的当前状态（编辑器 / 规则 / 任务共用同一份判据）。
enum GardenSoilState {
  /// 没开垦（`pos >= soilCnt`）—— 本工具不碰（开垦要花个人贡献 / 点券）。
  unopened,

  /// 已开垦、没有作物。
  empty,

  /// 成长中。
  growing,

  /// 成熟了，但琼浆还没浇满（等盟友 / 等自己用琼浆浇）。
  waitingPulp,

  /// 成熟且琼浆已满 —— 保底可以收了，收完铲掉重种。
  readyPick,

  /// 保底已收，只差铲除（正常流程不会停在这一步，是「上一趟铲除失败」的残留）。
  picked,
}

/// 第 [pos] 块地的状态。
///
/// [plants] 没给（配置表没加载）时按「琼浆已满」处理 —— 不猜还能浇几次，
/// 到点就按可收走（宁可少浇琼浆，也不拦住收获）。
GardenSoilState gardenSlotState(
  GardenState state,
  int pos,
  int nowMs, {
  List<GardenPlantRow> plants = const <GardenPlantRow>[],
}) {
  if (!state.isOpened(pos)) return GardenSoilState.unopened;
  final soil = state.at(pos);
  if (soil == null || !soil.hasPlant) return GardenSoilState.empty;
  if (soil.growing(nowMs)) return GardenSoilState.growing;
  if (soil.picked) return GardenSoilState.picked;
  return gardenPulpRemain(state, pos, plants) > 0
      ? GardenSoilState.waitingPulp
      : GardenSoilState.readyPick;
}

/// 这块地还能被浇几次琼浆（`fruiCount - 1 - fertilizeNum`，夹到 >= 0）。
int gardenPulpRemain(
  GardenState state,
  int pos,
  List<GardenPlantRow> plants,
) {
  final soil = state.at(pos);
  if (soil == null) return 0;
  final plant = gardenPlantOf(plants, soil.plantId);
  if (plant == null) return 0;
  final left = plant.maxPulpTimes - soil.fertilizeNum;
  return left > 0 ? left : 0;
}

/// 一个坑位的配置（`params.garden.rows[]`：`{pos, plantId}`）。
class GardenSlotConfig {
  const GardenSlotConfig({required this.pos, required this.plantId});

  final int pos;

  /// `GardenPlant` 表键；0 = 这个坑不种。
  final int plantId;

  bool get isTouched => plantId > 0;

  Map<String, Object?> toJson() => <String, Object?>{
    'pos': pos,
    'plantId': plantId,
  };
}

/// `params.garden`（`{'rows': [...]}`）→ 固定 4 行配置（缺的补空）。
///
/// 旧配置没有 `pos` 时按数组下标补齐（与灵宠采集同一口径，不用迁移）。
List<GardenSlotConfig> gardenConfigOf(Object? config) {
  final rows = <GardenSlotConfig>[
    for (var i = 0; i < kGardenSlots; i++)
      GardenSlotConfig(pos: i, plantId: 0),
  ];
  final list = config is Map ? config['rows'] : null;
  if (list is! List) return rows;
  for (var i = 0; i < list.length; i++) {
    final r = list[i];
    if (r is! Map) continue;
    final pos = asInt(r['pos'], orElse: i);
    if (pos < 0 || pos >= kGardenSlots) continue;
    rows[pos] = GardenSlotConfig(pos: pos, plantId: asInt(r['plantId']));
  }
  return rows;
}

/// 只保留配了的行，并编码回方案参数（编辑器保存用）。
Map<String, Object?> gardenConfigJson(List<GardenSlotConfig> rows) =>
    <String, Object?>{
      'rows': <Object?>[
        for (final r in rows)
          if (r.isTouched) r.toJson(),
      ],
    };

/// 参数 `pulp` 的读取口径（缺省 = 关 = 等盟友）。
bool gardenPulpFirstOf(Object? gardenConfig) {
  final m = gardenConfig is Map ? gardenConfig[kGardenPulpParam] : null;
  return asBool(m);
}

/// 参数 `onlyHarvest` 的读取口径。
///
/// [fallback] = 配置里**没写这个键**时的口径：
/// * 任务 / 规则用 `false`（老方案保持原来的「收、铲、重种」全循环，不被静默改行为）；
/// * 编辑器开一份新配置用 `true`（仅收菜默认开，见参数 def 的 `kGardenOnlyHarvestParam: true`）。
bool gardenOnlyHarvestOf(Object? gardenConfig, {bool fallback = false}) {
  final m = gardenConfig is Map ? gardenConfig[kGardenOnlyHarvestParam] : null;
  return m == null ? fallback : asBool(m);
}

/// 背包里这种作物的种子还有几颗（按**真实道具 id** 查，见 [gardenSeedItemIdOf]；
/// 拿不到背包 → null = 判不了）。
int? gardenSeedCountOf(
  int? Function(String itemId)? bagCount,
  GardenPlantRow plant, {
  Object? propTable,
}) {
  if (bagCount == null || plant.seedPropId <= 0) return null;
  return bagCount(gardenSeedItemIdOf(plant, propTable));
}

/// 药园**琼浆**的真实道具 id —— 官方客户端**硬编码**的常量
/// （`ItemIdConst.as:34` `GARDEN_ITEM:int = 101026003`；浇琼浆按钮的剩余数量
/// 也是按它查的，`GardenSoilView.as:322`）。`GardenPlant.fertilizePropId`
/// （50512979）是**废弃 id** —— 真服 Prop 表里根本没有这一行。
const String kGardenPulpItemId = '101026003';

/// 这种作物的**真实种子道具 id**（背包按它数、商店卖的就是它）。
///
/// 表里 `GardenPlant.seedPropId`（50516521 段）同样是**废弃 id** —— 真服 Prop
/// 表里不存在（2026-10-27 莎莎号实测：买过「经验瑶草种子」×2，进档回包
/// `bag.item` 里是 `101033001`，按表 id 查 = 0）。真种子 = **`101033000 + order`**
/// （19 种作物 19/19 全对上，含「1级宝石盒 → 宝石树种子」这种名字对不上号的）。
///
/// [propTable] 给 Prop 表时**先验存在**（查得到才用；段位对不上再按
/// 「<作物名>种子」找一遍名字）；都落空退回表里的 `seedPropId`（老口径，宁缺勿错）。
String gardenSeedItemIdOf(GardenPlantRow plant, Object? propTable) {
  if (propTable is Map) {
    final byOrder = '${101033000 + plant.order}';
    if (propTable.containsKey(byOrder)) return byOrder;
    for (final e in propTable.entries) {
      final v = e.value;
      if (v is Map && v['name'] == '${plant.name}种子') return '${e.key}';
    }
  }
  return '${plant.seedPropId}';
}

/// 配置校验（任务参数「点确定」时用；返回 null = 通过）。
///
/// 只报**人能看懂**的话：作物不在表里 / 背包一颗种子都没有 / 同一个坑位填了两个。
/// 背包会变，所以「种子够不够」只在这里提示一次，运行时不因此判死（会跳过并告警）。
String? gardenConfigError({
  required List<GardenSlotConfig> rows,
  required List<GardenPlantRow> plants,
  required int? Function(GardenPlantRow plant) seedCount,
}) {
  if (!rows.any((r) => r.isTouched)) return '至少给一块地选个种子';
  for (var i = 0; i < rows.length; i++) {
    final row = rows[i];
    if (!row.isTouched) continue;
    final plant = gardenPlantOf(plants, row.plantId);
    if (plant == null) return '第 ${i + 1} 块地的作物已失效';
    final count = seedCount(plant);
    if (count != null && count <= 0) {
      return '「${plant.name}」的种子一个都没有';
    }
  }
  return null;
}
