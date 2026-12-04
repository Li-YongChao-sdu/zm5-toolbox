/// 法宝养成任务族 —— **一步一条**（用户 2026-11-07 二次拍板：任务就是任务）：
///
/// * `magic_compose` 法宝合成 —— 消耗材料合出没拥有的法宝（**只合不穿**）；
/// * `magic_wear` 法宝穿戴 —— 把已拥有没穿戴的法宝穿上；
/// * `magic_level` 法宝升级 —— 连续升级到不能升；
/// * `magic_advance` 法宝进阶 —— 连续进阶到不能进；
/// * `magic_rune` 法宝符魂 —— 给**当前穿戴的法宝**逐孔装战力最高的同类符魂
///   （符魂从所有法宝 + 符魂包里收集；原 `rune_max_power`）。
///
/// 执行体是**同一套**状态机循环（`domain/magic_weapon_ops.dart` 的系列状态）：
/// `runMagicGrow` 仍是唯一入口（合并时代签名，测试/方案仍可用），每条任务传
/// 「只做哪几种状态」的集合。四态规则（`rules/grow.dart`）**不读任何任务参数**，
/// 只按存档状态表态。
///
/// 官方依据（不变）：
/// * 合成 `MagicContentMediator.as:35-41`：`scene.magicWeaponHandler.compose`；
/// * 升级 / 进阶 `:43-59`：`scene.magicWeaponHandler.upgrade|advance`；
/// * 材料高换低 `docs/mech/bag.md`：`scene.itemHandler.propExchange`；
/// * 符魂镶嵌 / 卸下 `MagicWeaponProxy.as:414-442`。
library;

import '../../core/util.dart';
import '../../domain/exchange_index.dart' show PropExchangeIndex;
import '../../domain/exchange_plan.dart';
import '../../domain/magic_weapon.dart'
    show OwnedMagicWeapon, magicWeaponFromNode;
import '../../domain/magic_weapon_ops.dart';
import '../../domain/mechanics/power.dart';
import '../../domain/mirror.dart' show successBodyOf;
import '../../domain/rune.dart' show runeRowOf;
import '../bag_warehouse_helper.dart';
import '../equip_ops.dart' show requestOk;
import '../exchange_exec.dart';
import '../task.dart';
import 'grow_config.dart';

const String kMagicGrowComposeRoute = 'scene.magicWeaponHandler.compose';
const String kMagicGrowWearRoute = 'scene.characterHandler.putOnEquip';
const String kMagicGrowUpgradeRoute = 'scene.magicWeaponHandler.upgrade';
const String kMagicGrowAdvanceRoute = 'scene.magicWeaponHandler.advance';
const String kMagicGrowExchangeRoute = 'scene.itemHandler.propExchange';
const String kMagicGrowInlayRoute = 'scene.magicWeaponHandler.inlayRune';
const String kMagicGrowUninlayRoute = 'scene.magicWeaponHandler.uninlayRune';

const List<String> kMagicGrowRoutes = <String>[
  kMagicGrowComposeRoute,
  kMagicGrowWearRoute,
  kMagicGrowUpgradeRoute,
  kMagicGrowAdvanceRoute,
  kMagicGrowExchangeRoute,
  kMagicGrowInlayRoute,
  kMagicGrowUninlayRoute,
];

/// 符魂对齐最多处理多少轮（每轮 = 一个孔，含可能的跨法宝卸下）。
const int kMagicGrowRuneRounds = 40;

const String kMagicScopeUnfinished = 'unfinished';
const String kMagicScopeAll = 'all';
const String kMagicScopePick = 'pick';

/// 步骤声明（runner 内部用：键稳定，改了会丢老配置）。
const GrowStep kMagicStepCompose = GrowStep(
  key: 'compose',
  label: '合成',
  def: false,
);

const GrowStep kMagicStepWear = GrowStep(key: 'wear', label: '穿戴', def: false);

const GrowStep kMagicStepLevel = GrowStep(key: 'level', label: '升级', def: true);

const GrowStep kMagicStepAdvance = GrowStep(
  key: 'advance',
  label: '进阶',
  def: true,
);

const GrowStep kMagicStepRune = GrowStep(key: 'rune', label: '符魂镶嵌', def: true);

// ---------------------------------------------------------------------------
// 任务（合成 / 穿戴 / 升级进阶 / 符魂；升级与进阶 2026-11-07 合并）
// ---------------------------------------------------------------------------

