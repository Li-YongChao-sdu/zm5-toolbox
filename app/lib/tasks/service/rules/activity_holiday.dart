import '../../../core/util.dart';
import '../../../game/archive.dart';
import '../../daily_task.dart';
import '../../holiday_welfare.dart';
import '../../reward_text.dart';
import 'activity_common.dart';

/// 盛典福利（`holidayWelfare`）：
/// * 🟢 **可执行** —— 有 `status==2` 的盛典任务，或有够档未领的等级奖励
///   （后缀「有 N 条可领」/「有 N 档奖励可领」）；
/// * 🟡 **待完成** —— 只剩 `status==1`（还没做完），且一时没有可领的；
/// * 🔵 **已完成** —— 任务全领完、等级奖励也没得领，且今天确实领过（有已领任务 / 已领奖励）；
/// * 🔴 **不可执行** —— `Activity[当期父id]` 不在开放窗口 →「活动未开放」。
/// * **详情**（ⓘ）—— 本期名 + 起止 + 当前积分/等级；组「今日任务」「本周任务」
///   （逐条：任务描述 + 奖励内容 + 状态）+「等级奖励」（门槛分 → 奖励 + 已领/可领/还差）。
///
/// **不猜**：缺 `HolidayWelfareHelper` / 存档没有 `holidayWelfare` → 不表态（返回 null）。
class HolidayWelfareRule extends ExecutabilityRule {
  @override
  String? check(DailyContext ctx, DailyTaskInfo task) {
    final id = holidayActivityId(ctx.tables?.call('HolidayWelfareHelper'));
    if (id == null) return null;
    final act = ctx.catalog.getActivity(id);
    if (act == null) return null;
    if (!act.isActive(ctx.serverTime)) return '活动未开放';
    return null;
  }

  @override
  bool isCompleted(DailyContext ctx, DailyTaskInfo task) {
    final snap = holidaySnapshot(ctx);
    if (snap == null) return false;
    if (!_open(ctx, snap.activityId)) return false;
    if (holidayClaimableQuestIds(ctx).isNotEmpty) {
      return false; // 还有任务可领 → 不能叫「已完成」
    }
    final quests = questsOfClass(ctx.questMap, kHolidayTaskClass);
    if (quests.any((q) => holidayEffectStatus(ctx, q.id, q.status) == 1)) {
      return false; // 还有没做完的
    }
    final ids = _claimable(ctx, snap);
    if (ids == null) return false; // 表缺 → 判不了
    if (ids.isNotEmpty) return false; // 还有等级奖励可领
    // 今天确实领过（任务已领 或 等级奖励已领）才算「全领完」。
    return quests.any((q) => holidayEffectStatus(ctx, q.id, q.status) == 3) ||
        snap.claimed.isNotEmpty;
  }

  @override
  String? pending(DailyContext ctx, DailyTaskInfo task) {
    if (isCompleted(ctx, task)) return null;
    final snap = holidaySnapshot(ctx);
    if (snap == null) return null;
    if (!_open(ctx, snap.activityId)) return null; // 活动没开交给 check
    if (holidayClaimableQuestIds(ctx).isNotEmpty) {
      return null; // 有可领 → 可执行
    }
    final ids = _claimable(ctx, snap);
    if (ids == null || ids.isNotEmpty) return null;
    final quests = questsOfClass(ctx.questMap, kHolidayTaskClass);
    if (quests.any((q) => holidayEffectStatus(ctx, q.id, q.status) == 1)) {
      return '今日进行中';
    }
    return null;
  }

  @override
  String? inlineDetail(DailyContext ctx, DailyTaskInfo task) {
    if (isCompleted(ctx, task)) return null;
    final claimable = holidayClaimableQuestIds(ctx);
    if (claimable.isNotEmpty) return '可领 ${claimable.length} 条';
    final snap = holidaySnapshot(ctx);
    if (snap == null) return null;
    final ids = _claimable(ctx, snap);
    if (ids != null && ids.isNotEmpty) return '可领 ${ids.length} 档';
    return null;
  }

  @override
  DateTime? nextCheckAt(DailyContext ctx, DailyTaskInfo task) {
    if (isCompleted(ctx, task)) return null;
    // 活动窗守卫与时间计算都在 `holidayWelfareNextCheckAt` 里（与后台触发声明
    // `HolidayWelfareTrigger.nextAt` **同一个来源**，两处不会漂）。
    return holidayWelfareNextCheckAt(ctx);
  }

