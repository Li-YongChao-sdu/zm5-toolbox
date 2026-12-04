import 'package:flutter/material.dart';

import '../../../domain/feather.dart';
import '../../../tasks/task.dart';
import '../../theme.dart';
import '../../tokens.dart';
import '../compact_tab_bar.dart';
import '../empty_state.dart';
import '../hint_icon.dart';
import '../wash/attr_preview.dart';
import '../wash_editor_shell.dart';
import '../zm5_button.dart';
import '../zm5_dropdown.dart';
import '../zm5_icon_button.dart';
import 'rule_dialog.dart';

/// 羽毛洗练的专用配置正文（`TaskParamKind.custom` + `editor: 'featherWash'`）。
///
/// 用户 2026-10-21 口径：
/// * 只列**已镶嵌**的羽毛（背包里的不展示、不自动镶嵌）；
/// * 只用免费次数，不做羽枝/凤绒档；
/// * 保留条件只做「全部满足」；
/// * 不设每根洗练上限 —— 免费次数本身是有限额度。
///
/// 2026-10-21 重构：主弹窗只做「选羽毛 + 排顺序」；锁定 / 达标条件 / 品质区间
/// 收进点「配置」才打开的小弹窗。洗练说明 tab 删除，简要信息放进问号提示。
class FeatherWashEditor extends StatefulWidget {
  const FeatherWashEditor({
    super.key,
    required this.ctx,
    required this.config,
    required this.onChanged,
  });

  final DailyContext ctx;
  final Map<String, Object?> config;
  final ValueChanged<Map<String, Object?>> onChanged;

  @override
  State<FeatherWashEditor> createState() => _FeatherWashEditorState();
}

class _FeatherWashEditorState extends State<FeatherWashEditor> {
  late FeatherWashConfig _config;
  Map<String, Object?>? _lastSent;

  /// 左栏当前选中的翅膀（`p1:xxx` / `p2:xxx` / `bag:xxx`）。
  String? _wingKey;

  @override
  void initState() {
    super.initState();
    _config = FeatherWashConfig.fromJson(widget.config);
    _wingKey = _wings.isEmpty ? null : _wings.first.key;
  }

  @override
  void didUpdateWidget(covariant FeatherWashEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    // 自己 emit 出去的 Map 不再回灌（否则会重置本地草稿）。
    if (!identical(widget.config, _lastSent)) {
      _config = FeatherWashConfig.fromJson(widget.config);
    }
    final wings = _wings;
    if (_wingKey == null || !wings.any((w) => w.key == _wingKey)) {
      _wingKey = wings.isEmpty ? null : wings.first.key;
    }
  }

  List<OwnedFeather> get _feathers => widget.ctx.feathers;
  Map<String, OwnedFeather> get _byId => <String, OwnedFeather>{
    for (final f in _feathers) f.entityId: f,
  };

  List<({String key, String label, List<OwnedFeather> feathers})> get _wings =>
      featherWingGroupsOf(_feathers);

  List<OwnedFeather> get _visibleFeathers {
    final key = _wingKey;
    if (key == null) return const <OwnedFeather>[];
    for (final w in _wings) {
      if (w.key == key) return w.feathers;
    }
    return const <OwnedFeather>[];
  }

  int? _powerOf(OwnedFeather f) =>
      featherPowerOf(f.attrs, widget.ctx.tables?.call('PowerAttribute'));
  Object? get _featherTable => widget.ctx.tables?.call('Feather');
  Object? get _qualityTable => widget.ctx.tables?.call('QualityColor');

  String _nameOf(String eid) {
    final f = _byId[eid];
    if (f != null && f.name.isNotEmpty) return f.name;
    final n = _config.rules[eid]?.name ?? '';
    return n.isNotEmpty ? n : '已失效的羽毛';
  }

  String _rowName(OwnedFeather f) {
    if (f.name.isNotEmpty) return f.name;
    final row = featherRowOf(_featherTable, f.id);
    final n = '${row?['name'] ?? ''}';
    return n.isNotEmpty ? n : f.id;
  }

  /// 机制说明放在**任务行标题旁的问号**（`TaskInfo.hint`），对话框里不写
  /// （用户 2026-10-22）。

  void _emit(FeatherWashConfig next) {
    setState(() => _config = next);
    final json = next.toJson();
    _lastSent = json;
    widget.onChanged(json);
  }

