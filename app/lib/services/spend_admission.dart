import '../core/logger.dart';
import '../core/util.dart';
import '../data/repos.dart';
import '../domain/ticket.dart';
import '../engine/gate.dart';
import 'save_state.dart';
import 'spend_catalog.dart';
import 'ticket_ledger.dart';

/// 刷图免费次数/点券准入的**唯一业务实现**。
///
/// 关键事实（来自真服日志 `pd_s3_15.log`）：
/// `canEnterCopy == 500「次数已用完」` 后再发 `createSinglePlayerCopy`，服务端
/// 仍可能 code 200 并 `consume ticket ×100`。所以 freeOnly 必须在发包前拦住，
/// 不能等回包再算。
///
/// 三层分工：
/// 1. [SpendRouteCatalog]：路由是免费 / 条件收费 / 明确收费；
/// 2. 本类：条件收费先问 `canEnterCopy`，付费模式再预扣预算；
/// 3. [TicketLedger]：预算额度与回包结算。
class TicketSpendAdmission implements SpendAdmission {
  TicketSpendAdmission({
    required this.save,
    required this.settings,
    required this.ledger,
    required Object? Function(String table)? tables,
    required this.read,
    required this.log,
    Set<String> guardedRoutes = const <String>{},
    this.allowPaid = false,
  }) : catalog = SpendRouteCatalog(
          tables: tables,
          guardedRoutes: guardedRoutes,
        );

  final SaveState save;
  final SettingsRepo settings;
  final TicketLedger ledger;

  /// 只读预检（`canEnterCopy`）；由 RunService 注入 `session.request`。
  final Future<Object?> Function(String route, Object? body) read;

  final Logger log;
  final SpendRouteCatalog catalog;

  /// 是否允许底层预算模式真正花钱。
  ///
  /// 当前产品阶段固定 false（设置页也只显示 freeOnly）。预算代码完整保留，
  /// 等“点券消耗提示”统一做完后由入口层打开；不能只靠设置项是否可见来兜底。
  final bool allowPaid;

  /// 任务自己刚发过 `canEnterCopy == 200` 的关卡：紧接着的 create 不再重复发一次。
  final Set<int> _verifiedFreeMids = <int>{};

  bool get _freeOnly => settings.spendMode == SpendMode.freeOnly || !allowPaid;

  @override
  Future<SpendDecision> before(String route, Object? body) async {
    // 每天第一笔（包括免费请求）先把预算账本按服务器日期归零。
    ledger.rollDay(save, save.serverTime);

    final kind = catalog.kindOf(route);
    if (kind != SpendRouteKind.free && ledger.unexpectedSpend) {
      return const SpendDecision.block(
        '检测到未预期的点券消耗，已停止后续收费操作',
      );
    }

    switch (kind) {
      case SpendRouteKind.free:
        return const SpendDecision.allow();
      case SpendRouteKind.conditional:
        return _beforeCreate(body);
      case SpendRouteKind.paid:
        return _beforePaid(route, body);
    }
  }

  /// 兑换次数（时光能量）的两条链：`type=0` 关卡次数、`type=4` 共享宝箱次数。
  /// 换成功 = 这一组又多了一次，之前记的「免费次数已用完」不再成立。
  static const Set<String> _buyAttemptRoutes = <String>{
    'scene.activityHandler.copyBuyCountByEnergy',
    'scene.activityHandler.buyDungeonTreasureCnt',
  };

  @override
  void after(
    String route,
    Object? body,
    SpendReservation? reservation,
    Object? resp,
  ) {
    // 任务自己发的 canEnterCopy 也要进账：免费可用 / 用完都要反映到状态里。
    if (route == SpendRouteCatalog.canEnterRoute) {
      _rememberCanEnter(body, resp);
      return;
    }

    if (route == SpendRouteCatalog.createRoute) {
      // 一次 create 就消耗掉一次预检结论；下一轮必须重新问服务端。
      _verifiedFreeMids.remove(catalog.midOf(body));
      // 进本成功 = 这一关此刻**能跑**：之前「已用完」的结论过期了。
      if (codeOf(resp, orElse: 0) == 200) save.clearAllFreeExhausted();
    }

    // 兑换次数成功：这一组多了一次，别再用旧的「已用完」拦后面那一轮。
    if (_buyAttemptRoutes.contains(route) &&
        codeOf(resp, orElse: 0) == 200) {
      save.clearAllFreeExhausted();
    }

    if (reservation == null) {
      // 回包对账：正常 freeOnly 的免费路由不该出现 ticket consume；
      // 一旦出现，记 gross 消耗并熔断后续收费操作。
      if (resp != null) {
        final unexpected = ledger.recordUnexpected(save, resp);
        if (unexpected && route == SpendRouteCatalog.createRoute) {
          // 免费 create 也可能被服务端按点券兜底：UI 必须立刻不再显示可执行。
          save.markFreeExhausted(catalog.midOf(body));
        }
      }
      return;
    }
    if (resp == null) {
      // 请求失败 / 超时：服务端可能没扣，只释放预扣，不猜消耗。
      ledger.release(reservation);
      return;
    }
    ledger.settle(save, reservation, resp);
  }