/// 配置对话框参数：列表单选（`editor: 'magicPicker'`），选择值存 `cfg['series']`。
List<TaskParam> magicPickerParams(DailyContext ctx) => <TaskParam>[
  TaskParam(
    key: 'cfg',
    label: '法宝',
    kind: TaskParamKind.custom,
    editor: 'magicPicker',
    wide: true,
    def: const <String, Object?>{},
    validator: (v) =>
        asInt(_asMap(v['cfg'])['series'], orElse: -1) < 0 ? '请选择法宝' : null,
  ),
];

/// 法宝合成：单选一个没拥有的法宝，用材料合出来。
class MagicComposeTask implements Task {
  const MagicComposeTask();

  @override
  TaskInfo get info => TaskInfo(
    type: 'magic_compose',
    title: '法宝合成',
    description: '选择一个没拥有的法宝，用材料合出来',
    group: '操作',
    sub: '法宝养成',
    hideInAll: true,
    routes: const <String>[kMagicGrowComposeRoute, kMagicGrowExchangeRoute],
    // 合成会给一件新法宝，具体是什么只有服务端回包才知道。
    bagRewards: const BagRewards.deferred(),
    paramsFor: magicPickerParams,
    summarize: (params) {
      final name = '${_asMap(params['cfg'])['name'] ?? ''}';
      return name.isEmpty ? '未选择法宝' : name;
    },
    statusCopy: const TaskStatusCopy(
      ready: '可合成',
      done: '都已拥有',
      blocked: '材料不足',
    ),
  );

  @override
  Future<TaskResult> run(TaskContext ctx) {
    final cfg = _asMap(ctx.params['cfg']);
    final series = asInt(cfg['series'], orElse: -1);
    if (series < 0) return Future.value(const TaskResult.fail('未选择法宝'));
    return runMagicSteps(
      ctx,
      kinds: const <MagicWeaponSeriesKind>{MagicWeaponSeriesKind.locked},
      exchangeDown: cfg['exchange'] == true,
      onlySeries: series,
    );
  }
}

/// 法宝穿戴：单选一个已拥有的法宝穿上。
class MagicWearTask implements Task {
  const MagicWearTask();

  @override
  TaskInfo get info => TaskInfo(
    type: 'magic_wear',
    title: '法宝穿戴',
    description: '选择一个已拥有的法宝穿到身上',
    group: '操作',
    sub: '法宝养成',
    hideInAll: true,
    routes: const <String>[kMagicGrowWearRoute],
    bagRewards: BagRewards.none(),
    paramsFor: magicPickerParams,
    summarize: (params) {
      final name = '${_asMap(params['cfg'])['name'] ?? ''}';
      return name.isEmpty ? '未选择法宝' : name;
    },
    statusCopy: const TaskStatusCopy(
      ready: '可穿戴',
      done: '已穿戴',
      blocked: '还没有法宝',
    ),
  );

  @override
  Future<TaskResult> run(TaskContext ctx) async {
    final series = asInt(_asMap(ctx.params['cfg'])['series'], orElse: -1);
    if (series < 0) return const TaskResult.fail('未选择法宝');
    final daily = ctx.daily;
    if (daily == null) return const TaskResult.fail('没有存档信息，未执行');
    final magic = ctx.tables?.call('Magicweapon');
    if (magic == null) return const TaskResult.fail('配置表未加载，未执行');
    final info = ctx.saveInfo?.call() ?? daily.rawInfo;
    // 穿戴与养成上限无关；系列候选仍沿用同一模型选择当前形态。
    final state = magicWeaponSeriesStatesOf(
      magicTable: magic,
      levelTable: ctx.tables?.call('MagicweaponLev'),
      advanceTable: ctx.tables?.call('MagicweaponAdvance'),
      info: info,
    ).where((s) => s.series == series).firstOrNull;
    if (state == null || !state.owned) return const TaskResult.fail('还没有这个法宝');
    if (_amuletOf(info)['entityId'] == state.entityId) {
      return const TaskResult.ok('已穿戴');
    }
    final raw = await call(ctx, kMagicGrowWearRoute, {
      'entityId': state.entityId,
      'type': 'amulet',
      'index': 0,
    });
    if (successBodyOf(raw) == null) return const TaskResult.fail('穿戴失败');
    if (_amuletOf(ctx.saveInfo?.call() ?? daily.rawInfo)['entityId'] !=
        state.entityId) {
      return const TaskResult.fail('穿戴结果未确认，未重复提交');
    }
    return const TaskResult.ok('穿戴 1次');
  }
}

