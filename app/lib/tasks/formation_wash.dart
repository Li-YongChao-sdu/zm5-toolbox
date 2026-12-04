import '../core/util.dart';
import '../domain/feather.dart';
import '../domain/formation_flag.dart';
import '../domain/mirror.dart';
import '../domain/wash.dart';
import 'task.dart';

/// 「阵法洗练」—— 只用**免费次数**，按用户排好的顺序逐件洗普通精魄 / 阵眼。
///
/// 用户口径：
/// * 只列已装备的阵法旗（官方面板也只列 `info.formation` 里的）；
/// * 只用免费档，不做魄心 / 点券档；
/// * 保留条件只做「全部满足」；洗出一条目标就自动锁住，再洗其余词条；
/// * 不设每件洗练上限 —— 免费次数本身是有限额度，洗完就停。
///
/// 官方依据：
/// * 洗练 `scene.formationHandler.formationFlagRest`，请求体
///   `{entityId, lock:[属性名...], index}`；免费档的 `index` 是 2
///   （`ForWashView.as:292-298`、`ForYanWashView.as:294-300`）。
/// * 免费次数：普通 `VIP.formationResetNum − everyDaySetting.formationResetNum`；
///   阵眼 `VIP.formation2ResetNum − everyDaySetting.formation2ResetNum`
///   （`ForWashView.as:279-282`、`ForYanWashView.as:281-284`）。
/// * 洗练回包一定弹保留 / 替换（`ForProxy.as:96-109`），确认路由
///   `scene.formationHandler.formationFlagSureRest` `{entityId, replace}`
///   （`ForProxy.as:111-119`）。
/// * 锁定最多「当前词条数 − 1」，不能全锁（`BasicViewWash.as:135-156`，Tips 80）；
///   免费档锁定**不增加消耗**（`ForWashView.as:346-374` 只算次数）。
const List<String> formationWashRoutes = <String>[
  'scene.formationHandler.formationFlagRest',
  'scene.formationHandler.formationFlagSureRest',
];

const String kFormationWashRoute = 'scene.formationHandler.formationFlagRest';
const String kFormationWashSureRoute =
    'scene.formationHandler.formationFlagSureRest';

/// 免费档的 `index`（官方面板三档重排成 `[2, 0, 1]`，第 0 个 tab = 免费）。
const int kFormationWashFreeIndex = 2;

class FormationWashTask implements Task {
  const FormationWashTask();

  @override
  TaskInfo get info => TaskInfo(
    type: 'formation_wash',
    title: '阵法洗练',
    // 任务说明：任务行问号 + 配置弹窗副标题，两处同一份（与其他任务一致）。
    description: '只用免费次数，按顺序逐个洗，洗出目标词条自动锁定，'
        '全部达标或次数用完即停，未达到条件则保留原属性',
    group: '每日',
    sub: '洗练',
    routes: formationWashRoutes,
    // 只消耗免费次数，不发背包道具。
    bagRewards: const BagRewards.none(),
    paramsFor: formationWashParams,
    summarize: _summarize,
    statusCopy: const TaskStatusCopy(
      ready: '按顺序洗练',
      done: '目标已达标',
      blocked: '没有可洗精魄',
    ),
  );

  @override
  Future<TaskResult> run(TaskContext ctx) => runFormationWash(ctx);
}

/// 配置参数：整份配置放在 `config` 一个 Map 里，由专用编辑器渲染。
List<TaskParam> formationWashParams(DailyContext ctx) => <TaskParam>[
  TaskParam(
    key: 'config',
    label: '洗练设置',
    kind: TaskParamKind.custom,
    editor: 'formationWash',
    wide: true,
    def: const <String, Object?>{},
    validator: (values) => validateFormationWashConfig(values['config'], ctx),
  ),
];

String _summarize(Map<String, Object?> params) {
  final c = WashConfig.fromJson(params['config']);
  if (c.priority.isEmpty) return '未配置';
  return '${c.priority.length} 件';
}

