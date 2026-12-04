/// **宝石镶嵌**（操作 → 装备养成）：把战力最高的宝石镶到角色 1 当前穿戴的装备上。
///
/// 官方依据：
/// * 镶嵌 `scene.equipHandler.inlay {entityId, i, itemId}`
///   （`modules/refine/view/InlayView.as:401-407`）；
/// * 摘除 `scene.equipHandler.uninlay {entityId, i}`
///   （`:340-344`）；
/// * 孔品质与同类型限制见 `domain/gem.dart` 文件头。
///
/// 两种模式：
/// * `highPower`（默认）：候选 = **全身所有宝石**（1p/2p 已镶、背包装备、
///   宠物装备、背包/仓库散装），可精确卸下别处那颗再镶到 1p —— 用户 2026-11-10
///   明确「宝石镶嵌肯定是统计所有的宝石，包括 p2 穿戴的宝石」；
/// * `custom`：只从用户勾选的宝石属性里挑。
///
/// 镶完 1p 后，如果「装备-宝石算法」开着，把剩下的散装宝石继续镶到
/// 其他装备 / 宠物装备的空孔上（只发 `inlay`，不做别的搬运）。
library;

import '../domain/gem.dart';
import '../domain/inventory_ops.dart' show takeFromWarehouse;
import '../domain/spend_plan.dart' show ItemNeed, SpendRequest, planSpend;
import '../domain/stock.dart'
    show Stock, StockScope, kBagWarehouseScope;
import 'bag_warehouse_helper.dart';
import 'equip_ops.dart' show requestOk;
import 'grow/grow_config.dart';
import 'task.dart';

const String kGemInlayRoute = 'scene.equipHandler.inlay';
const String kGemInlayUninlayRoute = 'scene.equipHandler.uninlay';

const String kGemInlayModeHighPower = 'highPower';
const String kGemInlayModeCustom = 'custom';
const String kGemInlayModeKey = 'mode';
const String kGemInlayTypesKey = 'types';
const String kGemInlayModeLabel = '模式';

/// 高战力 / 自定义（自定义时下面出现 12 类宝石勾选）。
const List<({String key, String label})> kGemInlayModes =
    <({String key, String label})>[
      (key: kGemInlayModeHighPower, label: '高战力'),
      (key: kGemInlayModeCustom, label: '自定义'),
    ];

List<TaskParam> gemInlayParams(DailyContext ctx) => <TaskParam>[
  growParam(label: '宝石', shortLabel: '宝石', editor: 'gemInlay'),
];

String gemInlaySummary(Map<String, Object?> params) {
  final cfg = _cfgOf(params);
  final mode = _modeOf(cfg);
  if (mode != kGemInlayModeCustom) return '高战力';
  final types = _typesOf(cfg);
  return types.isEmpty ? '未选择类型' : '${types.length} 类宝石';
}

class GemInlayTask implements Task {
  const GemInlayTask();

  @override
  TaskInfo get info => TaskInfo(
        type: 'gem_inlay',
        title: '宝石镶嵌',
        description: '把战力最高的宝石镶到角色 1 当前穿戴的装备上；开着宝石算法时也会用别处更强的',
        group: '操作',
        sub: '装备养成',
        hideInAll: true,
        routes: const <String>[
          kGemInlayRoute,
          kGemInlayUninlayRoute,
          // 只开装备-宝石算法、没开背包-仓库算法时，宝石要从仓库取到背包。
          'scene.recordHandler.warehouseToBag',
        ],
        bagRewards: const BagRewards.none(),
        paramsFor: gemInlayParams,
        summarize: gemInlaySummary,
        statusCopy: const TaskStatusCopy(
          ready: '可镶嵌',
          done: '已是最优',
          blocked: '没有可镶嵌的装备',
        ),
      );

  @override
  Future<TaskResult> run(TaskContext ctx) => runGemInlay(ctx);
}

Map<String, Object?> _cfgOf(Map<String, Object?> params) {
  final raw = params['cfg'];
  return raw is Map ? raw.cast<String, Object?>() : const <String, Object?>{};
}

String _modeOf(Map<String, Object?> cfg) =>
    '${cfg[kGemInlayModeKey] ?? kGemInlayModeHighPower}';

