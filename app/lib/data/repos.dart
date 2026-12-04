import 'dart:async';

import '../domain/account.dart';
import '../domain/job.dart';
import '../domain/ticket.dart';
import 'store.dart';

/// 全部 repository 合一（DEV.md §3.3：不做 `tables/` + `repos/` 两级）。
///
/// 一律「读时反序列化，写时整体回写」——数据量小，不值得做增量。
class JsonRepos {
  JsonRepos(this.store, {JsonStore? jobs}) : _jobs = jobs ?? store;

  /// 账号 / 方案（含凭据，`store/accounts.json`）。
  final JsonStore store;

  /// 一键方案（`store/jobs.json`）；单文件模式（测试）与 [store] 同一个。
  final JsonStore _jobs;

  // ------------------------------------------------------------------
  // 变化通知（P4：repos 是落盘数据的唯一权威源，写方法一处广播；
  // UI 单点订阅 accountsProvider，不再逐处手动刷新 —— F1 收口）
  // ------------------------------------------------------------------

  final StreamController<void> _changes = StreamController<void>.broadcast();

  /// 数据变化流（任意写方法落盘后广播一次）。
  Stream<void> get changes => _changes.stream;

  /// 关闭广播流（应用退出时调用；可重复调用）。
  void dispose() {
    if (!_changes.isClosed) _changes.close();
  }

  void _notify() {
    if (!_changes.isClosed) _changes.add(null);
  }

  // ------------------------------------------------------------------
  // 账号
  // ------------------------------------------------------------------

  /// 登录态运行时层：`loginState/loginMessage` **不进 JSON**（`Account.toJson`
  /// 无这两个键 —— 重启即未登录，对齐官方 `GameData.isLogin` 纯内存语义），
  /// 但会话内 `accounts()/account()` 重读必须保留 —— 否则 accountsProvider
  /// 重建列表后 UI 徽章回退「未登录」（登录成功 ≠ 显示未登录）。
  final Map<String, (LoginState, String)> _runtimeLogin = {};

  /// 槽位**元数据**运行时层：`status/角色名/等级/师徒/probedAt/建档时间(createdAt)/封号到期(blockTime)`
  /// **不落盘**（官方会话内存），同 `_runtimeLogin`——会话内重读要保留，否则刷新即丢。
  ///
  /// 它**不承载存档内容**（整档 `info` / 背包 `bag` 只在会话镜像 `SaveState` 里，
  /// §0.3）：原先这里贴的那份副本已删（2026-10-17 收口，P4）。
  final Map<String, Map<int, _SlotLive>> _runtimeSlots = {};

  Account _withRuntimeLogin(Account a) {
    final r = _runtimeLogin[a.id];
    if (r != null) {
      a
        ..loginState = r.$1
        ..loginMessage = r.$2;
    }
    final slots = _runtimeSlots[a.id];
    if (slots != null) {
      for (final s in a.slots) {
        slots[s.index]?.applyTo(s);
      }
    }
    return a;
  }

  void _captureSlots(Account a) {
    final m = _runtimeSlots.putIfAbsent(a.id, () => <int, _SlotLive>{});
    for (final s in a.slots) {
      m[s.index] = _SlotLive.from(s);
    }
  }

  List<Account> accounts() => store
      .listOf('accounts')
      .map((j) => _withRuntimeLogin(Account.fromJson(j)))
      .toList(growable: false);

  Account? account(String id) {
    for (final j in store.listOf('accounts')) {
      if (j['id'] == id) return _withRuntimeLogin(Account.fromJson(j));
    }
    return null;
  }

  Future<void> putAccount(Account a) async {
    _runtimeLogin[a.id] = (a.loginState, a.loginMessage);
    _captureSlots(a);
    final list = store.listOf('accounts');
    final i = list.indexWhere((e) => e['id'] == a.id);
    final j = a.toJson();
    if (i >= 0) {
      list[i] = j;
    } else {
      list.add(j);
    }
    store.putList('accounts', list);
    await store.save();
    _notify();
  }