/// 点「保存/加入/运行」时的校验：只拦**配置错误**，不拦“今天没次数”。
String? validateFormationWashConfig(Object? raw, DailyContext ctx) {
  final config = WashConfig.fromJson(raw);
  if (config.priority.isEmpty) return '请把要洗的精魄加入洗练顺序';

  final state = formationFlagsOf(
    ctx.rawInfo,
    table: ctx.tables?.call('FormationFlag'),
  );
  if (!state.known) return null; // 读不到存档：先不拦
  if (state.flags.isEmpty) {
    return '没有可洗的精魄（只列已装备的阵法旗）';
  }

  final table = ctx.tables?.call('FormationFlag');
  if (table == null) return '阵法旗资料未加载，请先更新配置';

  final byId = <String, OwnedFormationFlag>{
    for (final f in state.flags) f.entityId: f,
  };
  for (final eid in config.priority) {
    final f = byId[eid];
    if (f == null) continue; // 暂时没装备：保留配置，运行时会跳过
    final rule = config.rules[eid];
    final label = _labelOf(f, rule, table);
    final row = formationFlagRowOf(table, f.id);
    if (!formationCanWash(row)) return '「$label」不能洗练';
    if (rule == null || (rule.keep.isEmpty && !washLockedAll(f.attrs, rule))) {
      return '请给「$label」添加至少一条保留条件';
    }
    final problem = washRuleProblem(
      attrs: f.attrs,
      rule: rule,
      ranges: washRangesOf(row, vip: true),
      allowLock: true,
    );
    if (problem != null) return '「$label」：$problem';
  }
  return null;
}

/// 本次要发给服务端的锁定词条：显式锁定 + 当前已经满足的保留条件。
///
/// 这就是「目标词条出现一条就自动锁住，再洗其余词条」的实现。
List<String> _locksFor(OwnedFormationFlag f, WashRule rule) {
  final locks = <String>{
    for (final a in rule.lock)
      if (f.attrs.containsKey(a)) a,
    for (final k in rule.keep)
      if (washKeepMeets(f.attrs, k)) k.attr,
  };
  return <String>[
    for (final a in kFeatherAttrs)
      if (locks.contains(a)) a,
  ];
}

