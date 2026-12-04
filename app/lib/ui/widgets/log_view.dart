import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/logger.dart';
import '../theme.dart';
import 'empty_state.dart';
import 'status_badge.dart';
import 'toast.dart';
import 'zm5_checkbox.dart';
import 'zm5_dropdown.dart';
import 'zm5_icon_button.dart';

/// 日志窗口 —— 本项目的核心界面（DEV.md P1：成败都要在这里看得见）。
///
/// 订阅 [Logger.stream] 实时追加；启动时先把 `Logger.recent()` 渲染一遍。
/// 深浅色跟随主题（控制台风格的等宽字体保留）。
class LogView extends StatefulWidget {
  const LogView({
    super.key,
    required this.logger,
    this.onFullscreen,
    this.onCollapse,
    this.topDivider = true,
  });

  final Logger logger;

  /// 顶上那条分隔线。停靠形态里拖拽手柄上下已经各有一条线（面板顶边 +
  /// 这里），两条一起看是「一条白杠夹一个把手」，很脏 —— 停靠时两条都去掉，
  /// 只留手柄本身（用户 2026-10-30）。全屏形态仍留着（分开工具条与内容）。

  /// 由外层日志面板注入：全屏 / 收起（显示在工具条右侧）。
  final VoidCallback? onFullscreen;
  final VoidCallback? onCollapse;

  /// 是否画顶上那条分隔线（见 [topDivider]）。
  final bool topDivider;

  @override
  State<LogView> createState() => _LogViewState();
}

class _LogViewState extends State<LogView> {
  final List<LogRecord> _lines = <LogRecord>[];
  final ScrollController _scroll = ScrollController();
  StreamSubscription<LogRecord>? _sub;

  // 默认只看「普通(info)及以上」：debug 仍在**记录**（文件/缓冲都有），
  // 只是默认不往眼前刷（开发期需要时可在工具条切到 DEBUG）。
  LogLevel _min = LogLevel.info;
  bool _follow = true;

  static const int _maxLines = 5000;

  /// 在跑的两种瞬时行的位置（用户 2026-11-12）：进度在上、结算在下。
  ///
  /// 键 = `{角色}|{id}` → 在 [_lines] 里的下标。收尾（`*End`）时按角色各删各的；
  /// 结算行先到时排在末尾，进度行后到就**插在它上面**。
  final Map<String, int> _liveSlots = <String, int>{};

  static String _slotKey(LogRecord r) => '${r.live.name}|${r.progressId}';

  /// 合帧刷新用：一批日志攒到下一次 tick 一次性 `setState`（用户 2026-10-20）。
  ///
  /// 以前**每来一条**（哪怕是被级别过滤掉、根本看不见的 debug）都 `setState` +
  /// 自动滚到底 —— 一次刷图几千条明细就把列表反复重建、界面发抖。现在：
  /// ①不可见级别的记录**只入库不重建**；②可见的合并成一次刷新。
  Timer? _flush;

  @override
  void initState() {
    super.initState();
    _lines.addAll(widget.logger.recent());
    _trim();
    _sub = widget.logger.stream.listen((r) {
      if (!mounted) return;
      _upsert(r);
      _trim();
      // 只在这条**可能出现在眼前**时才重建（进行中行是 info 级；级别不够的
      // debug 明细照常入库、供切到 DEBUG 时查看，但不惊动渲染）。
      if (r.level.severity >= _min.severity) _scheduleFlush();
    });
  }

  /// 把 [r] 落进列表：普通行**追加**；「进行中」行（[LogRecord.progressId] 非空）
  /// **原地替换**同 id + 同角色的那条（不追加历史行）。
  ///
  /// `*End` 收尾 → **删掉**对应那条瞬时行（进度行删掉后结算行**不跟着上移**）。
  /// 任务跑完两行一起删，只留引擎写的那一条结果行（用户 2026-11-12）。
  void _upsert(LogRecord r) {
    final id = r.progressId;
    if (id == null) {
      _lines.add(r);
      return;
    }
    final key = _slotKey(r);
    final idx = _findLive(key, id, r.live);
    if (r.ended) {
      if (idx != null) _removeAt(idx);
      return;
    }
    if (idx != null) {
      _lines[idx] = r;
      return;
    }
    // 结算行先到、进度行后到：进度行要插在它**上面**（用户 2026-11-12）。
    if (r.live == LiveKind.progress) {
      final below = _findLive(
          '${LiveKind.settle.name}|$id', id, LiveKind.settle);
      if (below != null) {
        _lines.insert(below, r);
        _shiftSlots(below, 1);
        _liveSlots[key] = below;
        return;
      }
    }
    _lines.add(r);
    _liveSlots[key] = _lines.length - 1;
  }

