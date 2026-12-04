import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../tasks/task.dart';
import '../theme.dart';
import '../tokens.dart';
import '../window_size.dart';
import 'consumptions_editor.dart';
import 'energy_exchange.dart';
import 'hint_icon.dart';
import 'ordered_choice_editor.dart';
import 'param_dialog_shell.dart';
import 'section_header.dart';
import 'zm5_dropdown.dart';
import 'zm5_switch.dart';

/// 「高级」分区（**可折叠**，默认收起）—— 所有任务配置界面（刷图 / 各种打图活动 /
/// 普通日常）**共用这一份**。
///
/// 为什么单独抽出来：以前「高级」在两个地方各画各的，而且都是**平铺的
/// `SectionHeader`**（压根折不了）—— 用户 2026-10-18 明确要求「高级是可折叠的、
/// 正常不用配」。收成一个控件后，两边同一条带子、同一个键、同一个默认态。
///
/// 键：`advanced-toggle`（整行点击区）/ `advanced-body`（展开后的内容），
/// 与刷图编辑器原来的键一致（测试靠它们钉形态）。
class TaskAdvancedSection extends StatefulWidget {
  const TaskAdvancedSection({
    super.key,
    required this.children,
    this.title = '高级',
    this.initiallyExpanded = false,
  });

  /// 展开后的内容（调用方自己排版）。
  final List<Widget> children;

  final String title;

  /// 首次进来是否展开。默认**收起**（「正常不用配置」）。
  final bool initiallyExpanded;

  @override
  State<TaskAdvancedSection> createState() => _TaskAdvancedSectionState();
}

class _TaskAdvancedSectionState extends State<TaskAdvancedSection> {
  late bool _open = widget.initiallyExpanded;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      // 整行都是点击区（共用 `CollapsibleHeader`，与设置页 / 刷图内联形态同一条带子）。
      CollapsibleHeader(
        key: const ValueKey<String>('advanced-toggle'),
        title: widget.title,
        expanded: _open,
        onToggle: () => setState(() => _open = !_open),
      ),
      if (_open)
        Padding(
          key: const ValueKey<String>('advanced-body'),
          padding: const EdgeInsets.only(top: 2, bottom: 2),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: widget.children,
          ),
        ),
    ],
  );
}

/// 当前可见参数里**最长 label** 的实测宽度 + 一点余量，夹在 88~118。
///
/// 打图配置对话框用它当左侧 label 列的宽度：参数少 / 标签短时不必固定占 118，
/// 弹窗能收窄，同时同一份表单里的行仍按同一宽度对齐。
double paramLabelWidthOf(
  BuildContext context,
  Iterable<TaskParam> params,
  Map<String, Object?> values,
) {
  const style = TextStyle(fontSize: Zm5Text.bodySm);
  final scaler = MediaQuery.textScalerOf(context);
  final dir = Directionality.of(context);
  var widest = 0.0;
  for (final p in params) {
    if (!(p.visibleWhen?.call(values) ?? true)) continue;
    final tp = TextPainter(
      text: TextSpan(text: p.label, style: style),
      maxLines: 1,
      textDirection: dir,
      textScaler: scaler,
    )..layout();
    widest = math.max(widest, tp.width);
  }
  return (widest + 8).clamp(88.0, 118.0);
}

/// **唯一一份任务参数表单**：刷图 / 活动 boss / 福禄寿 / 镇妖塔 / 藏宝洞 /
/// 灵宠试炼 / 普通日常都走这里。
///
/// 它只负责渲染，不持状态：
/// * [params] 由调用方按「普通区 / 高级区」先分好（`p.advanced`）；
/// * [values] 是当前草稿；
/// * [onChanged] 只写值（打字不重建）；
/// * [onCommit] 落定（开关 / 下拉 / 输入框失焦 / 回车后重建）。
///
/// 可见性 / 置灰 / 道具候选全部由 [TaskParam] 的声明现算 —— 同一个控件在
/// 切关卡、切难度后会跟着变，不需要每个页面各写一套 `if`。
class TaskParamForm extends StatelessWidget {
  const TaskParamForm({
    super.key,
    required this.params,
    required this.values,
    required this.onChanged,
    required this.onCommit,
    this.labelWidth = 118,
    this.fixedLabel = true,
    this.readOnly = false,
    this.dense = false,
    this.singleColumn = false,
    this.singleRow = false,
  });

