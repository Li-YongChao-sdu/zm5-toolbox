import '../battle/item_use.dart' show kUseItemRoute;
import '../core/util.dart';
import '../domain/consumable_use.dart';
import '../domain/server_code.dart';
import '../domain/spend_decl.dart' show SpendSpec;
import 'bag_warehouse_helper.dart';
import 'task.dart';

/// 「消耗品使用」—— 按用户配置的清单，把背包里指定的消耗品**全部用完**。
///
/// 官方依据：
/// * 批量使用路由：`BackpackProxy.as:269-272` →
///   `scene.itemHandler.batchUseItem {id, count}`，只有 `isBatch == 1` 的道具
///   才有「全部使用 / 批量使用」入口；
/// * 单件使用路由：`UseItemCmd.as:130-143` →
///   `scene.itemHandler.useItem {index, count, id}`，背包页点一次「使用」用 1 个
///   （项目背包页 `bag_controller.dart:150` 发的就是 `{index:0, count:1, id}`）；
/// * 候选判据统一在 `domain/consumable_use.dart`：`isConsume == 1` 且
///   `isUse != 0` 才列 —— `isUse == 0` 的（如回元露）背包里根本点不了「使用」；
/// * 不在背包里的清单条目跳过、不报错，和「道具出售」同一个口径。
const String kConsumableUseRoute = 'scene.itemHandler.batchUseItem';
const List<String> consumableUseRoutes = <String>[
  kConsumableUseRoute,
  kUseItemRoute,
];

class ConsumableUseTask implements Task {
  const ConsumableUseTask();

  @override
  TaskInfo get info => const TaskInfo(
    type: 'consumable_use',
    title: '消耗品使用',
    description: '',
    group: '操作',
    sub: '背包',
    hideInAll: true,
    routes: consumableUseRoutes,
    bagRewards: BagRewards.none(),
    // 花的是背包里的消耗品，数量取决于"背包 + 仓库现在有多少"，
    // 只能在 run 里算 —— 所以声明为 runtime，由本任务调 ensureInBag 取料。
    spends: SpendSpec.runtime(),
    params: <TaskParam>[
      TaskParam(
        key: 'ids',
        label: '使用清单',
        shortLabel: '清单',
        kind: TaskParamKind.custom,
        editor: 'consumableUse',
        def: <String, Object?>{'ids': <String>[]},
        wide: true,
        hint: '只列能直接使用的消耗品，不在背包和仓库里的也不会报错',
      ),
    ],
    statusCopy: TaskStatusCopy(
      ready: '',
      done: '没有要使用的',
      blocked: '选中的道具不能使用',
    ),
  );

  @override
  Future<TaskResult> run(TaskContext ctx) async {
    final prop = ctx.tables?.call('Prop');
    // 老方案里存的是 8 位真道具 id，这里统一换成 9 位配置 id。
    final ids = normalizeConsumableIds(ctx.params['ids'], prop);
    if (ids.isEmpty) return const TaskResult.fail('还没有选择消耗品');

    // 有些消耗品用掉后会开出**新的消耗品**（且可能就在本清单里），所以每用掉
    // 一种就回头把清单重新盘一遍；直到一整轮什么都没用掉为止。上限 20 轮兜底，
    // 防止「服务端 200 但数量没变」这类异常把任务卡死。
    const maxPasses = 20;
    final usedTotal = <String, int>{};
    final names = <String, String>{};
    var passes = 0;
    var progressed = true;
    while (progressed && passes < maxPasses) {
      passes++;
      progressed = false;
      for (final id in ids) {
        final mode = consumableUseModeForId(prop, id);
        if (mode == null) {
          ctx.log.debug('task', '跳过 $id（现在不能使用）');
          continue;
        }
        // 背包-仓库算法：仓库里有的也取出来用（用户 2026-11-08：消耗品与材料同一套）。
        final total = ctx.stock.count(id, ctx.spendScope).known;
        if (total != null && total > 0) await ctx.ensureInBag(id, total);
        // 每轮都现读背包：上一轮用掉的开箱道具，这一轮才看得到。
        final count = ctx.bagCount?.call(id) ?? 0;
        if (count <= 0) {
          ctx.log.debug('task', '跳过 $id（背包和仓库都没有）');
          continue;
        }

        var n = 0;
        var secondPassword = false;
        if (mode == ConsumableUseMode.batch) {
          final resp = await ctx.request(
            kConsumableUseRoute,
            <String, Object?>{'id': id, 'count': count},
          );
          if (codeOf(resp, orElse: -1) == kCodeSecondPassword) {
            secondPassword = true;
          } else if (serverError(resp) == null) {
            n = count;
          }
        } else {
          // 官方只给「使用」入口：一次用一个，串行点到用完 —— 与
          // `BagOps.batchSell` 循环逐件出售同构，不发没验证过的批量包。
          for (var i = 0; i < count; i++) {
            final resp = await ctx.request(
              kUseItemRoute,
              <String, Object?>{'index': 0, 'count': 1, 'id': id},
            );
            if (codeOf(resp, orElse: -1) == kCodeSecondPassword) {
              secondPassword = true;
              break;
            }
            if (serverError(resp) != null) break;
            n++;
          }
        }
        // 502 = 二级密码不对 / 未解锁：再发也只是白拒。
        if (secondPassword) {
          return const TaskResult.fail('需要二级密码，请到账号页解锁');
        }
        if (n <= 0) continue;
        usedTotal[id] = (usedTotal[id] ?? 0) + n;
        names[id] ??= ctx.itemName?.call(id) ?? id;
        progressed = true;
      }
    }
    if (progressed) {
      ctx.log.info('task', '已连用 $maxPasses 轮仍有剩余，先停手（可能有道具在用后继续产出）');
    }

    if (usedTotal.isEmpty) return const TaskResult.ok('没有要使用的消耗品');
    final used = <String>[
      for (final e in usedTotal.entries) '${names[e.key]} ×${e.value}',
    ];
    // 开箱类消耗品用掉后会**回奖励**（回包 `give`，由 `request` 单点累加）——
    // 结果行要写清用掉了什么、又拿到了什么（用户 2026-11-12）。
    final got = ctx.gainedSummary;
    final tail = got == null ? '' : ' · 获得 $got';
    final message = '使用 ${used.length} 种：${used.join('、')}$tail';
    return ctx.failures.isEmpty ? TaskResult.ok(message) : TaskResult.fail(message);
  }
}
