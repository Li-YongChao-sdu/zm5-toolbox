import 'dart:async';
import 'dart:convert';
import 'dart:io' show Directory, File;

import 'package:flutter/material.dart' show ThemeMode;
import 'package:flutter/services.dart' show AssetManifest, rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import 'core/clock.dart';
import 'core/log_events.dart';
import 'core/logger.dart';
import 'data/repos.dart';
import 'data/store.dart';
import 'data/template_store.dart';
import 'domain/account.dart';
import 'domain/spend_decl.dart';
import 'domain/template.dart';
import 'engine/events.dart';
import 'engine/gate.dart';
import 'gameinfo/service.dart';
import 'gameinfo/snapshot.dart';
import 'gameinfo/source.dart';
import 'platform/asset_reader.dart';
import 'platform/keep_alive.dart';
import 'platform/paths.dart' as platform_paths;
import 'platform/window_chrome.dart' show applyWindowChrome;
import 'services/account_service.dart';
import 'services/arena_season_reward.dart';
import 'services/background_service.dart';
import 'services/careers_catalog.dart';
import 'services/exit_guard.dart';
import 'services/forum_signin_record.dart';
import 'services/function_open_catalog.dart';
import 'services/multiplayer/runner.dart';
import 'services/online_keepalive.dart';
import 'services/pet_training/store.dart';
import 'services/props_catalog.dart';
import 'services/run_service.dart';
import 'services/session_registry.dart';
import 'services/snapshot_service.dart';
import 'services/teacher_trial/online.dart';
import 'services/template_service.dart';
import 'services/toolbox_session.dart';
import 'tasks/service/executability_engine.dart';

/// 本次进程是否已经自动申请过保活相关权限。
///
/// 只问缺的、每次启动最多问一次：用户拒绝后下次启动会再问，但不会每次登录都弹。
bool _askedKeepAlivePermissions = false;