  /// 有 ⓘ 详情 = 盛典快照在，且（有盛典任务，或表里有有效等级档）。
  ///
  /// 与 [fullDetail] 的 null 条件等价：有任务 → 今日/本周必有一行；
  /// 等级档有效（`subType != -1`、`id > 0`、`id ~/ 1000` 为 1 或 2）→ 等级行。
  @override
  bool hasDetail(DailyContext ctx, DailyTaskInfo task) {
    if (holidaySnapshot(ctx) == null) return false;
    if (questsOfClass(ctx.questMap, kHolidayTaskClass).isNotEmpty) return true;
    final table = ctx.tables?.call('HolidayWelfare');
    if (table is! Map) return false;
    for (final v in table.values) {
      if (v is! Map) continue;
      if ('${v['subType']}' == '-1') continue;
      final id = asInt(v['id'], orElse: -1);
      if (id <= 0) continue;
      final kind = id ~/ 1000;
      if (kind == 1 || kind == 2) return true;
    }
    return false;
  }

  @override
  TaskDetail? fullDetail(DailyContext ctx, DailyTaskInfo task) {
    final snap = holidaySnapshot(ctx);
    if (snap == null) return null;
    final act = holidayActivityOf(ctx, snap.activityId);
    final helper = ctx.tables?.call('HolidayWelfareHelper');
    final entryIds = holidayActivityTimeIds(helper);
    // 「每日」按 `labelNames`（含「每日」那一段）定位，认不出才退回第一项。
    final dailyEntry =
        holidayDailyEntryId(helper) ??
        (entryIds.isEmpty ? null : entryIds.first);
    final taskTable = ctx.tables?.call('HolidayWelfareTask');
    final rewards = ctx.tables?.call('Reward');
    // 等级奖励行的 `subType` 是 8 位真道具 id → 扫一遍 `Prop` 反查名字（表键是 9 位配置 id）。
    final propNames = holidayPropNames(ctx.tables?.call('Prop'));

    final dailyRows = <DetailRow>[];
    final weeklyEntries = <_HwEntry>[];
    for (final q in questsOfClass(ctx.questMap, kHolidayTaskClass)) {
      final row = holidayTaskRow(taskTable, q.id);
      final desc = holidayTaskDescribe(row) ?? '${q.id}';
      // 累计在线型任务的状态走唯一模型推导（够没够不等服务器）。
      final st = holidayEffectStatus(ctx, q.id, q.status);
      if (dailyEntry != null && holidayTaskEntryId(row) == dailyEntry) {
        dailyRows.add(_hwDetailRow(ctx, row, desc, st, rewards));
      } else {
        weeklyEntries.add(_HwEntry(q.id, st, row, desc));
      }
    }
    // 周任务里「同一模板、只是档位数值不同」的多条**折叠成一行**（列表太长看不全）。
    final weeklyRows = _foldWeekly(ctx, weeklyEntries, rewards);

    final levelRows = _levelRows(ctx, snap, propNames);
    if (dailyRows.isEmpty && weeklyRows.isEmpty && levelRows.isEmpty) {
      return null;
    }
    final when = act == null ? '' : '（${act.shelfTime} ~ ${act.underTime}）';
    return TaskDetail(
      <DetailGroup>[
        if (dailyRows.isNotEmpty) DetailGroup('今日任务', dailyRows),
        if (weeklyRows.isNotEmpty) DetailGroup('本周任务', weeklyRows),
        if (levelRows.isNotEmpty) DetailGroup('等级奖励', levelRows),
      ],
      summary:
          '${act?.name ?? '盛典'}$when · 积分 ${snap.money} / 等级 ${snap.level}',
    );
  }

  /// **卡片标题覆写 = 当期盛典名**（热表原名，如「2026秋枫盛典」）。
  ///
  /// 用户 2026-10-17：任务一直只显示通用名「盛典福利」。与「新手养成」同一套机制
  /// （`ExecutabilityRule.displayTitle`）：名字取
  /// `Activity[HolidayWelfareHelper[1].activityId].name`，所以**每期自动跟着热表走**
  /// （档位数 / 周数 / 每级积分也都来自热表，没有硬编码）；拿不到 → null（**不猜**，
  /// UI 退回「盛典福利」）。旧期照实显示旧期名（不隐藏、不猜）。
  @override
  String? displayTitle(DailyContext ctx, DailyTaskInfo task) {
    final snap = holidaySnapshot(ctx);
    if (snap == null) return null;
    return holidayActivityOf(ctx, snap.activityId)?.name;
  }

