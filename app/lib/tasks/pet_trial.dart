import '../core/util.dart';
import 'fight_preset.dart';
import 'gain_log.dart';
import 'service/fight_time.dart';
import 'task.dart';

/// 「灵宠试炼」—— 宠物爬塔（官方模块 `petTower`）。
///
/// 官方链路（2026-10-18 反编译源码 + test 号真服探针实测）：
/// * **上阵** = `scene.petHandler.savePetDungeonTeam {pets:[entityId…]}`
///   （官方 `PTLayoutMediator.as:22-30`；body 的 `pets` 就是布阵面板选中的宠物）。
/// * **开打** = `scene.petHandler.beginChallengeDungeon {petDungeonId: 本关id}`
///   （body 见 `PetTowerModule.as:99-102` 的 `param`；`PetTowerManager.as:276-292`）。
/// * **结算** = `scene.petHandler.endChallengeDugeon {win}`（`MissonCompleteCmd.as:193-201`；
///   回包带 `petDungeonSetting` = 最新本层进度）。
/// * **进下一周天** = `scene.petHandler.toNextLayer {}`
///   （`PTProxy.goNextLayer:52-62`，前置 `currLayer < CommonConfig.PetChallengeLayerMax`）。
/// * **重置本层** = `scene.petHandler.resetPetChallengeDungeon {petDungeonId: 本关id}`
///   （`PTProxy.reset:38-41`；**重置的是当前周天的关卡，不是回到第一周天** ——
///   回第一周天是另一个路由 `resetPreLayer`，我们**不用**）。
/// * **配置**：`PetChallengeLayer` 21 层（每层 `startId`~`passId` = 6 关、
///   `powerLimit`、`resetNumber` 每日免费重置次数）；`PetChallengDungeon` 126 关
///   （每关 `dailyCountMax=1`，`prevId`/`nextId` 串链）。
/// * **当前关**（官方 `PetTowerManager.currLevelVo:206-227`）：本层里「`prevId` 已通、
///   `nextId` 未通」那一关；本层 `dungeonHistory` 为空 → 第 1 关。
///   **本层全通**（官方 `canGoNextLayer:243-260`）= 本层 6 关的 `dailyCnt` 都 > 0。
///
/// **用户口径（2026-10-18）**：先上阵 → 打满本层 → 能进就进下一周天 → 继续打满 →
/// 到战力限制为止 → **最后才用免费重置**（重置当前周天，再打一轮）。重置只花
/// **免费次数**（`resetNumber − info.everyDaySetting.petDungeonResetCnt`），不花试炼石。
class PetTrialTask implements Task {
  const PetTrialTask();

  static const String routeSaveTeam = 'scene.petHandler.savePetDungeonTeam';
  static const String routeBegin = 'scene.petHandler.beginChallengeDungeon';
  static const String routeEnd = 'scene.petHandler.endChallengeDugeon';
  static const String routeNextLayer = 'scene.petHandler.toNextLayer';
  static const String routeReset = 'scene.petHandler.resetPetChallengeDungeon';

  @override
  TaskInfo get info => TaskInfo(
        type: 'pet_trial',
        title: '灵宠试炼',
        // 用户 2026-10-18：不要问号提示。
        description: '',
        group: '宠物',
        routes: petTrialRoutes,
        // 功能解锁（`FunctionOpen` 行 `petTower`：22 级 + 需通关「火舌峡谷」）。
        functionOpenName: 'petTower',
        // 奖励在 `endChallengeDugeon` 回包的 `give` 里，事前不可知 → deferred。
        bagRewards: BagRewards.deferred(),
        params: <TaskParam>[],
        paramsFor: petTrialParams,
        // 不挂「打图配置」：关卡按当前周天运行时决定，配置阶段没有单张图可判；
        // 执行细节统一走「高级 → 刷图设置」，避免两套重复配置（用户 2026-11-05）。
        // 可执行后缀（`第 N 周天 · 本层剩 M 关`）、已完成 / 不可执行文案由门槛规则（petTrial）给。
        statusCopy: TaskStatusCopy(
          done: '本层已打满',
          blocked: '需先上阵宠物',
        ),
      );

  @override
  Future<TaskResult> run(TaskContext ctx) => runPetTrial(ctx);
}