  /// 找到 [id] 那条指定角色的瞬时行；缓存下标失效时从尾部兜底找。
  int? _findLive(String key, String id, LiveKind kind) {
    final idx = _liveSlots[key];
    if (idx != null && idx < _lines.length) {
      final r = _lines[idx];
      if (r.progressId == id && r.live == kind) return idx;
    }
    _liveSlots.remove(key);
    for (var i = _lines.length - 1; i >= 0; i--) {
      final r = _lines[i];
      if (r.progressId == id && r.live == kind) return i;
    }
    return null;
  }

  void _removeAt(int idx) {
    _lines.removeAt(idx);
    _liveSlots.removeWhere((_, v) => v == idx);
    _shiftSlots(idx + 1, -1);
  }

  /// 把下标 ≥ [from] 的瞬时行位置整体平移 [delta]（插入 / 删除后维护缓存）。
  void _shiftSlots(int from, int delta) {
    for (final k in _liveSlots.keys.toList()) {
      final v = _liveSlots[k]!;
      if (v < from) continue;
      final nv = v + delta;
      if (nv < 0) {
        _liveSlots.remove(k);
      } else {
        _liveSlots[k] = nv;
      }
    }
  }

  void _trim() {
    if (_lines.length > _maxLines) {
      final drop = _lines.length - _maxLines;
      _lines.removeRange(0, drop);
      for (final k in _liveSlots.keys.toList()) {
        final nv = _liveSlots[k]! - drop;
        if (nv < 0) {
          _liveSlots.remove(k);
        } else {
          _liveSlots[k] = nv;
        }
      }
    }
  }

  void _clear() {
    _lines.clear();
    _liveSlots.clear();
  }

  /// 安排一次合帧刷新（同一批里的多条只重建一次）；已排过就直接返回。
  void _scheduleFlush() {
    if (_flush != null) return;
    _flush = Timer(const Duration(milliseconds: 60), () {
      _flush = null;
      if (!mounted) return;
      setState(() {});
      if (_follow) _jumpToEnd();
    });
  }

  @override
  void dispose() {
    _flush?.cancel();
    _sub?.cancel();
    _scroll.dispose();
    super.dispose();
  }

