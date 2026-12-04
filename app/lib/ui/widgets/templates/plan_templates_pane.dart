import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../bootstrap.dart';
import '../../../domain/plan.dart';
import '../../../domain/template.dart';
import '../../../services/double11_dog_ops.dart';
import '../../../tasks/task.dart';
import '../../state/templates_page_controller.dart';
import '../../tokens.dart';
import '../adaptive_stack.dart';
import '../daily/content.dart';
import '../daily/plan_dialog.dart';
import '../daily/step_list.dart';
import '../dialogs/confirm_dialogs.dart';
import '../dialogs/param_dialog.dart';
import '../empty_state.dart';
import '../toast.dart';
import '../zm5_icon_button.dart';
import 'template_io.dart';

/// 方案模板页：列表 + 步骤编辑。**模板只编辑，不可执行。**
class PlanTemplatesPane extends ConsumerWidget {
  const PlanTemplatesPane({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final st = ref.watch(templatesPageControllerProvider);
    final ctl = ref.read(templatesPageControllerProvider.notifier);
    final svc = ref.read(templateServiceProvider);
    final templates = svc.planTemplates();
    final selected = st.planId == null
        ? null
        : templates.where((t) => t.id == st.planId).firstOrNull;

    final list = _PlanTemplateList(
      templates: templates,
      selectedId: selected?.id,
      onSelect: ctl.selectPlan,
      onNew: () => _newTemplate(context, ref),
      onImport: () => _import(context, ref),
      onRename: selected == null
          ? null
          : () => _rename(context, ref, selected),
      onExport: selected == null
          ? null
          : () => exportTemplate(
              context,
              svc,
              TemplateDocument.ofPlan(selected),
            ),
      onExportAll: templates.isEmpty
          ? null
          : () => exportTemplates(context, svc, <TemplateDocument>[
              for (final t in templates) TemplateDocument.ofPlan(t),
            ]),
      onDelete: selected == null
          ? null
          : () => _delete(context, ref, selected),
    );

    final detail = selected == null
        ? const EmptyState(
            icon: Icons.dashboard_customize_outlined,
            message: '还没有选中的方案模板。左侧新建（从账号方案保存）或导入一个模板；'
                '模板只编辑、不可执行，应用到方案时是「追加」。',
          )
        : _PlanTemplateDetail(template: selected);

    return AdaptiveStack(list: list, detail: detail);
  }

  Future<void> _newTemplate(BuildContext context, WidgetRef ref) async {
    final account = ref.read(currentAccountProvider);
    final slot = ref.read(currentSlotProvider);
    if (account == null || slot == null || slot.plans.isEmpty) {
      showTopToast(context, '先在账号页选中一个存档的方案，再保存为模板', danger: true);
      return;
    }
    final plan = await showDialog<Plan>(
      context: context,
      builder: (c) => SimpleDialog(
        title: const Text('选择要保存的方案'),
        children: <Widget>[
          for (final p in slot.plans)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(c, p),
              child: Text('${p.name}（${p.steps.length} 个任务）'),
            ),
        ],
      ),
    );
    if (plan == null || !context.mounted) return;
    final name = await showDialog<String>(
      context: context,
      builder: (c) => NewPlanDialog(
        title: '保存为方案模板',
        initial: plan.name,
        okLabel: '保存',
        labelText: '模板名',
        hintText: '例如：日常全流程 / 只刷材料',
      ),
    );
    if (name == null || name.trim().isEmpty || !context.mounted) return;
    await ref
        .read(templatesPageControllerProvider.notifier)
        .savePlanTemplate(name, plan);
    if (!context.mounted) return;
    showTopToast(context, '已保存模板「${name.trim()}」');
  }

  Future<void> _import(BuildContext context, WidgetRef ref) async {
    final svc = ref.read(templateServiceProvider);
    final docs = await importTemplates(context, svc);
    if (docs.isEmpty) return;
    final planDocs = docs.where((d) => d.kind == TemplateKind.plan).toList();
    if (planDocs.isEmpty) {
      if (context.mounted) {
        showTopToast(context, '选的文件里没有方案模板（刷图设置请到另一页导入）',
            danger: true);
      }
      return;
    }
    await ref
        .read(templatesPageControllerProvider.notifier)
        .importDocuments(planDocs);
    if (!context.mounted) return;
    showTopToast(context, '已导入 ${planDocs.length} 个方案模板');
  }

