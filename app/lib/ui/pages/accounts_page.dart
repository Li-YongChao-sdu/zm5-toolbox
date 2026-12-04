import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../bootstrap.dart';
import '../../domain/account.dart';
import '../../services/careers_catalog.dart';
import '../state/accounts_page_controller.dart';
import '../theme.dart';
import '../widgets/account_editor.dart';
import '../widgets/accounts/account_info_tab.dart';
import '../widgets/accounts/account_row.dart';
import '../widgets/accounts/confirm_delete_dialog.dart';
import '../widgets/accounts/slots_tab.dart';
import '../widgets/adaptive_split.dart';
import '../widgets/dialogs.dart';
import '../widgets/empty_state.dart';
import '../widgets/exit_dialogs.dart';
import '../widgets/toast.dart';
import '../widgets/zm5_button.dart';
import '../widgets/zm5_icon_button.dart';
import '../widgets/zm5_switch.dart';
import '../window_size.dart';
import '../workspace_actions.dart';

/// 账号页：左 = 账号列表（含登录态徽章）+ 添加，右 = 顶部账号操作
/// + 详情两 Tab（账号信息 / 存档槽含选中槽资产区）。
/// 执行记录仍落盘（runs），不再单独展示。
///
/// 本文件是**页面壳**：列表行 / 信息 Tab / 存档 Tab / 删除确认弹层拆到
/// `widgets/accounts/` 子目录。
///
/// **数据 + 编排**（选中账号 / 忙态 / 登录退出 / 进档 · 建档 · 删档 · 设默认 /
/// 二级密码解锁上锁 / 论坛签到只读刷新）都在
/// [AccountsPageController]（`state/accounts_page_controller.dart`）里；widget 只
/// `ref.watch` 它自动重建。**需要 `context` 的弹框与轻提示留在本类**（UI 弹框拿
/// 结果，控制器改状态 / 跑动作）。仅剩的 `setState` 都是**纯界面态**（`_narrowDetail`
/// 布局开关 + `TabController` 监听）。
class AccountsPage extends ConsumerStatefulWidget {
  const AccountsPage({super.key});

  @override
  ConsumerState<AccountsPage> createState() => _AccountsPageState();
}

