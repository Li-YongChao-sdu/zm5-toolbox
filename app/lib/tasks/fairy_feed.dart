import 'dart:math' as math;

import '../core/util.dart';
import '../domain/fairy.dart';
import '../domain/mirror.dart';
import 'task.dart';

/// 「幻兽喂养」—— 每天把选中的幻兽喂到指定等级或当日次数上限。
///
/// 官方机制（反编译源码，2026-10-20）：
/// * 喂养 = `scene.fairyHandler.upgrade {entityId, feedId: 幻兽当前等级, index}`
///   （`FairyModule.as:107-126`、`FairyMediator.as:69-96`、`FairyProxy.as:37-40`）。
///   `feedId > 0` 时走「灵魂喂养」，配表 `FairyFeed[feedId]`。
/// * 每日上限 = `FairyFeed[当前等级].getFeedDayNum()` + `VIP[vip级].freeFairyFeedNum`
///   （`FairyActivate.as:118`）；`getFeedDayNum()` 在 `activityId` 窗口内取
///   `feedDayNum_Activity`，否则 `feedDayNum`（`FairyFeedVo.as:34-41`）。
/// * 已用次数 = `info.everyDaySetting.feedDayNum_<角色槽位>`
///   （`EveryDaySetting.as:20-22,163-164`），按角色计、不按幻兽计。
/// * 单次消耗 = `FairyFeed[level].consume_count`，加经验 = `fairyExpAdd`；
///   幻兽等级不能超过角色等级（`FairyActivate.as:168-175`）。
/// * 回包带 `fairy`（新等级/经验）、`everyDaySetting`、`addExp`、`critRate`、`consume`
///   （`FairyProxy.as:42-64`）。
///
/// **用户口径（2026-10-20）**：只喂选中的一只；喂到指定等级就停，剩余次数不用；
/// 不做「不可执行」门槛，没选幻兽时在配置弹窗点确定就提示。
const List<String> fairyFeedRoutes = <String>['scene.fairyHandler.upgrade'];

class FairyFeedTask implements Task {
  const FairyFeedTask();

  @override
  TaskInfo get info => const TaskInfo(
        type: 'fairy_feed',
        title: '幻兽喂养',
        description: '喂养消耗灵魂；到指定等级或今日次数用完就停；等级不能超过角色等级',
        group: '每日',
        sub: '每日玩法',
        routes: fairyFeedRoutes,
        // 只加经验，不发背包道具。
        bagRewards: BagRewards.none(),
        params: <TaskParam>[],
        paramsFor: fairyFeedParams,
        // 不做「不可执行」门槛（用户 2026-10-20）；完成态/剩余次数由规则给。
        statusCopy: TaskStatusCopy(done: '今日次数已用尽'),
      );

  @override
  Future<TaskResult> run(TaskContext ctx) => runFairyFeed(ctx);
}

/// 配置：选一只已拥有的幻兽 + 目标等级（喂到这个等级就停）。
List<TaskParam> fairyFeedParams(DailyContext ctx) {
  final fairies = ctx.fairies;
  final options = <String>[
    for (final f in fairies) '${_fairyLabel(f)}${f.equipped ? ' · 已装备' : ''}',
  ];
  final values = <Object?>[for (final f in fairies) f.entityId];
  final roleLevel = ctx.roleLevel > 0 ? ctx.roleLevel : 200;
  final defaultLevel = math.min(roleLevel, 200);
  return <TaskParam>[
    TaskParam(
      key: 'entityId',
      label: '喂养幻兽',
      kind: TaskParamKind.choice,
      wide: true,
      options: options,
      optionValues: values,
      def: values.isEmpty ? '' : values.first,
      hint: '从已拥有的幻兽里选；只喂这一只',
      validator: (v) {
        final id = '${v['entityId'] ?? ''}';
        if (fairies.isEmpty) return '背包里没有幻兽，无法添加';
        if (id.isEmpty) return '请选择要喂养的幻兽';
        return null;
      },
    ),
    TaskParam(
      key: 'maxLevel',
      label: '等级上限',
      kind: TaskParamKind.int,
      def: defaultLevel,
      min: 1,
      max: 200,
      unit: '级',
      hint: '喂到这个等级就停；实际不会超过角色等级',
    ),
  ];
}

String _fairyLabel(OwnedFairy f) {
  final name = f.name.isNotEmpty ? f.name : '#${f.id}';
  return '$name Lv.${f.level} · ${f.step}阶';
}

