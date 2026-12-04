import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../domain/bag_manage.dart';
import '../../../tasks/task.dart';
import '../../tokens.dart';
import '../empty_state.dart';
import '../search_entry.dart';
import '../zm5_icon_button.dart';

/// 「道具出售」的专用配置正文（`TaskParamKind.custom` + `editor: 'bagSell'`）。
///
/// 用户口径：
/// * 搜索源是 **`Prop` 表里可以出售的道具**（`isSell == 0` 的不列），不是当前
///   背包已有的那些 —— 不在背包里的也能先选进清单（执行时只卖有数量的，记日志跳过）；
/// * 左边搜、点「添加」进右边清单；右边可移除；
/// * 右边每种显示**当前背包 / 仓库数量**与**能不能卖**（锁定 / 有提炼经验 /
///   旧清单里已不可卖的条目）；开了背包-仓库时仓库里的也会被先取出来卖。
class BagSellEditor extends StatefulWidget {
  const BagSellEditor({
    super.key,
    required this.ctx,
    required this.config,
    required this.onChanged,
  });

  final DailyContext ctx;
  final Map<String, Object?> config;
  final ValueChanged<Map<String, Object?>> onChanged;

  @override
  State<BagSellEditor> createState() => _BagSellEditorState();
}

class _BagSellEditorState extends State<BagSellEditor> {
  final TextEditingController _search = TextEditingController();
  late List<String> _picked;
  late List<({String id, String name})> _all;

  bool _searchOpen = false;
  String _keyword = '';

  @override
  void initState() {
    super.initState();
    _picked = _idsOf(widget.config)..sort(comparePropId);
    _all = allSellablePropsOf(widget.ctx.tables?.call('Prop'));
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _add(String id) {
    if (_picked.contains(id)) return;
    setState(() {
      _picked.add(id);
      _picked.sort(comparePropId);
    });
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

  List<BagSellRow> _rows() => bagSellRowsOf(
    widget.ctx.rawInfo,
    widget.ctx.tables?.call('Prop'),
    _picked,
    includeWarehouse: widget.ctx.bagWarehouseEnabled,
  );

  @override
  Widget build(BuildContext context) {
    final keyword = _keyword;
    final filtered = keyword.isEmpty
        ? _all
        : _all
              .where((p) => p.name.contains(keyword) || p.id.contains(keyword))
              .toList(growable: false);
    final byId = <String, BagSellRow>{
      for (final row in _rows()) row.id: row,
    };

    return LayoutBuilder(
      builder: (context, c) {
        // 弹窗正文拿到的最大高度；列表不撑穿对话框，高度收在 180~320。
        final maxH = c.maxHeight.isFinite ? c.maxHeight : 360.0;
        final h = math.max(180.0, math.min(320.0, maxH));
        // 左右两栏并排的最小宽（用户 2026-11-12 整体收窄 1/3 后仍是并排）。
        final narrow = c.maxWidth < 480;
        final left = _searchPanel(context, filtered);
        final right = _pickedPanel(context, byId);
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

  /// 左侧：可出售道具 + 就地搜索 + 添加。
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
                  _keyword.isEmpty ? '可出售道具' : '匹配 ${filtered.length} 项',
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
                keyPrefix: 'bag-sell',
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
                        ? '没有可搜索的道具'
                        : '没有匹配「$_keyword」的道具',
                    icon: _keyword.isEmpty
                        ? Icons.inventory_2_outlined
                        : Icons.search_off,
                  )
                : ListView.separated(
                    padding: EdgeInsets.zero,
                    itemCount: filtered.length,
                    separatorBuilder: (context, index) => const Divider(height: 1),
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
                              key: ValueKey<String>('bag-sell-add-${p.id}'),
                              tooltip: picked ? '已在出售清单' : '加入出售清单',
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

  /// 右侧：已选清单（当前数量 + 可卖状态 + 移除）。
  Widget _pickedPanel(BuildContext context, Map<String, BagSellRow> byId) {
    final zc = context.zc;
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
                    message: '还没有选择要出售的道具',
                    icon: Icons.sell_outlined,
                  )
                : ListView.separated(
                    padding: EdgeInsets.zero,
                    itemCount: _picked.length,
                    separatorBuilder: (context, index) => const Divider(height: 1),
                    itemBuilder: (context, i) {
                      final id = _picked[i];
                      final row = byId[id];
                      final name = row?.name ?? id;
                      final text = _rowText(row);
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
                                    text,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: Zm5Text.captionSm,
                                      color: row != null && row.count > 0 && !row.sellable
                                          ? zc.warn
                                          : zc.muted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: Gaps.xs),
                            zm5IconButton(
                              key: ValueKey<String>('bag-sell-remove-$id'),
                              tooltip: '从出售清单移除',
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

  String _rowText(BagSellRow? row) {
    if (row == null) return '不在背包';
    if (row.count <= 0) {
      return row.warehouseChecked ? '不在背包和仓库' : '不在背包';
    }
    final count = row.warehouseCount > 0
        ? '背包 ${row.bagCount} / 仓库 ${row.warehouseCount}'
        : '背包 ${row.count} 个';
    return row.sellable ? count : '$count · ${row.skipReason ?? '不可出售'}';
  }

  List<String> _idsOf(Map<String, Object?> config) {
    final raw = config['ids'];
    if (raw is! List) return <String>[];
    final out = <String>[];
    for (final v in raw) {
      final id = '$v'.trim();
      if (id.isNotEmpty && !out.contains(id)) out.add(id);
    }
    return out;
  }
}
