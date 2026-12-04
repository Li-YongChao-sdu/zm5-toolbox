import '../core/util.dart';
import '../domain/bag.dart';
import '../domain/bag_manage.dart';
import '../domain/server_code.dart';
import '../domain/spend_decl.dart' show SpendSpec;
import 'bag_warehouse_helper.dart';
import 'task.dart';

/// 「道具出售」—— 按用户配置的清单，把背包里**可卖**的道具整组卖掉。
///
/// 官方依据：
/// * 出售路由：`SellItemCmd.as:49-53` → `scene.itemHandler.sellObject {count, type, id}`；
/// * `type == 'item'` 时 `id` 取 9 位 subType（= 背包条目的 `id`，`SellItemCmd.as:28-36`）；
/// * 不可卖判据：`Prop.isSell == 0`（`MenuManager.as:441`）在候选清单里就直接不列；
///   条目 `lock != 0`（`Prop.checkLock`，`Prop.as:637-649`）、有提炼经验
///   （官方菜单不出现出售项）是**条目态**，配置表看不到，执行时再跳过。
const String kBagSellRoute = 'scene.itemHandler.sellObject';
const List<String> bagSellRoutes = <String>[kBagSellRoute];

class BagSellItemsTask implements Task {
  const BagSellItemsTask();

  @override
  TaskInfo get info => const TaskInfo(
    type: 'bag_sell_items',
    title: '道具出售',
    description: '',
    group: '操作',
    sub: '背包',
    hideInAll: true,
    routes: bagSellRoutes,
    bagRewards: BagRewards.none(),
    // 出售本身不扣材料；但开了背包-仓库后会先把仓库里的取到背包 —— 声明为 runtime，
    // 与「消耗品使用」同一口径（搬运由任务自己调 ensureInBag）。
    spends: SpendSpec.runtime(),
    params: <TaskParam>[
      TaskParam(
        key: 'ids',
        label: '出售清单',
        shortLabel: '清单',
        kind: TaskParamKind.custom,
        editor: 'bagSell',
        def: <String, Object?>{'ids': <String>[]},
        wide: true,
        hint: '只列可以出售的道具，不在背包和仓库里的也不会报错',
      ),
    ],
    statusCopy: TaskStatusCopy(
      ready: '',
      done: '没有要出售的',
      blocked: '选中的道具不能出售',
    ),
  );

  @override
  Future<TaskResult> run(TaskContext ctx) async {
    final ids = bagSellIdsOf(ctx.params['ids']);
    if (ids.isEmpty) return const TaskResult.fail('还没有选择道具');

    // 背包-仓库算法：`sellObject` 只认背包，仓库里有的先按 id 取到背包。
    // 开关关着时 `ensureInBag` 直接返回 true，行为与原来一致。
    if (ctx.bagWarehouseEnabled) {
      for (final id in ids) {
        final total = ctx.stock.count(id, ctx.spendScope).known;
        if (total == null || total <= 0) continue;
        final inBag = ctx.bagCount?.call(id) ?? 0;
        if (inBag >= total) continue;
        await ctx.ensureInBag(id, total);
      }
    }

    // 取料回包会改实时镜像（`SaveState.info`），不能用进档快照 `daily.rawInfo`
    // —— 否则仓库取出来的道具在这里仍然是「不在背包」。
    final rows = bagSellRowsOf(
      ctx.saveInfo?.call() ?? ctx.daily?.rawInfo,
      ctx.tables?.call('Prop'),
      ids,
    );

    final sold = <String>[];
    for (final row in rows) {
      if (row.count <= 0) {
        ctx.log.debug('task', '跳过 ${row.name}（不在背包）');
        continue;
      }
      if (!row.sellable) {
        ctx.log.debug('task', '跳过 ${row.name}（${row.skipReason ?? '不可出售'}）');
        continue;
      }
      final resp = await ctx.request(
        kBagSellRoute,
        sellBody('item', <String, Object?>{'id': row.id}, row.count),
      );
      // 502 = 二级密码不对 / 未解锁（`RequestProxy.as:100-112`）：再发也只是白拒。
      if (codeOf(resp, orElse: -1) == kCodeSecondPassword) {
        return const TaskResult.fail('需要二级密码，请到账号页解锁');
      }
      if (serverError(resp) != null) continue;
      sold.add('${row.name} ×${row.count}');
    }

    if (sold.isEmpty) return const TaskResult.ok('没有要出售的');
    final message = '出售 ${sold.length} 种：${sold.join('、')}';
    return ctx.failures.isEmpty ? TaskResult.ok(message) : TaskResult.fail(message);
  }
}

/// 从 `params['ids']`（配置形态 `{ids: [...]}`）取出出售清单；认不出 → 空表。
///
/// 规则（`service/rules/bag_manage.dart`）复用同一份，避免两处各解析一遍。
List<String> bagSellIdsOf(Object? config) {
  final raw = config is Map ? config['ids'] : config;
  if (raw is! List) return const <String>[];
  final out = <String>[];
  for (final v in raw) {
    final id = '$v'.trim();
    if (id.isNotEmpty && !out.contains(id)) out.add(id);
  }
  out.sort(comparePropId);
  return out;
}
