/// 后台触发的**纯时间计算**（无 IO / 无 Timer，单测可直接喂时间）。
///
/// 只做两件事：
/// 1. 方案定时（日常方案 / 一键方案）：算出下一次 `HH:mm` / `HH:mm:ss`（本机时间）；
/// 2. 判断“现在是否刚过一个定时点”（给 30 分钟宽限，避免 Timer 晚到就整天不跑）。
///
/// 候领/循环任务的“下一次”不在这里：那由任务规则的 `nextCheckAt`（服务器时间）给。
library;

import '../domain/schedule.dart';

/// 定时宽限：到点后 30 分钟内仍算“这次”，超过就跳过（不补跑）。
const Duration kScheduleGrace = Duration(minutes: 30);

/// 解析 `HH:mm` 或 `HH:mm:ss`；非法 → null。
///
/// 两种写法都收：旧配置是 `HH:mm`（按 `HH:mm:00` 算），新配置可以写秒。
/// **秒只影响启动时刻**：同一分钟的去重键仍是 [scheduleKey]（`yyyy-MM-dd@HH:mm`），
/// 所以 `10:00` 与 `10:00:30` 视为同一分钟、只跑一次（既有语义不变）。
DateTime? parseHm(DateTime day, String hm) {
  final m = RegExp(r'^(\d{1,2}):(\d{2})(?::(\d{2}))?$').firstMatch(hm.trim());
  if (m == null) return null;
  final h = int.tryParse(m.group(1)!);
  final min = int.tryParse(m.group(2)!);
  final sec = m.group(3) == null ? 0 : int.tryParse(m.group(3)!);
  if (h == null || min == null || sec == null) return null;
  if (h < 0 || h > 23 || min < 0 || min > 59 || sec < 0 || sec > 59) {
    return null;
  }
  return DateTime(day.year, day.month, day.day, h, min, sec);
}

/// 本机时刻 → `HH:mm:ss`（定时配置落盘 / 后台页显示统一用这一种写法）。
String formatClock(DateTime t) {
  String two(int v) => v.toString().padLeft(2, '0');
  return '${two(t.hour)}:${two(t.minute)}:${two(t.second)}';
}

/// 这一天是否允许触发（`weekdays` 空 = 每天）。
bool scheduleDayAllowed(ScheduleConfig cfg, DateTime day) =>
    cfg.weekdays.isEmpty || cfg.weekdays.contains(day.weekday);

/// 这一天的全部合法定时点（升序、去重）。
List<DateTime> scheduleTimesOn(ScheduleConfig cfg, DateTime day) {
  if (!scheduleDayAllowed(cfg, day)) return const <DateTime>[];
  final out = <DateTime>[];
  for (final raw in cfg.times) {
    final t = parseHm(day, raw);
    if (t == null) continue;
    if (!out.any((x) => x.isAtSameMomentAs(t))) out.add(t);
  }
  out.sort();
  return out;
}

/// 下一次**严格晚于** [now] 的定时点；没有 → null。
DateTime? nextScheduleFor(ScheduleConfig? cfg, DateTime now) {
  if (cfg == null || !cfg.enabled) return null;
  for (var i = 0; i <= 7; i++) {
    final day = DateTime(now.year, now.month, now.day).add(Duration(days: i));
    for (final t in scheduleTimesOn(cfg, day)) {
      if (t.isAfter(now)) return t;
    }
  }
  return null;
}

/// 现在是否落在某个“刚过、还没触发”的定时点宽限内。
///
/// 返回该定时点（用于生成 `lastFiredKey`）；没有 → null。
DateTime? dueScheduleFor(
  ScheduleConfig? cfg,
  DateTime now, {
  Duration grace = kScheduleGrace,
  String? lastFiredKey,
}) {
  if (cfg == null || !cfg.enabled) return null;
  // 只可能落在今天或昨天（跨午夜宽限）。
  for (var i = 0; i <= 1; i++) {
    final day = DateTime(
      now.year,
      now.month,
      now.day,
    ).subtract(Duration(days: i));
    for (final t in scheduleTimesOn(cfg, day)) {
      if (t.isAfter(now)) continue;
      if (now.difference(t) > grace) continue;
      if (lastFiredKey != null && lastFiredKey == scheduleKey(t)) continue;
      return t;
    }
  }
  return null;
}

/// 去重键：`yyyy-MM-dd@HH:mm`（本机时间）。
String scheduleKey(DateTime at) {
  String two(int v) => v.toString().padLeft(2, '0');
  return '${at.year}-${two(at.month)}-${two(at.day)}'
      '@${two(at.hour)}:${two(at.minute)}';
}

/// 下一次午夜（本地）：定时/循环按天重置用。
DateTime nextMidnight(DateTime now) =>
    DateTime(now.year, now.month, now.day).add(const Duration(days: 1));

/// 服务器时间 → 本机计时的到期时刻。
///
/// 用**差值**换算，绝不把服务器 DateTime 直接当本机时间用。
DateTime localFromServer(
  DateTime serverDue,
  DateTime serverNow,
  DateTime localNow,
) {
  final remain = serverDue.difference(serverNow);
  return remain.isNegative ? localNow : localNow.add(remain);
}
