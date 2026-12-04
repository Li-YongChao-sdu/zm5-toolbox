import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../bootstrap.dart';
import '../../domain/account.dart';
import '../../domain/second_password.dart';
import '../../services/forum_signin_service.dart';
import '../../services/second_password.dart';

/// 账号页里**要跨部件共享的状态**：忙态。
///
/// 只有「数据 + 行为」在这儿；`_narrowDetail`（窄屏布局开关）、`TabController`、
/// 输入框与弹框这类**纯界面态**仍留在页面 `State`（P3）。不可变 + 手写 [copyWith]，
/// 不引 codegen、不加依赖。
///
/// **「当前选中账号」不在本状态里** —— 唯一权威源是全局 `workspace.accountId`
/// （见 [AccountsPageController.effectiveSelection]）；此处再存一份会与它漂移。
class AccountsPageState {
  const AccountsPageState({this.busy = false});

  /// 忙态（登录 / 进入档 / 删档 / 建档进行中）→ 行内动作置灰。
  final bool busy;

  AccountsPageState copyWith({bool? busy}) =>
      AccountsPageState(busy: busy ?? this.busy);
}

/// 账号页控制器：把原来挂在 `_AccountsPageState` 上的「数据 + 编排」收进来 ——
/// widget 只 `ref.watch` 它自动重建。
///
/// 只依赖 `lib/services/` 与 `lib/domain/`（A7）；业务能力一律走既有 service
/// （`AccountService` / `SessionRegistry` / 论坛签到服务），不另建缓存（P4）。
///
/// **红线**：二级密码是**会话内存态**，只经 [secondPassword]（=
/// `services/second_password.dart` 的门面 `secondPasswordGate`）读写 —— **绝不落盘**、
/// 未解锁**不自动重试**（上锁 = 清内存，官方没有「上锁」路由）。需要 `context` 的弹框
/// 与轻提示留在页面 UI：UI 弹框拿结果，这里改状态 / 跑动作。
class AccountsPageController extends StateNotifier<AccountsPageState> {
  AccountsPageController({
    required this.rt,
    required this.workspace,
    required this.secondPassword,
  }) : super(const AccountsPageState());

  /// 运行时（服务对象集合）：进入档 / 删档 / 建档 / 退出登录 / 日志 / 会话注册表都走它。
  final AppRuntime rt;

  /// 全局「当前账号 · 当前存档」工作区（切换账号 / 进档时同步）。
  final WorkspaceNotifier workspace;

  /// UI 取会话态的**唯一入口**（[SecondPasswordGate]）—— **只给值 + 动作，不交出实例**。
  /// 会话态实例会随登出 / 断线 / 重登被整份替换，交出实例必被缓存
  /// （2026-10-17 事故：账号页缓存了登出前的旧实例 → 解锁写进旧实例、发包判定用新实例）。
  final SecondPasswordGate secondPassword;

  /// 是否忙（UI 的「登录」编排用它挡重复点击）。
  bool get busy => state.busy;

  // ------------------------------------------------------------ 选中

  /// 选中某账号（= 把它设为全局「当前账号」）。
  ///
  /// 只改全局工作区（唯一权威源）；当前是否已选中由 [effectiveSelection] 直读工作区
  /// 现算，不另存一份。切到**同一账号**时 `workspace.setAccount` 是**无操作**（保留
  /// 该账号的 `slot`）；切到**不同账号**才清 `slot`（见 `WorkspaceNotifier.setAccount`）。
  ///
  /// **执行中锁定**：直接执行 / 账号方案执行正在跑时（[RunService.locksWorkspace]），
  /// 切到别的账号会打断正在跑的任务，直接拒绝。
  void select(String id) {
    if (rt.runs.control.locksWorkspace) return;
    workspace.setAccount(id);
  }

  /// 当前有效选中：直读全局「当前账号」[workspace] 的 `accountId`，
  /// 命中列表 → 该账号；读不到 → 回落第一个；空列表 → null。
  ///
  /// 面板选中的账号 = 全局当前的账号（用户拍板）；因 `accountId` 是持久全局态，
  /// 离开账号页再回来（控制器 autoDispose）也能记住选择。
  Account? effectiveSelection(List<Account> accounts) {
    final id = workspace.state.accountId;
    for (final a in accounts) {
      if (a.id == id) return a;
    }
    return accounts.isEmpty ? null : accounts.first;
  }