/// `FairyFeed` 表按等级查行（键 = level；新配置也可能用行内 id）。
Map<Object?, Object?>? fairyFeedRowOf(Object? table, int level) {
  if (table is! Map) return null;
  final direct = table['$level'] ?? table[level];
  if (direct is Map) return direct.cast<Object?, Object?>();
  for (final v in table.values) {
    if (v is Map && asInt(v['id'], orElse: -1) == level) {
      return v.cast<Object?, Object?>();
    }
  }
  return null;
}

/// `FairyExp` 表：从 [level] 升到下一级需要的经验；没配 → null。
int? fairyExpNeedOf(Object? table, int level) {
  if (table is! Map) return null;
  final row = table['$level'] ?? table[level];
  if (row is! Map) return null;
  final v = asInt(row['fairyExp'], orElse: -1);
  return v > 0 ? v : null;
}

/// 当前是否处于幻兽活动窗口（`FairyFeed[level].activityId`；官方
/// `DateModelManager.isTimeWithinByActivityId` 读 Activity 的 showShelfTime/showUnderTime）。
bool fairyActivityActive(DailyContext? daily, int activityId) {
  if (daily == null || activityId < 0) return false;
  final entry = daily.catalog.getActivity(activityId);
  return entry?.isActive(daily.serverTime) ?? false;
}

/// 今日灵魂喂养上限 = 基础次数（活动期取 `feedDayNum_Activity`）+ VIP 加成。
int fairyFeedQuota({
  required Object? feedTable,
  required Object? vipTable,
  required int level,
  required int vipLevel,
  required bool activityActive,
}) {
  final row = fairyFeedRowOf(feedTable, level);
  final normal = asInt(row?['feedDayNum'], orElse: 10);
  final base = activityActive
      ? asInt(row?['feedDayNum_Activity'], orElse: normal)
      : normal;
  final vipRow =
      vipTable is Map ? (vipTable['$vipLevel'] ?? vipTable[vipLevel]) : null;
  final bonus = asInt(vipRow is Map ? vipRow['freeFairyFeedNum'] : null);
  return base + bonus;
}

/// 今日已用次数（`everyDaySetting.feedDayNum_<roleIndex>`；缺字段按 0）。
int fairyFeedUsedOf(DailyContext? daily, int roleIndex) =>
    asInt(daily?.everyDay['feedDayNum_$roleIndex']);

/// 回包里的今日已用次数；没带 → null。
int? fairyFeedUsedFromResponse(Object? body, int roleIndex) {
  if (body is! Map) return null;
  final ed = body['everyDaySetting'];
  if (ed is! Map) return null;
  final key = 'feedDayNum_$roleIndex';
  return ed.containsKey(key) ? asInt(ed[key]) : null;
}

/// 没有回包 `fairy.level` 时的兜底：按 `fairyExpAdd` + `FairyExp` 推等级。
int fairyLevelWithExp({
  required int level,
  required int exp,
  required int addExp,
  required Object? expTable,
}) {
  var lv = level;
  var e = exp + addExp;
  for (var guard = 0; guard < 1000; guard++) {
    final need = fairyExpNeedOf(expTable, lv);
    if (need == null || e < need) break;
    e -= need;
    lv++;
  }
  return lv;
}

