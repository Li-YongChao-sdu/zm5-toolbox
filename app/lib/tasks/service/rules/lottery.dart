import '../../../core/util.dart';
import '../../daily_task.dart';
import '../lottery_free.dart';

/// 抽卡类玩法（妖王招募 / 聚灵）的可执行性规则（按领域归位，本目录
/// `lib/tasks/service/rules/`）。

/// 妖王招募 / 聚灵（只抽每日免费）。
/// * 还有免费次数 → 可执行（后缀「剩余免费 N 次」）；
/// * 免费额度 >0 但已抽完 → **已完成**；
/// * 免费额度 = 0 且当前 VIP 等级下所有池都没有额度 → **不可执行：
///   VIP N 才有免费次数**（与四系洗练同一口径，用户 2026-10-22 统一）；
///   有额度但已用完 → **不可执行：无免费次数**。
class LotteryFreeRule extends ExecutabilityRule {
  @override
  String? check(DailyContext ctx, DailyTaskInfo task) {
    if (isCompleted(ctx, task)) return null;
    final s = _lotteryState(ctx, task.type);
    if (s == null || s.remaining > 0) return null;
    // 当前等级一档额度都没有 = VIP 等级不够（不是今天用完了）。
    if (!s.anyAllow && s.minLevel != null) {
      return 'VIP${s.minLevel} 才有免费次数';
    }
    return '无免费次数';
  }

  @override
  bool isCompleted(DailyContext ctx, DailyTaskInfo task) {
    final s = _lotteryState(ctx, task.type);
    if (s == null) return false;
    return s.remaining <= 0 && s.used > 0;
  }

  @override
  String? inlineDetail(DailyContext ctx, DailyTaskInfo task) {
    final s = _lotteryState(ctx, task.type);
    if (s == null || s.remaining <= 0) return null;
    return '剩余 ${s.remaining} 次';
  }
}

/// 抽卡类的「剩余免费次数 / 已用次数 / 当前等级有没有额度 / 几级起有额度」。
({int remaining, int used, bool anyAllow, int? minLevel})? _lotteryState(
  DailyContext ctx,
  String type,
) {
  final Object? table;
  final Object? usedMap;
  if (type == 'monster_card_lottery') {
    table = ctx.tables?.call('MonsterCardLottery');
    usedMap = ctx.everyDay['monsterCardLottery'];
  } else if (type == 'pet_elf_lottery') {
    table = ctx.tables?.call('PetElfLottery');
    usedMap = ctx.everyDay['petElfLottery'];
  } else {
    return null;
  }
  if (table is! Map) return null;

  var remaining = 0;
  var used = 0;
  var anyAllow = false;
  int? minLevel;
  for (final v in table.values) {
    if (v is! Map) continue;
    final id = asInt(v['id']);
    final key = type == 'monster_card_lottery' ? 'freeNum_$id' : '$id';
    final u = usedMap is Map ? asInt(usedMap[key]) : 0;
    final allow = vipFreeAt(v['vipFreeNum'], ctx.vipLevel);
    used += u;
    if (allow > 0) anyAllow = true;
    if (allow > u) remaining += allow - u;
    // 这一池几级起有额度（全局取最小）。
    final first = vipFreeMinLevel(v['vipFreeNum']);
    if (first != null && (minLevel == null || first < minLevel)) {
      minLevel = first;
    }
  }
  return (remaining: remaining, used: used, anyAllow: anyAllow, minLevel: minLevel);
}
