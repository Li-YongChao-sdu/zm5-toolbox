import '../core/util.dart';
import '../domain/feather.dart';
import '../domain/mirror.dart';
import 'task.dart';

/// 「羽毛洗练」—— 只用**免费次数**，按用户排好的顺序逐根洗。
///
/// 用户 2026-10-21 拍板：
/// * 不展示背包里没镶嵌的羽毛（官方面板也只列已镶嵌的，`WashFeatherView.as:239-282`）；
/// * 先不做消耗羽枝/凤绒的档位，只用免费次数；
/// * VIP8 起免费洗练可以保留原属性，低于 VIP8 直接替换（`isFeatherResetKeep`）；
/// * 保留条件只做「全部满足」；洗出一条目标就自动锁住，再洗其余词条
///   （多条目标不按槽位数提前拦，锁满槽位就停）；
/// * 不设每根洗练上限 —— 免费次数本身是有限额度，洗完就停。
///
/// 官方依据：
/// * 免费洗练 `scene.wingHandler.featherVIPRest`，请求体
///   `{entityId, lock:[属性名...], index:0}`（`BasicViewWash.as:305-311`、
///   `WingProxy.as:124-139`）。
/// * 免费次数 = `VIP.featherResetNum − everyDaySetting.featherResetNum`
///   （`VipModelManager.as:157-160`）。
/// * `needReplace` 为真才弹保留/替换；为假服务端已直接替换
///   （`WingProxy.as:141-153`）。确认路由 `scene.wingHandler.featherSureRest`
///   `{entityId, replace}`（`FeatherSureMediator.as:22-43`）。
/// * 锁定最多「当前词条数 − 1」，不能全锁（`BasicViewWash.as:141-145`，Tips 80）。
const List<String> featherWashRoutes = <String>[
  'scene.wingHandler.featherVIPRest',
  'scene.wingHandler.featherSureRest',
];

const String kFeatherWashRoute = 'scene.wingHandler.featherVIPRest';
const String kFeatherWashSureRoute = 'scene.wingHandler.featherSureRest';

class FeatherWashTask implements Task {
  const FeatherWashTask();

  @override
  TaskInfo get info => TaskInfo(
    type: 'feather_wash',
    title: '羽毛洗练',
    // 任务说明：任务行问号 + 配置弹窗副标题，两处同一份（与其他任务一致）。
    description: '只用免费次数，按顺序逐根洗，洗出目标词条就自动锁定、再洗其余词条，'
        '全部目标达到或次数用完即停；VIP8 未达到条件则保留原属性，'
        'VIP8 以下直接替换，无法保留原属性',
    group: '每日',
    sub: '洗练',
    routes: featherWashRoutes,
    // 只消耗免费次数，不发背包道具。
    bagRewards: const BagRewards.none(),
    paramsFor: featherWashParams,
    summarize: _summarize,
    statusCopy: const TaskStatusCopy(
      ready: '按顺序洗练',
      done: '目标已达标',
      blocked: '没有可洗羽毛',
    ),
  );

  @override
  Future<TaskResult> run(TaskContext ctx) => runFeatherWash(ctx);
}

/// 配置参数：整份配置放在 `config` 一个 Map 里，由专用编辑器渲染。
List<TaskParam> featherWashParams(DailyContext ctx) => <TaskParam>[
  TaskParam(
    key: 'config',
    label: '洗练设置',
    kind: TaskParamKind.custom,
    editor: 'featherWash',
    wide: true,
    def: const <String, Object?>{},
    validator: (values) => validateFeatherWashConfig(values['config'], ctx),
  ),
];

String _summarize(Map<String, Object?> params) {
  final c = FeatherWashConfig.fromJson(params['config']);
  if (c.mode == FeatherWashMode.auto) return '全自动';
  if (c.priority.isEmpty) return '未配置';
  return '${c.priority.length} 根';
}

