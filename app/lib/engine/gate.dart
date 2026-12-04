import 'dart:async';

import '../core/clock.dart';
import '../core/logger.dart';
import '../core/util.dart';
import '../domain/mirror.dart';
import '../domain/ticket.dart';

/// 发包前的点券/免费次数准入接口。
///
/// 实现放在 `services/`（需要配置表 / 账号账本 / session），engine 只认这个
/// 接口，保持「engine 不反向依赖 services」。
abstract interface class SpendAdmission {
  /// 发包前判断；blocked 时调用方不得 `send`。
  Future<SpendDecision> before(String route, Object? body);

  /// 回包后结算；`resp == null` 表示请求失败，只释放预扣。
  ///
  /// [body] 原样带回：准入层要靠 `mid` 记录「免费次数刚被确认可用 / 已用完」。
  void after(
    String route,
    Object? body,
    SpendReservation? reservation,
    Object? resp,
  );
}


/// 危险路由表（`assets/routes/guard.json`）。
///
/// 条目是**路由名**（可机器校验）；`notes` 是中文说明，供方案编辑器显示。
class GuardRules {
  const GuardRules({
    this.spendTicket = const <String>{},
    this.irreversible = const <String>{},
    this.notes = const <String, String>{},
  });

  factory GuardRules.fromJson(Map<String, Object?> j) => GuardRules(
        spendTicket: _setOf(j['spendTicket']),
        irreversible: _setOf(j['irreversible']),
        notes: _notesOf(j['notes']),
      );

  static Set<String> _setOf(Object? v) =>
      v is List ? v.map((e) => '$e').toSet() : <String>{};

  static Map<String, String> _notesOf(Object? v) => v is Map
      ? v.map((k, val) => MapEntry('$k', '$val'))
      : <String, String>{};

  /// 花点券的路由。
  final Set<String> spendTicket;

  /// 不可逆路由。
  final Set<String> irreversible;

  /// 路由 → 中文说明。
  final Map<String, String> notes;

  static const GuardRules empty = GuardRules();

  bool get isEmpty => spendTicket.isEmpty && irreversible.isEmpty;

  /// 返回分类名（`spendTicket` / `irreversible`），安全路由返回 null。
  String? categoryOf(String route) {
    if (spendTicket.contains(route)) return 'spendTicket';
    if (irreversible.contains(route)) return 'irreversible';
    return null;
  }

  bool isGuarded(String route) => categoryOf(route) != null;

  /// 路由在方案编辑器里标红时显示的说明。
  String noteOf(String route) =>
      notes[route] ?? (isGuarded(route) ? '危险操作' : '');
}

/// 一个账号「今日」的限流计数。
///
/// **跨执行 / 跨存档共享**（由 `RunService` 按 accountId 持有一份，注入每个闸门），
/// 按天自动归零 —— 否则「每跑一个存档 / 每点一次『运行』都从 0 重数」，
/// 「今日上限」形同虚设（只成了「本次上限」）。
class DailyCounters {
  /// 今日已发出的业务消息数。
  int sent = 0;

  /// 今日已消耗的点券（滚动累加）。
  int ticketSpent = 0;

  /// 已达今日消息上限。
  bool tripped = false;

  /// 计数所属的那一天（用于跨天归零）。
  DateTime? day;

  bool warnedTripped = false;
  bool warnedTicket = false;
}

/// 请求管线 —— `engine/gate.dart` 一个类（DEV.md §6），**不是拦截链框架**。
///
/// 顺序：熔断 → 限流 → 危险路由 → 点券准入 → 真发包 → 回包结算 / 记日志。
///
/// 熔断/拦截**不抛异常**，改成返回一个 `code != 200` 的假响应：
/// 这样任务层自然把它记成「一次失败」然后继续跑（P1：不中止），
/// 同时又真的不再发包。只有 `tripped` 会让 pipeline 停掉该账号的剩余步骤。
class RequestGate {
  RequestGate({
    required this.send,
    required this.log,
    required this.clock,
    this.guard = GuardRules.empty,
    this.dailyLimit = 100000,
    this.minIntervalMs = 200,
    this.ticketLimit = -1,
    this.spendAdmission,
    DailyCounters? counters,
  }) : counters = counters ?? DailyCounters();

  /// 真正把包发出去（通常 = `session.request`）。
  final Future<Object?> Function(String route, Object? body) send;

  final Logger log;
  final Clock clock;
  final GuardRules guard;