  /// 等级奖励逐行：**一档两行** —— `第 N 档 · 普通奖励：…` / `第 N 档 · 至尊特权：…`。
  ///
  /// * 档位号 = `id % 1000`（官方 `HolidayWelfareVo.level`；官方 `HW1View.Item` 就按 `{level}档` 列出）。
  /// * 档位类型：1 = **普通奖励**（人人可领），2 = **至尊特权奖励**（官方 `HWManager.getHasMoreWelfare(2)`：
  ///   买「至尊特权」后 `info.holidayWelfare.open` 里才有键 `2`；官方 `HW1View` 也是一左一右两列并排）。
  ///   至尊档**没买也列出来**（状态写「未购至尊特权」），但**不领** —— 领取只看 `open`（`holidayClaimableLevelIds`）。
  /// * 奖励文案 = **道具真名×数量**（配置行的 `describe` 只是备注，会和真名不符，见 `holidayRewardText`）。
  List<DetailRow> _levelRows(
    DailyContext ctx,
    HolidayWelfareSnapshot snap,
    Map<String, String> propNames,
  ) {
    final table = ctx.tables?.call('HolidayWelfare');
    if (table is! Map) return const <DetailRow>[];
    final commonRows = <int, Map<Object?, Object?>>{}; // 档位类型 1（普通）
    final vipRows = <int, Map<Object?, Object?>>{}; // 档位类型 2（至尊特权）
    for (final v in table.values) {
      if (v is! Map) continue;
      if ('${v['subType']}' == '-1') continue;
      final id = asInt(v['id'], orElse: -1);
      if (id <= 0) continue;
      final level = id % 1000;
      if (id ~/ 1000 == 1) {
        commonRows[level] = v.cast<Object?, Object?>();
      } else if (id ~/ 1000 == 2) {
        vipRows[level] = v.cast<Object?, Object?>();
      }
    }
    final levels = <int>{...commonRows.keys, ...vipRows.keys}.toList()..sort();
    final vipPurchased = snap.openTypes.contains(2);
    final out = <DetailRow>[];
    for (final level in levels) {
      final common = commonRows[level];
      if (common != null) {
        out.add(
          _levelRewardRow(
            level,
            '普通奖励',
            common,
            snap,
            propNames,
            showState: true,
          ),
        );
      }
      final vip = vipRows[level];
      if (vip != null) {
        out.add(
          _levelRewardRow(
            level,
            '至尊特权',
            vip,
            snap,
            propNames,
            showState: vipPurchased,
          ),
        );
      }
    }
    return out;
  }

  List<int>? _claimable(DailyContext ctx, HolidayWelfareSnapshot snap) =>
      holidayClaimableLevelIds(
        table: ctx.tables?.call('HolidayWelfare'),
        money: snap.money,
        oneHolidayMoney: snap.oneHolidayMoney,
        levelMax: snap.levelMax,
        claimed: snap.claimed,
        openTypes: snap.openTypes,
      );

  /// 活动是否在开放窗口内（读 `Activity` 表）；认不出（无该活动行）→ 当作开放（不表态）。
  bool _open(DailyContext ctx, int activityId) {
    final act = ctx.catalog.getActivity(activityId);
    if (act == null) return true;
    return act.isActive(ctx.serverTime);
  }
}

/// 一条待展示的盛典任务（周任务折叠用）：任务 id / 状态 / 表行 / 简洁描述。
class _HwEntry {
  const _HwEntry(this.id, this.status, this.row, this.desc);

  final int id;
  final int status;
  final Object? row;
  final String desc;
}

/// 一条等级奖励行（`第 N 档 · <普通奖励|至尊特权>：<道具真名×数量>` + 状态）。
///
/// [showState] = false 时（至尊特权没买）状态写「未购至尊特权」，不上色 —— 只是**列出**，
/// 不代表能领（领不领由 `holidayClaimableLevelIds` 按 `open` 判）。
DetailRow _levelRewardRow(
  int level,
  String kind,
  Map<Object?, Object?> row,
  HolidayWelfareSnapshot snap,
  Map<String, String> propNames, {
  required bool showState,
}) {
  final reward = holidayRewardText(row, propNames);
  final label = reward == null
      ? '第 $level 档 · $kind'
      : '第 $level 档 · $kind：$reward';
  if (!showState) return DetailRow(label, '未购至尊特权', DetailTone.plain);
  final id = asInt(row['id']);
  final String value;
  final DetailTone tone;
  if (snap.claimed.contains(id)) {
    value = '已领';
    tone = DetailTone.done;
  } else if (level <= snap.level) {
    value = '可领';
    tone = DetailTone.claimable;
  } else {
    value = '还差 ${asInt(row['holidayMoney']) - snap.money} 分';
    tone = DetailTone.gap;
  }
  return DetailRow(label, value, tone);
}

