/// **通用「列表 + 单选 / 多选」选择器**（2026-11-07 称号 / 法宝对话框改版）。
///
/// 形态：一行 = 单选圈（或多选框）+ 名称 + 状态小标（`Zm5Tag`），点行即选中。
/// 选择值写回 `config['series']`（法宝 / 称号都用系列号）+ `config['name']`：
/// * 单选 → `series` 是 int；
/// * 多选 → `series` 是 `List<int>`（2026-11-08 翅膀解锁 / 进阶改多选）。
///
/// [forRun]（「本次运行」）与「加入方案」的差异由各任务的选择器自己过滤：
/// run 列**现在能操作的**，加入列**全集**（前置任务可能先把条件补齐，
/// 加入不做过多限制 —— 用户 2026-11-07 拍板）。
library;

import 'package:flutter/material.dart';

import '../../../core/util.dart' show asInt;
import '../../../domain/magic_weapon_ops.dart';
import '../../../domain/title.dart';
import '../../../domain/wing.dart';
import '../../../tasks/task.dart';
import '../../tokens.dart';
import '../empty_state.dart';
import '../section_header.dart';
import '../tag.dart';
import '../zm5_checkbox.dart';
import '../zm5_switch.dart';

/// 选择器里的一行。
class PickerOption {
  const PickerOption({
    required this.value,
    required this.title,
    this.displayTitle,
    this.note = '',
    this.noteColor,
  });

  /// 写进 `config['series']` 的值（系列号）。
  final int value;

  /// 写进 `config['name']` 的基础名（摘要 / 已存方案认它，绝不写带阶文案）。
  final String title;

  /// **只管显示**的文案（带阶数与等级）；null = 用 [title]。
  ///
  /// `_pick` 一律写 [title]，免得「二阶牛魔怒吼+3」污染已保存的方案。
  final String? displayTitle;

  /// 状态小标（空 = 不显示）。
  final String note;

  /// 小标颜色（null = 跟主题 muted）。
  final Color? noteColor;
}

/// 通用单选 / 多选列表正文。选择值存 `config['series']` / `config['name']`。
class ListPickerEditor extends StatefulWidget {
  const ListPickerEditor({
    super.key,
    required this.options,
    required this.config,
    required this.onChanged,
    this.header = '列表',
    this.emptyMessage = '没有可选项',
    this.trailing,
    this.multi = false,
  });

  final List<PickerOption> options;
  final Map<String, Object?> config;
  final ValueChanged<Map<String, Object?>> onChanged;
  final String header;
  final String emptyMessage;

  /// 列表上方的附加行（如法宝合成的「高换低」开关）。
  final Widget? trailing;

  /// true = 多选（复选框，`series` 写 `List<int>`）；false = 单选（单选圈，写 int）。
  final bool multi;

  @override
  State<ListPickerEditor> createState() => _ListPickerEditorState();
}

class _ListPickerEditorState extends State<ListPickerEditor> {
  Set<int> _picked = <int>{};
  Map<String, Object?>? _lastSent;

  /// 读 `config['series']`：单值 / List 都认，非法值跳过（口径见
  /// `pickedWingIdsOf`，这里只是按 int Set 装一下 —— 单选只取第一只）。
  Set<int> _selectionOf(Map<String, Object?> config) {
    final ids = pickedWingIdsOf(config);
    if (!widget.multi) {
      return ids.isEmpty ? <int>{} : <int>{ids.first};
    }
    return ids.toSet();
  }

  @override
  void initState() {
    super.initState();
    _picked = _selectionOf(widget.config);
  }

  @override
  void didUpdateWidget(covariant ListPickerEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    // 自己 emit 出去的 Map 不再回灌（否则会重置本地草稿）。
    if (!identical(widget.config, _lastSent)) {
      _picked = _selectionOf(widget.config);
    }
  }

  void _pick(PickerOption o) {
    final next = <int>{..._picked};
    if (widget.multi) {
      // 点一次切换一个：多选里"再点一下取消"是必须的（否则选错了只能关窗重开）。
      if (!next.remove(o.value)) next.add(o.value);
    } else {
      next
        ..clear()
        ..add(o.value);
    }
    setState(() => _picked = next);
    // 写回按**列表顺序**（不是点击顺序）：摘要 / 执行顺序都跟 `WingId` 表一致。
    final ordered = <PickerOption>[
      for (final x in widget.options)
        if (next.contains(x.value)) x,
    ];
    final json = <String, Object?>{
      ...widget.config,
      'series': widget.multi
          ? <int>[for (final x in ordered) x.value]
          : o.value,
      'name': ordered.isEmpty ? '' : ordered.first.title,
    };
    _lastSent = json;
    widget.onChanged(json);
  }

