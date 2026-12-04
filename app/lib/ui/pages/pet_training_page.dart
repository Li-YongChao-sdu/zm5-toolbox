import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../bootstrap.dart';
import '../../domain/pet_training.dart';
import '../../services/pet_training/runner.dart';
import '../../tasks/task.dart' show TaskResult;
import '../tokens.dart';
import '../widgets/dialogs.dart';
import '../widgets/empty_state.dart';
import '../widgets/toast.dart';
import '../widgets/zm5_button.dart';
import '../widgets/zm5_dropdown.dart';
import '../widgets/zm5_switch.dart';

class PetTrainingPage extends ConsumerStatefulWidget {
  const PetTrainingPage({super.key});
  @override
  ConsumerState<PetTrainingPage> createState() => _PetTrainingPageState();
}

class _PetTrainingPageState extends ConsumerState<PetTrainingPage> {
  String? _accountId;
  int _slot = 0;
  bool _dual = true, _harvest = false, _buy = false;
  bool _loading = false;
  PetTrainingBatch? _progress, _resume;
  List<PetTrainingBatch> _batches = [];
  final _password = TextEditingController();
  final _fields = <String, TextEditingController>{
    '每批数量': TextEditingController(text: '10'),
    '循环轮数（0 持续）': TextEditingController(text: '1'),
    '最大捕捉次数': TextEditingController(text: '1000'),
    '目标潜能等级': TextEditingController(text: '3'),
    '保留潜能等级': TextEditingController(text: '3'),
    '培养等级上限': TextEditingController(text: '45'),
    '地图（0 自动最新）': TextEditingController(text: '0'),
    '每局秒数': TextEditingController(text: '8'),
    '葫芦补购数量': TextEditingController(text: '100'),
    '补购灵魂总预算': TextEditingController(text: '0'),
  };
  @override
  void dispose() {
    _password.dispose();
    for (final field in _fields.values) {
      field.dispose();
    }
    super.dispose();
  }

  PetTrainingConfig _config() {
    int read(String name) => int.parse(_fields[name]!.text.trim());
    return PetTrainingConfig(
      batchSize: read('每批数量'),
      cycles: read('循环轮数（0 持续）'),
      maxAttempts: read('最大捕捉次数'),
      targetPassive: read('目标潜能等级'),
      retainPassive: read('保留潜能等级'),
      maxLevel: read('培养等级上限'),
      mapId: read('地图（0 自动最新）'),
      secondsPerRound: read('每局秒数'),
      purchaseCount: read('葫芦补购数量'),
      spiritBudget: read('补购灵魂总预算'),
      dual: _dual,
      harvest: _harvest,
      buyGourds: _buy,
    );
  }

