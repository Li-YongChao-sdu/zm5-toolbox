import 'dart:convert';
import 'dart:io';

import '../domain/bag.dart';
import '../domain/gain_entries.dart';
import '../domain/river_rob.dart';
import 'toolbox_session.dart';

part 'tongtian_auto_rob.dart';

const _prefix = 'scene.tongtianHandler.';

typedef RiverTarget = ({
  String name,
  int tier,
  int level,
  String id,
  int start,
});
typedef RiverStatus = ({
  int tier,
  int remaining,
  int? arrivalSeconds,
  int robRemaining,
  List<RiverTarget> targets,
});

Map? _object(Object? value) {
  if (value is String) {
    try {
      value = jsonDecode(value);
    } on FormatException {
      return null;
    }
  }
  return value is Map ? value : null;
}

int? _integer(Object? value) => int.tryParse('$value');

String riverShipName(int tier) => switch (tier) {
  1 => '木舟',
  2 => '宝船',
  3 => '银帆',
  4 => '海舰',
  _ => '船档未下发',
};

class TongtianRiver {
  TongtianRiver(
    this.active, {
    this.refreshInfo,
    this.readPending,
    this.writePending,
    Future<void> Function(Duration)? sleep,
    int Function()? clock,
  }) : sleep = sleep ?? Future<void>.delayed,
       clock = clock ?? (() => DateTime.now().millisecondsSinceEpoch);

  final ToolboxSessionContext active;
  final Future<void> Function()? refreshInfo;
  final Future<Map?> Function()? readPending;
  final Future<void> Function(Map?)? writePending;
  final Future<void> Function(Duration) sleep;
  final int Function() clock;

  Map get _save => active.save.info ?? (throw StateError('存档资料未就绪'));
  Map get _river =>
      _object(_save['tongtianRiver']) ??
      (throw StateError('通天河资料未就绪，请确认存档已解锁玩法'));
  Map get _daily =>
      _object(_save['everyDaySetting']) ?? (throw StateError('今日次数未就绪'));

  int _remaining(String key, int limit) {
    final daily = _daily;
    final used = daily.containsKey(key) ? _integer(daily[key]) : 0;
    if (used == null || used < 0) throw StateError('今日次数未就绪');
    return (limit - used).clamp(0, limit);
  }

  int? _arrival() {
    final raw = _river['escortData'];
    if (raw == null || raw == '' || raw == false) return null;
    final ship = _object(raw);
    if (ship != null && ship.isEmpty) return null;
    final end = _integer(ship?['endTime']);
    if (end == null || end <= 0) throw StateError('在途船只资料不完整');
    return end;
  }

  Future<Map> _request(
    String route, [
    Map<String, Object?> body = const {},
  ]) async {
    final reply = await active.task.request('$_prefix$route', body);
    if (reply is! Map ||
        _integer(reply['code']) != 200 ||
        (reply['error'] != null && reply['error'] != '')) {
      if (reply is Map &&
          reply['error'] is String &&
          (reply['error'] as String).isNotEmpty) {
        throw StateError(reply['error'] as String);
      }
      throw StateError('服务器未确认操作结果');
    }
    return reply;
  }

  int _serverMillis(Map list) {
    final now = _integer(list['serverTime']);
    if (now == null || now <= 0) throw StateError('服务器时间未下发');
    return now;
  }

  Future<RiverStatus> status({bool refresh = false}) async {
    if (refresh) await refreshInfo?.call();
    final level = _integer(_object(_save['p1'])?['level']);
    if (level == null || level < 40) throw StateError('主角色需达到 40 级');
    final departure = _remaining('tongtianRiverEscortNum', 3);
    final robbery = _remaining('tongtianRiverRobNum', 4);
    final arrival = _arrival();
    final list = await _request('getEscortList');
    final now = _serverMillis(list);
    final rawShips = list['list'];
    if (rawShips is! List) throw StateError('船只名单未下发');
    final seen = <(String, int)>{};
    final targets = <RiverTarget>[];
    final ownId = '${active.session.uid}';
    for (final raw in rawShips) {
      final ship = _object(raw);
      final player = _object(ship?['userdata']);
      final id = '${ship?['uid'] ?? ''}';
      final otherLevel = _integer(player?['level']);
      final tier = (_integer(ship?['goodId']) ?? 0) % 1000;
      final start = _integer(ship?['startTime']);
      final end = _integer(ship?['endTime']);
      Object? events = ship?['robEvents'];
      if (events is String) {
        try {
          events = jsonDecode(events);
        } on FormatException {
          continue;
        }
      }
      if (id.isEmpty ||
          id.split('_').first == ownId ||
          otherLevel == null ||
          (level - otherLevel).abs() > 10 ||
          tier < 1 ||
          tier > 4 ||
          start == null ||
          end == null ||
          now < start + 60000 ||
          end - now <= 240000 ||
          (events != null && (events is! List || events.length >= 2)) ||
          !seen.add((id, start))) {
        continue;
      }
      final name = '${player?['name'] ?? ''}'.trim();
      targets.add((
        name: name.isEmpty ? id : name,
        tier: tier,
        level: otherLevel,
        id: id,
        start: start,
      ));
    }
    targets.sort((a, b) => b.tier.compareTo(a.tier));
    return (
      tier: (_integer(_river['goodId']) ?? 0) % 1000,
      remaining: departure,
      arrivalSeconds: arrival == null
          ? null
          : (arrival > now ? (arrival - now + 999) ~/ 1000 : 0),
      robRemaining: robbery,
      targets: List<RiverTarget>.unmodifiable(targets),
    );
  }

  Future<String> sendShip() async {
    if ((_integer(_object(_save['p1'])?['level']) ?? 0) < 40) {
      throw StateError('主角色需达到 40 级');
    }
    if (_arrival() != null) throw StateError('已有在途或待领奖船只');
    if (_remaining('tongtianRiverEscortNum', 3) == 0) {
      throw StateError('今日发船次数已用尽');
    }
    await _request('escort');
    if (_arrival() == null) throw StateError('发船结果未确认，请重新进入存档核对');
    return '发船成功';
  }

  /// 复用 Python tongtian_rob 的单局流程，开局和结算各提交一次。
  Future<String> rob(RiverTarget target, {required int waitSeconds}) async {
    if (waitSeconds < 1 || waitSeconds > 300) {
      throw ArgumentError('战斗等待须为 1 至 300 秒');
    }
    final guard = refreshInfo == null ? null : await _robSnapshot();
    if (guard != null) await _checkRobPending(guard);
    final fresh = await status();
    if (fresh.robRemaining <= 0) throw StateError('今日抢船次数已用尽');
    if (!fresh.targets.any(
      (ship) => ship.id == target.id && ship.start == target.start,
    )) {
      throw StateError('目标船已变化或已无法抢夺，请重新查询');
    }
    if (active.task.stopRequested) throw StateError('已停止');
    return _fightRob(
      target,
      waitSeconds: waitSeconds,
      before: fresh.robRemaining,
      guard: guard,
    );
  }

  Future<String> claim() async {
    final arrival = _arrival();
    if (arrival == null) throw StateError('当前没有待领奖船只');
    final now = _serverMillis(await _request('getEscortList'));
    if (_arrival() != arrival) throw StateError('船只状态已变化，请重新查询');
    if (now < arrival) throw StateError('船还未到达');
    final result = await _request('getReward');
    final give = result['give'];
    if (_arrival() != null || give is! List || give.isEmpty) {
      throw StateError('领奖结果未确认，请重新进入存档核对');
    }
    return '通天河奖励已领取（${give.length} 条奖励记录）';
  }
}