/// 法宝升级进阶（2026-11-07 合并）：单选一个法宝，循环「升级 → 进阶」到不能再做。
class MagicLevelupTask implements Task {
  const MagicLevelupTask();

  @override
  TaskInfo get info => TaskInfo(
    type: 'magic_levelup',
    title: '法宝升级进阶',
    description: '选择一个法宝连续升级/进阶，材料不够或到顶自动停',
    group: '操作',
    sub: '法宝养成',
    hideInAll: true,
    routes: const <String>[kMagicGrowUpgradeRoute, kMagicGrowAdvanceRoute],
    bagRewards: BagRewards.none(),
    paramsFor: magicPickerParams,
    summarize: (params) {
      final name = '${_asMap(params['cfg'])['name'] ?? ''}';
      return name.isEmpty ? '未选择法宝' : name;
    },
    statusCopy: const TaskStatusCopy(
      ready: '可升级/进阶',
      done: '都已升满',
      blocked: '材料不足',
    ),
  );

  @override
  Future<TaskResult> run(TaskContext ctx) {
    final series = asInt(_asMap(ctx.params['cfg'])['series'], orElse: -1);
    if (series < 0) return Future.value(const TaskResult.fail('未选择法宝'));
    return runMagicSteps(
      ctx,
      kinds: const <MagicWeaponSeriesKind>{
        MagicWeaponSeriesKind.leveling,
        MagicWeaponSeriesKind.advanceReady,
      },
      exchangeDown: false,
      onlySeries: series,
    );
  }
}

/// 法宝符魂：只服务**当前穿戴的法宝**（用户 2026-11-10：不再选法宝），
/// 逐孔在该类别（`Rune.part` 0/1/2 = 天市/紫微/太微）里装战力最高的符魂。
/// 符魂来源 = 所有法宝上已镶嵌的 + 符魂包（不够就从别处拆）。
class MagicRuneTask implements Task {
  const MagicRuneTask();

  @override
  TaskInfo get info => TaskInfo(
    type: 'magic_rune',
    title: '法宝符魂',
    description: '给当前法宝逐孔装战力最高的同类符魂（会从其他法宝/符魂包里拆）',
    group: '操作',
    sub: '法宝养成',
    hideInAll: true,
    routes: const <String>[kMagicGrowInlayRoute, kMagicGrowUninlayRoute],
    bagRewards: BagRewards.none(),
    summarize: (_) => '',
    statusCopy: TaskStatusCopy(ready: '可镶嵌', done: '已是最优', blocked: '没有法宝'),
  );

  @override
  Future<TaskResult> run(TaskContext ctx) {
    if (wornAmuletOfInfo(ctx.saveInfo?.call()).isEmpty) {
      return Future.value(const TaskResult.ok('还没有穿戴法宝'));
    }
    return runMagicSteps(
      ctx,
      kinds: const <MagicWeaponSeriesKind>{},
      exchangeDown: false,
      runes: true,
    );
  }
}

// ---------------------------------------------------------------------------
// 共享执行体
// ---------------------------------------------------------------------------

/// 合并时代入口（导出给单测；[cfg] 缺省 = 读 `ctx.params['cfg']`）。
Future<TaskResult> runMagicGrow(TaskContext ctx, {GrowConfig? cfg}) {
  final config = cfg ?? GrowConfig.fromJson(ctx.params['cfg']);
  return runMagicSteps(
    ctx,
    kinds: <MagicWeaponSeriesKind>{
      if (config.does(kMagicStepCompose)) MagicWeaponSeriesKind.locked,
      if (config.does(kMagicStepWear)) MagicWeaponSeriesKind.wearReady,
      if (config.does(kMagicStepLevel)) MagicWeaponSeriesKind.leveling,
      if (config.does(kMagicStepAdvance)) MagicWeaponSeriesKind.advanceReady,
    },
    exchangeDown: config.option('exchangeDown'),
    runes: config.does(kMagicStepRune),
  );
}