/// 全局运行时：`main` 里构造一次，通过 [runtimeProvider] 注入。
class AppRuntime {
  AppRuntime({
    required this.store,
    List<JsonStore>? stores,
    required this.repos,
    required this.settings,
    required this.log,
    required this.events,
    required this.guard,
    required this.clock,
    required this.accounts,
    required this.snapshots,
    required this.runs,
    required this.registry,
    required this.dataDir,
    required this.functionOpenCatalog,
    required this.executabilityEngine,
    GameInfoService? gameInfo,
    this.forumSigninRecord,
    BackgroundService? background,
    TemplateService? templates,
    TemplateStore? templateStore,
    List<DefaultsTemplate>? builtinDefaults,
  }) : stores = stores ?? <JsonStore>[store],
       // 测试便捷：不传就自行构造一个（不联网）；bootstrap 总是显式传入。
       gameInfo =
           gameInfo ??
           GameInfoService(
             store: GameInfoStore(
               p.join(dataDir, 'gameinfo'),
               tmpDir: p.join(dataDir, 'tmp'),
             ),
             source: GameInfoSource(),
             log: log,
             clock: clock,
           ) {
    // 在线配置更新完成 → 热表已换 → 活动门控重载（P4：权威源发通知，消费方单点订阅）。
    this.gameInfo.snapshot.addListener(_onConfigChanged);
    PropsCatalog.liveTables = this.gameInfo.table;
    CareersCatalog.liveTables = this.gameInfo.table;
    // 多人任务执行器（v1 总开关关闭；UI / 批量 / 后台共用这一份实例）。
    multiplayer = MultiplayerService(
      repos: repos,
      registry: registry,
      accounts: accounts,
      runs: runs,
      log: log,
      gameInfo: this.gameInfo,
    );
    // 双向互斥：多人跑的时候日常不再起跑（多人侧已在 `runJob` 里判 `runs.running`）。
    this.background =
        background ??
        BackgroundService(
          repos: repos,
          settings: settings,
          accounts: accounts,
          registry: registry,
          runs: runs,
          multiplayer: multiplayer,
          log: log,
          clock: clock,
          guard: guard,
          engine: executabilityEngine,
          catalog: functionOpenCatalog,
          gameInfo: this.gameInfo,
          forumSigninRecord: forumSigninRecord,
        );
    teacherTrial = TeacherTrialService(
      repos: repos, registry: registry, accounts: accounts, runs: runs,
      log: log, gameInfo: this.gameInfo,
      busyElsewhere: () => multiplayer.running || toolbox.running || this.background.busy,
      persist: _saveTeacherTrialRecord,
    );
    final trialRecord = File(p.join(dataDir, 'teacher-trial', 'last-run.json'));
    if (trialRecord.existsSync()) {
      try {
        teacherTrial.restoreRecord(jsonDecode(trialRecord.readAsStringSync()));
      } on Object {
        log.warn('teacher-trial', '上次运行记录读取失败，请核查记录后再运行');
      }
    }
    toolbox = ToolboxSessionService(
      repos: repos, registry: registry, accounts: accounts, runs: runs,
      log: log, catalog: functionOpenCatalog, gameInfo: this.gameInfo,
      busyElsewhere: () => multiplayer.running || teacherTrial.busy || this.background.busy,
    );
    petTrainingStore = FilePetTrainingStore(Directory(p.join(dataDir, 'pet-training')));
    runs.busyElsewhere = () => multiplayer.running || teacherTrial.busy || toolbox.running;
    multiplayer.busyElsewhere = () => toolboxBusy;
    // 关闭 / 退出前的提示：只看后台任务（2026-11-09 起不再评估方案未完成项）。
    exitGuard = ExitGuard(repos: repos, background: this.background);
    // 「有账号在线就保活」：手机起前台服务（桌面 no-op）。判据只认 `registry.events`，
    // 与跑不跑任务无关 —— 保的是账号在线这条连接本身。由 `bootstrap()` 调 `start()`。
    keepAlive = OnlineKeepAlive(
      registry: registry,
      log: log,
      enabled: settings.onlineKeepAlive,
      apply: (active) async {
        // 桌面没有前台服务，视为成功（别让 OnlineKeepAlive 反复重试刷日志）。
        if (!KeepAliveBridge.supported) return true;
        if (!active) {
          await KeepAliveBridge.stop();
          return true;
        }
        final ok = await KeepAliveBridge.start();
        if (!ok) return false;
        // 服务在平台线程上异步创建：等它真把前台通知挂上再查（查早了 running 还是 false）。
        KeepAliveStatus? st;
        for (var i = 0; i < 3; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 300));
          st = await KeepAliveBridge.status();
          if (st?.running == true) break;
        }
        if (st == null) {
          log.info('keepalive', '前台服务已启动（状态查询失败）');
          return true;
        }
        log.debug('keepalive', '保活自检：${st.snapshot()}');
        if (!st.running) {
          log.warn(
            'keepalive',
            '前台服务没能挂上前台通知'
            '${st.startError == null ? '' : '（${st.startError}）'}',
          );
          return false;
        }
        final issues = st.issues;
        log.info(
          'keepalive',
          '前台服务已启动 · ${issues.isEmpty ? '后台网络已就绪' : issues.join('、')}',
        );
        // 能自动申请的权限只问缺的（通知 / 电池优化白名单）；后台流量是设置页开关，
        // 只在自检里提示，不主动跳页面。每次启动最多问一次。
        if (!_askedKeepAlivePermissions) {
          _askedKeepAlivePermissions = true;
          if (!st.notifications) await KeepAliveBridge.requestNotifications();
          if (!st.batteryIgnored) await KeepAliveBridge.requestBatteryExemption();
        }
        return true;
      },
    );
    // A19：mirrorChanges 只在组合根订阅；后台服务只是消费“存档刚变过”这个信号。
    _mirrorSub = registry.mirrorChanges.listen(
      (_) => this.background.onSaveStateChanged(),
    );
    this.templates =
        templates ??
        TemplateService(
          settings: settings,
          // 内置模板列表是 assets 里只读 JSON 扫描而来（bootstrap 读好后传进来；测试可省）。
          builtins: builtinDefaults ?? const <DefaultsTemplate>[],
          store: templateStore ?? TemplateStore(p.join(dataDir, 'templates')),
        );
  }

  bool _reloadingCatalog = false;

  void _onConfigChanged() {
    if (_reloadingCatalog) return;
    _reloadingCatalog = true;
    unawaited(_reloadCatalog());
  }

  Future<void> _reloadCatalog() async {
    try {
      // 线上快照更新后，热表 `Activity` / `FunctionOpen` 已是新一期；按它重建门控。
      await functionOpenCatalog.load(liveTables: gameInfo.table, force: true);
    } on Object catch (e) {
      log.warn('gameinfo', '活动配置重载失败（保持旧表）：$e');
    } finally {
      _reloadingCatalog = false;
    }
  }

  /// 主存储（账号/方案 = `store/accounts.json`）。
  final JsonStore store;

  /// 全部分文件存储（退出时统一落盘）。
  final List<JsonStore> stores;
  final JsonRepos repos;
  final SettingsRepo settings;
  final Logger log;
  final EngineEvents events;
  final GuardRules guard;
  final Clock clock;
  final AccountService accounts;
  final SnapshotService snapshots;
  final RunService runs;

  /// 模板服务（方案模板 / 默认值模板）。
  late final TemplateService templates;

  /// 多人任务执行器（蛮荒 / 十绝）。与日常执行器平级，共用连接与请求管线。
  late final MultiplayerService multiplayer;
  late final TeacherTrialService teacherTrial;
  late final ToolboxSessionService toolbox;
  final arenaSeasonRewards = ArenaSeasonRewards();
  late final FilePetTrainingStore petTrainingStore;

  bool get toolboxBusy => teacherTrial.busy || toolbox.running;

  Future<void> _saveTeacherTrialRecord(Map<String, Object?> value) async {
    final file = File(p.join(dataDir, 'teacher-trial', 'last-run.json'));
    await file.parent.create(recursive: true);
    final temporary = File('${file.path}.tmp');
    await temporary.writeAsString(jsonEncode(value), flush: true);
    await temporary.rename(file.path);
  }

  /// 后台总控（方案定时 / 候领 / 循环）。由 `main()` 在**第一帧后**调 `start()`
  /// 启动计时器（此时 Shell 已注册验证码窗口回调）；
  /// 纯 widget 测试直接构造 AppRuntime 时不启 Timer，避免 pending timer。
  late final BackgroundService background;

  /// 「有账号在线就保活」（安卓前台服务；桌面 no-op）。
  ///
  /// 由 `bootstrap()` 调 `start()` 挂上在线状态信号（与 [background] 同一处理：
  /// 测试里不启，避免平台通道 / 订阅干扰）。
  late final OnlineKeepAlive keepAlive;

  late final StreamSubscription<String> _mirrorSub;

  /// 关闭 / 退出前的未完成检测（关窗口、手机返回键、退出登录共用）。
  late final ExitGuard exitGuard;

  /// 在线连接的唯一权威源（P5 长连接登录）。
  final SessionRegistry registry;

  final String dataDir;
  final FunctionOpenCatalog functionOpenCatalog;
  final ExecutabilityEngine executabilityEngine;

  /// 配置表服务（内置 baseline + 可选在线更新）。
  final GameInfoService gameInfo;

  /// 论坛签到的当日记录（本机落盘）；null = 未启用（测试便捷构造）。
  final ForumSigninRecordBase? forumSigninRecord;

  Future<void> close() async {
    teacherTrial.stop();
    toolbox.stop();
    // 应用退出：先停后台计时器，再停执行器，最后断连接（避免退出时又触发一次后台）。
    await background.disposeService();
    // 先停保活服务：下面 `registry.closeAll()` 会挨个断连，别让通知栏留着「保持在线」。
    await keepAlive.dispose();
    await _mirrorSub.cancel();
    await runs.dispose();
    gameInfo.snapshot.removeListener(_onConfigChanged);
    if (PropsCatalog.liveTables == gameInfo.table) PropsCatalog.liveTables = null;
    if (CareersCatalog.liveTables == gameInfo.table) CareersCatalog.liveTables = null;
    gameInfo.dispose();
    await registry.closeAll();
    repos.dispose();
    await events.close();
    await log.close();
    for (final s in stores) {
      try {
        await s.save();
      } on Object {
        /* 落不下就算了（退出路径） */
      }
    }
  }
}

