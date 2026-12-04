import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../bootstrap.dart';
import '../../../domain/template.dart';
import '../../../services/dungeon_catalog.dart';
import '../../../services/template_catalog.dart';
import '../../../tasks/task.dart';
import '../../state/templates_page_controller.dart';
import '../../theme.dart';
import '../../tokens.dart';
import '../adaptive_stack.dart';
import '../compact_tab_bar.dart';
import '../daily/plan_dialog.dart';
import '../dialogs/confirm_dialogs.dart';
import '../dialogs/param_dialog.dart';
import '../dungeon_editor/editor.dart';
import '../empty_state.dart';
import '../toast.dart';
import '../zm5_button.dart';
import '../zm5_icon_button.dart';
import 'template_io.dart';

/// 刷图设置页（原「默认值模板」）：全局唯一、同时只启用一个；决定刷图项**怎么跑一场**的执行细节。
class DefaultsTemplatesPane extends ConsumerStatefulWidget {
  const DefaultsTemplatesPane({super.key});

  @override
  ConsumerState<DefaultsTemplatesPane> createState() =>
      _DefaultsTemplatesPaneState();
}

class _DefaultsTemplatesPaneState extends ConsumerState<DefaultsTemplatesPane> {
  /// 当前 tab（随选中模板重置为第一个 tab）。
  String _tab = templateCategoryTabs.first.key;

  @override
  Widget build(BuildContext context) {
    final st = ref.watch(templatesPageControllerProvider);
    final ctl = ref.read(templatesPageControllerProvider.notifier);
    final svc = ref.read(templateServiceProvider);
    final templates = svc.defaultsTemplates();
    final activeId = svc.activeDefaultsTemplate.id;
    // 没手动选过 → 默认选中「当前启用」那份，进入页面右侧直接展示详情（用户 2026-11-05），
    // 不再停在引导空状态让用户再点一次。
    final selected =
        templates.where((t) => t.id == st.defaultsId).firstOrNull ??
        templates.where((t) => t.id == activeId).firstOrNull;
    if (selected != null && templateCategoriesOfTab(_tab).isEmpty) {
      _tab = templateCategoryTabs.first.key;
    }

    final list = _DefaultsTemplateList(
      templates: templates,
      selectedId: selected?.id,
      activeId: activeId,
      onSelect: ctl.selectDefaults,
      onCreate: () => _create(context),
      onImport: () => _import(context),
      onRename: selected == null || selected.isBuiltin
          ? null
          : () => _rename(context, selected),
      onExport: selected == null
          ? null
          : () => exportTemplate(
              context,
              svc,
              TemplateDocument.ofDefaults(selected),
            ),
      onExportAll: templates.isEmpty
          ? null
          : () => exportTemplates(context, svc, <TemplateDocument>[
              for (final t in templates) TemplateDocument.ofDefaults(t),
            ]),
      onDelete: selected == null || selected.isBuiltin
          ? null
          : () => _delete(context, selected),
    );

    if (selected == null) {
      return AdaptiveStack(
        list: list,
        detail: const EmptyState(
          icon: Icons.tune,
          message: '刷图设置全局唯一、同时只启用一个。选中或新建一份设置后，'
              '按分类、按关卡编辑「新增任务」时的预填值；已落盘方案不受影响。',
        ),
      );
    }

    final active = selected.id == activeId;
    final detail = Card(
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
                    selected.name,
                    key: const Key('template-defaults-title'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: Zm5Text.body,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                if (selected.isBuiltin) ...<Widget>[
                  _BuiltinBadge(),
                  const SizedBox(width: Gaps.sm),
                ],
                if (active)
                  Text(
                    selected.isBuiltin ? '默认启用' : '启用中',
                    style: TextStyle(
                      fontSize: Zm5Text.caption,
                      color: context.zc.ok,
                    ),
                  ),
                const SizedBox(width: Gaps.sm),
                Zm5Button(
                  key: const Key('template-defaults-toggle'),
                  label: active
                      ? (selected.isBuiltin ? '默认启用' : '停用')
                      : '启用',
                  kind: Zm5ButtonKind.tonal,
                  onPressed: active
                      ? (selected.isBuiltin ? null : ctl.deactivateDefaults)
                      : () => ctl.activateDefaults(selected.id),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Gaps.sm),
            child: CompactTabBar(
              keyPrefix: 'template-defaults-cat',
              items: <CompactTabItem>[
                for (final t in templateCategoryTabs)
                  CompactTabItem(key: t.key, label: t.title),
              ],
              selectedKey: _tab,
              onSelected: (k) => setState(() => _tab = k),
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: _TabDetail(
              key: ValueKey<String>('${selected.id}:$_tab'),
              template: selected,
              tabKey: _tab,
            ),
          ),
        ],
      ),
    );
    return AdaptiveStack(list: list, detail: detail);
  }

  Future<void> _create(BuildContext context) async {
    final name = await showDialog<String>(
      context: context,
      builder: (c) => NewPlanDialog(
        title: '新建刷图设置',
        okLabel: '创建',
        labelText: '模板名',
        hintText: '例如：稳一点 / 快刷',
      ),
    );
    if (name == null || name.trim().isEmpty || !context.mounted) return;
    await ref
        .read(templatesPageControllerProvider.notifier)
        .createDefaultsTemplate(name);
    if (!context.mounted) return;
    setState(() => _tab = templateCategoryTabs.first.key);
    showTopToast(context, '已新建模板「${name.trim()}」');
  }

  Future<void> _import(BuildContext context) async {
    final svc = ref.read(templateServiceProvider);
    final docs = await importTemplates(context, svc);
    if (docs.isEmpty) return;
    final defaultsDocs =
        docs.where((d) => d.kind == TemplateKind.defaults).toList();
    if (defaultsDocs.isEmpty) {
      if (context.mounted) {
        showTopToast(context, '选的文件里没有刷图设置（方案模板请到另一页导入）',
            danger: true);
      }
      return;
    }
    await ref
        .read(templatesPageControllerProvider.notifier)
        .importDocuments(defaultsDocs);
    if (!context.mounted) return;
    showTopToast(context, '已导入 ${defaultsDocs.length} 个刷图设置');
  }

  Future<void> _rename(BuildContext context, DefaultsTemplate t) async {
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
        .renameDefaultsTemplate(t, name);
  }

  Future<void> _delete(BuildContext context, DefaultsTemplate t) async {
    final ok = await confirm(
      context,
      title: '删除模板',
      message: '确定删除刷图设置「${t.name}」？如果它正在启用，删除后会回到内置模板。',
      okLabel: '删除',
    );
    if (!ok || !context.mounted) return;
    await ref
        .read(templatesPageControllerProvider.notifier)
        .deleteDefaultsTemplate(t.id);
    if (!context.mounted) return;
    showTopToast(context, '已删除「${t.name}」');
  }
}