/// 执行入口（导出给单测）：对范围内每个系列跑状态机，只做 [kinds] 里的状态。
///
/// * 范围 = 未满阶的系列（`kMagicScopeUnfinished`，与拆分前默认一致）；
///   [onlySeries] 非空 = 只处理这一个系列（2026-11-07 起各任务单选目标）；
/// * 「穿戴」：穿戴任务本身做；升级 / 进阶在**槽空时**顺手穿一次（机制前置）。
///   合成 / 符魂任务不做穿戴（2026-11-18 拍板：任务分开）；
/// * 状态不属于这次的范围 → 静默跳过（不刷「未勾选」日志）。
Future<TaskResult> runMagicSteps(
  TaskContext ctx, {
  required Set<MagicWeaponSeriesKind> kinds,
  required bool exchangeDown,
  bool runes = false,
  int? onlySeries,
}) async {
  final daily = ctx.daily;
  if (daily == null) return const TaskResult.fail('没有存档信息，未执行');

  final magicTable = ctx.tables?.call('Magicweapon');
  final levelTable = ctx.tables?.call('MagicweaponLev');
  final advanceTable = ctx.tables?.call('MagicweaponAdvance');
  if (magicTable == null || levelTable == null || advanceTable == null) {
    return const TaskResult.fail('配置表未加载，未执行');
  }

  final bases = baseMagicWeaponRows(magicTable);
  var selected = _seriesOf(ctx, bases, kMagicScopeUnfinished, const <String>[]);
  if (onlySeries != null) {
    selected = selected
        .where((b) => asInt(b.row['series']) == onlySeries)
        .toList(growable: false);
    if (selected.isEmpty) {
      return const TaskResult.fail('选中的法宝不在可操作范围（可能已满阶）');
    }
  }
  if (selected.isEmpty && !runes) {
    return const TaskResult.ok('没有可操作的法宝');
  }

  final exchangeIndex = exchangeDown
      ? magicWeaponOpsExchangeIndexOf(ctx.tables)
      : null;
  final log = GrowLog(ctx);
  final overrides = <int, OwnedMagicWeapon>{};
  var spirit =
      _spiritOf(ctx.saveInfo?.call()) ??
      (daily.spiritKnown ? daily.spirit : null);

  for (final base in selected) {
    final series = asInt(base.row['series']);
    for (var step = 0; step < kGrowMaxOpsPerStep; step++) {
      if (ctx.shouldStop?.call() ?? false) break;
      final info = ctx.saveInfo?.call() ?? daily.rawInfo;
      final state = magicWeaponSeriesStateOf(
        magicTable: magicTable,
        levelTable: levelTable,
        advanceTable: advanceTable,
        info: info,
        base: base,
        stock: ctx.stock,
        exchangeDown: exchangeDown,
        exchangeIndex: exchangeIndex,
        weaponOverride: overrides[series],
      );
      final allowed =
          kinds.contains(state.kind) ||
          // 槽空 = 升级 / 进阶的机制前置（不穿就没得练），这两个任务顺手穿一次；
          // 合成 / 符魂**不再顺手穿戴**（2026-11-18 用户拍板：任务分开，
          // 合成只管合，穿戴是单独一条）。
          (state.kind == MagicWeaponSeriesKind.wearReady &&
              _amuletSlotEmpty(info) &&
              (kinds.contains(MagicWeaponSeriesKind.leveling) ||
                  kinds.contains(MagicWeaponSeriesKind.advanceReady)));
      if (!state.operable) {
        // 只有**这次要做的**状态材料不足才记停住原因；别的前置状态静默跳过。
        // `insufficient` 按 actionLabel 归属到所属步骤（「合成」= locked…）。
        final ownKind = state.kind == MagicWeaponSeriesKind.insufficient
            ? _ownKindOf(state)
            : state.kind;
        if (state.kind != MagicWeaponSeriesKind.maxed &&
            kinds.contains(ownKind)) {
          log.stop(
            '${state.stepLabel}「${asStr(base.row['name'])}」'
            '${state.reason.isEmpty ? '无法继续' : state.reason}',
          );
        }
        break;
      }
      if (!allowed) break; // 这次不做这个状态（也不刷日志）。

      await ctx.ensureItemNeeds(state.itemNeeds);

      // 先按规划做高换低（只换物品，灵魂不换）。执行走唯一入口 `runExchangePlan`：
      // 它会先把源材料从仓库取到背包（`propExchange` 只认背包）再逐笔兑换。
      if (state.exchanges.isNotEmpty) {
        final exPlan = ExchangePlan(
          actions: <ExchangeAction>[
            for (final ex in state.exchanges)
              ExchangeAction(tId: ex.tId, sId: ex.sId, num: ex.count),
          ],
        );
        final out = await runExchangePlan(
          ctx,
          exPlan,
          route: kMagicGrowExchangeRoute,
        );
        if (!out.ok) {
          log.stop('${state.stepLabel}换材料失败（${out.reason ?? '服务端拒绝'}）');
          break;
        }
        if (out.count > 0) log.done('换材料', out.count, '个');
      }

      final op = _opOf(state);
      if (op == null) break;
      final raw = await call(ctx, op.route, op.body);
      if (successBodyOf(raw) == null) {
        log.stop('${state.stepLabel}失败');
        break;
      }
      log.done(state.stepLabel);

      // 回包带新法宝就用它兜底，让下一轮基于服务端已生效的结果。
      final next = state.kind == MagicWeaponSeriesKind.locked
          ? _composedWeaponOf(raw)
          : _weaponFromResponse(raw, fallback: state.weapon);
      if (next != null) overrides[series] = next;

      if (spirit != null && state.spiritCost > 0) {
        final nextSpirit = spirit - state.spiritCost;
        final mirror = _spiritOf(ctx.saveInfo?.call() ?? daily.rawInfo);
        spirit = mirror != null && mirror < nextSpirit ? mirror : nextSpirit;
      }

      // 读完这一轮再确认「确实变了」—— 没变就停，绝不在同一状态上重发。
      final after = magicWeaponSeriesStateOf(
        magicTable: magicTable,
        levelTable: levelTable,
        advanceTable: advanceTable,
        info: ctx.saveInfo?.call() ?? daily.rawInfo,
        base: base,
        stock: ctx.stock,
        exchangeDown: exchangeDown,
        exchangeIndex: exchangeIndex,
        weaponOverride: overrides[series],
      );
      if (!_weaponMoved(state, after)) {
        log.stop('${state.stepLabel}结果未变化');
        break;
      }
    }
  }

  if (runes) {
    await _inlayBestRunes(ctx, log);
  }

  if (ctx.failures.isNotEmpty) {
    return TaskResult.fail(
      '${log.build(fallback: '已全部满阶')}；${ctx.summarize()}',
    );
  }
  return TaskResult.ok(log.build(fallback: '已全部满阶'));
}