  Future<void> removeAccount(String id) async {
    _runtimeLogin.remove(id);
    _runtimeSlots.remove(id);
    store.putList(
      'accounts',
      store.listOf('accounts')..removeWhere((e) => e['id'] == id),
    );
    await store.save();
    _notify();
  }

  // ------------------------------------------------------------------
  // 一键方案（Job）
  // ------------------------------------------------------------------

  List<Job> jobs() =>
      _jobs.listOf('jobs').map(Job.fromJson).toList(growable: false);

  Job? job(String id) {
    for (final j in _jobs.listOf('jobs')) {
      if (j['id'] == id) return Job.fromJson(j);
    }
    return null;
  }

  Future<void> putJob(Job j) async {
    final list = _jobs.listOf('jobs');
    final i = list.indexWhere((e) => e['id'] == j.id);
    final m = j.toJson();
    if (i >= 0) {
      list[i] = m;
    } else {
      list.add(m);
    }
    _jobs.putList('jobs', list);
    await _jobs.save();
    _notify();
  }

  Future<void> removeJob(String id) async {
    _jobs.putList(
      'jobs',
      _jobs.listOf('jobs')..removeWhere((e) => e['id'] == id),
    );
    await _jobs.save();
    _notify();
  }
}

/// 槽位「运行时态」的一份快照（不落盘，只在会话内存里随账号留存）。
class _SlotLive {
  _SlotLive.from(SlotInfo s)
    : status = s.status,
      roleName = s.roleName,
      roleLevel = s.roleLevel,
      roleName2 = s.roleName2,
      roleLevel2 = s.roleLevel2,
      probedAt = s.probedAt,
      hasStudent = s.hasStudent,
      createdAt = s.createdAt,
      blockTime = s.blockTime;

  final int status;
  final String roleName;
  final int roleLevel;
  final String roleName2;
  final int roleLevel2;
  final DateTime? probedAt;
  final bool hasStudent;
  final DateTime? createdAt;
  final DateTime? blockTime;

  void applyTo(SlotInfo s) {
    s
      ..status = status
      ..roleName = roleName
      ..roleLevel = roleLevel
      ..roleName2 = roleName2
      ..roleLevel2 = roleLevel2
      ..probedAt = probedAt
      ..hasStudent = hasStudent
      ..createdAt = createdAt
      ..blockTime = blockTime;
  }
}

/// 设置项（一个 map + 一堆类型化 getter/setter，不是模块）。
class SettingsRepo {
  SettingsRepo(this.store);

  final JsonStore store;

  /// 显式落盘（设置项改动后由 UI 调用；setter 内部已保存，这里是兜底）。
  Future<void> save() => store.save();

  Map<String, Object?> get _s => store.settings;

  T _read<T>(String key, T fallback) {
    final v = _s[key];
    if (v is T) return v;
    // JSON 里 300.0 与 300 都可能出现（`jsonEncode` 的 double 会带小数点，手工改过的不带）
    // → 数字型设置项一律宽容：`T == int` 走 toInt，`T == double` 走 toDouble。
    if (T == int && v is num) return v.toInt() as T;
    if (T == double && v is num) return v.toDouble() as T;
    return fallback;
  }

  Future<void> _write(String key, Object? value) async {
    _s[key] = value;
    await store.save();
  }

  // ---- 执行 ----

  /// 今日业务消息上限（DEV.md §6 默认 100000）。
  int get dailyLimit => _read<int>('dailyLimit', 100000);
  set dailyLimit(int v) => _write('dailyLimit', v);

  /// 单请求最小间隔（毫秒）。
  int get minIntervalMs => _read<int>('minIntervalMs', 200);
  set minIntervalMs(int v) => _write('minIntervalMs', v);

