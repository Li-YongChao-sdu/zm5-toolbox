import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/domain/job.dart';
import 'package:zm5/domain/plan.dart';
import 'package:zm5/domain/schedule.dart';

void main() {
  group('ScheduleConfig', () {
    test('JSON 往返：时间 / 星期 / 启用状态', () {
      final cfg = ScheduleConfig(
        enabled: false,
        times: <String>['07:30'],
        weekdays: <int>[1, 3, 5],
      );
      final back = ScheduleConfig.fromJson(cfg.toJson());
      expect(back.enabled, isFalse);
      expect(back.times, <String>['07:30']);
      expect(back.weekdays, <int>[1, 3, 5]);
    });

    test('老配置没有 enabled / 字段缺失也能读，默认每天 08:00:00', () {
      final back = ScheduleConfig.fromJson(const <String, Object?>{});
      expect(back.enabled, isTrue);
      expect(back.times, <String>['08:00:00']);
      expect(back.weekdays, isEmpty);
    });
  });

  group('JobTrigger', () {
    test('旧的 monitor 触发读成直接执行（不再有监视）', () {
      final job = Job.fromJson(const <String, Object?>{
        'id': 'j1',
        'name': '旧方案',
        'trigger': 'monitor',
        'targets': <Object?>[],
      });
      expect(job.trigger, JobTrigger.manual);
      expect(job.triggerConfig, isNull);
      expect(job.isBackground, isFalse);
    });

    test('schedule 触发保留定时配置', () {
      final job = Job.fromJson(const <String, Object?>{
        'id': 'j1',
        'name': '定时方案',
        'trigger': 'schedule',
        'triggerEnabled': true,
        'triggerConfig': <String, Object?>{
          'times': <String>['20:15'],
          'weekdays': <int>[6, 7],
        },
        'targets': <Object?>[],
      });
      expect(job.trigger, JobTrigger.schedule);
      expect(job.triggerConfig!.times, <String>['20:15']);
      expect(job.triggerConfig!.weekdays, <int>[6, 7]);
      expect(job.isBackground, isTrue);
    });
  });

  group('PlanStep / Plan 定时', () {
    test('旧 background=false 读成 autoContinue=false；新键优先', () {
      final old = PlanStep.fromJson(const <String, Object?>{
        'taskType': 'mail',
        'background': false,
      });
      expect(old.autoContinue, isFalse);
      final both = PlanStep.fromJson(const <String, Object?>{
        'taskType': 'mail',
        'background': false,
        'autoContinue': true,
      });
      expect(both.autoContinue, isTrue);
    });

    test('写盘只写 autoContinue=false，不再写旧的 background', () {
      final step = PlanStep(taskType: 'mail', autoContinue: false);
      final json = step.toJson();
      expect(json['autoContinue'], isFalse);
      expect(json.containsKey('background'), isFalse);
    });

    test('方案定时 JSON 往返', () {
      final plan = Plan(
        id: 'p1',
        name: '方案',
        steps: <PlanStep>[PlanStep(taskType: 'mail')],
        schedule: ScheduleConfig(
          times: <String>['08:30'],
          weekdays: <int>[1, 2, 3, 4, 5],
        ),
      );
      final back = Plan.fromJson(plan.toJson());
      expect(back.schedule, isNotNull);
      expect(back.schedule!.enabled, isTrue);
      expect(back.schedule!.times, <String>['08:30']);
      expect(back.schedule!.weekdays, <int>[1, 2, 3, 4, 5]);
    });

    test('没有定时的方案 = 只允许直接执行', () {
      final back = Plan.fromJson(const <String, Object?>{
        'id': 'p1',
        'name': '方案',
        'steps': <Object?>[],
      });
      expect(back.schedule, isNull);
    });
  });
}