class _DefaultsTemplateList extends StatelessWidget {
  const _DefaultsTemplateList({
    required this.templates,
    required this.selectedId,
    required this.activeId,
    required this.onSelect,
    required this.onCreate,
    required this.onImport,
    required this.onRename,
    required this.onExport,
    required this.onExportAll,
    required this.onDelete,
  });

  final List<DefaultsTemplate> templates;
  final String? selectedId;
  final String? activeId;
  final ValueChanged<String?> onSelect;
  final VoidCallback onCreate;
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
                    '刷图设置',
                    style: TextStyle(
                      fontSize: Zm5Text.body,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                zm5IconButton(
                  key: const Key('template-defaults-new'),
                  tooltip: '新建',
                  icon: Icons.add,
                  onPressed: onCreate,
                ),
                zm5IconButton(
                  key: const Key('template-defaults-import'),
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
                    icon: Icons.tune,
                    message: '还没有刷图设置。新建一份，或从文件导入。',
                  )
                : ListView.builder(
                    itemCount: templates.length,
                    itemBuilder: (c, i) {
                      final t = templates[i];
                      return ListTile(
                        key: Key('template-defaults-${t.id}'),
                        dense: true,
                        selected: t.id == selectedId,
                        leading: t.id == activeId
                            ? Icon(Icons.radio_button_checked, size: 18,
                                color: context.zc.ok)
                            : Icon(Icons.radio_button_unchecked, size: 18,
                                color: context.zc.muted),
                        title: Row(
                          children: <Widget>[
                            Flexible(
                              child: Text(
                                t.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            if (t.isBuiltin) ...<Widget>[
                              const SizedBox(width: Gaps.sm),
                              const _BuiltinBadge(),
                            ],
                          ],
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
                    key: const Key('template-defaults-rename'),
                    tooltip: '重命名',
                    icon: Zm5Icons.rename,
                    onPressed: onRename,
                  ),
                  zm5IconButton(
                    key: const Key('template-defaults-export'),
                    tooltip: '导出选中',
                    icon: Icons.file_download_outlined,
                    onPressed: onExport,
                  ),
                  zm5IconButton(
                    key: const Key('template-defaults-export-all'),
                    tooltip: '全部导出',
                    icon: Icons.download_for_offline_outlined,
                    onPressed: onExportAll,
                  ),
                  const Spacer(),
                  zm5IconButton(
                    key: const Key('template-defaults-delete'),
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

/// 内置模板的小标签。
class _BuiltinBadge extends StatelessWidget {
  const _BuiltinBadge();

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
    decoration: BoxDecoration(
      color: context.zc.muted.withValues(alpha: 0.14),
      borderRadius: BorderRadius.circular(3),
    ),
    child: const Text(
      '内置',
      style: TextStyle(fontSize: Zm5Text.caption),
    ),
  );
}

/// 一个 **tab** 的详情区：默认值按「每张图」各存一份。
///
/// tab 与分类不是一一对应（用户 2026-10-29 拍板）：
/// * 「天树王」tab = 天树王关卡表 **+ 噩梦天树王一行**；
/// * 「其他」tab = 竞技场+斗宠 / 福禄寿 / 镇妖塔 / 藏宝洞 / 灵宠试炼 / 星斗幻境 /
///   爬高 / 活动BOSS，各一行。
///
/// 主分类是刷图类时直接复用刷图编辑器（[DungeonRunEditor]），目录只留本分类的关卡；
/// 行内只有一枚「配置」按钮，点开就是该关的刷图配置弹窗（去掉次数 / 扫荡 / 隐藏关 /
/// 道具使用，其余与刷图一致）。其余分类各是一行「玩法名 + 配置」。
///
/// **内置模板**（稳如老狗 / 快的一批 / 开了）：同样能打开弹窗，但只读
/// （控件置灰、只有「关闭」）。它们是随包发布的只读全量模板，只读不落盘。
class _TabDetail extends ConsumerStatefulWidget {
  const _TabDetail({super.key, required this.template, required this.tabKey});

  final DefaultsTemplate template;
  final String tabKey;

  @override
  ConsumerState<_TabDetail> createState() => _TabDetailState();
}

class _TabDetailState extends ConsumerState<_TabDetail> {
  /// 配置表（模板编辑时没有账号状态，只需要表）。
  Object? Function(String)? get _tables => ref.read(runtimeProvider).gameInfo.table;

  /// 本 tab 的分类（只算一次，避免每次 build 重建对象）。
  late final List<TemplateCategoryView> _cats =
      templateCategoriesOfTab(widget.tabKey);

  /// 主分类：刷图类优先（一个 tab 最多一个），否则第一个。
  late final TemplateCategoryView? _main =
      _cats.where((c) => c.isDungeon).firstOrNull ?? _cats.firstOrNull;

  /// 主分类之外的分类（天树王 tab 的「噩梦天树王」；「其他」tab 的其余 7 个）。
  late final List<TemplateCategoryView> _extras = <TemplateCategoryView>[
    for (final c in _cats)
      if (c.key != _main?.key) c,
  ];

  /// 能挂进关卡表当**任务行**的附带分类（天树王 tab 的噩梦天树王）。
  late final List<DailyTaskInfo> _tierTasks = <DailyTaskInfo>[
    for (final c in _extras) ?templateTaskInfoOf(c.key),
  ];

  /// **本分类**的刷图目录：只建一次（父级因写模板而重建时不重复扫表）。
  late final DungeonCatalog? _catalog = (_main?.isDungeon ?? false)
      ? templateDungeonCatalog(_tables, _main!.key)
      : null;

  bool get _readOnly => widget.template.isBuiltin;

  /// 写回模板里某个分类、某一关的那一档（整体替换）。
  void _save(
    String categoryKey,
    String levelKey,
    Map<String, Object?> values,
  ) {
    ref
        .read(templatesPageControllerProvider.notifier)
        .setDefaultsValues(widget.template, categoryKey, levelKey, values);
  }

  @override
  Widget build(BuildContext context) {
    final main = _main;
    if (main == null) {
      return const EmptyState(
        icon: Icons.tune,
        message: '没有找到这一类的关卡（可能配置表还没加载）。',
      );
    }
    // 「其他」tab：没有关卡表，用**同一套行样式**（表头 + 玩法行 + 图标按钮）列出全部。
    if (!main.isDungeon) return _taskTable(context, _cats);
    final catalog = _catalog;
    if (catalog == null || catalog.tiers.isEmpty) {
      return const EmptyState(
        icon: Icons.tune,
        message: '没有找到这一类的关卡（可能配置表还没加载）。',
      );
    }
    return DungeonRunEditor(
      catalog: catalog,
      submitKinds: const <DungeonEditorSubmit>[DungeonEditorSubmit.configure],
      readOnly: _readOnly,
      // 分类已经选过了，编辑器里不再画第二层档位条（用户 2026-10-29）；
      // 「状态」列（可刷/不可刷）在这里没有意义，一并去掉。
      showTierStrip: false,
      showStatusColumn: false,
      // 附带分类（如天树王 tab 的噩梦天树王）挂成关卡表末尾的任务行，
      // 与日常页同一套渲染 —— 行样式 / 图标按钮因此完全一致。
      tierTasks: _tierTasks,
      onTaskConfigure: (info) {
        final key = templateCategoryOfTaskType(info.type);
        final cat = key == null ? null : templateCategory(key);
        if (cat != null) _configureSingle(cat);
      },
      configFor: (mid) {
        final ctx = templateDefaultsContext(_tables, mid: mid);
        return (
          info: templateParamsInfo(ctx, main.key, '$mid', mid: mid),
          ctx: ctx,
        );
      },
      // 模板就是唯一数据源：内置模板也直接读那份 JSON 里的值（只读展示），
      // 不再按当前任务 schema 现算（用户 2026-10-29 拍板：内置模板离线构建）。
      currentFor: (mid) =>
          templateStoredLevel(widget.template, main.key, '$mid'),
      onSubmit: (values, _) {
        final mid = values['mid'];
        final levelKey = mid == null ? '' : '$mid';
        if (levelKey.isEmpty) return;
        _save(main.key, levelKey, <String, Object?>{...values}..remove('mid'));
      },
    );
  }

  /// 「其它玩法」类的一屏列表：**与关卡表同一套行样式**（表头 `玩法 / 操作`、
  /// 行内一枚图标式「配置」按钮），保持整页视觉一致。
  Widget _taskTable(BuildContext context, List<TemplateCategoryView> cats) {
    final header = TextStyle(
      fontSize: Zm5Text.caption,
      color: context.zc.muted,
      fontWeight: FontWeight.w500,
    );
    return Card(
      margin: EdgeInsets.zero,
      child: ListView(
        padding: EdgeInsets.zero,
        children: <Widget>[
          SizedBox(
            height: Rows.tabRow,
            child: Padding(
              padding: const EdgeInsets.only(left: 10, right: Gaps.xs),
              child: Row(
                children: <Widget>[
                  Expanded(flex: 4, child: Text('玩法', style: header)),
                  SizedBox(
                    width: 26,
                    child: Text('操作', style: header),
                  ),
                ],
              ),
            ),
          ),
          const Divider(height: 1),
          for (final c in cats)
            Padding(
              key: Key('template-defaults-config-${c.key}'),
              padding: const EdgeInsets.fromLTRB(10, 5, 10, 5),
              child: Row(
                children: <Widget>[
                  Expanded(
                    flex: 4,
                    child: Text(
                      c.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: Zm5Text.bodySm,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 26,
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: zm5IconButton(
                        tooltip: '配置',
                        icon: Zm5Icons.settings,
                        onPressed: () => _configureSingle(c),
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

  Future<void> _configureSingle(TemplateCategoryView cat) async {
    final ctx = templateDefaultsContext(_tables);
    final info = templateParamsInfo(ctx, cat.key, templateSingleLevelKey);
    final r = await showDungeonSettingsDialog(
      context,
      info: info,
      mode: ParamDialogMode.add,
      current: templateStoredLevel(
        widget.template,
        cat.key,
        templateSingleLevelKey,
      ),
      ctx: ctx,
      title: '${cat.title} · 配置',
      okLabel: '保存',
      readOnly: _readOnly,
    );
    if (r == null) return;
    _save(cat.key, templateSingleLevelKey, r);
  }
}