/// 由 `main` override。直接 `ref.watch` 它的页面在测试里必须自己 override。
final runtimeProvider = Provider<AppRuntime>(
  (ref) => throw UnimplementedError('runtimeProvider 必须在 main() 里 override'),
);

/// 「启用横屏」开关的**运行时镜像**（`SettingsRepo.landscape` 落盘但不通知 ——
/// 布局分档（导航形态 / 双栏）要响应式感知它：开关一开，强制横屏的设备当场
/// 切到宽屏布局（`window_size.dart::effectiveLayoutWidthOf`）。
///
/// 默认 false（纯 widget 测试不 override 也能泵）；`main()` 建 `ProviderScope`
/// 时用 `overrideWithValue(rt.settings.landscape)` 带入落盘值；设置页开关写入时
/// 同步更新这里（不落盘的那次写由设置页自己调 `SettingsRepo` 完成）。
final landscapeProvider = StateProvider<bool>((ref) => false);

final runServiceProvider = Provider<RunService>(
  (ref) => ref.watch(runtimeProvider).runs,
);

final accountServiceProvider = Provider<AccountService>(
  (ref) => ref.watch(runtimeProvider).accounts,
);

/// 论坛签到的当日记录（本机落盘）；null = 未启用（状态规则退回「今天没记录」）。
final forumSigninRecordProvider = Provider<ForumSigninRecordBase?>(
  (ref) => ref.watch(runtimeProvider).forumSigninRecord,
);

/// 论坛签到记录的版本号。
///
/// `ForumSigninRecord` 是本地事实，不是 `SaveState` 的镜像；它的变化不会经过
/// `mirrorChanges`。这里单独收一条通道，再汇总进 [stateRevisionProvider]。
class ForumSigninRevisionNotifier extends StateNotifier<int> {
  ForumSigninRevisionNotifier(this._record) : super(0) {
    _sub = _record?.changes.listen((_) {
      if (mounted) state = state + 1;
    });
  }

  final ForumSigninRecordBase? _record;
  StreamSubscription<void>? _sub;

  @override
  void dispose() {
    final sub = _sub;
    if (sub != null) unawaited(sub.cancel());
    super.dispose();
  }
}

final forumSigninRevisionProvider =
    StateNotifierProvider<ForumSigninRevisionNotifier, int>(
      (ref) => ForumSigninRevisionNotifier(
        ref.watch(forumSigninRecordProvider),
      ),
    );

/// 账号列表 —— 两个权威源事件驱动的**单点投影**（P4：权威源一处发，
/// 这里一处收；F1 收口取代 26 处手动刷新）：
///  * `repos.changes` —— 落盘数据（账号/方案增删改、槽位元数据落盘）；
///  * `registry.events` —— 在线态（不落盘，P5 登录/退出/断线回落）。
///
/// **存档内容（会话镜像）不在这张表里**（2026-10-17 拆开）：镜像是「会话内存里的
/// 那份存档」，与「账号/槽位的落盘元数据」本是两回事。过去把它并进来，等于每收一个
/// 回包就把全部账号重新反序列化一遍（跑图时每秒 5 次），还让「存档变了」伪装成
/// 「账号列表变了」—— 存档有自己的通道：[mirrorRevisionProvider]。
class AccountsNotifier extends StateNotifier<List<Account>> {
  AccountsNotifier(this._rt) : super(_rt.accounts.list()) {
    _subs = [
      _rt.repos.changes.listen((_) => _refresh()),
      _rt.registry.events.listen((_) => _refresh()),
    ];
  }

  final AppRuntime _rt;
  late final List<StreamSubscription<Object?>> _subs;

  void _refresh() {
    if (mounted) state = _rt.accounts.list();
  }

  @override
  void dispose() {
    for (final s in _subs) {
      unawaited(s.cancel());
    }
    super.dispose();
  }
}

final accountsProvider = StateNotifierProvider<AccountsNotifier, List<Account>>(
  (ref) => AccountsNotifier(ref.watch(runtimeProvider)),
);

