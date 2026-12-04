import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../bootstrap.dart';
import '../../domain/account.dart';
import '../../domain/teacher_trial.dart';
import '../../services/teacher_trial/online.dart';
import '../tokens.dart';
import '../widgets/empty_state.dart';
import '../widgets/section_header.dart';
import '../widgets/toast.dart';
import '../widgets/zm5_button.dart';
import '../widgets/zm5_dropdown.dart';

class TeacherTrialPage extends ConsumerStatefulWidget {
  const TeacherTrialPage({super.key});
  @override
  ConsumerState<TeacherTrialPage> createState() => _TeacherTrialPageState();
}

class _TeacherTrialPageState extends ConsumerState<TeacherTrialPage> {
  String? _teacher;
  String? _student;
  int? _teacherSlot;
  int? _studentSlot;
  TeacherTrialReward _reward = TeacherTrialReward.teacher;
  final _times = TextEditingController(text: '1');
  final _interval = TextEditingController(text: '10');

  @override
  void dispose() {
    _times.dispose();
    _interval.dispose();
    super.dispose();
  }

  void _change(TeacherTrialService service, VoidCallback action) {
    service.invalidate();
    setState(action);
  }

  @override
  Widget build(BuildContext context) {
    final runtime = ref.read(runtimeProvider);
    final accounts = ref.watch(accountsProvider);
    ref.watch(mirrorRevisionProvider);
    final service = runtime.teacherTrial;
    if (accounts.length < 2) {
      return const EmptyState(
        message: '请先添加两个不同的账号',
        icon: Icons.people_outline,
      );
    }
    Account resolve(String? id, int fallback) => accounts.firstWhere(
      (a) => a.id == id,
      orElse: () => accounts[fallback],
    );
    final teacher = resolve(_teacher, 0);
    final student = resolve(_student, 1);
    int slotOf(Account a, int? selected) {
      final occupied = a.slots.where((s) => s.status == 1).toList();
      if (occupied.any((s) => s.index == selected)) return selected!;
      return occupied.isEmpty ? 0 : occupied.first.index;
    }

    final teacherSlot = slotOf(teacher, _teacherSlot);
    final studentSlot = slotOf(student, _studentSlot);
    TeacherTrialConfig config() => TeacherTrialConfig(
      teacher: TeacherTrialTarget(teacher.id, teacherSlot),
      student: TeacherTrialTarget(student.id, studentSlot),
      reward: _reward,
      times: int.tryParse(_times.text) ?? 0,
      intervalSeconds: int.tryParse(_interval.text) ?? -1,
    );
    return ListenableBuilder(
      listenable: service,
      builder: (context, _) {
        final preview = service.preview;
        final bad = config().validate();
        Widget side(
          String label,
          Account account,
          int slot,
          bool master,
        ) => Card(
          child: Padding(
            padding: const EdgeInsets.all(Gaps.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                SectionHeader(label),
                const SizedBox(height: Gaps.sm),
                Zm5Select<String>(
                  value: account.id,
                  expand: true,
                  items: [for (final a in accounts) Zm5Option(a.id, a.label)],
                  onChanged: (id) => _change(service, () {
                    if (master) {
                      _teacher = id;
                      _teacherSlot = null;
                    } else {
                      _student = id;
                      _studentSlot = null;
                    }
                  }),
                ),
                const SizedBox(height: Gaps.sm),
                Zm5Select<int>(
                  value:
                      account.slots.any((s) => s.index == slot && s.status == 1)
                      ? slot
                      : null,
                  expand: true,
                  emptyHint: '请先在账号页探测已有存档',
                  items: [
                    for (final s in account.slots.where((s) => s.status == 1))
                      Zm5Option(
                        s.index,
                        '档${s.index} · ${s.roleName.isEmpty ? '已有角色' : s.roleName}',
                      ),
                  ],
                  onChanged: (index) => _change(service, () {
                    if (master)
                      _teacherSlot = index;
                    else
                      _studentSlot = index;
                  }),
                ),
              ],
            ),
          ),
        );
        return SingleChildScrollView(
          padding: const EdgeInsets.all(Gaps.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SectionHeader('师徒试炼'),
              const SizedBox(height: Gaps.sm),
              const Text('需要两个不同账号及对应的师徒关系，按本周剩余次数执行。'),
              const SizedBox(height: Gaps.sm),
              AbsorbPointer(
                absorbing: service.busy,
                child: Opacity(
                  opacity: service.busy ? 0.62 : 1,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      LayoutBuilder(
                        builder: (context, constraints) =>
                            constraints.maxWidth >= 650
                            ? Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(
                                    child: side(
                                      '师尊',
                                      teacher,
                                      teacherSlot,
                                      true,
                                    ),
                                  ),
                                  const SizedBox(width: Gaps.sm),
                                  Expanded(
                                    child: side(
                                      '徒弟',
                                      student,
                                      studentSlot,
                                      false,
                                    ),
                                  ),
                                ],
                              )
                            : Column(
                                children: [
                                  side('师尊', teacher, teacherSlot, true),
                                  side('徒弟', student, studentSlot, false),
                                ],
                              ),
                      ),
                      const SizedBox(height: Gaps.sm),
                      Wrap(
                        spacing: Gaps.md,
                        runSpacing: Gaps.sm,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          const Text('领取奖励'),
                          Zm5Select<TeacherTrialReward>(
                            value: _reward,
                            items: [
                              for (final reward in TeacherTrialReward.values)
                                Zm5Option(reward, reward.label),
                            ],
                            onChanged: (value) =>
                                _change(service, () => _reward = value),
                          ),
                          SizedBox(
                            width: 130,
                            child: TextField(
                              controller: _times,
                              key: const ValueKey('teacher-trial-times'),
                              keyboardType: TextInputType.number,
                              inputFormatters: [
                                FilteringTextInputFormatter.digitsOnly,
                              ],
                              decoration: const InputDecoration(
                                labelText: '本次次数',
                              ),
                              onChanged: (_) => setState(() {}),
                            ),
                          ),
                          SizedBox(
                            width: 150,
                            child: TextField(
                              controller: _interval,
                              key: const ValueKey('teacher-trial-interval'),
                              keyboardType: TextInputType.number,
                              inputFormatters: [
                                FilteringTextInputFormatter.digitsOnly,
                              ],
                              decoration: const InputDecoration(
                                labelText: '建房间隔（秒）',
                              ),
                              onChanged: (_) => setState(() {}),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              if (bad != null) ...[const SizedBox(height: Gaps.sm), Text(bad)],
              if (preview != null) ...[
                const SizedBox(height: Gaps.md),
                const SectionHeader('查询结果'),
                const SizedBox(height: Gaps.sm),
                Text(
                  '师尊：${preview.teacher.name.isEmpty ? teacher.label : preview.teacher.name} · 本周 ${preview.teacher.used}/${TeacherTrialReward.teacher.maximum} · 师尊券 ${preview.teacher.money}',
                ),
                Text(
                  '徒弟：${preview.student.name.isEmpty ? student.label : preview.student.name} · 本周 ${preview.student.used}/${TeacherTrialReward.student.maximum} · 徒弟券 ${preview.student.money}',
                ),
                Text(
                  '关系已核实 · 本次领取${_reward.label}奖励 · 剩余 ${preview.owner.remaining} 次',
                ),
              ],
              if (service.phase.isNotEmpty) ...[
                const SizedBox(height: Gaps.sm),
                Text(service.phase),
              ],
              if (service.message.isNotEmpty) ...[
                const SizedBox(height: Gaps.sm),
                Text(service.message),
              ],
              const SizedBox(height: Gaps.md),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  if (service.running)
                    Zm5Button(
                      label: service.stopping ? '正在停止' : '停止',
                      onPressed: service.stopping ? null : service.stop,
                    )
                  else ...[
                    Zm5Button(
                      label: service.busy ? '正在查询' : '查询双方资料',
                      key: const ValueKey('teacher-trial-query'),
                      onPressed: service.busy || bad != null
                          ? null
                          : () async {
                              await service.query(config());
                              if (context.mounted)
                                showTopToast(context, service.message);
                            },
                    ),
                    const SizedBox(width: Gaps.sm),
                    Zm5Button(
                      label: '确认并开始',
                      kind: Zm5ButtonKind.primary,
                      key: const ValueKey('teacher-trial-start'),
                      onPressed: bad != null || !service.canRun(config())
                          ? null
                          : () async {
                              final result = await service.run(config());
                              if (context.mounted)
                                showTopToast(
                                  context,
                                  result.message,
                                  danger: !result.ok,
                                );
                            },
                    ),
                  ],
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}
