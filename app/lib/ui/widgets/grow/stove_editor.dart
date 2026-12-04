import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../domain/gem.dart';
import '../../../services/grow_ui.dart';
import '../../../tasks/task.dart';
import '../../tokens.dart';
import '../empty_state.dart';
import '../hint_icon.dart';
import '../tag.dart';
import '../zm5_dropdown.dart';
import '../zm5_icon_button.dart';
import '../zm5_switch.dart';
import 'grow_chip.dart';

/// 配方区（tab 行 + 列表）的固定高度：切 tab 时对话框高度不动（UI 稳定性 > 自适应）。
///
/// 取 336 ≈ 13 行配方（行高 26dp）；411×914 竖屏下整窗约 500dp，桌面矮窗口由
/// build 里的 `min(可用高度)` 兜住，不会溢出。
const double _kStoveBodyHeight = 336;

/// 「炼丹炉 · 合成」的专用面板（`TaskParamKind.custom` + `editor: 'growStove'`）。
///
/// 2026-11-07 三轮改版（用户拍板）：
/// * 模式用**下拉框**选（与刷图项编辑器同款 `Zm5Select`）；
/// * 面板宽度减半（280~310），配方行改为两行紧凑布局；
/// * 删掉下方的小字说明，改为**合成项右侧的问号提示**——
///   问号里写明所需材料和数量（如「一品回元露：2x止血草」）；
///   「冲到三级炉」的说明 / 警示并入模式下拉的问号。
///
/// 详细配方清单：**只列现在真能合成的配方**（直接材料够或高换低能补齐），
/// 每行标签写明能合几次。
///
/// 2026-11-11 用户拍板：不再列全部配方、不再由芯片报「材料不足 / 已完成」；
/// 什么都没有时只显示一行「无可合成的材料」。
///
/// 2026-11-08 性能：目录 / 兑换索引按表引用缓存、四 tab 清单一次算完、
/// 已解锁集合预计算、配方行懒加载、问号文案 / 可合次数按 id 缓存 ——
/// 切 tab 不再重复全表计算（原先一次 build 十几万次判定全在主线程）。
class StoveComposeEditor extends StatefulWidget {
  const StoveComposeEditor({
    super.key,
    required this.ctx,
    required this.config,
    required this.onChanged,
  });

  final DailyContext ctx;
  final Map<String, Object?> config;
  final ValueChanged<Map<String, Object?>> onChanged;

  @override
  State<StoveComposeEditor> createState() => _StoveComposeEditorState();
}

class _StoveComposeEditorState extends State<StoveComposeEditor> {
  late String _mode;
  late Map<String, int> _recipes;
  late Map<String, Object?> _options;
  late Map<String, int> _gemKeep;
  int _tab = 0;
  Map<String, Object?>? _lastSent;

  // ① 目录 / 兑换索引：按表引用缓存一次，切 tab 不重建（原 getter 每次 build
  //    重解析 Compose 185 条 + PropExchange 251 行并排序）。
  bool _catalogReady = false;
  Object? Function(String table)? _tablesRef;
  late StoveCatalog _stove;
  late PropExchangeIndex _index;

  // ② 四个 tab 的清单一次算完缓存，按 ctx 引用失效；切 tab 只 setState，直接复用。
  Object? _tabRecipesCtx;
  List<List<ComposeRecipe>>? _tabRecipes;

  // ④ 材料提示 / 高换低开关 / 可合次数按 id 缓存，不在 build 里逐行查表拼串。
  final Map<int, String> _hintCache = <int, String>{};
  final Map<int, bool> _exchangeCache = <int, bool>{};
  final Map<int, ({int direct, int total})> _timesCache =
      <int, ({int direct, int total})>{};