  /// 今日点券上限，0 = 不限制。
  /// 「点券使用上限」：允许每日消耗的点券总数（**默认 0**）。
  ///
  /// 「禁止使用点券」（开关默认开）时这个值**不生效**（闸门注入 0 = 一分都不许花）——
  /// 点券只有一份判断，见 `engine/gate.dart` 的 `ticketLimit` 注释。
  int get dailyTicketLimit => _read<int>('dailyTicketLimit', 0);
  set dailyTicketLimit(int v) => _write('dailyTicketLimit', v);

  /// 自动任务点券策略。
  ///
  /// 当前产品只开放 [SpendMode.freeOnly]；[SpendMode.dailyBudget] 是未来
  /// “每日预算 / 点券消耗提示”的占位。读取失败或旧值无法识别时一律回退
  /// [SpendMode.freeOnly]（fail-closed）。
  SpendMode get spendMode {
    final raw = _s['spendMode'];
    for (final mode in SpendMode.values) {
      if (mode.name == raw) return mode;
    }
    return SpendMode.freeOnly;
  }

  set spendMode(SpendMode v) => _write('spendMode', v.name);

  /// 点券预算账本（按账号）：`{day, spent, unexpected}`。
  ///
  /// 只给底层预算模式用；当前设置页只开放 freeOnly，所以一般读不到。
  /// 放在 settings 里是为了跨应用重启保留当天额度，避免“重启就重置”。
  Map<String, Object?> ticketLedgerOf(String accountId) {
    final all = _s['ticketLedgers'];
    if (all is! Map) return <String, Object?>{};
    final one = all[accountId];
    return one is Map
        ? Map<String, Object?>.from(one)
        : <String, Object?>{};
  }

  Future<void> saveTicketLedger(
    String accountId,
    Map<String, Object?> data,
  ) async {
    final raw = _s['ticketLedgers'];
    final all = raw is Map
        ? Map<String, Object?>.from(raw)
        : <String, Object?>{};
    all[accountId] = data;
    _s['ticketLedgers'] = all;
    await store.save();
  }

  /// 同时并发的账号数。
  int get concurrency => _read<int>('concurrency', 3);
  set concurrency(int v) => _write('concurrency', v);

  /// 跑之前弹危险操作确认框。
  bool get confirmDanger => _read<bool>('confirmDanger', true);
  set confirmDanger(bool v) => _write('confirmDanger', v);

  /// 当前启用的默认值模板 id；null = 用系统内置的「稳如老狗」。
  ///
  /// 注意：这里是「用户自选」的标记，null 不等于「没有默认值」——
  /// 没标记时默认值照样来自内置模板（见 `TemplateService.activeDefaultsTemplate`）。
  String? get activeDefaultsTemplateId {
    final v = _s['activeDefaultsTemplateId'];
    return v is String && v.isNotEmpty ? v : null;
  }

  set activeDefaultsTemplateId(String? v) =>
      _write('activeDefaultsTemplateId', v);

  /// 定时 Job 最近一次已触发的时刻键（`yyyy-MM-dd@HH:mm`）。
  ///
  /// **只用于重启后不重复触发**，不是用户配置；放在 settings 是为了避免
  /// 每次触发都回写 `jobs.json`（那会触发账号/方案列表刷新）。
  Map<String, String> get triggerLastFired {
    final raw = _s['triggerLastFired'];
    if (raw is! Map) return <String, String>{};
    return <String, String>{
      for (final e in raw.entries) '${e.key}': '${e.value}',
    };
  }

  Future<void> setTriggerLastFired(String jobId, String key) async {
    final raw = _s['triggerLastFired'];
    final map = raw is Map
        ? Map<String, Object?>.from(raw)
        : <String, Object?>{};
    map[jobId] = key;
    _s['triggerLastFired'] = map;
    await store.save();
  }