class _AccountsPageState extends ConsumerState<AccountsPage>
    with SingleTickerProviderStateMixin {
  /// 窄屏（<840dp）下是否已点进详情。宽屏时忽略，两栏始终并排。**纯界面态**。
  bool _narrowDetail = false;

  late final TabController _tab =
      TabController(length: 2, vsync: this)..addListener(() => setState(() {}));

  /// 控制器（改数据 / 跑动作都经它）。`ref.read` 取 notifier：值稳定，build 内外都能用。
  AccountsPageController get _c =>
      ref.read(accountsPageControllerProvider.notifier);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // 进账号页时**只读**刷一次论坛签到当日记录（fire-and-forget）。
      unawaited(_c.refreshForumSignins(ref.read(accountsProvider)));
    });
  }

  @override
  void dispose() {
    _tab.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // 订阅控制器：忙态一变就自动重建本页（等价原 `setState` 的整页重建）。
    ref.watch(accountsPageControllerProvider);
    // 选中账号 = 全局「当前账号」（`workspace.accountId`，持久）：它一变面板要跟着换，
    // 故这里订阅它 —— 否则点「登录」/ 切账号改了工作区、页面不会重建。
    ref.watch(workspaceProvider.select((w) => w.accountId));
    final accounts = ref.watch(accountsProvider);
    final sel = _c.effectiveSelection(accounts);

    // Material 3 list-detail：宽屏 320px 列表 + 右栏详情；窄屏（<840dp）
    // 一次只显示一个，点账号进详情、返回回列表 —— 见 widgets/adaptive_split.dart。
    return AdaptiveSplit(
      list: _leftPane(accounts, sel),
      detail: sel == null
          ? const Card(
              child: EmptyState(
                message: '还没有账号',
                icon: Icons.people_outline,
              ),
            )
          : _detailPane(sel),
      showDetail: _narrowDetail && sel != null,
      onBack: () => setState(() => _narrowDetail = false),
      detailTitle: sel?.label ?? '',
    );
  }

  // ------------------------------------------------------------------
  // 左：筛选 + 列表 + 添加
  // ------------------------------------------------------------------

  Widget _leftPane(List<Account> accounts, Account? sel) {
    return Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 4, 6),
            child: Row(
              children: [
                Text('账号列表',
                    style: const TextStyle(
                        fontSize: Zm5Text.body,
                        fontWeight: FontWeight.w500)),
                const SizedBox(width: Gaps.xs),
                zm5IconButton(
                  key: const ValueKey<String>('accounts-add'),
                  tooltip: '添加账号',
                  icon: Icons.add,
                  size: 18,
                  onPressed: () => _edit(null),
                ),
                const Spacer(),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: accounts.isEmpty
                ? const EmptyState(
                    message: '还没有账号',
                    icon: Icons.inbox_outlined,
                  )
                : _listPane(accounts, sel),
          ),
        ],
      ),
    );
  }

  Widget _listPane(List<Account> accounts, Account? sel) {
    final busy = ref.watch(accountsPageControllerProvider).busy;
    // 执行中锁定（直接执行 / 账号方案执行跑起来时禁切账号）：执行态挂在
    // `runs.trace`（ChangeNotifier）上，用它包一层才有响应式刷新 ——
    // 点开日常页跑一个方案，回到账号页这两处要立刻锁上 / 解锁。
    final runs = ref.read(runtimeProvider).runs;
    return ListenableBuilder(
      listenable: runs.trace,
      builder: (context, _) {
        final locked = runs.control.locksWorkspace;
        return ListView(
        padding: const EdgeInsets.symmetric(vertical: 4),
        children: [
          for (final a in accounts)
            AccountRow(
              account: a,
              selected: a.id == sel?.id,
              online: _c.onlineOf(a),
              hasSecondPassword: _c.hasSecondPassword(a),
              secondUnlocked: _c.secondUnlocked(a),
              busy: busy,
              locked: locked,
              // 窄屏：点一下既选中、又进详情（list-detail 的标准手势）；
              // 宽屏：只选中，两栏并排所以不需要「进入」这一步。
              onTap: () {
                _c.select(a.id);
                setState(() => _narrowDetail = true);
              },
              onLogin: () => _login(a),
              onLogout: () => _logout(a),
              onEdit: () => _edit(a),
              onRemove: () => _remove(a),
              onToggleSecondPassword: () => _toggleSecondPassword(a),
            ),
        ],
      );
      },
    );
  }

  // ------------------------------------------------------------------
  // 右：详情
  // ------------------------------------------------------------------

  Widget _detailPane(Account a) {
    final busy = ref.watch(accountsPageControllerProvider).busy;
    // 执行中锁定（同 `_listPane`）：直接执行 / 账号方案执行跑起来时禁切存档。
    final runs = ref.read(runtimeProvider).runs;
    return ListenableBuilder(
      listenable: runs.trace,
      builder: (context, _) {
        final locked = runs.control.locksWorkspace;
        return Card(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // 掉线后凭据还在、连接没了：下面的存档列表是上次登录的结果，
            // 说明清楚，免得用户以为存档丢了（用户反馈）。
            // 只对「凭据有效但不在线」显示；从未登录过的新账号没有旧存档可言。
            if (!_c.onlineOf(a) && a.loginState == LoginState.ok)
              const _OfflineBanner(),
            Material(
              color: Theme.of(context).colorScheme.surface,
              child: TabBar(
                controller: _tab,
                tabs: const [
                  Tab(height: Rows.tab, text: '存档'),
                  Tab(height: Rows.tab, text: '账号信息'),
                ],
              ),
            ),
            Expanded(
              child: TabBarView(
                controller: _tab,
                children: [
                  SlotsTab(
                    account: a,
                    busy: busy,
                    locked: locked,
                    onEnterSlot: (i) => unawaited(_enterSlot(a, i)),
                    onToggleDefault: (i) => _toggleDefaultSlot(a, i),
                    onDeleteSlot: (i) => unawaited(_deleteSlotFlow(a, i)),
                    onCreateSlot: (i) => unawaited(_createSlotFlow(a, i)),
                    onSaveSlotSettings: (i, s) => unawaited(
                      _c.saveSlotSettings(a, i, s),
                    ),
                  ),
                  AccountInfoTab(
                    account: a,
                    hasSecondPassword: _c.hasSecondPassword(a),
                    secondUnlocked: _c.secondUnlocked(a),
                  ),
                ],
              ),
            ),
          ],
        ),
        );
      },
    );
  }

  // ------------------------------------------------------------------
  // 动作
  // ------------------------------------------------------------------

  Future<void> _edit(Account? existing) async {
    await showAccountEditor(context, ref, existing: existing);
  }

  Future<void> _remove(Account a) async {
    final ok = await confirm(
      context,
      title: '删除「${a.label}」？',
      message: '删除本地账号记录、存档槽与日常清单，不影响游戏账号。',
      okLabel: '删除',
    );
    if (!ok || !mounted) return;
    await _c.removeAccount(a);
  }

  /// 「登录」（P5）：**不弹选择存档** —— 若设了默认存档就自动进入，否则提示去
  /// 「存档」Tab 点一个档进入。登录本身要弹失败对话框 / 轻提示（需 `context`），
  /// 故留在 UI；控制器只管忙碌标志与前置换行。
  Future<void> _login(Account a) async {
    if (_c.busy) return;
    final err = _c.credentialsError(a);
    if (err != null) {
      _snack(err);
      return;
    }
    _c.setBusy(true);
    try {
      final ok = await loginAccount(context, ref, a);
      if (!ok || !mounted) return;
      // 登录成功 → 自动跳到「存档」Tab：窄屏顺带进入详情（列表 → 详情），
      // 宽屏只把右栏切回「存档」（用户 2026-10-19 要求）。
      _tab.animateTo(0);
      if (!_narrowDetail) setState(() => _narrowDetail = true);
    } finally {
      if (mounted) _c.setBusy(false);
    }
  }

  /// 二级密码解锁 / 上锁（只动会话内存）—— 动作在控制器，这里只弹结果提示。
  void _toggleSecondPassword(Account a) {
    final msg = _c.toggleSecondPassword(a);
    if (msg != null) _snack(msg);
  }

  /// **进入档**（官方选档进入）：动作在控制器，这里只弹前置提示（如「还没登录」）。
  ///
  /// 切档前先看**当前所在档**是否挂有后台任务 —— 切走后这些任务会暂停（后台只在
  /// 对应存档激活时执行），故先提示用户确认，避免误把任务停掉。
  Future<void> _enterSlot(Account a, int index) async {
    if (ref.read(runtimeProvider).toolboxBusy) {
      _snack('工具任务执行中，请先停止任务再切换存档');
      return;
    }
    final curSlot = ref.read(currentSlotProvider);
    final curAccount = ref.read(workspaceProvider).accountId;
    // 只有「从当前档切到别的档」（同账号、确实换了档）才提示。
    if (curAccount == a.id && curSlot != null && curSlot.index != index) {
      final tasks = ref
          .read(runtimeProvider)
          .background
          .backgroundTasksForSlot(a.id, curSlot.index);
      if (tasks.isNotEmpty && mounted) {
        final ok = await confirmLeaveSlot(
          context,
          slot: curSlot.index,
          tasks: tasks,
        );
        if (!ok || !mounted) return;
      }
    }
    final msg = await _c.enterSlot(a, index);
    if (msg != null) _snack(msg);
  }

  /// 退出登录：先查「这个账号还有没有没做完的」；有就提示，用户确认才退出。
  Future<void> _logout(Account a) async {
    final ok = await confirmLogout(context, ref.read(runtimeProvider), a);
    if (!ok || !mounted) return;
    await _c.logout(a);
  }

  /// 切换「默认存档」（再点一次取消）。
  Future<void> _toggleDefaultSlot(Account a, int index) =>
      _c.toggleDefaultSlot(a, index);

  /// 删除存档（对齐官方 WarnBar）：四字输入门控（弹层在 UI）→ 控制器发
  /// `deleteRecord` → 弹结果。
  Future<void> _deleteSlotFlow(Account a, int index) async {
    // 弹层自己持有并释放输入框控制器（`ConfirmDeleteDialog`）——
    // 不能在 `showDialog` 返回后立刻 dispose（弹层退场动画还在跑，会炸）。
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => const ConfirmDeleteDialog(),
    );
    if (ok != true || !mounted) return;

    final msg = await _c.deleteSlot(a, index);
    if (!mounted) return;
    _snack(msg);
  }

  /// 创建存档（对齐官方 `CreateRoleMediator`）：选职业（弹框在 UI）→ 控制器
  /// `createRecord` → 弹结果。
  Future<void> _createSlotFlow(Account a, int index) async {
    final err = _c.credentialsError(a);
    if (err != null) {
      _snack(err);
      return;
    }
    final careers = await CareersCatalog.load();
    if (!mounted) return;
    if (careers.careers.isEmpty) {
      _snack('职业表未加载（assets/props/careers.json）');
      return;
    }
    final roleIds = await _pickCareerRoles(careers);
    if (roleIds == null || !mounted) return;

    final msg = await _c.createSlot(a, index, roleIds);
    if (!mounted) return;
    _snack(msg);
  }

  /// 选职业对话框（对齐官方 `CreateRoleMediator`）：选 1 个职业创建；打开
  /// 「双角色」再选 1 个副角色。确认返回 roleIds（取消返回 null）。**纯界面**（需 `context`）。
  Future<List<int>?> _pickCareerRoles(CareersCatalog careers) async {
    Career? primary;
    Career? secondary;
    var dual = false;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(builder: (c, setD) {
        Widget chips(Career? sel, void Function(Career) onPick) => Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                for (final cr in careers.careers)
                  ChoiceChip(
                    label: Text(cr.name),
                    selected: sel?.roleId == cr.roleId,
                    onSelected: (_) => setD(() => onPick(cr)),
                  ),
              ],
            );
        final canOk = primary != null && (!dual || secondary != null);
        return AlertDialog(
          title: const Text('创建存档'),
          // 窄屏：职业 chips + 双角色会超出可用高度，标题和内容整体可滚。
          scrollable: MediaQuery.sizeOf(context).width < kCompactMaxWidth,
          content: SizedBox(
            width: Density.dialogContentMaxWidth,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  '选 1 个职业创建；打开「双角色」再选 1 个副角色',
                  style: TextStyle(fontSize: Zm5Text.bodySm, color: context.zc.muted),
                ),
                const SizedBox(height: Gaps.sm),
                chips(primary, (cr) => primary = cr),
                const SizedBox(height: Gaps.sm),
                Row(
                  children: [
                    Zm5Switch(
                      value: dual,
                      onChanged: (v) => setD(() {
                        dual = v;
                        if (!v) secondary = null;
                      }),
                    ),
                    const SizedBox(width: Gaps.xs),
                    const Text('双角色', style: TextStyle(fontSize: Zm5Text.body)),
                  ],
                ),
                if (dual) chips(secondary, (cr) => secondary = cr),
              ],
            ),
          ),
          actions: [
            Zm5Button(
              label: '取消',
              kind: Zm5ButtonKind.ghost,
              onPressed: () => Navigator.pop(c, false),
            ),
            Zm5Button(
              label: '创建',
              kind: Zm5ButtonKind.primary,
              onPressed: canOk ? () => Navigator.pop(c, true) : null,
            ),
          ],
        );
      }),
    );
    if (ok != true) return null;
    return [
      primary!.roleId,
      if (dual && secondary != null) secondary!.roleId,
    ];
  }

  // ------------------------------------------------------------------

  void _snack(String m) {
    if (!mounted) return;
    showTopToast(context, m);
  }
}

/// 详情页顶部的离线提示（掉线但凭据仍有效时）。
class _OfflineBanner extends StatelessWidget {
  const _OfflineBanner();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      color: context.zc.warn.withValues(alpha: 0.12),
      child: Row(
        children: [
          Icon(Icons.cloud_off, size: 14, color: context.zc.warn),
          const SizedBox(width: Gaps.xs),
          Expanded(
            child: Text(
              '当前离线 · 存档要重新登录后才能读取（下面是上次登录的结果）',
              style: TextStyle(
                fontSize: Zm5Text.captionSm,
                color: context.zc.warn,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
