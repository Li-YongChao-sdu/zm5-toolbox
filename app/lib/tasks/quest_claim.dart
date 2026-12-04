import '../core/util.dart';
import '../domain/bag.dart';
import '../domain/gain_entries.dart';
import 'task.dart';

/// 主线 / 支线任务领取（官方 `scene.questHandler.commitQuest`）。
///
/// 任务列表在存档 `info.quest` 里（`status`：1 进行中 / 2 可领 / 3 已领），
/// 主线 / 支线用配置表 `TaskType[qid].label` 区分（`0` 主线 / `1` 支线）。
/// **游戏里会自动接取**，所以本任务只领、不接，也不提供接取按钮
/// （用户 2026-11-03 口径）。
///
/// 2026-11-04 起主线 / 支线合并成一个任务；可选「出售进阶材料」=
/// **领一条卖一条**：每领完一条就把**这一条回包里刚发的** `propType == 1006`
/// 可卖材料（井木甲、飞廉刺等）卖掉，背包不会越领越满。
///
/// **只卖本次获得的**（用户 2026-11-13 口径）：以前扫背包把之前攒的进阶材料
/// 一起卖了；整包清理无用材料是另一条任务（`cleanup_junk`）的事。
const String kQuestCommitRoute = 'scene.questHandler.commitQuest';
const List<String> _routes = <String>[
  kQuestCommitRoute,
  'scene.itemHandler.sellObject',
];

/// `TaskType.label`：主线 / 支线（官方 `TaskManager` 的分桶键）。
const int kMainQuestLabel = 0;
const int kBranchQuestLabel = 1;

/// 存档里「已完成、可领」的任务状态（`TaskDataVo.status`）。
const int kQuestClaimableStatus = 2;

/// 「进阶材料」=`Prop.propType == 1006`（井木甲 `101006019`、飞廉刺 `101006021` …）。
const int kAdvanceMaterialPropType = 1006;

class QuestClaimTask implements Task {
  const QuestClaimTask();

  @override
  TaskInfo get info => TaskInfo(
    type: 'quest_claim',
    title: '主线/支线任务',
    description: '',
    group: '每日',
    sub: '任务',
    routes: _routes,
    // 奖励由服务端回包兑现（`give`）。
    bagRewards: BagRewards.deferred(),
    statusCopy: const TaskStatusCopy(blocked: '暂无可领任务'),
    params: const <TaskParam>[
      TaskParam(
        key: 'sellMaterials',
        label: '出售进阶材料',
        shortLabel: '卖材料',
        kind: TaskParamKind.bool,
        def: false,
        hint: '领奖后卖掉本次领取的进阶材料（井木甲、飞廉刺等）',
      ),
    ],
  );

  @override
  Future<TaskResult> run(TaskContext ctx) async {
    final daily = ctx.daily;
    final taskType = ctx.tables?.call('TaskType');
    final attempted = <int>{};
    final names = <String>[];
    final sold = <String>[];
    final sell = _boolParam(ctx, 'sellMaterials');
    var claimed = 0;

    // 每领一条都重读最新任务表：服务端可能在领取同一轮里把下一条翻成可领。
    while (true) {
      if (ctx.aborted) break;
      // 停止走统一检查点：用户点停止后 stopRequested 为真，这里落日志并把
      // stopped 置位（旧代码只看 stopped，停止信号进不来 → 无法停止）。
      if (ctx.stopBeforeNextRound('主线/支线')) break;
      final questMap = daily?.liveQuestMap?.call() ??
          daily?.questMap ??
          const <int, dynamic>{};
      final ids = <int>[
        ...claimableQuestIds(questMap, taskType, kMainQuestLabel),
        ...claimableQuestIds(questMap, taskType, kBranchQuestLabel),
      ].where((id) => !attempted.contains(id)).toList(growable: false)
        ..sort();
      if (ids.isEmpty) break;

      for (final id in ids) {
        if (ctx.aborted) break;
        if (ctx.stopBeforeNextRound('主线/支线')) break;
        attempted.add(id);
        final name = questClaimName(taskType, id);
        final resp = await call(
          ctx,
          kQuestCommitRoute,
          <String, Object?>{'qId': id},
        );
        final err = serverError(resp);
        if (err != null) {
          ctx.log.warn(
            'task',
            name == null ? '领取任务失败：$err' : '领取「$name」失败：$err',
          );
          continue;
        }
        claimed++;
        if (name != null) names.add(name);
        // **领一条卖一条**：这条刚发的进阶材料立刻卖掉，背包不会越领越满，
        // 也就不会在后面的领奖上撞「道具背包空间不足」再被中止（用户 2026-11-04）。
        if (sell) sold.addAll(await _sellAdvanceMaterials(ctx, resp));
      }
    }

    final soldKinds = sold.toSet().length;
    if (claimed == 0) {
      return ctx.failures.isEmpty && !ctx.aborted && !ctx.stopped
          ? TaskResult.ok('暂无可领任务')
          : TaskResult.fail(ctx.summarize());
    }
    final nameText = questClaimNameText(
      names,
      max: kQuestClaimLogMax - '领取 $claimed 条任务：'.length,
    );
    final head = '领取 $claimed 条任务'
        '${nameText.isEmpty ? '' : '：$nameText'}';
    final soldText = soldKinds == 0 ? '' : '；出售进阶材料 $soldKinds 种';
    final text = '$head$soldText';
    return ctx.failures.isEmpty && !ctx.aborted && !ctx.stopped
        ? TaskResult.ok(text)
        : TaskResult.fail('${ctx.summarize()} · $text');
  }