  // ------------------------------------------------------------ 忙态

  /// 置忙态（「登录」那类需要 `context` 弹框的编排由 UI 跑，这里只管忙碌标志）。
  void setBusy(bool v) => state = state.copyWith(busy: v);

  // ------------------------------------------------------------ 会话态（直读）

  /// 在线与否**直读唯一权威源**（`SessionRegistry`）—— 不持有镜像（P4/P5）。
  bool onlineOf(Account a) => rt.registry.isOnline(a.id);

  /// 服务端说这个账号**设了二级密码**吗（登录回包 `user.secondPassword.havePwd`）。
  /// 判据**只认服务端事实**，与账号里填没填密码无关。
  bool hasSecondPassword(Account a) {
    final uid = _uidOf(a);
    return uid != null && secondPassword.hasPassword(uid);
  }

  /// 二级密码当前是否已解锁（解锁 = 密码进了**会话内存**）。
  bool secondUnlocked(Account a) {
    final uid = _uidOf(a);
    return uid != null && secondPassword.unlocked(uid);
  }

  /// 该账号**当前在线会话**的 uid（未登录 / 没 uid → null）。
  /// **每次现算**；不持有任何会话态实例（见 [secondPassword] 的说明）。
  int? _uidOf(Account a) {
    final uid = a.uid;
    if (uid == null) return null;
    if (!rt.registry.isOnline(a.id)) return null;
    return uid;
  }

  // ------------------------------------------------------------ 前置校验

  /// 已有网页登录态先交给免密登录链核验，失效时由登录服务提示补充凭据。
  String? credentialsError(Account a) {
    if (a.webCookies.isNotEmpty) return null;
    return (a.username.isEmpty || a.password.isEmpty)
        ? '请先填写 4399 账号与密码'
        : null;
  }

  // ------------------------------------------------------------ 动作

  /// **进入档**（官方选档进入，`EnterRecordCmd`）：幂等 —— 已在场直接复用；
  /// 未登录先跳过（返回提示，由 UI 弹）。
  Future<String?> enterSlot(Account a, int index) async {
    final session = rt.registry.online(a.id);
    if (session == null) return '还没登录';
    // 执行中锁定：直接执行 / 账号方案执行正在跑时，切存档会打断正在跑的任务。
    if (rt.runs.control.locksWorkspace || rt.toolboxBusy) {
      return '执行中，无法切换存档';
    }
    if (state.busy) return null;
    setBusy(true);
    try {
      await rt.accounts.enterSlot(
        a,
        index,
        session: session,
        save: rt.registry.saveState(a.id),
        tables: rt.gameInfo.table,
      );
      // 进入的档由会话镜像（`SaveState.slot`）记着；这里只把「当前账号」切过去。
      workspace.setAccount(a.id);
    } on Object catch (e) {
      rt.log.debug('probe', '${a.label} 进入档$index 失败：$e');
    } finally {
      if (mounted) setBusy(false);
    }
    return null;
  }

  /// 「退出登录」（P5：唯一的主动断开途径）：断开长连接 + 凭据态回落「未登录」
  /// + **全局工作区一并回落**（DEV.md §22）。
  Future<void> logout(Account a) async {
    if (state.busy) return;
    setBusy(true);
    try {
      await rt.registry.logout(a.id);
      await rt.accounts.logout(a);
      // 否则底部状态栏还挂着旧的「档N」，且提醒红点的「已看」签名不会复位。
      workspace.reset();
      rt.log.info('login', '${a.label} 已退出登录');
    } on Object catch (e) {
      rt.log.error('login', '${a.label} 退出登录失败：$e');
    } finally {
      if (mounted) setBusy(false);
    }
  }

  /// 切换「默认存档」（再点一次取消）。
  Future<void> toggleDefaultSlot(Account a, int index) async {
    a.defaultSlot = a.defaultSlot == index ? null : index;
    await rt.accounts.put(a);
  }

  /// 保存某档的**存档级设置**（如背包-仓库算法开关），随账号落盘。
  Future<void> saveSlotSettings(
    Account a,
    int index,
    SlotSettings settings,
  ) async {
    for (final s in a.slots) {
      if (s.index == index) {
        s.slotSettings = settings;
        break;
      }
    }
    await rt.accounts.put(a);
  }