List<String> _typesOf(Map<String, Object?> cfg) {
  final raw = cfg[kGemInlayTypesKey];
  if (raw is! List) return const <String>[];
  return <String>[
    for (final v in raw)
      if ('$v'.trim().isNotEmpty) '$v'.trim(),
  ];
}

/// 执行入口（导出给单测）。
Future<TaskResult> runGemInlay(TaskContext ctx) async {
  final tables = ctx.tables;
  if (tables == null) return const TaskResult.fail('缺少配置表');
  final raw = ctx.saveInfo?.call();
  if (raw is! Map) return const TaskResult.fail('没有读到存档');
  final info = raw.cast<String, Object?>();
  final cfg = _cfgOf(ctx.params);
  final custom = _modeOf(cfg) == kGemInlayModeCustom;
  final allowed = custom ? _typesOf(cfg).toSet() : const <String>{};
  if (custom && allowed.isEmpty) {
    return const TaskResult.ok('还没有选择宝石类型');
  }

  final equipments = gemEquipmentsOf(info, tables, includeAll: true);
  final p1 = equipments.where((e) => e.place == GemPlace.p1).toList();
  final inventory = gemInventoryOf(
    info: info,
    tables: tables,
    includeAll: true,
    equipments: equipments,
  );

  final plan = planP1GemInlay(
    inventory: inventory,
    equipments: equipments,
    allowedAttrs: allowed,
    // 宝石镶嵌永远统计全身宝石（含 p2），目的就是给 p1 最高战力。
    includeAll: true,
  );
  if (plan.isEmpty) {
    if (p1.isEmpty) return const TaskResult.ok('没有可镶嵌的装备');
    if (!p1.any((e) => e.hasHole)) return const TaskResult.ok('没有对应宝石孔');
    final hasGem = p1.any((e) => e.inlays.any((id) => id != null));
    if (!hasGem && inventory.loose.isEmpty) {
      return const TaskResult.ok('没有可镶嵌的宝石');
    }
    return const TaskResult.ok('已是最优');
  }

  final before = _p1Power(inventory);
  var inlaid = 0;
  var removed = 0;

  for (final step in plan.steps) {
    if (ctx.shouldStop?.call() ?? false) break;
    final current = _liveMap(ctx);
    if (current == null) {
      ctx.log.warn('task', '读不到存档，宝石镶嵌已停');
      break;
    }
    final liveEquip = _equipmentOf(current, tables, step.entityId);
    if (liveEquip == null) {
      ctx.log.warn('task', '目标装备已变化，跳过一颗宝石');
      continue;
    }
    final holeGem = step.hole < liveEquip.inlays.length
        ? liveEquip.inlays[step.hole]
        : null;
    if (holeGem != step.replaceGemId) {
      // 这一孔已经被前面的动作改过，别把别的宝石误摘。
      ctx.log.warn('task', '「${liveEquip.name}」孔位状态已变化，跳过一颗宝石');
      continue;
    }

    if (step.replaceGemId != null) {
      if (!await _uninlay(ctx, step.entityId, step.hole)) break;
      removed++;
    }
    if (step.hasSource) {
      if (!await _uninlay(ctx, step.sourceEntityId, step.sourceHole)) break;
      removed++;
    }
    // 从别的装备卸下来的那颗，`uninlay` 回包本身就会放回背包，不用再取；
    // 散装 / 仓库的才需要确保它在背包里。
    if (!step.hasSource && !await _ensureGemInBag(ctx, step.gemId)) {
      ctx.log.warn('task', '宝石 ${_gemName(ctx, step.gemId)} 取不到背包');
      break;
    }
    if (!await _inlay(ctx, step.entityId, step.hole, step.gemId)) break;
    inlaid++;
  }

  // 剩余散装宝石继续镶到别的装备 / 宠物装备（只是补空孔，不替换）。
  var otherInlaid = 0;
  if (ctx.gemAlgoEnabled && !(ctx.shouldStop?.call() ?? false)) {
    final live = _liveMap(ctx);
    if (live != null) {
      final liveEquips = gemEquipmentsOf(live, tables, includeAll: true);
      final liveInv = gemInventoryOf(
        info: live,
        tables: tables,
        includeAll: true,
        equipments: liveEquips,
      );
      final rest = planInlayAll(inventory: liveInv, equipments: liveEquips);
      for (final step in rest.steps) {
        if (ctx.shouldStop?.call() ?? false) break;
        if (!await _ensureGemInBag(ctx, step.gemId)) break;
        if (!await _inlay(ctx, step.entityId, step.hole, step.gemId)) break;
        otherInlaid++;
      }
    }
  }

  final afterInfo = _liveMap(ctx);
  final after = afterInfo == null
      ? before
      : _p1Power(
          gemInventoryOf(
            info: afterInfo,
            tables: tables,
            includeAll: true,
          ),
        );
  final gain = after - before;
  final parts = <String>[
    '镶嵌 $inlaid 颗',
    if (removed > 0) '卸下 $removed 颗',
    if (otherInlaid > 0) '其它装备 $otherInlaid 颗',
    '战力 ${gain >= 0 ? '+' : ''}$gain',
  ];
  final text = parts.join(' · ');
  if (ctx.failures.isNotEmpty) {
    return TaskResult.fail('$text；${ctx.summarize()}');
  }
  return TaskResult.ok(text);
}