  bool _boolParam(TaskContext ctx, String key) {
    final v = ctx.params[key];
    return v is bool ? v : v is num && v != 0;
  }

  /// 卖掉**这次领取回包**里刚发的进阶材料（`give` 里 `propType == 1006` 的那几项）。
  ///
  /// 不扫背包：包里可能还有以前攒下的进阶材料，用户口径是「只出售本次获得的」
  /// （2026-11-13 报：主线/支线把背包里的进阶材料全卖光了）。整包清理无用材料
  /// 是另一条任务（`cleanup_junk`）。
  Future<List<String>> _sellAdvanceMaterials(
    TaskContext ctx,
    Object? resp,
  ) async {
    final gained = gainsOfResponseEntries(resp);
    if (gained.isEmpty) return const <String>[];
    final propTable = ctx.tables?.call('Prop');
    if (propTable == null) return const <String>[];
    final sold = <String>[];
    for (final e in gained.entries) {
      if (!e.key.startsWith('item|')) continue;
      final id = e.key.substring('item|'.length);
      if (id.isEmpty || e.value <= 0) continue;
      final prop = propRowOf(propTable, id);
      if (prop == null) continue;
      if (asInt(prop['propType']) != kAdvanceMaterialPropType) continue;
      final isSell = prop['isSell'];
      if (isSell is num && isSell.toInt() == 0) continue;
      final name = '${prop['name'] ?? '进阶材料'}'.trim();
      final sellResp = await call(
        ctx,
        'scene.itemHandler.sellObject',
        <String, Object?>{'count': e.value, 'type': 'item', 'id': id},
      );
      final err = serverError(sellResp);
      if (err != null) {
        ctx.log.warn('task', err == '需要二级密码' ? err : '出售「$name」失败：$err');
        continue;
      }
      sold.add(name);
    }
    return sold;
  }
}

/// 存档里 `label` 对应的**可领任务 id**（`status == 2`），按 id 升序。
///
/// 只认 `TaskType` 里有 `label` 的行（配置读不到 / 行缺失 → 跳过，不猜）。
List<int> claimableQuestIds(
  Map<int, dynamic> questMap,
  Object? taskTypeTable,
  int label,
) {
  final out = <int>[];
  for (final e in questMap.entries) {
    if (e.key <= 0) continue;
    final q = e.value;
    if (q is! Map) continue;
    if (asInt(q['status']) != kQuestClaimableStatus) continue;
    final row = _taskTypeRow(taskTypeTable, e.key);
    if (row == null) continue;
    if (asInt(row['label'], orElse: -1) != label) continue;
    out.add(e.key);
  }
  out.sort();
  return out;
}

/// 详情里的一条主线 / 支线任务（只收存档里真实存在的任务）。
class QuestClaimEntry {
  const QuestClaimEntry({
    required this.id,
    required this.name,
    required this.status,
    required this.rewardId,
  });

  final int id;
  final String name;

  /// `TaskDataVo.status`：0 未开始 / 1 进行中 / 2 可领 / 3 已领。
  final int status;
  final int rewardId;
}

/// `label` 对应的任务清单（按 id 升序 = 剧情顺序）；名字认不出 → 跳过。
List<QuestClaimEntry> questClaimEntriesOf(
  Map<int, dynamic> questMap,
  Object? taskTypeTable,
  int label,
) {
  final out = <QuestClaimEntry>[];
  for (final e in questMap.entries) {
    if (e.key <= 0) continue;
    final q = e.value;
    if (q is! Map) continue;
    final row = _taskTypeRow(taskTypeTable, e.key);
    if (row == null) continue;
    if (asInt(row['label'], orElse: -1) != label) continue;
    final name = '${row['name'] ?? ''}'.trim();
    if (name.isEmpty || name == 'null') continue;
    out.add(
      QuestClaimEntry(
        id: e.key,
        name: name,
        status: asInt(q['status']),
        rewardId: asInt(row['rewardId'], orElse: 0),
      ),
    );
  }
  out.sort((a, b) => a.id.compareTo(b.id));
  return out;
}

/// 任务名（`TaskType[qid].name`）；查不到 → null（**不写 id**）。
String? questClaimName(Object? taskTypeTable, int qid) {
  final row = _taskTypeRow(taskTypeTable, qid);
  if (row == null) return null;
  final name = '${row['name'] ?? ''}'.trim();
  return name.isEmpty || name == 'null' ? null : name;
}

/// 任务结果日志的整行上限（用户口径「≤40 字」）。
const int kQuestClaimLogMax = 40;

/// 日志里「名称、名称」那一截，**总长 ≤ [max]**（超出截断加省略号）。
String questClaimNameText(List<String> names, {int max = kQuestClaimLogMax}) {
  if (names.isEmpty || max <= 0) return '';
  final joined = names.join('、');
  if (joined.length <= max) return joined;
  var cut = joined.substring(0, max - 1);
  if (cut.endsWith('、')) cut = cut.substring(0, cut.length - 1);
  return '$cut…';
}

Map? _taskTypeRow(Object? table, int qid) {
  if (table is! Map) return null;
  final row = table['$qid'] ?? table[qid];
  return row is Map ? row : null;
}