/// 这个任务会用到的路由。
const List<String> petTrialRoutes = <String>[
  PetTrialTask.routeSaveTeam,
  PetTrialTask.routeBegin,
  PetTrialTask.routeEnd,
  PetTrialTask.routeNextLayer,
  PetTrialTask.routeReset,
];

/// 「单场时长 / 时间抖动」的**默认值**（任务参数默认值与执行层缺键回退**同一处给**）。
const int kPetTrialFightSec = 18;
const int kPetTrialFightJitter = 3;

// ---------------------------------------------------------------------------
// 配置读取（**不硬编码层数 / 关卡集合**）
// ---------------------------------------------------------------------------

List<Map<Object?, Object?>> _rows(Object? table) {
  final src = switch (table) {
    Map() => table.values,
    List() => table,
    _ => const <Object?>[],
  };
  return <Map<Object?, Object?>>[
    for (final v in src)
      if (v is Map) v.cast<Object?, Object?>(),
  ];
}

/// 「最高周天数」（`Common.PetChallengeLayerMax`；官方 `PTProxy.goNextLayer:54` 拿它拦层）。
/// 读不到 → 0（调用方据此**不表态**）。
int petTrialMaxLayer(Object? Function(String)? tables) {
  final common = tables?.call('Common');
  final row = common is Map ? common['1'] : null;
  final v = row is Map ? asInt(row['PetChallengeLayerMax']) : 0;
  return v > 0 ? v : 0;
}

/// 某周天的配置行（`PetChallengeLayer[id == layerId]`）；读不到 → null。
Map<Object?, Object?>? petTrialLayerRow(
    Object? Function(String)? tables, int layerId) {
  for (final r in _rows(tables?.call('PetChallengeLayer'))) {
    if (asInt(r['id']) == layerId) return r;
  }
  return null;
}

/// 某周天的**全部关卡**（`PetChallengDungeon` 里 `layerId` 相同的那 6 关，按 id 升序）。
List<Map<Object?, Object?>> petTrialLayerLevels(
    Object? Function(String)? tables, int layerId) {
  final out = <Map<Object?, Object?>>[
    for (final r in _rows(tables?.call('PetChallengDungeon')))
      if (asInt(r['layerId']) == layerId) r,
  ];
  out.sort((a, b) => asInt(a['id']).compareTo(asInt(b['id'])));
  return out;
}

/// `petDungeonSetting` 里的**当前周天**（`layerId`；缺省/读不到 = 1，官方 `initData` 默认 1）。
int petTrialLayerId(Object? setting) {
  final v = setting is Map ? setting['layerId'] : null;
  final n = asInt(v);
  return n > 0 ? n : 1;
}

/// `petDungeonSetting.dungeonHistory` → `{关卡id: dailyCnt}`（`dailyCnt > 0` = 今天已通这关）。
Map<int, int> petTrialHistory(Object? setting) {
  final out = <int, int>{};
  final h = setting is Map ? setting['dungeonHistory'] : null;
  if (h is Map) {
    for (final e in h.entries) {
      final id = int.tryParse('${e.key}');
      if (id == null) continue;
      final v = e.value;
      out[id] = v is Map ? asInt(v['dailyCnt']) : asInt(v);
    }
  }
  return out;
}

/// 上阵宠物（`info.petDungeonTeam` 的 entityId 列表）。
/// `null` = 存档没这个字段（**判不了**）；空列表 = 确实没上阵。
List<String>? petTrialTeam(Object? raw) {
  if (raw is! List) return null;
  return <String>[
    for (final e in raw)
      if ('$e'.isNotEmpty && '$e' != '-1' && '$e' != 'null') '$e',
  ];
}

/// 本层某关今天通了没（官方 `PetTowerManager.isPassByLevel`：`dungeonHistory[id].dailyCnt > 0`）。
bool petTrialLevelPassed(Map<int, int> history, int levelId) =>
    (history[levelId] ?? 0) > 0;

