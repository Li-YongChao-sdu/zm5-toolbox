import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../bootstrap.dart';
import '../../core/util.dart';
import '../../domain/account.dart';
import '../../domain/job.dart';
import '../../domain/multiplayer.dart';
import '../nav.dart';
import '../theme.dart';
import '../tokens.dart';
import '../widgets/empty_state.dart';
import '../widgets/toast.dart';
import '../widgets/zm5_button.dart';
import '../widgets/zm5_dropdown.dart';
import '../widgets/zm5_icon_button.dart';
import '../widgets/zm5_switch.dart';

/// 「多人」页：多人方案列表 + 蛮荒配置（三槽位 / 领奖 / 高级）。
///
/// v1：配置全可用，**执行入口关闭**（`kMultiplayerEnabled = false`，等抓包回放验证后打开）。
class MultiplayerPage extends ConsumerStatefulWidget {
  const MultiplayerPage({super.key});

  @override
  ConsumerState<MultiplayerPage> createState() => _MultiplayerPageState();
}

class _MultiplayerPageState extends ConsumerState<MultiplayerPage> {
  String? _jobId;
  String _name = '';
  MultiplayerConfig _cfg = MultiplayerConfig();

  late final TextEditingController _runsCtrl;
  late final TextEditingController _secCtrl;
  late final TextEditingController _nameCtrl;

  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _runsCtrl = TextEditingController();
    _secCtrl = TextEditingController();
    _nameCtrl = TextEditingController();
  }

  @override
  void dispose() {
    _runsCtrl.dispose();
    _secCtrl.dispose();
    _nameCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final rt = ref.read(runtimeProvider);
    final accounts = ref.watch(accountsProvider);
    final jobs = rt.repos.jobs().where((j) => j.kind == JobKind.multiplayer).toList();
    final job = _current(jobs);
    if (job != null && _jobId != job.id) _load(job);

    final wide = MediaQuery.sizeOf(context).width >= 840;
    final list = _JobListPane(
      jobs: jobs,
      selectedId: job?.id,
      onSelect: (j) => setState(() => _load(j)),
      onNew: jobs.isEmpty ? null : () => _newJob(jobs, accounts),
      onNewEmpty: jobs.isEmpty ? () => _newJob(jobs, accounts) : null,
      onDelete: job == null ? null : () => _delete(job),
    );
    final editor = _EditorPane(
      rt: rt,
      job: job,
      accounts: accounts,
      name: _name,
      nameCtrl: _nameCtrl,
      cfg: _cfg,
      runsCtrl: _runsCtrl,
      secCtrl: _secCtrl,
      busy: _busy,
      onName: (v) => setState(() => _name = v),
      onChanged: _touch,
      onSave: job == null ? null : () => _save(job),
      onRun: job == null ? null : () => _run(job),
    );

    return Padding(
      padding: const EdgeInsets.all(Gaps.md),
      child: wide
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                SizedBox(width: 240, child: list),
                const SizedBox(width: Gaps.md),
                Expanded(child: editor),
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                SizedBox(height: 150, child: list),
                const SizedBox(height: Gaps.md),
                Expanded(child: editor),
              ],
            ),
    );
  }

  Job? _current(List<Job> jobs) {
    if (jobs.isEmpty) return null;
    final wanted = _jobId ?? ref.read(multiplayerJobIdProvider);
    for (final j in jobs) {
      if (j.id == wanted) return j;
    }
    return jobs.first;
  }

  void _load(Job job) {
    _jobId = job.id;
    _name = job.name;
    _nameCtrl.text = _name;
    _cfg = (job.multiplayer ?? MultiplayerConfig()).clone();
    _runsCtrl.text = '${_cfg.runs}';
    _secCtrl.text = '${_cfg.secondsPerRun}';
  }

  /// 配置被改动：把输入框的值收进 [_cfg]（不落盘，点保存才写）。
  void _touch() {
    _cfg.runs = int.tryParse(_runsCtrl.text)?.clamp(1, 99) ?? _cfg.runs;
    _cfg.secondsPerRun =
        int.tryParse(_secCtrl.text)?.clamp(1, 600) ?? _cfg.secondsPerRun;
    setState(() {});
  }

  Future<void> _newJob(List<Job> jobs, List<Account> accounts) async {
    final rt = ref.read(runtimeProvider);
    final first = accounts.isEmpty ? '' : accounts.first.id;
    final job = Job(
      id: genId('job'),
      name: '多人方案 ${jobs.length + 1}',
      kind: JobKind.multiplayer,
      multiplayer: MultiplayerConfig(
        slots: <MultiplayerSlot>[
          if (first.isNotEmpty) MultiplayerSlot(accountId: first),
        ],
      ),
    );
    await rt.repos.putJob(job);
    if (!mounted) return;
    setState(() => _load(job));
  }

  Future<void> _delete(Job job) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('删除这份多人方案？'),
        content: Text('「${job.name}」删除后不可恢复。'),
        actions: <Widget>[
          Zm5Button(
            label: '取消',
            kind: Zm5ButtonKind.ghost,
            onPressed: () => Navigator.of(c).pop(false),
          ),
          Zm5Button(
            label: '删除',
            kind: Zm5ButtonKind.danger,
            onPressed: () => Navigator.of(c).pop(true),
          ),
        ],
      ),
    );
    if (ok != true) return;
    final rt = ref.read(runtimeProvider);
    await rt.repos.removeJob(job.id);
    if (!mounted) return;
    setState(() {
      _jobId = null;
      _name = '';
      _cfg = MultiplayerConfig();
    });
  }

  Future<void> _save(Job job) async {
    final rt = ref.read(runtimeProvider);
    job
      ..kind = JobKind.multiplayer
      ..name = _name.trim().isEmpty ? job.name : _name.trim()
      ..multiplayer = _cfg.clone();
    await rt.repos.putJob(job);
    if (!mounted) return;
    setState(() => _load(job));
    showTopToast(context, '已保存');
  }

  Future<void> _run(Job job) async {
    if (!kMultiplayerEnabled) {
      showTopToast(context, '多人暂未开放（等待抓包回放验证）');
      return;
    }
    final bad = _cfg.validate();
    if (bad != null) {
      showTopToast(context, bad);
      return;
    }
    await _save(job);
    if (!mounted) return;
    setState(() => _busy = true);
    final rt = ref.read(runtimeProvider);
    final r = await rt.multiplayer.runJob(job);
    if (!mounted) return;
    setState(() => _busy = false);
    showTopToast(context, r.ok ? r.message : '失败：${r.message}');
  }
}