  Future<void> _rename(
    BuildContext context,
    WidgetRef ref,
    PlanTemplate t,
  ) async {
    final name = await showDialog<String>(
      context: context,
      builder: (c) => NewPlanDialog(
        title: '重命名模板',
        initial: t.name,
        okLabel: '保存',
        labelText: '模板名',
      ),
    );
    if (name == null || name.trim().isEmpty || !context.mounted) return;
    await ref
        .read(templatesPageControllerProvider.notifier)
        .renamePlanTemplate(t, name);
  }

  Future<void> _delete(
    BuildContext context,
    WidgetRef ref,
    PlanTemplate t,
  ) async {
    final ok = await confirm(
      context,
      title: '删除模板',
      message: '确定删除方案模板「${t.name}」？删除后不可恢复（账号方案不受影响）。',
      okLabel: '删除',
    );
    if (!ok || !context.mounted) return;
    await ref
        .read(templatesPageControllerProvider.notifier)
        .deletePlanTemplate(t.id);
    if (!context.mounted) return;
    showTopToast(context, '已删除「${t.name}」');
  }
}

class _PlanTemplateList extends StatelessWidget {
  const _PlanTemplateList({
    required this.templates,
    required this.selectedId,
    required this.onSelect,
    required this.onNew,
    required this.onImport,
    required this.onRename,
    required this.onExport,
    required this.onExportAll,
    required this.onDelete,
  });

