import 'package:flutter/material.dart';

import '../../../domain/garden.dart';
import '../../../services/garden_ops.dart';
import '../../../tasks/task.dart';
import '../../theme.dart';
import '../../tokens.dart';
import '../dialogs/confirm_dialogs.dart';
import '../toast.dart';
import '../zm5_button.dart';
import '../zm5_dropdown.dart';
import '../zm5_switch.dart';

/// 「联盟药园」的专用配置正文（`TaskParamKind.custom` + `editor: 'garden'`）。
///
/// **2×2 四宫格**（用户 2026-10-27：紧凑两列、四块地一眼看全）。
/// 每格是一张**透明底 + 细描边**的卡片（与灵宠采集同款），标题 = `● 地块N  当前情况` /
/// `种子 [下拉]` / 操作按钮，同一行等高。
///
/// * 标题分两段：`地块N` 加粗，右边跟上当前情况（`经验瑶草 · 还剩120分` / `· 可收` /
///   `· 琼浆剩3次` / `· 待铲除` / `· 空地` / `· 未开垦`），左侧小圆点按状态上色
///   （蓝 = 成长中、黄 = 等琼浆 / 待铲除、绿 = 可收、灰 = 空地 / 未开垦）。
/// * 种子下拉**只列已拥有的**（`bag` 数量 > 0；数量未知仍列，避免误藏可种的）；
///   **一个种子都没有时不再给下拉框**，直接写「无可选种子」（点开只有空白更难懂）。
///   没有「不选 / 这个坑不种」这种开关——没选种子就只是这一轮不种。
/// * 按钮按状态给：空地=种植、成长中=铲除（二次确认）、等琼浆=浇琼浆（+铲除）、
///   可收=收获、待铲除=铲除。**没开垦的地块不给按钮**（开垦要花个人贡献 / 点券）。
/// * 正文最上方是策略开关区（一行两枚细开关）：
///   * 「琼浆浇灌」（原「用琼浆收干净」）：关 = 等盟友浇满再收（默认），开 = 自己浇满再收；
///   * 「仅收菜」（默认开）：只收菜不重种，开启时会把底部的「后台」关掉。
/// * 「后台」在弹窗底部按钮栏（与其他任务同一位置），与「仅收菜」双向互斥：
///   底部打开后台 → 仅收菜自动关掉。
/// * 打开弹窗时先读一次药园（官方打开面板同一条路由），并跟随全局每分钟刷新重算倒计时。
class GardenEditor extends StatefulWidget {
  const GardenEditor({
    super.key,
    required this.ctx,
    required this.config,
    required this.onChanged,
    this.ops,
    this.refresh,
    this.background,
  });

  final DailyContext ctx;
  final Map<String, Object?> config;
  final ValueChanged<Map<String, Object?>> onChanged;

  /// 地块操作（由配置对话框宿主注入）；null = 只读预览，按钮置灰。
  final GardenOps? ops;

  /// 全局每分钟刷新；null = 不刷新（测试 / 只读预览）。
  final Listenable? refresh;

  /// 后台开关状态（`autoContinue` notifier，由配置对话框宿主持有）。
  ///
  /// 开关本体现在画在弹窗底部按钮栏；这里只是**跟着它做互斥**（开后台 → 关仅收菜）。
  /// null = 只读预览。
  final ValueNotifier<bool>? background;

  @override
  State<GardenEditor> createState() => _GardenEditorState();
}

class _GardenEditorState extends State<GardenEditor> {
  /// 卡片内边距（四边收得很紧，四宫格才不显胖）。
  static const EdgeInsets _tilePadding = EdgeInsets.fromLTRB(9, 7, 9, 8);

  /// 每格底部操作条的高度（按钮 / 未开垦留白同高，四格才对得齐）。
  static const double _actionHeight = 26;

  late List<GardenSlotConfig> _rows;
  late bool _pulp;
  late bool _onlyHarvest;
  Map<String, Object?>? _lastSent;

  /// 正在发包的坑位（按钮显示「处理中」并防重复点击）。
  final Set<int> _busy = <int>{};

  /// 正在读药园。
  bool _refreshing = false;