class _JobListPane extends StatelessWidget {
  const _JobListPane({
    required this.jobs,
    required this.selectedId,
    required this.onSelect,
    required this.onNew,
    required this.onNewEmpty,
    required this.onDelete,
  });

  final List<Job> jobs;
  final String? selectedId;
  final void Function(Job job) onSelect;
  final VoidCallback? onNew;
  final VoidCallback? onNewEmpty;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    if (jobs.isEmpty) {
      return Card(
        child: EmptyState(
          message: '还没有多人方案',
          icon: Icons.groups_outlined,
          action: Zm5Button(
            label: '新建',
            icon: Icons.add,
            kind: Zm5ButtonKind.primary,
            onPressed: onNewEmpty,
          ),
        ),
      );
    }
    final primary = Theme.of(context).colorScheme.primary;
    return Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 4, 6),
            child: Row(
              children: <Widget>[
                const Text(
                  '多人方案',
                  style: TextStyle(
                    fontSize: Zm5Text.body,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const Spacer(),
                zm5IconButton(
                  tooltip: '新建多人方案',
                  icon: Icons.add,
                  size: 18,
                  onPressed: onNew,
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.symmetric(vertical: 4),
              children: <Widget>[
                for (final j in jobs)
                  InkWell(
                    onTap: () => onSelect(j),
                    child: Container(
                      height: 44,
                      padding: const EdgeInsets.only(left: 12, right: 4),
                      color: j.id == selectedId
                          ? primary.withValues(alpha: 0.12)
                          : null,
                      child: Row(
                        children: <Widget>[
                          Icon(
                            Icons.groups,
                            size: 16,
                            color: j.id == selectedId ? primary : context.zc.muted,
                          ),
                          const SizedBox(width: Gaps.sm),
                          Expanded(
                            child: Text(
                              j.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: Zm5Text.body,
                                fontWeight: j.id == selectedId
                                    ? FontWeight.w500
                                    : FontWeight.normal,
                              ),
                            ),
                          ),
                          if (j.id == selectedId)
                            zm5IconButton(
                              tooltip: '删除',
                              icon: Icons.delete_outline,
                              size: 18,
                              color: context.zc.danger,
                              onPressed: onDelete,
                            ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _EditorPane extends StatelessWidget {
  const _EditorPane({
    required this.rt,
    required this.job,
    required this.accounts,
    required this.name,
    required this.nameCtrl,
    required this.cfg,
    required this.runsCtrl,
    required this.secCtrl,
    required this.busy,
    required this.onName,
    required this.onChanged,
    required this.onSave,
    required this.onRun,
  });

  final AppRuntime rt;
  final Job? job;
  final List<Account> accounts;
  final String name;
  final TextEditingController nameCtrl;
  final MultiplayerConfig cfg;
  final TextEditingController runsCtrl;
  final TextEditingController secCtrl;
  final bool busy;
  final ValueChanged<String> onName;
  final VoidCallback onChanged;
  final VoidCallback? onSave;
  final VoidCallback? onRun;

  @override
  Widget build(BuildContext context) {
    if (job == null) {
      return Card(
        child: EmptyState(
          message: '新建一份多人方案开始配置',
          icon: Icons.groups_outlined,
        ),
      );
    }
    final minPower = rt.multiplayer.levelMinPower(cfg.dungeonId);
    return Card(
      child: ListView(
        padding: const EdgeInsets.all(Gaps.md),
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: TextField(
                  controller: nameCtrl,
                  onChanged: onName,
                  decoration: const InputDecoration(
                    labelText: '方案名',
                    isDense: true,
                  ),
                ),
              ),
              const SizedBox(width: Gaps.md),
              _tag(context, '多人'),
              const SizedBox(width: Gaps.xs),
              _tag(context, cfg.mode.label),
            ],
          ),
          const SizedBox(height: Gaps.md),
          _section('关卡'),
          Row(
            children: <Widget>[
              SizedBox(
                width: 260,
                child: Zm5SelectFormField<int>(
                  // key 让换方案 / 换关时重建触发框（与旧 DropdownButtonFormField 同口径）。
                  key: ValueKey<String>('lvl-${job!.id}-${cfg.dungeonId}'),
                  value: cfg.dungeonId,
                  items: <Zm5Option<int>>[
                    for (final id in cfg.mode.dungeonIds)
                      Zm5Option<int>(
                        id,
                        '${rt.multiplayer.levelName(id)}'
                        '${rt.multiplayer.levelMinPower(id) == null ? '' : '（需 ${_w(rt.multiplayer.levelMinPower(id)!)}）'}',
                      ),
                  ],
                  onChanged: (v) {
                    cfg.dungeonId = v;
                    onChanged();
                  },
                ),
              ),
              const SizedBox(width: Gaps.md),
              if (minPower != null)
                Text(
                  '最低战力 ${_w(minPower)}',
                  style: TextStyle(fontSize: Zm5Text.bodySm, color: context.zc.muted),
                ),
            ],
          ),
          const SizedBox(height: Gaps.md),
          _section('队伍槽位'),
          for (var i = 0; i < 3; i++) _slotRow(context, i),
          if (cfg.slots.length < 3)
            Align(
              alignment: Alignment.centerLeft,
              child: Zm5Button(
                label: '添加槽位',
                icon: Icons.add,
                kind: Zm5ButtonKind.ghost,
                onPressed: () {
                  cfg.slots.add(MultiplayerSlot(accountId: ''));
                  onChanged();
                },
              ),
            ),
          const SizedBox(height: Gaps.sm),
          _section('设置'),
          Zm5SwitchTile(
            title: const Text('是否领奖', style: TextStyle(fontSize: Zm5Text.body)),
            subtitle: const Text(
              '关闭后只打不领，也不消耗奖励次数',
              style: TextStyle(fontSize: Zm5Text.caption),
            ),
            value: cfg.claimReward,
            onChanged: (v) {
              cfg.claimReward = v;
              onChanged();
            },
          ),
          if (cfg.slots.length == 1)
            Zm5SwitchTile(
              title: Row(
                children: <Widget>[
                  const Text('是否领取多人奖励', style: TextStyle(fontSize: Zm5Text.body)),
                  const SizedBox(width: Gaps.xs),
                  Tooltip(
                    message: kSoloMultiRewardWarning,
                    child: Icon(
                      Icons.help_outline,
                      size: 16,
                      color: context.zc.muted,
                    ),
                  ),
                ],
              ),
              subtitle: const Text(
                '单人按多人版奖励结算',
                style: TextStyle(fontSize: Zm5Text.caption),
              ),
              value: cfg.soloMultiReward,
              onChanged: (v) {
                cfg.soloMultiReward = v;
                onChanged();
              },
            ),
          const SizedBox(height: Gaps.sm),
          _section('高级'),
          Row(
            children: <Widget>[
              SizedBox(
                width: 120,
                child: TextField(
                  controller: runsCtrl,
                  keyboardType: TextInputType.number,
                  inputFormatters: <TextInputFormatter>[
                    FilteringTextInputFormatter.digitsOnly,
                  ],
                  onChanged: (_) => onChanged(),
                  decoration: const InputDecoration(
                    // 范围写进 label：`_touch` 会把超范围的值夹回，
                    // 不标范围用户只会看到"填了没生效"。文案与其它任务统一为「次数」。
                    labelText: '次数（1~99）',
                    isDense: true,
                  ),
                ),
              ),
              const SizedBox(width: Gaps.md),
              SizedBox(
                width: 140,
                child: TextField(
                  controller: secCtrl,
                  keyboardType: TextInputType.number,
                  inputFormatters: <TextInputFormatter>[
                    FilteringTextInputFormatter.digitsOnly,
                  ],
                  onChanged: (_) => onChanged(),
                  decoration: const InputDecoration(
                    labelText: '每局时长（秒，1~600）',
                    isDense: true,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: Gaps.lg),
          // 执行 / 停止在同一格：跑起来后换成「停止」，phase 也随执行刷新
          // （只看一次 `busy` 快照的话，进度文案会一直停在“进入副本”）。
          ListenableBuilder(
            listenable: rt.multiplayer,
            builder: (context, _) {
              final running = rt.multiplayer.running;
              return Row(
                children: <Widget>[
                  Zm5Button(
                    label: '保存',
                    icon: Icons.save_outlined,
                    kind: Zm5ButtonKind.primary,
                    onPressed: (busy || running) ? null : onSave,
                  ),
                  const SizedBox(width: Gaps.md),
                  if (running)
                    Zm5Button(
                      label: '停止',
                      icon: Icons.stop,
                      kind: Zm5ButtonKind.tonal,
                      onPressed: rt.multiplayer.stop,
                    )
                  else
                    Tooltip(
                      message: kMultiplayerEnabled
                          ? '执行这份多人方案'
                          : '多人暂未开放（等待抓包回放验证）',
                      child: Zm5Button(
                        label: kMultiplayerEnabled ? '执行' : '暂未开放',
                        icon: Icons.play_arrow,
                        kind: Zm5ButtonKind.tonal,
                        onPressed: (busy || !kMultiplayerEnabled) ? null : onRun,
                      ),
                    ),
                  const Spacer(),
                  if (running)
                    Text(
                      rt.multiplayer.phase,
                      style: TextStyle(
                        fontSize: Zm5Text.bodySm,
                        color: context.zc.info,
                      ),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _slotRow(BuildContext context, int index) {
    if (index >= cfg.slots.length) return const SizedBox.shrink();
    final slot = cfg.slots[index];
    Account? account;
    for (final a in accounts) {
      if (a.id == slot.accountId) account = a;
    }
    final slots = account == null || account.slots.isEmpty
        ? const <int>[0]
        : <int>[for (final s in account.slots) s.index];
    final currentSlot = slots.contains(slot.slot) ? slot.slot : slots.first;
    return Padding(
      padding: const EdgeInsets.only(bottom: Gaps.sm),
      child: Row(
        children: <Widget>[
          SizedBox(
            width: 28,
            child: Text(
              '${index + 1}',
              style: TextStyle(
                fontSize: Zm5Text.body,
                fontWeight: FontWeight.w500,
                color: context.zc.muted,
              ),
            ),
          ),
          Expanded(
            child: Zm5SelectFormField<String>(
              key: ValueKey<String>('acc-${job!.id}-$index-${slot.accountId}'),
              value: account?.id,
              labelText: '账号',
              items: <Zm5Option<String>>[
                for (final a in accounts)
                  Zm5Option<String>(
                    a.id,
                    '${a.label}${rt.registry.isOnline(a.id) ? '' : '（未登录）'}',
                  ),
              ],
              onChanged: (v) {
                slot.accountId = v;
                slot.slot = 0;
                onChanged();
              },
            ),
          ),
          const SizedBox(width: Gaps.md),
          SizedBox(
            width: 110,
            child: Zm5SelectFormField<int>(
              key: ValueKey<String>('slot-${job!.id}-$index-${slot.slot}'),
              value: currentSlot,
              labelText: '存档',
              items: <Zm5Option<int>>[
                for (final s in slots)
                  Zm5Option<int>(s, '档${s + 1}'),
              ],
              onChanged: (v) {
                slot.slot = v;
                onChanged();
              },
            ),
          ),
          zm5IconButton(
            tooltip: '移除槽位',
            icon: Icons.remove_circle_outline,
            size: 18,
            onPressed: index == 0
                ? null
                : () {
                    cfg.slots.removeAt(index);
                    onChanged();
                  },
          ),
        ],
      ),
    );
  }

  Widget _section(String text) => Padding(
        padding: const EdgeInsets.only(bottom: Gaps.sm),
        child: Text(
          text,
          style: const TextStyle(fontSize: Zm5Text.body, fontWeight: FontWeight.w500),
        ),
      );

  Widget _tag(BuildContext context, String text) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(
          color: context.zc.muted.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(Radii.chip),
        ),
        child: Text(text, style: const TextStyle(fontSize: Zm5Text.captionSm)),
      );
}

/// 战力按“万”显示（与日常文案统一：`需 75w`）。
String _w(int v) {
  if (v >= 10000) {
    final w = v / 10000.0;
    return '${w.toStringAsFixed(w >= 100 ? 0 : 1)}w';
  }
  return '$v';
}
