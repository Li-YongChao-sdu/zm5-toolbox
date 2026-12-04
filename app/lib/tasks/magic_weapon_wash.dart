import '../core/util.dart';
import '../domain/magic_weapon.dart';
import '../domain/mirror.dart';
import '../domain/wash.dart';
import 'task.dart';

/// 「法宝洗练」—— 只用**免费次数**，按用户排好的顺序逐件洗。
///
/// 用户 2026-10-21 拍板：
/// * 只走免费次数，不做付费档；
/// * 目标只有两项（都可不选，但至少选一项）：
///   成长率 **大于** N、五行**包含**所选全部元素；
/// * 回包 `newMagicWeapon` 是**已经生效**的新法宝，没有保留 / 替换；
/// * 不设每件洗练上限 —— 免费次数本身是有限额度，洗完就停。
///
/// 官方依据：
/// * 免费洗练 `scene.magicWeaponHandler.tryResetAttrFreeVIP`，
///   请求体 `{entityId, attr: 3}`（`attr=3` = 同时重洗成长率与五行）。
/// * 免费次数 = `VIP.amuletResetNum − everyDaySetting.amuletResetCnt`。
const List<String> magicWeaponWashRoutes = <String>[
  'scene.magicWeaponHandler.tryResetAttrFreeVIP',
];

const String kMagicWeaponWashRoute =
    'scene.magicWeaponHandler.tryResetAttrFreeVIP';

class MagicWeaponWashTask implements Task {
  const MagicWeaponWashTask();

  @override
  TaskInfo get info => TaskInfo(
    type: 'magic_weapon_wash',
    title: '法宝洗练',
    // 任务说明：任务行问号 + 配置弹窗副标题，两处同一份（与其他任务一致）。
    description: '只用免费次数，按顺序逐件洗，全部达标或次数用完即停，'
        '属性直接替换，无法保留原属性',
    group: '每日',
    sub: '洗练',
    routes: magicWeaponWashRoutes,
    // 只消耗免费次数，不发背包道具。
    bagRewards: const BagRewards.none(),
    paramsFor: magicWeaponWashParams,
    summarize: _summarize,
    statusCopy: const TaskStatusCopy(
      ready: '按顺序洗练',
      done: '目标已达标',
      blocked: '没有可洗法宝',
    ),
  );

  @override
  Future<TaskResult> run(TaskContext ctx) => runMagicWeaponWash(ctx);
}

/// 配置参数：整份配置放在 `config` 一个 Map 里，由专用编辑器渲染。
List<TaskParam> magicWeaponWashParams(DailyContext ctx) => <TaskParam>[
  TaskParam(
    key: 'config',
    label: '洗练设置',
    kind: TaskParamKind.custom,
    editor: 'magicWeaponWash',
    wide: true,
    def: const <String, Object?>{},
    validator: (values) => validateMagicWeaponWashConfig(values['config'], ctx),
  ),
];

String _summarize(Map<String, Object?> params) {
  final c = WashConfig.fromJson(params['config']);
  if (c.priority.isEmpty) return '未配置';
  return '${c.priority.length} 件';
}

/// 点「保存 / 加入 / 运行」时的校验：只拦**配置错误**，不拦「今天没次数」。
String? validateMagicWeaponWashConfig(Object? raw, DailyContext ctx) {
  final config = WashConfig.fromJson(raw);
  if (config.priority.isEmpty) return '请把要洗的法宝加入洗练顺序';

  final parsed = magicWeaponsOf(ctx.rawInfo);
  if (!parsed.known) return null; // 读不到存档：先不拦
  if (parsed.weapons.isEmpty) return '没有可洗法宝（角色装备和背包里都没有）';

  final byId = <String, OwnedMagicWeapon>{
    for (final w in parsed.weapons) w.entityId: w,
  };
  final table = ctx.tables?.call('Magicweapon');
  final needsTable = config.priority.any((eid) {
    final w = byId[eid];
    final rule = config.rules[eid];
    return w != null && rule != null && rule.checkGrowth;
  });
  if (needsTable && table == null) return '法宝资料未加载，请先更新配置';
  // 五行品质上限表（`MagicweaponEments`）：没有表就不按上限拦。
  final ements = ctx.tables?.call('MagicweaponEments');

  for (final eid in config.priority) {
    final w = byId[eid];
    if (w == null) continue; // 暂时不在：保留配置，运行时会跳过
    final rule = config.rules[eid];
    final label = _labelOf(w, rule);
    if (rule == null || (!rule.checkGrowth && !rule.checkFive)) {
      return '请给「$label」至少勾选成长率或五行其中一项';
    }
    if (rule.checkFive) {
      if (rule.fiveElements.isEmpty) {
        return '请给「$label」至少选择一个五行';
      }
      if (rule.fiveElements.any((e) => e < 1 || e > 5)) {
        return '「$label」的五行目标无效';
      }
      final cap = fiveElementCapOf(magicWeaponRowOf(table, w.id), ements);
      if (cap != null && rule.fiveElements.length > cap) {
        return '「$label」的五行目标最多 $cap 个（品质上限）';
      }
    }
    if (rule.checkGrowth) {
      final range = growthRangeOf(magicWeaponRowOf(table, w.id));
      if (range == null) return '「$label」缺少成长率范围';
      // 成长率目标是**严格大于** growthMin：上限那一点永远达不到。
      if (range.max <= range.min) {
        return '「$label」的成长率范围无效（${range.min}~${range.max}）';
      }
      if (rule.growthMin >= range.max) {
        return '「$label」的成长率目标要小于 ${range.max}';
      }
      if (rule.growthMin < range.min) {
        return '「$label」的成长率目标要在 ${range.min}~${range.max} 之间';
      }
    }
  }
  return null;
}

