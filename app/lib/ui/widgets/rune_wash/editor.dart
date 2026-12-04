import 'package:flutter/material.dart';

import '../../../domain/rune.dart';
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

/// 符魂洗练的专用配置正文（`TaskParamKind.custom` + `editor: 'runeWash'`）。
///
/// 只列**已经镶嵌在法宝上**的灵符（背包里散装的灵符不展示、不自动镶嵌）；
/// 只用免费次数；达标条件是**单条**「词条 > N」（用户 2026-10-22 拍板：
/// 官方灵符两个词条之和有上限、两词条间有比例范围，一条「词条 > N」
/// 就足以确定洗练结果，不做可叠加的多条）；符魂洗练不支持锁定。
///
/// 机制说明不写进对话框正文，统一收口到问号提示（用户 2026-10-22）。
class RuneWashEditor extends StatefulWidget {
  const RuneWashEditor({
    super.key,
    required this.ctx,
    required this.config,
    required this.onChanged,
  });

  final DailyContext ctx;
  final Map<String, Object?> config;
  final ValueChanged<Map<String, Object?>> onChanged;

  @override
  State<RuneWashEditor> createState() => _RuneWashEditorState();
}

class _RuneWashEditorState extends State<RuneWashEditor> {
  late WashConfig _config;
  Map<String, Object?>? _lastSent;

  /// 左栏当前选中的法宝（`p1:<entityId>` / `p2:<entityId>` / `bag:<entityId>`）。
  String? _magicKey;

  @override
  void initState() {
    super.initState();
    _config = runeWashConfigOf(widget.config);
    final groups = _groups;
    _magicKey = groups.isEmpty ? null : groups.first.key;
  }

  @override
  void didUpdateWidget(covariant RuneWashEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    // 自己 emit 出去的 Map 不再回灌（否则会重置本地草稿）。
    if (!identical(widget.config, _lastSent)) {
      _config = runeWashConfigOf(widget.config);
    }
    final groups = _groups;
    if (_magicKey == null || !groups.any((g) => g.key == _magicKey)) {
      _magicKey = groups.isEmpty ? null : groups.first.key;
    }
  }

  ({List<OwnedRune> runes, bool known}) get _parsed =>
      runesOf(widget.ctx.rawInfo);

  List<OwnedRune> get _runes => _parsed.runes;

  Map<String, OwnedRune> get _byId => <String, OwnedRune>{
    for (final r in _runes) r.entityId: r,
  };

  List<({String key, String label, List<OwnedRune> runes})> get _groups {
    final out = <String, ({String label, List<OwnedRune> runes})>{};
    for (final r in _runes) {
      final key = r.magicEntityId.isNotEmpty ? r.magicEntityId : r.entityId;
      final current = out[key];
      if (current != null) {
        current.runes.add(r);
      } else {
        out[key] = (
          label: r.magicName.isNotEmpty ? r.magicName : '法宝',
          runes: <OwnedRune>[r],
        );
      }
    }
    return <({String key, String label, List<OwnedRune> runes})>[
      for (final e in out.entries)
        (key: e.key, label: e.value.label, runes: e.value.runes),
    ];
  }

  List<OwnedRune> get _visibleRunes {
    final key = _magicKey;
    if (key == null) return const <OwnedRune>[];
    for (final g in _groups) {
      if (g.key == key) return g.runes;
    }
    return const <OwnedRune>[];
  }

  Object? get _runeTable => widget.ctx.tables?.call('Rune');
  Object? get _qualityTable => widget.ctx.tables?.call('QualityColor');
  Object? get _vipTable => widget.ctx.tables?.call('VIP');

  WashFreeStatus get _free => washFreeStatusOf(
    vipLevel: widget.ctx.vipLevel,
    everyDay: widget.ctx.everyDay,
    vipTable: _vipTable,
    totalField: 'runeResetNum',
    usedField: 'runeResetNum',
  );

  /// 左栏角上的**实时额度**（只写事实，不写机制 —— 「VIP8 起才有」
  /// 这类说明在问号提示里，用户 2026-10-22）。
  String get _freeHint {
    final free = _free;
    if (!free.known) return '免费次数未读取';
    if (free.left <= 0) return '今日无免费次数';
    return '剩 ${free.left} 次免费';
  }

  int? _powerOf(OwnedRune r) =>
      washPowerOf(r.attrs, widget.ctx.tables?.call('PowerAttribute'));

  String _nameOf(String eid) {
    final r = _byId[eid];
    if (r != null && r.name.isNotEmpty) return r.name;
    final n = _config.rules[eid]?.name ?? '';
    return n.isNotEmpty ? n : '已失效的灵符';
  }

  String _rowName(OwnedRune r) {
    if (r.name.isNotEmpty) return r.name;
    final row = runeRowOf(_runeTable, r.id);
    final n = '${row?['name'] ?? ''}';
    return n.isNotEmpty ? n : r.id;
  }

  void _emit(WashConfig next) {
    setState(() => _config = next);
    final json = next.toJson();
    _lastSent = json;
    widget.onChanged(json);
  }

