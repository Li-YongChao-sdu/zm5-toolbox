import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/domain/job.dart';
import 'package:zm5/domain/schedule.dart';
import 'package:zm5/services/background_schedule.dart';

Job job({
  List<String> times = const <String>['08:00'],
  List<int> weekdays = const <int>[],
}) => Job(
  id: 'j',
  name: 'j',
  trigger: JobTrigger.schedule,
  triggerConfig: JobTriggerConfig(times: times, weekdays: weekdays),
);

void main() {
  test('每天 08:00：今天没过就今天，过了就明天', () {
    final cfg = job().triggerConfig;
    expect(
      nextScheduleFor(cfg, DateTime(2026, 10, 23, 7, 59)),
      DateTime(2026, 10, 23, 8, 0),
    );
    expect(
      nextScheduleFor(cfg, DateTime(2026, 10, 23, 8, 0)),
      DateTime(2026, 10, 24, 8, 0),
      reason: '整点已到，下一次是明天（宽限由 dueScheduleFor 负责）',
    );
  });

  test('weekdays：只在周一~周五触发', () {
    final cfg = job(weekdays: <int>[1, 2, 3, 4, 5]).triggerConfig;
    // 2026-10-23 是周五；20:00 已过 → 下一次是周一 08:00。
    expect(
      nextScheduleFor(cfg, DateTime(2026, 10, 23, 20, 0)),
      DateTime(2026, 10, 26, 8, 0),
    );
  });

  test('dueScheduleFor：30 分钟宽限内算这次，超过就跳过', () {
    final cfg = job().triggerConfig;
    expect(
      dueScheduleFor(cfg, DateTime(2026, 10, 23, 8, 10)),
      DateTime(2026, 10, 23, 8, 0),
    );
    expect(dueScheduleFor(cfg, DateTime(2026, 10, 23, 8, 31)), isNull);
  });

  test('dueScheduleFor：已触发过的 key 不重复', () {
    final cfg = job().triggerConfig;
    final at = DateTime(2026, 10, 23, 8, 0);
    expect(
      dueScheduleFor(
        cfg,
        DateTime(2026, 10, 23, 8, 5),
        lastFiredKey: scheduleKey(at),
      ),
      isNull,
    );
  });

  test('parseHm / nextMidnight', () {
    expect(
      parseHm(DateTime(2026, 1, 1), '23:59'),
      DateTime(2026, 1, 1, 23, 59),
    );
    expect(parseHm(DateTime(2026, 1, 1), '24:00'), isNull);
    expect(nextMidnight(DateTime(2026, 1, 1, 12)), DateTime(2026, 1, 2));
  });

  group('秒级定时（HH:mm:ss）', () {
    test('parseHm 收秒；旧 HH:mm 按 :00 读', () {
      final day = DateTime(2026, 1, 1);
      expect(parseHm(day, '10:00:30'), DateTime(2026, 1, 1, 10, 0, 30));
      expect(parseHm(day, '10:00'), DateTime(2026, 1, 1, 10, 0, 0));
      expect(parseHm(day, ' 10:00:07 '), DateTime(2026, 1, 1, 10, 0, 7));
      expect(parseHm(day, '10:00:60'), isNull, reason: '秒越界');
      expect(parseHm(day, '10:0:30'), isNull, reason: '分必须两位');
      expect(parseHm(day, '10:00:30:1'), isNull);
    });

    test('nextScheduleFor 精确到秒（10:00:30 不是 10:00:00）', () {
      final cfg = job(times: <String>['10:00:30']).triggerConfig;
      expect(
        nextScheduleFor(cfg, DateTime(2026, 10, 23, 10, 0, 29)),
        DateTime(2026, 10, 23, 10, 0, 30),
      );
      expect(
        nextScheduleFor(cfg, DateTime(2026, 10, 23, 10, 0, 30)),
        DateTime(2026, 10, 24, 10, 0, 30),
        reason: '到点那一刻算“已过”，下一次是明天',
      );
    });

    test('dueScheduleFor 到点才触发，30 分钟宽限不变', () {
      final cfg = job(times: <String>['10:00:30']).triggerConfig;
      expect(dueScheduleFor(cfg, DateTime(2026, 10, 23, 10, 0, 29)), isNull);
      expect(
        dueScheduleFor(cfg, DateTime(2026, 10, 23, 10, 0, 31)),
        DateTime(2026, 10, 23, 10, 0, 30),
      );
      expect(dueScheduleFor(cfg, DateTime(2026, 10, 23, 10, 31)), isNull);
    });

    test('同一分钟仍然只跑一次：去重键不含秒', () {
      expect(
        scheduleKey(DateTime(2026, 10, 23, 10, 0, 30)),
        scheduleKey(DateTime(2026, 10, 23, 10, 0)),
      );
      final cfg = job(times: <String>['10:00:30']).triggerConfig;
      expect(
        dueScheduleFor(
          cfg,
          DateTime(2026, 10, 23, 10, 0, 31),
          // 升级前用 HH:mm 记的 key 照样挡得住：旧记录不重复触发。
          lastFiredKey: scheduleKey(DateTime(2026, 10, 23, 10, 0)),
        ),
        isNull,
      );
    });

    test('formatClock / 默认时间：新配置 08:00:00，旧配置原样读', () {
      expect(formatClock(DateTime(2026, 1, 1, 8)), '08:00:00');
      expect(formatClock(DateTime(2026, 1, 1, 10, 0, 30)), '10:00:30');
      expect(ScheduleConfig().times, <String>['08:00:00']);
      expect(
        ScheduleConfig.fromJson(<String, Object?>{
          'times': <String>['08:00'],
        }).times,
        <String>['08:00'],
        reason: '旧数据不改写，读的时候按 :00 算',
      );
    });
  });

  test('服务器时间 → 本机时刻用差值，不直接混用 DateTime', () {
    final local = localFromServer(
      DateTime(2026, 1, 1, 8, 5),
      DateTime(2026, 1, 1, 8, 0),
      DateTime(2026, 1, 1, 9, 0),
    );
    expect(local, DateTime(2026, 1, 1, 9, 5));
  });

  test('localFromServer：服务器到期已过 → 本机就是现在（不排到过去）', () {
    final localNow = DateTime(2026, 1, 1, 9, 0);
    expect(
      localFromServer(
        DateTime(2026, 1, 1, 7, 59),
        DateTime(2026, 1, 1, 8, 0),
        localNow,
      ),
      localNow,
    );
  });
}
