import 'package:flutter/material.dart';

import '../../../services/dungeon_item_ui.dart';
import '../../theme.dart';
import '../../tokens.dart';
import '../zm5_button.dart';
import '../zm5_dropdown.dart';

/// 「材料处理」对话框 —— 主线 / 精英配置弹窗里的二级弹窗。
///
/// 口径（用户 2026-11-03，需求 4；同日四/五轮调整布局）：
/// * **全部材料阶段**一条不落（太虚 / 神将 / 摇光 …，来自 `EquAdvance` 套名）；
/// * 每行三列、列头对齐：**阶段 | 处理（不处理/出售/高换低）| 换到（目标阶）**，
///   「换到」仅高换低时出现，悬停看会换成哪些材料；
/// * 顶部**批量区两行**：`范围 [阶] → [阶]` / `[动作] [目标阶] …… [应用到范围]`；
///   应用后套到范围内每一条（选「高换低 → X」时，低于 X 的阶段自动变「不处理」）；
/// * 下拉一律复用 [Zm5Select]；**弹窗宽 = 三列内容宽**（267，紧凑纤细）。
///
/// 纯选择界面：不发请求；结果以 [MaterialPlan] 返回（null = 取消，不动原配置）。
class MaterialDealDialog extends StatefulWidget {
  const MaterialDealDialog({
    super.key,
    required this.tables,
    required this.initial,
  });

  /// 配置表取数（阶段名 / 材料名）；null = 缺表（弹窗仍可配，名字显示「第 N 阶」）。
  final Object? Function(String)? tables;

  /// 打开时的已有配置。
  final MaterialPlan initial;

  /// 入口：返回新配置；取消返回 null。
  static Future<MaterialPlan?> show(
    BuildContext context, {
    required Object? Function(String)? tables,
    required MaterialPlan initial,
  }) =>
      showDialog<MaterialPlan>(
        context: context,
        builder: (_) => MaterialDealDialog(tables: tables, initial: initial),
      );

  @override
  State<MaterialDealDialog> createState() => _MaterialDealDialogState();
}

/// 弹窗内容宽 = 三列（阶段 96 + 处理 76 + 换到 63）+ 行左右 padding 4。
/// 不再额外留 32：以前多出的那一截就显示成「换到」列右侧的大块空白。
const double _dialogWidth = 240;
const double _colStage = 96;
const double _colAct = 76;

/// 「换到」目标阶列：窄下拉即可（材料名悬停可看）。
const double _colTarget = 63;

/// 批量区两行的左侧标签列（范围 / 动作），让两行左缘对齐。
const double _labelCol = 30;

class _MaterialDealDialogState extends State<MaterialDealDialog> {
  late MaterialPlan _plan;
  late int _rangeFrom;
  late int _rangeTo;
  MaterialAct _rangeAct = MaterialAct.keep;
  int? _rangeTarget;
  late final int _maxStage;
  late final StageCatalog _stages;

  @override
  void initState() {
    super.initState();
    _plan = widget.initial;
    _maxStage = PropExchangeIndex.fromTables(widget.tables).maxStages;
    _stages = StageCatalog.fromTables(widget.tables);
    _rangeFrom = 1;
    _rangeTo = _stageTop;
  }

  int get _stageTop => _maxStage <= 0 ? 1 : _maxStage;

  /// 应用到范围：**就地写进表格，弹窗不关**（用户 2026-11-03 七轮补丁 ——
  /// 一点就把窗关掉的话，想连改几段范围得反复重开；只有「确定」才收窗）。
  void _applyRange() => setState(
        () => _plan = _plan.applyRange(
          from: _rangeFrom,
          to: _rangeTo,
          act: _rangeAct,
          target: _rangeTarget,
        ),
      );

  String _stageName(int s) {
    final n = _stages.nameOf(s);
    return n == null || n.isEmpty ? '第 $s 阶' : n;
  }

