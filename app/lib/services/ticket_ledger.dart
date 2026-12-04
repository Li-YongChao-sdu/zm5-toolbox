import 'dart:async';

import '../core/logger.dart';
import '../data/repos.dart';
import '../domain/mirror.dart';
import '../domain/ticket.dart';
import 'save_state.dart';

/// 点券预算账本（每个账号一份）。
///
/// 只负责「今天还能不能花 / 花完怎么记账」，不判断路由语义；路由识别和免费次数
/// 准入在 `spend_admission.dart`。这样预算与业务解耦，免费模式不需要任何预算表。
class TicketLedger {
  TicketLedger({
    required this.settings,
    this.accountId = '',
    this.log,
  });

  final SettingsRepo settings;

  /// 账号 id；为空 = 不落盘（单测 / 纯内存用途）。
  final String accountId;

  final Logger? log;

  /// 已预扣、还未回包的额度；同一账号同一时间只允许一个收费请求在途。
  int _reserved = 0;
  int get reserved => _reserved;

  /// 今日已消耗（gross consume）。**按账号**保存在账本里，不跟某个存档槽位走：
  /// 同账号切槽不能把当天预算重置掉。`SaveState` 里那份只用于会话内展示 / 通知。
  int get spentToday => _spentToday;
  int _spentToday = 0;

  String? _day;

  /// 是否在非收费路径上检测到意外点券消耗。
  ///
  /// 这是“回包对账”兜底：正常情况下 freeOnly 不应出现；一旦出现，说明路由目录
  /// 漏了某个收费入口，后续收费/条件收费请求一律停，避免继续花。
  bool get unexpectedSpend => _unexpectedSpend;
  bool _unexpectedSpend = false;

  int? remaining(SaveState save) {
    final limit = settings.dailyTicketLimit;
    if (settings.spendMode != SpendMode.dailyBudget || limit <= 0) return null;
    final left = limit - _spentToday - _reserved;
    return left < 0 ? 0 : left;
  }

  /// 进入新的一天 / 新会话时调用；内部只在服务器日期变化时清账。
  void rollDay(SaveState save, DateTime serverTime) {
    final day = _dayKey(serverTime);
    if (_day == null) {
      final stored = accountId.isEmpty
          ? const <String, Object?>{}
          : settings.ticketLedgerOf(accountId);
      if ('${stored['day'] ?? ''}' == day) {
        _spentToday = _asInt(stored['spent']);
        _unexpectedSpend = stored['unexpected'] == true;
      }
      _day = day;
    } else if (_day != day) {
      _day = day;
      _spentToday = 0;
      _reserved = 0;
      _unexpectedSpend = false;
    }
    // 槽位内的“免费次数耗尽”标记 / UI 展示按各槽自己的日界线清。
    save.rollTicketDayChanged(serverTime);
  }

  /// 预扣一次收费额度。
  ///
  /// 返回 `allow` 时 [SpendDecision.reservation] 非空，调用方必须在回包后
  /// 调 [settle]（成功）或 [release]（失败/超时）。
  SpendDecision reserve({
    required SaveState save,
    required String route,
    required int cost,
    int mid = 0,
    DateTime? serverTime,
  }) {
    final now = serverTime ?? save.serverTime;
    rollDay(save, now);
    if (_unexpectedSpend) {
      return const SpendDecision.block('检测到未预期的点券消耗，预算模式已停止');
    }
    if (settings.spendMode != SpendMode.dailyBudget) {
      return const SpendDecision.block('自动任务点券策略禁止消耗点券');
    }
    final limit = settings.dailyTicketLimit;
    if (limit <= 0) {
      return const SpendDecision.block('未设置每日点券预算');
    }
    if (cost <= 0) {
      // 免费请求不应该走预算；交给调用方按免费处理。
      return const SpendDecision.allow();
    }
    final used = _spentToday + _reserved;
    if (used + cost > limit) {
      return SpendDecision.block(
        '今日点券预算不足（已用 $used / 上限 $limit，本次需要 $cost）',
      );
    }
    _reserved += cost;
    return SpendDecision.allow(
      reservation: SpendReservation(route: route, cost: cost, mid: mid),
    );
  }

  /// 回包后结算：释放预扣，按实际 `consume` 记 gross 消耗。
  void settle(SaveState save, SpendReservation reservation, Object? resp) {
    _reserved -= reservation.cost;
    if (_reserved < 0) _reserved = 0;
    final actual = ticketConsumeOf(resp);
    if (actual <= 0) return;
    _spentToday += actual;
    save.addTicketSpent(actual);
    _persist();
    if (actual > reservation.cost) {
      _unexpectedSpend = true;
      log?.warn(
        'ticket',
        '收费回包实际扣 $actual 点券，超过预扣 ${reservation.cost}'
            '（${reservation.route}），后续请求将被预算拦住',
      );
    }
  }

  /// 非收费路径回包却出现 `consume ticket`：记消耗并熔断后续收费请求。
  ///
  /// 正常 freeOnly 不应走到这里；走到说明路由目录漏了入口，属于必须暴露的 bug。
  /// 返回是否真的检测到消耗。
  bool recordUnexpected(SaveState save, Object? resp) {
    final actual = ticketConsumeOf(resp);
    if (actual <= 0) return false;
    _unexpectedSpend = true;
    _spentToday += actual;
    save.addTicketSpent(actual);
    _persist();
    log?.error(
      'ticket',
      '检测到未预期的点券消耗 ×$actual；freeOnly 不会继续发收费请求',
    );
    return true;
  }

  /// 请求失败 / 超时：只释放预扣，不记消耗（服务端可能没扣，不能猜）。
  void release(SpendReservation reservation) {
    _reserved -= reservation.cost;
    if (_reserved < 0) _reserved = 0;
  }

  void _persist() {
    if (accountId.isEmpty || _day == null) return;
    unawaited(
      settings
          .saveTicketLedger(accountId, <String, Object?>{
            'day': _day,
            'spent': _spentToday,
            'unexpected': _unexpectedSpend,
          })
          .catchError((Object e) {
        log?.warn('ticket', '点券预算落盘失败（不影响本次发包）：$e');
      }),
    );
  }

  static int _asInt(Object? v) {
    if (v is num) return v.toInt();
    return int.tryParse('$v') ?? 0;
  }

  static String _dayKey(DateTime t) =>
      '${t.year}-${t.month.toString().padLeft(2, '0')}-'
      '${t.day.toString().padLeft(2, '0')}';
}
