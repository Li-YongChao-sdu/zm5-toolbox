import '../core/util.dart';
import '../domain/feather.dart';
import '../domain/mirror.dart';
import '../domain/rune.dart';
import '../domain/wash.dart';
import 'task.dart';

/// 「符魂洗练」—— 只用**免费次数**，按用户排好的顺序逐根洗已镶嵌的灵符。
///
/// 官方依据（2026-10-21 核对）：
/// * 洗练面板只列法宝上**已镶嵌**的灵符（`RuneWashView.updateInlay` 遍历
///   `magicItemVo.inlayInfo`）。
/// * 免费档 `scene.magicWeaponHandler.tryResetRuneAttr`，请求体
///   `{entityId, type: 2}`（`RuneWashView.as` 的 `param`；`type` = tab 下标，
///   免费档是第 3 个 tab，所以是 2）。
/// * 回包给候选 `newAttr`；单条条件命中才发
///   `scene.magicWeaponHandler.confirmResetRuneAttr`（body `{}`）。
///   不发确认 = 服务端保留原属性（`MagicWeaponProxy.washRuneBack`）。
/// * 免费次数 = `VIP.runeResetNum − everyDaySetting.runeResetNum`。
/// * 请求体**没有 `lock`**，所以符魂洗练不支持锁定词条。
///
/// 用户 2026-10-22 拍板：达标条件是**单条**「词条 > N」（不可叠加多条）——
/// 官方灵符两个词条之和有上限、两词条间有比例范围，一条「词条 > N」
/// 就足以确定洗练结果。
const List<String> runeWashRoutes = <String>[
  'scene.magicWeaponHandler.tryResetRuneAttr',
  'scene.magicWeaponHandler.confirmResetRuneAttr',
];

const String kRuneWashRoute = 'scene.magicWeaponHandler.tryResetRuneAttr';
const String kRuneWashSureRoute =
    'scene.magicWeaponHandler.confirmResetRuneAttr';

class RuneWashTask implements Task {
  const RuneWashTask();

  @override
  TaskInfo get info => TaskInfo(
    type: 'rune_wash',
    title: '符魂洗练',
    // 任务说明：任务行问号 + 配置弹窗副标题，两处同一份（与其他任务一致）。
    description: '只用免费次数，按顺序逐个洗，全部达标或次数用完即停，'
        '未达到条件则保留原属性',
    group: '每日',
    sub: '洗练',
    routes: runeWashRoutes,
    // 只消耗免费次数，不发背包道具。
    bagRewards: const BagRewards.none(),
    paramsFor: runeWashParams,
    summarize: _summarize,
    statusCopy: const TaskStatusCopy(
      ready: '按顺序洗练',
      done: '目标已达标',
      blocked: '没有可洗灵符',
    ),
  );

  @override
  Future<TaskResult> run(TaskContext ctx) => runRuneWash(ctx);
}

/// 配置参数：整份配置放在 `config` 一个 Map 里，由专用编辑器渲染。
List<TaskParam> runeWashParams(DailyContext ctx) => <TaskParam>[
  TaskParam(
    key: 'config',
    label: '洗练设置',
    kind: TaskParamKind.custom,
    editor: 'runeWash',
    wide: true,
    def: const <String, Object?>{},
    validator: (values) => validateRuneWashConfig(values['config'], ctx),
  ),
];

String _summarize(Map<String, Object?> params) {
  final c = WashConfig.fromJson(params['config']);
  if (c.priority.isEmpty) return '未配置';
  return '${c.priority.length} 个灵符';
}

/// 点「保存/加入/运行」时的校验：只拦**配置错误**，不拦“今天没次数”。
String? validateRuneWashConfig(Object? raw, DailyContext ctx) {
  final config = runeWashConfigOf(raw);
  if (config.priority.isEmpty) return '请把要洗的灵符加入洗练顺序';
  final parsed = runesOf(ctx.rawInfo);
  if (!parsed.known) return null; // 读不到存档：先不拦

  final byId = <String, OwnedRune>{for (final r in parsed.runes) r.entityId: r};
  if (byId.isEmpty) return '没有可洗的灵符（洗练面板只认已镶嵌的灵符）';

  final table = ctx.tables?.call('Rune');
  if (table == null) return '灵符资料未加载，请先更新配置';

  for (final eid in config.priority) {
    final r = byId[eid];
    if (r == null) continue; // 暂时不在法宝上：保留配置，运行时会跳过
    final rule = config.rules[eid];
    final label = r.name.isNotEmpty ? r.name : (rule?.name ?? '这根灵符');
    if (rule == null || rule.runeAttr.isEmpty) {
      return '请给「$label」设置达标条件';
    }
    final problem = runeRuleProblem(
      rule: rule,
      ranges: washRangesOf(runeRowOf(table, r.id)),
    );
    if (problem != null) return '「$label」：$problem';
  }
  return null;
}