/// 点「保存/加入/运行」时的校验：只拦**配置错误**，不拦“今天没次数”。
String? validateFeatherWashConfig(Object? raw, DailyContext ctx) {
  final config = FeatherWashConfig.fromJson(raw);
  // 全自动没有顺序 / 目标可配，不拦。
  if (config.mode == FeatherWashMode.auto) return null;
  if (config.priority.isEmpty) return '请把要洗的羽毛加入洗练顺序';
  if (!ctx.feathersKnown) return null; // 读不到存档：先不拦

  final byId = <String, OwnedFeather>{
    for (final f in ctx.feathers) f.entityId: f,
  };
  if (byId.isEmpty) return '没有可洗的羽毛（洗练面板只认已镶嵌的羽毛）';

  final table = ctx.tables?.call('Feather');
  if (table == null) return '羽毛资料未加载，请先更新配置';

  for (final eid in config.priority) {
    final f = byId[eid];
    if (f == null) continue; // 暂时不在翅膀上：保留配置，运行时会跳过
    final rule = config.rules[eid];
    final label = f.name.isNotEmpty ? f.name : (rule?.name ?? '这根羽毛');
    if (rule == null || (rule.keep.isEmpty && !featherLockedAll(f, rule))) {
      return '请给「$label」添加至少一条保留条件';
    }
    final problem = featherRuleProblem(f, rule, table);
    if (problem != null) return '「$label」：$problem';
  }
  return null;
}

/// 本次要发给服务端的锁定词条：显式锁定 + 当前已经满足的保留条件。
///
/// 这就是「目标词条出现一条就自动锁住，再洗其余词条」的实现：已经洗出来的
/// 目标词条下一轮会进 `lock`，不会再被洗掉；未出现的继续随机。
List<String> _locksFor(OwnedFeather f, FeatherRule rule) {
  final locks = <String>{
    for (final a in rule.lock)
      if (f.attrs.containsKey(a)) a,
    for (final k in rule.keep)
      if (featherKeepMeets(f, k)) k.attr,
  };
  return <String>[
    for (final a in kFeatherAttrs)
      if (locks.contains(a)) a,
  ];
}

