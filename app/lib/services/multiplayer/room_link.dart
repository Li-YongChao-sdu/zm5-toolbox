/// 一个账号的**等待房间**客户端（主服连接）：建房 / 加房 / 准备 / 加载上报 / 心跳。
///
/// 状态来源只有一处：主服推送（`onPlayerJoinWaitingRoom` 等）。本类不做本地推断，
/// 只把推送原样转发成 [RoomEvent]（P4：谁改状态谁发通知）。
library;

import 'dart:async';

import '../../core/logger.dart';
import '../../domain/multiplayer.dart';
import '../../engine/gate.dart';
import '../../game/session.dart';
import '../../protocol/codec.dart';
import 'modes/manhuang.dart';

/// 一条房间相关推送（路由 + 原始 body）。
class RoomEvent {
  const RoomEvent(this.route, this.body);

  final String route;
  final Object? body;
}

class RoomException implements Exception {
  const RoomException(this.route, this.message);

  final String route;
  final String message;

  @override
  String toString() => '$route 失败：$message';
}

/// 房间阶段会用到的推送路由（其余推送不关心）。
const Set<String> kRoomPushRoutes = <String>{
  'onPlayerJoinWaitingRoom',
  'onPlayerLeaveWaitingRoom',
  'onPlayerChangeStatus',
  'onPlayerChangeSeat',
  'onKickOutWaitingRoom',
  'onPrepareCreateOnlineCopy',
  'onCreateOnlineCopy',
  'onCreateOnlineCopyError',
  'onPingWaitingRoom',
  'onLoadingProgress',
  'onTeamCopyDrop',
  'onMasterRoom',
};

class RoomLink {
  RoomLink({
    required this.session,
    required this.gate,
    required this.log,
    required this.uid,
  }) {
    _sub = session.pushes.listen(_onPush);
  }

  final GameSession session;

  /// 走与任务同一条请求管线（限流 / 危险路由 / 回包进存档镜像）。
  final RequestGate gate;
  final Logger log;
  final int uid;

  late final StreamSubscription<Msg> _sub;
  final StreamController<RoomEvent> _events =
      StreamController<RoomEvent>.broadcast();

  Timer? _ping;

  /// 房间推送流（只含 [kRoomPushRoutes]）。
  Stream<RoomEvent> get events => _events.stream;

  bool _closed = false;

  // ------------------------------------------------------------ 房间操作

  /// 建房：`dungeonId + type`；回包 `{room: {...}}`。
  Future<RoomState> create(int dungeonId, {String password = ''}) async {
    final resp = await _send(
      ManhuangMode.createRoomRoute,
      ManhuangMode.createRoomBody(dungeonId),
    );
    final room = RoomState.from(resp, password: password);
    if (room == null) throw const RoomException('建房', '回包没有房间信息');
    return room;
  }

  /// 加入房间：先不带密码；回包 `seek == 1` 才带密码再发一次。
  Future<RoomState> join(
    String roomId, {
    required String password,
  }) async {
    final first = await _send(
      ManhuangMode.joinRoomRoute,
      ManhuangMode.joinRoomBody(roomId),
    );
    if (_asInt(first['seek']) == 1) {
      final second = await _send(
        ManhuangMode.joinRoomRoute,
        ManhuangMode.joinRoomBody(roomId, password: password),
      );
      final room = RoomState.from(second, password: password);
      if (room == null) throw const RoomException('加入房间', '回包没有房间信息');
      return room;
    }
    final room = RoomState.from(first, password: password);
    if (room == null) throw const RoomException('加入房间', '回包没有房间信息');
    return room;
  }

  /// 房主设置密码 / 战力门槛。
  Future<void> setRoom({
    required String roomId,
    required String password,
    required int fightPower,
  }) async {
    await _send(
      ManhuangMode.setRoomRoute,
      ManhuangMode.setRoomBody(
        roomId: roomId,
        password: password,
        fightPower: fightPower,
      ),
    );
  }

  /// 改准备状态（0 未准备 / 1 已准备）。
  Future<void> changeStatus(String roomId, int status) async {
    await _send(
      ManhuangMode.playerStatusRoute,
      <String, Object?>{'roomId': roomId, 'status': status},
    );
  }

