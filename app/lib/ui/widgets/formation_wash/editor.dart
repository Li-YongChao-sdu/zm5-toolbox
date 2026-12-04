import 'package:flutter/material.dart';

import '../../../domain/formation_flag.dart';
import '../../../domain/wash.dart';
import '../../../tasks/task.dart';
import '../../theme.dart';
import '../../tokens.dart';
import '../compact_tab_bar.dart';
import '../empty_state.dart';
import '../wash/attr_preview.dart';
import '../wash_editor_shell.dart';
import '../zm5_button.dart';
import '../zm5_icon_button.dart';
import 'rule_dialog.dart';

/// 阵法洗练的专用配置正文（`TaskParamKind.custom` + `editor: 'formationWash'`）。
///
/// 用户口径：
/// * 只列**已装备**的阵法旗（`info.formation`；背包里的不展示、不自动装备）；
/// * 左栏两个大 tab：普通精魄 / 阵眼；每个 tab 内按阵盘分组；
/// * 只用免费次数，不做魄心 / 点券档；
/// * 保留条件只做「全部满足」；洗出一条目标就自动锁住，再洗其余词条；
/// * 不设每件洗练上限 —— 免费次数本身是有限额度。
class FormationWashEditor extends StatefulWidget {
  const FormationWashEditor({
    super.key,
    required this.ctx,
    required this.config,
    required this.onChanged,
  });

  final DailyContext ctx;
  final Map<String, Object?> config;
  final ValueChanged<Map<String, Object?>> onChanged;

  @override
  State<FormationWashEditor> createState() => _FormationWashEditorState();
}

class _FormationWashEditorState extends State<FormationWashEditor> {
  late WashConfig _config;
  Map<String, Object?>? _lastSent;

  /// 左栏当前选中的**阵法**（`OwnedFormationFlag.formationKey`）；null = 还没选。
  String? _formationKey;

  @override
  void initState() {
    super.initState();
    _config = WashConfig.fromJson(widget.config);
  }

  @override
  void didUpdateWidget(covariant FormationWashEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    // 自己 emit 出去的 Map 不再回灌（否则会重置本地草稿）。
    if (!identical(widget.config, _lastSent)) {
      _config = WashConfig.fromJson(widget.config);
    }
  }

  ({List<OwnedFormationFlag> flags, bool known}) get _state =>
      formationFlagsOf(
        widget.ctx.rawInfo,
        table: widget.ctx.tables?.call('FormationFlag'),
      );

  List<OwnedFormationFlag> get _flags => _state.flags;
  Map<String, OwnedFormationFlag> get _byId => <String, OwnedFormationFlag>{
    for (final f in _flags) f.entityId: f,
  };
  Object? get _flagTable => widget.ctx.tables?.call('FormationFlag');
  Object? get _qualityTable => widget.ctx.tables?.call('QualityColor');
  Object? get _vipTable => widget.ctx.tables?.call('VIP');

  ({WashFreeStatus normal, WashFreeStatus yan}) get _free =>
      formationFreeStatusOf(
        vipLevel: widget.ctx.vipLevel,
        everyDay: widget.ctx.everyDay,
        vipTable: _vipTable,
      );

  Map<Object?, Object?>? _rowOf(OwnedFormationFlag f) =>
      formationFlagRowOf(_flagTable, f.id);

  bool _canWash(OwnedFormationFlag f) => formationCanWash(_rowOf(f));

  /// 左栏的**阵法分组**：同一阵盘的 6 件阵旗（4 件普通精魄 + 阴 / 阳阵眼）
  /// 归为一组，顺序沿用存档顺序（用户 2026-10-22：按阵法分类，不按普通 / 阵眼分）。
  ///
  /// 同名阵法（两个阵盘恰好同名）时，标签补上阵盘序号以免两处一模一样。
  List<({String key, String label, List<OwnedFormationFlag> flags})>
  get _formations {
    final groups = <String, ({String label, String disk, List<OwnedFormationFlag> flags})>{};
    for (final f in _flags) {
      final current = groups[f.formationKey];
      if (current != null) {
        current.flags.add(f);
      } else {
        groups[f.formationKey] = (
          label: f.formationLabel,
          disk: f.formationKey.replaceFirst('g', ''),
          flags: <OwnedFormationFlag>[f],
        );
      }
    }
    final nameCount = <String, int>{};
    for (final g in groups.values) {
      nameCount[g.label] = (nameCount[g.label] ?? 0) + 1;
    }
    return <({String key, String label, List<OwnedFormationFlag> flags})>[
      for (final e in groups.entries)
        (
          key: e.key,
          label: (nameCount[e.value.label] ?? 0) > 1
              ? '${e.value.label}（第${e.value.disk}阵盘）'
              : e.value.label,
          flags: e.value.flags,
        ),
    ];
  }