/// 执行入口（导出给单测）。
Future<TaskResult> runFeatherWash(TaskContext ctx) async {
  var config = FeatherWashConfig.fromJson(ctx.params['config']);
  if (config.mode == FeatherWashMode.auto) return _runAutoFeatherWash(ctx);
  if (config.priority.isEmpty) {
    return TaskResult.fail('未配置洗练顺序，无法洗练');
  }

  final daily = ctx.daily;
  if (daily == null) return TaskResult.fail('没有存档信息，未执行');
  if (!daily.feathersKnown) return TaskResult.fail('读取不到羽毛信息，未执行');
  if (daily.feathers.isEmpty) {
    return TaskResult.fail('没有已装备翅膀上的羽毛，未执行');
  }

  final featherTable = ctx.tables?.call('Feather');
  final qualityTable = ctx.tables?.call('QualityColor');
  final vipTable = ctx.tables?.call('VIP');
  if (featherTable == null || vipTable == null) {
    return TaskResult.fail('配置表未加载，未执行');
  }

  final free = featherFreeStatusOf(
    vipLevel: daily.vipLevel,
    everyDay: daily.everyDay,
    vipTable: vipTable,
  );
  if (!free.known) return TaskResult.fail('VIP 配置未加载，未执行');
  if (free.left <= 0) return TaskResult.ok('今日免费次数已用尽，未洗练');

  final byId = <String, OwnedFeather>{
    for (final f in daily.feathers) f.entityId: f,
  };
  final canKeep = free.canKeep;
  var freeLeft = free.left;
  var washes = 0;

  final met = <String>[];
  final notMet = <String>[];
  final skipped = <String>[];

  outer:
  for (final eid in config.priority) {
    final found = byId[eid];
    final initialRule = config.rules[eid];
    if (found == null) {
      skipped.add(initialRule?.name ?? '一根羽毛');
      ctx.log.debug('task', '羽毛洗练：找不到 $eid，跳过');
      continue;
    }
    var current = found;
    final label = current.name.isNotEmpty
        ? current.name
        : (initialRule?.name ?? '羽毛');
    if (initialRule == null) {
      skipped.add(label);
      ctx.log.debug('task', '羽毛洗练：$label 未配置保留条件，跳过');
      continue;
    }
    var rule = initialRule;
    // 进这一步先吸收「当前已经满足」的目标：条件 → lock，并落盘。
    final normalized = absorbFeatherMet(current, rule);
    if (!featherRuleEquals(rule, normalized)) {
      rule = normalized;
      config = config.withRule(eid, rule);
      ctx.params['config'] = config.toJson();
      await ctx.saveParams();
    }
    if (featherLockedAll(current, rule)) {
      met.add(label);
      ctx.log.debug('task', '羽毛洗练：$label 词条已全部锁定，跳过');
      continue;
    }
    if (rule.keep.isEmpty) {
      skipped.add(label);
      ctx.log.debug('task', '羽毛洗练：$label 没有剩余目标，跳过');
      continue;
    }
    final problem = featherRuleProblem(current, rule, featherTable);
    if (problem != null) {
      skipped.add(label);
      ctx.log.warn('task', '羽毛洗练：$label $problem，跳过');
      continue;
    }

    var reached = false;
    while (freeLeft > 0) {
      final locks = _locksFor(current, rule);
      // 所有词条都被锁住 = 已经没有可洗的槽位；目标没全达成就只能停在这里。
      if (locks.length >= current.attrs.length) {
        ctx.log.debug('task', '羽毛洗练：$label 词条已全部锁定，停止');
        break;
      }
      final raw = await call(ctx, kFeatherWashRoute, <String, Object?>{
        'entityId': current.entityId,
        'lock': locks,
        'index': 0,
      });
      final body = successBodyOf(raw);
      if (body == null) {
        return TaskResult.fail(
          '洗练失败：${serverError(raw) ?? '无有效回包'}（已洗 $washes 次）',
        );
      }
      washes++;
      freeLeft = _freeLeftAfter(body, total: free.total, before: freeLeft);

      final candidate = featherFromNode(
        body['feather'],
        role: current.role,
        pos: current.pos,
      );
      if (candidate == null) {
        return TaskResult.fail('洗练回包缺少羽毛数据（已洗 $washes 次）');
      }

      final meets = featherMeets(candidate, rule);
      // 多目标策略：只要这次多洗出一个目标词条，就保留这次结果；下一轮它会进 lock。
      final gainedTarget = <String>[
        for (final k in rule.keep)
          if (!featherKeepMeets(current, k) && featherKeepMeets(candidate, k))
            k.attr,
      ].isNotEmpty;
      final keepCandidate = meets || gainedTarget;
      final needReplace = asBool(body['needReplace']);
      var applied = false;
      if (needReplace) {
        // VIP8+ 才有保留能力；没有保留能力就接受服务端的替换结果。
        final replace = canKeep ? keepCandidate : true;
        final cr = await call(ctx, kFeatherWashSureRoute, <String, Object?>{
          'entityId': current.entityId,
          'replace': replace,
        });
        final cb = successBodyOf(cr);
        if (cb == null) {
          return TaskResult.fail(
            '洗练确认失败：${serverError(cr) ?? '无有效回包'}（已洗 $washes 次）',
          );
        }
        applied = replace;
      } else {
        // 服务端已经直接替换（VIP8 以下正常路径）。
        applied = true;
        if (!keepCandidate && canKeep) {
          ctx.log.warn('task', '羽毛洗练：$label 服务端未给保留选项，已直接替换');
        }
      }

      if (applied) {
        current = candidate;
        byId[eid] = candidate;
        // 把这次新达标的目标从「条件」移到「锁定」，并立刻落盘。
        final next = absorbFeatherMet(current, rule);
        if (!featherRuleEquals(rule, next)) {
          rule = next;
          config = config.withRule(eid, rule);
          ctx.params['config'] = config.toJson();
          await ctx.saveParams();
        }
      }
      ctx.progress(
        label: '羽毛洗练',
        scope: label,
        done: washes,
        phase: _attrsText(current, rule, qualityTable),
      );

      if (featherLockedAll(current, rule)) {
        reached = true;
        break;
      }
    }

    if (reached) {
      met.add(label);
      continue;
    }
    if (freeLeft <= 0) {
      notMet.add(label);
      break outer;
    }
    // 正常不会走到这里（只有 freeLeft 用完或达标才退出）。
    notMet.add(label);
  }

  final targetCount = config.priority.length;
  final parts = <String>['洗练 $washes 次', '达标 ${met.length}/$targetCount 根'];
  if (met.isNotEmpty) parts.add('已达标：${_names(met)}');
  if (notMet.isNotEmpty) parts.add('未达标：${_names(notMet)}');
  if (skipped.isNotEmpty) parts.add('跳过：${_names(skipped)}');
  if (freeLeft <= 0) parts.add('今日次数已用尽');
  final message = parts.join('；');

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

/// 全自动洗练：只洗**角色1当前穿戴翅膀**上的羽毛。
///
/// 用户 2026-11-10 定、2026-11-11 调整：
/// * 按羽毛品质降序、同品质按当前总战力**升序**（先洗战力低的）；
/// * 每根用 [featherAutoTargetsOf] 生成目标（先攻/暴/幸/闪，再回血/回魔），
///   只锁「已达到最高档」的词条；洗完一次吸收新达标词条；
/// * 槽位全锁或免费次数用完即停；
/// * 不写回 `config` 的 priority / rules（自定义配置不会被污染）。
Future<TaskResult> _runAutoFeatherWash(TaskContext ctx) async {
  final daily = ctx.daily;
  if (daily == null) return TaskResult.fail('没有存档信息，未执行');
  if (!daily.feathersKnown) return TaskResult.fail('读取不到羽毛信息，未执行');

  final featherTable = ctx.tables?.call('Feather');
  final qualityTable = ctx.tables?.call('QualityColor');
  final vipTable = ctx.tables?.call('VIP');
  final powerTable = ctx.tables?.call('PowerAttribute');
  if (featherTable == null ||
      qualityTable == null ||
      vipTable == null ||
      powerTable == null) {
    return TaskResult.fail('配置表未加载，未执行');
  }
  final coefficients = featherPowerCoefficientsOf(powerTable);
  if (coefficients.isEmpty) return TaskResult.fail('战力系数未加载，未执行');

  final free = featherFreeStatusOf(
    vipLevel: daily.vipLevel,
    everyDay: daily.everyDay,
    vipTable: vipTable,
  );
  if (!free.known) return TaskResult.fail('VIP 配置未加载，未执行');
  if (free.left <= 0) return TaskResult.ok('今日免费次数已用尽，未洗练');

  final feathers = <OwnedFeather>[
    for (final f in daily.feathers)
      if (f.role == 'p1' && f.wingKey.startsWith('p1:')) f,
  ];
  if (feathers.isEmpty) return TaskResult.fail('角色1当前翅膀上没有羽毛，未执行');

  final totalPower = <String, int>{
    for (final f in feathers) f.entityId: featherPowerOf(f.attrs, powerTable) ?? 0,
  };
  feathers.sort((a, b) {
    final byQuality = b.quality.compareTo(a.quality);
    if (byQuality != 0) return byQuality;
    final byPower = totalPower[a.entityId]!.compareTo(totalPower[b.entityId]!);
    if (byPower != 0) return byPower;
    return a.entityId.compareTo(b.entityId);
  });

  final canKeep = free.canKeep;
  var freeLeft = free.left;
  var washes = 0;
  var warnedNoKeep = false;

  final met = <String>[];
  final notMet = <String>[];
  final skipped = <String>[];

  for (final initial in feathers) {
    if (freeLeft <= 0) break;
    final label = initial.name.isNotEmpty ? initial.name : '羽毛';
    final row = featherRowOf(featherTable, initial.id);
    if (row == null) {
      skipped.add(label);
      ctx.log.warn('task', '羽毛洗练（全自动）：$label 缺少配置，跳过');
      continue;
    }
    final targets = featherAutoTargetsOf(
      row: row,
      qualityColor: qualityTable,
      coefficients: coefficients,
    );
    if (targets.isEmpty) {
      skipped.add(label);
      ctx.log.warn('task', '羽毛洗练（全自动）：$label 没有可达目标，跳过');
      continue;
    }
    // 六类目标已经按战力排好：前 4 个先锁，剩下 2 个（回血/回魔）后锁。
    // 品质 1 的雪鸟会自然把回魔排进前 4，而不是被写死到最后。
    final phases = <List<FeatherPowerEntry>>[
      targets.take(4).toList(growable: false),
      targets.skip(4).toList(growable: false),
    ];

    var current = initial;
    var rule = FeatherRule(id: initial.id, name: label);
    for (var p = 0; p < phases.length; p++) {
      if (freeLeft <= 0) break;
      if (featherLockedAll(current, rule)) break;
      final phase = phases[p];
      if (phase.isEmpty) continue;
      final phaseKeeps = <FeatherKeep>[
        for (final t in phase)
          FeatherKeep(attr: t.attr, min: t.min, max: t.max),
      ];
      final remainingKeeps = <FeatherKeep>[
        for (var q = p + 1; q < phases.length; q++)
          for (final t in phases[q])
            FeatherKeep(attr: t.attr, min: t.min, max: t.max),
      ];
      rule = _absorbAutoPhase(
        current,
        rule.copyWith(keep: phaseKeeps),
        remainingKeeps,
      );
      if (featherLockedAll(current, rule)) break;
      // 本阶段的目标已经全在最高档 → 直接进入下一阶段。
      if (phase.every((t) => rule.lock.contains(t.attr))) continue;

      while (freeLeft > 0) {
        if (rule.keep.isEmpty) break; // 这一阶段的目标已全锁住
        final locks = _locksFor(current, rule);
        // 所有词条都被锁住 = 没有可洗的槽位。
        if (locks.length >= current.attrs.length) break;
        final raw = await call(ctx, kFeatherWashRoute, <String, Object?>{
          'entityId': current.entityId,
          'lock': locks,
          'index': 0,
        });
        final body = successBodyOf(raw);
        if (body == null) {
          return TaskResult.fail(
            '洗练失败：${serverError(raw) ?? '无有效回包'}（已洗 $washes 次）',
          );
        }
        washes++;
        freeLeft = _freeLeftAfter(body, total: free.total, before: freeLeft);

        final candidate = featherFromNode(
          body['feather'],
          role: current.role,
          pos: current.pos,
        );
        if (candidate == null) {
          return TaskResult.fail('洗练回包缺少羽毛数据（已洗 $washes 次）');
        }

        final keepCandidate =
            featherMeets(candidate, rule) ||
            <String>[
              for (final k in rule.keep)
                if (!featherKeepMeets(current, k) &&
                    featherKeepMeets(candidate, k))
                  k.attr,
            ].isNotEmpty;
        final needReplace = asBool(body['needReplace']);
        var applied = false;
        if (needReplace) {
          final replace = canKeep ? keepCandidate : true;
          final cr = await call(ctx, kFeatherWashSureRoute, <String, Object?>{
            'entityId': current.entityId,
            'replace': replace,
          });
          final cb = successBodyOf(cr);
          if (cb == null) {
            return TaskResult.fail(
              '洗练确认失败：${serverError(cr) ?? '无有效回包'}（已洗 $washes 次）',
            );
          }
          applied = replace;
        } else {
          applied = true;
          // VIP8 以下服务端直接替换：非目标属性也一起被换掉，要说清楚。
          if (!canKeep && !keepCandidate && !warnedNoKeep) {
            warnedNoKeep = true;
            ctx.log.warn(
              'task',
              '羽毛洗练（全自动）：VIP8 以下无法保留非目标属性，结果已被服务端替换',
            );
          }
        }

        if (applied) {
          current = candidate;
          rule = _absorbAutoPhase(current, rule, remainingKeeps);
        }
        ctx.progress(
          label: '羽毛洗练',
          scope: label,
          done: washes,
          phase: _attrsText(current, rule, qualityTable),
        );
        if (featherLockedAll(current, rule)) break;
        // 这一阶段的目标都锁住了 → 交给下一阶段。
        if (phase.every((t) => rule.lock.contains(t.attr))) break;
      }
    }

    if (featherLockedAll(current, rule)) {
      met.add(label);
    } else {
      notMet.add(label);
      if (freeLeft <= 0) break;
    }
  }

  final targetCount = feathers.length;
  final parts = <String>['洗练 $washes 次', '达标 ${met.length}/$targetCount 根'];
  if (met.isNotEmpty) parts.add('已达标：${_names(met)}');
  if (notMet.isNotEmpty) parts.add('未达标：${_names(notMet)}');
  if (skipped.isNotEmpty) parts.add('跳过：${_names(skipped)}');
  if (freeLeft <= 0) parts.add('今日次数已用尽');
  final message = parts.join('；');

  ctx.finishProgress();
  if (washes == 0) {
    if (met.length == targetCount && met.isNotEmpty) {
      return TaskResult.ok('全部词条已锁定，无需洗练');
    }
    return TaskResult.ok(message);
  }
  if (ctx.failures.isNotEmpty) {
    return TaskResult.fail('$message；${ctx.summarize()}');
  }
  return TaskResult.ok(message);
}

/// 全自动的阶段吸收：复用 [absorbFeatherMet] 的「达标 → lock」状态机。
///
/// 但它把「本阶段目标全达」当成完成态、顺手把剩余槽位也锁上（自定义模式确实
/// 表示洗完了）。全自动还有下一阶段，不能提前锁死；这时只保留真正达标的词条，
/// 把后续阶段的目标继续留在 `keep` 里。没有后续阶段时按原状态机收尾。
FeatherRule _absorbAutoPhase(
  OwnedFeather feather,
  FeatherRule rule,
  List<FeatherKeep> remaining,
) {
  final next = absorbFeatherMet(feather, rule);
  if (remaining.isEmpty || next.keep.isNotEmpty) return next;
  // next.keep 为空 = 本阶段目标全达（或槽位已锁满）。槽位真锁满时按完成态处理。
  final locks = <String>{
    ...rule.lock,
    for (final k in rule.keep)
      if (featherKeepMeets(feather, k)) k.attr,
  };
  final lockedAll =
      feather.attrs.isNotEmpty && feather.attrs.keys.every(locks.contains);
  if (lockedAll) return next;
  return rule.copyWith(
    lock: <String>[
      for (final a in kFeatherAttrs)
        if (locks.contains(a)) a,
    ],
    keep: remaining,
  );
}

/// 回包若带 `everyDaySetting.featherResetNum` 就以它为准；否则本地减 1。
int _freeLeftAfter(
  Map<String, Object?> body, {
  required int total,
  required int before,
}) {
  final eds = body['everyDaySetting'];
  if (eds is Map && eds.containsKey('featherResetNum')) {
    final used = asInt(eds['featherResetNum'], orElse: total - before + 1);
    return (total - used).clamp(0, total);
  }
  return (before - 1).clamp(0, total);
}

/// 进度行里带上的目标词条（最多 3 条）；品质表拿不到就只写数值。
String _attrsText(OwnedFeather f, FeatherRule rule, Object? qualityTable) {
  final attrs = rule.keep.isEmpty
      ? f.attrs.keys.take(2).toList(growable: false)
      : rule.keep.map((k) => k.attr).take(3).toList(growable: false);
  final parts = <String>[];
  for (final a in attrs) {
    final v = f.attrValue(a);
    final tier = qualityTierOf(qualityTable, a, v);
    parts.add(
      '${featherAttrName(a)} $v${tier == null ? '' : ' ${qualityTierName(tier)}'}',
    );
  }
  return parts.join(' · ');
}

String _names(List<String> names) =>
    names.take(3).join('、') + (names.length > 3 ? ' 等 ${names.length} 根' : '');
