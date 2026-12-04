import '../../../core/util.dart';
import '../../../tasks/task.dart';

/// **方案步骤的配置摘要**（`DailyStepRow` 那一颗小标签）。
///
/// 用户 2026-10-19 拍板的口径：
/// * 全部默认 → `默认`；
/// * 数字 / 开关只显示**改过**的值；选项（choice）始终显示（模式本身有意义）；
/// * **高级参数不逐个展开**：有任何高级项偏离默认，只追加一个 `高级`；
/// * 最多 [maxTokens] 个 token；超出 → 前 N-1 个 + `+剩余数`；
/// * 尊重 `visibleWhen` / `enabledWhen`（扫荡开启时不再列出时间、抖动）；
/// * 任务自带 [TaskInfo.summarize] 钩子时优先（刷图的 `3 次 · 30 秒/轮 · 刷隐藏关`）。
///
/// 返回值只用于**展示**，不参与执行；真实参数仍以 `PlanStep.params` 为准。
String planStepSummary(
  TaskInfo? info,
  Map<String, Object?> params, {
  int maxTokens = 3,
}) {
  if (info == null) return '默认';
  final custom = info.summarize;
  if (custom != null) return custom(params);

  final tokens = <String>[];
  var advancedChanged = false;
  for (final p in info.params) {
    if (!(p.visibleWhen?.call(params) ?? true)) continue;
    if (!(p.enabledWhen?.call(params) ?? true)) continue;
    final v = params.containsKey(p.key) ? params[p.key] : p.defaultValue;
    if (p.advanced) {
      if (!_isDefault(p, v)) advancedChanged = true;
      continue;
    }
    final token = _tokenOf(p, v, params);
    if (token != null && token.isNotEmpty) tokens.add(token);
  }
  // 高级项只报「有改动」，不展开具体值（要看就去点参数配置）。
  if (advancedChanged) tokens.add('高级');

  if (tokens.isEmpty) return '默认';
  final cap = maxTokens < 1 ? 1 : maxTokens;
  if (tokens.length <= cap) return tokens.join(' · ');
  final keep = cap - 1;
  final rest = tokens.length - keep;
  return '${tokens.take(keep).join(' · ')} · +$rest';
}

/// 单个参数 → 摘要 token（null = 这一项不显示）。
String? _tokenOf(
  TaskParam p,
  Object? value,
  Map<String, Object?> params,
) {
  switch (p.kind) {
    case TaskParamKind.bool:
      final on = value == true;
      final def = p.defaultValue == true;
      if (on == def) return null;
      if (on) return p.shortLabel.isNotEmpty ? p.shortLabel : p.label;
      return p.shortOff.isNotEmpty
          ? p.shortOff
          : '不${p.shortLabel.isNotEmpty ? p.shortLabel : p.label}';

    case TaskParamKind.choice:
      final i = _optionIndex(p, value);
      if (i < 0) return null;
      if (i < p.shortOptions.length && p.shortOptions[i].isNotEmpty) {
        return p.shortOptions[i];
      }
      final text = p.options[i];
      // 长选项自动去掉括号里的门槛说明（如「第 12 层（需战力 75w）」→「第 12 层」）。
      final cut = text.indexOf('（');
      return cut > 0 ? text.substring(0, cut) : text;

    case TaskParamKind.int:
      if (_isDefault(p, value)) return null;
      return _intToken(p, asInt(value, orElse: 0));

    // 时光能量兑换：换满优先；否则只有填了次数才算改过（0 = 不换 = 默认）。
    case TaskParamKind.exchange:
      if (params['exchangeFull'] == true) return '换满';
      final n = asInt(value, orElse: 0);
      return n > 0 ? '换 $n 次' : null;

    case TaskParamKind.consumptions:
      final n = value is List ? value.length : 0;
      return n > 0 ? '消耗 $n 条' : null;

    case TaskParamKind.order:
      final n = value is List ? value.length : 0;
      return n > 0 ? '优先级 $n 项' : null;

    // 专用编辑器：摘要交给任务自己的 `TaskInfo.summarize`，通用渲染不显示。
    case TaskParamKind.custom:
      return null;
  }
}

/// int 的短 token：次数 / 秒 / 抖动 / 间隔 / 百分比优先用「值 + 单位」。
String _intToken(TaskParam p, int n) {
  switch (p.key) {
    case 'times':
      return '$n 次';
    case 'clearSec':
      return '$n 秒';
    case 'jitterSec':
      return '±$n 秒';
    case 'intervalSec':
      return '间隔 $n 秒';
    case 'bossPct':
      return '$n%';
    case 'limitedSec':
      return '限时 $n 秒';
    case 'chaseSec':
      return '追击 $n 秒';
    case 'mirrorSec':
      return '镜像 $n 秒';
    case 'finalBossSec':
      return '妖王 $n 秒';
  }
  if (p.unit.isNotEmpty) return '$n${p.unit}';
  final label = p.shortLabel.isNotEmpty ? p.shortLabel : p.label;
  return '$label $n';
}

/// 是否仍是默认值（int 允许 num / 数字串的宽松比较）。
bool _isDefault(TaskParam p, Object? value) {
  if (p.kind == TaskParamKind.consumptions || p.kind == TaskParamKind.order) {
    return (value is List ? value.length : 0) == 0;
  }
  if (p.kind == TaskParamKind.int) {
    return asInt(value, orElse: p.min) == asInt(p.defaultValue);
  }
  return value == p.defaultValue;
}

/// choice 的当前下标（认不出 → -1）。
int _optionIndex(TaskParam p, Object? value) {
  for (var i = 0; i < p.options.length; i++) {
    if (p.valueAt(i) == value) return i;
  }
  return -1;
}
