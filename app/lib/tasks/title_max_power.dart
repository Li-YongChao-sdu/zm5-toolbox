/// 称号养成任务族（2026-11-07 拆分为「称号进阶」「称号装备」两条；
/// 同日晚间两条收进同一个二级片「称号」，用户拍板）：
///
/// * `title_advance` 称号进阶 —— 单选一个称号，一路激活 / 进阶到条件不满足或到顶；
/// * `title_wear` 称号装备 —— 单选一个已拥有的称号穿上。
///
/// 解析层收口在 `domain/title.dart`（A7：UI 选择器要共用同一份口径，
/// ui/ 不许 import tasks/，所以纯解析必须放 domain）。这里 re-export
/// 保持旧引用（`title_series_test` 等）不动。
/// 旧 `title_max_power`（称号养成单任务）删除，旧配置直接失效（用户拍板不做兼容）。
library;

import '../core/util.dart';
import '../domain/mechanics/stove_catalog.dart' show kNoLimit;
import '../domain/spend_decl.dart' show SpendSpec;
import '../domain/title.dart';
import 'bag_warehouse_helper.dart';
import 'equip_ops.dart';
import 'task.dart';

export '../domain/title.dart'
    show
        TitleAdvanceable,
        TitleSeriesOption,
        titleAdvanceableOf,
        titleOpenConditionMet,
        titleProtocolIdByConfigId,
        titleSeriesOptions;

/// 称号激活 / 进阶路由 —— 官方 `TitleProxy.activeTitle`（`TitleProxy.as:140-143`）：
/// `scene.titleHandler.activeTitle {titleId}`（titleId = TitleOpen 表行 key）。
const String kActiveTitleRoute = 'scene.titleHandler.activeTitle';

/// 称号穿戴路由（通用穿戴，`PutonItemCmd.as`，称号 type="title"）：
/// `scene.characterHandler.putOnEquip {entityId, type, index}`。
const String kTitlePutOnRoute = 'scene.characterHandler.putOnEquip';

/// 配置对话框参数：列表单选一个称号（`editor: 'titlePicker'`），
/// 选择值存 `cfg['series']`（系列号）+ `cfg['name']`。
List<TaskParam> titlePickerParams(DailyContext ctx) => <TaskParam>[
  TaskParam(
    key: 'cfg',
    label: '称号',
    kind: TaskParamKind.custom,
    editor: 'titlePicker',
    def: const <String, Object?>{},
    validator: (v) =>
        asInt(_asMap(v['cfg'])['series'], orElse: -1) < 0 ? '请选择称号' : null,
  ),
];

/// 选择值里的称号名（`cfg['name']`，缺省回「系列 N」）。
String _cfgNameOf(Map<String, Object?> params) {
  final name = '${_asMap(params['cfg'])['name'] ?? ''}'.trim();
  if (name.isNotEmpty) return name;
  final series = asInt(_asMap(params['cfg'])['series'], orElse: -1);
  return series < 0 ? '未选择称号' : '系列 $series';
}

Map<String, Object?> _asMap(Object? v) =>
    v is Map ? v.cast<String, Object?>() : const <String, Object?>{};

/// 从解析结果里找单选的那个系列。
TitleSeriesOption? _seriesOptionOf(
  List<TitleSeriesOption> options,
  int series,
) {
  for (final o in options) {
    if (o.series == series) return o;
  }
  return null;
}

/// 已穿戴在 p1/p2 的称号行 key（穿戴中的不在 bag.title，必须并入拥有判断）。
Set<int> _wornTitleIdsOf(Map<String, Object?> info) {
  final out = <int>{};
  for (final pk in const <String>['p1', 'p2']) {
    final role = info[pk];
    final equips = role is Map ? role['equipments'] : null;
    final title = equips is Map ? equips['title'] : null;
    if (title is Map && title['id'] != null) out.add(asInt(title['id']));
  }
  return out;
}