/// 本层**当前关**（官方 `currLevelVo`：取「`prevId` 已通、`nextId` 未通」的那一关；
/// 本层一次都没打过 → 第 1 关）。
Map<Object?, Object?>? petTrialCurrentLevel(
  Object? Function(String)? tables,
  int layerId,
  Map<int, int> history,
) {
  final levels = petTrialLayerLevels(tables, layerId);
  if (levels.isEmpty) return null;
  var index = 0;
  if (history.isNotEmpty) {
    for (var i = 0; i < levels.length; i++) {
      final prev = asInt(levels[i]['prevId']);
      final next = asInt(levels[i]['nextId']);
      if (petTrialLevelPassed(history, prev) &&
          !petTrialLevelPassed(history, next)) {
        index = i;
      }
    }
  }
  return levels[index];
}

/// 本层是否**6 关全通**（官方 `canGoNextLayer`：逐关 `dailyCnt > 0` 计数 == 本层关数）。
bool petTrialLayerCleared(
  Object? Function(String)? tables,
  int layerId,
  Map<int, int> history,
) {
  final levels = petTrialLayerLevels(tables, layerId);
  if (levels.isEmpty) return false;
  var passed = 0;
  for (final l in levels) {
    if (petTrialLevelPassed(history, asInt(l['id']))) passed++;
  }
  return passed == levels.length;
}

/// 今日**还剩几次免费重置**（本层 `PetChallengeLayer.resetNumber` −
/// `info.everyDaySetting.petDungeonResetCnt`，官方 `PetTowerModule.as:144`）。
/// `null` = 判不了（层配置读不到）。
int? petTrialFreeResetRemain(
  Object? Function(String)? tables,
  Map<String, dynamic> everyDay,
  int layerId,
) {
  final row = petTrialLayerRow(tables, layerId);
  if (row == null) return null;
  final max = asInt(row['resetNumber']);
  if (max <= 0) return 0;
  final used = everyDay['petDungeonResetCnt'];
  if (used == null) return max;
  return (max - asInt(used)).clamp(0, max);
}

/// 本层**还剩几关没通**（`null` = 层配置读不到）。
int? petTrialLayerRemain(
  Object? Function(String)? tables,
  int layerId,
  Map<int, int> history,
) {
  final levels = petTrialLayerLevels(tables, layerId);
  if (levels.isEmpty) return null;
  var passed = 0;
  for (final l in levels) {
    if (petTrialLevelPassed(history, asInt(l['id']))) passed++;
  }
  return levels.length - passed;
}

// ---------------------------------------------------------------------------
// 参数
// ---------------------------------------------------------------------------

/// 灵宠试炼的参数：**战力满足自动挑战下一层** + 单场时长 + 时间抖动。
List<TaskParam> petTrialParams(DailyContext ctx) => <TaskParam>[
      const TaskParam(
        key: 'autoNext',
        label: '自动挑战下一层',
        shortLabel: '自动下一层',
        shortOff: '仅当前层',
        kind: TaskParamKind.bool,
        // 只留一枚开关（文案在框里），不再单占一行标签（用户 2026-11-12）。
        toggleOnly: true,
        def: true,
        hint: '本层打满、且战力够（服务端放行）时自动进入下一周天继续打；关：只打当前周天',
      ),
      TaskParam(
        key: 'clearSec',
        label: '刷图时间',
        kind: TaskParamKind.int,
        def: presetSecOf(ctx.preset, kPetTrialFightSec),
        min: 1,
        max: 3600,
        hint: '单场从进图到结算的总时长（秒）',
      ),
      TaskParam(
        key: 'jitterSec',
        label: '时间抖动',
        kind: TaskParamKind.int,
        def: presetJitterOf(ctx.preset, kPetTrialFightJitter),
        min: 0,
        max: 600,
        advanced: true,
        hint: '每场总时长上下浮动 ±N 秒（0 = 每次一样长）',
      ),
      fightIntervalParam(ctx.preset),
    ];

// ---------------------------------------------------------------------------
// 执行
// ---------------------------------------------------------------------------