  /// 换到 [to] 阶会拿到哪些材料（下拉的 tooltip / 缺表兜底文案）。
  String _targetTooltip(int to) {
    final names = exchangeTargetNames(widget.tables, to);
    return names.isEmpty ? '配置表里没有这一阶段的材料' : names.join('、');
  }

  @override
  Widget build(BuildContext context) {
    final zc = context.zc;
    return AlertDialog(
      title: const Text('材料处理'),
      // 紧凑：去掉 AlertDialog 默认的 24 上下留白（用户 2026-11-09）。
      titlePadding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      contentPadding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
      actionsPadding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
      content: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: _dialogWidth,
          maxHeight: MediaQuery.of(context).size.height * 0.62,
        ),
        child: SizedBox(
          width: _dialogWidth,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _rangeRows(context, zc),
              const SizedBox(height: Gaps.xs),
              _headRow(zc),
              const SizedBox(height: 2),
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      // 从最高阶往下排（高阶材料才是平时要处理的）。
                      for (var s = _stageTop; s >= 1; s--)
                        _stageRow(context, s, _plan.ruleOf(s)),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        Zm5Button(
          label: '取消',
          kind: Zm5ButtonKind.ghost,
          onPressed: () => Navigator.of(context).pop(),
        ),
        Zm5Button(
          label: '确定',
          kind: Zm5ButtonKind.primary,
          onPressed: () => Navigator.of(context).pop(_plan),
        ),
      ],
    );
  }

  // --------------------------------------------------------------- 批量区

  /// 批量区**两行**，同一套栅格（用户 2026-11-09：两行分布要均匀）：
  /// * 第一行：`范围 [从] → [到]`；
  /// * 第二行：`动作 [动作] [换到] …… [应用]`。
  Widget _rangeRows(BuildContext context, Zm5Colors zc) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              SizedBox(width: _labelCol, child: Text('范围', style: _labelStyle(zc))),
              const SizedBox(width: Gaps.xs),
              SizedBox(
                width: 78,
                child: _stageDropdown(
                  value: _rangeFrom.clamp(1, _stageTop),
                  onChanged: (v) => setState(() => _rangeFrom = v),
                ),
              ),
              SizedBox(
                width: 20,
                child: Text('→', textAlign: TextAlign.center, style: _labelStyle(zc)),
              ),
              SizedBox(
                width: 78,
                child: _stageDropdown(
                  value: _rangeTo.clamp(1, _stageTop),
                  onChanged: (v) => setState(() => _rangeTo = v),
                ),
              ),
              const Spacer(),
            ],
          ),
          const SizedBox(height: Gaps.xs),
          Row(
            children: <Widget>[
              SizedBox(width: _labelCol, child: Text('动作', style: _labelStyle(zc))),
              const SizedBox(width: Gaps.xs),
              SizedBox(
                width: 78,
                child: _actDropdown(
                  value: _rangeAct,
                  target: _rangeTarget,
                  onChanged: (act, target) => setState(() {
                    _rangeAct = act;
                    _rangeTarget = target;
                  }),
                ),
              ),
              SizedBox(
                width: _colTarget,
                child: _rangeAct == MaterialAct.exchange
                    ? _targetDropdown(
                        _rangeTarget ?? 1,
                        (v) => setState(() => _rangeTarget = v),
                      )
                    : const SizedBox.shrink(),
              ),
              const Spacer(),
              Zm5Button(
                key: const ValueKey<String>('material-apply-range'),
                label: '应用',
                kind: Zm5ButtonKind.tonal,
                onPressed: _applyRange,
              ),
            ],
          ),
        ],
      );

  // --------------------------------------------------------------- 表格

  /// 表头与数据行走同一个 `Row` 结构，天然对齐；「换到」列固定窄宽。
  TextStyle _labelStyle(Zm5Colors zc) =>
      TextStyle(fontSize: Zm5Text.captionSm, color: zc.muted);

  Widget _headRow(Zm5Colors zc) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2),
        child: Row(
          children: <Widget>[
            SizedBox(
                width: _colStage,
                child: Text('阶段', style: _labelStyle(zc))),
            SizedBox(
                width: _colAct,
                child: Text('处理', style: _labelStyle(zc))),
            SizedBox(
                width: _colTarget,
                child: Text('换到', style: _labelStyle(zc))),
          ],
        ),
      );

  Widget _stageRow(BuildContext context, int s, MaterialRule rule) {
    final zc = context.zc;
    final active = !rule.isKeep;
    final exchange = rule.act == MaterialAct.exchange;
    return Container(
      key: ValueKey<String>('material-stage-$s'),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: Theme.of(context).dividerColor, width: 0.5)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 1),
      child: Row(
        children: <Widget>[
          SizedBox(
            width: _colStage,
            child: Text(
              _stageName(s),
              style: TextStyle(
                fontSize: Zm5Text.body,
                color: active ? null : zc.muted,
              ),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          SizedBox(
            width: _colAct,
            child: _actDropdown(
              value: rule.act,
              target: rule.to,
              onChanged: (act, target) => setState(() {
                _plan = _withRule(
                  s,
                  act == MaterialAct.keep
                      ? const MaterialRule.keep()
                      : MaterialRule(act, target),
                );
              }),
            ),
          ),
          SizedBox(
            width: _colTarget,
            child: exchange
                ? _targetDropdown(rule.to ?? 1, (v) => setState(() {
                    _plan = _withRule(s, MaterialRule(rule.act, v));
                  }))
                : const SizedBox.shrink(),
          ),
        ],
      ),
    );
  }

  MaterialPlan _withRule(int stage, MaterialRule rule) {
    final rules = <int, MaterialRule>{..._plan.rules};
    if (rule.isKeep) {
      rules.remove(stage);
    } else {
      rules[stage] = rule;
    }
    return MaterialPlan(rules);
  }

  // --------------------------------------------------------------- 控件

  /// 阶段下拉（批量区的范围两端用）。
  Widget _stageDropdown({required int value, required ValueChanged<int> onChanged}) =>
      Zm5Select<int>(
        value: value.clamp(1, _stageTop),
        items: <Zm5Option<int>>[
          for (var s = 1; s <= _stageTop; s++)
            Zm5Option<int>(s, _stageName(s)),
        ],
        onChanged: onChanged,
        bordered: false,
        fitContent: true,
        minWidth: 72,
        maxWidth: 140,
      );

  /// 「处理」三选（不处理 / 出售 / 高换低）——窄下拉，不吃列宽。
  Widget _actDropdown({
    required MaterialAct value,
    int? target,
    required void Function(MaterialAct act, int? target) onChanged,
  }) =>
      Zm5Select<MaterialAct>(
        value: value,
        items: const <Zm5Option<MaterialAct>>[
          Zm5Option<MaterialAct>(MaterialAct.keep, '不处理'),
          Zm5Option<MaterialAct>(MaterialAct.sell, '出售'),
          Zm5Option<MaterialAct>(MaterialAct.exchange, '高换低'),
        ],
        onChanged: (v) => onChanged(v, target),
        bordered: false,
        fitContent: true,
        minWidth: 60,
        maxWidth: 88,
      );

  /// 「换到」目标阶下拉（仅高换低时出现；悬停看会换成哪些材料）。
  Widget _targetDropdown(int value, ValueChanged<int> onChanged) => Tooltip(
        message: _targetTooltip(value),
        child: Zm5Select<int>(
          value: value.clamp(1, _stageTop),
          items: <Zm5Option<int>>[
            for (var s = 1; s <= _stageTop; s++)
              Zm5Option<int>(s, _stageName(s)),
          ],
          onChanged: onChanged,
          bordered: false,
          fitContent: true,
          minWidth: 52,
          maxWidth: 63,
        ),
      );
}