/// 执行入口（导出给单测）。
Future<TaskResult> runFairyFeed(TaskContext ctx) async {
  final entityId = '${ctx.params['entityId'] ?? ''}';
  if (entityId.isEmpty) return TaskResult.fail('未选择幻兽，无法喂养');
  final fairies = ctx.daily?.fairies ?? const <OwnedFairy>[];
  OwnedFairy? fairy;
  for (final f in fairies) {
    if (f.entityId == entityId) {
      fairy = f;
      break;
    }
  }
  if (fairy == null) return TaskResult.fail('选中的幻兽不在背包里，无法喂养');

  final daily = ctx.daily;
  final roleLevel = (daily?.roleLevel ?? 0) > 0
      ? daily!.roleLevel
      : (daily?.slot.roleLevel ?? 0);
  final roleIndex = daily?.roleIndex ?? 0;
  final feedTable = ctx.tables?.call('FairyFeed');
  final expTable = ctx.tables?.call('FairyExp');
  final vipTable = ctx.tables?.call('VIP');
  if (fairyFeedRowOf(feedTable, fairy.level) == null) {
    return TaskResult.fail('缺 FairyFeed 配置（Lv.${fairy.level}）');
  }

  final targetRaw = asInt(ctx.params['maxLevel'], orElse: roleLevel);
  final target = targetRaw > 0 ? targetRaw : 200;
  final cap = roleLevel > 0 ? math.min(target, roleLevel) : target;

  var level = fairy.level;
  var exp = fairy.exp;
  var quota = fairyFeedQuota(
    feedTable: feedTable,
    vipTable: vipTable,
    level: level,
    vipLevel: daily?.vipLevel ?? 0,
    activityActive: fairyActivityActive(
      daily,
      asInt(fairyFeedRowOf(feedTable, level)?['activityId'], orElse: -1),
    ),
  );
  var used = fairyFeedUsedOf(daily, roleIndex);
  var left = math.max(0, quota - used);
  var spirit = daily?.spirit ?? 0;
  final spiritKnown = daily?.spiritKnown ?? false;

  if (left <= 0) {
    return TaskResult.ok('今日次数已用尽（$used/$quota）');
  }
  if (level >= cap) {
    return TaskResult.ok(
      '${_levelStop(level, target, roleLevel)}，本次未喂养（今日 $used/$quota）',
    );
  }

  var feeds = 0;
  var cost = 0;
  var crits = 0;
  var addExp = 0;
  final startLevel = level;
  String? stop;

  while (left > 0) {
    if (level >= cap) {
      stop = _levelStop(level, target, roleLevel);
      break;
    }
    final row = fairyFeedRowOf(feedTable, level);
    if (row == null) {
      stop = '配置缺少 Lv.$level 档位';
      break;
    }
    final need = asInt(row['consume_count'], orElse: -1);
    if (need < 0) {
      stop = '配置缺少 Lv.$level 的灵魂消耗';
      break;
    }
    if (spiritKnown && spirit < need) {
      stop = '灵魂不足（需 $need，当前 $spirit）';
      break;
    }

    final raw = await call(ctx, 'scene.fairyHandler.upgrade', <String, Object?>{
      'entityId': entityId,
      'feedId': level,
      'index': roleIndex,
    });
    final rb = successBodyOf(raw);
    if (rb == null) {
      stop = '喂养被拒：${serverError(raw) ?? '无有效回包'}';
      ctx.failures.add(
        'scene.fairyHandler.upgrade(entityId=$entityId, feedId=$level) → $stop',
      );
      break;
    }

    feeds++;
    cost += need;
    final add = asInt(rb['addExp']);
    addExp += add;
    if (_isCrit(rb['critRate'])) crits++;

    final node = rb['fairy'];
    if (node is Map && node['level'] != null) {
      level = asInt(node['level'], orElse: level);
      exp = asInt(node['exp'], orElse: exp);
    } else {
      level = fairyLevelWithExp(
        level: level,
        exp: exp,
        addExp: add,
        expTable: expTable,
      );
      exp += add;
    }

    final spent = -coinDeltaOf(rb, 'spirit');
    spirit = spent > 0 ? spirit - spent : spirit - need;

    final usedFromResp = fairyFeedUsedFromResponse(rb, roleIndex);
    used = usedFromResp ?? (used + 1);
    quota = fairyFeedQuota(
      feedTable: feedTable,
      vipTable: vipTable,
      level: level,
      vipLevel: daily?.vipLevel ?? 0,
      activityActive: fairyActivityActive(
        daily,
        asInt(fairyFeedRowOf(feedTable, level)?['activityId'], orElse: -1),
      ),
    );
    left = math.max(0, quota - used);
    ctx.progress(
      label: '幻兽喂养',
      done: feeds,
      total: feeds + left,
      phase: 'Lv.$level +$add',
    );
  }

  if (stop == null && left <= 0) stop = '今日次数已用尽';

  final detail = feeds == 0
      ? '未喂养'
      : '喂 $feeds 次 · Lv.$startLevel→Lv.$level · 经验 +$addExp'
          ' · 消耗灵魂 $cost'
          '${crits > 0 ? ' · 暴击 $crits 次' : ''}'
          ' · 今日 $used/$quota';
  if (feeds > 0) ctx.finishProgress();
  final msg = '$detail${stop == null ? '' : '；停止：$stop'}';
  if (ctx.failures.isNotEmpty) {
    return TaskResult.fail('$msg；${ctx.summarize()}');
  }
  return TaskResult.ok(msg);
}

String _levelStop(int level, int target, int roleLevel) {
  if (roleLevel > 0 && level >= roleLevel && level < target) {
    return '已到角色等级上限 Lv.$level';
  }
  if (level > target) return '已到指定等级（Lv.$level，目标 Lv.$target）';
  return '已到指定等级 Lv.$level';
}

/// 官方 `if (data.critRate)`：非空 / 非 0 / 非 false 都算暴击。
bool _isCrit(Object? v) {
  if (v == null || v == false) return false;
  if (v is num) return v != 0;
  final s = '$v';
  return s.isNotEmpty && s != '0' && s != 'false';
}
