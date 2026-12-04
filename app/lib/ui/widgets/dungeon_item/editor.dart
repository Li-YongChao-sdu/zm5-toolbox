import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../services/dungeon_item_ui.dart';
import '../../../tasks/task.dart' show DailyContext;
import '../../theme.dart';
import '../empty_state.dart';
import '../energy_exchange.dart';
import '../hint_icon.dart';
import '../param_dialog_shell.dart';
import '../section_header.dart';
import '../zm5_button.dart';
import '../zm5_count_field.dart';
import '../zm5_dropdown.dart';
import '../zm5_icon_button.dart';
import '../zm5_switch.dart';
import 'material_dialog.dart';

/// 「刷图项」配置编辑器（`TaskParamKind.custom` + `editor: 'dungeonItem'`）。
///
/// 一次刷图 = 一个项（主线 / 精英 / …）：**模式 + 材料处理一行** + **关卡表**
/// （关卡 / 次数 / 扫荡 / 隐藏关，列按任务有就显示，弹窗宽 = 表格内容宽）。
///
/// * **没有复选框**（用户 2026-11-03）：选不选这一关 = 次数框里有没有数；
/// * **硬门槛不过才禁填**：判据是**能不能进**（等阶 / 前置 / 进入道具），
///   不是**通没通关** —— 已解锁未通关 = 首通，本来就是拿来挑战的
///   （用户 2026-11-03 十轮纠正二轮口径：二轮误用「已通关」当锁，
///   首通关全被置灰没法配；扫荡另按官方表三条件 + 未通关不放开）；
/// * 「道具消耗」不再给界面（数据结构 `cfg.consumptions` 保留，运行仍生效）；
///   整条 item 的执行细节（怎么跑一场）以「刷图设置」为唯一来源。
///
/// [forRun] 决定两种上限口径（需求 2）：
/// * true（`▶ 运行`）→ 按**今日剩余**收口；
/// * false（`+ 加入方案` / 编辑步骤）→ 按**每日免费上限**收口。
class DungeonItemEditor extends StatefulWidget {
  const DungeonItemEditor({
    super.key,
    required this.ctx,
    required this.item,
    required this.config,
    required this.onChanged,
    required this.forRun,
  });

  final DailyContext ctx;
  final DungeonItem item;

  /// 当前配置（弹窗壳持有的那份 cfg map，键 = 模式 / levels / material / consumptions）。
  final Map<String, Object?> config;
  final ValueChanged<Map<String, Object?>> onChanged;
  final bool forRun;

  @override
  State<DungeonItemEditor> createState() => _DungeonItemEditorState();
}

/// 关卡表滚动区里的一行：小节标题（大地图名）或关卡行。
sealed class _Line {
  const _Line();
}

class _AreaLine extends _Line {
  const _AreaLine(this.name);
  final String name;
}

class _LevelLine extends _Line {
  const _LevelLine(this.level);
  final DungeonItemLevel level;
}

// ----------------------------------------------------------------- 列宽
// 弹窗宽 = 各列之和（紧凑纤细，不留大块空白 —— 用户 2026-11-03 三轮）。

/// 关卡名列的**最小**宽度（名字再短也占这么宽，表头「关卡」与左侧留白才不挤）。
///
/// 实际宽度由 [_nameColWidthOf] 按这一项最长的关卡名实测决定（用户 2026-11-12：
/// 写死一个数总会碰上刚好更长的那一关）。
const double _colName = 148;

/// 名字列的宽度上限：再长的名字就省略号 + 悬停看全名，弹窗不能无限变宽。
const double _colNameMax = 300;
const double _colTimes = 76;
const double _colSweep = 56;
const double _colHidden = 64;

/// 九宫塔「精英」开关列（普通层行上切换打精英层）。
const double _colElite = 56;

/// **精英专用**的「剩余」列：这一关今日还剩几次（用户 2026-11-03 八轮）。
/// 精英是逐关计次（每日 2 次），填次数时最需要看着剩余填。
const double _colRemain = 48;

/// 次数列与扫荡 / 隐藏关列之间的间隔（五轮：两块挤在一起不好看）。
const double _colGap = 14;

/// 紧挨着的开关列（精英 / 扫荡）之间的小间隔（用户 2026-11-09：两个控件贴在一起）。
const double _toggleGap = 6;