/// **存档镜像的版本号**（会话态，不落盘）：镜像内容一变就 +1。
///
/// 存档内容（`SaveState`，§0.3 的唯一权威源）是个**可变对象** —— 读它的人自己判断
/// 不出手里那份过期没有；所以由权威源改数据时发通知（`SaveState._bump` → `registry
/// .mirrorChanges`），这里收下来并 +1。凡是「从镜像现算」的 provider / 页面都
/// `ref.watch` 它（日常页可执行性 / 背包页 / 时光能量 / 提醒）。
///
/// 这正是 P4 的「一条变化走一条路」：改存档 → 走这条；改落盘数据 → 走
/// [accountsProvider]。两条不再互相借道 —— 旧写法靠"重建账号列表"顺带刷新存档相关
/// 界面，一旦漏发通知、或 `accounts()` 改成复用实例（身份相等就不再向下传），
/// 界面就会**静默**停在旧值。
/// **执行期**存档通知的合并窗口（用户 2026-11-11：跑方案时界面卡顿）。
///
/// 平时不合并：一次进档 / 一次手动操作只该刷新一次，且必须**立刻**可见
///（`repos_changes_test` 钉着「进档后版本号马上 +1」）。但执行时每 200ms 就有一条
/// 回包，每条都让日常页整页重算 → 5 次/秒白算，拖慢滚动与输入。
/// 所以只在 `RunTrace.running` 为真时按 500ms 一帧收束，结束后立刻补最后一帧。
const Duration kMirrorRevisionCoalesce = Duration(milliseconds: 500);

class MirrorRevisionNotifier extends StateNotifier<int> {
  MirrorRevisionNotifier(this._rt) : super(0) {
    _sub = _rt.registry.mirrorChanges.listen(_onChanged);
    _rt.runs.trace.addListener(_onRunningChanged);
  }

  final AppRuntime _rt;
  late final StreamSubscription<String> _sub;
  Timer? _timer;
  bool _dirty = false;

  bool get _running => _rt.runs.trace.running;

  void _onChanged(String _) {
    // 存档一变：既 +1 版本号让界面重算，也**确保「每分钟重算」的心跳在跑**（幂等）——
    // 「进档」走的就是这条通道，补上旧写法漏掉的触发点（见
    // `RunService.ensureDailyViewHeartbeat`）。
    _rt.runs.ensureDailyViewHeartbeat();
    if (!_running) {
      _timer?.cancel();
      _timer = null;
      _dirty = false;
      _flush();
      return;
    }
    if (_timer != null) {
      // 窗口内的后续变化并进下一帧（尾沿一定补发，不会丢）。
      _dirty = true;
      return;
    }
    // 前沿先刷一帧：执行刚开始的那一下马上可见，之后按窗口收束。
    _flush();
    _timer = Timer(kMirrorRevisionCoalesce, () {
      _timer = null;
      if (!_dirty) return;
      _dirty = false;
      _onChanged('');
    });
  }

  void _flush() {
    if (mounted) state = state + 1;
  }

  /// 执行结束 → 把窗口里攒着的那一帧立刻补上，界面落到最终状态。
  void _onRunningChanged() {
    if (_running) return;
    _timer?.cancel();
    _timer = null;
    final pending = _dirty;
    _dirty = false;
    if (pending) _flush();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _rt.runs.trace.removeListener(_onRunningChanged);
    unawaited(_sub.cancel());
    super.dispose();
  }
}

final mirrorRevisionProvider =
    StateNotifierProvider<MirrorRevisionNotifier, int>(
      (ref) => MirrorRevisionNotifier(ref.watch(runtimeProvider)),
    );

/// **活动门控配置的版本号**：在线配置更新完成 → catalog 重载 → +1。
///
/// 日常页的四态是从 catalog + 存档现算的；配置表换了以后必须重算，否则页面会
/// 停在「活动已结束」，直到用户切页/重启。这是 P4 的一条独立通道：配置变化走
/// 这条，存档变化走 [mirrorRevisionProvider]，不互相借道。
class CatalogRevisionNotifier extends StateNotifier<int> {
  CatalogRevisionNotifier(this._catalog) : super(_catalog.revision.value) {
    _catalog.revision.addListener(_onChange);
  }

  final FunctionOpenCatalog _catalog;

  void _onChange() {
    if (mounted) state = _catalog.revision.value;
  }

  @override
  void dispose() {
    _catalog.revision.removeListener(_onChange);
    super.dispose();
  }
}

final catalogRevisionProvider =
    StateNotifierProvider<CatalogRevisionNotifier, int>(
      (ref) => CatalogRevisionNotifier(
        ref.watch(runtimeProvider).functionOpenCatalog,
      ),
    );

/// **统一状态版本号**：服务端镜像 + 配置 + 本地记录。
///
/// 任何会改变「可执行性 / 状态芯片」的来源都必须进这个字符串：
/// * `SaveState` → `mirrorRevisionProvider`
/// * 活动/功能开放 → `catalogRevisionProvider`
/// * 论坛签到等本地记录 → `forumSigninRevisionProvider`
///
/// 页面、任务库缓存和 `DailyContext` 的派生快照只认这一个版本，避免某个页面
/// 只 watch 了 `mirrorRevision`，但状态其实来自另一个本地源。
final stateRevisionProvider = Provider<String>((ref) {
  final mirror = ref.watch(mirrorRevisionProvider);
  final catalog = ref.watch(catalogRevisionProvider);
  final forum = ref.watch(forumSigninRevisionProvider);
  return '$mirror|$catalog|$forum';
});

/// 执行进度文案（`3 / 12`），空 = 没在跑。
final runProgressProvider = StateProvider<String>((ref) => '');

// --- 外观 ---

ThemeMode _themeModeOf(String v) => switch (v) {
  'light' => ThemeMode.light,
  'dark' => ThemeMode.dark,
  _ => ThemeMode.system,
};

String _themeModeName(ThemeMode m) => switch (m) {
  ThemeMode.light => 'light',
  ThemeMode.dark => 'dark',
  ThemeMode.system => 'system',
};

