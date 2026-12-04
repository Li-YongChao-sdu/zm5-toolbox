import '../core/util.dart' show asInt, codeOf;
import '../domain/bag.dart' show bagEntries, isLocked, sellBody;
import '../domain/server_code.dart' show kCodeSecondPassword;
import 'bag_warehouse_helper.dart';
import 'equip_ops.dart' show requestOk;
import 'grow/grow_config.dart' show GrowLog;
import 'task.dart' show safeRequest, TaskContext;

/// 出售路由（官方 `SellItemCmd.as:28-54` → `scene.itemHandler.sellObject`）。
const String kJunkSellRoute = 'scene.itemHandler.sellObject';

/// 逐种卖掉清理清单里的道具（装备养成清理与独立清理任务共用）。
///
/// 数量口径 = `ctx.stock`（背包 + 仓库）；`sellObject` 只认背包，所以仓库里的
/// 先 `ensureInBag` 取出来，再按**实时背包条目**逐条判锁 / 提炼经验后出售。
Future<void> sellJunk(
  TaskContext ctx,
  GrowLog log, {
  required String label,
  required List<({String id, int count})> items,
}) async {
  for (final item in items) {
    if (ctx.shouldStop?.call() ?? false) return;
    final total = ctx.stock.count(item.id, ctx.spendScope).known;
    if (total == null || total <= 0) continue;

    if (ctx.bagWarehouseEnabled && (ctx.bagCount?.call(item.id) ?? 0) < total) {
      if (!await ctx.ensureInBag(item.id, total)) {
        log.stop('$label时取料失败');
        continue;
      }
    }
    final live = ctx.saveInfo?.call() ?? ctx.daily?.rawInfo;
    final entries = bagEntries(live);
    if (entries == null) {
      log.stop('读不到背包，$label已停');
      return;
    }
    var sold = 0;
    for (final entry in entries) {
      if ('${entry['id'] ?? ''}' != item.id) continue;
      if (isLocked(entry)) continue;
      final extract = entry['extract'];
      if (extract is Map &&
          (asInt(extract['level']) > 0 || asInt(extract['exp']) > 0)) {
        continue;
      }
      final count = asInt(entry['count'], orElse: 0);
      if (count <= 0) continue;
      final resp = await safeRequest(
        ctx,
        kJunkSellRoute,
        sellBody('item', <String, Object?>{'id': item.id, 'count': count}, count),
      );
      // 502 = 二级密码不对 / 未解锁：再发也只是白拒。
      if (codeOf(resp, orElse: -1) == kCodeSecondPassword) {
        log.stop('需要二级密码，$label已停');
        return;
      }
      if (!requestOk(resp)) {
        log.stop('$label失败');
        continue;
      }
      sold += count;
    }
    if (sold > 0) log.done(label, sold, '个');
  }
}
