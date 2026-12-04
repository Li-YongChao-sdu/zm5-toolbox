import '../core/util.dart';
import '../domain/mirror.dart' show successBodyOf;
import '../domain/pet_collect.dart';
import 'gain_log.dart';
import 'task.dart';

/// 「灵宠采集」—— 先领已结束的采集位，再按配置开启新一轮。
///
/// 官方机制（反编译源码 `modules/collect/`，2026-10-23）：
/// * 开始采集：`scene.petHandler.collect {collectId, entityId, gear, pos}`
///   （`CollectSelectPetMediator.as:37-53`；`collectId` 是 `Collect` 表**键**）。
/// * 领奖：`scene.petHandler.getCollectReward {pos, double:0, must:0}`
///   （`CollectMediator.as:55-60`；`double:1` 才花点券，免费档 `double:0`）。
/// * 取消：`scene.petHandler.resetCollect {pos}`（`CollectProxy.as:65-82`）。
/// * 存档：`info.collectData[pos] = CollectServerVo`
///   `{collectId, createTime, finishTime, gear, outputCount, petEntityId, reward}`；
///   `reward == 0` = 正在采集，非 0 = 已领取（`CollectManager.checkPet`）。
///
/// 用户口径（2026-10-23）：**先领后开** —— 先把到点未领的位领掉（免费），
/// 再按配置逐行开新的；同一只宠物不能同时在两个位采集。
const List<String> petCollectRoutes = <String>[
  kPetCollectRoute,
  kPetCollectClaimRoute,
];

class PetCollectTask implements Task {
  const PetCollectTask();

  @override
  TaskInfo get info => const TaskInfo(
    type: 'pet_collect',
    title: '灵宠采集',
    description: '先领采集结束的奖励，再按配置继续采集；不会召回正在采集的宠物',
    group: '宠物',
    sub: '',
    routes: petCollectRoutes,
    // 采集领到的是材料，服务端回包才知道具体是什么。
    bagRewards: BagRewards.deferred(),
    params: <TaskParam>[],
    paramsFor: petCollectParams,
    functionOpenName: 'collect',
    statusCopy: TaskStatusCopy(
      ready: '可采集',
      done: '今日已采集',
      blocked: '没有可采集的宠物',
    ),
    // 采集是等待型：采完领完还能再开一轮，所以进后台循环（停不停由 isFinished 说）。
    background: TaskBackgroundMode.cycle,
    isFinished: petCollectFinished,
  );

  @override
  Future<TaskResult> run(TaskContext ctx) => runPetCollect(ctx);
}

/// 采集**永远没做完**（后台循环的意义就在这里）：采完 → 领 → 还能再开一位。
///
/// 采集材料是**解锁条件**（按已通关副本判定，不会被消耗）、宠物采完就空出来，
/// 都不会「用光」——所以它一天里不会自己结束，只会一轮接一轮（每轮 = 一位的采集
/// 时长，最短 3 小时）。真正让它不再跑的只有两种：你关掉开关/删条目；或者某一轮
/// **啥也没干**（没配方案、行没填完、宠物不在背包…）→ 任务返回失败 → 条目暂停标红。
/// 所以这里恒 `false`。
bool? petCollectFinished(DailyContext ctx, Map<String, Object?> params) => false;

/// 领奖回包里的这一位是不是真的记了奖励（`collectData[pos].reward != 0` = 已领取）。
bool _slotRewarded(Object? incoming, int pos) {
  if (incoming is! Map) return false;
  final v = incoming['$pos'] ?? incoming[pos];
  return v is Map && asInt(v['reward']) != 0;
}

/// 配置：最多 3 行「宠物 + 采集时间 + 采集材料」。
List<TaskParam> petCollectParams(DailyContext ctx) {
  return <TaskParam>[
    TaskParam(
      key: 'petCollect',
      label: '采集方案',
      kind: TaskParamKind.custom,
      editor: 'petCollect',
      def: <String, Object?>{'rows': <Object?>[]},
      validator: (values) => petCollectParamError(values, ctx),
    ),
  ];
}

/// 参数弹窗点「确定」时的校验（读当前存档算：宠物 / 材料解锁 / VIP 档位）。
String? petCollectParamError(Map<String, Object?> values, DailyContext ctx) {
  final rows = petCollectRowsOf(values['petCollect']);
  return petCollectConfigError(
    rows: rows,
    pets: petCollectPets(ctx.rawInfo),
    materials: petCollectMaterials(
      collectTable: ctx.tables?.call('Collect'),
      dungeonTable: ctx.tables?.call('Dungeon'),
      passedLevels: ctx.passedLevels,
    ),
    maxGear: petCollectVipGear(ctx.tables?.call('VIP'), ctx.vipLevel),
    slots: petCollectSlots(ctx.rawInfo),
  );
}