/// 该系列当前档在存档里的实例 entityId：先查背包，再查已穿戴在 p1/p2 的
/// 称号（穿戴中的不在 bag）。
String? _titleEntityIdOf(Map<String, Object?> info, int rowKey) {
  final bagTitles = _asMap(_asMap(info['bag'])['title']);
  for (final raw in bagTitles.values) {
    if (raw is Map && asInt(raw.cast<String, Object?>()['id']) == rowKey) {
      final eid = '${raw.cast<String, Object?>()['entityId'] ?? ''}'.trim();
      if (eid.isNotEmpty) return eid;
    }
  }
  for (final pk in const <String>['p1', 'p2']) {
    final role = info[pk];
    final equips = role is Map ? role['equipments'] : null;
    final title = equips is Map ? equips['title'] : null;
    if (title is Map && asInt(title['id']) == rowKey) {
      final eid = '${title['entityId'] ?? ''}'.trim();
      if (eid.isNotEmpty) return eid;
    }
  }
  return null;
}

// ---------------------------------------------------------------------------
// 称号进阶
// ---------------------------------------------------------------------------

/// 称号进阶：单选一个称号，一路激活 / 进阶到条件不满足或到顶。
class TitleAdvanceTask implements Task {
  const TitleAdvanceTask();

  @override
  TaskInfo get info => TaskInfo(
    type: 'title_advance',
    title: '称号进阶',
    description: '选择称号后一路激活/进阶，直到条件不满足或到顶',
    group: '操作',
    sub: '称号',
    hideInAll: true,
    routes: const <String>[kActiveTitleRoute],
    bagRewards: BagRewards.none(),
    // 进阶要花道具（每档的 openSubType/openCount 运行时才知道）→ 任务内取料。
    spends: SpendSpec.runtime(),
    paramsFor: titlePickerParams,
    summarize: _cfgNameOf,
    statusCopy: const TaskStatusCopy(
      ready: '可进阶',
      done: '都已到顶',
      blocked: '条件未达成',
    ),
  );

  @override
  Future<TaskResult> run(TaskContext ctx) async {
    final tables = ctx.tables;
    if (tables == null) return const TaskResult.fail('缺少配置表');
    final series = asInt(_asMap(ctx.params['cfg'])['series'], orElse: -1);
    if (series < 0) return const TaskResult.fail('未选择称号');

    final openTable = tables('TitleOpen');
    final vipLevel = ctx.daily?.vipLevel ?? 0;
    final rowKeyByConfigId = titleProtocolIdByConfigId(openTable);
    var activated = 0;
    var startStep = 0;
    var endStep = 0;

    // 连续进阶：每轮重新读存档，定位该系列当前档 → 求下一档，条件满足就激活，
    // 直到条件不满足或没有下一档为止（一次执行把能升的档全部升完）。
    const maxAdvanceRounds = 40; // 防死循环上限（远大于任何系列实际档数）。
    for (var round = 0; round < maxAdvanceRounds; round++) {
      final cur = ctx.saveInfo?.call();
      if (cur is! Map) return const TaskResult.fail('没有读到存档');
      final info = cur.cast<String, Object?>();

      final opt = _seriesOptionOf(
        titleSeriesOptions(
          openTable,
          _asMap(_asMap(info['bag'])['title']),
          wornTitleIds: _wornTitleIdsOf(info),
        ),
        series,
      );
      if (opt == null) return const TaskResult.fail('称号系列不存在');
      if (round == 0) startStep = opt.step;
      endStep = opt.step;

      // 求下一档行 key：未拥有→首档；已拥有→当前档的 nextTitleId。
      int? nextRowKey;
      if (!opt.owned) {
        nextRowKey = opt.currentId;
      } else {
        final curRow = _rowByRowKey(openTable, opt.currentId);
        final nextConfigId = curRow == null
            ? kNoLimit
            : asInt(curRow['nextTitleId'], orElse: kNoLimit);
        if (!isNoLimit(nextConfigId)) {
          nextRowKey = rowKeyByConfigId[nextConfigId] ?? nextConfigId;
        }
      }
      if (nextRowKey == null) break; // 已到顶，没有下一档。

      final nextRow = _rowByRowKey(openTable, nextRowKey);
      // 背包-仓库算法：这一档要的道具在仓库就先取到背包（用户 2026-11-08：
      // 材料与消耗品同一套）。不先取的话条件永远判"未达成"，任务静默不动。
      if (nextRow != null && '${nextRow['openType'] ?? ''}' == 'itemId') {
        await ctx.ensureInBag(
          '${nextRow['openSubType'] ?? ''}',
          asInt(nextRow['openCount'], orElse: 0),
        );
      }
      final met = nextRow == null
          ? false
          : titleOpenConditionMet(
              info,
              nextRow,
              vipLevel: vipLevel,
              bagCount: ctx.counterOf(),
            );
      if (!met) break; // 下一档条件未达成，停止（已升的档保留）。

      final resp = await safeRequest(
        ctx,
        kActiveTitleRoute,
        <String, Object?>{'titleId': nextRowKey},
      );
      if (!requestOk(resp)) return const TaskResult.fail('激活/进阶失败');
      activated++;
    }

    if (activated == 0) {
      return const TaskResult.ok('条件未达成，无需操作');
    }
    return TaskResult.ok('从 $startStep 阶升到 $endStep 阶');
  }
}

