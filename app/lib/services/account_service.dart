import '../auth/http_session.dart';
// 只借 `LoginResult` 一个符号（登录链的底层实现另见 `auth/login.dart`）。
import '../auth/login.dart' show LoginResult;
import '../core/clock.dart';
import '../core/logger.dart';
import '../data/repos.dart';
import '../domain/account.dart';
import '../game/session.dart';
import '../tasks/service/executability_engine.dart';
import 'login_flow.dart';
import 'save_state.dart';
import 'slot_ops.dart';
import 'snapshot_service.dart';

// 形状（对外路径 / 符号）保持不变：调用方仍 `import 'services/account_service.dart'`。
// 存档槽的顶层 helper（`fetchHasStudent`）随「进档」在 `slot_ops.dart` 里，
// 这里 re-export 让既有 import 方零改动。
// （原先两个「把 entry 抄进 `SlotInfo`」的 helper 已删 —— 存档内容只有会话镜像
// 一个权威源，2026-10-17 收口。）
export 'slot_ops.dart';

/// 账号门面：把两类职责转调给 [AccountLoginFlow]（登录 / 凭据链路）与 [SlotOps]
/// （进档 / 建删槽），**对外 API 与调用方式保持不变**。
///
/// 账号增删改查（[list] / [put] / [remove]）仍是薄封装。
class AccountService {
  AccountService({
    required this.repos,
    required this.log,
    this.snapshots,
    /// **时钟**（DEV.md §3.2 唯一注入抽象）：时间戳（`lastLoginAt` / `probedAt` /
    /// 存档槽合并时间）一律走它 —— 单测就能注入假时钟断言「什么时候记的」。
    this.clock = const SystemClock(),
    Future<LoginResult> Function(String account, String password)? loginFn,
    Future<String> Function(HttpSession sess, String account, int uid)?
    userAuthFn,
    Future<GameSession> Function(Account a, SettingsRepo settings)?
    connectGameFn,
    ExecutabilityEngine? engine,
  }) {
    _flow = AccountLoginFlow(
      repos: repos,
      log: log,
      clock: clock,
      loginFn: loginFn,
      userAuthFn: userAuthFn,
      connectGameFn: connectGameFn,
    );
    _slots = SlotOps(
      repos: repos,
      log: log,
      clock: clock,
      snapshots: snapshots,
      flow: _flow,
      engine: engine,
    );
  }

  final JsonRepos repos;
  final Logger log;

  /// 时钟（默认系统时间；单测注入 `FakeClock`）。
  final Clock clock;

  /// 登录后记资产快照用（可空 = 不记，测试不依赖）。
  final SnapshotService? snapshots;

  late final AccountLoginFlow _flow;
  late final SlotOps _slots;

  List<Account> list() => repos.accounts();

  Future<void> put(Account a) => repos.putAccount(a);

  Future<void> remove(String id) => repos.removeAccount(id);

  /// 显式退出登录（凭据态回落「未登录」，见 [AccountLoginFlow.logout]）。
  Future<void> logout(Account a) => _flow.logout(a);

  /// 用账号密码换 uid + token（见 [AccountLoginFlow.refreshToken]）。
  Future<void> refreshToken(Account a) => _flow.refreshToken(a);

  /// 连上正式服（见 [AccountLoginFlow.connect]）。
  Future<GameSession> connect(
    Account a, {
    required SettingsRepo settings,
    bool freshLogin = false,
  }) =>
      _flow.connect(a, settings: settings, freshLogin: freshLogin);

  /// 「登录」：连游戏读存档列表（见 [AccountLoginFlow.login]）。
  Future<String> login(
    Account a, {
    required SettingsRepo settings,
    bool freshLogin = true,
    GameSession? reuse,
  }) =>
      _flow.login(a, settings: settings, freshLogin: freshLogin, reuse: reuse);

  /// **进入存档档**（见 [SlotOps.enterSlot]）。
  Future<bool> enterSlot(
    Account a,
    int index, {
    required GameSession session,
    required SaveState save,
    Object? Function(String table)? tables,
  }) =>
      _slots.enterSlot(a, index, session: session, save: save, tables: tables);

  /// 删除存档槽（见 [SlotOps.deleteSlot]）。
  Future<void> deleteSlot(
    Account a,
    int index, {
    required SettingsRepo settings,
    GameSession? reuse,
  }) =>
      _slots.deleteSlot(a, index, settings: settings, reuse: reuse);

  /// 创建存档（见 [SlotOps.createSlot]）。
  Future<void> createSlot(
    Account a,
    int index, {
    required List<int> roleIds,
    required SettingsRepo settings,
    GameSession? reuse,
  }) =>
      _slots.createSlot(
        a,
        index,
        roleIds: roleIds,
        settings: settings,
        reuse: reuse,
      );
}
