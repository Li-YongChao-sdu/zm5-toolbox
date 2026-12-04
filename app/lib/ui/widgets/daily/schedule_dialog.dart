import 'package:flutter/material.dart';

import '../../../domain/schedule.dart';
import '../../../services/background_schedule.dart';
import '../../theme.dart';
import '../../tokens.dart';
import '../zm5_button.dart';

const List<String> _kWeekdayNames = <String>['一', '二', '三', '四', '五', '六', '日'];

/// 方案级定时设置：只决定“什么时候启动整份方案”，不配置任务行为。
///
/// 保存即启用；取消整条定时不在这里做，走后台页的删除。
Future<ScheduleConfig?> showScheduleDialog(
  BuildContext context, {
  ScheduleConfig? current,
  String title = '方案定时',
}) {
  return showDialog<ScheduleConfig>(
    context: context,
    builder: (_) =>
        _ScheduleDialog(current: current ?? ScheduleConfig(), title: title),
  );
}

class _ScheduleDialog extends StatefulWidget {
  const _ScheduleDialog({required this.current, required this.title});

  final ScheduleConfig current;
  final String title;

  @override
  State<_ScheduleDialog> createState() => _ScheduleDialogState();
}

class _ScheduleDialogState extends State<_ScheduleDialog> {
  late final TextEditingController _time;
  late final Set<int> _weekdays;
  String _error = '';

  @override
  void initState() {
    super.initState();
    _time = TextEditingController(
      text: widget.current.times.isEmpty ? '08:00:00' : widget.current.times.first,
    );
    _weekdays = widget.current.weekdays.toSet();
  }

  @override
  void dispose() {
    _time.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: SizedBox(
        width: 340,
        child: SingleChildScrollView(
          padding: EdgeInsets.zero,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const SizedBox(width: 68, child: Text('时间')),
                  Expanded(
                    child: TextField(
                      key: const ValueKey<String>('schedule-time'),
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
                      key: ValueKey<String>('schedule-weekday-$d'),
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
          key: const ValueKey<String>('schedule-save'),
          label: '后台运行',
          kind: Zm5ButtonKind.primary,
          onPressed: _save,
        ),
      ],
    );
  }

  void _save() {
    final t = parseHm(DateTime(2000), _time.text);
    if (t == null) {
      setState(() => _error = '时间格式不对，请写成 HH:mm 或 HH:mm:ss（例如 08:00:00）');
      return;
    }
    final cfg = widget.current.copy()
      ..enabled = true
      // 一律按到秒存：旧配置 `08:00` 读进来是 `08:00:00`，用户改过一次即升级。
      ..times = <String>[formatClock(t)]
      ..weekdays = _weekdays.toList();
    Navigator.pop(context, cfg);
  }
}