/// 主题模式（跟随系统 / 浅 / 深）：读写 `SettingsRepo`，并同步原生标题栏。
class ThemeModeNotifier extends StateNotifier<ThemeMode> {
  ThemeModeNotifier(this._rt) : super(_themeModeOf(_rt.settings.themeMode)) {
    unawaited(applyWindowChrome(_themeModeName(state)));
  }

  final AppRuntime _rt;

  Future<void> set(ThemeMode m) async {
    if (m == state) return;
    state = m;
    _rt.settings.themeMode = _themeModeName(m);
    await applyWindowChrome(_themeModeName(m));
  }
}

final themeModeProvider = StateNotifierProvider<ThemeModeNotifier, ThemeMode>((
  ref,
) {
  return ThemeModeNotifier(ref.watch(runtimeProvider));
});

// --- 日志面板 ---

/// 日志面板状态（收起 / 展开高度 / 全屏），落盘到 `SettingsRepo`。
class LogPanelState {
  const LogPanelState({
    required this.open,
    required this.full,
    required this.height,
  });

  final bool open;
  final bool full;
  final double height;
}

class LogPanelPrefs extends StateNotifier<LogPanelState> {
  LogPanelPrefs(this._rt)
    : super(
        LogPanelState(
          open: _rt.settings.logOpen,
          full: _rt.settings.logFull,
          height: _rt.settings.logHeight,
        ),
      );

  final AppRuntime _rt;

  static const double minHeight = 120;
  static const double maxHeight = 720;

  /// 顶栏按钮 / 快捷键：收起⇄展开（全屏时先退出全屏）。
  void toggle() {
    if (state.full) {
      setFull(false);
      return;
    }
    final open = !state.open;
    state = LogPanelState(open: open, full: false, height: state.height);
    _rt.settings.logOpen = open;
  }

  void setHeight(double h) {
    final clamped = h.clamp(minHeight, maxHeight).toDouble();
    state = LogPanelState(open: true, full: false, height: clamped);
    _rt.settings.logHeight = clamped;
  }

  void setFull(bool v) {
    state = LogPanelState(open: true, full: v, height: state.height);
    _rt.settings.logFull = v;
  }
}

final logPanelProvider = StateNotifierProvider<LogPanelPrefs, LogPanelState>((
  ref,
) {
  return LogPanelPrefs(ref.watch(runtimeProvider));
});

// --- 全局工作区（当前在看哪个账号）---
//
// **只存「看哪个账号」这一件事**。「当前档」**不在这里** —— 它是**该账号自己在会话里
// 进入的档**（`SessionRegistry` 里那份 `SaveState.slot`，见 [currentSlotProvider]）：
// 每个账号一份、内存唯一。切账号只切账号、不碰档，所以「切走再切回」天然不丢。
// 会话态，不落盘。

class Workspace {
  const Workspace({this.accountId});

  final String? accountId;
}

class WorkspaceNotifier extends StateNotifier<Workspace> {
  WorkspaceNotifier() : super(const Workspace());

  /// 切换当前在看的账号（同一个 id → 无操作）。
  void setAccount(String? id) {
    if (state.accountId == id) return;
    state = Workspace(accountId: id);
  }

  /// 清空（登出 / 断线回落）。
  void reset() => state = const Workspace();
}

final workspaceProvider = StateNotifierProvider<WorkspaceNotifier, Workspace>((
  ref,
) {
  return WorkspaceNotifier();
});

/// 当前账号（来自全局选择器；账号被删则 null）。
final currentAccountProvider = Provider<Account?>((ref) {
  final id = ref.watch(workspaceProvider.select((w) => w.accountId));
  if (id == null) return null;
  for (final a in ref.watch(accountsProvider)) {
    if (a.id == id) return a;
  }
  return null;
});

/// 当前存档槽 = **当前账号自己在会话里进入的档**（`SaveState.slot`）。
///
/// 来源是 `SessionRegistry`（每账号一份、内存唯一）—— 不再是全局工作区里的槽号。
/// `mirrorRevisionProvider` 保证「进档 / 离开档」时这里当场重算。
final currentSlotProvider = Provider<SlotInfo?>((ref) {
  final a = ref.watch(currentAccountProvider);
  if (a == null) return null;
  ref.watch(mirrorRevisionProvider);
  final idx = ref.read(runtimeProvider).registry.enteredSlot(a.id);
  if (idx == null) return null;
  return a.slotOrNull(idx);
});

// --- 提醒红点（会话态，**不落盘**）---

/// 「提醒」导航红点的内存态：**有提醒 且 本次会话还没进过提醒页 → 亮**；
/// 进提醒页即视为「已看」，本次会话不再亮。
///
/// 取值 = 当前提醒的签名（`id` 按展示顺序拼接）；`null` = 从没看过 / 没有提醒。
/// 因为**不落盘**，重启后从 `null` 起算 → 有提醒会重新亮（用户要求）。
class ReminderSeenNotifier extends StateNotifier<String?> {
  ReminderSeenNotifier() : super(null);

  /// 把 [signature] 记为已看（与当前相同则不重复触发）。
  void markSeen(String signature) {
    if (state == signature) return;
    state = signature;
  }

  /// 会话上下文被清空（退出登录 / 退出存档）→ 清掉。
  /// 之后重新进档 / 重新登录，有提醒会重新亮（用户要求）。
  void reset() {
    if (state != null) state = null;
  }
}

/// 已看过的提醒签名（会话态，不落盘；提醒红点的判据见
/// `ui/widgets/reminders/reminder_dot.dart`）。
final reminderSeenProvider =
    StateNotifierProvider<ReminderSeenNotifier, String?>((ref) {
      final notifier = ReminderSeenNotifier();
      // 存档上下文被清空（`currentSlot` 变 null = 退出登录 / 退出存档）→ 视为重新开始。
      ref.listen(currentSlotProvider, (_, next) {
        if (next == null) notifier.reset();
      });
      return notifier;
    });

