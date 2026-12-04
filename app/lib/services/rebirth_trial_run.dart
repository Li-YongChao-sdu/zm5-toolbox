import 'dart:math';

import '../domain/function_open.dart';
import '../domain/gain_entries.dart';

int? _int(Object? raw) => int.tryParse('$raw');
Map _map(Object? raw) => raw is Map ? raw : const {};
Object? _at(Map map, int id) => map['$id'] ?? map[id];

const rebirthRewardLayers = [3, 6, 9, 11, 13];

class RebirthTrialStatus {
  RebirthTrialStatus(Map info) {
    final row = _map(info['rebirthTower']);
    final layer = _int(row['cur']);
    final period = _int(row['actId']);
    final score = num.tryParse('${row['score']}');
    if (layer == null ||
        layer < 0 ||
        period == null ||
        period <= 0 ||
        score == null ||
        !score.isFinite ||
        row['reward'] is! Map) {
      throw StateError('轮回试炼进度未就绪');
    }
    current = layer;
    activityId = period;
    totalScore = layer * 10000 + score;
    rewards = Map.of(row['reward'] as Map);
    final selected = _int(row['index'] ?? -1);
    actor = selected == -1 ? 0 : selected;
  }

  late final int current;
  late final int activityId;
  late final num totalScore;
  late final Map rewards;
  late final int? actor;

  List<int> get claimable => [
    for (final layer in rebirthRewardLayers)
      if (current >= layer && _int(_at(rewards, 1800100 + layer)) == 1) layer,
  ];
}

String rebirthAvailability(
  RebirthTrialStatus state, {
  required bool reward,
  required Object? Function(String) table,
  required DateTime time,
}) {
  final row = _map(_at(_map(table('Activity')), state.activityId));
  if (_int(row['id']) != state.activityId ||
      (!'${row['name']}'.startsWith('轮回试炼') &&
          !'${row['posName']}'.split(';').contains('cyclicTrial'))) {
    return '本期活动配置未就绪';
  }
  final activity = ActivityEntry(
    id: state.activityId,
    name: '${row['name']}',
    shelfTime: '${row['shelfTime'] ?? ''}',
    underTime: '${row['underTime'] ?? ''}',
    showShelfTime: reward ? '${row['showShelfTime'] ?? ''}' : '',
    showUnderTime: reward ? '${row['showUnderTime'] ?? ''}' : '',
    weekDay: '${row['weekDay'] ?? ''}',
    posName: '${row['posName'] ?? ''}',
  );
  if (activity.startAt == null ||
      activity.endAt == null ||
      activity.endAt!.isBefore(activity.startAt!)) {
    return '活动时间未就绪';
  }
  if (activity.endedAt(time)) return reward ? '领奖期已结束' : '挑战期已结束';
  if (!activity.inDateWindow(time)) return '活动未开放';
  if (!activity.isOpenWeekday(time)) return '今日不开放';
  return '';
}

/// 仅移植电脑端前13层流程；时间、层数及战力均从当前配置与整档核对。
class RebirthTrialRun {
  RebirthTrialRun({
    required this.send,
    required this.readInfo,
    required this.table,
    required this.now,
    required this.checkActor,
    required this.shouldStop,
    required this.log,
    this.itemName,
    Future<void> Function(Duration)? wait,
  }) : wait = wait ?? Future<void>.delayed;

  final Future<Object?> Function(String, Object?) send;
  final Future<Map> Function() readInfo;
  final Object? Function(String) table;
  final DateTime Function() now;
  final void Function() checkActor;
  final bool Function() shouldStop;
  final void Function(String) log;
  final Future<void> Function(Duration) wait;
  final String? Function(String)? itemName;

  Future<Map> _request(String route, [Map body = const {}]) async {
    checkActor();
    final response = await send(route, body);
    checkActor();
    if (response is! Map ||
        _int(response['code']) != 200 ||
        (response['error'] != null && response['error'] != '')) {
      throw StateError('轮回操作未确认，请重新查询；不会自动重发');
    }
    final consume = response['consume'];
    if (consume != null && (consume is! List || consume.isNotEmpty)) {
      throw StateError('轮回操作出现非预期消耗，已停止');
    }
    return response;
  }

  Future<RebirthTrialStatus> status() async {
    checkActor();
    final info = await readInfo();
    checkActor();
    return RebirthTrialStatus(info);
  }

  String availability(RebirthTrialStatus state, {required bool reward}) =>
      rebirthAvailability(state, reward: reward, table: table, time: now());

  void _checkPeriod(RebirthTrialStatus state, int expected) {
    if (state.activityId != expected) throw StateError('轮回试炼期次已变化，请重新查询');
  }

  void _requireOpen(RebirthTrialStatus state, {required bool reward}) {
    final reason = availability(state, reward: reward);
    if (reason.isNotEmpty) throw StateError(reason);
  }