  final List<PlanTemplate> templates;
  final String? selectedId;
  final ValueChanged<String?> onSelect;
  final VoidCallback onNew;
  final VoidCallback onImport;
  final VoidCallback? onRename;
  final VoidCallback? onExport;
  final VoidCallback? onExportAll;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: EdgeInsets.zero,
      child: Column(
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(Gaps.md, Gaps.sm, Gaps.sm, Gaps.xs),
            child: Row(
              children: <Widget>[
                const Expanded(
                  child: Text(
                    '方案模板',
                    style: TextStyle(
                      fontSize: Zm5Text.body,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                zm5IconButton(
                  key: const Key('template-plan-new'),
                  tooltip: '从方案保存',
                  icon: Icons.add,
                  onPressed: onNew,
                ),
                zm5IconButton(
                  key: const Key('template-plan-import'),
                  tooltip: '导入',
                  icon: Icons.file_open_outlined,
                  onPressed: onImport,
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: templates.isEmpty
                ? const EmptyState(
                    icon: Icons.dashboard_customize_outlined,
                    message: '还没有方案模板。从一个已存档的方案保存成模板，或从文件导入。',
                  )
                : ListView.builder(
                    itemCount: templates.length,
                    itemBuilder: (c, i) {
                      final t = templates[i];
                      final selected = t.id == selectedId;
                      return ListTile(
                        key: Key('template-plan-${t.id}'),
                        dense: true,
                        selected: selected,
                        title: Text(t.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                        subtitle: Text(
                          '${t.steps.length} 个任务',
                          style: const TextStyle(fontSize: Zm5Text.caption),
                        ),
                        onTap: () => onSelect(t.id),
                      );
                    },
                  ),
          ),
          if (templates.isNotEmpty) ...<Widget>[
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: Gaps.sm),
              child: Row(
                children: <Widget>[
                  zm5IconButton(
                    key: const Key('template-plan-rename'),
                    tooltip: '重命名',
                    icon: Zm5Icons.rename,
                    onPressed: onRename,
                  ),
                  zm5IconButton(
                    key: const Key('template-plan-export'),
                    tooltip: '导出选中',
                    icon: Icons.file_download_outlined,
                    onPressed: onExport,
                  ),
                  zm5IconButton(
                    key: const Key('template-plan-export-all'),
                    tooltip: '全部导出',
                    icon: Icons.download_for_offline_outlined,
                    onPressed: onExportAll,
                  ),
                  const Spacer(),
                  zm5IconButton(
                    key: const Key('template-plan-delete'),
                    tooltip: '删除',
                    icon: Icons.delete_outline,
                    onPressed: onDelete,
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _PlanTemplateDetail extends ConsumerWidget {
  const _PlanTemplateDetail({required this.template});

  final PlanTemplate template;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final steps = template.steps;
    return Card(
      margin: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(Gaps.md, Gaps.sm, Gaps.md, Gaps.xs),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    template.name,
                    key: const Key('template-plan-title'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: Zm5Text.body,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                Text(
                  '模板不可执行',
                  style: TextStyle(
                    fontSize: Zm5Text.caption,
                    color: context.zc.muted,
                  ),
                ),
              ],
            ),
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(Gaps.md, 0, Gaps.md, Gaps.sm),
            child: Text(
              '只可编辑；应用到账号方案时会把下面这些任务追加到方案末尾。',
              style: TextStyle(fontSize: Zm5Text.caption),
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: steps.isEmpty
                ? const EmptyState(
                    icon: Icons.playlist_add,
                    message: '模板里没有任务。从账号方案保存时会带上该方案的全部任务。',
                  )
                : ListView.builder(
                    itemCount: steps.length,
                    itemBuilder: (c, i) {
                      final step = steps[i];
                      final info = _infoOf(step.taskType);
                      final title = info?.title ?? step.taskType;
                      return ListTile(
                        key: Key('template-plan-step-$i'),
                        dense: true,
                        leading: Text(
                          '${i + 1}',
                          style: const TextStyle(fontSize: Zm5Text.caption),
                        ),
                        title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
                        subtitle: Text(
                          '${step.params.length} 项参数',
                          style: const TextStyle(fontSize: Zm5Text.caption),
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            zm5IconButton(
                              key: Key('template-plan-step-up-$i'),
                              tooltip: '上移',
                              icon: Icons.arrow_upward,
                              onPressed: i == 0
                                  ? null
                                  : () => ref
                                      .read(
                                        templatesPageControllerProvider
                                            .notifier,
                                      )
                                      .movePlanStep(template, i, i - 1),
                            ),
                            zm5IconButton(
                              key: Key('template-plan-step-down-$i'),
                              tooltip: '下移',
                              icon: Icons.arrow_downward,
                              onPressed: i == steps.length - 1
                                  ? null
                                  : () => ref
                                      .read(
                                        templatesPageControllerProvider
                                            .notifier,
                                      )
                                      .movePlanStep(template, i, i + 1),
                            ),
                            zm5IconButton(
                              key: Key('template-plan-step-delete-$i'),
                              tooltip: '删除任务',
                              icon: Icons.remove_circle_outline,
                              onPressed: () => ref
                                  .read(templatesPageControllerProvider.notifier)
                                  .removePlanStep(template, i),
                            ),
                          ],
                        ),
                        onTap: () => _editStep(context, ref, i, step, info),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Future<void> _editStep(
    BuildContext context,
    WidgetRef ref,
    int index,
    PlanStep step,
    TaskInfo? info,
  ) async {
    if (info == null) {
      showTopToast(context, '这个任务已不存在：${step.taskType}', danger: true);
      return;
    }
    final account = ref.read(currentAccountProvider);
    final slot = ref.read(currentSlotProvider);
    final ctx = buildDailyTaskContext(
      ref,
      slot,
      account: account,
      stepParams: step.params,
    );
    final resolved = resolveTaskInfo(info, ctx);
    if (!taskNeedsConfig(resolved)) {
      showTopToast(context, '这个任务没有可配置项');
      return;
    }
    final result = await showTaskConfigDialog(
      context,
      info: resolved,
      mode: ParamDialogMode.edit,
      current: step.params,
      ctx: ctx,
      subtitle: '模板参数（不影响账号方案，直到应用时）',
      hiddenKeys: step.taskType == 'dungeon_run' ? const <String>{'mid'} : const <String>{},
      // 神汪卡操作面板：点按钮立刻发包（纯运行态，不落配置）。模板页没有账号
      // 就只读预览（按钮全灰）。
      double11DogOps: account == null
          ? null
          : Double11DogOps.online(ref.read(runtimeProvider).registry, account.id),
    );
    if (result == null || !context.mounted) return;
    await ref
        .read(templatesPageControllerProvider.notifier)
        .setPlanStepParams(template, index, result.params);
  }

  TaskInfo? _infoOf(String type) {
    final d = getDailyTaskInfo(type);
    if (d != null) return d.toTaskInfo();
    return buildDailyTask(type)?.info;
  }
}