// --- Daily Module Providers ---

final functionOpenCatalogProvider = Provider<FunctionOpenCatalog>(
  (ref) => ref.watch(runtimeProvider).functionOpenCatalog,
);

final executabilityEngineProvider = Provider<ExecutabilityEngine>(
  (ref) => ref.watch(runtimeProvider).executabilityEngine,
);

// ------------------------------------------------------------------
// 初始化
// ------------------------------------------------------------------

/// 初始化数据目录 / 日志 / 设置 / 危险路由表 / 各服务。
///
/// 这里只做**顺序编排**：启动顺序本身有依赖（配置表要在活动门控前、日志要在各
/// 服务前），但每一段的细节放各自的私有函数里，改一段不用在两百行里上下翻。
Future<AppRuntime> bootstrap({Clock clock = const SystemClock()}) async {
  // 性能探针：从第一行就计时。日志在中途才挂文件，之前的打点先存内存，
  // 日志可用后一次性输出（统一前缀 [perf]，方便定位启动各阶段耗时）。
  final trace = _BootTrace();
  // 服务层读 assets 走可注入的读取器（不再直接依赖 Flutter）。
  installRootBundleAssetReader();
  final dir = await platform_paths.dataDir();
  trace.mark('数据目录定位');
  final tmpDir = _prepareTmpDir(dir);
  final stores = await _openStores(dir, tmpDir, trace);
  // 内置默认值模板：启动扫描 assets/templates/defaults/（每个 .json 一个，只读）。
  // 目录空 / 解析失败 → 直接启动失败（默认值模板是必需的）。
  final builtinDefaults = await _loadBuiltinDefaults();
  trace.mark('内置默认值模板读取');

  final core = await _openCore(stores, dir, clock, trace);
  final domain = await _openDomain(
    dir: dir,
    tmpDir: tmpDir,
    repos: core.repos,
    log: core.log,
    clock: clock,
    trace: trace,
  );
  final execution = await _openExecution(
    dir: dir,
    tmpDir: tmpDir,
    storeDir: stores.storeDir,
    repos: core.repos,
    settings: core.settings,
    events: core.events,
    guard: core.guard,
    snapshots: domain.snapshots,
    accounts: domain.accounts,
    gameInfo: domain.gameInfo,
    builtinDefaults: builtinDefaults,
    log: core.log,
    clock: clock,
    trace: trace,
  );

  final rt = AppRuntime(
    store: stores.accounts,
    stores: [stores.accounts, stores.settings, stores.jobs],
    repos: core.repos,
    settings: core.settings,
    log: core.log,
    events: core.events,
    guard: core.guard,
    clock: clock,
    accounts: domain.accounts,
    snapshots: domain.snapshots,
    runs: execution.runs,
    registry: execution.registry,
    dataDir: dir,
    functionOpenCatalog: domain.functionOpenCatalog,
    executabilityEngine: domain.executabilityEngine,
    gameInfo: domain.gameInfo,
    forumSigninRecord: execution.forumSigninRecord,
    builtinDefaults: builtinDefaults,
    templateStore: execution.templateStore,
    // 与 `RunService` 同一个实例（执行侧已经拿它取刷图设置了，别再建第二份）。
    templates: execution.templates,
  );
  trace.mark('AppRuntime 构造完成');
  // 后台定时器不在这里启动：它可能在 Shell 注册「验证码窗口」回调之前就
  // 触发登录（bootstrap 早于 runApp），遇到验证码会没有窗口可弹。
  // 由 `main()` 在第一帧后、验证码识别器就绪时再 `start()`。
  // 保活：挂上在线状态信号（启动时通常没有在线账号 → 什么都不做）。
  rt.keepAlive.start();
  trace.finish(core.log, accounts: core.repos.accounts().length);
  return rt;
}

/// 启动各阶段的产出（具名记录：比一长串位置参数好认）。
typedef _Stores = ({
  String storeDir,
  JsonStore accounts,
  JsonStore settings,
  JsonStore jobs,
});

typedef _Core = ({
  Logger log,
  JsonRepos repos,
  SettingsRepo settings,
  EngineEvents events,
  GuardRules guard,
});

typedef _Domain = ({
  SnapshotService snapshots,
  FunctionOpenCatalog functionOpenCatalog,
  ExecutabilityEngine executabilityEngine,
  AccountService accounts,
  GameInfoService gameInfo,
});

typedef _Execution = ({
  SessionRegistry registry,
  ForumSigninRecord forumSigninRecord,
  TemplateStore templateStore,
  TemplateService templates,
  RunService runs,
});

/// 写盘暂存目录（DEV.md §24）：上次崩溃留下的半截文件整目录清掉。
String _prepareTmpDir(String dir) {
  final tmpDir = p.join(dir, 'tmp');
  try {
    final staging = Directory(tmpDir);
    if (staging.existsSync()) staging.deleteSync(recursive: true);
  } on Object {
    /* 清不掉就让各 store 自己兜底清自己的那份 */
  }
  return tmpDir;
}