  /// 房主点开始：服务端会给全员推 `onPrepareCreateOnlineCopy`。
  Future<void> prepare(String roomId) async {
    await _send(
      ManhuangMode.prepareRoute,
      ManhuangMode.prepareBody(roomId),
    );
  }

  /// 资源加载进度：官方是 **notify**（`LoadTeamBattleAssetCmd.as:596-607`，加载期间
  /// 反复上报 0~50），加载完再报 100。这里按官方用 notify。
  Future<void> loading(String roomId) async {
    session.conn.notify(
      ManhuangMode.loadingRoute,
      ManhuangMode.loadingBody(roomId),
    );
  }

  /// 等房主点「开始」后服务端推的 `onPrepareCreateOnlineCopy`（官方先等推送再加载资源）。
  Future<bool> waitPrepare({Duration timeout = const Duration(seconds: 10)}) async {
    final done = Completer<bool>();
    final sub = events.listen((e) {
      if (e.route == 'onPrepareCreateOnlineCopy' && !done.isCompleted) {
        done.complete(true);
      }
    });
    final timer = Timer(timeout, () {
      if (!done.isCompleted) done.complete(false);
    });
    try {
      return await done.future;
    } finally {
      timer.cancel();
      await sub.cancel();
    }
  }

  Future<void> exit(String roomId) async {
    try {
      await _send(
        ManhuangMode.exitRoomRoute,
        ManhuangMode.exitRoomBody(roomId),
      );
    } on Object catch (e) {
      // 退房失败不影响收尾（人可能已被踢 / 房间已散）。
      log.debug('multiplayer', '退房失败（忽略）：$e');
    }
  }

  /// 房间心跳（5 秒一次；回包后再广播一次时间）。
  void startPing(String roomId) {
    _ping?.cancel();
    _ping = Timer.periodic(const Duration(seconds: 5), (_) async {
      final sentAt = DateTime.now().millisecondsSinceEpoch;
      try {
        await gate.request(
          ManhuangMode.pingRoute,
          ManhuangMode.pingBody(roomId, sentAt),
        );
        final elapsed = DateTime.now().millisecondsSinceEpoch - sentAt;
        await gate.request(
          ManhuangMode.broadcastPingRoute,
          ManhuangMode.broadcastPingBody(
            roomId: roomId,
            uid: uid,
            elapsedMs: elapsed,
          ),
        );
      } on Object catch (e) {
        log.debug('multiplayer', '房间心跳失败（忽略）：$e');
      }
    });
  }

  void stopPing() {
    _ping?.cancel();
    _ping = null;
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    stopPing();
    await _sub.cancel();
    await _events.close();
  }

  // ------------------------------------------------------------ 内部

  void _onPush(Msg m) {
    // 服务端推送体是 `{type, message}` 信封（`ServerPushMessageCmd.as:123-137`）：
    // 事件名取 `type`，业务载荷取 `message`；不是信封的老形状原样使用。
    var route = '${m.route ?? ''}';
    var body = m.body;
    if (body is Map && body['type'] is String && body.containsKey('message')) {
      route = body['type'] as String;
      body = body['message'];
    }
    if (!kRoomPushRoutes.contains(route)) return;
    if (!_events.isClosed) _events.add(RoomEvent(route, body));
  }

  Future<Map<String, Object?>> _send(String route, Object? body) async {
    final resp = await gate.request(route, body);
    final map = resp is Map ? Map<String, Object?>.from(resp) : null;
    if (map == null) throw RoomException(route, '回包不是对象');
    final code = _asInt(map['code']);
    if (code != null && code != 200) {
      throw RoomException(route, '${map['error'] ?? map['msg'] ?? 'code $code'}');
    }
    if (map.containsKey('error') && map['error'] != null) {
      throw RoomException(route, '${map['error']}');
    }
    return map;
  }
}

int? _asInt(Object? v) {
  if (v is num) return v.toInt();
  if (v is String) return int.tryParse(v);
  return null;
}
