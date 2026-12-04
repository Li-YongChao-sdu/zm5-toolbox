import '../domain/garden.dart';
import '../domain/mirror.dart' show successBodyOf;
import '../domain/spend_decl.dart' show SpendSpec;
import 'bag_warehouse_helper.dart';
import 'task.dart';

/// 「联盟药园」—— 只动**自己**那座药园的四块地，不碰盟友的药园。
///
/// 官方机制（反编译源码 `modules/garden/`，2026-10-27）：
/// * 药园只能从联盟面板进入（`UnionInfoMediator.as:110` 的 `btn_garden`），
///   所以它就是「联盟药园」；**默认开 1 块地**（`Garden.landFreeNum = 1`）。
/// * 读 `scene.gardenHandler.getGardenInfo {}`（`GardenProxy.getInfo:44-47`）
///   → `{garden:{uid, soilCnt, serverTime, soil:{pos → SoilVo}}}`。
/// * 种 `sow {plantId, soilIndex, type:0}`、收 `pick` / 铲 `uproot` /
///   浇琼浆 `fertilization`，后三条同一个 body
///   `{plantId, soilIndex, ticket:0, targetId:我的uid}`。
/// * 自己的地**没有浇水**（`GardenSoilView.setMenuBtn:229-244` 按归属分支），
///   那 5 次仙露是盟友给你浇的；盟友也能浇琼浆 —— 这就是「等盟友」策略的来源。
///
/// 用户口径（2026-10-27）：
/// * 一块地成熟后**先把琼浆收干净**，再收保底，再铲，再种 ——
///   顺序固定成「浇满 → 收 → 铲 → 种」，因为「收过保底之后盟友还能不能浇琼浆」
///   没有真服证据，把 `pick` 放最后两种情况都不会踩到它。
/// * 收干净有两条路，由一个开关选：**等盟友浇满**（默认，每 10 分钟回来看一眼）
///   或 **自己用琼浆浇满**（花琼浆道具）。
/// * 自己浇时**道具不够就停在原地、不铲**（卡着不动不吃亏），只提示。
/// * 不开垦（要花个人贡献 / 点券）、不点券催熟、不碰盟友药园。
const List<String> gardenRoutes = <String>[
  kGardenInfoRoute,
  kGardenSowRoute,
  kGardenPickRoute,
  kGardenUprootRoute,
  kGardenPulpRoute,
];

class GardenTask implements Task {
  const GardenTask();

  @override
  TaskInfo get info => const TaskInfo(
    type: 'garden',
    title: '联盟药园',
    description: '',
    group: '每日',
    sub: '社交',
    routes: gardenRoutes,
    // 收获的果实由服务端回包决定，事前算不出来。
    bagRewards: BagRewards.deferred(),
    // 浇琼浆要花道具（数量取决于地块/成熟度，只能运行时算）→ 任务内取料。
    spends: SpendSpec.runtime(),
    params: <TaskParam>[],
    paramsFor: gardenParams,
    functionOpenName: 'union',
    statusCopy: TaskStatusCopy(
      ready: '可收可种',
      done: '今日已收完',
      blocked: '没有可种的种子',
    ),
    // 等待型：收完铲完还能再种一轮，所以进后台循环（停不停由 isFinished 说）。
    background: TaskBackgroundMode.cycle,
    // 默认关：药园默认「仅收菜」模式（后台循环会重种，与仅收菜冲突），
    // 用户关掉仅收菜后才能开后台（见 `GardenEditor` 的双向互斥）。
    backgroundDefault: false,
    isFinished: gardenFinished,
  );

  @override
  Future<TaskResult> run(TaskContext ctx) => runGarden(ctx);
}

/// 药园**永远没做完**（和灵宠采集一样是循环型）：收完还能再种，种子用完才算真的停 ——
/// 那种情况任务会返回失败让条目暂停标红。所以这里恒 `false`，
/// 由规则的 `nextCheckAt` 决定「什么时候再来看一眼」。
bool? gardenFinished(DailyContext ctx, Map<String, Object?> params) => false;

/// 配置：四个坑位各配一种种子 + 一个「用琼浆收干净」开关。
List<TaskParam> gardenParams(DailyContext ctx) {
  return <TaskParam>[
    TaskParam(
      key: 'garden',
      label: '药园方案',
      kind: TaskParamKind.custom,
      editor: 'garden',
      def: <String, Object?>{
        'rows': <Object?>[],
        kGardenPulpParam: false,
        kGardenOnlyHarvestParam: true,
      },
      validator: (values) => gardenParamError(values, ctx),
    ),
  ];
}

/// 参数弹窗点「确定」时的校验（读当前存档算：作物表 / 背包种子）。
String? gardenParamError(Map<String, Object?> values, DailyContext ctx) {
  final config = values['garden'];
  final plants = gardenPlants(ctx.tables?.call('GardenPlant'));
  return gardenConfigError(
    rows: gardenConfigOf(config),
    plants: plants,
    // 种子按真实道具 id 查背包（表里的 505 段 id 是废弃的，校验也会误报「一个都没有」）。
    seedCount: (plant) => gardenSeedCountOf(
      ctx.bagCount,
      plant,
      propTable: ctx.tables?.call('Prop'),
    ),
  );
}