/// 打开并读取三份落盘文件（一类内容一个文件，DEV.md §24）。
Future<_Stores> _openStores(String dir, String tmpDir, _BootTrace trace) async {
  final storeDir = p.join(dir, 'store');
  final store = JsonStore(
    p.join(storeDir, 'accounts.json'),
    keys: {'accounts'},
    tmpDir: tmpDir,
  );
  final settingsStore = JsonStore(
    p.join(storeDir, 'settings.json'),
    keys: {'settings'},
    tmpDir: tmpDir,
  );
  final jobsStore = JsonStore(
    p.join(storeDir, 'jobs.json'),
    keys: {'jobs'},
    tmpDir: tmpDir,
  );
  await store.load();
  trace.mark('accounts.json 读取');
  await settingsStore.load();
  trace.mark('settings.json 读取');
  await jobsStore.load();
  trace.mark('jobs.json 读取');
  return (
    storeDir: storeDir,
    accounts: store,
    settings: settingsStore,
    jobs: jobsStore,
  );
}

/// 日志 → 仓储 / 设置 / 事件总线 → 危险路由表 → 消耗声明。
Future<_Core> _openCore(
  _Stores stores,
  String dir,
  Clock clock,
  _BootTrace trace,
) async {
  final log = Logger(clock: clock)
    // 日志级别**不做设置项**（纯排障），固定 debug：debug 也照常落盘，
    // 日志面板自己按级别过滤显示（`ui/widgets/log_view.dart`）。
    ..minLevel = LogLevel.debug
    ..attachFile(p.join(dir, 'logs', 'zm5.log'));
  // 日志可用：把之前累积的打点输出，之后直接走 log。
  trace.attach(log);

  final repos = JsonRepos(stores.accounts, jobs: stores.jobs);
  final settings = SettingsRepo(stores.settings);
  final events = EngineEvents();
  final guard = await _loadGuard();
  trace.mark('危险路由表加载');
  // 消耗声明（`spend.json`）：引擎按它把「这一步要花什么」变成取料动作，
  // 任务自己不再各写一份。缺失 → 空表（行为退回"不取料"，但不猜）。
  activeSpendCatalog = await _loadSpendCatalog();
  // 声明表为空 = 引擎不会替任何任务取料（等于退回老行为）。这不是"没配置"，
  // 是**打包/资产出了问题**：必须留痕，否则又会表现成「材料在仓库里但用不上」。
  if (activeSpendCatalog.isEmpty) {
    log.warn('boot', '消耗声明表为空（assets/routes/spend.json 没读到）→ 不会自动取料');
  } else {
    log.debug(
      'boot',
      '消耗声明 ${activeSpendCatalog.rules.length} 条：'
      '${activeSpendCatalog.routes.join('、')}',
    );
  }
  trace.mark('消耗声明加载');
  return (
    log: log,
    repos: repos,
    settings: settings,
    events: events,
    guard: guard,
  );
}

/// 账号 / 配置表 / 活动门控：进档裁剪新手福利要拿引擎做同一套判定，
/// 所以这几样一起建。
Future<_Domain> _openDomain({
  required String dir,
  required String tmpDir,
  required JsonRepos repos,
  required Logger log,
  required Clock clock,
  required _BootTrace trace,
}) async {
  final snapshots = SnapshotService();

  // 活动门控 catalog 与可执行性引擎先建好（`load()` 仍在 `gameInfo.init()` 之后，
  // 见下方的活动门控段）；进档裁剪新手福利要拿引擎做同一套判定。
  final functionOpenCatalog = FunctionOpenCatalog();
  final executabilityEngine = ExecutabilityEngine(functionOpenCatalog);

  final accounts = AccountService(
    repos: repos,
    log: log,
    snapshots: snapshots,
    engine: executabilityEngine,
  );

  // 配置表：内置 baseline 先顶上，在线更新是可选覆盖（main 里静默触发）。
  final gameInfo = GameInfoService(
    store: GameInfoStore(p.join(dir, 'gameinfo'), tmpDir: tmpDir),
    source: GameInfoSource(),
    log: log,
    clock: clock,
  );
  await gameInfo.init();
  trace.mark('配置表 init（hot+generated）');

  // 活动门控：**优先读运行时热表**（`Activity` / `FunctionOpen`）。这样游戏返场时
  // 线上配置一更新，活动 id / 名字 / 时间窗就自动跟上；热表缺失才回退安装包资产。
  // 必须在 `gameInfo.init()` 之后加载 —— 之前的顺序会永远读到打包的旧表。
  try {
    await functionOpenCatalog.load(liveTables: gameInfo.table);
    // 单张表整表失败时，catalog 仍会保留其余表可用，但涉及该表的**活动任务会
    // fail-closed**（禁止执行），不再像旧版那样静默当成“活动都开着”。
    // 坏在哪张表写进日志，便于用户/我们排查配置。
    final loadError = functionOpenCatalog.loadError;
    if (loadError != null) {
      log.warn('boot', '功能开放/活动配置整表加载失败（相关活动任务会禁止执行）：$loadError');
    }
  } on Object catch (e) {
    log.warn('boot', '功能开放表加载异常（相关活动任务会禁止执行）：$e');
  }
  trace.mark('活动门控 catalog 加载');

  return (
    snapshots: snapshots,
    functionOpenCatalog: functionOpenCatalog,
    executabilityEngine: executabilityEngine,
    accounts: accounts,
    gameInfo: gameInfo,
  );
}