/// 按范围挑要养的系列（`pick` 只剩 runner 兼容用：拆分后的任务不再传清单）。
List<MagicWeaponConfigRow> _seriesOf(
  TaskContext ctx,
  List<MagicWeaponConfigRow> bases,
  String scope,
  List<String> picked,
) {
  final info = ctx.saveInfo?.call() ?? ctx.daily?.rawInfo;
  final owned = <int>{};
  if (info is Map) {
    final bag = info['bag'];
    final bucket = bag is Map ? bag['magicWeapon'] : null;
    if (bucket is Map) {
      for (final e in bucket.values) {
        final series = asInt(e is Map ? e['series'] : null);
        if (series != 0) owned.add(series);
      }
    }
    final worn = _amuletOf(info);
    final wornSeries = asInt(worn['series']);
    if (wornSeries != 0) owned.add(wornSeries);
  }

  if (scope == kMagicScopePick) {
    if (picked.isEmpty) return const <MagicWeaponConfigRow>[];
    return <MagicWeaponConfigRow>[
      for (final b in bases)
        if (picked.contains(b.configKey) ||
            picked.contains('${b.row['series']}'))
          b,
    ];
  }
  if (scope == kMagicScopeAll) return bases;

  // 未满阶：至少有一个能操作，或还没拥有（可以合成）。
  final magicTable = ctx.tables?.call('Magicweapon');
  final levelTable = ctx.tables?.call('MagicweaponLev');
  final advanceTable = ctx.tables?.call('MagicweaponAdvance');
  if (magicTable == null || levelTable == null || advanceTable == null) {
    return bases;
  }
  return <MagicWeaponConfigRow>[
    for (final b in bases)
      if (!_seriesMaxed(ctx, magicTable, levelTable, advanceTable, b, info)) b,
  ];
}

