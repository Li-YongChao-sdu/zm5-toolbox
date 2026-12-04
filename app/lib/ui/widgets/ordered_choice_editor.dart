import 'package:flutter/material.dart';

import '../../tasks/task.dart';
import '../theme.dart';
import '../tokens.dart';
import '../window_size.dart';
import 'empty_state.dart';
import 'hint_icon.dart';
import 'search_entry.dart';
import 'zm5_button.dart';
import 'zm5_icon_button.dart';

/// **有序优先级清单**编辑控件（`TaskParamKind.order`）。
///
/// 直接铺在任务配置弹窗里（**不再另开对话框**）：
/// * 左栏 = 「清单列表」：`TaskParam.options` 给出的全部候选（按分组显示、可搜索）；
/// * 右栏 = 「优先级列表」：用户选中的有序子集（上移 / 下移 / 删除；清空在右栏标题右侧）。
///
/// 许愿池用它：只有右栏里的道具才会许愿；不在右栏里的池，即使当天次数没用满也不碰。
class OrderChoiceEditor extends StatefulWidget {
  const OrderChoiceEditor({
    super.key,
    required this.param,
    required this.value,
    required this.onChanged,
  });

  final TaskParam param;
  final Object? value;
  final ValueChanged<List<Object?>> onChanged;

  @override
  State<OrderChoiceEditor> createState() => _OrderChoiceEditorState();
}

class _OrderChoiceEditorState extends State<OrderChoiceEditor> {
  final TextEditingController _search = TextEditingController();

  /// 搜索框是否展开（默认收起，只留一个小搜索按钮）。
  bool _searchOpen = false;

  TaskParam get p => widget.param;

  List<Object?> get _chosen =>
      widget.value is List ? <Object?>[...(widget.value as List)] : <Object?>[];

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  String _label(Object? value) {
    for (var i = 0; i < p.options.length; i++) {
      if (p.valueAt(i) == value) return p.options[i];
    }
    return '$value（已失效）';
  }

  String _groupOf(int i) =>
      (p.optionGroups != null && i < p.optionGroups!.length)
      ? p.optionGroups![i]
      : '';

  bool _isChosen(Object? value) => _chosen.any((e) => e == value);

  void _add(Object? value) {
    if (_isChosen(value)) return;
    widget.onChanged(<Object?>[..._chosen, value]);
  }

  void _remove(int i) {
    final list = <Object?>[..._chosen]..removeAt(i);
    widget.onChanged(list);
  }

  void _reorderItem(int oldIndex, int newIndex) {
    if (oldIndex < 0 || oldIndex >= _chosen.length) return;
    if (newIndex < 0 || newIndex >= _chosen.length) return;
    final list = <Object?>[..._chosen];
    final v = list.removeAt(oldIndex);
    list.insert(newIndex, v);
    widget.onChanged(list);
  }

  void _clear() => widget.onChanged(const <Object?>[]);

  @override
  Widget build(BuildContext context) {
    final compact = MediaQuery.sizeOf(context).width < kCompactMaxWidth;
    return Padding(
      // 弹窗右侧有滚动条（桌面）——留出一点右边距，避免盖住右栏的图标按钮。
      padding: const EdgeInsets.only(right: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Flexible(
                child: Text(
                  p.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: Zm5Text.bodySm),
                ),
              ),
              if (p.hint.isNotEmpty) ...<Widget>[
                const SizedBox(width: 2),
                HintIcon(p.hint),
              ],
              const Spacer(),
              SearchEntry(
                keyPrefix: 'order',
                hint: '搜索道具',
                controller: _search,
                open: _searchOpen,
                onOpenChanged: (v) => setState(() {
                  _searchOpen = v;
                  if (!v) _search.clear();
                }),
                onChanged: (_) => setState(() {}),
              ),
            ],
          ),
          const SizedBox(height: 6),
          if (compact)
            Column(
              children: <Widget>[
                SizedBox(height: 200, child: _catalog(context)),
                const SizedBox(height: 8),
                SizedBox(height: 200, child: _priority(context)),
              ],
            )
          else
            SizedBox(
              // 两栏总共 280 高：够看 6~7 行；再高会把下面的说明/按钮顶出弹窗。
              height: 280,
              child: Row(
                children: <Widget>[
                  Expanded(flex: 5, child: _catalog(context)),
                  const VerticalDivider(width: 1),
                  Expanded(flex: 4, child: _priority(context)),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _catalog(BuildContext context) {
    final q = _search.text.trim().toLowerCase();
    final rows = <Widget>[];
    String? lastGroup;
    for (var i = 0; i < p.options.length; i++) {
      final value = p.valueAt(i);
      final label = p.options[i];
      if (q.isNotEmpty &&
          !label.toLowerCase().contains(q) &&
          !'$value'.toLowerCase().contains(q)) {
        continue;
      }
      final g = _groupOf(i);
      if (g.isNotEmpty && g != lastGroup) {
        rows.add(
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 8, 8, 3),
            child: Text(
              g,
              style: TextStyle(
                fontSize: Zm5Text.captionSm,
                fontWeight: FontWeight.w500,
                color: context.zc.muted,
              ),
            ),
          ),
        );
        lastGroup = g;
      }
      final on = _isChosen(value);
      rows.add(
        ListTile(
          key: ValueKey<String>('order-candidate-$value'),
          dense: true,
          visualDensity: VisualDensity.compact,
          contentPadding: const EdgeInsets.only(left: 8, right: 2),
          title: Text(label, style: const TextStyle(fontSize: Zm5Text.bodySm)),
          trailing: on
              ? Icon(Icons.check, size: 17, color: context.zc.ok)
              : zm5IconButton(
                  tooltip: '加入优先级',
                  icon: Icons.add_circle_outline,
                  size: 18,
                  onPressed: () => _add(value),
                ),
          onTap: on ? null : () => _add(value),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Expanded(
          child: rows.isEmpty
              ? const EmptyState(message: '没有匹配的道具', icon: Icons.search_off)
              : ListView(children: rows),
        ),
      ],
    );
  }

  Widget _priority(BuildContext context) {
    final chosen = _chosen;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (chosen.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 2, 4, 4),
            child: Row(
              children: <Widget>[
                const Spacer(),
                Zm5Button(
                  key: const ValueKey<String>('order-clear'),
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
                  message: '从左边把要许愿的道具加进来',
                  icon: Icons.playlist_add,
                )
              : ReorderableListView.builder(
                  buildDefaultDragHandles: false,
                  padding: const EdgeInsets.only(right: 2),
                  itemCount: chosen.length,
                  onReorderItem: _reorderItem,
                  itemBuilder: (context, i) {
                    final v = chosen[i];
                    return KeyedSubtree(
                      key: ValueKey<String>('order-priority-$v'),
                      child: ListTile(
                        dense: true,
                        visualDensity: VisualDensity.compact,
                        contentPadding: const EdgeInsets.only(
                          left: 4,
                          right: 2,
                        ),
                        leading: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            ReorderableDragStartListener(
                              key: ValueKey<String>('order-drag-$v'),
                              index: i,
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
                            CircleAvatar(
                              radius: 9,
                              child: Text(
                                '${i + 1}',
                                style: const TextStyle(fontSize: 10),
                              ),
                            ),
                          ],
                        ),
                        title: Text(
                          _label(v),
                          style: const TextStyle(fontSize: Zm5Text.bodySm),
                        ),
                        trailing: zm5IconButton(
                          key: ValueKey<String>('order-remove-$v'),
                          tooltip: '移除',
                          icon: Icons.close,
                          size: 16,
                          onPressed: () => _remove(i),
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}