  final List<TaskParam> params;
  final Map<String, Object?> values;
  final void Function(String key, Object? value) onChanged;
  final VoidCallback onCommit;

  /// label 固定宽度（两列时行与行对齐）；窄到放不下时让 label 自己换行。
  final double labelWidth;

  /// true = 定宽 label（打图表单）；false = 按内容自适应（普通任务弹窗）。
  final bool fixedLabel;

  /// **只读查看**（内置默认值模板）：每格都置灰、不接收点击，但「高级」折叠
  /// 仍可展开 —— 只挡改值，不挡看。
  final bool readOnly;

  /// 紧凑形态：行高与上下留白收一档（打图类简单弹窗用）。
  final bool dense;

  /// true = 强制单列（参数少时不留半列空白）。
  final bool singleColumn;

  /// true = 所有参数**并排同一行**、各占一半（活动 BOSS：左边次数、
  /// 右边挑战噩梦，用户 2026-11-12 要求一行放完且分布均匀）。
  final bool singleRow;

  /// 实际是否按定宽 label 排：并排一行时一半宽度经不起 88dp 的 label，
  /// label 改成按内容收缩（与普通任务的单列形态同一套）。
  bool get _fixedLabel => fixedLabel && !singleRow;

  @override
  Widget build(BuildContext context) {
    final lw = labelWidth;
    // 手机（<600dp）改**单列**：固定两列时每格只有 ~165dp，label 会被压成
    // 「时」「剩」「法」这种一个字（用户 2026-10-19 的截图）。桌面保持两列；
    // 打图类简单弹窗强制单列（参数很少，不留半列空白）。
    final columns = singleColumn
        ? 1
        : (MediaQuery.sizeOf(context).width < kCompactMaxWidth ? 1 : 2);
    final cells = <({TaskParam p, Widget cell})>[
      for (final p in params)
        if (p.visibleWhen?.call(values) ?? true)
          (
            p: p,
            cell: Padding(
              padding: EdgeInsets.symmetric(vertical: dense ? 1 : 2),
              child: _gatedCell(context, p, lw),
            ),
          ),
    ];
    if (singleRow) {
      // 一半宽度经不起 88dp 的定宽 label，靠 `_fixedLabel` 让 label 按内容收缩。
      return Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: <Widget>[
          for (var i = 0; i < cells.length; i++) ...<Widget>[
            if (i > 0) const SizedBox(width: Gaps.md),
            Expanded(child: cells[i].cell),
          ],
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: _cellGrid(cells, columns),
    );
  }

  /// 一格参数 + 两道门：
  /// * [TaskParam.enabledWhen] / [TaskParam.disabledReason] → 置灰；
  /// * `disabledReason` 非空时，下面补一行原因。
  ///
  /// **布尔项当前开着时仍可点**（只能关掉）—— 否则一打开就再也关不掉
  /// （2026-10-18 实测 bug）。
  Widget _gatedCell(BuildContext context, TaskParam p, double lw) {
    final reason = p.disabledReason?.call(values) ?? '';
    final boolOn = p.kind == TaskParamKind.bool && values[p.key] == true;
    final enabled =
        !readOnly &&
        (p.enabledWhen?.call(values) ?? true) &&
        !(reason.isNotEmpty && !boolOn);
    final cell = _enable(enabled, p.key, _paramCell(context, p, lw));
    if (reason.isEmpty) return cell;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        cell,
        Padding(
          key: ValueKey<String>('reason-${p.key}'),
          padding: EdgeInsets.fromLTRB(_fixedLabel ? lw + 6 : 0, 1, 0, 1),
          child: Text(
            reason,
            style: TextStyle(fontSize: Zm5Text.micro, color: context.zc.warn),
          ),
        ),
      ],
    );
  }

  Widget _paramCell(BuildContext context, TaskParam p, double lw) =>
      switch (p.kind) {
        TaskParamKind.bool => _boolRow(context, p, lw),
        TaskParamKind.consumptions => ConsumptionsEditor(
          param: p,
          value: values[p.key],
          options: p.consumableOptionsFor?.call(values) ?? p.consumableOptions,
          targets:
              p.consumptionTargetsFor?.call(values) ?? p.consumptionTargets,
          onChanged: (list) {
            onChanged(p.key, list);
            onCommit();
          },
        ),
        TaskParamKind.int => Padding(
          padding: EdgeInsets.symmetric(vertical: dense ? 1 : 2),
          child: _intField(context, p, lw),
        ),
        TaskParamKind.choice => _choiceRow(context, p, lw),
        TaskParamKind.exchange => _exchangeRow(context, p, lw),
        TaskParamKind.order => OrderChoiceEditor(
          param: p,
          value: values[p.key],
          onChanged: (list) {
            onChanged(p.key, list);
            onCommit();
          },
        ),
        // 专用编辑器（目前只有羽毛洗练）：正文由参数弹窗整块替换，
        // 这里只兜底一个空占位，避免 switch 不完整。
        TaskParamKind.custom => const SizedBox.shrink(),
      };

  /// 一行 label + **紧贴文字的**问号（[TaskParam.hint]，空则不挂）。
  ///
  /// 定宽形态下整块仍占 `lw + HintIcon.hitSize`（行与行右侧控件照样对齐），
  /// 但问号画在文字右侧 —— 短标签不会在字和问号之间空出一大段（用户 2026-11-12）。
  Widget _labelText(
    String text, {
    String hint = '',
    Key? key,
    required double lw,
  }) {
    final label = Text(
      text,
      maxLines: _fixedLabel ? 2 : 1,
      softWrap: _fixedLabel,
      overflow: TextOverflow.ellipsis,
      style: const TextStyle(fontSize: Zm5Text.bodySm),
    );
    final hintOrGap = hint.isEmpty
        ? const SizedBox(width: HintIcon.hitSize)
        : HintIcon(hint);
    if (_fixedLabel) {
      return Flexible(
        key: key,
        child: SizedBox(
          width: lw + HintIcon.hitSize,
          child: Align(
            alignment: Alignment.centerLeft,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[Flexible(child: label), hintOrGap],
            ),
          ),
        ),
      );
    }
    return Flexible(
      key: key,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[Flexible(child: label), hintOrGap],
      ),
    );
  }

  /// 布尔项：左边 label + 问号，右边一枚开关。
  ///
  /// * [TaskParam.toggleOnly]：**只画一枚「字在框里」的开关**（文案收进框内），
  ///   左边不再单占一列 —— 挑战噩梦 / 速通 / 不强化饰品这类「开关就是全部」的
  ///   项不再写两遍同一句话、也不再把窄弹窗撑出一大片空白（用户 2026-11-12）；
  /// * 其余：左边标签 + 问号，右边紧凑原生开关（标签已经有字，框里就不再抄一遍）。
  Widget _boolRow(BuildContext context, TaskParam p, double lw) {
    final on = values[p.key] == true;
    void toggle() {
      onChanged(p.key, !on);
      onCommit();
    }

    if (p.toggleOnly) {
      final text = p.shortLabel.isNotEmpty ? p.shortLabel : p.label;
      return Padding(
        key: ValueKey<String>('row-${p.key}'),
        padding: EdgeInsets.symmetric(vertical: dense ? 1 : 2),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Zm5SlimToggle(
              switchKey: ValueKey<String>('switch-${p.key}'),
              value: on,
              label: text,
              tooltip: p.hint.isEmpty ? null : p.hint,
              onChanged: toggle,
              padHorizontal: 8,
            ),
            if (p.hint.isNotEmpty) HintIcon(p.hint),
          ],
        ),
      );
    }
    return SizedBox(
      key: ValueKey<String>('row-${p.key}'),
      height: dense ? 30 : 34,
      child: Row(
        children: <Widget>[
          _labelText(
            p.label,
            hint: p.hint,
            lw: lw,
            key: ValueKey<String>('label-${p.key}'),
          ),
          const SizedBox(width: Gaps.sm),
          Expanded(
            child: Align(
              alignment: Alignment.centerRight,
              child: Zm5Switch(
                switchKey: ValueKey<String>('switch-${p.key}'),
                value: on,
                width: 36,
                height: 22,
                onChanged: (b) {
                  onChanged(p.key, b);
                  onCommit();
                },
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// 置灰 + 禁用（不接收点击）一个控件；[enabled] = true 时原样返回。
  Widget _enable(bool enabled, String key, Widget child) => enabled
      ? child
      : Opacity(
          key: ValueKey<String>('disabled-$key'),
          opacity: 0.4,
          child: IgnorePointer(ignoring: true, child: child),
        );

  /// `<label> [ 输入框 ] <单位>` —— 纯输入框（不带步进；越界自动夹回）。
  Widget _intField(BuildContext context, TaskParam p, double lw) {
    final v = values[p.key];
    final iv = v is num ? v.toInt() : p.min;
    final unit = paramUnitOf(p.key);
    final field = KeyedSubtree(
      key: ValueKey<String>('int-${p.key}'),
      child: SizedBox(
        width: 74,
        child: TextFormField(
          key: ValueKey<String>('field-${p.key}'),
          initialValue: '$iv',
          keyboardType: TextInputType.number,
          // 数字水平居中；行的 crossAxisAlignment = center 保证框与左右文字垂直居中。
          textAlign: TextAlign.center,
          textAlignVertical: TextAlignVertical.center,
          style: const TextStyle(fontSize: Zm5Text.bodySm),
          decoration: const InputDecoration(
            isDense: true,
            contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          ),
          onChanged: (s) {
            final n = int.tryParse(s.trim());
            if (n == null) return;
            onChanged(p.key, n.clamp(p.min, p.max));
          },
          onEditingComplete: onCommit,
          onTapOutside: (_) => onCommit(),
        ),
      ),
    );
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: <Widget>[
        _labelText(
          p.label,
          hint: _fixedLabel ? p.hint : _intRangeHint(p),
          lw: lw,
          key: ValueKey<String>('label-${p.key}'),
        ),
        const SizedBox(width: 5),
        // 程序化改默认值（切关卡 / 切难度）时，`initialValue` 变化不会刷新已有输入框；
        // 给同步键套一个值相关 key，值一变整格重建。打字时不重建（onChanged 不通知）。
        KeyedSubtree(key: ValueKey<String>('sync-${p.key}-$iv'), child: field),
        const SizedBox(width: 3),
        Text(
          unit,
          style: TextStyle(
            fontSize: Zm5Text.captionSm,
            color: context.zc.muted,
          ),
        ),
      ],
    );
  }

  /// int 行 label 旁问号的文案：原有说明 + 取值范围（没说明就只给范围）。
  String _intRangeHint(TaskParam p) {
    final range = '范围 ${p.min} ~ ${p.max}';
    return p.hint.isEmpty ? range : '${p.hint}\n$range';
  }

  /// 时光能量兑换：`次数 ? [框] [换满]` 一行（用户 2026-11-12 的「紧凑两件套」）。
  ///
  /// 「换满」不再是单独一行 label + 开关，它的值仍写在兄弟参数
  /// `exchangeFull` 里 —— 任务侧照旧用 `exchangeFullOf(params)` 读，
  /// 弹窗外壳也照样把这个键存进方案。
  Widget _exchangeRow(BuildContext context, TaskParam p, double lw) {
    final v = values[p.key];
    final n = v is num ? v.toInt() : p.min;
    final full = values[kExchangeFullParamKey] == true;
    return Padding(
      key: ValueKey<String>('row-${p.key}'),
      padding: EdgeInsets.symmetric(vertical: dense ? 1 : 2),
      child: Row(
        children: <Widget>[
          _labelText(
            p.label,
            hint: p.hint,
            lw: lw,
            key: ValueKey<String>('label-${p.key}'),
          ),
          const SizedBox(width: Gaps.sm),
          EnergyExchangeFields(
            times: n.clamp(0, p.max),
            timesMax: p.max,
            onTimes: (x) => onChanged(p.key, x),
            onTimesCommit: onCommit,
            timesKey: ValueKey<String>('field-${p.key}'),
            full: full,
            onFull: (b) {
              onChanged(kExchangeFullParamKey, b);
              onCommit();
            },
            fullKey: const ValueKey<String>('switch-exchangeFull'),
          ),
        ],
      ),
    );
  }

  Widget _choiceRow(BuildContext context, TaskParam p, double lw) {
    if (p.optionsFor != null) {
      final opts = p.optionsFor!(values);
      final vals = <Object?>[for (final o in opts) o.value];
      var sel = values[p.key];
      // 当前值不在动态选项里（换了关卡）→ 兜底取第一个可选项。
      if (!vals.contains(sel)) {
        sel = null;
        for (final o in opts) {
          if (o.disabledReason.isEmpty) {
            sel = o.value;
            break;
          }
        }
      }
      return Row(
        children: <Widget>[
          _labelText(p.label, hint: p.hint, lw: lw),
          const SizedBox(width: Gaps.sm),
          // 排布与普通下拉一致：fitWidth 用 Flexible 收窄，否则 Expanded 撑满。
          if (p.fitWidth)
            Flexible(child: _dynamicSelect(p, sel, opts))
          else
            Expanded(child: _dynamicSelect(p, sel, opts)),
        ],
      );
    }
    if (p.optionDisabled != null) {
      return Row(
        children: <Widget>[
          _labelText(p.label, hint: p.hint, lw: lw),
          const SizedBox(width: Gaps.sm),
          Expanded(child: _greyedChoice(context, p)),
        ],
      );
    }
    final optionVals = <Object?>[
      for (var i = 0; i < p.options.length; i++) p.valueAt(i),
    ];
    final v = values[p.key];
    // 当前值不在选项里（旧方案 / 换了层）→ 兜底取**第一个可选**的项：
    // 落到一个灰项上会显示成"已选中但不能点"，等于把人锁死。
    var sel = v;
    if (!optionVals.contains(v)) {
      sel = null;
      for (var i = 0; i < optionVals.length; i++) {
        if (p.optionEnabled?[i] ?? true) {
          sel = optionVals[i];
          break;
        }
      }
    }
    return Row(
      children: <Widget>[
        _labelText(p.label, hint: p.hint, lw: lw),
        const SizedBox(width: Gaps.sm),
        // `fitWidth` = 这一项**闭合状态的框也按内容收窄**（用户 2026-10-22：
        // 「第 16 层」这种短文案不该占满整行）。用 `Flexible`（松约束）——
        // `Expanded` 会把框强行拉到整行宽，光改弹出菜单宽度没用。
        if (p.fitWidth)
          Flexible(child: _choiceSelect(p, sel))
        else
          Expanded(child: _choiceSelect(p, sel)),
      ],
    );
  }

  /// 动态下拉本体（optionsFor）：参数与 [_choiceSelect] 完全一致。
  Widget _dynamicSelect(TaskParam p, Object? sel, List<DynamicOption> opts) =>
      Zm5Select<Object?>(
        key: ValueKey<String>('choice-${p.key}'),
        value: sel,
        bordered: true,
        minWidth: 160,
        maxWidth: 320,
        fitContent: p.fitWidth,
        items: <Zm5Option<Object?>>[
          for (final o in opts)
            Zm5Option(
              o.value,
              o.disabledReason.isEmpty
                  ? o.label
                  : '${o.label} · ${o.disabledReason}',
              enabled: o.disabledReason.isEmpty,
            ),
        ],
        onChanged: (o) {
          onChanged(p.key, o);
          onCommit();
        },
      );

  /// 下拉本体（`fitWidth` / 普通两种排布共用，避免两处各写一份 items）。
  Widget _choiceSelect(TaskParam p, Object? sel) => Zm5Select<Object?>(
    key: ValueKey<String>('choice-${p.key}'),
    value: sel,
    bordered: true,
    minWidth: 160,
    maxWidth: 320,
    fitContent: p.fitWidth,
    items: <Zm5Option<Object?>>[
      for (var i = 0; i < p.options.length; i++)
        Zm5Option(
          p.valueAt(i),
          p.options[i],
          enabled: p.optionEnabled?[i] ?? true,
        ),
    ],
    onChanged: (o) {
      onChanged(p.key, o);
      onCommit();
    },
  );

  /// 置灰下拉：选项可分组、可禁用（禁用显示原因）。
  Widget _greyedChoice(BuildContext context, TaskParam p) {
    final v = values[p.key];
    final disabled = p.optionDisabled!;
    final groups = p.optionGroups;
    final items = <Zm5Option<Object?>>[];
    for (var i = 0; i < p.options.length; i++) {
      final g = (groups != null && i < groups.length) ? groups[i] : '';
      final reason = i < disabled.length ? disabled[i] : '';
      items.add(
        Zm5Option<Object?>(
          p.valueAt(i),
          reason.isEmpty ? p.options[i] : '${p.options[i]} · $reason',
          enabled: reason.isEmpty,
          group: g.isEmpty ? null : g,
        ),
      );
    }
    final has = items.any((it) => it.value == v && it.enabled);
    return Zm5SelectFormField<Object?>(
      value: has ? v : null,
      items: items,
      onChanged: (o) {
        onChanged(p.key, o);
        onCommit();
      },
    );
  }

  /// 把一串单元格按**每行 [columns] 个**铺成 `Row`（`Expanded` 等分，行首左、
  /// 行尾右；落单时右格留白）。普通区 / 高级区共用，保证两区排版一致。
  ///
  /// 手机走单列（`columns == 1`）：每格整行铺满，label 与输入框不再互相挤压。
  /// 宽控件（道具消耗）整行铺满；它前面累计的半格先收成整行。
  List<Widget> _cellGrid(
    List<({TaskParam p, Widget cell})> cells,
    int columns,
  ) {
    if (columns <= 1) {
      return <Widget>[for (final e in cells) e.cell];
    }
    final rows = <Widget>[];
    final half = <Widget>[];
    void flush() {
      while (half.isNotEmpty) {
        final left = half.removeAt(0);
        final right = half.isNotEmpty ? half.removeAt(0) : null;
        rows.add(
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Expanded(child: left),
              const SizedBox(width: Gaps.lg),
              Expanded(child: right ?? const SizedBox.shrink()),
            ],
          ),
        );
      }
    }

    for (final e in cells) {
      // 道具消耗 / 显式声明 wide 的参数：先收掉前面的半格，再整行铺满。
      if (e.p.kind == TaskParamKind.consumptions ||
          e.p.kind == TaskParamKind.order ||
          e.p.kind == TaskParamKind.custom ||
          // 兑换两件套也整行铺满（半格放不下「标签 + 问号 + 框 + 换满」）。
          e.p.kind == TaskParamKind.exchange ||
          e.p.wide) {
        flush();
        rows.add(e.cell);
      } else {
        half.add(e.cell);
      }
    }
    flush();
    return rows;
  }
}
