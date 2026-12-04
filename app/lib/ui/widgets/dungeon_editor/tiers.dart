part of 'editor.dart';

// ---------------------------------------------------------------- 分层 tabs

/// 档位横排（含左右翻页箭头）。
extension _Tiers on _DungeonRunEditorState {
  Widget _tabStrip<T>(
    BuildContext context, {
    required List<({T value, String label})> items,
    required T selected,
    required ValueChanged<T> onPick,
  }) {
    return SizedBox(
      height: _tabRowH,
      child: Row(
        children: [
          _tierArrow(Icons.chevron_left, '往左翻档位', -1),
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              // 滚动范围/视口变了（首帧布局、窗口改宽）→ 重画两个箭头的可用状态；
              // 滚动**位移**由 `_tierArrow` 里的 ListenableBuilder 管。两条通道各管一段。
              child: NotificationListener<ScrollMetricsNotification>(
                onNotification: (_) {
                  _refreshTierArrows();
                  return false;
                },
                child: SingleChildScrollView(
                  controller: _tierScroll,
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Row(
                    children: [
                      for (final it in items)
                        Padding(
                          padding: widget.compact
                              ? const EdgeInsets.symmetric(
                                  horizontal: 2, vertical: 1)
                              : const EdgeInsets.symmetric(
                                  horizontal: 2, vertical: 3),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(Radii.field),
                            onTap: () => onPick(it.value),
                            child: Container(
                              padding: _tierPad,
                              decoration: BoxDecoration(
                                color: it.value == selected
                                    ? context.zc.info.withValues(alpha: 0.12)
                                    : Colors.transparent,
                                borderRadius:
                                    BorderRadius.circular(Radii.field),
                              ),
                              child: Text(
                                it.label,
                                style: TextStyle(
                                  fontSize: _tierFont,
                                  fontWeight: it.value == selected
                                      ? FontWeight.w500
                                      : FontWeight.w400,
                                  color: it.value == selected
                                      ? context.zc.info
                                      : context.zc.muted,
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          _tierArrow(Icons.chevron_right, '往右翻档位', 1),
        ],
      ),
    );
  }

  /// 档位横排两侧的**翻页箭头**（用户 2026-10-14：档位最多 10 个，右栏一窄右边
  /// 几个就被遮住，而横向拖动是「看不见的渠道」，用户不知道能拖）。
  ///
  /// 选箭头而不是「更多」下拉 / 换行：档位就 10 来个，箭头**常驻可见**、
  /// **到头自动置灰**，一眼就知道「那边还有、这边没得翻了」，窄窗下也能一格一格
  /// 翻到最后（换行会把整块面板顶高；下拉要多点一次才看得见全集）。
  ///
  /// 自己 `ListenableBuilder`：只有这两个按钮跟着滚动重建，档位列表本身不重建。
  Widget _tierArrow(IconData icon, String tooltip, int dir) =>
      ListenableBuilder(
        listenable: _tierScroll,
        builder: (context, _) {
          final can = _canScrollTiers(dir);
          return zm5IconButton(
            key: ValueKey<String>(
                'dungeon-tier-${dir < 0 ? 'left' : 'right'}'),
            tooltip: tooltip,
            icon: icon,
            size: 18,
            color: can ? context.zc.muted : context.zc.muted.withValues(alpha: 0.3),
            onPressed: can ? () => _scrollTiers(dir) : null,
          );
        },
      );

  /// 那边还有档位可翻吗（没得翻 = 置灰）。
  ///
  /// `hasPixels/hasContentDimensions` 先判：**首帧布局之前**位置还没有尺寸，
  /// 直接读 `maxScrollExtent` 会抛 null 断言。
  bool _canScrollTiers(int dir) {
    if (!_tierScroll.hasClients) return false;
    final p = _tierScroll.position;
    if (!p.hasPixels || !p.hasContentDimensions) return false;
    return dir < 0 ? p.pixels > 0.5 : p.maxScrollExtent - p.pixels > 0.5;
  }

  /// 往 [dir] 方向翻大半屏（一次翻到位，不做惯性 —— 点一下给一个确定结果）。
  void _scrollTiers(int dir) {
    if (!_tierScroll.hasClients) return;
    final p = _tierScroll.position;
    if (!p.hasPixels) return;
    final to = (p.pixels + p.viewportDimension * 0.7 * dir)
        .clamp(p.minScrollExtent, p.maxScrollExtent);
    _tierScroll.jumpTo(to);
  }

  /// 星级单元格文案：`★★★`（已达成的星数）；未通关（0）留空。
  String _starsText(int star) =>
      star <= 0 ? '' : List<String>.filled(star, '★').join();
}
