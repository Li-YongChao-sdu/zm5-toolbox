import 'package:flutter/material.dart';

import '../theme.dart';
import 'zm5_icon_button.dart';

/// 搜索入口的固定高度：收起态图标与展开态输入框都压在这条高度里 ——
/// 展开 / 收起**不改变所在行的高度**（用户 2026-10-14 的硬要求）。
const double kSearchEntryHeight = 26;

/// 全程序**统一的搜索入口**（文档：`docs/UI-STYLE.md` §搜索入口）。
///
/// 形态：收起态一个小图标 → 点开**就地**展开一个窄输入框 → 输入框里叉号
/// **常驻**（点了清空关键词并收起）→ 失焦且没词也收起。
///
/// 收在控件里的行为（**别再在各调用方复制第二份** —— 以前日常页 / 关卡表头 /
/// 背包就是三份互不相同的实现）：
/// * 展开 / 收起不改变所在行的高度（[kSearchEntryHeight]）；
/// * 叉号常驻：刚展开就有（原来「没打字就没有叉」= 展开后关不掉）；
/// * 失焦且关键词为空 → 自动收起，把空间还给所在那一行；
/// * Key 统一 `<keyPrefix>-search`（输入框）/ `-search-toggle`（收起态图标）/
///   `-search-clear`（叉号），测试靠它钉住形态。
///
/// **业务由调用方接手**：控件不认识「搜什么」——关键词经 [onChanged] 上抛；
/// 结果怎么显示（浮在内容上的浮层 / 就地过滤）由调用方决定。
class SearchEntry extends StatefulWidget {
  const SearchEntry({
    super.key,
    required this.keyPrefix,
    required this.hint,
    required this.controller,
    required this.open,
    required this.onOpenChanged,
    this.onChanged,
    this.tooltip,
    this.width = 170,
  });

  /// Key 前缀：`daily` / `bag` / `dungeon`。
  final String keyPrefix;

  /// 提示词：既是收起态图标的 tooltip（未给 [tooltip] 时），也是展开后输入框的 hint。
  final String hint;

  /// 收起态图标的 tooltip。不传 = 用 [hint]。
  ///
  /// 什么时候要分开：输入框里那句 hint 必须短（`搜索关卡/大地图`），
  /// 但收起态图标该说清范围（`搜索关卡（本档位）`）—— 别为了统一而丢信息。
  final String? tooltip;

  /// 关键词文本（由调用方持有：结果过滤也要读它）。
  final TextEditingController controller;

  /// 展开态**由调用方持有**：结果浮层 / 就地过滤都要按它判断。
  final bool open;

  /// 展开态变化（点图标展开、点叉号 / 失焦收起）。
  final ValueChanged<bool> onOpenChanged;

  /// 关键词变化；**点叉号会上抛 `''`**（程序化 `clear()` 不会触发输入框的
  /// `onChanged`，所以这里显式补一次）。
  final ValueChanged<String>? onChanged;

  /// 展开后的输入框宽度。默认 170；表头这类还要与列对齐的地方可传更窄的值。
  final double width;

  @override
  State<SearchEntry> createState() => _SearchEntryState();
}

class _SearchEntryState extends State<SearchEntry> {
  final FocusNode _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _focus.addListener(_onFocus);
  }

  @override
  void didUpdateWidget(SearchEntry old) {
    super.didUpdateWidget(old);
    // 调用方把 open 收回去（跳到结果 / 换档位 / 没词失焦）→ 焦点一并放下，
    // 否则软键盘会留在屏幕上（安卓尤其明显）。
    if (old.open && !widget.open && _focus.hasFocus) _focus.unfocus();
  }

  @override
  void dispose() {
    _focus.removeListener(_onFocus);
    _focus.dispose();
    super.dispose();
  }

  /// 失焦且没词才收起（有结果时保持展开，免得点结果那一刻列表先没了）。
  void _onFocus() {
    if (_focus.hasFocus) return;
    if (!widget.open) return;
    if (widget.controller.text.trim().isNotEmpty) return;
    widget.onOpenChanged(false);
  }

  /// 叉号 / 清除：清空关键词 + 收起入口。
  void _clear() {
    widget.controller.clear();
    widget.onChanged?.call('');
    _focus.unfocus();
    widget.onOpenChanged(false);
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.open) {
      return zm5IconButton(
        key: ValueKey<String>('${widget.keyPrefix}-search-toggle'),
        tooltip: widget.tooltip ?? widget.hint,
        icon: Icons.search,
        onPressed: () => widget.onOpenChanged(true),
      );
    }
    return SizedBox(
      width: widget.width,
      height: kSearchEntryHeight,
      child: TextField(
        key: ValueKey<String>('${widget.keyPrefix}-search'),
        controller: widget.controller,
        focusNode: _focus,
        // 展开是新插入的输入框 → autofocus 就地拿焦点（不必等一帧再 request）。
        autofocus: true,
        style: const TextStyle(fontSize: Zm5Text.bodySm),
        // 固定高度 + 只留水平内边距 → 文字与图标垂直居中。
        textAlignVertical: TextAlignVertical.center,
        decoration: InputDecoration(
          isDense: true,
          hintText: widget.hint,
          prefixIcon: const Icon(Icons.search, size: 15),
          prefixIconConstraints:
              const BoxConstraints(minWidth: 22, minHeight: 22),
          suffixIcon: zm5IconButton(
            key: ValueKey<String>('${widget.keyPrefix}-search-clear'),
            tooltip: '清除',
            icon: Icons.close,
            size: 15,
            onPressed: _clear,
          ),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(Radii.field),
          ),
          contentPadding: const EdgeInsets.symmetric(horizontal: Gaps.sm),
        ),
        onChanged: widget.onChanged,
      ),
    );
  }
}