  Future<(int, int)> _wallet() async {
    final user = _map(
      (await _request('connector.roleHandler.getUserInfo'))['user'],
    );
    final ticket = _int(user['ticket']);
    final yuanbao = _int(user['yuanbao']);
    if (ticket == null || ticket < 0 || yuanbao == null || yuanbao < 0) {
      throw StateError('点券或元宝余额未就绪');
    }
    return (ticket, yuanbao);
  }

  Future<void> _checkWallet((int, int) before) async {
    if (await _wallet() != before) throw StateError('点券或元宝发生变化，已停止');
  }

  Future<num> power(RebirthTrialStatus state) async {
    final index = state.actor;
    if (index != 0 && index != 1) throw StateError('轮回出战角色未就绪');
    final response = await _request('scene.characterHandler.getPower');
    final value = num.tryParse('${response[index == 0 ? 'p1' : 'p2']}');
    if (value == null || !value.isFinite || value < 0) {
      throw StateError('出战角色战力未就绪');
    }
    return value;
  }

  Future<String> run({
    required int activityId,
    required int waitSeconds,
  }) async {
    if (waitSeconds < 10 || waitSeconds > 3600) {
      throw ArgumentError('每关等待须为10至3600秒');
    }
    var state = await status();
    _checkPeriod(state, activityId);
    if (state.current >= 13) return '已达到第13层，无需挑战';
    _requireOpen(state, reward: false);
    final balances = await _wallet();
    while (state.current < 13) {
      if (shouldStop()) return '已停止，当前已通关${state.current}层';
      checkActor();
      _requireOpen(state, reward: false);
      final layer = state.current + 1;
      final dungeon = _map(_at(_map(table('Dungeon')), 1800100 + layer));
      final required = num.tryParse('${dungeon['powerMin2']}');
      if (required == null || !required.isFinite || required < 0) {
        throw StateError('下一层战力配置未就绪');
      }
      final actorPower = await power(state);
      if (actorPower < required) {
        return '已通关${state.current}层，出战角色战力不足第$layer层要求${required.toInt()}';
      }
      if (shouldStop()) return '已停止，当前已通关${state.current}层';
      _requireOpen(state, reward: false);
      await _checkWallet(balances);
      final opened = await _request('scene.rebirthTowerHandler.openChallenge', {
        'rnd': Random().nextDouble(),
      });
      // 缺字段也不能当成“不要求录像”。不进入第14层或任何在线战斗。
      if ((opened['needReport'] != false && opened['needReport'] != 0) ||
          (opened['isOnline'] != null &&
              opened['isOnline'] != false &&
              opened['isOnline'] != 0) ||
          _int(opened['dungeonId']) != 1800100 + layer) {
        throw StateError('本关要求录像、在线战斗或层数不符，已停止且未提交结算');
      }
      await _checkWallet(balances);
      // 已入场时完成当前局；停止只阻止下一次开局。
      await wait(Duration(seconds: waitSeconds));
      checkActor();
      _requireOpen(state, reward: false);
      final ended = await _request('scene.rebirthTowerHandler.endChallenge', {
        'bossHp': 0,
      });
      final patch = _map(ended['rebirthTower']);
      final score = num.tryParse('${patch['score']}');
      if (_int(patch['cur']) != layer ||
          score == null ||
          !score.isFinite ||
          (patch.containsKey('actId') && _int(patch['actId']) != activityId)) {
        throw StateError('通关进度或结算分数未确认，已停止');
      }
      final fresh = await status();
      _checkPeriod(fresh, activityId);
      if (fresh.current != layer || fresh.actor != state.actor) {
        throw StateError('通关进度或出战角色已变化，已停止');
      }
      await _checkWallet(balances);
      state = fresh;
      log('轮回试炼已通关第$layer层，结算总分$score');
    }
    return '已通关第13层，可单独领取已达成奖励';
  }

  Future<String> claim({required int activityId}) async {
    var state = await status();
    _checkPeriod(state, activityId);
    _requireOpen(state, reward: true);
    if (state.claimable.isEmpty) return '前13层暂无可领取奖励';
    final balances = await _wallet();
    var count = 0;
    for (final layer in rebirthRewardLayers) {
      if (shouldStop()) break;
      state = await status();
      _checkPeriod(state, activityId);
      _requireOpen(state, reward: true);
      if (!state.claimable.contains(layer)) continue;
      await _checkWallet(balances);
      final response = await _request('scene.rebirthTowerHandler.getReward', {
        'id': 1800100 + layer,
      });
      final fresh = await status();
      _checkPeriod(fresh, activityId);
      if (_int(_at(fresh.rewards, 1800100 + layer)) != 2 ||
          fresh.current != state.current) {
        throw StateError('领奖标志未确认，停止后续领取');
      }
      await _checkWallet(balances);
      count++;
      final gains = gainsOfResponse(response, itemName: itemName);
      log('轮回试炼第$layer层奖励已领取${gains == null ? '' : ' · $gains'}');
    }
    return '${shouldStop() ? '已停止，' : ''}已确认领取$count档轮回奖励';
  }
}