  /// 当前选中的阵法分组（没选 / 记录失效 → 第一个）。
  ({String key, String label, List<OwnedFormationFlag> flags})?
  get _currentFormation {
    final list = _formations;
    if (list.isEmpty) return null;
    for (final g in list) {
      if (g.key == _formationKey) return g;
    }
    return list.first;
  }

  String? get _currentKey => _currentFormation?.key;

  String _nameOf(String eid) {
    final f = _byId[eid];
    if (f != null && f.name.isNotEmpty) return f.name;
    final n = _config.rules[eid]?.name ?? '';
    return n.isNotEmpty ? n : '已失效的精魄';
  }

  String _rowName(OwnedFormationFlag f) {
    if (f.name.isNotEmpty) return f.name;
    final row = _rowOf(f);
    final n = '${row?['name'] ?? ''}'.trim();
    return n.isNotEmpty ? n : f.id;
  }

  void _emit(WashConfig next) {
    setState(() => _config = next);
    final json = next.toJson();
    _lastSent = json;
    widget.onChanged(json);
  }

  void _add(OwnedFormationFlag f) {
    if (_config.priority.contains(f.entityId)) return;
    if (!_canWash(f)) return; // `isWash == 0` 的精魄不能洗（编辑器也拦）
    final rule =
        _config.rules[f.entityId] ??
        WashRule(id: f.id, name: _rowName(f), keep: const <WashKeep>[]);
    _emit(
      _config
          .copyWith(priority: <String>[..._config.priority, f.entityId])
          .withRule(f.entityId, rule),
    );
  }

  void _remove(String eid) => _emit(_config.withoutRule(eid));

  void _clear() => _emit(
    _config.copyWith(
      priority: const <String>[],
      rules: const <String, WashRule>{},
    ),
  );

  void _reorderItem(int oldIndex, int newIndex) {
    if (oldIndex < 0 || oldIndex >= _config.priority.length) return;
    if (newIndex < 0 || newIndex >= _config.priority.length) return;
    final list = <String>[..._config.priority];
    final value = list.removeAt(oldIndex);
    list.insert(newIndex, value);
    _emit(_config.copyWith(priority: list));
  }

  void _updateRule(OwnedFormationFlag f, WashRule rule) {
    _emit(_config.withRule(f.entityId, rule));
  }

  Future<void> _openRule(OwnedFormationFlag f) async {
    final raw =
        _config.rules[f.entityId] ??
        WashRule(id: f.id, name: _rowName(f), keep: const <WashKeep>[]);
    // 打开配置时先把「当前已经满足」的目标转成 lock：和运行期同一套状态机。
    final current = absorbWashMet(f.attrs, raw);
    if (!washRuleEquals(raw, current)) _updateRule(f, current);
    final next = await showFormationRuleDialog(
      context,
      flag: f,
      rule: current,
      flagTable: _flagTable,
      qualityTable: _qualityTable,
    );
    if (next == null || !mounted) return;
    _updateRule(f, next);
  }

  ({String label, Color color}) _statusOf(
    BuildContext context,
    OwnedFormationFlag f,
    WashRule? rule,
  ) {
    if (rule != null && washLockedAll(f.attrs, rule)) {
      return (label: '已锁满', color: context.zc.ok);
    }
    if (rule == null || rule.keep.isEmpty) {
      return (label: '未配置', color: context.zc.muted);
    }
    final problem = washRuleProblem(
      attrs: f.attrs,
      rule: rule,
      ranges: washRangesOf(_rowOf(f), vip: true),
      allowLock: true,
    );
    if (problem != null) {
      return (label: '配置有误', color: context.zc.danger);
    }
    if (washMeets(f.attrs, rule)) {
      return (label: '已达标', color: context.zc.ok);
    }
    return (label: '未达标', color: context.zc.warn);
  }