/// 执行入口（导出给单测）。
Future<TaskResult> runPetCollect(TaskContext ctx) async {
  final daily = ctx.daily;
  final raw = daily?.rawInfo;
  final nowMs =
      daily?.serverTime.millisecondsSinceEpoch ??
      DateTime.now().millisecondsSinceEpoch;
  final maxGear = petCollectVipGear(
    ctx.tables?.call('VIP'),
    daily?.vipLevel ?? 0,
  );
  final collectTable = ctx.tables?.call('Collect');
  final dungeonTable = ctx.tables?.call('Dungeon');

  final rows = petCollectRowsOf(ctx.params['petCollect']);
  final touched = rows.where((r) => r.isTouched).toList(growable: false);
  if (touched.isEmpty) return TaskResult.fail('未配置采集方案');

  final materials = petCollectMaterials(
    collectTable: collectTable,
    dungeonTable: dungeonTable,
    passedLevels: daily?.passedLevels,
  );
  final pets0 = petCollectPets(raw);
  if (pets0.isEmpty) return TaskResult.fail('没有可采集的宠物');

  var state = raw is Map ? raw['collectData'] : null;
  var slots = petCollectSlots(<String, Object?>{'collectData': state});

  // ① 先领：到点未领的位（免费档 double:0 / must:0）。
  var claimed = 0;
  final claims = ClaimTally();
  for (final slot in slots) {
    if (!slot.claimable(nowMs)) continue;
    final resp = await call(ctx, kPetCollectClaimRoute, <String, Object?>{
      'pos': slot.pos,
      'double': 0,
      'must': 0,
    });
    final body = successBodyOf(resp);
    if (body == null) {
      ctx.log.warn(
        'task',
        '灵宠采集：第 ${slot.pos + 1} 位领取失败：${serverError(resp) ?? '无有效回包'}',
      );
      continue;
    }
    claimed++;
    // 采集的奖励记在回包 `collectData[pos].reward`（非 0 = 已领），也可能走 `give`。
    claims.add(resp, rewardInBody: _slotRewarded(body['collectData'], slot.pos));
    final incoming = body['collectData'];
    state = petCollectApplyCollectData(state, incoming);
    // 领取成功 = 这一位已被收走；回包没显式给该位（或给空表）也要把本地该位清掉。
    if (!(incoming is Map && incoming.containsKey('${slot.pos}'))) {
      state = petCollectApplyCollectData(state, <String, Object?>{
        '${slot.pos}': null,
      });
    }
    slots = petCollectSlots(<String, Object?>{'collectData': state});
  }

  // 200 却一位奖励都没回 = 领取没生效：报失败让后台暂停标红，别静默重领。
  if (claims.allSilent) {
    final got = ctx.gainedSummary;
    return TaskResult.fail(
      ctx.failures.isEmpty
          ? '领取 ${claims.sent} 位采集奖励未生效（回包没有奖励）'
          : '${ctx.summarize()}${got == null ? '' : '：$got'}',
    );
  }

  // 领完后宠物可能空出来，重新按最新采集位判「谁正在采集」。
  var pets = petCollectPets(raw, collectData: state);

  // ② 再开：按配置逐行开新的（无效行跳过并给用户可见告警）。
  var started = 0;
  var skipped = 0;
  for (var i = 0; i < touched.length; i++) {
    final row = touched[i];
    final prefix = touched.length > 1 ? '第 ${i + 1} 行' : '这一行';
    if (!row.isComplete) {
      skipped++;
      ctx.log.warn('task', '灵宠采集：$prefix没选完，已跳过');
      continue;
    }
    PetCollectPet? pet;
    for (final p in pets) {
      if (p.entityId == row.pet) {
        pet = p;
        break;
      }
    }
    if (pet == null) {
      skipped++;
      ctx.log.warn('task', '灵宠采集：$prefix的宠物不在背包里，已跳过');
      continue;
    }
    if (pet.collecting) {
      skipped++;
      ctx.log.warn('task', '灵宠采集：宠物「${pet.name}」正在采集，已跳过');
      continue;
    }
    PetCollectMaterial? material;
    for (final m in materials) {
      if (m.key == row.collectId) {
        material = m;
        break;
      }
    }
    if (material == null) {
      skipped++;
      ctx.log.warn('task', '灵宠采集：$prefix的材料还没解锁，已跳过');
      continue;
    }
    if (row.gear > maxGear) {
      skipped++;
      ctx.log.warn('task', '灵宠采集：宠物「${pet.name}」选的时长超出 VIP 上限，已跳过');
      continue;
    }
    PetCollectSlot? free;
    if (row.pos >= 0 && row.pos < slots.length) {
      // 配置行按官方三个采集位一一对应：这一行只开在它自己的位上。
      if (!slots[row.pos].active) free = slots[row.pos];
    } else {
      for (final s in slots) {
        if (!s.active) {
          free = s;
          break;
        }
      }
    }
    if (free == null) {
      skipped++;
      ctx.log.warn('task', '灵宠采集：第 ${row.pos + 1} 位还在采集，已跳过');
      continue;
    }

    final resp = await call(ctx, kPetCollectRoute, <String, Object?>{
      'collectId': material.key,
      'entityId': pet.entityId,
      'gear': row.gear,
      'pos': free.pos,
    });
    final body = successBodyOf(resp);
    if (body == null) {
      ctx.log.warn(
        'task',
        '灵宠采集：宠物「${pet.name}」开始采集失败：'
            '${serverError(resp) ?? '无有效回包'}',
      );
      continue;
    }
    started++;
    state = petCollectApplyCollectData(state, body['collectData']);
    slots = petCollectSlots(<String, Object?>{'collectData': state});
    pets = petCollectPets(raw, collectData: state);
  }

  final running = slots.where((s) => s.active).length;
  final parts = <String>[
    if (claimed > 0) '领取 $claimed 位',
    if (started > 0) '开启 $started 位',
    if (running > 0) '$running 个采集进行中',
  ];
  final got = ctx.gainedSummary;
  final tail = got == null ? '' : '：$got';
  if (started == 0 && claimed == 0 && running == 0) {
    if (ctx.failures.isNotEmpty) {
      return TaskResult.fail('${ctx.summarize()}$tail');
    }
    return TaskResult.fail(
      skipped > 0 ? '没有可以开启的采集：$skipped 项被跳过' : '没有可开启的采集',
    );
  }
  return TaskResult.ok('${parts.isEmpty ? '没有可开启的采集' : parts.join('，')}$tail');
}