/// 跑灵宠试炼：上阵 → 逐关打（`begin → 等 → end`）→ 本层打满后按开关进下一周天 →
/// 到战力限制为止 → **最后用免费重置**再打一轮。
Future<TaskResult> runPetTrial(TaskContext ctx) async {
  const label = '灵宠试炼';
  final tables = ctx.tables;
  final maxLayer = petTrialMaxLayer(tables);
  if (maxLayer <= 0) {
    return TaskResult.fail('$label：拿不到周天上限（`Common` 表缺行）');
  }
  final team = petTrialTeam(ctx.daily?.petDungeonTeam);
  if (team != null && team.isEmpty) {
    return TaskResult.fail('$label：需先上阵宠物（已跳过）');
  }

  var setting = ctx.daily?.petDungeonSetting;
  // 当日动作计数（`info.everyDaySetting`）：回包里带 `everyDaySetting` 就并进来
  // （官方 `PTProxy.resetBack` 会 `EveryDaySetting.initData(param1)`），
  // 这样「还剩几次免费重置」能当场刷新，不必再回档取一次。
  final everyDay = <String, dynamic>{...?ctx.daily?.everyDay};
  void absorb(Object? resp) {
    if (resp is! Map) return;
    final s = resp['petDungeonSetting'];
    if (s is Map) setting = s;
    final ed = resp['everyDaySetting'];
    if (ed is Map) {
      for (final e in ed.entries) {
        everyDay['${e.key}'] = e.value;
      }
    }
  }

  // 官方 `PTLayoutMediator`：确认布阵 → `savePetDungeonTeam`。带上存档里已有的上阵宠物，
  // 保证服务端认「有一只出战」（`PetTowerManager.hasPetFight`）。
  if (team != null && team.isNotEmpty) {
    final save =
        await safeRequest(ctx, PetTrialTask.routeSaveTeam, <String, Object?>{
      'pets': team.take(3).toList(),
    });
    final err = serverError(save);
    if (err != null) {
      return TaskResult.fail('$label：上阵失败（$err）');
    }
    absorb(save);
  }

  final autoNext = ctx.params['autoNext'] != false; // 缺键 → 默认开
  final rng = ctx.rng;
  final clearSec =
      asInt(ctx.params['clearSec'], orElse: kPetTrialFightSec).clamp(1, 3600);
  final jitterSec = asInt(ctx.params['jitterSec'], orElse: kPetTrialFightJitter)
      .clamp(0, kJitterSecMax);
  final intervalSec =
      asInt(ctx.params['intervalSec'], orElse: 1).clamp(0, 3600);
  ctx.quietGains = true;
  final gained = <String, int>{};

  var fought = 0;
  var advanced = 0;
  var resets = 0;
  String? lastErr;
  var steps = 0;
  var totalGuess = 6; // 进度条的「共几场」：先按本层 6 关估，打的过程中会变

  while (!ctx.aborted && steps < 400) {
    steps++;
    final layerId = petTrialLayerId(setting);
    var history = petTrialHistory(setting);
    if (petTrialLayerLevels(tables, layerId).isEmpty) {
      lastErr = '拿不到第 $layerId 周天的关卡配置';
      break;
    }
    final remainInLayer = petTrialLayerRemain(tables, layerId, history) ?? 6;
    if (totalGuess < fought + remainInLayer) {
      totalGuess = fought + remainInLayer;
    }

    // ---- A. 打满本层（逐关打到本层 6 关全通 / 打不动）----
    while (!ctx.aborted && steps < 400) {
      steps++;
      if (petTrialLayerCleared(tables, layerId, history)) break;
      final cur = petTrialCurrentLevel(tables, layerId, history);
      if (cur == null) {
        lastErr = '拿不到第 $layerId 周天的当前关';
        break;
      }
      final levelId = asInt(cur['id']);
      // 「刷图间隔」：这趟已打过至少一场才等（第一场不等）；跨周天 / 免费重置后的
      // 下一场同样适用（`fought` 是整趟累计）。已中止就不等（别在 abort 后拖时间）。
      if (!ctx.aborted && fought > 0 && intervalSec > 0) {
        await ctx.wait(Duration(seconds: intervalSec));
      }
      final beg =
          await safeRequest(ctx, PetTrialTask.routeBegin, <String, Object?>{
        'petDungeonId': levelId,
      });
      final begErr = serverError(beg);
      if (begErr != null) {
        lastErr = begErr;
        ctx.log.debug(
            'task', '$label 第 $layerId 周天 第 $levelId 关 进图被拒（$begErr），停止');
        break;
      }
      absorb(beg);

      final sec = fightSleepSeconds(clearSec, jitterSec, rng.nextDouble());
      // 这一场只等时长（灵宠试炼不支持关卡内道具消耗，用户 2026-10-18 删除）。
      // 等待走公共分片等待器 → 条按时间推进、秒在跳（用户 2026-10-20）。
      await ctx.waitWithProgress(
        label: label,
        duration: Duration(seconds: sec),
        done: fought,
        rounds: totalGuess,
        phase: '第 $layerId 周天 第 $levelId 关',
      );

      final end = await safeRequest(
          ctx, PetTrialTask.routeEnd, <String, Object?>{'win': 1});
      final endErr = serverError(end);
      if (endErr != null) {
        lastErr = endErr;
        // 每场只**刷瞬时行**（整趟结束时删掉，结果由引擎那一条结果行统一报）。
        ctx.progress(
          label: label,
          done: fought,
          total: totalGuess,
          phase: '第 $layerId 周天 第 $levelId 关 失败',
          fraction: totalGuess > 0 ? fought / totalGuess : null,
        );
        ctx.log.debug(
            'task', '$label：第 $layerId 周天 第 $levelId 关 结算失败（$endErr），停止');
        break;
      }
      absorb(end);
      fought++;
      for (final e in gainsOfResponseEntries(end).entries) {
        gained[e.key] = (gained[e.key] ?? 0) + e.value;
      }
      ctx.progress(
        label: label,
        done: fought,
        total: totalGuess,
        phase: '第 $layerId 周天 第 $levelId 关 完成',
        fraction: totalGuess > 0 ? fought / totalGuess : null,
      );
      history = petTrialHistory(setting);
    }
    if (ctx.aborted) break;

    // ---- B. 本层打满 → 能进就进下一周天 ----
    final cleared = petTrialLayerCleared(tables, layerId, history);
    if (autoNext && cleared && layerId < maxLayer && advanced < maxLayer) {
      final nx = await safeRequest(
          ctx, PetTrialTask.routeNextLayer, const <String, Object?>{});
      final nxErr = serverError(nx);
      if (nxErr == null) {
        absorb(nx);
        advanced++;
        totalGuess = fought + 6;
        continue;
      }
      // 进不去 = 战力不够（官方本地门槛 `PetChallengeLayer.powerLimit`；服务端也卡）→ 不再往上。
      lastErr = nxErr;
      ctx.log.debug('task', '$label：进第 ${layerId + 1} 周天被拒（$nxErr）→ 停在当前周天');
    }

    // ---- C. 最后才用**免费重置**（重置当前周天的关卡；不花试炼石）----
    final freeReset = petTrialFreeResetRemain(tables, everyDay, layerId);
    final resetMax = petTrialLayerRow(tables, layerId)?['resetNumber'];
    // 本地也数一遍用过的重置次数：回包万一没带 `everyDaySetting`，也不会无限重置。
    final canReset = freeReset != null &&
        freeReset > 0 &&
        resets < asInt(resetMax, orElse: 1);
    if (cleared && canReset) {
      final cur = petTrialCurrentLevel(tables, layerId, history);
      final levelId = asInt(cur?['id']);
      final rs =
          await safeRequest(ctx, PetTrialTask.routeReset, <String, Object?>{
        'petDungeonId': levelId,
      });
      final rsErr = serverError(rs);
      if (rsErr == null) {
        absorb(rs);
        resets++;
        totalGuess = fought + 6;
        continue;
      }
      lastErr = rsErr;
      ctx.log.debug('task', '$label：重置第 $layerId 周天被拒（$rsErr），停止');
    }
    break;
  }

  // **整趟只收尾这一次**：删掉瞬时行，结果由引擎那一条结果行统一报。
  ctx.finishProgress();
  // 「获得」只在**结果行**报一次（引擎的 ✅ 行）—— 不再单独补一条 info 行。
  final gainedText = formatGains(gained, itemName: ctx.itemName);
  final tail = StringBuffer('$label:$fought 场');
  if (advanced > 0) tail.write('，进层 $advanced 次');
  if (resets > 0) tail.write('，重置 $resets 次');
  if (gainedText != null) tail.write(' · 领取 $gainedText');
  if (ctx.aborted) {
    return TaskResult.fail(
        '已中止（${ctx.abortReason}）${tail.toString()}');
  }
  if (fought == 0) {
    return TaskResult.fail('$label 失败${lastErr == null ? '' : '：$lastErr'}');
  }
  return TaskResult.ok(tail.toString());
}