/// 配置弹窗的**内容宽**：弹窗左右 padding + 行左右 padding + 各列之和。
/// [sweep] / [hidden] = 这一项有没有「扫荡 / 隐藏关」列（按行事实）；
/// [remain] = 有没有「剩余」列（精英有，用户 2026-11-03 八轮）。
/// [nameWidth] = 关卡名列的实测宽（见 [_nameColWidthOf]）。
double dungeonItemDialogWidthFor({
  required bool sweep,
  required bool hidden,
  bool remain = false,
  bool elite = false,
  double nameWidth = _colName,
}) =>
    16 * 2 +
    8 * 2 +
    nameWidth +
    _colTimes +
    (remain ? _colRemain : 0) +
    (elite ? _toggleGap + _colElite : 0) +
    (sweep ? _toggleGap + _colSweep : 0) +
    (hidden ? _colGap + _colHidden : 0);

/// 关卡名列的**实测宽度**：按这一项最长的关卡名量（用内嵌字体，与表格里的
/// `Text` 同字号），夹在 `[_colName, _colNameMax]`。
///
/// 只量**表格里真会出现的行**：九宫塔的精英层不单独列出，量它只会把表撑宽。
double _nameColWidthOf(Iterable<DungeonItemLevel> rows) {
  const style = TextStyle(
    fontSize: Zm5Text.body,
    fontFamily: kAppFontFamily,
    fontFamilyFallback: kCjkFontFallback,
  );
  var widest = 0.0;
  for (final r in rows) {
    if (r.isEliteNineTower) continue;
    final tp = TextPainter(
      text: TextSpan(text: r.name, style: style),
      maxLines: 1,
      textDirection: TextDirection.ltr,
    )..layout();
    widest = math.max(widest, tp.width);
  }
  // +12 = 字形侧边距 + 单元格右缘余量，免得最后一两个字被省略号抢走。
  return (widest + 12).clamp(_colName, _colNameMax);
}

/// 量某个刷图项配置弹窗该多宽（先算行事实；配置表读不出 → 只按基础三列）。
double dungeonItemDialogWidth(DailyContext ctx, DungeonItem item) {
  var rows = const <DungeonItemLevel>[];
  try {
    rows = dungeonItemLevels(ctx, item);
  } on Object {
    rows = const <DungeonItemLevel>[];
  }
  return dungeonItemDialogWidthFor(
    nameWidth: _nameColWidthOf(rows),
    sweep: rows.any((r) => r.sweepable),
    hidden: rows.any((r) => r.hasExtra),
    remain: _showsRemain(item),
    elite: rows.any((r) => r.eliteId != null),
  );
}

/// 「剩余」列只在**精英**出现（用户 2026-11-03 八轮：仅精英加一列）。
bool _showsRemain(DungeonItem item) => item.flavor == DungeonItemFlavor.elite;

class _DungeonItemEditorState extends State<DungeonItemEditor> {
  late DungeonItemCfg _cfg;
  List<DungeonItemLevel> _rows = const <DungeonItemLevel>[];

  /// 最近一次自己发出去的配置（父级会把它原样传回来）。
  Map<String, Object?>? _lastSent;

  /// 当前可选的模式（整项全部通关后「一键通关」会被隐藏）。
  List<DungeonItemMode> _modes = const <DungeonItemMode>[];
  late final ScrollController _bodyV = ScrollController();

  Object? Function(String)? get _tables => widget.ctx.tables;

  @override
  void initState() {
    super.initState();
    _loadConfig();
  }

  @override
  void didUpdateWidget(covariant DungeonItemEditor old) {
    super.didUpdateWidget(old);
    // **别在每次重建时重读整张关卡表**（用户 2026-11-12：配置界面打字卡顿）：
    // 父级每敲一个字 / 拨一下开关都会重建，`dungeonItemLevels` 要重新解析配置表，
    // 100 多关的表一秒跑十几次就卡了。行事实只跟 (存档, 刷图项) 有关；配置本身
    // 若就是自己刚发出去的那份，也没必要回读。
    if (identical(old.ctx, widget.ctx) &&
        identical(old.item, widget.item) &&
        identical(widget.config, _lastSent)) {
      return;
    }
    _loadConfig();
  }