/// 盛典任务行 → 详情行（描述 + 奖励内容 + 状态）。表行缺 → 只显示描述。
DetailRow _hwDetailRow(
  DailyContext ctx,
  Object? row,
  String desc,
  int status,
  Object? rewards,
) {
  final reward = row is Map
      ? rewardTextById(
          rewards,
          row['rewardId'],
          itemName: ctx.itemName,
          tables: ctx.tables,
        )
      : null;
  return DetailRow(
    reward == null ? desc : '$desc · $reward',
    activityStatusText(status),
    activityStatusTone(status),
  );
}

/// 把周任务里「**同一模板、只是档位数值不同**」的多条折叠成一行；认不出模板的
/// 单条保持原样（不猜）。样例：`挑战福星1次/2次/4次` → 一行
/// 「挑战福星1/2/4次」 + 状态「已领/可领/进行中」。
List<DetailRow> _foldWeekly(
  DailyContext ctx,
  List<_HwEntry> entries,
  Object? rewards,
) {
  final groups = <String, List<_HwEntry>>{};
  final order = <String>[];
  final out = <DetailRow>[];
  for (final e in entries) {
    final key = _hwTemplateKey(e.row);
    if (key == null) {
      out.add(_hwDetailRow(ctx, e.row, e.desc, e.status, rewards));
      continue;
    }
    groups
        .putIfAbsent(key, () {
          order.add(key);
          return <_HwEntry>[];
        })
        .add(e);
  }
  for (final key in order) {
    final g = groups[key]!;
    if (g.length == 1) {
      out.add(
        _hwDetailRow(ctx, g.first.row, g.first.desc, g.first.status, rewards),
      );
      continue;
    }
    g.sort((a, b) => _hwTier(a).compareTo(_hwTier(b)));
    final tiers = <int>[for (final e in g) _hwTier(e)];
    final label = _hwFoldLabel(g.first.desc, tiers);
    final reward = _foldRewardText(ctx, g, rewards);
    final values = <String>[for (final e in g) activityStatusText(e.status)];
    out.add(
      DetailRow(
        reward == null ? label : '$label · $reward',
        values.join('/'),
        _aggTone(g),
      ),
    );
  }
  return out;
}

/// 折叠行的奖励文案（如「秋枫积分+30」）。
///
/// 同模板各档位的 `rewardId` **相同**时才取（拿不准宁可不写，不猜）；不同 → null。
String? _foldRewardText(
  DailyContext ctx,
  List<_HwEntry> group,
  Object? rewards,
) {
  final ids = <Object?>{
    for (final e in group) e.row is Map ? (e.row as Map)['rewardId'] : null,
  };
  if (ids.length != 1) return null;
  final id = ids.first;
  if (id == null) return null;
  return rewardTextById(
    rewards,
    id,
    itemName: ctx.itemName,
    tables: ctx.tables,
  );
}

/// 同模板的归组键：表行的 `name`（模板名）优先；没有则用 `describe` 去掉数字。
/// 都认不出 → null（不折叠）。
String? _hwTemplateKey(Object? row) {
  if (row is! Map) return null;
  final name = '${row['name'] ?? ''}'.trim();
  if (name.isNotEmpty && name != 'null') return name;
  final d = '${row['describe'] ?? ''}'.trim();
  if (d.isEmpty || d == 'null') return null;
  return d.replaceAll(RegExp(r'\d+'), '#');
}

/// 一行任务的数量档位：`targetNum` 第一个数（如 `1;1;…` → 1）；取不到则从描述里抠数字。
int _hwTier(_HwEntry e) {
  final row = e.row;
  final raw = row is Map ? '${row['targetNum'] ?? ''}' : '';
  final first = raw.split(';').first.trim();
  final v = int.tryParse(first);
  if (v != null && v > 0) return v;
  final m = RegExp(r'\d+').firstMatch(e.desc);
  return m == null ? 0 : int.parse(m.group(0)!);
}

/// 折叠后的文案：把最小档位那条描述里的数字换成 `1/2/4`（例：`挑战福星1次` → `挑战福星1/2/4次`）。
/// 描述里找不到该数字 → 退回「描述（档位列表）」。
String _hwFoldLabel(String minDesc, List<int> tiers) {
  final joined = tiers.join('/');
  final minTier = tiers.isEmpty ? 0 : tiers.first;
  if (minTier > 0 && minDesc.contains('$minTier')) {
    return minDesc.replaceFirst('$minTier', joined);
  }
  return '$minDesc（$joined）';
}

/// 折叠行的整体色调：任一条可领 → 可领；全部已领 → 完成；否则不上色。
DetailTone _aggTone(List<_HwEntry> group) {
  if (group.any((e) => e.status == 2)) return DetailTone.claimable;
  if (group.isNotEmpty && group.every((e) => e.status == 3)) {
    return DetailTone.done;
  }
  return DetailTone.plain;
}