  /// 后台候领/循环队列（会话可恢复；不是用户配置）。
  List<Map<String, Object?>> get taskQueue {
    final raw = _s['taskQueue'];
    if (raw is! List) return <Map<String, Object?>>[];
    final out = <Map<String, Object?>>[];
    for (final e in raw.whereType<Map>()) {
      out.add(Map<String, Object?>.from(e));
    }
    return out;
  }

  Future<void> setTaskQueue(List<Map<String, Object?>> items) async {
    _s['taskQueue'] = items;
    await store.save();
  }

  /// **掉落领取并发**（同一时刻最多几件在飞）。默认 256 —— 与
  /// `battle/battle_sim.dart` 的 `kDropClaimConcurrency` **同值**（`store_test` 有断言守着）。
  /// 1 = 官方严格串行（慢，仅诊断用）。
  int get dropClaimConcurrency => _read<int>('dropClaimConcurrency', 256);
  set dropClaimConcurrency(int v) => _write('dropClaimConcurrency', v);

  /// 隐身浏览器登录（无窗口真内核，P0 静默链）。
  bool get silentBrowserLogin => _read<bool>('silentBrowserLogin', true);
  set silentBrowserLogin(bool v) => _write('silentBrowserLogin', v);

  // ---- 外观 ----

  /// 主题模式：`system` / `light` / `dark`（默认跟随系统）。
  String get themeMode => _read<String>('themeMode', 'system');
  set themeMode(String v) => _write('themeMode', v);

  /// 日志面板是否展开（默认开）。
  bool get logOpen => _read<bool>('logOpen', true);
  set logOpen(bool v) => _write('logOpen', v);

  /// 日志面板展开高度（像素，默认 220）。
  double get logHeight => _read<double>('logHeight', 220);
  set logHeight(double v) => _write('logHeight', v);

  /// 日志面板是否全屏（默认关）。
  bool get logFull => _read<bool>('logFull', false);
  set logFull(bool v) => _write('logFull', v);

  /// 手机端固定横屏；桌面无效（没有可锁的物理屏幕）。
  bool get landscape => _read<bool>('landscape', false);
  set landscape(bool v) => _write('landscape', v);

  /// **手机后台保持在线**（安卓前台服务保活，默认开）。
  ///
  /// `true` = 只要有账号在线就一直挂着前台服务，切后台 / 锁屏也不掉线（通知栏会常驻
  /// 一条提示）；`false` = 退回老行为（进程可能被冻结，回前台靠一次恢复兜底）。
  /// 桌面无效（桌面进程本来就不会被冻）。见 `services/online_keepalive.dart`。
  bool get onlineKeepAlive => _read<bool>('onlineKeepAlive', true);
  set onlineKeepAlive(bool v) => _write('onlineKeepAlive', v);

  /// 首次手机登录后的「去系统设置允许后台启动」提示是否已弹过。
  ///
  /// 厂商没有读取接口，记录的不是"开没开"（查不到），只是"提示过没有"——
  /// 所以每安装只弹一次，设置页里的入口始终保留。
  bool get autoStartGuideShown => _read<bool>('autoStartGuideShown', false);
  set autoStartGuideShown(bool v) => _write('autoStartGuideShown', v);

  // ---- 启动与关闭（仅桌面有 UI；值放这里是为了跟其它设置一起落盘）----

  /// 关闭窗口时最小化到托盘（桌面默认开）。
  ///
  /// 手机上没有托盘，这个值不会被读写（设置页也不渲染开关）。
  bool get closeToTray => _read<bool>('closeToTray', true);
  set closeToTray(bool v) => _write('closeToTray', v);

  /// 开机自启（桌面默认关）。写它的时候还要同步系统自启项，
  /// 见 `platform/desktop_lifecycle.dart` 的 `setAutoStart`。
  bool get autoStart => _read<bool>('autoStart', false);
  set autoStart(bool v) => _write('autoStart', v);
}