  /// 读配置 + 行事实 + 可选模式；老九宫塔配置在这里折叠成「精英」开关。
  void _loadConfig() {
    final parsed = DungeonItemCfg.fromRaw(widget.config);
    final migrated = migrateNineTowerCfg(widget.ctx, widget.item, parsed);
    _cfg = migrated;
    _reloadRows();
    var next = _normalizeExchange(_cfg);
    // 兑换已开但还没选关：只有**恰好一关**填了次数时自动选它，否则留给用户点。
    if (next.mode == DungeonItemMode.custom &&
        next.exchangeActive &&
        next.exchangeMid == null) {
      final picked = <int>[
        for (final e in next.levels.entries)
          if (e.value.selected) e.key,
      ];
      if (picked.length == 1) next = next.withExchangeMid(picked.first);
    }
    _cfg = next;
    if (!identical(next, parsed)) {
      // 迁移 / 规范化：把配置写回一次（内容不变不会循环）。
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _emit();
      });
    }
  }

  @override
  void dispose() {
    _bodyV.dispose();
    super.dispose();
  }

  void _reloadRows() {
    try {
      _rows = dungeonItemLevels(widget.ctx, widget.item);
    } on Object {
      _rows = const <DungeonItemLevel>[];
    }
    _modes = dungeonItemModesFor(
      widget.ctx,
      widget.item,
      levels: _rows,
      forRun: widget.forRun,
    );
    if (_modes.isNotEmpty && !_modes.contains(_cfg.mode)) {
      _cfg = _cfg.withMode(_modes.first);
    }
  }

  void _emit() {
    final map = _cfg.toMap();
    _lastSent = map;
    widget.onChanged(map);
  }

  void _setMode(DungeonItemMode m) {
    setState(() => _cfg = _normalizeExchange(_cfg.withMode(m)));
    _emit();
  }

  void _setTimes(int mid, int times) {
    final old = _cfg.levelOf(mid);
    setState(() => _cfg = _cfg.withLevel(mid, old.copyWith(times: times)));
    _emit();
  }

  void _setFlag(
    int mid, {
    bool? sweep,
    bool? hidden,
    bool? elite,
  }) {
    final old = _cfg.levelOf(mid);
    // 打开这些开关**不再顺手改次数**（用户 2026-11-12）：想填几就填几，
    // 0 = 这一关这次不打；扫荡也一样，不让它替用户决定跑几次。
    setState(
      () => _cfg = _cfg.withLevel(
        mid,
        old.copyWith(sweep: sweep, hidden: hidden, elite: elite),
      ),
    );
    _emit();
  }

  @override
  Widget build(BuildContext context) {
    final zc = context.zc;
    if (_rows.isEmpty) {
      return const EmptyState(
        message: '配置表里没有这个玩法的关卡',
        icon: Icons.info_outline,
      );
    }
    final lines = <_Line>[];
    String? last;
    final isOrnament = _cfg.mode == DungeonItemMode.ornament;
    for (final r in _rows) {
      // 九宫塔精英层不再单独列出（由普通层的「精英」开关进入）。
      if (r.isEliteNineTower) continue;
      // 刷饰品模式：表里只列有隐藏图的关。
      if (isOrnament && !r.hasExtra) continue;
      // 地图分组名叫不出来（表里没这一档）→ 不画小节头（用户 2026-11-12）。
      if (r.areaName.isNotEmpty && r.areaName != last) {
        lines.add(_AreaLine(r.areaName));
        last = r.areaName;
      }
      lines.add(_LevelLine(r));
    }
    // 列按任务有就显示（用户 2026-11-03 二轮）：主线只有「隐藏关」，能扫荡的项
    // 只有「扫荡」—— 都由行事实驱动，不写死 flavor。
    final showSweep = !isOrnament && _rows.any((r) => r.sweepable);
    // 刷饰品强制走隐藏支线（target 已固定 hidden=true），不显示隐藏列开关。
    final showHidden = !isOrnament && _rows.any((r) => r.hasExtra);
    final showRemain = _showsRemain(widget.item);
    final showElite = !isOrnament && _rows.any((r) => r.eliteId != null);
    // 一键通关 / 补强化石 / 养心法 / 支线：选关由模式自己算，**整张表隐藏**
    // （用户 2026-11-11：不要置灰，直接把位置让给「通关到 / 通到哪里」）。
    final showTable = _cfg.mode == DungeonItemMode.custom || isOrnament;
    final isMainClearAll =
        widget.item.flavor == DungeonItemFlavor.main &&
        _cfg.mode == DungeonItemMode.clearAll;
    final isNineTowerUnlock =
        widget.item.type == 'dungeon_nine_tower' &&
        _cfg.mode == DungeonItemMode.unlockNext;

    return Column(
      key: const ValueKey<String>('dungeon-item-editor'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        _modeRow(zc),
        if (isMainClearAll) _stopAtRow(zc, label: '通关到'),
        if (isNineTowerUnlock) _stopAtRow(zc, label: '通到哪里'),
        if (showTable) ...<Widget>[
          const SizedBox(height: Gaps.xs),
          _headRow(zc, showSweep, showHidden, showRemain, showElite),
          const SizedBox(height: 2),
          Flexible(
            child: Container(
              decoration: BoxDecoration(
                border: Border.all(color: Theme.of(context).dividerColor),
                borderRadius: BorderRadius.circular(Radii.field),
              ),
              child: ListView.builder(
                controller: _bodyV,
                padding: EdgeInsets.zero,
                itemCount: lines.length,
                itemBuilder: (context, i) {
                  final l = lines[i];
                  return switch (l) {
                    _AreaLine(:final name) => _areaHeader(zc, name),
                    _LevelLine(:final level) => _levelRow(
                      context,
                      level,
                      showSweep,
                      showHidden,
                      showRemain,
                      showElite,
                    ),
                  };
                },
              ),
            ),
          ),
        ],
      ],
    );
  }

  /// 一键通关的终点（主线「通关到」/ 九宫塔「通到哪里」）—— 放在模式行下面，
  /// 不再藏进设置齿轮（用户 2026-11-11）。
  Widget _stopAtRow(Zm5Colors zc, {required String label}) => Padding(
    padding: const EdgeInsets.only(bottom: Gaps.xs),
    child: Row(
      children: <Widget>[
        Text(
          label,
          style: TextStyle(fontSize: Zm5Text.bodySm, color: zc.muted),
        ),
        const SizedBox(width: Gaps.sm),
        // 按当前选项文字收缩（用户 2026-11-12：「通到底」不该占满整行）；
        // 用 Flexible 而不是 Expanded —— 后者会把框强行拉到整行宽。
        Flexible(
          child: Zm5Select<int>(
            key: const ValueKey<String>('dungeon-item-stop-at'),
            value: _cfg.stopAt ?? 0,
            items: <Zm5Option<int>>[
              const Zm5Option<int>(0, '通到底'),
              // 九宫塔的精英层只能由普通层「精英」开关进入，不作为终点选项。
              for (final r in _rows)
                if (!r.isEliteNineTower) Zm5Option<int>(r.id, r.name),
            ],
            onChanged: (v) {
              setState(() => _cfg = _cfg.withStopAt(v == 0 ? null : v));
              _emit();
            },
            // 九宫塔的终点名比「通到底」长得多（「第 12 层（需战力 75w）」），
            // 触发框和弹出菜单都放宽一点，名字才不会被省略号吃掉（用户 2026-11-12）。
            minWidth: 140,
            maxWidth: 360,
            fitContent: true,
          ),
        ),
      ],
    ),
  );

  // --------------------------------------------------------------- 模式行

  /// **模式 + 设置 + 材料处理一行**（用户 2026-11-09 统一）：
  /// `模式 [下拉] [齿轮] [?] [材料处理]`（材料处理紧跟在设置簇右侧）。
  ///
  /// * 单模式项**不画下拉**（没有可选余地，摆着只占地方）；
  /// * 设置齿轮只在当前模式**真有可配项**时出现：
  ///   主线 / 精英（只留最高战力装备、通关到）/ 九宫塔一键通关（通关到）；
  /// * 材料处理只有主线 / 精英有；
  /// * 问号点开看当前模式的说明。
  Widget _modeRow(Zm5Colors zc) {
    final multi = _modes.length > 1;
    final hasSettings = _modeHasSettings;
    if (!multi && !hasSettings && !widget.item.material) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: Gaps.xs),
      child: Row(
        children: <Widget>[
          if (multi) ...<Widget>[
            Text(
              '模式',
              style: TextStyle(fontSize: Zm5Text.bodySm, color: zc.muted),
            ),
            const SizedBox(width: Gaps.sm),
            Zm5Select<DungeonItemMode>(
              key: const ValueKey<String>('dungeon-item-mode'),
              value: _cfg.mode,
              items: <Zm5Option<DungeonItemMode>>[
                for (final m in _modes)
                  Zm5Option<DungeonItemMode>(m, dungeonItemModeLabel(m)),
              ],
              onChanged: _setMode,
              minWidth: 96,
              maxWidth: 160,
              fitContent: true,
            ),
            // 设置齿轮紧挨模式下拉框（用户 2026-11-09）。
            if (hasSettings) ...<Widget>[
              const SizedBox(width: Gaps.xs),
              zm5IconButton(
                key: const ValueKey<String>('dungeon-item-settings'),
                tooltip: '设置',
                icon: Zm5Icons.settings,
                onPressed: _openModeSettings,
              ),
            ],
            HintIcon(dungeonItemModeHint(_cfg.mode)),
          ]
          else if (hasSettings) ...<Widget>[
            zm5IconButton(
              key: const ValueKey<String>('dungeon-item-settings'),
              tooltip: '设置',
              icon: Zm5Icons.settings,
              onPressed: _openModeSettings,
            ),
            const SizedBox(width: Gaps.xs),
          ],
          // 材料处理**紧跟设置 / 问号**（用户 2026-11-12）：贴着左边这一簇放，
          // 间距比「齿轮 ↔ 问号」略大一点，不再用 Spacer 顶到弹窗最右边。
          if (widget.item.material) ...<Widget>[
            if (multi || hasSettings) const SizedBox(width: Gaps.sm),
            Zm5Button(
              key: const ValueKey<String>('dungeon-item-material'),
              label: '材料处理',
              kind: Zm5ButtonKind.secondary,
              onPressed: _editMaterial,
            ),
          ],
        ],
      ),
    );
  }

  /// 自定义 + 兑换时的**选关**（表格次数列这时是单选开关）。
  void _setExchangeMid(int mid) {
    final picked = _cfg.exchangeMid == mid;
    setState(() => _cfg = _cfg.withExchangeMid(picked ? null : mid));
    _emit();
  }

  /// 当前模式能不能配「时光能量换次数」：模式在名单里，且关卡组有兑换行。
  bool get _hasEnergyExchange {
    if (!dungeonItemModeAllowsExchange(widget.item, _cfg.mode)) return false;
    try {
      return dungeonItemHasEnergyExchange(_tables, _rows.map((r) => r.id));
    } on Object {
      return false;
    }
  }

  /// 把兑换相关配置收口成合法形状：模式不支持 → 全清；自定义的选关不在表里 → 清掉。
  DungeonItemCfg _normalizeExchange(DungeonItemCfg cfg) {
    if (!dungeonItemModeAllowsExchange(widget.item, cfg.mode)) {
      return cfg
          .withExchangeFull(false)
          .withExchangeTimes(0)
          .withExchangeMid(null);
    }
    if (cfg.mode != DungeonItemMode.custom) {
      return cfg.withExchangeMid(null);
    }
    // 自定义：表格里只留**一关**参与兑换（选关是单选）。
    if (cfg.exchangeMid != null &&
        !_rows.any((r) => r.id == cfg.exchangeMid && !r.isEliteNineTower)) {
      return cfg.withExchangeMid(null);
    }
    return cfg;
  }

  /// 当前模式有没有「模式专属设置」（用户 2026-11-10：九宫塔改为
  /// 一键通关的「通关到」，随模式出现）。
  bool get _modeHasSettings {
    // 时光能量换次数：表里有对应行才给这个开关（用户 2026-11-11）。
    if (_hasEnergyExchange) return true;
    // 「保留装备数量」只有神兽森林有（用户 2026-11-11）。
    if (widget.item.type == 'dungeon_pet_forest') return true;
    // 「只留最高战力装备」只有主线 / 精英用得上（用户 2026-11-11）：
    // 其余玩法不需要这件设置，刷饰品改为每局自动清包、也不再有开关。
    if (widget.item.flavor == DungeonItemFlavor.main ||
        widget.item.flavor == DungeonItemFlavor.elite) {
      if (_cfg.mode == DungeonItemMode.custom ||
          _cfg.mode == DungeonItemMode.clearAll) {
        return true;
      }
    }
    if (widget.item.type == 'dungeon_ten_yama') {
      return _cfg.mode == DungeonItemMode.heartMethod;
    }
    if (widget.item.type == 'dungeon_nine_tower') {
      return _cfg.mode == DungeonItemMode.unlockNext;
    }
    // 天树王：每次任务后自动分解紫及以下的散装羽毛（用户 2026-11-18）。
    if (widget.item.type == 'dungeon_tree_king') return true;
    return false;
  }

  /// 模式设置弹窗：只放当前模式真正用得上的那几项，保存后一次性写回配置。
  ///
  /// 「通关到 / 通到哪里」不在这里 —— 已移到模式行下方（用户 2026-11-11）。
  Future<void> _openModeSettings() async {
    var keepBest = _cfg.keepBestEquipment;
    var sellDropped = _cfg.sellDroppedEquipment;
    var keepCount = _cfg.keepEquipmentCount;
    var exchangeFull = _cfg.exchangeFull;
    var exchangeTimes = _cfg.exchangeTimes;
    var sellFullHeart = _cfg.sellFullHeartMats;
    var sellWeakFeathers = _cfg.sellWeakFeathers;
    final hasExchange = _hasEnergyExchange;
    final saved = await showTaskParamDialog(
      context,
      title: '${dungeonItemModeLabel(_cfg.mode)}设置',
      okLabel: '保存',
      initial: const <String, Object?>{},
      // 弹窗**按内容宽度收**（用户 2026-11-12：设置项就一两行，
      // 固定 280 以上会在一行中间空出一大片）。
      minWidth: 240,
      maxWidth: 320,
      dense: true,
      bodyScrollable: false,
      body: (c, _, setD) {
        // 「只留最高战力装备」只有主线 / 精英的自定义、一键通关有
        // （用户 2026-11-11：其余玩法不需要；刷饰品改为每局自动清包）。
        final isKeepEquip =
            (widget.item.flavor == DungeonItemFlavor.main ||
                widget.item.flavor == DungeonItemFlavor.elite) &&
            (_cfg.mode == DungeonItemMode.custom ||
                _cfg.mode == DungeonItemMode.clearAll);
        final isPetForest = widget.item.type == 'dungeon_pet_forest';
        final isHeartMethod =
            widget.item.type == 'dungeon_ten_yama' &&
            _cfg.mode == DungeonItemMode.heartMethod;
        final isTreeKing = widget.item.type == 'dungeon_tree_king';
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            if (isKeepEquip) ...<Widget>[
              Zm5SwitchTile(
                key: const ValueKey<String>('dungeon-item-keep-equipment'),
                title: Row(
                  children: <Widget>[
                    const Text('只留最高战力装备'),
                    const SizedBox(width: Gaps.xs),
                    const HintIcon('每轮后按部位和种类分组，组内只留最高战力一件，跨组不比较；含装备和饰品，称号除外'),
                  ],
                ),
                value: keepBest,
                onChanged: (v) => setD(() {
                  keepBest = v;
                  // 与「出售掉落装备」互斥（用户 2026-11-11）。
                  if (v) sellDropped = false;
                }),
              ),
              Zm5SwitchTile(
                key: const ValueKey<String>('dungeon-item-sell-dropped'),
                title: Row(
                  children: <Widget>[
                    const Text('出售掉落装备'),
                    const SizedBox(width: Gaps.xs),
                    const HintIcon(
                      '每轮后把背包里的装备全部卖掉（含饰品，称号除外）；'
                      '与「只留最高战力装备」二选一',
                    ),
                  ],
                ),
                value: sellDropped,
                onChanged: (v) => setD(() {
                  sellDropped = v;
                  if (v) keepBest = false;
                }),
              ),
            ],
            if (isPetForest)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: Gaps.xs),
                child: Row(
                  children: <Widget>[
                    const Text('保留装备数量'),
                    const SizedBox(width: Gaps.xs),
                    const HintIcon(
                      '每轮后清背包，只按部位分组，每个部位只留战力最高的前 N 件'
                      '（神兽森林的装备没有系列）；0 = 全部卖掉；锁定和称号不动',
                    ),
                    const Spacer(),
                    SizedBox(
                      width: 64,
                      child: Zm5CountField(
                        key: const ValueKey<String>('dungeon-item-keep-count'),
                        value: keepCount,
                        max: 999,
                        onChanged: (v) => setD(() => keepCount = v),
                      ),
                    ),
                  ],
                ),
              ),
            if (hasExchange)
              // 时光能量兑换：`时光能量兑换次数 ? [框] [换满]` 一行
              // （用户 2026-11-12 的「紧凑两件套」，与任务弹窗同一个控件）。
              Padding(
                padding: const EdgeInsets.symmetric(vertical: Gaps.xs),
                child: EnergyExchangeRow(
                  times: exchangeTimes,
                  onTimes: (v) => setD(() => exchangeTimes = v),
                  full: exchangeFull,
                  onFull: (v) => setD(() => exchangeFull = v),
                  timesKey: const ValueKey<String>(
                    'dungeon-item-exchange-times',
                  ),
                  fullKey: const ValueKey<String>('dungeon-item-exchange-full'),
                  hint: '免费次数跑完后，再用时光能量多换几次：填几就换几次，0 = 不换；'
                      '开「换满」= 一路换到本周额度 / 能量用完（不看次数）',
                ),
              ),
            if (isHeartMethod)
              Zm5SwitchTile(
                key: const ValueKey<String>('dungeon-item-sell-full-heart'),
                title: Row(
                  children: <Widget>[
                    const Text('自动出售已满心法材料'),
                    const SizedBox(width: Gaps.xs),
                    const HintIcon(
                      '只卖吃满品阶、且别的品阶不再需要的材料；'
                      '下一品还没解锁时，能炼的最高品阶材料留着冲炉',
                    ),
                  ],
                ),
                value: sellFullHeart,
                onChanged: (v) => setD(() => sellFullHeart = v),
              ),
            if (isTreeKing)
              Zm5SwitchTile(
                key: const ValueKey<String>('dungeon-item-sell-weak-feathers'),
                title: Row(
                  children: <Widget>[
                    const Text('自动出售低级羽毛'),
                    const SizedBox(width: Gaps.xs),
                    const HintIcon(
                      '每次任务后把背包里紫色（史诗）及以下的散装羽毛全部分解；'
                      '品质更高的、锁定和已镶嵌的羽毛不动',
                    ),
                  ],
                ),
                value: sellWeakFeathers,
                onChanged: (v) => setD(() => sellWeakFeathers = v),
              ),
          ],
        );
      },
    );
    if (saved == null || !mounted) return;
    setState(
      () => _cfg = _normalizeExchange(
        _cfg
            .withKeepBestEquipment(keepBest)
            .withSellDroppedEquipment(sellDropped)
            .withKeepEquipmentCount(keepCount)
            .withExchangeFull(exchangeFull)
            .withExchangeTimes(exchangeTimes)
            .withSellFullHeartMats(sellFullHeart)
            .withSellWeakFeathers(sellWeakFeathers),
      ),
    );
    _emit();
  }

  Future<void> _editMaterial() async {
    final p = await MaterialDealDialog.show(
      context,
      tables: _tables,
      initial: _cfg.material,
    );
    if (p == null || !mounted) return;
    setState(() => _cfg = _cfg.withMaterial(p));
    _emit();
  }

  // --------------------------------------------------------------- 表格

  /// 表头与数据行走同一个 `Row` 结构，天然对齐；列宽见文件顶部的常量。

  Widget _headRow(
    Zm5Colors zc,
    bool showSweep,
    bool showHidden,
    bool showRemain,
    bool showElite,
  ) {
    Widget c(double w, String t) => SizedBox(
      width: w,
      child: Text(
        t,
        // 表头与下面的数字 / 开关**居中对齐**（用户 2026-11-12）：
        // 数据列都是居中摆的，表头贴左会看着错位。
        textAlign: TextAlign.center,
        style: TextStyle(
          fontSize: Zm5Text.captionSm,
          color: zc.muted,
          fontWeight: FontWeight.w500,
        ),
      ),
    );
    // 自定义 + 兑换：次数列变成「选关」列（单选开关，用户 2026-11-11）。
    final picking = _cfg.mode == DungeonItemMode.custom && _cfg.exchangeActive;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Row(
        children: <Widget>[
          const Expanded(child: Text('')),
          c(_colTimes, picking ? '选关' : '次数'),
          if (showRemain) c(_colRemain, '剩余'),
          if (showElite) ...<Widget>[
            const SizedBox(width: _toggleGap),
            c(_colElite, '精英'),
          ],
          if (showSweep) ...<Widget>[
            const SizedBox(width: _toggleGap),
            c(_colSweep, '扫荡'),
          ],
          if (showHidden) ...<Widget>[
            const SizedBox(width: _colGap),
            c(_colHidden, '隐藏关'),
          ],
        ],
      ),
    );
  }

  Widget _areaHeader(Zm5Colors zc, String name) => Padding(
    padding: const EdgeInsets.fromLTRB(8, 4, 8, 2),
    child: SectionHeader(name),
  );

  Widget _levelRow(
    BuildContext context,
    DungeonItemLevel r,
    bool showSweep,
    bool showHidden,
    bool showRemain,
    bool showElite,
  ) {
    final zc = context.zc;
    final cfg = _cfg.levelOf(r.id);
    // 「精英」开关打开时，门槛 / 剩余 / 次数上限都按实际要打的精英层算。
    var target = r;
    if (cfg.elite && r.eliteId != null) {
      for (final e in _rows) {
        if (e.id == r.eliteId) {
          target = e;
          break;
        }
      }
    }
    // 只有**真跑**时才按硬门槛（等阶 / 前置 / 进入道具）锁行（用户 2026-11-04：
    // 加入 / 编辑方案时前面的步骤可能先把地图打通，配置时一律放开 —— 隐藏关也不拦）；
    // 「已解锁未通关」是首通，照样能填次数去挑战（用户 2026-11-03 十轮）。
    final gated = target.gateReason.isNotEmpty;
    var locked = gated && widget.forRun;
    // 刷饰品单图限制：已在某关填了次数，其他关次数框禁用（先清空才能换图）。
    if (_cfg.mode == DungeonItemMode.ornament &&
        cfg.times == 0 &&
        _cfg.levels.values.any((c) => c.times > 0)) {
      locked = true;
    }

    final inputMax = dungeonItemLevelInputMax(
      widget.ctx,
      widget.item,
      _cfg,
      target,
      // 加入 / 编辑方案时只按每日上限，不看今日剩余（今天刷完也照样能排方案）。
      forRun: widget.forRun,
    );
    final picking = _cfg.mode == DungeonItemMode.custom && _cfg.exchangeActive;
    final picked = _cfg.exchangeMid == r.id;
    return Container(
      key: ValueKey<String>('dungeon-item-level-${r.id}'),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(color: Theme.of(context).dividerColor, width: 0.5),
        ),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Tooltip(
              // 名字悬浮（安卓长按）看**通关要求全文**（用户 2026-11-09）。
              message: '通关要求：${r.requirements}',
              child: Text(
                r.name,
                style: TextStyle(
                  fontSize: Zm5Text.body,
                  color: locked ? zc.muted : null,
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
          SizedBox(
            width: _colTimes,
            child: picking
                ? (locked
                      ? Text(
                          '—',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: Zm5Text.caption,
                            color: zc.muted,
                          ),
                        )
                      // 无文案开关（用户 2026-11-12）：列头已写「选关」，
                      // 开关本身再叠一个字只会把行挤窄。
                      : Center(
                          child: Tooltip(
                            message: picked
                                ? '已选：这次只跑这一关，免费次数用完再换'
                                : '选这一关兑换次数',
                            child: Zm5Switch(
                              switchKey: ValueKey<String>(
                                'dungeon-item-pick-${r.id}',
                              ),
                              value: picked,
                              width: 34,
                              height: 22,
                              onChanged: (_) => _setExchangeMid(r.id),
                            ),
                          ),
                        ))
                : locked
                ? Text(
                    '—',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: Zm5Text.caption,
                      color: zc.muted,
                    ),
                  )
                : Zm5CountField(
                    key: ValueKey<String>('dungeon-item-times-${r.id}'),
                    value: cfg.times,
                    max: inputMax,
                    onChanged: (v) => _setTimes(r.id, v),
                  ),
          ),
          if (showRemain)
            SizedBox(
              key: ValueKey<String>('dungeon-item-remain-${r.id}'),
              width: _colRemain,
              child: _remainCell(zc, target),
            ),
          if (showElite) ...<Widget>[
            const SizedBox(width: _toggleGap),
            SizedBox(
              width: _colElite,
              // 表格里用小开关（用户 2026-11-12：扫荡列原本就是这个样式，
              // 文字在框里的简洁开关放表格里反而不如它清楚）。
              child: r.eliteId != null && !locked
                  ? Center(
                      child: Tooltip(
                        message: cfg.elite ? '已打开：这一层打精英关卡' : '打开后这一层打对应的精英关卡',
                        child: Zm5Switch(
                          switchKey: ValueKey<String>(
                            'dungeon-item-elite-${r.id}',
                          ),
                          value: cfg.elite,
                          width: 34,
                          height: 22,
                          onChanged: (_) =>
                              _setFlag(r.id, elite: !cfg.elite),
                        ),
                      ),
                    )
                  : const SizedBox.shrink(),
            ),
          ],
          if (showSweep) ...<Widget>[
            const SizedBox(width: _toggleGap),
            SizedBox(
              width: _colSweep,
              child: r.sweepable && !locked
                  ? Center(
                      child: Tooltip(
                        message: !r.passed
                            ? '未通关，先通关一次才能扫荡'
                            : (r.sweepReason.isEmpty
                                  ? '扫荡（不进战斗直接领奖）'
                                  : r.sweepReason),
                        child: Zm5Switch(
                          switchKey: ValueKey<String>(
                            'dungeon-item-sweep-${r.id}',
                          ),
                          value: cfg.sweep && r.sweepable,
                          width: 34,
                          height: 22,
                          onChanged: r.sweepReason.isEmpty && r.passed
                              ? (_) => _setFlag(r.id, sweep: !cfg.sweep)
                              : null,
                        ),
                      ),
                    )
                  : const SizedBox.shrink(),
            ),
          ],
          if (showHidden) ...<Widget>[
            const SizedBox(width: _colGap),
            SizedBox(
              width: _colHidden,
              child: r.hasExtra && !locked
                  ? Center(
                      child: Tooltip(
                        message: '只走隐藏关 / 支线（不结算主线）',
                        child: Zm5Switch(
                          switchKey: ValueKey<String>(
                            'dungeon-item-hidden-${r.id}',
                          ),
                          value: cfg.hidden && r.hasExtra,
                          width: 34,
                          height: 22,
                          onChanged: (_) => _setFlag(r.id, hidden: !cfg.hidden),
                        ),
                      ),
                    )
                  : const SizedBox.shrink(),
            ),
          ],
        ],
      ),
    );
  }

  /// 「剩余」单元格（**只在精英表**出现，用户 2026-11-03 八轮）：
  /// 这一关**今天还剩几次**（`dailyCountMax − 已用`，判不了给 `—`）。
  /// 剩下 0 次用警示色 —— 填了也没法跑，一眼能看出来。
  Widget _remainCell(Zm5Colors zc, DungeonItemLevel r) {
    final left = r.freeRuns;
    final cap = r.dailyCap;
    final tip = left == null
        ? '这一关判不出剩余次数'
        : cap == null
        ? '今天还剩 $left 次'
        : '今天还剩 $left 次（每日 $cap 次）';
    return Tooltip(
      message: tip,
      child: Text(
        left == null ? '—' : '$left',
        textAlign: TextAlign.center,
        style: TextStyle(
          fontSize: Zm5Text.body,
          color: left == null ? zc.muted : (left == 0 ? zc.warn : null),
        ),
      ),
    );
  }
}