  Future<void> _load() async {
    if (_accountId == null || _loading) return;
    setState(() => _loading = true);
    try {
      final batches = await ref
          .read(runtimeProvider)
          .petTrainingStore
          .load(_accountId!, _slot);
      if (!mounted) return;
      setState(() {
        _batches = batches;
        _resume = null;
      });
    } on Object catch (error) {
      if (mounted) showTopToast(context, '批次读取失败：$error', danger: true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _run({bool reconcile = false}) async {
    final accountId = _accountId;
    if (accountId == null) return;
    final runtime = ref.read(runtimeProvider);
    try {
      final config = _config();
      final error = config.validate();
      if (error != null) {
        showTopToast(context, error, danger: true);
        return;
      }
      if (!reconcile &&
          !await confirm(
            context,
            title: '开始本批培养？',
            message:
                '每批 ${config.batchSize} 只，仅处理本批新宠。按潜能标准保留，其余放生。'
                '${config.harvest ? '将消耗去灵花遗忘符合返还条件的潜能。' : ''}'
                '${config.buyGourds ? '允许在总预算 ${config.spiritBudget} 灵魂内补购木灵葫芦。' : ''}',
            okLabel: '开始',
          ))
        return;
      if (!mounted) return;
      final password = _password.text;
      _password.clear();
      final result = await runtime.toolbox.execute<TaskResult>(
        accountId,
        _slot,
        (active) async {
          final runner = PetTrainingRunner(
            ctx: active.task,
            accountId: accountId,
            slot: _slot,
            store: runtime.petTrainingStore,
            bindingMatches: active.bindingMatches,
            changed: (batch) {
              if (mounted) setState(() => _progress = batch);
            },
          );
          return reconcile && _resume != null
              ? runner.reconcile(_resume!)
              : runner.run(config, password: password, resume: _resume);
        },
        params: config.toJson(),
      );
      runtime.log.info('pet-training', result.message);
      if (mounted) {
        showTopToast(context, result.message, danger: !result.ok);
        await _load();
      }
    } on Object catch (error) {
      runtime.log.warn('pet-training', '操作停止：$error');
      if (mounted) showTopToast(context, '操作停止：$error', danger: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final runtime = ref.read(runtimeProvider),
        accounts = ref.watch(accountsProvider);
    if (accounts.isEmpty)
      return const EmptyState(
        message: '先添加账号',
        icon: Icons.person_add_outlined,
      );
    if (!accounts.any((a) => a.id == _accountId))
      _accountId = accounts.first.id;
    return ListenableBuilder(
      listenable: runtime.toolbox,
      builder: (context, _) {
        final busy =
            runtime.toolbox.running ||
            runtime.runs.running ||
            runtime.background.busy;
        return ListView(
          padding: const EdgeInsets.all(Gaps.md),
          children: [
            const Text(
              '刷益灵花',
              style: TextStyle(
                fontSize: Zm5Text.body,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: Gaps.sm),
            AbsorbPointer(
              absorbing: busy,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Wrap(
                    spacing: Gaps.sm,
                    runSpacing: Gaps.sm,
                    children: [
                      Zm5Select<String>(
                        value: _accountId,
                        items: [
                          for (final account in accounts)
                            Zm5Option(account.id, account.label),
                        ],
                        onChanged: (value) => setState(() {
                          _accountId = value;
                          _resume = null;
                          _batches = [];
                        }),
                      ),
                      Zm5Select<int>(
                        value: _slot,
                        items: [
                          for (var i = 0; i < 8; i++) Zm5Option(i, '存档 $i'),
                        ],
                        onChanged: (value) => setState(() {
                          _slot = value;
                          _resume = null;
                          _batches = [];
                        }),
                      ),
                    ],
                  ),
                  const SizedBox(height: Gaps.sm),
                  Wrap(
                    spacing: Gaps.sm,
                    runSpacing: Gaps.sm,
                    children: [
                      for (final field in _fields.entries)
                        if (_buy || !['葫芦补购数量', '补购灵魂总预算'].contains(field.key))
                          SizedBox(
                            width: 200,
                            child: TextField(
                              controller: field.value,
                              keyboardType: TextInputType.number,
                              decoration: InputDecoration(labelText: field.key),
                            ),
                          ),
                    ],
                  ),
                  const SizedBox(height: Gaps.sm),
                  _toggle(
                    '双人档自动双宠出战',
                    _dual,
                    (value) => setState(() => _dual = value),
                  ),
                  _toggle(
                    '遗忘符合条件的潜能取花',
                    _harvest,
                    (value) => setState(() => _harvest = value),
                  ),
                  _toggle(
                    '允许灵魂补购木灵葫芦',
                    _buy,
                    (value) => setState(() => _buy = value),
                  ),
                  TextField(
                    controller: _password,
                    obscureText: true,
                    decoration: const InputDecoration(
                      labelText: '本次二级密码（有则填写）',
                    ),
                  ),
                  const SizedBox(height: Gaps.sm),
                  const Text(
                    '遗忘和放生只处理本批宠物；达到潜能目标、潜能格满或等级上限即结束培养。',
                    style: TextStyle(fontSize: Zm5Text.caption),
                  ),
                ],
              ),
            ),
            const SizedBox(height: Gaps.sm),
            Wrap(
              spacing: Gaps.sm,
              runSpacing: Gaps.sm,
              children: [
                Zm5Button(
                  label: '读取本存档批次',
                  onPressed: busy || _loading ? null : _load,
                ),
                if (runtime.toolbox.running)
                  Zm5Button(
                    label: '停止',
                    kind: Zm5ButtonKind.dangerOutline,
                    onPressed: runtime.toolbox.stop,
                  )
                else
                  Zm5Button(
                    label: _resume == null ? '开始新批次' : '继续所选批次',
                    kind: Zm5ButtonKind.primary,
                    onPressed: busy || _resume?.pending != null ? null : _run,
                  ),
              ],
            ),
            if (_batches.isNotEmpty) ...[
              const SizedBox(height: Gaps.sm),
              AbsorbPointer(
                absorbing: busy,
                child: Zm5Select<String>(
                  value: _resume?.id,
                  items: [
                    for (final batch in _batches)
                      Zm5Option(
                        batch.id,
                        '${batch.id} · ${batch.status} · ${batch.stage}',
                        enabled: batch.status != 'complete',
                      ),
                  ],
                  onChanged: (id) => setState(() {
                    _resume = _batches.firstWhere((b) => b.id == id);
                    _progress = _resume;
                    final cfg = PetTrainingConfig.fromJson(_resume!.config);
                    final values = <String, int>{
                      '每批数量': cfg.batchSize, '循环轮数（0 持续）': cfg.cycles,
                      '最大捕捉次数': cfg.maxAttempts, '目标潜能等级': cfg.targetPassive,
                      '保留潜能等级': cfg.retainPassive, '培养等级上限': cfg.maxLevel,
                      '地图（0 自动最新）': cfg.mapId, '每局秒数': cfg.secondsPerRound,
                      '葫芦补购数量': cfg.purchaseCount, '补购灵魂总预算': cfg.spiritBudget,
                    };
                    values.forEach((key, value) => _fields[key]!.text = '$value');
                    _dual = cfg.dual; _harvest = cfg.harvest; _buy = cfg.buyGourds;
                  }),
                ),
              ),
              if (_resume?.pending != null)
                Zm5Button(
                  label: '核对未确认操作',
                  onPressed: busy ? null : () => _run(reconcile: true),
                ),
            ],
            if (_progress != null) ...[
              const SizedBox(height: Gaps.md),
              SelectableText(
                '批次 ${_progress!.id}\n阶段 ${_progress!.stage} · ${_progress!.status}\n'
                '捕捉 ${_progress!.attempts} 次，本批 ${_progress!.caught.length} 只，培养 ${_progress!.trained.length} 只\n'
                '保留 ${_progress!.retained.length} 只，放生 ${_progress!.released.length} 只，益灵花 ${_progress!.flowers} 朵\n'
                '${_progress!.message}',
                style: const TextStyle(fontSize: Zm5Text.caption),
              ),
            ],
          ],
        );
      },
    );
  }

  Widget _toggle(String label, bool value, ValueChanged<bool> changed) => Row(
    children: [
      Expanded(
        child: Text(label, style: const TextStyle(fontSize: Zm5Text.body)),
      ),
      Zm5Switch(value: value, onChanged: changed),
    ],
  );
}