  /// 今日业务消息上限（DEV.md §6，默认 100000）。
  int dailyLimit;

  /// 单次请求最小间隔（毫秒）。
  int minIntervalMs;

  /// **允许消耗的点券数**（今日累计，回包 `consume` 增量）。
  ///
  /// * `>= 0`：允许花这么多，超过就**硬熔断**（`tripped`，停掉本账号剩余步骤）；
  ///   其中 `0` = **一分都不许花** —— 「不使用点券」策略下，任何扣费都是意外，
  ///   当场熔断（2026-10-25 用户定稿：预算与熔断走同一份数值）；
  /// * `< 0`（默认 -1）：不限制 —— 探针 / 旧单测路径，**零额外开销**。
  ///
  /// 这是**旧的事后对账兜底**；有 [spendAdmission] 时以准入账本为准。
  int ticketLimit;

  /// 发包前的点券 / 免费次数准入；null = 不启用（探针 / 单测旧路径）。
  final SpendAdmission? spendAdmission;

  /// 今日计数（可跨多个闸门共享，见 [DailyCounters]）。
  final DailyCounters counters;

  /// 已达今日上限（true 后 pipeline 停止该账号剩余步骤）。
  bool get tripped => counters.tripped;
  set tripped(bool v) => counters.tripped = v;

  /// 今日已发出的业务消息数（不含心跳/握手/推送）。
  int get sentToday => counters.sent;
  set sentToday(int v) => counters.sent = v;

  /// 今日已消耗的点券（滚动累加）。
  ///
  /// P5-Q4B：数据源是**回包增量**（[ticketDeltaOf]，对齐官方「资产只从
  /// `consume`/`give` 来」的模型，官方从不做每步全量 entry），漏计由
  /// 跑后 entry 对账兜底。
  int get ticketSpentToday => counters.ticketSpent;
  set ticketSpentToday(int v) => counters.ticketSpent = v;

  DateTime? _lastAt;

  /// 真发包成功后的回包观察点（P4：回包是任务状态与资产的唯一增量通道，
  /// **一处消费**）——`run_service` 注入任务状态增量（`TaskStateStore`，
  /// 官方 TaskProxy 等价）与背包镜像增量（`mirror.applyBagDelta`）。
  /// 回包观察点。`body` = 本次请求体（用于需要「本地已知 id」的本地更新，
  /// 如邮件领取后按 `mailId` 从列表删）。
  void Function(String route, Object? body, Object? resp)? onResponse;

  // ------------------------------------------------------------------

  /// 进入新的一天：清零熔断与点券计数。
  void rollDay() {
    final today = _dayOf(clock.now());
    if (counters.day == today) return;
    final first = counters.day == null;
    counters.day = today;
    if (first) return;
    counters.sent = 0;
    counters.ticketSpent = 0;
    counters.tripped = false;
    counters.warnedTripped = false;
    counters.warnedTicket = false;
    log.debug('gate', '跨天，消息计数与点券计数已清零');
  }

  // ------------------------------------------------------------------