Map<String, Object?>? _liveMap(TaskContext ctx) {
  final raw = ctx.saveInfo?.call();
  return raw is Map ? raw.cast<String, Object?>() : null;
}

GemEquipment? _equipmentOf(
  Map<String, Object?> info,
  Object? Function(String) tables,
  String entityId,
) {
  for (final e in gemEquipmentsOf(info, tables, includeAll: true)) {
    if (e.entityId == entityId) return e;
  }
  return null;
}

int _p1Power(GemInventory inventory) {
  var sum = 0;
  for (final s in inventory.slots) {
    if (s.place != GemPlace.p1) continue;
    sum += s.info.power * s.count;
  }
  return sum;
}

String _gemName(TaskContext ctx, String gemId) =>
    ctx.itemName?.call(gemId) ?? gemId;

Future<bool> _ensureGemInBag(TaskContext ctx, String gemId) async {
  final inBag =
      ctx.bagCount?.call(gemId) ??
      ctx.stock.count(gemId, StockScope.bag).known;
  if (inBag != null && inBag > 0) return true;
  if (!ctx.gemAlgoEnabled) return false;
  // 开了背包-仓库算法：走统一取料通道。
  if (ctx.bagWarehouseEnabled) return ctx.ensureInBag(gemId, 1);
  // 只开装备-宝石算法、没开背包-仓库算法：宝石算法本身要求能统计仓库，
  // 这里对**宝石这一颗**强制从仓库取一次（只走 domain/inventory_ops 的搬运口）。
  final stock = Stock.of(
    ctx.saveInfo?.call(),
    warehouseEnabled: true,
    propTable: ctx.tables?.call('Prop'),
  );
  final plan = planSpend(
    stock,
    SpendRequest(
      items: <ItemNeed>[(alternatives: <String>[gemId], count: 1)],
      scope: kBagWarehouseScope,
    ),
    nameOf: ctx.itemName,
  );
  if (plan.isUnknown || plan.canStart) return true;
  if (plan.moves.isEmpty) return false;
  final out = await takeFromWarehouse(
    request: ctx.request,
    plan: plan,
    onMoved: (_, _) {},
    nameOf: ctx.itemName,
    log: (m) => ctx.log.debug('task', m),
  );
  return out.ok;
}

Future<bool> _inlay(
  TaskContext ctx,
  String entityId,
  int hole,
  String gemId,
) async {
  final resp = await safeRequest(ctx, kGemInlayRoute, <String, Object?>{
    'entityId': entityId,
    'i': hole,
    'itemId': gemId,
  });
  if (!requestOk(resp)) {
    ctx.failures.add('镶嵌没成功：${serverError(resp) ?? '服务端拒绝'}');
    return false;
  }
  return true;
}

Future<bool> _uninlay(TaskContext ctx, String entityId, int hole) async {
  final resp = await safeRequest(ctx, kGemInlayUninlayRoute, <String, Object?>{
    'entityId': entityId,
    'i': hole,
  });
  if (!requestOk(resp)) {
    ctx.failures.add('摘除没成功：${serverError(resp) ?? '服务端拒绝'}');
    return false;
  }
  return true;
}