  void _add(OwnedFeather f) {
    if (_config.priority.contains(f.entityId)) return;
    final rule =
        _config.rules[f.entityId] ??
        FeatherRule(id: f.id, name: _rowName(f), keep: <FeatherKeep>[]);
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
      rules: const <String, FeatherRule>{},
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

  void _updateRule(OwnedFeather f, FeatherRule rule) {
    _emit(_config.withRule(f.entityId, rule));
  }

  Future<void> _openRule(OwnedFeather f) async {
    final raw =
        _config.rules[f.entityId] ??
        FeatherRule(id: f.id, name: _rowName(f), keep: <FeatherKeep>[]);
    // 打开配置时先把「当前已经满足」的目标转成 lock：和运行期同一套状态机。
    final current = absorbFeatherMet(f, raw);
    if (!featherRuleEquals(raw, current)) _updateRule(f, current);
    final next = await showFeatherRuleDialog(
      context,
      feather: f,
      rule: current,
      featherTable: _featherTable,
      qualityTable: _qualityTable,
    );
    if (next == null || !mounted) return;
    _updateRule(f, next);
  }

  ({String label, Color color}) _statusOf(
    BuildContext context,
    OwnedFeather f,
    FeatherRule? rule,
  ) {
    if (rule != null && featherLockedAll(f, rule)) {
      return (label: '已锁满', color: context.zc.ok);
    }
    if (rule == null || rule.keep.isEmpty) {
      return (label: '未配置', color: context.zc.muted);
    }
    final problem = featherRuleProblem(f, rule, _featherTable);
    if (problem != null) {
      return (label: '配置有误', color: context.zc.danger);
    }
    if (featherMeets(f, rule)) {
      return (label: '已达标', color: context.zc.ok);
    }
    return (label: '未达标', color: context.zc.warn);
  }

  @override
  Widget build(BuildContext context) {
    final auto = _config.mode == FeatherWashMode.auto;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, Gaps.sm),
          child: Row(
            children: <Widget>[
              Text(
                '模式',
                style: TextStyle(
                  fontSize: Zm5Text.bodySm,
                  color: context.zc.muted,
                ),
              ),
              // 问号贴着「模式」标签（用户 2026-11-12：提示按钮和 label 不分开）。
              if (auto)
                const HintIcon(
                  '只洗角色1当前翅膀上的羽毛；先洗高品质，同品质先洗战力低的；'
                  '每根先锁攻/暴/幸/闪，再锁回血/回魔；槽位全锁或次数用完即停。',
                )
              else
                const SizedBox(width: HintIcon.hitSize),
              const SizedBox(width: Gaps.sm),
              Zm5Select<FeatherWashMode>(
                key: const ValueKey<String>('feather-mode'),
                value: _config.mode,
                minWidth: 96,
                maxWidth: 140,
                items: const <Zm5Option<FeatherWashMode>>[
                  Zm5Option<FeatherWashMode>(
                    FeatherWashMode.custom,
                    '自定义',
                  ),
                  Zm5Option<FeatherWashMode>(FeatherWashMode.auto, '全自动'),
                ],
                onChanged: (v) => _emit(_config.copyWith(mode: v)),
              ),
            ],
          ),
        ),
        Expanded(
          child: auto
              ? _autoPane(context)
              : WashEditorShell(
                  keyPrefix: 'feather',
                  listLabel: '羽毛列表',
                  listBuilder: () => _catalogPane(context),
                  priorityBuilder: () => _priorityPane(context),
                ),
        ),
      ],
    );
  }

  // ------------------------------------------------------------------
  // 全自动：只读预览（角色1当前翅膀上的羽毛排序 + 目标词条 / 档位）
  // ------------------------------------------------------------------

  Object? get _powerTable => widget.ctx.tables?.call('PowerAttribute');

  List<OwnedFeather> get _autoFeathers {
    final list = <OwnedFeather>[
      for (final f in _feathers)
        if (f.role == 'p1' && f.wingKey.startsWith('p1:')) f,
    ];
    final power = <String, int>{
      for (final f in list) f.entityId: _powerOf(f) ?? 0,
    };
    list.sort((a, b) {
      final byQuality = b.quality.compareTo(a.quality);
      if (byQuality != 0) return byQuality;
      final byPower = power[a.entityId]!.compareTo(power[b.entityId]!);
      if (byPower != 0) return byPower;
      return a.entityId.compareTo(b.entityId);
    });
    return list;
  }

  Widget _autoPane(BuildContext context) {
    if (!widget.ctx.feathersKnown) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: Gaps.md),
        child: EmptyState(message: '读取不到羽毛信息', icon: Icons.error_outline),
      );
    }
    final feathers = _autoFeathers;
    if (feathers.isEmpty) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: Gaps.md),
        child: EmptyState(
          message: '角色1当前翅膀上没有羽毛',
          icon: Icons.filter_alt_off_outlined,
        ),
      );
    }
    return ListView(
      padding: const EdgeInsets.only(left: 4, right: 8, bottom: Gaps.sm),
      children: <Widget>[
        for (var i = 0; i < feathers.length; i++) _autoRow(context, i, feathers[i]),
      ],
    );
  }

  Widget _autoRow(BuildContext context, int index, OwnedFeather f) {
    final power = _powerOf(f);
    final row = featherRowOf(_featherTable, f.id);
    final coefficients = featherPowerCoefficientsOf(_powerTable);
    final targets = row == null
        ? const <FeatherPowerEntry>[]
        : featherAutoTargetsOf(
            row: row,
            qualityColor: _qualityTable,
            coefficients: coefficients,
          );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            '${index + 1}. ${_rowName(f)}'
            '${f.quality > 0 ? ' · ${kFeatherQualityNames[(f.quality - 1).clamp(0, 6)]}' : ''}'
            '${power == null ? '' : ' · 战力 +$power'}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: Zm5Text.body),
          ),
          const SizedBox(height: 2),
          WashAttrPreview(
            attrs: f.attrs,
            qualityTable: _qualityTable,
            singleLine: true,
          ),
          const SizedBox(height: 2),
          Text(
            targets.isEmpty
                ? '目标：缺少品质门槛 / 范围，读不出'
                : '目标：${_targetsText(targets)}',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: Zm5Text.captionSm,
              color: context.zc.muted,
            ),
          ),
        ],
      ),
    );
  }

  String _targetsText(List<FeatherPowerEntry> targets) => targets
      .map(
        (t) => '${featherAttrName(t.attr)} '
            '${t.tierName} ${t.min}~${t.max}',
      )
      .join(' · ');

  // ------------------------------------------------------------------
  // 左栏：羽毛列表
  // ------------------------------------------------------------------

  Widget _catalogPane(BuildContext context) {
    final rows = <Widget>[
      if (!widget.ctx.feathersKnown)
        const Padding(
          padding: EdgeInsets.symmetric(vertical: Gaps.md),
          child: EmptyState(message: '读取不到羽毛信息', icon: Icons.error_outline),
        )
      else if (_feathers.isEmpty)
        const Padding(
          padding: EdgeInsets.symmetric(vertical: Gaps.md),
          child: EmptyState(
            message: '没有已镶嵌羽毛的翅膀；装备翅膀（含背包翅膀）上装了羽毛才会显示',
            icon: Icons.filter_alt_off_outlined,
          ),
        )
      else if (_visibleFeathers.isEmpty)
        const Padding(
          padding: EdgeInsets.symmetric(vertical: Gaps.md),
          child: EmptyState(
            message: '这个翅膀上没有羽毛',
            icon: Icons.filter_alt_off_outlined,
          ),
        )
      else
        for (final f in _visibleFeathers) _catalogRow(context, f),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 8, Gaps.xs),
          child: Row(
            children: <Widget>[
              const Text(
                '羽毛列表',
                style: TextStyle(
                  fontSize: Zm5Text.bodySm,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(width: 6),
              Text(
                '${_visibleFeathers.length} 根',
                style: TextStyle(
                  fontSize: Zm5Text.captionSm,
                  color: context.zc.muted,
                ),
              ),
            ],
          ),
        ),
        if (_wings.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: Gaps.xs),
            child: _wingTabs(context),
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

  /// 翅膀 tab：紧凑单行 + 两侧箭头翻页（[CompactTabBar]，同日常页二级 tab）。
  Widget _wingTabs(BuildContext context) {
    final wings = _wings;
    return CompactTabBar(
      keyPrefix: 'feather-wing',
      selectedKey: _wingKey,
      onSelected: (k) => setState(() => _wingKey = k),
      items: <CompactTabItem>[
        for (final w in wings)
          CompactTabItem(
            key: w.key,
            label: '${w.label} · ${w.feathers.length}',
          ),
      ],
    );
  }

  Widget _catalogRow(BuildContext context, OwnedFeather f) {
    final inPriority = _config.priority.contains(f.entityId);
    final power = _powerOf(f);
    final title = <String>[
      f.slotLabel,
      _rowName(f),
      if (power != null) '战力 +$power',
    ].join(' · ');
    return InkWell(
      key: ValueKey<String>('feather-row-${f.entityId}'),
      onTap: inPriority ? null : () => _add(f),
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
                  Text(
                    title,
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
            if (inPriority)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Icon(Icons.check, size: 18, color: context.zc.ok),
              )
            else
              zm5IconButton(
                key: ValueKey<String>('feather-add-${f.entityId}'),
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
                '${chosen.length} 根',
                style: TextStyle(
                  fontSize: Zm5Text.captionSm,
                  color: context.zc.muted,
                ),
              ),
              const Spacer(),
              if (chosen.isNotEmpty)
                Zm5Button(
                  key: const ValueKey<String>('feather-priority-clear'),
                  label: '清空',
                  kind: Zm5ButtonKind.ghost,
                  onPressed: _clear,
                ),
            ],
          ),
        ),
        Expanded(
          child: chosen.isEmpty
              ? const EmptyState(
                  message: '从左边把要洗的羽毛加进来',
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
                      key: ValueKey<String>('feather-priority-$eid'),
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
    final power = f == null ? null : _powerOf(f);
    final title = f == null
        ? name
        : <String>[
            f.wingName.isNotEmpty ? f.wingName : f.wingLabel,
            f.slotLabel,
            name,
            if (power != null) '战力 +$power',
          ].join('·');
    final status = f == null
        ? (label: '已失效', color: context.zc.muted)
        : _statusOf(context, f, rule);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          ReorderableDragStartListener(
            key: ValueKey<String>('feather-drag-$eid'),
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
              key: ValueKey<String>('feather-config-$eid'),
              tooltip: '配置这根羽毛的锁定和达标条件',
              icon: Zm5Icons.settings,
              onPressed: () => _openRule(f),
            ),
          if (f != null) const SizedBox(width: Gaps.iconGroup),
          zm5IconButton(
            key: ValueKey<String>('feather-remove-$eid'),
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
