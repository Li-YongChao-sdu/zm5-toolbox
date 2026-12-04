import 'dart:async';
import 'dart:collection';

import '../core/logger.dart';
import '../core/util.dart';
import '../domain/server_code.dart';
import '../domain/multiplayer.dart';
import '../game/session.dart';
import 'multiplayer/battle_link.dart';

enum CompetitionStrategy { surrenderSeven, idleFour }

/// 底层按各玩法分别处理；每局必须见到服务端结算并核对场数才开下一局。
class CompetitionRun {
  CompetitionRun({
    required this.session,
    required this.send,
    required this.checkActor,
    required this.readInfo,
    required this.shouldStop,
    required this.log,
  });
  final GameSession session;
  final Future<Object?> Function(String, Object?) send;
  final void Function() checkActor;
  final Future<Map> Function() readInfo;
  final bool Function() shouldStop;
  final Logger log;
  Future<Map> _request(String route, Map body) async {
    checkActor();
    final value = await send(route, body);
    final error = serverError(value);
    if (value is! Map ||
        codeOf(value, orElse: 0) != 200 ||
        error != null ||
        value['error'] != null && value['error'] != '') {
      throw StateError(error ?? '操作结果未确认');
    }
    return value;
  }

  int _count(Map info, bool pet) {
    if (pet) {
      final data = info['petPvp'];
      final row = data is Map ? data['1'] : null;
      if (row is! Map || row['total'] is! num) throw StateError('乱斗场数未就绪');
      return (row['total'] as num).toInt();
    }
    final season = info['pvpSeason'];
    if (season is! Map) throw StateError('斗神场数未就绪');
    final nums = season['pvpNum'];
    final recorded = nums is List && nums.isNotEmpty
        ? int.tryParse('${nums[0]}') ?? 0
        : 0;
    final settled =
        (int.tryParse('${season['win']}') ?? 0) +
        (int.tryParse('${season['fail']}') ?? 0);
    return recorded > settled ? recorded : settled;
  }

  Future<int> run({
    required bool pet,
    required CompetitionStrategy strategy,
  }) async {
    final expected = pet
        ? CompetitionStrategy.idleFour
        : CompetitionStrategy.surrenderSeven;
    if (strategy != expected) {
      throw StateError(pet ? '灵宠乱斗仅支持挂机4次' : '斗神大会仅支持投降7次，遇机器人判胜');
    }
    final rounds = pet ? 4 : 7;
    var done = 0;
    for (var i = 0; i < rounds; i++) {
      if (shouldStop()) break;
      final before = pet
          ? await _request('scene.petPvpHandler.getPetPVPInfo', {})
          : await readInfo();
      final count = _count(before, pet);
      await _one(pet, strategy);
      final after = pet
          ? await _request('scene.petPvpHandler.getPetPVPInfo', {})
          : await readInfo();
      if (_count(after, pet) <= count) throw StateError('结算已收到但场数未增加，停止连续匹配');
      done++;
      if (i + 1 < rounds)
        await Future<void>.delayed(const Duration(seconds: 3));
    }
    return done;
  }