/// 执行入口（导出给单测）。
Future<TaskResult> runFormationWash(TaskContext ctx) async {
  var config = WashConfig.fromJson(ctx.params['config']);
  if (config.priority.isEmpty) {
    return TaskResult.fail('未配置洗练顺序，无法洗练');
  }

  final daily = ctx.daily;
  if (daily == null) return TaskResult.fail('没有存档信息，未执行');
  final state = formationFlagsOf(
    daily.rawInfo,
    table: daily.tables?.call('FormationFlag'),
  );
  if (!state.known) return TaskResult.fail('读取不到阵法旗信息，未执行');
  if (state.flags.isEmpty) {
    return TaskResult.fail('没有已装备的阵法旗，未执行');
  }

  final flagTable = ctx.tables?.call('FormationFlag');
  final vipTable = ctx.tables?.call('VIP');
  if (flagTable == null || vipTable == null) {
    return TaskResult.fail('配置表未加载，未执行');
  }

  final free = formationFreeStatusOf(
    vipLevel: daily.vipLevel,
    everyDay: daily.everyDay,
    vipTable: vipTable,
  );
  if (!free.normal.known && !free.yan.known) {
    return TaskResult.fail('VIP 配置未加载，未执行');
  }
  if (free.normal.left <= 0 && free.yan.left <= 0) {
    return TaskResult.ok('今日免费次数已用尽，未洗练');
  }

  final byId = <String, OwnedFormationFlag>{
    for (final f in state.flags) f.entityId: f,
  };
  var normalLeft = free.normal.left;
  var yanLeft = free.yan.left;
  var normalWashes = 0;
  var yanWashes = 0;

  final met = <String>[];
  final notMet = <String>[];
  final skipped = <String>[];

  outer:
  for (final eid in config.priority) {
    final found = byId[eid];
    final initialRule = config.rules[eid];
    if (found == null) {
      skipped.add(initialRule?.name ?? '一件精魄');
      ctx.log.debug('task', '阵法洗练：找不到 $eid，跳过');
      continue;
    }
    final label = _labelOf(found, initialRule, flagTable);
    final row = formationFlagRowOf(flagTable, found.id);
    if (row == null || !formationCanWash(row)) {
      skipped.add(label);
      ctx.log.debug('task', '阵法洗练：$label 不能洗练，跳过');
      continue;
    }
    if (initialRule == null) {
      skipped.add(label);
      ctx.log.debug('task', '阵法洗练：$label 未配置保留条件，跳过');
      continue;
    }
    final isYan = formationIsYan(found, row);
    var poolLeft = isYan ? yanLeft : normalLeft;
    if (poolLeft <= 0) {
      notMet.add(label);
      ctx.log.debug('task', '阵法洗练：$label 的${isYan ? '阵眼' : '普通'}免费次数已用尽，跳过');
      continue;
    }

    var current = found;
    var rule = initialRule;
    // 进这一步先吸收「当前已经满足」的目标：条件 → lock，并落盘。
    final normalized = absorbWashMet(current.attrs, rule);
    if (!washRuleEquals(rule, normalized)) {
      rule = normalized;
      config = config.withRule(eid, rule);
      ctx.params['config'] = config.toJson();
      await ctx.saveParams();
    }
    if (washLockedAll(current.attrs, rule)) {
      met.add(label);
      ctx.log.debug('task', '阵法洗练：$label 词条已全部锁定，跳过');
      continue;
    }
    if (rule.keep.isEmpty) {
      skipped.add(label);
      ctx.log.debug('task', '阵法洗练：$label 没有剩余目标，跳过');
      continue;
    }
    final problem = washRuleProblem(
      attrs: current.attrs,
      rule: rule,
      ranges: washRangesOf(row, vip: true),
      allowLock: true,
    );
    if (problem != null) {
      skipped.add(label);
      ctx.log.warn('task', '阵法洗练：$label $problem，跳过');
      continue;
    }

    var reached = false;
    while (poolLeft > 0) {
      final locks = _locksFor(current, rule);
      // 所有词条都被锁住 = 已经没有可洗的槽位。
      if (locks.length >= current.attrs.length) {
        ctx.log.debug('task', '阵法洗练：$label 词条已全部锁定，停止');
        break;
      }
      final raw = await call(ctx, kFormationWashRoute, <String, Object?>{
        'entityId': current.entityId,
        'lock': locks,
        'index': kFormationWashFreeIndex,
      });
      final body = successBodyOf(raw);
      if (body == null) {
        return TaskResult.fail(
          '洗练失败：${serverError(raw) ?? '无有效回包'}'
          '（已洗 ${normalWashes + yanWashes} 次）',
        );
      }
      if (isYan) {
        yanWashes++;
        yanLeft = _freeLeftAfter(
          body,
          field: kFormationYanResetField,
          total: free.yan.total,
          before: yanLeft,
        );
        poolLeft = yanLeft;
      } else {
        normalWashes++;
        normalLeft = _freeLeftAfter(
          body,
          field: kFormationResetField,
          total: free.normal.total,
          before: normalLeft,
        );
        poolLeft = normalLeft;
      }

      final candidate = formationFlagFromNode(
        body['formationFlag'],
        fallback: current,
        table: flagTable,
      );
      if (candidate == null) {
        return TaskResult.fail('洗练回包缺少精魄数据（已洗 ${normalWashes + yanWashes} 次）');
      }

      final meets = washMeets(candidate.attrs, rule);
      // 多目标策略：只要这次多洗出一个目标词条，就保留这次结果；下一轮它会进 lock。
      final gainedTarget = <String>[
        for (final k in rule.keep)
          if (!washKeepMeets(current.attrs, k) &&
              washKeepMeets(candidate.attrs, k))
            k.attr,
      ].isNotEmpty;
      final keepCandidate = meets || gainedTarget;

      // 官方面板一定弹保留 / 替换（`ForProxy.as:96-109`）：
      // 达标 / 多中一条目标 → 替换；否则保留旧值（`replace: false`）。
      final cr = await call(ctx, kFormationWashSureRoute, <String, Object?>{
        'entityId': current.entityId,
        'replace': keepCandidate,
      });
      final cb = successBodyOf(cr);
      if (cb == null) {
        return TaskResult.fail(
          '洗练确认失败：${serverError(cr) ?? '无有效回包'}'
          '（已洗 ${normalWashes + yanWashes} 次）',
        );
      }

      if (keepCandidate) {
        current = candidate;
        byId[eid] = candidate;
        // 把这次新达标的目标从「条件」移到「锁定」，并立刻落盘。
        final next = absorbWashMet(current.attrs, rule);
        if (!washRuleEquals(rule, next)) {
          rule = next;
          config = config.withRule(eid, rule);
          ctx.params['config'] = config.toJson();
          await ctx.saveParams();
        }
      }
      ctx.progress(
        label: '阵法洗练',
        scope: label,
        done: normalWashes + yanWashes,
        phase: _attrsText(current, rule),
      );

      if (washLockedAll(current.attrs, rule)) {
        reached = true;
        break;
      }
    }

    if (reached) {
      met.add(label);
    } else {
      notMet.add(label);
    }
    if (normalLeft <= 0 && yanLeft <= 0) break outer;
  }

  final targetCount = config.priority.length;
  final parts = <String>[
    '普通洗练 $normalWashes 次',
    '阵眼洗练 $yanWashes 次',
    '达标 ${met.length}/$targetCount 件',
  ];
  if (met.isNotEmpty) parts.add('已达标：${_names(met)}');
  if (notMet.isNotEmpty) parts.add('未达标：${_names(notMet)}');
  if (skipped.isNotEmpty) parts.add('跳过：${_names(skipped)}');
  if (normalLeft <= 0 && yanLeft <= 0) parts.add('今日次数已用尽');
  final message = parts.join('；');

  final washes = normalWashes + yanWashes;
  ctx.finishProgress();
  if (washes == 0) {
    if (met.length == targetCount && met.isNotEmpty) {
      return TaskResult.ok('全部达标，无需洗练');
    }
    return TaskResult.ok(message);
  }
  if (ctx.failures.isNotEmpty) {
    return TaskResult.fail('$message；${ctx.summarize()}');
  }
  return TaskResult.ok(message);
}

