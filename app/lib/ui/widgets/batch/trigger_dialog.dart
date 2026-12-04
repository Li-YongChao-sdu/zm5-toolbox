import 'package:flutter/material.dart';

import '../../../domain/job.dart';
import '../../../domain/schedule.dart';
import '../../../services/background_schedule.dart';
import '../../theme.dart';
import '../../tokens.dart';
import '../zm5_button.dart';

/// 触发设置返回值：直接执行（config = null）或定时配置。
class TriggerResult {
  const TriggerResult(this.trigger, this.config);

  final JobTrigger trigger;
  final ScheduleConfig? config;
}

const List<String> _kWeekdayNames = <String>['一', '二', '三', '四', '五', '六', '日'];

String triggerNameOf(JobTrigger t) => switch (t) {
  JobTrigger.manual => '直接执行',
  JobTrigger.schedule => '定时执行',
};

/// 底部条摘要：`直接执行` / `每天 08:00:00` / `已暂停`。
String triggerSummaryOf(Job job) {
  if (job.trigger == JobTrigger.manual) return '直接执行';
  if (!job.triggerEnabled) return '已暂停';
  final cfg = job.triggerConfig;
  if (cfg == null || !cfg.enabled) return '直接执行';
  final times = cfg.times.isEmpty ? '08:00:00' : cfg.times.join('、');
  return '${_weekdaysLabel(cfg.weekdays)} $times';
}

/// Job 列表小标记。
String triggerBadgeOf(Job job) {
  if (job.trigger == JobTrigger.manual) return '直接';
  if (!job.triggerEnabled) return '⏸定时';
  final cfg = job.triggerConfig;
  if (cfg == null || !cfg.enabled) return '直接';
  return '⏱${cfg.times.isEmpty ? '08:00:00' : cfg.times.first}';
}

String _weekdaysLabel(List<int> weekdays) {
  if (weekdays.isEmpty) return '每天';
  final sorted = weekdays.toSet().toList()..sort();
  if (sorted.length == 7) return '每天';
  if (sorted.length == 5 && sorted.every((d) => d >= 1 && d <= 5)) {
    return '工作日';
  }
  if (sorted.length == 2 && sorted.contains(6) && sorted.contains(7)) {
    return '周末';
  }
  final names = sorted
      .where((d) => d >= 1 && d <= 7)
      .map((d) => _kWeekdayNames[d - 1]);
  return '周${names.join('、')}';
}

/// 一键方案的「直接执行 / 定时执行」设置。
class TriggerDialog extends StatefulWidget {
  const TriggerDialog({super.key, required this.job});

  final Job job;

  @override
  State<TriggerDialog> createState() => _TriggerDialogState();
}

class _TriggerDialogState extends State<TriggerDialog> {
  late JobTrigger _mode;
  late final TextEditingController _time;
  late final Set<int> _weekdays;
  String _error = '';

  @override
  void initState() {
    super.initState();
    final cfg = widget.job.triggerConfig ?? ScheduleConfig();
    _mode = widget.job.trigger;
    _time = TextEditingController(
      text: cfg.times.isEmpty ? '08:00:00' : cfg.times.first,
    );
    _weekdays = cfg.weekdays.toSet();
  }

  @override
  void dispose() {
    _time.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('触发设置'),
      content: SizedBox(
        width: 340,
        child: SingleChildScrollView(
          padding: EdgeInsets.zero,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              SegmentedButton<JobTrigger>(
                key: const ValueKey<String>('trigger-mode'),
                showSelectedIcon: false,
                style: const ButtonStyle(
                  visualDensity: VisualDensity.compact,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                segments: const [
                  ButtonSegment(value: JobTrigger.manual, label: Text('直接执行')),
                  ButtonSegment(
                    value: JobTrigger.schedule,
                    label: Text('定时执行'),
                  ),
                ],
                selected: <JobTrigger>{_mode},
                onSelectionChanged: (s) => setState(() {
                  _mode = s.first;
                  _error = '';
                }),
              ),
              const SizedBox(height: Gaps.md),
              if (_mode == JobTrigger.manual)
                Text(
                  '只在点「一键日常」时执行；任务没跑完是否继续由任务配置决定。',
                  style: TextStyle(
                    fontSize: Zm5Text.caption,
                    color: context.zc.muted,
                  ),
                )
              else ...[
                Row(
                  children: [
                    const SizedBox(
                      width: 68,
                      child: Text(
                        '时间',
                        style: TextStyle(fontSize: Zm5Text.body),
                      ),
                    ),
                    Expanded(
                      child: TextField(
                        key: const ValueKey<String>('trigger-time'),
                        controller: _time,
                        keyboardType: TextInputType.datetime,
                        style: const TextStyle(fontSize: Zm5Text.body),
                        decoration: const InputDecoration(hintText: 'HH:mm:ss'),
                        onChanged: (_) {
                          if (_error.isNotEmpty) setState(() => _error = '');
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: Gaps.sm),
                Text(
                  '星期（不选 = 每天）',
                  style: TextStyle(
                    fontSize: Zm5Text.caption,
                    color: context.zc.muted,
                  ),
                ),
                const SizedBox(height: Gaps.xs),
                Wrap(
                  spacing: Gaps.xs,
                  runSpacing: Gaps.xs,
                  children: [
                    for (var d = 1; d <= 7; d++)
                      FilterChip(
                        key: ValueKey<String>('trigger-weekday-$d'),
                        label: Text(_kWeekdayNames[d - 1]),
                        selected: _weekdays.contains(d),
                        visualDensity: VisualDensity.compact,
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        onSelected: (v) => setState(() {
                          if (v) {
                            _weekdays.add(d);
                          } else {
                            _weekdays.remove(d);
                          }
                        }),
                      ),
                  ],
                ),
              ],
              if (_error.isNotEmpty) ...[
                const SizedBox(height: Gaps.sm),
                Text(
                  _error,
                  style: TextStyle(
                    fontSize: Zm5Text.caption,
                    color: context.zc.danger,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        Zm5Button(
          label: '取消',
          kind: Zm5ButtonKind.ghost,
          onPressed: () => Navigator.pop(context),
        ),
        Zm5Button(
          key: const ValueKey<String>('trigger-save'),
          label: _mode == JobTrigger.schedule ? '后台运行' : '保存',
          kind: Zm5ButtonKind.primary,
          onPressed: _save,
        ),
      ],
    );
  }

  String? _normalize(String raw) {
    final t = parseHm(DateTime(2000), raw);
    return t == null ? null : formatClock(t);
  }

  void _save() {
    if (_mode == JobTrigger.manual) {
      Navigator.pop(context, const TriggerResult(JobTrigger.manual, null));
      return;
    }
    final time = _normalize(_time.text);
    if (time == null) {
      setState(() => _error = '时间格式不对，请写成 HH:mm 或 HH:mm:ss（例如 08:00:00）');
      return;
    }
    final cfg = (widget.job.triggerConfig ?? ScheduleConfig()).copy();
    cfg
      ..enabled = true
      ..times = <String>[time]
      ..weekdays = _weekdays.toList();
    Navigator.pop(context, TriggerResult(JobTrigger.schedule, cfg));
  }
}