  @override
  void initState() {
    super.initState();
    _rows = gardenConfigOf(widget.config);
    _pulp = gardenPulpFirstOf(widget.config);
    // 新配置没写这个键 → 按默认开（仅收菜）；打开就会 emit 一份带键的配置。
    _onlyHarvest = gardenOnlyHarvestOf(widget.config, fallback: true);
    widget.refresh?.addListener(_onRefresh);
    widget.background?.addListener(_onBackgroundChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // 打开就把当前配置写回对话框：点确定 / 直接运行都沿用这份，不用重选。
      _emit();
      _refreshFromServer();
    });
  }

  @override
  void dispose() {
    widget.refresh?.removeListener(_onRefresh);
    widget.background?.removeListener(_onBackgroundChanged);
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant GardenEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.refresh, widget.refresh)) {
      oldWidget.refresh?.removeListener(_onRefresh);
      widget.refresh?.addListener(_onRefresh);
    }
    if (!identical(oldWidget.background, widget.background)) {
      oldWidget.background?.removeListener(_onBackgroundChanged);
      widget.background?.addListener(_onBackgroundChanged);
    }
    // 自己 emit 出去的 Map 不再回灌（否则会重置本地草稿）。
    if (!identical(widget.config, _lastSent)) {
      _rows = gardenConfigOf(widget.config);
      _pulp = gardenPulpFirstOf(widget.config);
      _onlyHarvest = gardenOnlyHarvestOf(widget.config, fallback: true);
    }
  }

  /// 底部「后台」被打开 → 把仅收菜关掉（双向互斥，见 [_strategyArea]）。
  ///
  /// 后台开关在按钮栏里（由配置对话框宿主画），所以只能监听它；其余情况只是
  /// 跟着重建（不用 state 里存一份）。
  void _onBackgroundChanged() {
    if (!mounted) return;
    if (widget.background?.value == true && _onlyHarvest) {
      setState(() => _onlyHarvest = false);
      _emit();
      return;
    }
    setState(() {});
  }

  void _onRefresh() {
    if (mounted) setState(() {});
  }

  Future<void> _refreshFromServer() async {
    final ops = widget.ops;
    if (ops == null || _refreshing) return;
    setState(() => _refreshing = true);
    GardenOpResult? r;
    try {
      r = await ops.refresh();
    } on Object catch (e) {
      r = GardenOpResult(ok: false, message: '$e');
    }
    if (!mounted) return;
    setState(() => _refreshing = false);
    // 读失败不用说太多：镜像里有什么就显示什么（未登录时按钮本来也发不出去）。
    if (!r.ok && r.message.isNotEmpty && ops.info != null) {
      showTopToast(context, '药园没读到：${r.message}', danger: true);
    }
  }

  void _emit() {
    final json = <String, Object?>{
      ...gardenConfigJson(_rows),
      kGardenPulpParam: _pulp,
      kGardenOnlyHarvestParam: _onlyHarvest,
    };
    _lastSent = json;
    widget.onChanged(json);
  }

  void _setPulp(bool value) {
    setState(() => _pulp = value);
    _emit();
  }

  /// 仅收菜：开 → 同时把后台关掉（双向互斥，见 [_strategyArea]）。
  void _setOnlyHarvest(bool value) {
    setState(() => _onlyHarvest = value);
    if (value) widget.background?.value = false;
    _emit();
  }

  /// 读到的最新存档：优先会话镜像（对话框里操作后能立刻看到）。
  Object? get _rawInfo => widget.ops?.info ?? widget.ctx.rawInfo;

  GardenState? get _state => gardenStateOf(_rawInfo);

  List<GardenPlantRow> get _plants =>
      gardenPlants(widget.ctx.tables?.call('GardenPlant'));

  int get _nowMs => (widget.ops?.serverTime ?? widget.ctx.serverTime)
      .millisecondsSinceEpoch;

  /// Prop 表（种子/琼浆的真实道具 id 要按它解析，表里的 505 段 id 是废弃的）。
  Object? get _propTable => widget.ctx.tables?.call('Prop');

  int? _seedCount(GardenPlantRow plant) =>
      widget.ctx.bagCount?.call(gardenSeedItemIdOf(plant, _propTable));

  int? _pulpCount(GardenPlantRow plant) =>
      widget.ctx.bagCount?.call(kGardenPulpItemId);

  void _setRow(int pos, int plantId) {
    final next = List<GardenSlotConfig>.of(_rows);
    next[pos] = GardenSlotConfig(pos: pos, plantId: plantId);
    setState(() => _rows = next);
    _emit();
  }

  @override
  Widget build(BuildContext context) {
    final st = _state;
    final plants = _plants;
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          _strategyArea(context),
          const SizedBox(height: Gaps.sm),
          if (plants.isEmpty)
            Text(
              '没有读到作物配置表，换不了种子',
              style: TextStyle(fontSize: Zm5Text.caption, color: context.zc.muted),
            )
          else
            _grid(context, st, plants),
        ],
      ),
    );
  }

  /// 固定 2×2：同一行交给 [IntrinsicHeight] 拉齐高度，四块地一眼看全。
  ///
  /// 每格宽度在这里量一次再传下去 —— `IntrinsicHeight` 里**不能**放
  /// `LayoutBuilder`（它不支持 intrinsic 测量，会直接抛断言）。
  Widget _grid(
    BuildContext context,
    GardenState? st,
    List<GardenPlantRow> plants,
  ) {
    const perRow = 2;
    return LayoutBuilder(
      builder: (context, c) {
        final tileWidth =
            c.maxWidth.isFinite ? (c.maxWidth - Gaps.sm) / perRow : 280.0;
        final rows = <Widget>[];
        for (var i = 0; i < kGardenSlots; i += perRow) {
          final cells = <Widget>[];
          for (var j = i; j < i + perRow && j < kGardenSlots; j++) {
            if (cells.isNotEmpty) cells.add(const SizedBox(width: Gaps.sm));
            cells.add(
              Expanded(child: _slotBox(context, j, st, plants, tileWidth)),
            );
          }
          if (rows.isNotEmpty) rows.add(const SizedBox(height: Gaps.sm));
          rows.add(
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: cells,
              ),
            ),
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: rows,
        );
      },
    );
  }

  /// 策略开关区（用户 2026-11-12）：
  ///
  /// **一行两枚细开关**（琼浆浇灌 / 仅收菜）：文案收在框内，不再各自占「标签 +
  /// 开关」两条；「后台」挪到了底部按钮栏（与其他任务同一个位置、同一枚开关）。
  /// 双向互斥仍在：仅收菜开启时会关掉后台；底部打开后台时会把仅收菜关掉
  /// （见 [_onBackgroundChanged]）。
  Widget _strategyArea(BuildContext context) {
    Widget gap() => const SizedBox(width: Gaps.sm);
    return Row(
      children: <Widget>[
        Zm5SlimToggle(
          switchKey: const ValueKey<String>('garden-pulp'),
          value: _pulp,
          label: '琼浆浇灌',
          tooltip: '启用：成熟后用琼浆浇灌并收菜；未启用：成熟后等盟友收菜，再收保底。',
          onChanged: () => _setPulp(!_pulp),
          padHorizontal: 8,
        ),
        gap(),
        Zm5SlimToggle(
          switchKey: const ValueKey<String>('garden-only-harvest'),
          value: _onlyHarvest,
          label: '仅收菜',
          tooltip: '只收菜不重种（不重种就不需要后台循环）；开启时会关掉底部的「后台」。',
          onChanged: () => _setOnlyHarvest(!_onlyHarvest),
          padHorizontal: 8,
        ),
      ],
    );
  }

  /// 一块地：`● 地块N 当前情况` + 种子行 +（提示）+ 操作按钮。
  Widget _slotBox(
    BuildContext context,
    int pos,
    GardenState? st,
    List<GardenPlantRow> plants,
    double tileWidth,
  ) {
    final row = _rows[pos];
    final state = st == null
        ? null
        : gardenSlotState(st, pos, _nowMs, plants: plants);
    final opened = st == null ? true : st.isOpened(pos);
    final note = _note(pos, st, plants);
    return Container(
      key: ValueKey<String>('garden-slot-$pos'),
      padding: _tilePadding,
      // 与灵宠采集同款：**透明底 + 细描边**（弹窗底色直接透出来），
      // 不再另铺一层浅色填充（用户 2026-10-27：卡片和弹窗的背景色都不对）。
      decoration: BoxDecoration(
        border: Border.all(color: Theme.of(context).dividerColor),
        borderRadius: BorderRadius.circular(Radii.card),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          _tileHeader(context, pos, state, st, plants),
          const SizedBox(height: 6),
          // 中间区随行高伸缩：按钮永远贴底、同行的格子按钮在同一条线上。
          Expanded(
            child: opened
                ? Align(
                    alignment: Alignment.topLeft,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        _seedRow(context, pos, row, plants, tileWidth),
                        if (note != null) ...<Widget>[
                          const SizedBox(height: 3),
                          Text(
                            note.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: Zm5Text.micro,
                              color: note.danger
                                  ? context.zc.danger
                                  : context.zc.warn,
                            ),
                          ),
                        ],
                      ],
                    ),
                  )
                : Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      '需 ${_landUnionLevel(pos)} 级联盟',
                      style: TextStyle(
                        fontSize: Zm5Text.captionSm,
                        color: context.zc.muted,
                      ),
                    ),
                  ),
          ),
          const SizedBox(height: Gaps.xs + 2),
          if (opened)
            _actions(context, pos, row, state, plants, note)
          else
            // 未开垦：留出与按钮等高的空档，右侧那格的说明文字才对得齐。
            const SizedBox(height: _actionHeight),
        ],
      ),
    );
  }

  /// 格子标题：状态小圆点 + `地块N`（加粗）+ 当前情况（弱化；「有动静」时跟随圆点上色）。
  Widget _tileHeader(
    BuildContext context,
    int pos,
    GardenSoilState? state,
    GardenState? st,
    List<GardenPlantRow> plants,
  ) {
    final status = _statusText(pos, st, plants);
    final accent = switch (state) {
      GardenSoilState.readyPick => context.zc.ok,
      GardenSoilState.waitingPulp => context.zc.warn,
      GardenSoilState.picked => context.zc.warn,
      _ => context.zc.muted,
    };
    return Row(
      children: <Widget>[
        Container(
          width: 6,
          height: 6,
          decoration: BoxDecoration(
            color: _stateColor(context, state),
            shape: BoxShape.circle,
          ),
        ),
        const SizedBox(width: 6),
        Text(
          '地块${pos + 1}',
          style: TextStyle(
            fontSize: Zm5Text.captionSm,
            fontWeight: FontWeight.w500,
            color: Theme.of(context).colorScheme.onSurface,
          ),
        ),
        if (status.isNotEmpty) ...<Widget>[
          const SizedBox(width: Gaps.xs + 2),
          Expanded(
            child: Text(
              status,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: Zm5Text.captionSm,
                color: accent,
              ),
            ),
          ),
        ],
      ],
    );
  }

  /// 小圆点的颜色：一眼看出哪块地有动静。
  Color _stateColor(BuildContext context, GardenSoilState? state) =>
      switch (state) {
        GardenSoilState.growing => context.zc.info,
        GardenSoilState.waitingPulp => context.zc.warn,
        GardenSoilState.readyPick => context.zc.ok,
        GardenSoilState.picked => context.zc.warn,
        _ => context.zc.muted.withValues(alpha: 0.45),
      };

  /// 标题右边那句当前情况：
  /// `经验瑶草 · 还剩120分` / `· 可收` / `· 琼浆剩3次` / `· 待铲除` / `空地` / `未开垦`。
  String _statusText(int pos, GardenState? st, List<GardenPlantRow> plants) {
    if (st == null) return '';
    if (!st.isOpened(pos)) return '未开垦';
    final soil = st.at(pos);
    if (soil == null || !soil.hasPlant) return '空地';
    final name = gardenPlantOf(plants, soil.plantId)?.name ?? '作物';
    final now = _nowMs;
    if (soil.growing(now)) return '$name · 还剩${soil.remainMinutes(now)}分';
    if (soil.picked) return '$name · 待铲除';
    final remain = gardenPulpRemain(st, pos, plants);
    if (remain > 0) return '$name · 琼浆剩$remain次';
    return '$name · 可收';
  }

  /// 第 [pos] 块地要几级联盟（`GardenLand[pos+1].unionLev`，读不到就不显示）。
  String _landUnionLevel(int pos) {
    final table = widget.ctx.tables?.call('GardenLand');
    if (table is! Map) return '?';
    final row = table['${pos + 1}'];
    if (row is! Map) return '?';
    final lv = row['unionLev'];
    return '$lv';
  }

  /// 种子行：`种子 [下拉]`，标签定宽 → 四格的输入框左边缘对齐。
  /// 窄屏（手机 2×2 每格只有一百多 dp）不摆标签，把宽度全留给种子名。
  Widget _seedRow(
    BuildContext context,
    int pos,
    GardenSlotConfig row,
    List<GardenPlantRow> plants,
    double tileWidth,
  ) {
    final field = _seedSelect(context, pos, row, plants);
    if (tileWidth < 170) return field;
    return Row(
      children: <Widget>[
        SizedBox(
          width: 26,
          child: Text(
            '种子',
            maxLines: 1,
            style: TextStyle(
              fontSize: Zm5Text.micro,
              color: context.zc.muted,
            ),
          ),
        ),
        const SizedBox(width: Gaps.xs),
        Expanded(child: field),
      ],
    );
  }

  /// 种子下拉：**只列已拥有的**（`bag` 数量 > 0；数量未知仍列，避免误藏可种的）。
  /// 一个能种的都没有时 [Zm5Select] 画成不可点的灰框并写「无可选种子」，不再弹空菜单
  /// （用户 2026-10-27）。没有「不选」——没选种子就是这一轮不种。
  Widget _seedSelect(
    BuildContext context,
    int pos,
    GardenSlotConfig row,
    List<GardenPlantRow> plants,
  ) {
    final other = <Zm5Option<int>>[];
    Zm5Option<int>? currentOption;
    final current = row.plantId;
    for (final p in plants) {
      final n = _seedCount(p);
      final owned = n == null || n > 0; // 数量未知仍算有，别把可种的藏了
      final label = n == null ? p.name : '${p.name}（$n）';
      if (p.key == current) {
        // 已选但没了：置灰列出（配置不会凭空消失），有别的可选时仍看得到它。
        currentOption = owned
            ? Zm5Option<int>(p.key, label)
            : Zm5Option<int>(p.key, '${p.name}（无种子）', enabled: false);
      } else if (owned) {
        other.add(Zm5Option<int>(p.key, label));
      }
    }
    var items = other;
    if (items.isEmpty) {
      // 没有任何别的能种：当前这个还有种子就只剩它；否则真的是「一个都没有」。
      items = currentOption != null && currentOption.enabled
          ? <Zm5Option<int>>[currentOption]
          : const <Zm5Option<int>>[];
    } else if (currentOption != null) {
      items = <Zm5Option<int>>[currentOption, ...items];
    }
    return Zm5Select<int>(
      key: ValueKey<String>('garden-row-$pos-seed'),
      value: row.plantId,
      items: items,
      hint: '选种子',
      emptyHint: '无可选种子',
      fontSize: Zm5Text.captionSm,
      iconSize: 16,
      minWidth: 150,
      maxWidth: 240,
      onChanged: (v) => _setRow(pos, v),
    );
  }

  /// 坑位提示（第一条成立的）。
  ({String label, bool danger})? _note(
    int pos,
    GardenState? st,
    List<GardenPlantRow> plants,
  ) {
    if (st == null) return null;
    final row = _rows[pos];
    if (!st.isOpened(pos)) return null;
    final soil = st.at(pos);
    if (soil == null || !soil.hasPlant) {
      // 空地：没配种子就只是「这一轮不种」，不再单列「这个坑不种」这种标签。
      if (!row.isTouched) return null;
      final plant = gardenPlantOf(plants, row.plantId);
      if (plant == null) return (label: '作物已失效', danger: true);
      // 没种子不再多写一行红字：种子框自己就写着「无可选种子」。
      return null;
    }
    final plant = gardenPlantOf(plants, soil.plantId);
    if (plant == null) return null;
    if (soil.growing(_nowMs)) return null;
    if (soil.picked) return null;
    final remain = gardenPulpRemain(st, pos, plants);
    if (remain <= 0) return null;
    // 缺口按**道具个数**算（每次吃 `fertilizePropNum` 个，见 GardenPlant 表）——
    // 只说「够不够浇一次」会让人以为再买 2 个就能浇满。
    final need = remain * plant.fertilizePropNum;
    final bag = _pulpCount(plant);
    if (bag != null && bag < need) {
      return (label: '琼浆不够（缺 ${need - bag} 个）', danger: true);
    }
    return (label: '还能浇 $remain 次琼浆', danger: false);
  }

  /// 操作按钮（主 + 次）。空位=种植、成长中=铲除、等琼浆=浇琼浆/铲除、
  /// 可收=收获、待铲除=铲除；未开垦不给按钮。
  Widget _actions(
    BuildContext context,
    int pos,
    GardenSlotConfig row,
    GardenSoilState? state,
    List<GardenPlantRow> plants,
    ({String label, bool danger})? note,
  ) {
    final soil = _state?.at(pos);
    final ops = widget.ops;
    final busy = _busy.contains(pos);
    final plantId = soil?.plantId ?? row.plantId;
    // 红色的提示（作物失效 / 没种子 / 琼浆不够）= 这一下点了也白点，直接把按钮置灰。
    final blocked = note?.danger ?? false;

    final primary = <String, Future<GardenOpResult> Function()>{};
    var primaryLabel = '';
    var primaryDanger = false;
    switch (state) {
      case GardenSoilState.empty:
      case null:
        primaryLabel = '种植';
        // 已配好种子、且确实还剩种子才发种（0 个就点了也白点）。
        final plant = gardenPlantOf(plants, row.plantId);
        final seeds = plant == null ? null : _seedCount(plant);
        if (ops != null && row.isTouched && (seeds == null || seeds > 0)) {
          primary['run'] = () => ops.sow(pos: pos, plantId: row.plantId);
        }
      case GardenSoilState.growing:
        primaryLabel = '铲除';
        primaryDanger = true;
        if (ops != null) {
          primary['run'] = () => ops.uproot(pos: pos, plantId: plantId);
        }
      case GardenSoilState.waitingPulp:
        primaryLabel = '浇琼浆';
        if (ops != null) {
          primary['run'] = () => ops.pulp(pos: pos, plantId: plantId);
        }
      case GardenSoilState.readyPick:
        primaryLabel = '收获';
        if (ops != null) {
          primary['run'] = () => ops.pick(pos: pos, plantId: plantId);
        }
      case GardenSoilState.picked:
        primaryLabel = '铲除';
        primaryDanger = true;
        if (ops != null) {
          primary['run'] = () => ops.uproot(pos: pos, plantId: plantId);
        }
      case GardenSoilState.unopened:
        return const SizedBox.shrink();
    }

    final showUproot = state == GardenSoilState.waitingPulp && ops != null;
    final run = primary['run'];
    return SizedBox(
      height: _actionHeight,
      child: Row(
        children: <Widget>[
          Expanded(
            child: _tileButton(
              context,
              key: ValueKey<String>('garden-action-$pos'),
              label: busy ? '处理中' : primaryLabel,
              danger: primaryDanger,
              onPressed: run == null || busy || blocked
                  ? null
                  : () => _act(
                        pos,
                        run,
                        confirmDanger: primaryDanger,
                        confirmText: primaryLabel,
                      ),
            ),
          ),
          if (showUproot) ...<Widget>[
            const SizedBox(width: Gaps.xs + 2),
            Expanded(
              child: _tileButton(
                context,
                key: ValueKey<String>('garden-uproot-$pos'),
                label: '铲除',
                danger: true,
                onPressed: busy
                    ? null
                    : () => _act(
                          pos,
                          () => ops.uproot(pos: pos, plantId: plantId),
                          confirmDanger: true,
                          confirmText: '铲除',
                        ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// 格子里的紧凑按钮：常用动作用淡色底，破坏性动作（铲除）用描边红。
  Widget _tileButton(
    BuildContext context, {
    required Key key,
    required String label,
    required bool danger,
    required VoidCallback? onPressed,
  }) =>
      Zm5Button(
        key: key,
        label: label,
        kind: danger
            ? Zm5ButtonKind.dangerOutline
            : Zm5ButtonKind.tonal,
        height: _actionHeight,
        onPressed: onPressed,
      );

  /// 点按钮 → 发一条官方路由 → 成功后重读会话镜像（标题 / 按钮立刻变）。
  Future<void> _act(
    int pos,
    Future<GardenOpResult> Function() action, {
    bool confirmDanger = false,
    String confirmText = '',
  }) async {
    if (_busy.contains(pos)) return;
    // 铲除是**不可逆**的（作物直接没了），手动点也要确认一次（用户 2026-10-27）。
    if (confirmDanger) {
      final ok = await confirm(
        context,
        title: '$confirmText地块 ${pos + 1}？',
        message: confirmText == '铲除'
            ? '这块地上的作物会被直接清掉，收不到的果实就没了。'
            : '确定要$confirmText吗？',
        okLabel: confirmText,
      );
      if (!ok || !mounted) return;
    }
    setState(() => _busy.add(pos));
    GardenOpResult result;
    try {
      result = await action();
    } on Object catch (e) {
      result = GardenOpResult(ok: false, message: '$e');
    }
    if (!mounted) return;
    setState(() => _busy.remove(pos));
    showTopToast(
      context,
      result.message.isEmpty ? (result.ok ? '操作成功' : '操作失败') : result.message,
      danger: !result.ok,
    );
  }
}