Map<String, Object?>? _rowByRowKey(Object? openTable, int rowKey) {
  if (openTable is! Map) return null;
  final raw = openTable['$rowKey'];
  return raw is Map ? raw.cast<String, Object?>() : null;
}

// ---------------------------------------------------------------------------
// 称号装备
// ---------------------------------------------------------------------------

/// 称号装备：单选一个称号，把它穿上（角色 1）。
class TitleWearTask implements Task {
  const TitleWearTask();

  @override
  TaskInfo get info => TaskInfo(
    type: 'title_wear',
    title: '称号装备',
    description: '选择一个已拥有的称号穿到身上',
    group: '操作',
    sub: '称号',
    hideInAll: true,
    routes: const <String>[kTitlePutOnRoute],
    bagRewards: BagRewards.none(),
    paramsFor: titlePickerParams,
    summarize: _cfgNameOf,
    statusCopy: const TaskStatusCopy(
      ready: '可装备',
      done: '已穿戴',
      blocked: '还没有称号',
    ),
  );

  @override
  Future<TaskResult> run(TaskContext ctx) async {
    final tables = ctx.tables;
    if (tables == null) return const TaskResult.fail('缺少配置表');
    final series = asInt(_asMap(ctx.params['cfg'])['series'], orElse: -1);
    if (series < 0) return const TaskResult.fail('未选择称号');

    final latest = ctx.saveInfo?.call();
    if (latest is! Map) return const TaskResult.fail('没有读到存档');
    final info = latest.cast<String, Object?>();

    final opt = _seriesOptionOf(
      titleSeriesOptions(
        tables('TitleOpen'),
        _asMap(_asMap(info['bag'])['title']),
        wornTitleIds: _wornTitleIdsOf(info),
      ),
      series,
    );
    if (opt == null) return const TaskResult.fail('称号系列不存在');
    if (!opt.owned) return TaskResult.fail('「${opt.name}」还没拥有，先去进阶激活');

    final worn = _asMap(_asMap(_asMap(info['p1'])['equipments'])['title']);
    final wornId = worn.isEmpty ? -1 : asInt(worn['id'], orElse: -1);
    if (wornId == opt.currentId) {
      return TaskResult.ok('已穿戴「${opt.name}」');
    }

    final entityId = _titleEntityIdOf(info, opt.currentId);
    if (entityId == null) {
      return TaskResult.fail('找不到「${opt.name}」的称号实体，未穿戴');
    }
    final resp = await safeRequest(
      ctx,
      kTitlePutOnRoute,
      <String, Object?>{
        'entityId': entityId,
        'type': 'title',
        'index': 0,
      },
    );
    if (!requestOk(resp)) return const TaskResult.fail('穿戴失败');
    return TaskResult.ok('已穿戴「${opt.name}」');
  }
}