bool _seriesMaxed(
  TaskContext ctx,
  Object? magicTable,
  Object? levelTable,
  Object? advanceTable,
  MagicWeaponConfigRow base,
  Object? info,
) {
  final state = magicWeaponSeriesStateOf(
    magicTable: magicTable,
    levelTable: levelTable,
    advanceTable: advanceTable,
    info: info,
    base: base,
    stock: ctx.stock,
    exchangeDown: false,
    exchangeIndex: null,
  );
  return state.kind == MagicWeaponSeriesKind.maxed;
}

/// `insufficient` 状态的下一步归属（`actionLabel` = 官方步骤名）。
MagicWeaponSeriesKind _ownKindOf(MagicWeaponSeriesState state) =>
    switch (state.actionLabel) {
      '合成' => MagicWeaponSeriesKind.locked,
      '穿戴' => MagicWeaponSeriesKind.wearReady,
      '升级' => MagicWeaponSeriesKind.leveling,
      '进阶' => MagicWeaponSeriesKind.advanceReady,
      _ => MagicWeaponSeriesKind.maxed,
    };

/// 当前状态对应的一次请求；不可操作的状态返回 null。
({String route, Map<String, Object?> body})? _opOf(
  MagicWeaponSeriesState state,
) => switch (state.kind) {
  MagicWeaponSeriesKind.locked => (
    route: kMagicGrowComposeRoute,
    body: <String, Object?>{'magicWeaponId': state.baseKey, 'index': 0},
  ),
  MagicWeaponSeriesKind.wearReady => (
    route: kMagicGrowWearRoute,
    body: <String, Object?>{
      'entityId': state.entityId,
      'type': 'amulet',
      'index': 0,
    },
  ),
  MagicWeaponSeriesKind.leveling => (
    route: kMagicGrowUpgradeRoute,
    body: <String, Object?>{'entityId': state.entityId},
  ),
  MagicWeaponSeriesKind.advanceReady => (
    route: kMagicGrowAdvanceRoute,
    body: <String, Object?>{'entityId': state.entityId},
  ),
  _ => null,
};

OwnedMagicWeapon? _weaponFromResponse(
  Object? raw, {
  OwnedMagicWeapon? fallback,
}) {
  final body = successBodyOf(raw);
  if (body == null) return null;
  final node = body['magicWeapon'] ?? body['newMagicWeapon'];
  if (node is! Map) return null;
  return magicWeaponFromNode(node, fallback: fallback);
}

OwnedMagicWeapon? _composedWeaponOf(Object? raw) {
  final body = successBodyOf(raw);
  if (body == null) return null;
  final give = body['give'];
  if (give is! List) return null;
  for (final e in give) {
    if (e is! Map || '${e['type']}' != 'amulet') continue;
    final w = magicWeaponFromNode(e['data']);
    if (w != null) return w;
  }
  return null;
}

bool _weaponMoved(MagicWeaponSeriesState before, MagicWeaponSeriesState after) {
  if (before.kind == MagicWeaponSeriesKind.wearReady) {
    return after.kind != MagicWeaponSeriesKind.wearReady;
  }
  final b = before.weapon;
  final a = after.weapon;
  if (b == null) return a != null;
  if (a == null) return false;
  return a.entityId != b.entityId || a.id != b.id || a.level != b.level;
}

int? _spiritOf(Object? info) {
  if (info is! Map || !info.containsKey('spirit')) return null;
  return asInt(info['spirit'], orElse: 0);
}

Map<String, Object?> _amuletOf(Object? info) {
  if (info is! Map) return const <String, Object?>{};
  final p1 = info['p1'];
  final equips = p1 is Map ? p1['equipments'] : null;
  final amulet = equips is Map ? equips['amulet'] : null;
  return amulet is Map
      ? amulet.cast<String, Object?>()
      : const <String, Object?>{};
}

bool _amuletSlotEmpty(Object? info) {
  final a = _amuletOf(info);
  return a.isEmpty || '${a['entityId'] ?? ''}'.isEmpty;
}

/// 法宝槽是不是空的（导出给可执行性规则：槽空时「穿戴」不看开关，见
/// `rules/grow.dart`）。
bool magicAmuletSlotEmpty(Object? info) => _amuletSlotEmpty(info);