  void _jumpToEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients || !_follow) return;
      _scroll.jumpTo(_scroll.position.maxScrollExtent);
    });
  }

  List<LogRecord> get _visible => _min == LogLevel.debug
      ? _lines
      : _lines.where((l) => l.level.severity >= _min.severity).toList();

  @override
  Widget build(BuildContext context) {
    final lines = _visible;
    // 日志面板**刻意固定**深浅两套配色（不借主题色）：控制台区要和面板外的
    // 表面拉开层次，理由见 `LogPalette`。
    final palette = Theme.of(context).brightness == Brightness.dark
        ? LogPalette.dark
        : LogPalette.light;
    return Container(
      decoration: BoxDecoration(
        color: palette.bg,
        border: widget.topDivider
            ? Border(top: BorderSide(color: Theme.of(context).dividerColor))
            : null,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _toolbar(lines.length),
          Expanded(
            child: lines.isEmpty
                ? const EmptyState(
                    message: '还没有日志',
                    icon: Icons.inbox_outlined,
                  )
                : ListView.builder(
                    controller: _scroll,
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    itemCount: lines.length,
                    itemBuilder: (context, i) => _row(lines[i], palette),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _toolbar(int count) {
    // 窄屏（手机竖屏 411dp）放不下这一排：级别选择 + 条数 + 滚动到底 + 复制 +
    // 清空 + 全屏 ≈ 380px，硬排会 RenderFlex overflow。
    // 窄屏改成**整体可横向滚动**：控件一个都不删（功能不减），只是滑动看全。
    // 宽屏维持原样（含 Spacer 把右侧控件推到边上）。
    return LayoutBuilder(
      builder: (context, c) {
        final narrow = c.maxWidth < 520;
        final row = Row(
          mainAxisSize: narrow ? MainAxisSize.min : MainAxisSize.max,
          children: [
            Text('日志',
                style: TextStyle(fontSize: Zm5Text.caption, color: context.zc.muted)),
            const SizedBox(width: 10),
            Zm5Select<LogLevel>(
              bordered: false,
              minWidth: 110,
              value: _min,
              items: [
                for (final l in LogLevel.values) Zm5Option(l, l.label.trim()),
              ],
              onChanged: (v) => setState(() => _min = v),
            ),
            // Spacer 需要有界宽度，横向滚动里没有，所以窄屏换成固定间距。
            if (narrow) const SizedBox(width: Gaps.md) else const Spacer(),
            Text('$count 条',
                style: TextStyle(fontSize: Zm5Text.micro, color: context.zc.muted)),
            const SizedBox(width: Gaps.md),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Zm5Checkbox(
                  value: _follow,
                  onChanged: (v) => setState(() => _follow = v ?? true),
                ),
                Text('滚动到底',
                    style: TextStyle(fontSize: Zm5Text.caption, color: context.zc.muted)),
              ],
            ),
            zm5IconButton(
              tooltip: '复制全部',
              icon: Icons.copy,
              size: 16,
              onPressed: () async {
                final text = _visible.map((e) => e.line()).join('\n');
                await Clipboard.setData(ClipboardData(text: text));
                // 这里用的是 LayoutBuilder 给的 context，要判它自己的 mounted。
                if (!context.mounted) return;
                showTopToast(context, '已复制 ${_visible.length} 行');
              },
            ),
            const SizedBox(width: Gaps.iconGroup),
            zm5IconButton(
              tooltip: '清空显示',
              icon: Icons.delete_outline,
              size: 16,
              onPressed: () => setState(_clear),
            ),
            if (widget.onFullscreen != null) ...[
              const SizedBox(width: Gaps.iconGroup),
              zm5IconButton(
                tooltip: '全屏日志',
                icon: Icons.open_in_full,
                size: 16,
                onPressed: widget.onFullscreen,
              ),
            ],
            if (widget.onCollapse != null) ...[
              const SizedBox(width: Gaps.iconGroup),
              zm5IconButton(
                tooltip: '收起日志 (Ctrl+`)',
                icon: Icons.keyboard_arrow_down,
                size: 17,
                onPressed: widget.onCollapse,
              ),
            ],
          ],
        );
        if (!narrow) return row;
        return SingleChildScrollView(scrollDirection: Axis.horizontal, child: row);
      },
    );
  }

  Widget _row(LogRecord r, LogPalette palette) {
    final color = logLevelColor(context, r.level);
    // 行内各色也走固定的面板配色（不跟主题）：见 `LogPalette`。
    final clockColor = palette.clock;
    final tagColor = palette.tag;
    final msgColor = palette.msg;
    final errColor = palette.err;
    // 「进行中」行（尚未定稿）：进度行 `[RUN ]`、结算行 `[结算]`，主题语义色，
    // 不显示级别 —— 一看就知道这两行还在动（定稿后按普通行渲染）。
    final inProgress = r.isInProgress;
    final settle = r.isSettle;
    final markerColor = settle ? context.zc.ok : context.zc.info;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 1),
      child: Text.rich(
        TextSpan(
          children: [
            TextSpan(
                text: '${_clock(r.at)} ',
                style: TextStyle(color: clockColor)),
            if (inProgress)
              TextSpan(
                  text: settle ? '[结算] ' : '[RUN ] ',
                  style: TextStyle(
                      color: markerColor, fontWeight: FontWeight.w500))
            else ...[
              TextSpan(
                  text: '[${r.level.label}] ',
                  style: TextStyle(color: color, fontWeight: FontWeight.w500)),
              TextSpan(
                  text: '[${r.tag}] ',
                  style: TextStyle(color: tagColor)),
            ],
            TextSpan(
                text: r.message,
                style: TextStyle(
                    color: r.level == LogLevel.error ? errColor : msgColor)),
          ],
        ),
        style: const TextStyle(
          // 拉丁字母 / 数字保留等宽字体；中文走内嵌字体，保证各平台一致。
          fontFamily: 'Consolas',
          fontFamilyFallback: <String>[kAppFontFamily, 'Menlo', 'monospace'],
          fontSize: Zm5Text.caption,
          height: 1.45,
        ),
      ),
    );
  }

  String _clock(DateTime t) =>
      '${t.hour.toString().padLeft(2, '0')}:'
      '${t.minute.toString().padLeft(2, '0')}:'
      '${t.second.toString().padLeft(2, '0')}';
}