  @override
  Widget build(BuildContext context) {
    final zc = context.zc;
    final options = widget.options;
    final rows = Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[for (final o in options) _row(context, o)],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        if (widget.trailing != null) ...<Widget>[
          widget.trailing!,
          const SizedBox(height: Gaps.sm),
        ],
        SectionHeader(
          widget.header,
          trailing: Text(
            widget.multi
                // 窄弹窗（170~240）里这一行要跟标题抢位置，写成 `已选 2/12`。
                ? '已选 ${_picked.length}/${options.length}'
                : '${options.length} 个',
            style: TextStyle(fontSize: Zm5Text.captionSm, color: zc.muted),
          ),
        ),
        const SizedBox(height: Gaps.xs),
        if (options.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: Gaps.md),
            child: EmptyState(
              message: widget.emptyMessage,
              icon: Icons.check_circle_outline,
            ),
          )
        else
          // **让清单吃掉弹窗剩余高度**（用户 2026-11-12：长清单会画到
          // 「加入 / 执行」按钮下面）。Flexible 只给上限，清单短的时候
          // 对话框仍会按内容收缩；超长就自己滚，按钮栏始终在弹窗内。
          Flexible(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 380),
              child: SingleChildScrollView(
                // 多选不用 RadioGroup（子节点里是 Checkbox），单选走 RadioGroup
                // 才有「整组互斥 + 键盘切换」的语义。
                child: widget.multi
                    ? rows
                    : RadioGroup<int>(
                        groupValue: _picked.isEmpty ? -1 : _picked.first,
                        onChanged: (value) {
                          if (value == null) return;
                          final picked = options.where((o) => o.value == value);
                          if (picked.isNotEmpty) _pick(picked.first);
                        },
                        child: rows,
                      ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _row(BuildContext context, PickerOption o) {
    final zc = context.zc;
    final checked = _picked.contains(o.value);
    return InkWell(
      key: ValueKey<String>('picker-${o.value}'),
      onTap: () => _pick(o),
      borderRadius: BorderRadius.circular(Radii.card),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Gaps.xs, vertical: 3),
        child: Row(
          children: <Widget>[
            if (widget.multi)
              Zm5Checkbox(
                value: checked,
                onChanged: (_) => _pick(o),
              )
            else
              Radio<int>(
                value: o.value,
                visualDensity: VisualDensity.compact,
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
            const SizedBox(width: Gaps.xs),
            Expanded(
              child: Text(
                o.displayTitle ?? o.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: Zm5Text.bodySm),
              ),
            ),
            const SizedBox(width: Gaps.sm),
            if (o.note.isNotEmpty)
              Zm5Tag(o.note, color: o.noteColor ?? zc.muted),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 称号选择器（称号进阶 / 称号装备共用）
// ---------------------------------------------------------------------------

/// 称号列表：**本次运行**只列已拥有的称号，**加入方案**列出全部称号。
///
/// 状态小标：`N 阶`（未拥有 = 未拥有）；正在连续进阶窗口里的加「可进至 M 阶」。
class TitlePickerEditor extends StatelessWidget {
  const TitlePickerEditor({
    super.key,
    required this.ctx,
    required this.config,
    required this.onChanged,
    this.forRun = false,
  });

  final DailyContext ctx;
  final Map<String, Object?> config;
  final ValueChanged<Map<String, Object?>> onChanged;
  final bool forRun;

  @override
  Widget build(BuildContext context) {
    final zc = context.zc;
    final info = ctx.rawInfo is Map
        ? (ctx.rawInfo as Map).cast<String, Object?>()
        : const <String, Object?>{};
    final openTable = ctx.tables?.call('TitleOpen');
    final options0 = titleSeriesOptions(
      openTable,
      titleMapOf(titleMapOf(info['bag'])['title']),
      wornTitleIds: _wornTitleIds(info),
    );
    // 「可进阶」集合：小标注一下哪些现在真能升。
    final advanceable = {
      for (final a in titleAdvanceableOf(
        info,
        openTable,
        vipLevel: ctx.vipLevel,
        bagCount: ctx.counterOf(),
      ))
        a.series: a.targetStep,
    };

    final options = <PickerOption>[
      for (final o in options0)
        if (!forRun || o.owned)
          () {
            final target = advanceable[o.series];
            final canAdvance = target != null && target > o.step;
            return PickerOption(
              value: o.series,
              title: o.name,
              note: canAdvance
                  ? '${o.step}阶·可进至$target'
                  : (o.owned ? '${o.step}阶' : '未拥有'),
              noteColor: canAdvance ? zc.ok : (o.owned ? null : zc.muted),
            );
          }(),
    ];

    return ListPickerEditor(
      options: options,
      config: config,
      onChanged: onChanged,
      header: '称号',
      emptyMessage: forRun ? '没有已拥有的称号' : '没有可选称号',
    );
  }

  static Set<int> _wornTitleIds(Map<String, Object?> info) {
    final out = <int>{};
    for (final pk in ['p1', 'p2']) {
      final t = titleMapOf(
        titleMapOf(titleMapOf(info[pk])['equipments'])['title'],
      );
      if (t['id'] != null) out.add(asInt(t['id']));
    }
    return out;
  }
}

// ---------------------------------------------------------------------------
// 法宝选择器（合成 / 穿戴 / 升级进阶）
// ---------------------------------------------------------------------------

/// 法宝列表的过滤口径。
enum MagicPickerKind {
  /// 合成：run = 可合成（未拥有 + 材料够）；加入 = 所有未合成的。
  compose,

  /// 穿戴：run = 已拥有的法宝；加入 = 所有法宝。
  wear,

  /// 升级进阶：run = 可升级或可进阶的；加入 = 所有法宝。
  levelup,
}

/// 法宝列表：每行 = 系列名 + 当前状态（可合成 / 可穿戴 / Lv N / 可进阶 / 满阶…）。
///
/// 合成模式额外带「高换低」开关（run 的材料预演按它算，选择值存 `config['exchange']`）。
class MagicPickerEditor extends StatelessWidget {
  const MagicPickerEditor({
    super.key,
    required this.ctx,
    required this.config,
    required this.onChanged,
    required this.kind,
    this.forRun = false,
  });

  final DailyContext ctx;
  final Map<String, Object?> config;
  final ValueChanged<Map<String, Object?>> onChanged;
  final MagicPickerKind kind;
  final bool forRun;

  @override
  Widget build(BuildContext context) {
    final zc = context.zc;
    final magicTable = ctx.tables?.call('Magicweapon');
    final levelTable = ctx.tables?.call('MagicweaponLev');
    final advanceTable = ctx.tables?.call('MagicweaponAdvance');
    if (magicTable == null || levelTable == null || advanceTable == null) {
      return const EmptyState(
        message: '法宝配置表未加载，无法判断法宝状态',
        icon: Icons.info_outline,
      );
    }
    final exchange = kind == MagicPickerKind.compose
        ? config['exchange'] == true
        : false;
    final states = magicWeaponSeriesStatesOf(
      magicTable: magicTable,
      levelTable: levelTable,
      advanceTable: advanceTable,
      info: ctx.rawInfo,
      stock: ctx.stock,
      exchangeDown: exchange,
      exchangeIndex: exchange
          ? magicWeaponOpsExchangeIndexOf(ctx.tables)
          : null,
    );

    bool keep(MagicWeaponSeriesState s) {
      if (!forRun) return true;
      return switch (kind) {
        MagicPickerKind.compose =>
          s.kind == MagicWeaponSeriesKind.locked && s.operable,
        MagicPickerKind.wear => s.owned,
        MagicPickerKind.levelup =>
          (s.kind == MagicWeaponSeriesKind.leveling ||
                  s.kind == MagicWeaponSeriesKind.advanceReady) &&
              s.operable,
      };
    }

    final options = <PickerOption>[
      for (final s in states)
        if (keep(s))
          PickerOption(
            value: s.series,
            title: s.name,
            displayTitle: magicWeaponDisplayLabelOf(s, ctx.tables),
            // 用户 2026-11-07：状态小标只要「已拥有 / 未拥有」两态，不许改成别的。
            note: s.owned ? '已拥有' : '未拥有',
            noteColor: s.owned ? zc.ok : zc.muted,
          ),
    ];

    return ListPickerEditor(
      options: options,
      config: config,
      onChanged: onChanged,
      header: switch (kind) {
        MagicPickerKind.compose => '法宝（未合成）',
        MagicPickerKind.wear => '法宝',
        MagicPickerKind.levelup => '法宝',
      },
      emptyMessage: switch (kind) {
        MagicPickerKind.compose => forRun ? '没有可合成的法宝' : '没有未合成的法宝',
        MagicPickerKind.wear => forRun ? '没有已拥有的法宝' : '没有法宝',
        MagicPickerKind.levelup => forRun ? '没有可升级/进阶的法宝' : '没有法宝',
      },
      trailing: kind == MagicPickerKind.compose
          ? Row(
              children: <Widget>[
                // 放左边（用户 2026-11-12）：它是对整张清单的筛选口径，
                // 跟标题一起从左往右读，不再孤零零飘在右上角。
                Zm5SlimToggle(
                  switchKey: const ValueKey<String>('magic-picker-exchange'),
                  value: exchange,
                  label: '高换低',
                  tooltip: '材料不够时，把同类型更高阶材料换成所需低阶材料',
                  onChanged: () =>
                      onChanged({...config, 'exchange': !exchange}),
                  padHorizontal: 8,
                ),
              ],
            )
          : null,
    );
  }
}

// ---------------------------------------------------------------------------
// 翅膀选择器（解锁 / 进阶 / 羽毛镶嵌 / 穿戴）
// ---------------------------------------------------------------------------

/// 翅膀列表的过滤口径。
enum WingPickerKind {
  /// 解锁：run = 未拥有的；加入 = 全部翅膀。
  unlock,

  /// 进阶：run = 已拥有的；加入 = 全部翅膀。
  advance,

  /// 羽毛镶嵌：run = 已拥有的；加入 = 全部翅膀。
  inlay,

  /// 穿戴：run = 已拥有的；加入 = 全部翅膀。
  wear,
}

/// 翅膀列表：一行 = 单选圈 / 多选框 + 翅膀名 + 已拥有/未拥有。
///
/// 清单来自 `WingId` 表（真翅膀 id + 解锁顺序，见 `domain/wing.dart`）；
/// 选择值写 `config['series']`（翅膀 id 的 int 形）+ `config['name']`。
///
/// **解锁 / 进阶是多选，穿戴 / 镶嵌是单选**（用户 2026-11-08 拍板）：
/// 前两个是"一次性把能做的都做掉"的养成动作，一次挑好几只很自然；
/// 后两个是"这件东西现在是哪一只"的状态动作 —— 穿只能穿一只、羽毛只镶身上那只，
/// 多选没有意义（还会让人以为会挨个穿/镶）。
class WingPickerEditor extends StatelessWidget {
  const WingPickerEditor({
    super.key,
    required this.ctx,
    required this.config,
    required this.onChanged,
    required this.kind,
    this.forRun = false,
  });

  final DailyContext ctx;
  final Map<String, Object?> config;
  final ValueChanged<Map<String, Object?>> onChanged;
  final WingPickerKind kind;
  final bool forRun;

  /// 这一档能不能多选（见类注释）。
  bool get _multi =>
      kind == WingPickerKind.unlock || kind == WingPickerKind.advance;

  @override
  Widget build(BuildContext context) {
    final zc = context.zc;
    final info = ctx.rawInfo;
    final options0 = wingOptionsOf(
      info,
      ctx.tables?.call('WingId'),
      ctx.tables?.call('Wing'),
    );
    if (ctx.tables?.call('WingId') == null &&
        ctx.tables?.call('Wing') == null) {
      return const EmptyState(
        message: '翅膀配置表未加载，无法判断翅膀状态',
        icon: Icons.info_outline,
      );
    }

    bool keep(WingOption o) {
      if (!forRun) return true;
      return switch (kind) {
        WingPickerKind.unlock => !o.owned, // 现在能解锁的
        WingPickerKind.advance ||
        WingPickerKind.inlay ||
        WingPickerKind.wear => o.owned, // 已拥有
      };
    }

    final options = <PickerOption>[
      for (final o in options0)
        if (keep(o))
          PickerOption(
            value: asInt(o.id, orElse: -1),
            title: o.name,
            displayTitle: wingDisplayNameOf(o, ctx.tables),
            // 用户 2026-11-07：状态小标只要「已拥有 / 未拥有」两态，不许改成别的。
            note: o.owned ? '已拥有' : '未拥有',
            noteColor: o.owned ? zc.ok : zc.muted,
          ),
    ];

    return ListPickerEditor(
      options: options,
      config: config,
      onChanged: onChanged,
      header: '翅膀',
      multi: _multi,
      emptyMessage: switch (kind) {
        WingPickerKind.unlock => forRun ? '没有可解锁的翅膀' : '没有翅膀',
        WingPickerKind.advance ||
        WingPickerKind.inlay ||
        WingPickerKind.wear => forRun ? '没有已拥有的翅膀' : '没有翅膀',
      },
    );
  }
}
