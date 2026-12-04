import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/domain/job.dart';
import 'package:zm5/domain/schedule.dart';
import 'package:zm5/ui/widgets/batch/trigger_dialog.dart';

void main() {
  Widget host(Future<void> Function(BuildContext) onPressed) => MaterialApp(
    home: Scaffold(
      body: Builder(
        builder: (context) => TextButton(
          onPressed: () => onPressed(context),
          child: const Text('open'),
        ),
      ),
    ),
  );

  Job job({JobTrigger trigger = JobTrigger.manual, ScheduleConfig? cfg}) =>
      Job(id: 'j', name: '一键方案', trigger: trigger, triggerConfig: cfg);

  testWidgets('触发设置只剩「直接执行 / 定时执行」，没有监视', (tester) async {
    TriggerResult? result;
    await tester.pumpWidget(
      host((context) async {
        result = await showDialog<TriggerResult>(
          context: context,
          builder: (_) => TriggerDialog(job: job()),
        );
      }),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.text('直接执行'), findsWidgets);
    expect(find.text('定时执行'), findsOneWidget);
    expect(find.textContaining('监视'), findsNothing);
    expect(find.textContaining('轮循'), findsNothing);

    await tester.tap(find.text('定时执行'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey<String>('trigger-time')),
      '20:15',
    );
    await tester.tap(find.text('六'));
    await tester.tap(find.text('日'));
    expect(
      find.byKey(const ValueKey<String>('trigger-allow-danger')),
      findsNothing,
    );
    expect(find.text('后台运行'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey<String>('trigger-save')));
    await tester.pumpAndSettle();

    expect(result, isNotNull);
    expect(result!.trigger, JobTrigger.schedule);
    expect(result!.config!.times, <String>['20:15:00'], reason: '保存一律补到秒');
    expect(result!.config!.weekdays, <int>[6, 7]);
  });

  testWidgets('触发设置：支持秒级 HH:mm:ss', (tester) async {
    TriggerResult? result;
    await tester.pumpWidget(
      host((context) async {
        result = await showDialog<TriggerResult>(
          context: context,
          builder: (_) => TriggerDialog(
            job: job(trigger: JobTrigger.schedule),
          ),
        );
      }),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('08:00:00'), findsOneWidget, reason: '新配置默认到秒');
    await tester.enterText(
      find.byKey(const ValueKey<String>('trigger-time')),
      '10:00:30',
    );
    await tester.tap(find.byKey(const ValueKey<String>('trigger-save')));
    await tester.pumpAndSettle();
    expect(result!.config!.times, <String>['10:00:30']);
  });

  testWidgets('直接执行保存为 manual，不保留定时配置', (tester) async {
    TriggerResult? result;
    await tester.pumpWidget(
      host((context) async {
        result = await showDialog<TriggerResult>(
          context: context,
          builder: (_) => TriggerDialog(
            job: job(
              trigger: JobTrigger.schedule,
              cfg: ScheduleConfig(times: <String>['08:00']),
            ),
          ),
        );
      }),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('直接执行').first);
    await tester.tap(find.byKey(const ValueKey<String>('trigger-save')));
    await tester.pumpAndSettle();
    expect(result!.trigger, JobTrigger.manual);
    expect(result!.config, isNull);
  });

  test('底部摘要：直接 / 每天 / 已暂停', () {
    expect(triggerSummaryOf(job()), '直接执行');
    expect(
      triggerSummaryOf(
        job(
          trigger: JobTrigger.schedule,
          cfg: ScheduleConfig(times: <String>['08:00']),
        ),
      ),
      '每天 08:00',
      reason: '旧配置如实显示（读的时候按 :00 算）',
    );
    expect(
      triggerSummaryOf(
        job(
          trigger: JobTrigger.schedule,
          cfg: ScheduleConfig(times: <String>['10:00:30']),
        ),
      ),
      '每天 10:00:30',
    );
    final paused = job(
      trigger: JobTrigger.schedule,
      cfg: ScheduleConfig(times: <String>['08:00']),
    )..triggerEnabled = false;
    expect(triggerSummaryOf(paused), '已暂停');
  });
}