  void _rememberCanEnter(Object? body, Object? resp) {
    final mid = catalog.midOf(body);
    if (mid <= 0) return;
    final code = codeOf(resp, orElse: 0);
    if (code == 200) {
      _verifiedFreeMids.add(mid);
      save.clearFreeExhausted(mid);
    } else if (code == 500 && _isExhaustedError(resp)) {
      save.markFreeExhausted(mid);
    }
  }

  Future<SpendDecision> _beforeCreate(Object? body) async {
    final mid = catalog.midOf(body);
    if (mid <= 0 || !catalog.needsFreeAdmission(mid)) {
      return const SpendDecision.allow();
    }

    // 任务刚发过 canEnterCopy 200：直接放行，避免同一轮重复读。
    if (_verifiedFreeMids.remove(mid)) {
      return const SpendDecision.allow();
    }

    // **每次都问服务端**（不能拿会话里的「已用完」备忘录直接拦）：
    // 备忘录是**以前**的结论，兑换次数（`copyBuyCountByEnergy`）会把那一关的
    // `dailyCount` 减回去、扫荡 / 结算也会改它；用旧结论拦，就成了
    // 「换了次数还是进不去」（用户 2026-11-13 九宫塔：状态说还有 1 次，执行被拦）。
    Object? enter;
    try {
      enter = await read(
        SpendRouteCatalog.canEnterRoute,
        <String, Object?>{'mid': mid},
      );
    } on Object catch (e) {
      // 不能因为读不到就继续发一个可能收费的 create。
      log.warn('ticket', 'canEnterCopy 预检失败，已阻止 create mid=$mid：$e');
      return SpendDecision.block('免费次数检查失败，已阻止进入：$e');
    }
    final code = codeOf(enter, orElse: 0);
    log.debug('ticket', 'canEnterCopy mid=$mid → code=$code');
    if (code == 200) {
      save.clearFreeExhausted(mid);
      return const SpendDecision.allow();
    }
    if (code == 500) {
      final exhausted = _isExhaustedError(enter);
      if (exhausted) save.markFreeExhausted(mid);
      if (_freeOnly) {
        return SpendDecision.block(
          exhausted ? '今日免费次数已用完' : '无法进入：${_errorOf(enter)}',
        );
      }
      if (!exhausted) {
        return SpendDecision.block('无法进入：${_errorOf(enter)}');
      }
      final cost = catalog.createCost(mid);
      if (cost == null) {
        return const SpendDecision.block('免费次数已用完，且无法确认点券费用');
      }
      return _reserve(SpendRouteCatalog.createRoute, cost, mid: mid);
    }
    return SpendDecision.block('无法确认免费次数（code=$code），已阻止进入');
  }

  SpendDecision _beforePaid(String route, Object? body) {
    if (_freeOnly) {
      return const SpendDecision.block('自动任务点券策略禁止消耗点券');
    }
    final cost = catalog.paidCost(route, body);
    if (cost == null || cost <= 0) {
      return const SpendDecision.block('无法确认这次操作的点券费用，已阻止');
    }
    return _reserve(route, cost, mid: catalog.midOf(body));
  }

  SpendDecision _reserve(String route, int cost, {required int mid}) {
    final decision = ledger.reserve(
      save: save,
      route: route,
      cost: cost,
      mid: mid,
      serverTime: save.serverTime,
    );
    if (!decision.allowed) {
      log.warn('ticket', '${decision.reason}（$route）');
    }
    return decision;
  }

  /// 服务端 500 也可能是“活动结束 / 战力不足”，不能一律标成“次数用完”；
  /// 只有错误文案确实在说次数，才把该关 mark 成免费次数耗尽。
  bool _isExhaustedError(Object? resp) {
    final msg = _errorOf(resp);
    return msg.contains('次数') &&
        (msg.contains('用完') || msg.contains('不足') || msg.contains('已用'));
  }

  String _errorOf(Object? resp) {
    if (resp is! Map) return '';
    return '${resp['error'] ?? resp['msg'] ?? resp['message'] ?? ''}';
  }
}
