import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/domain/schedule.dart';
import 'package:zm5/ui/widgets/daily/schedule_dialog.dart';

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

  testWidgets('方案定时：后台运行保存时间和星期，不再有启停/危险开关', (tester) async {
    ScheduleConfig? result;
    await tester.pumpWidget(
      host((context) async {
        result = await showScheduleDialog(
          context,
          current: ScheduleConfig(enabled: false, times: <String>['08:00']),
        );
      }),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.text('方案定时'), findsOneWidget);
    expect(find.text('后台运行'), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('schedule-enabled')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey<String>('schedule-allow-danger')),
      findsNothing,
    );

    await tester.enterText(
      find.byKey(const ValueKey<String>('schedule-time')),
      '20:15',
    );
    await tester.tap(find.byKey(const ValueKey<String>('schedule-weekday-1')));
    await tester.tap(find.byKey(const ValueKey<String>('schedule-weekday-3')));
    await tester.tap(find.byKey(const ValueKey<String>('schedule-save')));
    await tester.pumpAndSettle();
    expect(result, isNotNull);
    expect(result!.enabled, isTrue);
    expect(result!.times, <String>['20:15:00'], reason: '保存一律补到秒');
    expect(result!.weekdays, <int>[1, 3]);
  });

  testWidgets('方案定时：支持秒级 HH:mm:ss', (tester) async {
    ScheduleConfig? result;
    await tester.pumpWidget(
      host((context) async {
        result = await showScheduleDialog(context);
      }),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const ValueKey<String>('schedule-time')),
      '10:00:30',
    );
    await tester.tap(find.byKey(const ValueKey<String>('schedule-save')));
    await tester.pumpAndSettle();
    expect(result, isNotNull);
    expect(result!.times, <String>['10:00:30']);
  });

  testWidgets('方案定时：旧 HH:mm 照样能保存（补成 :00）', (tester) async {
    ScheduleConfig? result;
    await tester.pumpWidget(
      host((context) async {
        result = await showScheduleDialog(
          context,
          current: ScheduleConfig(times: <String>['08:00']),
        );
      }),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('08:00'), findsOneWidget, reason: '旧配置原样回显');
    await tester.tap(find.byKey(const ValueKey<String>('schedule-save')));
    await tester.pumpAndSettle();
    expect(result!.times, <String>['08:00:00']);
  });

  testWidgets('方案定时：怪时间被拦下，不关闭弹窗', (tester) async {
    await tester.pumpWidget(
      host((context) async {
        await showScheduleDialog(
          context,
          current: ScheduleConfig(times: <String>['08:00']),
        );
      }),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey<String>('schedule-time')),
      '25:99',
    );
    await tester.tap(find.byKey(const ValueKey<String>('schedule-save')));
    await tester.pump();
    expect(find.textContaining('时间格式不对'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('schedule-save')), findsOneWidget);
  });
}
