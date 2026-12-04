import 'package:flutter/material.dart';

import '../tokens.dart';
import 'zm5_icon_button.dart';

/// 一个可选标签（[CompactTabBar] 的入参）。
class CompactTabItem {
  const CompactTabItem({
    required this.key,
    required this.label,
    this.maxWidth = 140,
  });

  /// 稳定 key（选中的判据 + 测试点选用的 Key 后缀）。
  final String key;

  /// 显示文字（通常「名字 · 数量」）。
  final String label;

  /// 单个标签最大宽度：超了省略号（保持细条，别一个标签就吃掉半行）。
  final double maxWidth;
}

/// **紧凑单行 tab 条** —— 与日常页的「二级选择器」同一套（`right_pane._subRow`）：
///
/// ```
/// ‹  极金阵盘 · 5   极土阵盘 · 5   天气阵盘 · 5  ›
/// ```
///
/// * 只占**一行**（`Rows.tabRow`），细条 chip，不换行、不展开；
/// * 内容放不下时**两端箭头翻页**（到头置灰）—— 桌面上横向滚动不好操作，
///   所以不靠滚轮，靠这两颗箭头；
/// * 选中 = 淡色底 + 加粗 + 主题色字，未选 = muted（和日常页二级一致）。
///
/// 用户 2026-10-22：洗练按阵盘 / 法宝 / 翅膀分栏，标签多时不能被挡住，
/// 也不要铺成好几行把列表挤走 —— 就要这种紧凑细条。
class CompactTabBar extends StatefulWidget {
  const CompactTabBar({
    super.key,
    required this.items,
    required this.selectedKey,
    required this.onSelected,
    this.keyPrefix = 'compact-tab',
    this.scrollStep = 120,
  });

  final List<CompactTabItem> items;
  final String? selectedKey;
  final ValueChanged<String> onSelected;

  /// 每个标签的 Key = `<keyPrefix>-<item.key>`；箭头 Key = `<keyPrefix>-arrow-left/right`。
  final String keyPrefix;

  /// 点一次箭头滚多少像素。
  final double scrollStep;

  @override
  State<CompactTabBar> createState() => _CompactTabBarState();
}

class _CompactTabBarState extends State<CompactTabBar> {
  final ScrollController _scroll = ScrollController();

  /// 两端箭头能不能翻（首帧布局完后才知道，所以要单独存状态）。
  bool _canLeft = false;
  bool _canRight = false;

  /// 内容放不下才显示两侧箭头；放得下时箭头不占位（宽度全给标签）。
  ///
  /// 只允许从「不滚动」变「可滚动」（单向），避免箭头出现 → 变窄 → 又放得下 →
  /// 箭头消失的来回抖动。
  bool _scrollable = false;

  @override
  void initState() {
    super.initState();
    // 首帧布局完成前 `hasContentDimensions` 还是 false，布局完再算一次箭头状态。
    WidgetsBinding.instance.addPostFrameCallback((_) => _syncArrows());
  }

  @override
  void didUpdateWidget(covariant CompactTabBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    // 标签清单变了就重新判断要不要箭头（切换洗练对象时可能从多件变少件）。
    if (oldWidget.items.length != widget.items.length) {
      _scrollable = false;
      WidgetsBinding.instance.addPostFrameCallback((_) => _syncArrows());
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _syncArrows() {
    if (!mounted) return;
    final scrollable =
        _scrollable ||
        (_scroll.hasClients &&
            _scroll.position.hasContentDimensions &&
            _scroll.position.maxScrollExtent > 0.5);
    final left = _canScroll(-1);
    final right = _canScroll(1);
    if (scrollable == _scrollable && left == _canLeft && right == _canRight) {
      return;
    }
    setState(() {
      _scrollable = scrollable;
      _canLeft = left;
      _canRight = right;
    });
  }

  bool _canScroll(int dir) {
    if (!_scroll.hasClients) return false;
    final p = _scroll.position;
    if (!p.hasPixels || !p.hasContentDimensions) return false;
    return dir < 0 ? p.pixels > 0.5 : p.maxScrollExtent - p.pixels > 0.5;
  }

  void _scrollBy(int dir) {
    if (!_scroll.hasClients) return;
    final target = (_scroll.offset + widget.scrollStep * dir).clamp(
      0.0,
      _scroll.position.maxScrollExtent,
    );
    _scroll.animateTo(
      target,
      duration: const Duration(milliseconds: 160),
      curve: Curves.easeOut,
    );
  }

  @override
  Widget build(BuildContext context) => NotificationListener<ScrollMetricsNotification>(
    onNotification: (_) {
      _syncArrows();
      return false;
    },
    child: NotificationListener<ScrollNotification>(
      onNotification: (_) {
        _syncArrows();
        return false;
      },
      child: SizedBox(
        height: Rows.tabRow,
        child: Row(
          children: <Widget>[
            if (_scrollable) _arrow(context, -1),
            Expanded(
              child: SingleChildScrollView(
                controller: _scroll,
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: Row(
                  children: <Widget>[
                    for (final it in widget.items) _chip(context, it),
                  ],
                ),
              ),
            ),
            if (_scrollable) _arrow(context, 1),
          ],
        ),
      ),
    ),
  );

  Widget _chip(BuildContext context, CompactTabItem it) {
    final on = it.key == widget.selectedKey;
    final zc = context.zc;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 3),
      child: Tooltip(
        message: it.label,
        child: InkWell(
        key: ValueKey<String>('${widget.keyPrefix}-${it.key}'),
        borderRadius: BorderRadius.circular(Radii.field),
        onTap: () => widget.onSelected(it.key),
        child: Container(
          constraints: BoxConstraints(maxWidth: it.maxWidth),
          padding: const EdgeInsets.fromLTRB(8, 2, 8, 2),
          decoration: BoxDecoration(
            color: on ? zc.info.withValues(alpha: 0.12) : Colors.transparent,
            borderRadius: BorderRadius.circular(Radii.field),
          ),
            child: Text(
              it.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: Zm5Text.bodySm,
                fontWeight: on ? FontWeight.w500 : FontWeight.w400,
                color: on ? zc.info : zc.muted,
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// 两侧翻页箭头（到头置灰）。
  Widget _arrow(BuildContext context, int dir) {
    final can = dir < 0 ? _canLeft : _canRight;
    final zc = context.zc;
    return zm5IconButton(
      key: ValueKey<String>(
        '${widget.keyPrefix}-arrow-${dir < 0 ? 'left' : 'right'}',
      ),
      tooltip: dir < 0 ? '往前翻' : '往后翻',
      icon: dir < 0 ? Icons.chevron_left : Icons.chevron_right,
      size: 18,
      color: can ? zc.muted : zc.muted.withValues(alpha: 0.3),
      onPressed: can ? () => _scrollBy(dir) : null,
    );
  }
}
