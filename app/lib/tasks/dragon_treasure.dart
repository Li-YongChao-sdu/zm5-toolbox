import '../core/util.dart';
import 'service/rate_limit.dart';
import 'task.dart';

/// 龙宫寻宝（`Activity id=2044`，官方模块 `modules/game45/`）。
///
/// **官方怎么跑**（`swf/decompiled/scripts/modules/game45/`）：
/// * 掷骰：`scene.dragonTreasureHandler.goNext`，免费档 body **`{type:0}`**
///   （`view/GameControlMediator.as:51-59`：`BagModelManager.getUseItemNumById(101048051)`
///   为真才发，否则alert「道具不足」）；付费档 `{type:1, point:N}` **我们不做**。
/// * 回包里的 `step[]` 元素带 `start / point（掷出点数）/ endPos（前进到第几格）/
///   map`（`Game45Manager.getNext` 读它们更新 `dragonTreasure`）。
/// * **要不要答题 = 纯本地判**：落点格由本地地图表 `DragonTreasureMap_<map>` 决定，
///   行内 `event==2`（图标 `gcx.swf`、`param 7002`）才是答题格
///   （`view/GameControlView.as:161-169`：`event==2` → `OPEN_GAME_ANSWER`）。
/// * 答题：`scene.dragonTreasureHandler.guessChoose`，body `{answer:N}`，
///   **下标 0 恒为正确答案**（`controller/ShowWinLoseCmd.as:78,83` 多处独立印证）。
/// * 领奖：`scene.questHandler.commitQuest {qId}`；龙宫任务在存档 `info.quest` 里
///   `taskClass==91`（`label` 是 getter、存不住，**只能按 taskClass 筛**），
///   `status` 1 进行中 / 2 可领 / 3 已领。
///
/// **我们的做法（P0 对齐）**：**先领奖**（`taskClass==91 && status==2` 的龙宫任务逐条
/// `commitQuest`）—— 因为龙宫任务的奖励会**产出寻宝骰子**（`Prop` 里 `101048051`
/// 「来源：完成龙宫任务获得」），先领奖可能正好把骰子补上、能多掷几次。
/// **领奖之后**才判「有没有骰子」，再按背包里的寻宝骰子数量逐次掷骰推进；每掷一次，
/// 拿回包 `step.endPos`（或回包里的新 `pos`）去本地地图表查**落点格**的 `event`，
/// `event==2` 就补一发 `guessChoose{answer:0}`。次数/道具在掷骰时已消耗 →
/// **任何一次失败立即停手**（别再往下掷；领奖已在前面做完）。
///
/// **不许新增任何服务端读取**：`dragonTreasure` / `quest` / 背包都在进档 entry 里。
/// **不猜**：格号或 map 落在本地地图表之外/读不到 → 跳过答题并记日志。
const String kDragonGoNextRoute = 'scene.dragonTreasureHandler.goNext';
const String kDragonGuessRoute = 'scene.dragonTreasureHandler.guessChoose';
const String kDragonCommitRoute = 'scene.questHandler.commitQuest';
const List<String> _routes = <String>[
  kDragonGoNextRoute,
  kDragonGuessRoute,
  kDragonCommitRoute,
];

/// 龙宫任务的任务类（`TaskDataVo.label / DragonTreasureTaskVo.taskClass`）。
const int kDragonTaskClass = 91;

/// 寻宝骰子（`DragonTreasureHelper.treasureItemId=50524019` 的 **9 位 subType**，
/// 背包/Prop 表/`info.bag.item` 都用这个；官方 `getUseItemNumById(101048051)` 同口径）。
const int kDragonDiceItemId = 101048051;

/// 该道具的**官方名**（`Prop` 表 `101048051` 的 `name`，配置取名的兜底）。
const String kDragonDiceName = '寻宝骰子';

/// 道具名：**优先从配置读**（`ctx.itemName?.call('101048051')` = `PropsCatalog` 里的真实名），
/// 拿不到才退回官方名 [kDragonDiceName]（**不自己起名**）。
String dragonDiceName(String? Function(String propId)? itemName) =>
    itemName?.call('$kDragonDiceItemId') ?? kDragonDiceName;

/// 活动 id 的**兜底值**（`Activity 2044`）。
///
/// 活动返场时以 `FunctionOpen.game45` 的当期 `activityId` 为准（见
/// `service/rules/activity_lookup.dart`）；这里只在 catalog 认不出 FunctionOpen 时兜底。
const int kDragonActivityId = 2044;

