import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../domain/consumable_use.dart';
import '../../../tasks/task.dart';
import '../../tokens.dart';
import '../empty_state.dart';
import '../search_entry.dart';
import '../zm5_icon_button.dart';

/// 「消耗品使用」的专用配置正文（`TaskParamKind.custom` + editor `consumableUse`）。
///
/// 形态与「道具出售」编辑器一致（左搜右选），区别只在候选源：只列
/// **背包里能直接使用**的消耗品（`domain/consumable_use.dart` 是唯一判定口径）；
/// 界面不区分批量 / 单件，右侧显示当前背包数量。
class ConsumableUseEditor extends StatefulWidget {
  const ConsumableUseEditor({
    super.key,
    required this.ctx,
    required this.config,
    required this.onChanged,
  });

  final DailyContext ctx;
  final Map<String, Object?> config;
  final ValueChanged<Map<String, Object?>> onChanged;

  @override
  State<ConsumableUseEditor> createState() => _ConsumableUseEditorState();
}

class _ConsumableUseEditorState extends State<ConsumableUseEditor> {
  final TextEditingController _search = TextEditingController();
  late List<String> _picked;
  late List<({String id, String name})> _all;

  bool _searchOpen = false;
  String _keyword = '';

  @override
  void initState() {
    super.initState();
    final prop = widget.ctx.tables?.call('Prop');
    _picked = normalizeConsumableIds(widget.config, prop);
    _all = usableConsumablePropsOf(prop);
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _add(String id) {
    if (_picked.contains(id)) return;
    setState(() => _picked.add(id));
    _emit();
  }

  void _remove(String id) {
    if (!_picked.contains(id)) return;
    setState(() => _picked.remove(id));
    _emit();
  }

  void _emit() => widget.onChanged(<String, Object?>{
    ...widget.config,
    'ids': List<String>.of(_picked),
  });

  @override
  Widget build(BuildContext context) {
    final keyword = _keyword;
    final filtered = keyword.isEmpty
        ? _all
        : _all
              .where((p) => p.name.contains(keyword) || p.id.contains(keyword))
              .toList(growable: false);

    return LayoutBuilder(
      builder: (context, c) {
        final maxH = c.maxHeight.isFinite ? c.maxHeight : 360.0;
        final h = math.max(200.0, math.min(300.0, maxH));
        // 弹窗本身已经收窄到 520~640；正文再窄于 460 才改为上下两段，
        // 否则左右两块并排（用户 2026-11-11：原来的两张表太宽）。
        final narrow = c.maxWidth < 460;
        final left = _searchPanel(context, filtered);
        final right = _pickedPanel(context);
        return SizedBox(
          height: h,
          child: narrow
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Expanded(child: left),
                    const SizedBox(height: Gaps.sm),
                    Expanded(child: right),
                  ],
                )
              : Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Expanded(child: left),
                    const SizedBox(width: Gaps.md),
                    Expanded(child: right),
                  ],
                ),
        );
      },
    );
  }

  Widget _searchPanel(
    BuildContext context,
    List<({String id, String name})> filtered,
  ) {
    final zc = context.zc;
    return _panel(
      context,
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  _keyword.isEmpty ? '可使用的消耗品' : '匹配 ${filtered.length} 项',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: Zm5Text.caption,
                    fontWeight: FontWeight.w500,
                    color: zc.muted,
                  ),
                ),
              ),
              SearchEntry(
                keyPrefix: 'consumable-use',
                hint: '搜索道具名/编号',
                controller: _search,
                open: _searchOpen,
                onOpenChanged: (v) => setState(() => _searchOpen = v),
                onChanged: (v) => setState(() => _keyword = v.trim()),
                width: 160,
              ),
            ],
          ),
          const SizedBox(height: Gaps.xs),
          Expanded(
            child: filtered.isEmpty
                ? EmptyState(
                    message: _keyword.isEmpty
                        ? '没有可使用的消耗品'
                        : '没有匹配「$_keyword」的消耗品',
                    icon: _keyword.isEmpty
                        ? Icons.inventory_2_outlined
                        : Icons.search_off,
                  )
                : ListView.separated(
                    padding: EdgeInsets.zero,
                    itemCount: filtered.length,
                    separatorBuilder: (context, index) =>
                        const Divider(height: 1),
                    itemBuilder: (context, i) {
                      final p = filtered[i];
                      final picked = _picked.contains(p.id);
                      return Padding(
                        padding: const EdgeInsets.symmetric(vertical: 2),
                        child: Row(
                          children: <Widget>[
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: <Widget>[
                                  Text(
                                    p.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: Zm5Text.body,
                                    ),
                                  ),
                                  Text(
                                    p.id,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: Zm5Text.captionSm,
                                      color: zc.muted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: Gaps.xs),
                            zm5IconButton(
                              key: ValueKey<String>('consumable-add-${p.id}'),
                              tooltip: picked ? '已在清单' : '加入清单',
                              icon: picked ? Icons.check : Icons.add,
                              onPressed: picked ? null : () => _add(p.id),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Widget _pickedPanel(BuildContext context) {
    final zc = context.zc;
    final allIds = <String>{for (final p in _all) p.id};
    return _panel(
      context,
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(
            '已选 ${_picked.length} 种',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: Zm5Text.caption,
              fontWeight: FontWeight.w500,
              color: zc.muted,
            ),
          ),
          const SizedBox(height: Gaps.xs),
          Expanded(
            child: _picked.isEmpty
                ? const EmptyState(
                    message: '还没有选择要使用的消耗品',
                    icon: Icons.medication_outlined,
                  )
                : ListView.separated(
                    padding: EdgeInsets.zero,
                    itemCount: _picked.length,
                    separatorBuilder: (context, index) =>
                        const Divider(height: 1),
                    itemBuilder: (context, i) {
                      final id = _picked[i];
                      final bagCount = widget.ctx.bagCount?.call(id) ?? 0;
                      final whCount = widget.ctx.warehouseCount?.call(id) ?? 0;
                      // 背包-仓库开关开着时，仓库里的消耗品也会被取出来用。
                      final count = widget.ctx.bagWarehouseEnabled
                          ? bagCount + whCount
                          : bagCount;
                      final name = widget.ctx.itemName?.call(id) ?? id;
                      final usable = allIds.contains(id);
                      return Padding(
                        padding: const EdgeInsets.symmetric(vertical: 2),
                        child: Row(
                          children: <Widget>[
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: <Widget>[
                                  Text(
                                    name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: Zm5Text.body,
                                    ),
                                  ),
                                  Text(
                                    !usable
                                        ? '现在不能用，请移除后重选'
                                        : (count <= 0
                                            ? (widget.ctx.bagWarehouseEnabled
                                                ? '不在背包和仓库'
                                                : '不在背包')
                                            : (widget.ctx.bagWarehouseEnabled &&
                                                    whCount > 0
                                                ? '背包 $bagCount / 仓库 $whCount'
                                                : '背包 $count 个')),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: Zm5Text.captionSm,
                                      color: !usable || count <= 0
                                          ? zc.warn
                                          : zc.muted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: Gaps.xs),
                            zm5IconButton(
                              key: ValueKey<String>('consumable-remove-$id'),
                              tooltip: '从清单移除',
                              icon: Icons.close,
                              color: zc.danger,
                              onPressed: () => _remove(id),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Widget _panel(BuildContext context, Widget child) => Container(
    padding: const EdgeInsets.all(Gaps.sm),
    decoration: BoxDecoration(
      border: Border.all(color: Theme.of(context).dividerColor),
      borderRadius: BorderRadius.circular(Radii.card),
    ),
    child: child,
  );

}