  Future<Object?> request(String route, Object? body) async {
    rollDay();

    // 1. 熔断（已触发则直接回失败，不再发包）
    if (tripped) {
      return _blocked('⛔ 已达今日消息上限（$dailyLimit），本账号今日不再发包');
    }

    // 2. 限流
    await _throttle();

    // 3. 熔断计数
    if (sentToday >= dailyLimit) {
      tripped = true;
      log.error('gate', '⛔ 已达今日消息上限 $dailyLimit，停止该账号今日任务');
      return _blocked('⛔ 已达今日消息上限（$dailyLimit）');
    }

    // 4. 危险路由
    final cat = guard.categoryOf(route);
    if (cat == 'irreversible' ||
        (cat == 'spendTicket' && spendAdmission == null)) {
      final note = guard.noteOf(route);
      log.error('gate', '⛔ 危险操作已拦截：${note.isEmpty ? route : note}');
      return _blocked('⛔ 危险操作已拦截：$route');
    }

    // 5. 点券 / 免费次数准入（必须在真发包之前）
    SpendDecision? decision;
    final admission = spendAdmission;
    if (admission != null) {
      try {
        decision = await admission.before(route, body);
      } on Object catch (e) {
        log.error('gate', '⛔ 点券准入检查失败，已阻止发包：$route（$e）');
        return _blocked('⛔ 点券准入检查失败：$e');
      }
      if (!decision.allowed) {
        final where = route.isEmpty ? '' : '（$route）';
        log.warn('gate', '⛔ 已拦截：${decision.reason}$where');
        return _blocked(decision.reason);
      }
    }

    // 6. 真发包
    final started = DateTime.now();
    _lastAt = clock.now();
    Object? resp;
    try {
      resp = await send(route, body);
    } on Object catch (e) {
      sentToday++;
      try {
        admission?.after(route, body, decision?.reservation, null);
      } on Object catch (afterError) {
        log.error('gate', '失败回包释放预扣出错：$route（$afterError）');
      }
      log.debug('gate', '$route 失败（已计数 $sentToday/$dailyLimit）：$e');
      rethrow;
    }
    sentToday++;
    final ms = DateTime.now().difference(started).inMilliseconds;
    _audit(route, resp, ms);
    // 点券保护（P5-Q4B）：有准入账本时由账本按 consume 结算；无准入时才走
    // 旧的事后熔断（探针 / 单测兼容路径）。结算异常不能把已成功的发包
    // 再走一遍失败分支（否则会二次计数 / 二次释放）。
    try {
      if (admission == null) {
        _accountTicket(resp);
      } else {
        admission.after(route, body, decision?.reservation, resp);
      }
    } on Object catch (e) {
      log.error('gate', '点券结算失败（回包已成功）：$route（$e）');
    }
    // 回包观察点：镜像增量 / entry 全量回填都从这里进（P4 一处消费）。
    final cb = onResponse;
    if (cb != null) cb(route, body, resp);
    return resp;
  }

  /// 把一笔回包的点券净变化记进 [ticketSpentToday]（只累计消耗）。
  ///
  /// **超限 = 硬熔断**（2026-10-25）：钱已经花出去了，这一包拦不住；能做的只是
  /// **不再发后面的包**（`tripped` 与「今日消息上限」同一套机制，pipeline 会停掉
  /// 本账号剩余步骤）。原先只打一行 error、后续照发 —— 用户实测「第 2 轮刷图把点券
  /// 花掉了也没拦住」就是这里。
  void _accountTicket(Object? resp) {
    if (ticketLimit < 0) return; // 不限制 = 零开销
    final d = ticketDeltaOf(resp);
    if (d >= 0) return;
    ticketSpentToday += -d;
    if (ticketSpentToday > ticketLimit) {
      tripped = true;
      if (!counters.warnedTicket) {
        counters.warnedTicket = true;
        log.error(
          'gate',
          ticketLimit == 0
              ? '⛔ 策略=不使用点券，但检测到点券消耗（$ticketSpentToday）'
                    '→ 停止本账号后续步骤，不再发包'
              : '⛔ 今日点券已达上限（$ticketSpentToday/$ticketLimit）'
                    '→ 停止本账号后续步骤，不再发包',
        );
      }
    }
  }

  // ------------------------------------------------------------------

  bool get ticketExceeded => ticketLimit >= 0 && ticketSpentToday > ticketLimit;

  /// pipeline 在每步之间调：熔断时补一条告警（只补一次）。
  bool announceTrip() {
    if (!tripped || counters.warnedTripped) return false;
    counters.warnedTripped = true;
    return true;
  }

  // ------------------------------------------------------------------

  Future<void> _throttle() async {
    final last = _lastAt;
    if (last == null) return;
    final wait = minIntervalMs -
        clock.now().difference(last).inMilliseconds;
    if (wait <= 0) return;
    await Future<void>.delayed(Duration(milliseconds: wait));
  }

  Map<String, Object?> _blocked(String msg) => <String, Object?>{
        'code': 503,
        'error': msg,
        'gate': true,
      };

  void _audit(String route, Object? resp, int ms) {
    // 宽容读（官方 AS3 的 `==` 也容忍字符串 code，见 `core/util.dart` 的 [codeOf]）。
    final code = codeOf(resp, orElse: 0);
    // 成功请求不再逐条打（一次刷图几千条，日志 14k 行里 gate 占 6k）；
    // 只有慢请求 / 非 200 才进 DEBUG。用户能看懂的失败原因由任务层和
    // 引擎步骤行（`❌`）报，别在这里再刷一遍路由名。
    if (code != 200 || ms >= 1000) {
      log.debug(
        'gate',
        '$route → code=$code ${ms}ms（$sentToday/$dailyLimit）',
      );
    }
  }

  DateTime _dayOf(DateTime t) => DateTime(t.year, t.month, t.day);
}