/// 掷骰一次消耗的一个骰子 → 最多掷 **背包骰子数** 次。
class DragonTreasureTask implements Task {
  @override
  TaskInfo get info {
    return TaskInfo(
      type: 'dragon_treasure',
      title: '龙宫寻宝',
      description: '先领任务（可能补出骰子）再掷骰；答题格自动作答',
      group: '活动',
      sub: '活动玩法',
      routes: _routes,
      // 活动门控：Activity 2044（`weekDay=0;1;2;3;4;5;6` + shelf/under 窗口）。
      isActivity: true,
      activityId: kDragonActivityId,
      // 功能解锁（`FunctionOpen` 行 `game45`：30 级 + 需通关「昆仑宫」）。
      functionOpenName: 'game45',
      // 奖励由服务端回包给（掷骰落点 `give` / 答题 `give` / 领奖 `give`）→ 事前不可知。
      bagRewards: BagRewards.deferred(),
      // 可执行后缀「{道具名} N 个」、已完成/不可执行文案都由门槛规则（dragonTreasure）给；
      // 「0 个骰子但还有可领奖励」这种只剩领奖的情形用这里兜底。
      statusCopy: const TaskStatusCopy(ready: '有可领奖励'),
      params: const <TaskParam>[],
    );
  }

  @override
  Future<TaskResult> run(TaskContext ctx) async {
    final curMap = _currentMap(ctx.daily?.dragonTreasure);
    final diceName = dragonDiceName(ctx.itemName);
    var rolled = 0;
    var answered = 0;
    var stopped = false;

    // ① **先领奖**：把 `taskClass==91 && status==2` 的龙宫任务逐条 commitQuest。
    //    理由：龙宫任务的奖励会**产出寻宝骰子**（`Prop` 101048051「来源：完成龙宫任务获得」）
    //    → 先领奖可能正好把骰子补上，能多掷几次。
    final claimIds = dragonClaimableIds(ctx.daily?.questMap);
    for (final id in claimIds) {
      await call(ctx, kDragonCommitRoute, <String, Object?>{'qId': id});
    }
    if (claimIds.isNotEmpty) {
      // 明细只进 debug（含任务 id）；用户看结尾那行「掷骰 N 次、领奖 M 条」即可。
      ctx.log.debug('task',
          '龙宫寻宝：领取 ${claimIds.length} 条龙宫任务奖励（${claimIds.join('、')}）');
    }

    // ② **领奖之后**才读/判「有没有骰子」（领奖可能已把骰子补上；别在领奖前就判死）。
    final dice = ctx.bagCount?.call('$kDragonDiceItemId');
    if (dice == null) {
      ctx.log.warn('task', '龙宫寻宝：读不到背包里的「$diceName」数量 → 本次不掷骰');
    } else if (dice > 0) {
      for (var i = 0; i < dice; i++) {
        // 掷骰 = 与上一次掷骰之间的**节流点**：第 1 次不用等，之后每次掷骰前先等
        // 龙宫自己的 [kDragonGap]（服务端会把连发掷骰当异常节奏回「请勿频繁请求」；
        // 实测依据见 `service/rate_limit.dart`）。
        final resp = await callWithThrottle(
          ctx,
          kDragonGoNextRoute,
          <String, Object?>{'type': 0},
          gap: i == 0 ? Duration.zero : kDragonGap,
        );
        final err = resp == null ? '无回包' : serverError(resp);
        if (err != null) {
          ctx.log.warn('task', '龙宫寻宝：第 ${i + 1} 次掷骰被拒（$err），停止后续');
          stopped = true;
          break;
        }
        rolled++;
        final landings = dragonLandings(resp, currentMap: curMap);
        for (final l in landings) {
          final table = ctx.tables?.call('DragonTreasureMap_${l.map}');
          final event = dragonCellEvent(table, l.cell);
          if (event == null) {
            ctx.log.debug('task',
                '龙宫寻宝：第 $rolled 次落到 ${l.map} 图第 ${l.cell} 格（不在本地地图表），跳过答题');
            continue;
          }
          final pips = l.point > 0 ? '${l.point} 点' : '未知点数';
          // 进度 = **唯一那条「进行中」行**（同一 id 原地刷新）：掷骰逐格推进，
          // 带「第几次 / 共几次」+ 进度条；落点类型并进阶段词。收尾时删掉这条瞬时行。
          ctx.progress(
            label: '龙宫寻宝',
            done: rolled,
            total: dice,
            phase: '掷出 $pips → ${l.map} 图第 ${l.cell} 格（${_cellKind(event)}）',
            fraction: rolled / dice,
          );
          if (event == 2) {
            final a = await call(
              ctx,
              kDragonGuessRoute,
              <String, Object?>{'answer': 0},
            );
            final aErr = a == null ? '无回包' : serverError(a);
            if (aErr != null) {
              ctx.log.warn('task', '龙宫寻宝：答题被拒（$aErr），停止后续');
              stopped = true;
              break;
            }
            answered++;
          }
        }
        if (stopped || ctx.aborted) break;
      }
    }

    // 掷骰那条「进行中」行**收尾删掉**，结果由上面 `head` 那一行（引擎的结果行）统一报。
    if (dice != null && dice > 0 && rolled > 0) ctx.finishProgress();

    final head = '掷骰 $rolled 次（答题 $answered 次）、领奖 ${claimIds.length} 条';
    final got = ctx.gainedSummary;
    final tail = got == null ? '' : '：$got';
    return (ctx.failures.isEmpty && !ctx.aborted)
        ? TaskResult.ok('$head$tail')
        : TaskResult.fail('${ctx.summarize()}$tail');
  }
}