  void _add(OwnedRune r) {
    if (_config.priority.contains(r.entityId)) return;
    final rule =
        _config.rules[r.entityId] ?? WashRule(id: r.id, name: _rowName(r));
    _emit(
      _config
          .copyWith(priority: <String>[..._config.priority, r.entityId])
          .withRule(r.entityId, rule),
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

  Future<void> _openRule(OwnedRune r) async {
    final raw =
        _config.rules[r.entityId] ?? WashRule(id: r.id, name: _rowName(r));
    final next = await showRuneRuleDialog(
      context,
      rune: r,
      rule: raw,
      runeTable: _runeTable,
      qualityTable: _qualityTable,
    );
    if (next == null || !mounted) return;
    _emit(_config.withRule(r.entityId, next));
  }

  ({String label, Color color}) _statusOf(
    BuildContext context,
    OwnedRune r,
    WashRule? rule,
  ) {
    if (rule == null || rule.runeAttr.isEmpty) {
      return (label: '未配置', color: context.zc.muted);
    }
    final problem = runeRuleProblem(
      rule: rule,
      ranges: washRangesOf(runeRowOf(_runeTable, r.id)),
    );
    if (problem != null) {
      return (label: '配置有误', color: context.zc.danger);
    }
    if (runeKeepMeets(r.attrs, rule)) {
      return (label: '已达标', color: context.zc.ok);
    }
    return (label: '未达标', color: context.zc.warn);
  }

  @override
  Widget build(BuildContext context) => WashEditorShell(
    keyPrefix: 'rune',
    listLabel: '灵符列表',
    listBuilder: () => _catalogPane(context),
    priorityBuilder: () => _priorityPane(context),
  );

  // ------------------------------------------------------------------
  // 左栏：灵符列表
  // ------------------------------------------------------------------

  Widget _catalogPane(BuildContext context) {
    final parsed = _parsed;
    final rows = <Widget>[
      if (!parsed.known)
        const Padding(
          padding: EdgeInsets.symmetric(vertical: Gaps.md),
          child: EmptyState(message: '读取不到灵符信息', icon: Icons.error_outline),
        )
      else if (_runes.isEmpty)
        const Padding(
          padding: EdgeInsets.symmetric(vertical: Gaps.md),
          child: EmptyState(
            message: '没有已镶嵌灵符的法宝；法宝上装了灵符才会显示',
            icon: Icons.filter_alt_off_outlined,
          ),
        )
      else if (_visibleRunes.isEmpty)
        const Padding(
          padding: EdgeInsets.symmetric(vertical: Gaps.md),
          child: EmptyState(
            message: '这个法宝上没有灵符',
            icon: Icons.filter_alt_off_outlined,
          ),
        )
      else
        for (final r in _visibleRunes) _catalogRow(context, r),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 8, Gaps.xs),
          child: Row(
            children: <Widget>[
              const Text(
                '灵符列表',
                style: TextStyle(
                  fontSize: Zm5Text.bodySm,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(width: 6),
              Text(
                '${_visibleRunes.length} 个',
                style: TextStyle(
                  fontSize: Zm5Text.captionSm,
                  color: context.zc.muted,
                ),
              ),
              const Spacer(),
              Text(
                _freeHint,
                style: TextStyle(
                  fontSize: Zm5Text.captionSm,
                  color: context.zc.muted,
                ),
              ),
            ],
          ),
        ),
        if (_groups.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: Gaps.xs),
            child: _magicTabs(context),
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

  Widget _magicTabs(BuildContext context) {
    final groups = _groups;
    return CompactTabBar(
      keyPrefix: 'rune-magic',
      selectedKey: _magicKey,
      onSelected: (k) => setState(() => _magicKey = k),
      items: <CompactTabItem>[
        for (final g in groups)
          CompactTabItem(key: g.key, label: '${g.label} · ${g.runes.length}'),
      ],
    );
  }

  Widget _catalogRow(BuildContext context, OwnedRune r) {
    final inPriority = _config.priority.contains(r.entityId);
    final power = _powerOf(r);
    final title = <String>[
      r.slotLabel,
      _rowName(r),
      if (power != null) '战力 +$power',
    ].join(' · ');
    return InkWell(
      key: ValueKey<String>('rune-row-${r.entityId}'),
      onTap: inPriority ? null : () => _add(r),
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
                  WashAttrPreview(attrs: r.attrs, qualityTable: _qualityTable),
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
                key: ValueKey<String>('rune-add-${r.entityId}'),
                tooltip: '加入洗练顺序',
                icon: Icons.add_circle_outline,
                onPressed: () => _add(r),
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
                '${chosen.length} 个',
                style: TextStyle(
                  fontSize: Zm5Text.captionSm,
                  color: context.zc.muted,
                ),
              ),
              const Spacer(),
              if (chosen.isNotEmpty)
                Zm5Button(
                  key: const ValueKey<String>('rune-priority-clear'),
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
                  message: '从左边把要洗的灵符加进来',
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
                      key: ValueKey<String>('rune-priority-$eid'),
                      child: _priorityRow(context, i, eid),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _priorityRow(BuildContext context, int index, String eid) {
    final r = _byId[eid];
    final rule = _config.rules[eid];
    final name = r == null ? _nameOf(eid) : _rowName(r);
    final power = r == null ? null : _powerOf(r);
    final title = r == null
        ? name
        : <String>[
            r.magicName.isNotEmpty ? r.magicName : r.magicEntityId,
            r.slotLabel,
            name,
            if (power != null) '战力 +$power',
          ].join('·');
    final status = r == null
        ? (label: '已失效', color: context.zc.muted)
        : _statusOf(context, r, rule);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          ReorderableDragStartListener(
            key: ValueKey<String>('rune-drag-$eid'),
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
                if (r != null) ...<Widget>[
                  const SizedBox(height: 2),
                  WashAttrPreview(
                    attrs: r.attrs,
                    qualityTable: _qualityTable,
                    singleLine: true,
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 6),
          if (r != null)
            zm5IconButton(
              key: ValueKey<String>('rune-config-$eid'),
              tooltip: '配置这个灵符的达标条件',
              icon: Zm5Icons.settings,
              onPressed: () => _openRule(r),
            ),
          if (r != null) const SizedBox(width: Gaps.iconGroup),
          zm5IconButton(
            key: ValueKey<String>('rune-remove-$eid'),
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