  /// 二级密码解锁 / 上锁（**只动会话内存，一条路由都不发**）。返回要弹的提示
  /// （null = 无；如「还没填二级密码」）。
  String? toggleSecondPassword(Account a) {
    final uid = _uidOf(a);
    if (uid == null) return null;
    String? hint;
    if (secondPassword.unlocked(uid)) {
      secondPassword.lock(uid);
    } else if (a.secondPassword.isEmpty) {
      hint = '还没填二级密码';
    } else {
      secondPassword.unlock(uid, a.secondPassword);
    }
    // 会话内存态是**直读**（[secondUnlocked]），改完换新状态对象触发重建。
    state = state.copyWith();
    return hint;
  }

  /// 删除账号（确认框在 UI）。删掉后「当前账号」若指向它（不在列表了），
  /// [effectiveSelection] 会自动回落到列表第一个。
  Future<void> removeAccount(Account a) async {
    await rt.accounts.remove(a.id);
  }

  /// 删除存档（四字确认弹层在 UI，对齐官方 WarnBar）：服务端 `deleteRecord`
  /// → 成功本地清槽并刷新。返回要弹的结果文案。
  Future<String> deleteSlot(Account a, int index) async {
    setBusy(true);
    String snack;
    try {
      // P5：在线就复用长连接；离线则自建临时连接（低频操作不强制上线）。
      await rt.accounts.deleteSlot(
        a,
        index,
        settings: rt.settings,
        reuse: rt.registry.online(a.id),
      );
      snack = '档$index 已删除';
    } on Object catch (e) {
      rt.log.error('login', '${a.label} 删档失败：$e');
      snack = '删除失败：$e';
    } finally {
      if (mounted) setBusy(false);
    }
    return snack;
  }

  /// 创建存档（对齐官方 `CreateRoleMediator`）：选职业对话框在 UI，UI 把选出的
  /// [roleIds] 传进来 → `createRecord {index, isNewPlayer, roleId1[, roleId2]}`
  /// → 本地建槽刷新。返回要弹的结果文案。
  Future<String> createSlot(Account a, int index, List<int> roleIds) async {
    setBusy(true);
    String snack;
    try {
      await rt.accounts.createSlot(
        a,
        index,
        roleIds: roleIds,
        settings: rt.settings,
        reuse: rt.registry.online(a.id),
      );
      snack = '档$index 创建成功：${roleIds.join(' / ')}';
    } on Object catch (e) {
      rt.log.error('login', '${a.label} 建档失败：$e');
      snack = '创建失败：$e';
    } finally {
      if (mounted) setBusy(false);
    }
    return snack;
  }

  /// 进账号页时**只读**查一次各「在线 + 有网页登录态」账号的论坛签到今日状态
  /// （不触发签到、不代替用户动作）。按当日缓存；查不到 / 没签 → 什么都不做。
  /// [accounts] 由页面传入（= `accountsProvider` 的当前快照）。
  Future<void> refreshForumSignins(List<Account> accounts) async {
    final rec = rt.forumSigninRecord;
    if (rec == null) return;
    for (final a in accounts) {
      if (!rt.registry.isOnline(a.id) || a.webCookies.isEmpty) continue;
      await refreshForumSigninRecord(
        record: rec,
        accountId: a.id,
        date: rt.clock.now(),
        webCookies: a.webCookies,
      );
    }
  }
}

/// 账号页控制器 provider。
///
/// **autoDispose 是硬要求**：页面 `State` dispose → 无人监听 → 状态回收
/// （离开账号页再回来，**忙态**清空，与旧 `State.dispose()` 一致）。**选中不在此状态里**
/// —— 它直读全局 `workspace.accountId`（持久），故切页再回来**记住**当前选择（用户要求）。
/// 非 autoDispose 会让忙态**跨页面残留** —— 那是行为改变。
final accountsPageControllerProvider =
    StateNotifierProvider.autoDispose<
      AccountsPageController,
      AccountsPageState
    >((ref) {
      return AccountsPageController(
        rt: ref.read(runtimeProvider),
        workspace: ref.read(workspaceProvider.notifier),
        secondPassword: secondPasswordGate,
      );
    });