/// 只读导出：存档里当前穿着的法宝节点（四态规则用）。
Map<String, Object?> wornAmuletOfInfo(Object? info) => _amuletOf(info);

/// 只读导出：法宝孔数（`Magicweapon.hole`，四态规则用）。
int magicHoleOfInfo(Object? table, String id) => _holeOf(table, id);

String asStr(Object? v) => v == null ? '' : '$v';

// ---------------------------------------------------------------------------
// 符魂镶嵌（原 `rune_max_power`）：只处理当前穿着的法宝，逐孔装全局战力最高的
// ---------------------------------------------------------------------------

class _RunePick {
  const _RunePick({
    required this.node,
    required this.power,
    required this.part,
    required this.holderEntityId,
    required this.pos,
  });

  final Map<String, Object?> node;
  final int power;

  /// 符魂类别（`Rune.part`：0 天市 / 1 紫微 / 2 太微）；认不出 → -1。
  final int part;

  final String? holderEntityId;
  final int? pos;

  String get entityId => '${node['entityId'] ?? ''}';
}

/// 符魂镶嵌（原 `rune_max_power`）：只处理**当前穿戴的法宝**，逐孔在
/// 该类别里装全局战力最高的符魂。类别 = `Rune.part`（0 天市 / 1 紫微 / 2 太微），
/// 孔位 i 只收同类符魂（官方 `MagicRuneView` 按 `runeVo.part` 找孔）。
Future<void> _inlayBestRunes(TaskContext ctx, GrowLog log) async {
  final tables = ctx.tables;
  if (tables == null) return;
  final calc = PowerCalculator(powerAttrTable: tables('PowerAttribute'));
  final magicTable = tables('Magicweapon');
  final runeTable = tables('Rune');

  for (var round = 0; round < kMagicGrowRuneRounds; round++) {
    if (ctx.shouldStop?.call() ?? false) break;
    final info = ctx.saveInfo?.call();
    if (info is! Map) break;

    final target = _amuletOf(info);
    if (target.isEmpty) break;
    final targetEntityId = '${target['entityId'] ?? ''}';
    final hole = _holeOf(magicTable, '${target['id'] ?? ''}');
    if (hole <= 0) break;

    final candidates = _runeCandidates(
      info.cast<String, Object?>(),
      calc,
      runeTable,
    );
    if (candidates.isEmpty) break;

    final inTarget = <int, _RunePick>{
      for (final c in candidates)
        if (c.holderEntityId == targetEntityId && c.pos != null) c.pos!: c,
    };

    var acted = false;
    for (var i = 0; i < hole; i++) {
      final cur = inTarget[i];
      // 孔位 i 只跟**同一类别**的符魂比战力；没有这一类 → 这个孔先空着。
      _RunePick? best;
      for (final c in candidates) {
        if (c.part != i) continue;
        if (best == null || c.power > best.power) best = c;
      }
      if (best == null) continue;
      if (cur != null && cur.entityId == best.entityId) continue;

      // 1) 选中的符魂若在别的法宝（或本法宝别的孔）上，先卸下来。
      if (best.holderEntityId != null && best.pos != null) {
        final r = await safeRequest(
          ctx,
          kMagicGrowUninlayRoute,
          <String, Object?>{'entityId': best.holderEntityId, 'i': best.pos},
        );
        if (!requestOk(r)) {
          log.stop('卸下符魂失败');
          return;
        }
      }
      // 2) 目标孔还占着别的符魂 → 腾出。
      if (cur != null && cur.entityId != best.entityId) {
        final r = await safeRequest(
          ctx,
          kMagicGrowUninlayRoute,
          <String, Object?>{'entityId': targetEntityId, 'i': i},
        );
        if (!requestOk(r)) {
          log.stop('腾出符魂孔失败');
          return;
        }
      }
      // 3) 镶嵌。
      final r = await safeRequest(ctx, kMagicGrowInlayRoute, <String, Object?>{
        'entityId': targetEntityId,
        'runeEntityId': best.node['entityId'],
        'i': i,
      });
      if (!requestOk(r)) {
        log.stop('符魂镶嵌失败');
        return;
      }
      log.done('符魂', 1, '个');
      acted = true;
      break;
    }
    if (!acted) break;
  }
}