  Future<void> _one(bool pet, CompetitionStrategy strategy) async {
    final inbox = _Inbox();
    final sub = session.pushes.listen((m) {
      var body = m.body;
      var route = '${m.route ?? ''}';
      if (body is Map) {
        route = '${body['type'] ?? route}';
        if (body['message'] is Map) body = body['message'];
      }
      inbox.add((route, body is Map ? body : const {}));
    });
    BattleLink? team;
    String? room;
    var matched = false;
    var started = false;
    var finished = false;
    var loading = false;
    var nextLoading = DateTime.now();
    var deadline = DateTime.now().add(const Duration(seconds: 90));
    try {
      final reply = await _request(
        pet ? 'scene.petPvpHandler.matchStart' : 'scene.pvpHandler.matchStart',
        {},
      );
      started = true;
      if (!pet && reply['robot'] is Map) {
        final robot = reply['robot'] as Map;
        if (robot['name'] == null || robot['entityId'] == null)
          throw StateError('机器人身份未就绪');
        final result = await _request('scene.pvpHandler.robotPVPFinish', {
          'win': 1,
          'name': robot['name'],
          'entityId': robot['entityId'],
        });
        final data = result['data'];
        if (data is! Map || data['winType'] != 1) throw StateError('机器人胜利未确认');
        matched = true;
        finished = true;
        return;
      }
      while (DateTime.now().isBefore(deadline)) {
        checkActor();
        if (pet && loading && DateTime.now().isAfter(nextLoading)) {
          final result = await send('room.petPvpRoomHandler.loadingEnd', {
            'roomId': room,
          });
          if (result is Map && result['code'] == 500) {
            loading = false;
          } else if (result is! Map || result['code'] != 200)
            throw StateError('加载上报失败');
          nextLoading = DateTime.now().add(const Duration(seconds: 2));
        }
        final event = await inbox.next(const Duration(milliseconds: 300));
        if (event == null) continue;
        final (route, data) = event;
        if (route == 'kicked' || route == 'onCreateOnlineCopyError')
          throw StateError('连接或战斗实例异常');
        if (route == 'onPVPMatchResult') {
          if (data['code'] != 200) throw StateError('匹配失败');
          matched = true;
          deadline = DateTime.now().add(const Duration(seconds: 600));
        } else if (route == 'onPrepareCreateOnlineCopy') {
          if (pet && data['dungeonId'] != 2000101) continue;
          room = '${data['roomId'] ?? ''}';
          if (room.isEmpty) throw StateError('房间号缺失');
          matched = true;
          deadline = DateTime.now().add(const Duration(seconds: 600));
          if (pet) {
            await _request('room.waitingRoomHandler.changePlayerStatus', {
              'roomId': room,
              'status': 4,
            });
            loading = true;
          } else {
            session.conn.notify('room.waitingRoomHandler.loadingProgress', {
              'roomId': room,
              'percent': 100,
              'version': 1,
            });
          }
        } else if (!pet && route == 'onCreateOnlineCopy' && team == null) {
          final instance = OnlineCopyInfo.from(data);
          if (instance == null) throw StateError('战斗实例缺失');
          final seat = instance.seatIndexOf(session.uid);
          if (seat == null) throw StateError('实例内没有当前角色');
          team = await BattleLink.connect(info: instance, log: log);
          await team.enter(info: instance, uid: session.uid);
          final loaded = team.waitAllLoadComplete();
          await team.loadComplete();
          if (!await loaded) throw StateError('战斗加载超时');
          team.ready(seatIndex: seat);
          if (!await team.waitFirstFrame()) throw StateError('未收到战斗帧');
          if (strategy == CompetitionStrategy.surrenderSeven) {
            // 官方退出产生 battleResult=1，不冒充胜利或失败结算。
            await team.exit(
              BattleReport.fromInstance(
                battleResult: 1,
                info: instance,
                selfUid: session.uid,
                frameNum: team.frameCount,
              ),
            );
          }
        } else if (route == (pet ? 'onPetPVPFinish' : 'onPVPFinish')) {
          if (data['error'] != null && data['error'] != '')
            throw StateError('结算异常');
          finished = true;
          return;
        }
      }
      throw StateError('匹配或结算超时，停止；不重复提交');
    } finally {
      await sub.cancel();
      await team?.close();
      inbox.close();
      if (started && !matched && !finished) {
        try {
          await _request(
            pet
                ? 'scene.petPvpHandler.matchCancel'
                : 'scene.pvpHandler.matchCancel',
            {},
          );
        } on Object catch (error) {
          // 清理失败不能盖掉导致退出匹配的原始原因。
          log.warn('competition', '取消匹配未确认：$error');
        }
      }
    }
  }
}

class _Inbox {
  final values = Queue<(String, Map)>();
  Completer<(String, Map)?>? waiting;
  void add((String, Map) value) {
    final w = waiting;
    if (w != null && !w.isCompleted) {
      waiting = null;
      w.complete(value);
    } else {
      values.add(value);
    }
  }

  Future<(String, Map)?> next(Duration timeout) async {
    if (values.isNotEmpty) return values.removeFirst();
    final w = Completer<(String, Map)?>();
    waiting = w;
    final timer = Timer(timeout, () {
      if (identical(waiting, w)) waiting = null;
      if (!w.isCompleted) w.complete(null);
    });
    try {
      return await w.future;
    } finally {
      timer.cancel();
    }
  }

  void close() {
    final w = waiting;
    waiting = null;
    if (w != null && !w.isCompleted) w.complete(null);
  }
}