  @override
  Widget build(BuildContext context) => WashEditorShell(
    keyPrefix: 'formation',
    listLabel: '精魄列表',
    listBuilder: () => _catalogPane(context),
    priorityBuilder: () => _priorityPane(context),
  );

  // ------------------------------------------------------------------
  // 左栏：精魄列表（普通 / 阵眼两个大 tab）
  // ------------------------------------------------------------------

  Widget _catalogPane(BuildContext context) {
    final state = _state;
    final formations = _formations;
    final current = _currentFormation;
    final rows = <Widget>[
      if (!state.known)
        const Padding(
          padding: EdgeInsets.symmetric(vertical: Gaps.md),
          child: EmptyState(message: '读取不到阵法旗信息', icon: Icons.error_outline),
        )
      else if (_flags.isEmpty)
        const Padding(
          padding: EdgeInsets.symmetric(vertical: Gaps.md),
          child: EmptyState(
            message: '没有已装备的阵法旗；装备后才会显示',
            icon: Icons.filter_alt_off_outlined,
          ),
        )
      else if (current == null)
        const Padding(
          padding: EdgeInsets.symmetric(vertical: Gaps.md),
          child: EmptyState(
            message: '没有可洗的阵法',
            icon: Icons.filter_alt_off_outlined,
          ),
        )
      else
        for (final f in current.flags) _catalogRow(context, f),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 8, Gaps.xs),
          child: Row(
            children: <Widget>[
              const Text(
                '精魄列表',
                style: TextStyle(
                  fontSize: Zm5Text.bodySm,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(width: 6),
              Text(
                '${current?.flags.length ?? 0} 件',
                key: const ValueKey<String>('formation-visible-count'),
                style: TextStyle(
                  fontSize: Zm5Text.captionSm,
                  color: context.zc.muted,
                ),
              ),
            ],
          ),
        ),
        // 按**阵法**分 tab：一个阵盘 = 一套阵法（4 件普通精魄 + 阴 / 阳阵眼）。
        if (formations.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: Gaps.xs),
            child: _formationTabs(context, formations),
          ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.only(left: 4, right: 8, bottom: Gaps.sm),
            children: rows,
          ),
        ),
      ],
    );
  }

  /// 阵法 tab 条：紧凑单行 + 两侧箭头翻页（[CompactTabBar]，同日常页二级 tab）。
  Widget _formationTabs(
    BuildContext context,
    List<({String key, String label, List<OwnedFormationFlag> flags})> formations,
  ) => CompactTabBar(
    keyPrefix: 'formation-tab',
    selectedKey: _currentKey,
    onSelected: (k) => setState(() => _formationKey = k),
    items: <CompactTabItem>[
      for (final g in formations)
        CompactTabItem(key: g.key, label: '${g.label} · ${g.flags.length}'),
    ],
  );

  Widget _catalogRow(BuildContext context, OwnedFormationFlag f) {
    final inPriority = _config.priority.contains(f.entityId);
    final canWash = _canWash(f);
    return InkWell(
      key: ValueKey<String>('formation-row-${f.entityId}'),
      onTap: inPriority || !canWash ? null : () => _add(f),
      borderRadius: BorderRadius.circular(Radii.card),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 7),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  // 行内只写精魄名（`极金血魄` / `极金阵眼·阴`）：名字本身已经带
                  // 部件，再拼一次「血魄 · 」就重复了（用户 2026-10-22）。
                  Text(
                    _rowName(f),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: Zm5Text.body),
                  ),
                  const SizedBox(height: 2),
                  WashAttrPreview(attrs: f.attrs, qualityTable: _qualityTable),
                ],
              ),
            ),
            const SizedBox(width: Gaps.sm),
            if (!canWash)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(
                  '不能洗练',
                  style: TextStyle(
                    fontSize: Zm5Text.captionSm,
                    color: context.zc.muted,
                  ),
                ),
              )
            else if (inPriority)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Icon(Icons.check, size: 18, color: context.zc.ok),
              )
            else
              zm5IconButton(
                key: ValueKey<String>('formation-add-${f.entityId}'),
                tooltip: '加入洗练顺序',
                icon: Icons.add_circle_outline,
                onPressed: () => _add(f),
              ),
          ],
        ),
      ),
    );
  }

  // ------------------------------------------------------------------
  // 右栏：洗练顺序
  // ------------------------------------------------------------------

  Widget _priorityPane(BuildContext context) {
    final chosen = _config.priority;
    final free = _free;
    final counts = <String>[
      if (free.normal.known) '普通 ${free.normal.left} 次',
      if (free.yan.known) '阵眼 ${free.yan.left} 次',
    ].join(' · ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 0, 4, Gaps.xs),
          child: Row(
            children: <Widget>[
              const Text(
                '洗练顺序',
                style: TextStyle(
                  fontSize: Zm5Text.bodySm,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(width: 4),
              Text(
                '${chosen.length} 件',
                style: TextStyle(
                  fontSize: Zm5Text.captionSm,
                  color: context.zc.muted,
                ),
              ),
              const Spacer(),
              if (chosen.isNotEmpty)
                Zm5Button(
                  key: const ValueKey<String>('formation-priority-clear'),
                  label: '清空',
                  kind: Zm5ButtonKind.ghost,
                  onPressed: _clear,
                ),
            ],
          ),
        ),
        if (counts.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 0, 4, Gaps.xs),
            child: Text(
              '今日免费 $counts',
              key: const ValueKey<String>('formation-free-counts'),
              style: TextStyle(
                fontSize: Zm5Text.captionSm,
                color: context.zc.muted,
              ),
            ),
          ),
        Expanded(
          child: chosen.isEmpty
              ? const EmptyState(
                  message: '从左边把要洗的精魄加进来',
                  icon: Icons.playlist_add,
                )
              : ReorderableListView.builder(
                  buildDefaultDragHandles: false,
                  padding: const EdgeInsets.only(
                    left: 4,
                    right: 8,
                    bottom: Gaps.sm,
                  ),
                  itemCount: chosen.length,
                  onReorderItem: _reorderItem,
                  itemBuilder: (context, i) {
                    final eid = chosen[i];
                    return KeyedSubtree(
                      key: ValueKey<String>('formation-priority-$eid'),
                      child: _priorityRow(context, i, eid),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _priorityRow(BuildContext context, int index, String eid) {
    final f = _byId[eid];
    final rule = _config.rules[eid];
    final name = f == null ? _nameOf(eid) : _rowName(f);
    final title = f == null ? name : '${f.formationLabel} · ${f.slotLabel}';
    final status = f == null
        ? (label: '已失效', color: context.zc.muted)
        : _statusOf(context, f, rule);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          ReorderableDragStartListener(
            key: ValueKey<String>('formation-drag-$eid'),
            index: index,
            child: SizedBox(
              width: 24,
              height: 32,
              child: Icon(
                Icons.drag_indicator,
                size: 18,
                color: context.zc.muted,
              ),
            ),
          ),
          const SizedBox(width: 2),
          SizedBox(
            width: 20,
            child: Padding(
              padding: const EdgeInsets.only(top: 5),
              child: Text(
                '${index + 1}',
                style: TextStyle(
                  fontSize: Zm5Text.caption,
                  color: context.zc.muted,
                ),
              ),
            ),
          ),
          const SizedBox(width: 4),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Flexible(
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: Zm5Text.body),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Container(
                      width: 6,
                      height: 6,
                      decoration: BoxDecoration(
                        color: status.color,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 4),
                    Text(
                      status.label,
                      style: TextStyle(
                        fontSize: Zm5Text.captionSm,
                        color: status.color,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
                if (f != null) ...<Widget>[
                  const SizedBox(height: 2),
                  WashAttrPreview(
                    attrs: f.attrs,
                    qualityTable: _qualityTable,
                    singleLine: true,
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 6),
          if (f != null)
            zm5IconButton(
              key: ValueKey<String>('formation-config-$eid'),
              tooltip: '配置这件精魄的锁定和达标条件',
              icon: Zm5Icons.settings,
              onPressed: () => _openRule(f),
            ),
          if (f != null) const SizedBox(width: Gaps.iconGroup),
          zm5IconButton(
            key: ValueKey<String>('formation-remove-$eid'),
            tooltip: '从洗练顺序移除',
            icon: Icons.remove_circle_outline,
            color: context.zc.danger,
            onPressed: () => _remove(eid),
          ),
        ],
      ),
    );
  }
}