/// 当前所在地图（`info.dragonTreasure.map`，字符串）；读不到 → null。
String? _currentMap(Object? dragonTreasure) {
  if (dragonTreasure is! Map) return null;
  final m = '${dragonTreasure['map'] ?? ''}';
  return (m.isEmpty || m == 'null') ? null : m;
}

/// 落点格类型（本地地图表 `event`）：`0` 奖励格 / `2` 答题格 / `99` 换图 / `3` 其它。
String _cellKind(int event) => switch (event) {
      0 => '奖励格',
      2 => '答题格',
      99 => '换图格',
      3 => '其它格',
      _ => '未知格',
    };

/// 一次掷骰后的「落点」：地图 + 格号 + 掷出的点数（点数认不出 = 0）。
class DragonLanding {
  const DragonLanding(this.map, this.cell, this.point);

  /// 地图（`DragonTreasureMap_<map>` 的后缀，如 `11`）。
  final String map;

  /// 落点格号（`step.endPos`）。
  final int cell;

  /// 掷出的点数（`step.point`；回包没带 = 0）。
  final int point;
}

/// 从 `goNext` 回包解析**落点格**：优先读回包带的新 `pos`（`dragonTreasure.pos`
/// 或顶层 `pos`），回包没带就退用 `step[]` 元素的 `endPos`（`Game45Manager.getNext`
/// 读它们更新位置）。同一格只保留一条。`map` 缺省沿用 [currentMap]。
///
/// 格号 ≤ 0 / map 认不出 → 不收（不猜）。回包不是对象 → 空列表。
List<DragonLanding> dragonLandings(Object? resp, {String? currentMap}) {
  if (resp is! Map) return const <DragonLanding>[];
  final out = <DragonLanding>[];
  void add(Object? mapRaw, int cell, int point) {
    if (cell <= 0) return;
    var m = '${mapRaw ?? ''}';
    if (m.isEmpty || m == 'null') m = currentMap ?? '';
    if (m.isEmpty) return;
    if (out.any((e) => e.map == m && e.cell == cell)) return;
    out.add(DragonLanding(m, cell, point));
  }

  final dt = resp['dragonTreasure'];
  if (dt is Map) add(dt['map'], asInt(dt['pos'], orElse: -1), 0);
  add(resp['map'], asInt(resp['pos'], orElse: -1), 0);
  final step = resp['step'];
  if (step is List) {
    for (final s in step) {
      if (s is Map) add(s['map'], asInt(s['endPos'], orElse: -1), asInt(s['point']));
    }
  }
  return out;
}

/// 本地地图表 `DragonTreasureMap_<map>` 里第 [cell] 格的 `event`
/// （`0` 奖励 / `2` 答题 / `3` 其它 / `99` 换图）。表 / 格 / 该字段读不到 → null（不猜）。
int? dragonCellEvent(Object? table, int cell) {
  if (table is! Map) return null;
  final row = table['$cell'];
  if (row is! Map) return null;
  final v = row['event'];
  return v == null ? null : asInt(v);
}

/// 存档 `info.quest` 里的一条龙宫任务（`taskClass==91`）。
class DragonQuest {
  const DragonQuest(this.id, this.status);

  /// 任务 id（存档行的 `id`，如 `9110003`）。
  final int id;

  /// 状态：1 进行中 / 2 可领 / 3 已领（0 未开始）。
  final int status;
}

/// `info.quest` 里 `taskClass==91` 的龙宫任务（按 id 升序）。拿不到 → 空列表。
List<DragonQuest> dragonQuests(Map<int, dynamic>? questMap) {
  if (questMap == null) return const <DragonQuest>[];
  final out = <DragonQuest>[];
  for (final e in questMap.entries) {
    final q = e.value;
    if (q is! Map) continue;
    if (asInt(q['taskClass'], orElse: -1) != kDragonTaskClass) continue;
    out.add(DragonQuest(asInt(q['id'], orElse: e.key), asInt(q['status'])));
  }
  out.sort((a, b) => a.id.compareTo(b.id));
  return out;
}

/// `taskClass==91 && status==2`（可领）的龙宫任务 id（按 id 升序）。
List<int> dragonClaimableIds(Map<int, dynamic>? questMap) => <int>[
      for (final q in dragonQuests(questMap))
        if (q.status == 2) q.id,
    ];