/// 回包若带 `everyDaySetting.<field>` 就以它为准；否则本地减 1。
int _freeLeftAfter(
  Map<String, Object?> body, {
  required String field,
  required int total,
  required int before,
}) {
  final eds = body['everyDaySetting'];
  if (eds is Map && eds.containsKey(field)) {
    final used = asInt(eds[field], orElse: total - before + 1);
    return (total - used).clamp(0, total);
  }
  return (before - 1).clamp(0, total);
}

String _labelOf(OwnedFormationFlag f, WashRule? rule, Object? table) {
  if (f.name.isNotEmpty) return f.name;
  final name = '${formationFlagRowOf(table, f.id)?['name'] ?? ''}'.trim();
  if (name.isNotEmpty) return name;
  final saved = rule?.name ?? '';
  return saved.isNotEmpty ? saved : f.id;
}

/// 进度行里带上的目标词条（最多 3 条）。
String _attrsText(OwnedFormationFlag f, WashRule rule) {
  final attrs = rule.keep.isEmpty
      ? f.attrs.keys.take(2).toList(growable: false)
      : rule.keep.map((k) => k.attr).take(3).toList(growable: false);
  return <String>[
    for (final a in attrs) '${featherAttrName(a)} ${f.attrValue(a)}',
  ].join(' · ');
}

String _names(List<String> names) =>
    names.take(3).join('、') + (names.length > 3 ? ' 等 ${names.length} 件' : '');