/// 执行入口（导出给单测）。
Future<TaskResult> runGarden(TaskContext ctx) async {
  final config = ctx.params['garden'];
  final rows = gardenConfigOf(config);
  final pulpFirst = gardenPulpFirstOf(config);
  final onlyHarvest = gardenOnlyHarvestOf(config);
  final plants = gardenPlants(ctx.tables?.call('GardenPlant'));

  // 一眼看出这一趟按什么策略跑（用户 2026-10-28：勾了琼浆浇灌还被判「等盟友」，
  // 得能从日志确认参数到底有没有传下来）。
  final pulpBag = ctx.bagCount?.call(kGardenPulpItemId);
  ctx.log.debug(
    'task',
    '药园：琼浆浇灌=${pulpFirst ? '开' : '关'}、仅收菜=${onlyHarvest ? '开' : '关'}、'
    '背包琼浆=${pulpBag ?? '未知'}、配了 ${rows.where((r) => r.isTouched).length} 块种子',
  );

  final daily = ctx.daily;
  final fallbackNow =
      daily?.serverTime.millisecondsSinceEpoch ??
      DateTime.now().millisecondsSinceEpoch;

  // ① 读一次（官方打开面板时发的同一条只读路由）。
  final readResp = await call(ctx, kGardenInfoRoute, <String, Object?>{});
  final readBody = successBodyOf(readResp);
  var garden = readBody?['garden'];
  if (garden is! Map) {
    return TaskResult.fail(
      '药园数据没读到：${serverError(readResp) ?? '无有效回包'}',
    );
  }
  final first = gardenStateOf(garden);
  if (first == null) return TaskResult.fail('药园数据不完整');
  if (first.opened <= 0) return TaskResult.fail('药园没有已开垦的地块');
  var st = first;
  // 用回包里的服务器时间算「到点没」，退而用会话时间。
  final nowMs = st.serverTime > 0 ? st.serverTime : fallbackNow;

  var picked = 0;
  var uprooted = 0;
  var sowed = 0;
  var pulped = 0;
  var waiting = 0;
  var pulpShort = 0;
  var noSeed = 0;
  var growing = 0;
  int? earliest;

  /// 把回包里的 `garden` 并进本地那一份（官方也这么吃回包）。
  void applyReply(Object? resp) {
    final b = successBodyOf(resp);
    final g = b?['garden'];
    if (g is! Map) return;
    garden = gardenApplyGarden(garden, g);
    final next = gardenStateOf(garden);
    if (next != null) st = next;
  }

  /// 三个地块动作共用的 body（官方 `removeCdParam` + `targetId`）。
  Map<String, Object?> soilBody(int pos, int plantId) => <String, Object?>{
    'plantId': plantId,
    'soilIndex': pos,
    'ticket': 0,
    'targetId': st.uid,
  };

  /// 把这块地的琼浆浇满；返回 false = **没浇满，不许往下走**（等盟友 / 道具不够）。
  Future<bool> ensurePulp(int pos) async {
    var remain = gardenPulpRemain(st, pos, plants);
    if (remain <= 0) return true;
    if (!pulpFirst) {
      // 默认策略：等地。后台每 `kGardenRecheckMinutes` 分钟回来看一眼。
      waiting++;
      return false;
    }
    final soil = st.at(pos);
    final plant = soil == null ? null : gardenPlantOf(plants, soil.plantId);
    // 作物配置都没加载 → 不猜还能浇几次，按「收干净了」处理（宁可少浇也不空转）。
    if (plant == null || plant.fertilizePropNum <= 0) return true;
    // 琼浆按官方硬编码的真实道具 id 查（表里的 fertilizePropId 是废弃 id）。
    // 背包-仓库算法：琼浆在仓库就先取出来（用户 2026-11-08：材料与消耗品同一套）。
    // 数量判不了（没有背包回调）→ 不拦：发一条让服务端说了算，别干等。
    await ctx.ensureInBag(kGardenPulpItemId, remain * plant.fertilizePropNum);
    var bag = ctx.bagCount?.call(kGardenPulpItemId);
    var last = remain;
    while (remain > 0 && (bag == null || bag >= plant.fertilizePropNum)) {
      final resp = await call(ctx, kGardenPulpRoute, soilBody(pos, soil!.plantId));
      if (successBodyOf(resp) == null) {
        ctx.log.warn(
          'task',
          '药园：第 ${pos + 1} 块浇琼浆失败：${serverError(resp) ?? '无有效回包'}',
        );
        break;
      }
      pulped++;
      applyReply(resp);
      if (bag != null) bag -= plant.fertilizePropNum;
      final next = gardenPulpRemain(st, pos, plants);
      // 回包没让次数减 = 白发了一条，别死循环。
      if (next >= last) break;
      last = next;
      remain = next;
    }
    if (remain > 0) {
      // 道具不够：**停在原地不铲**（用户 2026-10-27 拍板），只提示。
      pulpShort++;
      ctx.log.warn(
        'task',
        '药园：第 ${pos + 1} 块琼浆不够（还差 ${remain * plant.fertilizePropNum} 个），先不铲',
      );
      return false;
    }
    return true;
  }

  /// 收保底（官方 `pick`）；失败返回 false。
  Future<bool> pickOne(int pos, int plantId) async {
    final resp = await call(ctx, kGardenPickRoute, soilBody(pos, plantId));
    if (successBodyOf(resp) == null) {
      ctx.log.warn(
        'task',
        '药园：第 ${pos + 1} 块收获失败：${serverError(resp) ?? '无有效回包'}',
      );
      return false;
    }
    picked++;
    applyReply(resp);
    return true;
  }

  /// 按这个位的配置种下（没配 / 没种子就跳过）。
  Future<void> sowOne(int pos) async {
    final cfg = rows[pos];
    if (!cfg.isTouched) return;
    final plant = gardenPlantOf(plants, cfg.plantId);
    if (plant == null) {
      ctx.log.warn('task', '药园：第 ${pos + 1} 块配的作物已失效，已跳过');
      return;
    }
    final seedId = gardenSeedItemIdOf(plant, ctx.tables?.call('Prop'));
    // 背包-仓库算法：种子在仓库就先取出来（开关关时不干预）。
    await ctx.ensureInBag(seedId, 1);
    final seed = ctx.bagCount?.call(seedId);
    if (seed != null && seed <= 0) {
      noSeed++;
      ctx.log.warn('task', '药园：没有「${plant.name}」的种子，第 ${pos + 1} 块空着');
      return;
    }
    final resp = await call(ctx, kGardenSowRoute, <String, Object?>{
      'plantId': plant.key,
      'soilIndex': pos,
      'type': 0,
    });
    if (successBodyOf(resp) == null) {
      ctx.log.warn(
        'task',
        '药园：第 ${pos + 1} 块种植失败：${serverError(resp) ?? '无有效回包'}',
      );
      return;
    }
    sowed++;
    applyReply(resp);
  }

  /// 铲掉再按这个位的配置种下。
  Future<void> uprootAndSow(int pos, int plantId) async {
    final resp = await call(ctx, kGardenUprootRoute, soilBody(pos, plantId));
    if (successBodyOf(resp) == null) {
      ctx.log.warn(
        'task',
        '药园：第 ${pos + 1} 块铲除失败：${serverError(resp) ?? '无有效回包'}',
      );
      return;
    }
    uprooted++;
    applyReply(resp);
    // 官方铲除成功后由客户端把这一位清掉（`REMOVE_PLANT` → `Soil.removeData`）。
    final patched = gardenRemoveSoil(garden, pos);
    if (!identical(patched, garden)) {
      garden = patched;
      final next = gardenStateOf(garden);
      if (next != null) st = next;
    }
    if (!onlyHarvest) await sowOne(pos);
  }

  for (var pos = 0; pos < st.opened; pos++) {
    final soil = st.at(pos);
    if (soil == null) {
      // 仅收菜模式不自动重种（手动种植不受影响）。
      if (!onlyHarvest) await sowOne(pos);
      continue;
    }
    if (soil.growing(nowMs)) {
      // 成长中的地永远不碰（铲了就是浪费），只记着它什么时候到点。
      growing++;
      final m = soil.remainMinutes(nowMs);
      if (earliest == null || m < earliest) earliest = m;
      continue;
    }
    // 成熟：先把琼浆收干净（等盟友 或 自己浇）。
    if (!await ensurePulp(pos)) continue;
    // 收保底。
    if (!soil.picked && !await pickOne(pos, soil.plantId)) continue;
    // 铲掉 → 重种。
    await uprootAndSow(pos, soil.plantId);
  }

  final got = ctx.gainedSummary;
  final tail = got == null ? '' : '：$got';
  final parts = <String>[
    if (picked > 0) '收 $picked 块',
    if (uprooted > 0) '铲 $uprooted 块',
    if (sowed > 0) '种 $sowed 块',
    if (pulped > 0) '浇琼浆 $pulped 次',
  ];
  // 琼浆不够 = 那几块**故意停在原地**（用户 2026-10-27：卡着不动不吃亏），
  // 有动作也要把这件事说出来，否则用户只看到「浇了 1 次」不知道为什么没继续。
  final stuck = pulpShort > 0 ? '琼浆不够，$pulpShort 块停着没铲' : '';
  if (parts.isEmpty) {
    if (ctx.failures.isNotEmpty) {
      return TaskResult.fail('${ctx.summarize()}$tail');
    }
    if (stuck.isNotEmpty) return TaskResult.ok('$stuck$tail');
    if (waiting > 0) return TaskResult.ok('等盟友浇琼浆 $waiting 块$tail');
    if (growing > 0) return TaskResult.ok('$growing 块地在长，最早 $earliest 分钟$tail');
    if (noSeed > 0) return TaskResult.fail('没有种子：给空着的地挑一种种子$tail');
    return TaskResult.fail('没有可以种的地块$tail');
  }
  final head = parts.join('、');
  return TaskResult.ok(stuck.isEmpty ? '$head$tail' : '$head；$stuck$tail');
}