/// 执行入口（导出给单测）。
Future<TaskResult> runRuneWash(TaskContext ctx) async {
  final config = runeWashConfigOf(ctx.params['config']);
  if (config.priority.isEmpty) {
    return TaskResult.fail('未配置洗练顺序，无法洗练');
  }

  final daily = ctx.daily;
  if (daily == null) return TaskResult.fail('没有存档信息，未执行');
  final parsed = runesOf(daily.rawInfo);
  if (!parsed.known) return TaskResult.fail('读取不到灵符信息，未执行');
  if (parsed.runes.isEmpty) {
    return TaskResult.fail('没有已镶嵌的灵符，未执行');
  }

  final runeTable = ctx.tables?.call('Rune');
  final qualityTable = ctx.tables?.call('QualityColor');
  final vipTable = ctx.tables?.call('VIP');
  if (runeTable == null || vipTable == null) {
    return TaskResult.fail('配置表未加载，未执行');
  }

  final free = washFreeStatusOf(
    vipLevel: daily.vipLevel,
    everyDay: daily.everyDay,
    vipTable: vipTable,
    totalField: 'runeResetNum',
    usedField: 'runeResetNum',
  );
  if (!free.known) return TaskResult.fail('VIP 配置未加载，未执行');
  if (free.left <= 0) return TaskResult.ok('今日免费次数已用尽，未洗练');

  final byId = <String, OwnedRune>{for (final r in parsed.runes) r.entityId: r};
  var freeLeft = free.left;
  var washes = 0;
  var confirmed = 0;

  final met = <String>[];
  final notMet = <String>[];
  final skipped = <String>[];

  outer:
  for (final eid in config.priority) {
    final found = byId[eid];
    final rule = config.rules[eid];
    if (found == null) {
      skipped.add(rule?.name ?? '一根灵符');
      ctx.log.debug('task', '符魂洗练：找不到 $eid，跳过');
      continue;
    }
    var current = found;
    final label = current.name.isNotEmpty ? current.name : (rule?.name ?? '灵符');
    if (rule == null || rule.runeAttr.isEmpty) {
      skipped.add(label);
      ctx.log.debug('task', '符魂洗练：$label 未配置达标条件，跳过');
      continue;
    }
    if (runeKeepMeets(current.attrs, rule)) {
      met.add(label);
      ctx.log.debug('task', '符魂洗练：$label 已达标，跳过');
      continue;
    }
    final problem = runeRuleProblem(
      rule: rule,
      ranges: washRangesOf(runeRowOf(runeTable, current.id)),
    );
    if (problem != null) {
      skipped.add(label);
      ctx.log.warn('task', '符魂洗练：$label $problem，跳过');
      continue;
    }

    var reached = false;
    while (freeLeft > 0) {
      final raw = await call(ctx, kRuneWashRoute, <String, Object?>{
        'entityId': current.entityId,
        'type': 2,
      });
      final body = successBodyOf(raw);
      if (body == null) {
        return TaskResult.fail(
          '洗练失败：${serverError(raw) ?? '无有效回包'}（已洗 $washes 次）',
        );
      }
      washes++;
      freeLeft = _freeLeftAfter(body, total: free.total, before: freeLeft);

      final candidate = runeFromNode(body['newAttr'], fallback: current);
      if (candidate == null) {
        return TaskResult.fail('洗练回包缺少灵符数据（已洗 $washes 次）');
      }

      // 单条条件不满足就**不发确认**：服务端保留原属性，继续下一轮。
      if (!runeKeepMeets(candidate.attrs, rule)) {
        ctx.progress(
          label: '符魂洗练',
          scope: label,
          done: washes,
          phase: _attrsText(candidate, rule, qualityTable),
        );
        continue;
      }

      final cr = await call(ctx, kRuneWashSureRoute, <String, Object?>{});
      final cb = successBodyOf(cr);
      if (cb == null) {
        return TaskResult.fail(
          '洗练确认失败：${serverError(cr) ?? '无有效回包'}（已洗 $washes 次）',
        );
      }
      confirmed++;
      // 确认回包可能带新的 `rune`；没有就用候选 `newAttr`。
      current = runeFromNode(cb['rune'], fallback: candidate) ?? candidate;
      byId[eid] = current;
      ctx.progress(
        label: '符魂洗练',
        scope: label,
        done: washes,
        phase: _attrsText(current, rule, qualityTable),
      );
      reached = true;
      break;
    }

    if (reached) {
      met.add(label);
      continue;
    }
    notMet.add(label);
    if (freeLeft <= 0) break outer;
  }

  final targetCount = config.priority.length;
  final parts = <String>[
    '洗练 $washes 次',
    '替换 $confirmed 次',
    '达标 ${met.length}/$targetCount',
  ];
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

/// 回包若带 `everyDaySetting.runeResetNum` 就以它为准；否则本地减 1。
int _freeLeftAfter(
  Map<String, Object?> body, {
  required int total,
  required int before,
}) {
  final eds = body['everyDaySetting'];
  if (eds is Map && eds.containsKey('runeResetNum')) {
    final used = asInt(eds['runeResetNum'], orElse: total - before + 1);
    return (total - used).clamp(0, total);
  }
  return (before - 1).clamp(0, total);
}

/// 进度行里带上的目标词条（最多 1 条：单条条件）；品质表拿不到就只写数值。
String _attrsText(OwnedRune rune, WashRule rule, Object? qualityTable) {
  final attrs = rule.runeAttr.isEmpty
      ? kFeatherAttrs.where((a) => rune.attrs.containsKey(a)).take(2).toList()
      : <String>[rule.runeAttr];
  final parts = <String>[];
  for (final a in attrs) {
    final v = rune.attrValue(a);
    final tier = qualityTierOf(qualityTable, a, v);
    parts.add(
      '${featherAttrName(a)} $v${tier == null ? '' : ' ${qualityTierName(tier)}'}',
    );
  }
  return parts.join(' · ');
}

String _names(List<String> names) =>
    names.take(3).join('、') + (names.length > 3 ? ' 等 ${names.length} 个' : '');