  @override
  void initState() {
    super.initState();
    _load(widget.config);
    // ⑤ 打开弹窗不再无条件 emit：父级 onChanged → setD 会重建整窗。
    //    只有 config 还不是规范形态（缺默认键）才回写一次，且按内容比较。
    if (!_configEquals(widget.config, _composeJson())) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _emit();
      });
    }
  }

  @override
  void didUpdateWidget(covariant StoveComposeEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    // ⑤ 父级每次 raw.cast<>() 造新 Map，identical 永远失效 → 改按内容比较。
    //    自己 emit 出去的 Map 内容一致，不回灌（否则会重置本地草稿 + 连锁重建）。
    final sent = _lastSent;
    if (sent == null || !_configEquals(widget.config, sent)) {
      _load(widget.config);
    }
  }

  void _load(Map<String, Object?> config) {
    final cfg = GrowConfig.fromJson(config);
    _mode = cfg.scope.isEmpty ? kStoveModeCount : cfg.scope;
    // 炉已经三级（或更高）→「冲到三级炉」没有意义，模式直接落回自定义。
    if (_mode == kStoveModeStove3 && _stoveLevel >= 3) _mode = kStoveModeCount;
    if (_mode != kStoveModeCount &&
        _mode != kStoveModePill &&
        _mode != kStoveModeGem &&
        _mode != kStoveModeStove3) {
      _mode = kStoveModeCount;
    }
    _recipes = <String, int>{...cfg.recipes};
    _options = <String, Object?>{...cfg.options};
    _gemKeep = <String, int>{...kGemKeepDefaults, ...cfg.gemKeep};
  }

  /// 当前炉等级（`compose.level`；读不到按 0 = 还没三级）。
  int get _stoveLevel {
    final raw = widget.ctx.rawInfo;
    return raw is Map
        ? StoveCatalog.stoveLevel(raw.cast<String, Object?>())
        : 0;
  }

  /// 可选模式：炉 ≥ 3 级时隐藏「冲到三级炉」（用户 2026-11-09）。
  List<GrowScopeOption> get _modes => _stoveLevel >= 3
      ? <GrowScopeOption>[
          for (final m in kStoveModes)
            if (m.key != kStoveModeStove3) m,
        ]
      : kStoveModes;

  /// `_emit` 会写回的那份 json（抽出供 initState 按内容比较，避免双重重建）。
  Map<String, Object?> _composeJson() => <String, Object?>{
        ...widget.config,
        kGrowScopeKey: _mode,
        kGrowRecipesKey: _recipes,
        kGrowOptionsKey: _options,
        kGrowGemKeepKey: _gemKeep,
      };

  void _emit() {
    final json = _composeJson();
    _lastSent = json;
    widget.onChanged(json);
  }

  /// 按内容比较（嵌套 Map / List 递归）：父级 `raw.cast<>()` 视图与深拷贝都算相等。
  static bool _configEquals(Map<String, Object?> a, Map<String, Object?> b) =>
      _valueEquals(a, b);

  static bool _valueEquals(Object? x, Object? y) {
    if (identical(x, y)) return true;
    if (x is Map && y is Map) {
      if (x.length != y.length) return false;
      for (final e in x.entries) {
        if (!y.containsKey(e.key) || !_valueEquals(e.value, y[e.key])) {
          return false;
        }
      }
      return true;
    }
    if (x is List && y is List) {
      if (x.length != y.length) return false;
      for (var i = 0; i < x.length; i++) {
        if (!_valueEquals(x[i], y[i])) return false;
      }
      return true;
    }
    return x == y;
  }

  /// ① 表引用没变就不重建目录 / 索引（切 tab 只 setState，引用不变）。
  void _ensureCatalog() {
    final t = widget.ctx.tables;
    if (_catalogReady && identical(t, _tablesRef)) return;
    _catalogReady = true;
    _tablesRef = t;
    _stove = StoveCatalog.fromTable(t?.call('Compose'));
    _index = PropExchangeIndex.fromTables(t);
  }

  Map<String, Object?> get _snap {
    final raw = widget.ctx.rawInfo;
    return raw is Map ? raw.cast<String, Object?>() : const <String, Object?>{};
  }

  /// ② 四个 tab 一次算完；按 ctx 引用缓存，切 tab / emit 回灌都不重算。
  List<List<ComposeRecipe>> get _tabRecipesOf {
    _ensureCatalog();
    if (_tabRecipes == null || !identical(_tabRecipesCtx, widget.ctx)) {
      _tabRecipesCtx = widget.ctx;
      _hintCache.clear();
      _exchangeCache.clear();
      _timesCache.clear();
      _tabRecipes = _computeTabRecipes();
    }
    return _tabRecipes!;
  }

  List<List<ComposeRecipe>> _computeTabRecipes() {
    final stove = _stove;
    final index = _index;
    final snap = _snap;
    final stock = widget.ctx.stock;
    // ③ 已解锁配方集合一次算好传给每条 recipeReadyNow：原先每条都
    //    stove.openRecipes(snap) 重扫 185 条再线性 contains，一次 build 十几万次。
    final Set<ComposeRecipe> openRecipes = stove.openRecipes(snap).toSet();

    List<ComposeRecipe> recipesOf(ComposeKind kind) => stove
        .ofKind(kind)
        .where((r) {
          if (!openRecipes.contains(r)) return false;
          if (recipeReadyNow(
            r,
            stove,
            snap,
            stock,
            openRecipes: openRecipes,
          )) {
            return true;
          }
          return !index.isEmpty &&
              recipeCanExchange(r, index) &&
              recipeExchangeCovers(r, index, stock);
        })
        .toList();

    return <List<ComposeRecipe>>[
      for (final tab in kStoveTabs) recipesOf(tab.kind),
    ];
  }

  /// ④ 问号提示文案按 id 缓存（第一次可见时才查道具名拼串）。
  String _hintOf(ComposeRecipe r) => _hintCache.putIfAbsent(
        r.id,
        () => r.materials.isEmpty
            ? '${r.name}：无材料'
            : '${r.name}：${_materialsHint(r)}',
      );

  /// ④ 高换低开关判定按 id 缓存。
  bool _canExchange(ComposeRecipe r) => _exchangeCache.putIfAbsent(
        r.id,
        () => _index.isEmpty ? false : recipeCanExchange(r, _index),
      );

  /// ④ 可合次数按 id 缓存：直接次数 + 高换低能补到几次。
  ({int direct, int total}) _timesOfRecipe(ComposeRecipe r) =>
      _timesCache.putIfAbsent(r.id, () {
        final direct = _stove.affordableTimes(widget.ctx.stock, r);
        return (
          direct: direct,
          total: recipeTimesWithExchange(
            r,
            _stove,
            widget.ctx.stock,
            _index,
          ),
        );
      });

  /// 材料 id → 显示名（查不到退回 id）。
  String _labelOf(String itemId) =>
      widget.ctx.itemName?.call(itemId) ?? itemId;

  /// 配方的材料明细（问号提示用）：`2x止血草；1x野菊花`。
  String _materialsHint(ComposeRecipe r) => r.materials
      .map((m) => '${m.count}x${_labelOf(m.id)}')
      .join('；');

  int _timesOf(ComposeRecipe r) => _recipes['${r.id}'] ?? 0;

  void _setTimes(ComposeRecipe r, int v) {
    final next = v < 0 ? 0 : (v > 999 ? 999 : v);
    setState(() {
      if (next == 0) {
        _recipes.remove('${r.id}');
      } else {
        _recipes['${r.id}'] = next;
      }
    });
    _emit();
  }

  bool _exchangeOn(ComposeRecipe r) => _options['exchange_${r.id}'] == true;

  void _toggleExchange(ComposeRecipe r) {
    setState(() {
      if (_exchangeOn(r)) {
        _options.remove('exchange_${r.id}');
      } else {
        _options['exchange_${r.id}'] = true;
      }
    });
    _emit();
  }

  bool _allowExchangeStove3() {
    if (!_options.containsKey('exchangeDown')) return true;
    return _options['exchangeDown'] == true;
  }

  void _toggleExchangeStove3() {
    setState(() {
      if (_allowExchangeStove3()) {
        _options['exchangeDown'] = false;
      } else {
        _options.remove('exchangeDown');
      }
    });
    _emit();
  }

  /// 「开药材箱」默认开（没显式配 false 就是开），与执行侧同一个键。
  bool _openHerbBoxOn() {
    if (!_options.containsKey('openHerbBox')) return true;
    return _options['openHerbBox'] == true;
  }

  void _toggleOpenHerbBox() {
    setState(() {
      if (_openHerbBoxOn()) {
        _options['openHerbBox'] = false;
      } else {
        _options.remove('openHerbBox');
      }
    });
    _emit();
  }

  /// 模式问号的提示全文（原面板里的两段小字都搬到这里）。
  String get _modeHint => switch (_mode) {
    kStoveModeStove3 =>
      '按当前炉等级自动合二品 / 三品回元露，一直冲到三级炉为止。'
          '材料不够时会把同类型更高阶材料 1:1 换成所需低阶材料'
          '（换掉的拿不回来），可先点「冲到三级炉」分支里的开关打开。',
    kStoveModePill =>
      '某品心法没吃满就合对应丹药，吃满后改合该品回元露；材料不够会停。'
          '合成前会先把对应品阶的药材箱一次全部打开，避免箱子占着背包、材料没到手。',
    kStoveModeGem =>
      '保护每类战力最高的 N 颗：合成后这 N 颗战力之和不降才合，避免越合越亏。',
    _ => '按下面配方的次数合成；每行右侧的问号显示所需材料和数量。',
  };

  @override
  Widget build(BuildContext context) {
    final zc = context.zc;
    // 模式行：下拉 + 问号，右侧放「高换低」紧凑开关（同扫荡/隐藏关样式）；
    // 自定义模式没有全局高换低，只保留下面的配方区。
    final hasExchange = _mode != kStoveModeCount;
    return Column(
      key: const ValueKey<String>('stove-editor'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Row(
          children: <Widget>[
            Text(
              kStoveModeLabel,
              style: TextStyle(fontSize: Zm5Text.bodySm, color: zc.muted),
            ),
            // 问号贴着「模式」标签（用户 2026-11-12：提示按钮和 label 不分开）。
            HintIcon(_modeHint),
            const SizedBox(width: Gaps.sm),
            Zm5Select<String>(
              key: const ValueKey<String>('stove-mode'),
              value: _mode,
              items: <Zm5Option<String>>[
                for (final m in _modes) Zm5Option<String>(m.key, m.label),
              ],
              onChanged: (v) {
                if (v == _mode) return;
                setState(() => _mode = v);
                _emit();
              },
              minWidth: 96,
              maxWidth: 160,
              fitContent: true,
            ),
            HintIcon(_modeHint),
            const Spacer(),
            if (_mode == kStoveModePill) ...<Widget>[
              Zm5SlimToggle(
                value: _openHerbBoxOn(),
                label: '开药材箱',
                tooltip: '合成前把对应品阶的药材箱一次全部打开',
                onChanged: _toggleOpenHerbBox,
                padHorizontal: 8,
              ),
              const SizedBox(width: Gaps.sm),
            ],
            if (hasExchange)
              Zm5SlimToggle(
                value: _allowExchangeStove3(),
                label: '高换低',
                tooltip: '材料不够时，把同类型更高阶材料 1:1 换成所需低阶材料',
                onChanged: _toggleExchangeStove3,
                padHorizontal: 8,
              ),
            // 右侧再留一个等宽弹性间距，让开关停在问号与右边缘的居中位置。
            if (hasExchange) const Spacer(),
          ],
        ),
        if (_mode == kStoveModeCount) ...<Widget>[
          const SizedBox(height: Gaps.md),
          Flexible(
            child: LayoutBuilder(
              builder: (context, c) {
                // 可用高度更小时（矮窗口）跟着收，避免 RenderFlex 溢出。
                final h = c.maxHeight.isFinite
                    ? math.min(_kStoveBodyHeight, c.maxHeight)
                    : _kStoveBodyHeight;
                return SizedBox(
                  height: h,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      _tabsRow(zc),
                      Container(
                        height: 0.5,
                        color: zc.muted.withValues(alpha: 0.20),
                      ),
                      const SizedBox(height: Gaps.xs),
                      Expanded(child: _recipeList(zc)),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
        if (_mode == kStoveModeGem) ...<Widget>[
          const SizedBox(height: Gaps.md),
          _gemKeepBody(),
        ],
      ],
    );
  }

  /// 宝石合成：两列「类型 + 保护颗数」，直接显示在模式行下方（不进对话框）。
  Widget _gemKeepBody() {
    final byAttr = <String, GemType>{
      for (final t in kGemTypes) t.attr: t,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        for (var i = 0; i < kGemDisplayOrder.length; i += 2)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Row(
              children: <Widget>[
                Expanded(child: _gemKeepCell(byAttr[kGemDisplayOrder[i]]!)),
                const SizedBox(width: Gaps.md),
                Expanded(
                  child: _gemKeepCell(byAttr[kGemDisplayOrder[i + 1]]!),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _gemKeepCell(GemType t) {
    final value = _gemKeep[t.attr] ?? kGemKeepDefaults[t.attr] ?? 1;
    return Row(
      children: <Widget>[
        Expanded(
          child: Text(
            t.label,
            style: const TextStyle(fontSize: Zm5Text.bodySm),
          ),
        ),
        _stepper(
          value,
          (v) => _setGemKeep(t.attr, v),
          what: '保护颗数',
          max: 99,
        ),
      ],
    );
  }

  void _setGemKeep(String attr, int v) {
    final next = v < 0 ? 0 : (v > 99 ? 99 : v);
    setState(() => _gemKeep[attr] = next);
    _emit();
  }

  Widget _tabsRow(Zm5Colors zc) {
    final counts = <int>[for (final list in _tabRecipesOf) list.length];
    return Row(
      children: <Widget>[
        for (var i = 0; i < kStoveTabs.length; i++)
          Padding(
            padding: const EdgeInsets.only(right: Gaps.md),
            child: InkWell(
              onTap: () => setState(() => _tab = i),
              borderRadius: BorderRadius.circular(Radii.chip),
              child: Padding(
                padding: const EdgeInsets.only(bottom: 6, top: 2),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(
                      kStoveTabs[i].label,
                      style: TextStyle(
                        fontSize: Zm5Text.bodySm,
                        fontWeight: _tab == i ? FontWeight.w500 : null,
                        color: _tab == i ? zc.info : zc.muted,
                      ),
                    ),
                    const SizedBox(width: 3),
                    Text(
                      '${counts[i]}',
                      style: TextStyle(
                        fontSize: Zm5Text.captionSm,
                        color: zc.muted,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _recipeList(Zm5Colors zc) {
    final current = _tabRecipesOf[_tab];
    if (current.isEmpty) {
      // 空态走统一实现（UI-6），在固定高度区里居中：空 tab 也不许把对话框压扁。
      return EmptyState(
        message: _stove.ofKind(kStoveTabs[_tab].kind).isEmpty
            ? '这个分类没有配方'
            : '无可合成的材料',
        icon: Icons.science_outlined,
      );
    }
    // ④ 懒加载：只构造可见行；显式 padding 避让安卓 edge-to-edge（UI-STYLE §12）。
    return ListView.builder(
      padding: EdgeInsets.zero,
      itemCount: current.length,
      itemBuilder: (context, i) {
        final r = current[i];
        return _recipeRow(r, _canExchange(r));
      },
    );
  }

  /// 配方行（2026-11-11：产物名 + 问号（材料明细）+ 可合次数标签 + 次数步进
  /// + 高换低开关（只有存在高换低路径的配方才有））。
  Widget _recipeRow(ComposeRecipe r, bool canExchange) {
    final times = _timesOf(r);
    final counts = _timesOfRecipe(r);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Flexible(
                  child: Text(
                    r.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: Zm5Text.bodySm),
                  ),
                ),
                // 问号贴着配方名（不跟着 Expanded 跑到行尾）。
                HintIcon(_hintOf(r)),
              ],
            ),
          ),
          if (counts.total > 0) ...<Widget>[
            const SizedBox(width: Gaps.xs),
            Zm5Tag(
              counts.total > counts.direct
                  ? '高换低 ${counts.total} 个'
                  : '可合 ${counts.total} 个',
            ),
          ],
          const SizedBox(width: Gaps.xs),
          _stepper(times, (v) => _setTimes(r, v)),

          if (canExchange) ...<Widget>[
            const SizedBox(width: Gaps.xs),
            GrowChip(
              label: '高换低',
              on: _exchangeOn(r),
              onTap: () => _toggleExchange(r),
            ),
          ],
        ],
      ),
    );
  }

  Widget _stepper(
    int value,
    ValueChanged<int> onChanged, {
    String what = '次数',
    int max = 999,
  }) {
    final zc = context.zc;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        zm5IconButton(
          tooltip: value > 0 ? '减少$what' : '还没配$what',
          icon: Icons.remove,
          onPressed: value > 0 ? () => onChanged(value - 1) : null,
        ),
        SizedBox(
          width: 26,
          child: Text(
            '$value',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: Zm5Text.bodySm,
              color: value > 0 ? zc.info : zc.muted,
              fontWeight: value > 0 ? FontWeight.w500 : null,
            ),
          ),
        ),
        zm5IconButton(
          tooltip: '增加$what',
          icon: Icons.add,
          onPressed: value < max ? () => onChanged(value + 1) : null,
        ),
      ],
    );
  }
}
