import '../core/util.dart';

/// 一条路由在点券上的语义。
enum SpendRouteKind {
  /// 不花点券。
  free,

  /// 可能花点券：先看免费次数，用完才转收费（目前只有刷图 `createSinglePlayerCopy`）。
  conditional,

  /// 明确收费。
  paid,
}

/// 点券路由目录（**唯一分类处**）。
///
/// 收费判断只在发包前做一次：能确定免费的走 [SpendRouteKind.free]，需要免费次数
/// 预检的走 [SpendRouteKind.conditional]，明确收费的走 [SpendRouteKind.paid]。
/// 收费路由如果拿不到单价，预算模式会 **fail-closed**（拒绝），绝不靠猜。
///
/// 更新时先看 `assets/routes/guard.json`；那里漏掉的普通收费路由（例如
/// `copyBuyCount`）在本文件补，别散落到任务代码里。
class SpendRouteCatalog {
  const SpendRouteCatalog({
    required this.tables,
    required this.guardedRoutes,
  });

  static const String createRoute =
      'scene.copyHandler.createSinglePlayerCopy';
  static const String canEnterRoute = 'scene.copyHandler.canEnterCopy';

  /// 明确收费、且不是刷图“免费次数用完转收费”的普通路由。
  ///
  /// 没列在这里的收费路由仍可能被 [guardedRoutes] / `WithTicket` 命名兜住；
  /// 预算模式下成本未知 → 拒绝。freeOnly 下则一律拒绝。
  static const Set<String> paidRoutes = <String>{
    'scene.copyHandler.copyBuyCount',
    'scene.copyHandler.buyDungeonTreasureCnt',
  };

  final Object? Function(String table)? tables;

  /// `guard.json` 的收费路由（补签、带 `WithTicket` 的活动等）。
  final Set<String> guardedRoutes;

  SpendRouteKind kindOf(String route) {
    if (route == createRoute) return SpendRouteKind.conditional;
    if (isPaid(route)) return SpendRouteKind.paid;
    return SpendRouteKind.free;
  }

  bool isPaid(String route) =>
      guardedRoutes.contains(route) ||
      paidRoutes.contains(route) ||
      route.endsWith('WithTicket') ||
      route.endsWith('_ticket');

  /// 这一关是否有“免费次数用完后转点券”的配置。
  ///
  /// 只有 `Dungeon` 行同时满足：每日上限有限、进入消耗包含 `coin/ticket`、
  /// 单价 > 0，才值得在 create 前发只读 `canEnterCopy`。普通无限次关卡不发。
  bool needsFreeAdmission(int mid) {
    final row = rowOf('Dungeon', mid);
    if (row == null) return false;
    final max = asInt(row['dailyCountMax']);
    if (max <= 0 || max >= 268435455) return false;
    return ticketUnitCost(row) != null;
  }

  /// 免费次数用完后继续 create 的单价（`consume_count` 里的 ticket 项）。
  int? createCost(int mid) => ticketUnitCost(rowOf('Dungeon', mid));

  /// 明确收费路由的单价；null = 无法确认（预算模式必须拒绝）。
  int? paidCost(String route, Object? body) {
    if (route == 'scene.copyHandler.copyBuyCount') {
      final mid = midOf(body);
      final row = rowOf('Dungeon', mid);
      final unit = ticketUnitCost(row);
      if (unit == null) return null;
      final n = asInt(mapOf(body)?['num'], orElse: 1);
      return unit * (n <= 0 ? 1 : n);
    }
    if (route == 'scene.copyHandler.buyDungeonTreasureCnt') {
      // 噩梦宝箱次数：DungeonGrade[mid].treasureShareId → DungeonTreasureShare.purchaseTicket
      final mid = midOf(body);
      final grade = rowOf('DungeonGrade', mid);
      final midRow = rowOf('Dungeon', mid);
      final shareId = asInt(
        grade?['treasureShareId'] ?? midRow?['treasureShareId'],
      );
      if (shareId <= 0) return null;
      final share = rowOf('DungeonTreasureShare', shareId);
      final unit = asInt(share?['purchaseTicket']);
      return unit > 0 ? unit : null;
    }
    // 其它 WithTicket / 补签路由的单价来自不同配置表；没有统一表时不能猜。
    return null;
  }

  int midOf(Object? body) {
    final m = mapOf(body);
    if (m == null) return 0;
    return asInt(m['mid'] ?? m['id'] ?? m['dungeonId']);
  }

  /// 从一行 `Dungeon` 配置里取 ticket 单价；兼容分号分隔的多段消耗。
  int? ticketUnitCost(Map? row) {
    if (row == null) return null;
    final types = '${row['consume_type'] ?? ''}'.split(';');
    final subs = '${row['consume_subType'] ?? ''}'.split(';');
    final counts = '${row['consume_count'] ?? ''}'.split(';');
    var total = 0;
    for (var i = 0; i < types.length; i++) {
      if (types[i].trim() != 'coin') continue;
      if (i >= subs.length || i >= counts.length) continue;
      if (subs[i].trim() != 'ticket') continue;
      final n = asInt(counts[i]);
      if (n > 0) total += n;
    }
    return total > 0 ? total : null;
  }

  Map? rowOf(String table, int id) {
    if (id <= 0) return null;
    final rows = tables?.call(table);
    if (rows is! Map) return null;
    final v = rows['$id'] ?? rows[id];
    return v is Map ? v : null;
  }

  Map? mapOf(Object? v) => v is Map ? v : null;
}