List<_RunePick> _runeCandidates(
  Map<String, Object?> info,
  PowerCalculator calc,
  Object? runeTable,
) {
  final out = <_RunePick>[];
  final seen = <String>{};
  final bag = _asMap(info['bag']);

  final bagRune = _asMap(bag['rune']);
  for (final e in bagRune.entries) {
    final node = _asMap(e.value);
    final id = '${node['entityId'] ?? ''}';
    if (node.isEmpty || id.isEmpty || !seen.add(id)) continue;
    out.add(
      _RunePick(
        node: node,
        power: calc.powerOfItem(node),
        part: _runePartOf(node, runeTable),
        holderEntityId: null,
        pos: null,
      ),
    );
  }

  for (final weapon in _allWeapons(info)) {
    final holderId = '${weapon['entityId'] ?? ''}';
    final inlay = weapon['inlay'];
    if (inlay is! Map) continue;
    for (final entry in inlay.entries) {
      final pos = int.tryParse('${entry.key}');
      final node = _asMap(entry.value);
      final id = '${node['entityId'] ?? ''}';
      if (node.isEmpty || id.isEmpty || pos == null || !seen.add(id)) continue;
      out.add(
        _RunePick(
          node: node,
          power: calc.powerOfItem(node),
          part: _runePartOf(node, runeTable),
          holderEntityId: holderId,
          pos: pos,
        ),
      );
    }
  }
  return out;
}

/// 符魂类别：实例节点上的 `part` 优先，缺了再按 `Rune` 配置行查。
int _runePartOf(Map<String, Object?> node, Object? runeTable) {
  final direct = asInt(node['part'], orElse: -1);
  if (direct >= 0) return direct;
  return asInt(
    runeRowOf(runeTable, '${node['id'] ?? ''}')?['part'],
    orElse: -1,
  );
}

List<Map<String, Object?>> _allWeapons(Map<String, Object?> info) {
  final list = <Map<String, Object?>>[];
  // p1 / p2 身上穿戴的法宝都算「别的武器」：符魂可以从同伴身上拆下来。
  for (final roleKey in const <String>['p1', 'p2']) {
    final role = info[roleKey];
    final equips = role is Map ? role['equipments'] : null;
    final amulet = equips is Map ? equips['amulet'] : null;
    if (amulet is Map) list.add(amulet.cast<String, Object?>());
  }
  final bag = _asMap(_asMap(info['bag'])['magicWeapon']);
  for (final e in bag.entries) {
    final node = _asMap(e.value);
    if (node.isNotEmpty) list.add(node);
  }
  return list;
}

/// 法宝孔数：同时认「行 key」与「行内 id」（存档按稳定行 key 走）。
int _holeOf(Object? table, String id) {
  if (table is! Map) return 0;
  for (final entry in table.entries) {
    final row = entry.value;
    if (row is Map && ('${entry.key}' == id || '${row['id'] ?? ''}' == id)) {
      return asInt(row['hole'], orElse: 0);
    }
  }
  return 0;
}

Map<String, Object?> _asMap(Object? v) =>
    v is Map ? v.cast<String, Object?>() : const <String, Object?>{};

/// 全部系列 + 当前状态（四态规则 / 详情用）。
///
/// [exchangeDown] / [exchangeIndex] 给四态的「可高换低」预演用：开关打开时
/// 「材料不足但高换低能补齐」的系列会算成可操作（`kind` 归属对应步骤）。
List<MagicWeaponSeriesState> magicGrowSeriesStates(
  DailyContext ctx, {
  bool exchangeDown = false,
  PropExchangeIndex? exchangeIndex,
}) {
  final magicTable = ctx.tables?.call('Magicweapon');
  final levelTable = ctx.tables?.call('MagicweaponLev');
  final advanceTable = ctx.tables?.call('MagicweaponAdvance');
  if (magicTable == null || levelTable == null || advanceTable == null) {
    return const <MagicWeaponSeriesState>[];
  }
  return magicWeaponSeriesStatesOf(
    magicTable: magicTable,
    levelTable: levelTable,
    advanceTable: advanceTable,
    info: ctx.rawInfo,
    stock: ctx.stock,
    exchangeDown: exchangeDown,
    exchangeIndex: exchangeIndex,
  );
}

/// 面板构造用的高换低索引（读不到返回 null）。
PropExchangeIndex? magicGrowExchangeIndex(DailyContext ctx) =>
    magicWeaponOpsExchangeIndexOf(ctx.tables);