/// 会话 / 论坛签到记录 / 模板 / 执行服务。
Future<_Execution> _openExecution({
  required String dir,
  required String tmpDir,
  required String storeDir,
  required JsonRepos repos,
  required SettingsRepo settings,
  required EngineEvents events,
  required GuardRules guard,
  required SnapshotService snapshots,
  required AccountService accounts,
  required GameInfoService gameInfo,
  required List<DefaultsTemplate> builtinDefaults,
  required Logger log,
  required Clock clock,
  required _BootTrace trace,
}) async {
  // P5 长连接：在线状态的唯一权威源（登录/退出/执行复用都走它）。
  final registry = SessionRegistry(
    connector: (Account a, {bool freshLogin = false}) =>
        accounts.connect(a, settings: settings, freshLogin: freshLogin),
    log: log,
    clock: clock,
    // 「回到前台恢复」要用的两件东西（恢复 = 重连 + 回原档，见 `_recover`）。
    // 注入而不是让 registry 反向依赖 AccountService（那会绕成分层死结）。
    accountOf: repos.account,
    enterSlot: (a, index, session, save) => accounts.enterSlot(
      a,
      index,
      session: session,
      save: save,
      tables: gameInfo.table,
    ),
    tableReader: gameInfo.table,
  );

  // 论坛签到的当日记录（本机落盘）：任务跑成功时写，状态规则读（方案 B）。
  final forumSigninRecord = ForumSigninRecord(
    path: p.join(storeDir, 'forum_signin.json'),
  );
  await forumSigninRecord.load();
  trace.mark('论坛签到记录读取');

  // 模板：一类一个目录、一个模板一个文件（`templates/plans/*.json`、`templates/defaults/*.json`）。
  final templateStore = TemplateStore(p.join(dir, 'templates'), tmpDir: tmpDir);

  // 模板服务**必须在这里就建好**：执行侧（`RunService` → 刷图设置的
  // `TaskContext.dungeonDefaults`）与界面侧共用同一个实例。以前只在 `AppRuntime`
  // 构造体里建、`RunService` 拿不到 → `dungeonDefaults` 恒为 null，刷图设置
  // 只在「新增任务」时生效，**跑的时候全按关卡表默认时长**（「开了」也一样刷 2 分钟；
  // 用户 2026-11-03 七轮报的就是这个）。
  final templates = TemplateService(
    settings: settings,
    builtins: builtinDefaults,
    store: templateStore,
  );

  final runs = RunService(
    repos: repos,
    settings: settings,
    accounts: accounts,
    snapshots: snapshots,
    log: log,
    events: events,
    clock: clock,
    guard: guard,
    registry: registry,
    gameInfo: gameInfo,
    forumSigninRecord: forumSigninRecord,
    // 执行时按「分类 + 关卡」现取刷图设置（每轮时长 / 抖动 / 战绩 / 间隔）。
    templates: templates,
  );

  return (
    registry: registry,
    forumSigninRecord: forumSigninRecord,
    templateStore: templateStore,
    templates: templates,
    runs: runs,
  );
}

/// 扫描内置默认值模板目录（`assets/templates/defaults/`）：每个 `.json` 一个模板，
/// 只读、不可删。目录为空 / 解析失败 → 抛错（宁可启动失败，因为默认值模板是必需的）。
Future<List<DefaultsTemplate>> _loadBuiltinDefaults() async {
  final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
  final paths = manifest
      .listAssets()
      .where((p) =>
          p.startsWith('assets/templates/defaults/') && p.endsWith('.json'))
      .toList()
    ..sort();
  if (paths.isEmpty) {
    throw const FormatException(
      '内置默认值模板目录为空：assets/templates/defaults/',
    );
  }
  final out = <DefaultsTemplate>[];
  for (final path in paths) {
    final raw = await rootBundle.loadString(path);
    out.add(parseBuiltinDefaultsAsset(raw));
  }
  return out;
}

/// 启动性能探针：记录从 bootstrap 第一行起各阶段的累计毫秒。
///
/// 只攒在内存里，[finish] 时一次输出（1 条 INFO 摘要 + 1 条 DEBUG 明细）；
/// 逐阶段的 `[perf]` 行已删除（2026-11-01：一次启动十几行，没人看）。
class _BootTrace {
  final Stopwatch _sw = Stopwatch()..start();
  final List<(String, int)> _marks = <(String, int)>[];

  void mark(String label) => _marks.add((label, _sw.elapsedMilliseconds));

  /// 日志可用后只记下来；真正输出在 [finish] 一次完成。
  void attach(Logger log) {}

  /// 启动结束：1 条 INFO 摘要 + 1 条 DEBUG 明细（不再逐阶段刷屏）。
  ///
  /// 配置版本不在这里报：它要联网确认，等它会把启动行拖慢（见 `configLine`）。
  void finish(Logger log, {required int accounts}) {
    log.info(
      'boot',
      startupDoneLine(accounts: accounts, ms: _sw.elapsedMilliseconds),
    );
    if (_marks.isNotEmpty) {
      log.debug(
        'boot',
        '启动明细：${_marks.map((e) => '${e.$1} ${e.$2}ms').join(' / ')}',
      );
    }
  }
}

// ------------------------------------------------------------------

Future<GuardRules> _loadGuard() async {
  try {
    final text = await rootBundle.loadString('assets/routes/guard.json');
    final decoded = jsonDecode(text);
    if (decoded is Map) {
      return GuardRules.fromJson(Map<String, Object?>.from(decoded));
    }
  } on Object {
    // 资源缺失时退化成「没有危险路由表」——方案编辑器会照常工作，
    // 只是不再标红。启动日志里会写成 0/0，用户能看见。
  }
  return GuardRules.empty;
}

/// 读消耗声明表（`assets/routes/spend.json`）；缺失 → 空表（不取料，但也不猜）。
Future<SpendCatalog> _loadSpendCatalog() async {
  try {
    final text = await rootBundle.loadString('assets/routes/spend.json');
    final decoded = jsonDecode(text);
    if (decoded is Map) {
      return SpendCatalog.fromJson(Map<String, Object?>.from(decoded));
    }
  } on Object {
    // 缺声明表 = 任务不取料（行为与老版本一致），但**不会**伪造"不用花"。
  }
  return SpendCatalog.empty;
}
