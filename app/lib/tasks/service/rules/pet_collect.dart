import '../../../domain/pet_collect.dart';
import '../../daily_task.dart';

/// 「灵宠采集」的可执行性（用户 2026-10-23 口径）：
///
/// * **可执行**：有到点可领的位，**或**背包里有没在采集的宠物且有空位。
///   配置为空 / 半填 / 重复都不再判不可执行 —— 那是「还没配好」，不是「做不了」。
/// * **待完成**：没有任何可领、也没有可上宠物去填空位，但**至少有一个位正在采集**
///   —— 后缀给出正在采集的位的剩余分钟（空闲位不再报 0）。
/// * **不可执行**：一个位都没在采集、也没有可上的宠物（没宠物 / 全在采集中）。
/// * **完成态**：不设每日完成标记（随时可以再开一轮），`isCompleted` 恒 false。
class PetCollectRule extends ExecutabilityRule {
  PetCollectRule();

  /// 规则读配置的口径：优先按任务类型取（日常页看清单时手上是一整个方案），
  /// 引擎跑某一步时 `stepParams` 就是那一步。
  Map<String, Object?> _paramsOf(DailyContext ctx) =>
      ctx.stepParamsByType['pet_collect'] ?? ctx.stepParams;

  List<PetCollectPet> _available(DailyContext ctx) =>
      petCollectPets(ctx.rawInfo).where((p) => !p.collecting).toList();

  @override
  String? check(DailyContext ctx, DailyTaskInfo task) {
    final now = ctx.serverTime.millisecondsSinceEpoch;
    if (petCollectClaimableCount(ctx.rawInfo, now) > 0) return null;
    final slots = petCollectSlots(ctx.rawInfo);
    // 有位在采集中 → 先不判死；能不能再开一位交给 pending 判。
    if (slots.any((s) => s.active)) return null;
    if (_available(ctx).isEmpty) return '没有可采集的宠物';
    return null;
  }

  @override
  String? pending(DailyContext ctx, DailyTaskInfo task) {
    final now = ctx.serverTime.millisecondsSinceEpoch;
    if (petCollectClaimableCount(ctx.rawInfo, now) > 0) return null;
    final slots = petCollectSlots(ctx.rawInfo);
    final active = slots.where((s) => s.active).toList(growable: false);
    if (active.isEmpty) return null;
    // 有空位、也有没在采集的宠物 → 还能再开，属于可执行。
    if (slots.any((s) => !s.active) && _available(ctx).isNotEmpty) return null;
    final minutes = <String>[
      for (final s in active) '${petCollectRemainMinutes(s, now)}',
    ];
    return '还剩 ${minutes.join('/')} 分钟';
  }

  @override
  String? inlineDetail(DailyContext ctx, DailyTaskInfo task) {
    final now = ctx.serverTime.millisecondsSinceEpoch;
    final claimable = petCollectClaimableCount(ctx.rawInfo, now);
    if (claimable > 0) return '$claimable 只可领';
    final slots = petCollectSlots(ctx.rawInfo);
    final free = slots.where((s) => !s.active).length;
    final available = _available(ctx).length;
    if (free > 0 && available > 0) {
      final usable = _usableRows(ctx, slots);
      if (usable > 0) return '可开 ${free < usable ? free : usable} 位';
      // 配置行一条都不可用 → 不提配置，只报地块事实（四态不读配置）。
      return '可开 $free 位';
    }
    return pending(ctx, task);
  }

  /// 能直接开的配置行数：填完整、宠物可上、材料已解锁、时长没超 VIP、对应位空着。
  int _usableRows(DailyContext ctx, List<PetCollectSlot> slots) {
    final rows = petCollectRowsOf(_paramsOf(ctx)['petCollect']);
    final pets = petCollectPets(ctx.rawInfo);
    final materials = petCollectMaterials(
      collectTable: ctx.tables?.call('Collect'),
      dungeonTable: ctx.tables?.call('Dungeon'),
      passedLevels: ctx.passedLevels,
    );
    final maxGear = petCollectVipGear(ctx.tables?.call('VIP'), ctx.vipLevel);
    var n = 0;
    for (final row in rows) {
      if (!row.isComplete) continue;
      final pet = petCollectPetOf(pets, row.pet);
      if (pet == null || pet.collecting) continue;
      if (petCollectMaterialOf(materials, row.collectId) == null) continue;
      if (row.gear > maxGear) continue;
      if (row.pos >= 0 && row.pos < slots.length && slots[row.pos].active) {
        continue;
      }
      n++;
    }
    return n;
  }

  @override
  bool isCompleted(DailyContext ctx, DailyTaskInfo task) => false;

  @override
  DateTime? nextCheckAt(DailyContext ctx, DailyTaskInfo task) {
    final nowMs = ctx.serverTime.millisecondsSinceEpoch;
    if (petCollectClaimableCount(ctx.rawInfo, nowMs) > 0) {
      return ctx.serverTime;
    }
    int? best;
    for (final s in petCollectSlots(ctx.rawInfo)) {
      if (!s.active || s.finishTime <= nowMs) continue;
      if (best == null || s.finishTime < best) best = s.finishTime;
    }
    return best == null ? null : DateTime.fromMillisecondsSinceEpoch(best);
  }
}