/// 执行入口（导出给单测）。
Future<TaskResult> runMagicWeaponWash(TaskContext ctx) async {
  final config = WashConfig.fromJson(ctx.params['config']);
  if (config.priority.isEmpty) {
    return TaskResult.fail('未配置洗练顺序，无法洗练');
  }

  final daily = ctx.daily;
  if (daily == null) return TaskResult.fail('没有存档信息，未执行');
  final parsed = magicWeaponsOf(daily.rawInfo);
  if (!parsed.known) return TaskResult.fail('读取不到法宝信息，未执行');
  if (parsed.weapons.isEmpty) return TaskResult.fail('没有法宝，未执行');

  final vipTable = ctx.tables?.call('VIP');
  if (vipTable == null) return TaskResult.fail('配置表未加载，未执行');
  final free = washFreeStatusOf(
    vipLevel: daily.vipLevel,
    everyDay: daily.everyDay,
    vipTable: vipTable,
    totalField: 'amuletResetNum',
    usedField: 'amuletResetCnt',
  );
  if (!free.known) return TaskResult.fail('VIP 配置未加载，未执行');
  if (free.left <= 0) return TaskResult.ok('今日次数已用尽，未洗练');

  final byId = <String, OwnedMagicWeapon>{
    for (final w in parsed.weapons) w.entityId: w,
  };
  var freeLeft = free.left;
  var washes = 0;

  final met = <String>[];
  final notMet = <String>[];
  final skipped = <String>[];

  outer:
  for (final eid in config.priority) {
    final found = byId[eid];
    final rule = config.rules[eid];
    if (found == null) {
      skipped.add(rule != null && rule.name.isNotEmpty ? rule.name : '一件法宝');
      ctx.log.debug('task', '法宝洗练：找不到 $eid，跳过');
      continue;
    }
    final label = _labelOf(found, rule);
    // 无效目标（没配 / 两项都没勾 / 勾了五行却没选）不能去洗：否则每一轮都用
    // `magicTargetsMet` 恒 false 把免费次数白烧干净。
    if (rule == null ||
        (!rule.checkGrowth && !rule.checkFive) ||
        (rule.checkFive && rule.fiveElements.isEmpty)) {
      skipped.add(label);
      ctx.log.debug('task', '法宝洗练：$label 未配置洗练目标，跳过');
      continue;
    }
    if (magicTargetsMet(found, rule)) {
      met.add(label);
      ctx.log.debug('task', '法宝洗练：$label 已达标，跳过');
      continue;
    }

    var current = found;
    var reached = false;
    while (freeLeft > 0) {
      // 官方免费按钮缺省 attr=3：同时重洗成长率和五行。
      final raw = await call(ctx, kMagicWeaponWashRoute, <String, Object?>{
        'entityId': current.entityId,
        'attr': 3,
      });
      final body = successBodyOf(raw);
      if (body == null) {
        return TaskResult.fail(
          '洗练失败：${serverError(raw) ?? '无有效回包'}（已洗 $washes 次）',
        );
      }
      washes++;
      freeLeft = _freeLeftAfter(body, total: free.total, before: freeLeft);

      final candidate = magicWeaponFromNode(
        body['newMagicWeapon'],
        fallback: current,
      );
      if (candidate == null) {
        // 回包没带新法宝：再循环也是空转，直接失败让用户看到。
        return TaskResult.fail('洗练回包缺少法宝数据（已洗 $washes 次）');
      }
      // 回包就是已经生效的新法宝：本地 current 必须立刻换成它。
      current = candidate;
      byId[eid] = candidate;
      ctx.progress(
        label: '法宝洗练',
        scope: label,
        done: washes,
        phase: '成长率 ${current.growthRate} · 五行：${current.fiveText}',
      );
      if (magicTargetsMet(current, rule)) {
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
    // 正常不会走到这里（只有免费用完或达标才退出循环）。
    notMet.add(label);
  }

  final targetCount = config.priority.length;
  final parts = <String>['洗练 $washes 次', '达标 ${met.length}/$targetCount 件'];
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

/// 回包若带 `everyDaySetting.amuletResetCnt` 就以它为准；否则本地减 1。
int _freeLeftAfter(
  Map<String, Object?> body, {
  required int total,
  required int before,
}) {
  final eds = body['everyDaySetting'];
  if (eds is Map && eds.containsKey('amuletResetCnt')) {
    final used = asInt(eds['amuletResetCnt'], orElse: total - before + 1);
    return (total - used).clamp(0, total);
  }
  return (before - 1).clamp(0, total);
}

String _labelOf(OwnedMagicWeapon w, WashRule? rule) {
  if (w.name.isNotEmpty) return w.name;
  final name = rule?.name ?? '';
  if (name.isNotEmpty) return name;
  return w.id.isNotEmpty ? '法宝 ${w.id}' : '一件法宝';
}

String _names(List<String> names) =>
    names.take(3).join('、') + (names.length > 3 ? ' 等 ${names.length} 件' : '');
