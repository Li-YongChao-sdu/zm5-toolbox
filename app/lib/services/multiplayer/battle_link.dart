/// 战斗服（第二条连接）：`enter` → 等全员加载 → 结算 `battleExit` → 断开。
///
/// 官方 `SocketTeamProxy` 用 pomelo-flash-tcp over TLS，和主服同一套帧格式；
/// 这里直接复用 [PomeloConnection]（不重试、失败上抛，P1）。
library;

import 'dart:async';

import '../../core/logger.dart';
import '../../domain/multiplayer.dart';
import '../../domain/multiplayer_replay.dart';
import '../../protocol/codec.dart';
import '../../protocol/connection.dart';
import 'modes/manhuang.dart';

class BattleException implements Exception {
  const BattleException(this.route, this.message);

  final String route;
  final String message;

  @override
  String toString() => '$route 失败：$message';
}

class BattleLink {
  BattleLink._(this._conn, this.log) {
    _sub = _conn.pushes.listen((m) {
      if (_routeOf(m) != 'onSendFrame') return;
      _frames++;
      if (!_firstFrame.isCompleted) _firstFrame.complete(true);
    });
  }

  final PomeloConnection _conn;
  final Logger log;

  late final StreamSubscription<Msg> _sub;

  /// 已经收到的服务端帧推送条数（结算 `frameNum` 的来源）。
  int _frames = 0;

  int get frameCount => _frames;

  final Completer<bool> _firstFrame = Completer<bool>();

  /// 等第一帧（战斗真正开打）。超时 → false（仍可继续结算，帧号按 ≥1 上报）。
  Future<bool> waitFirstFrame({
    Duration timeout = const Duration(seconds: 10),
  }) async {
    if (_firstFrame.isCompleted) return _firstFrame.future;
    return _firstFrame.future.timeout(timeout, onTimeout: () => false);
  }

  static String _routeOf(Msg m) {
    var route = '${m.route ?? ''}';
    final body = m.body;
    if (body is Map && body['type'] is String) route = body['type'] as String;
    return route;
  }

  /// 连上战斗服并握手（官方 `Pomelo.init(ip, port, null, cb)`）。
  static Future<BattleLink> connect({
    required OnlineCopyInfo info,
    required Logger log,
  }) async {
    final conn = await PomeloConnection.open(
      host: info.ip,
      port: info.port,
      // 官方 TLS 握手不发 SNI（`TlsChannel` 同款），这里给空串只为满足签名。
      sni: '',
      log: log,
      tag: 'team',
      timeout: const Duration(seconds: 10),
      handshakeUser: <String, Object?>{},
    );
    return BattleLink._(conn, log);
  }

  /// `copy.copyHandler.enter`（`SocketTeamProxy.onConnet:97-104`）。
  ///
  /// 返回服务端的 `sendKeyFrameNum`（1 或 2），官方用它决定一帧推送代表几帧。
  Future<int> enter({required OnlineCopyInfo info, required int uid}) async {
    final resp = await _request(
      ManhuangMode.battleEnterRoute,
      ManhuangMode.battleEnterBody(info: info, uid: uid),
    );
    final code = _int(resp['code']);
    if (code != null && code != 200) {
      throw BattleException(
        ManhuangMode.battleEnterRoute,
        '${resp['error'] ?? resp['msg'] ?? 'code $code'}',
      );
    }
    final infoBody = resp['info'];
    final per = infoBody is Map ? _int(infoBody['sendKeyFrameNum']) : null;
    return per == null || per <= 0 ? 1 : per;
  }

  /// `copy.copyHandler.loadComplete`（`BattleMapBase.as:1747`，官方是 request）。
  ///
  /// 不发这一步，服务端不会推 `onAllLoadComplete`，战斗也不会开始。
  Future<void> loadComplete() async {
    await _request(
      ManhuangMode.battleLoadCompleteRoute,
      const <String, Object?>{},
    );
  }

  /// 开局 ready 键（官方 `onAllLoadComplete` → `qcSendKey{keyCode:84}`，
  /// `BattleMapBase.as:1131-1140`）。**不发就等于站着不动，服务端不会推帧。**
  ///
  /// `objs[0].uid/teamPs` 用**座位号**（师徒参考实现同款）。
  void ready({required int seatIndex}) {
    _conn.notify(ManhuangMode.battleKeyRoute, <String, Object?>{
      'keys': <int>[84],
      'objs': <Object?>[
        <String, Object?>{
          'ready': true,
          'uid': seatIndex,
          'teamPs': seatIndex,
        },
      ],
    });
  }

  /// 等 `onAllLoadComplete`（全员加载完）。超时 → false。
  Future<bool> waitAllLoadComplete({
    Duration timeout = const Duration(seconds: 20),
  }) async {
    final done = Completer<bool>();
    final sub = _conn.pushes.listen((Msg m) {
      if (_routeOf(m) == 'onAllLoadComplete' && !done.isCompleted) {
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

  /// 结算上报（`ExitBattleServerCmd.as:147-182` 的字段）。
  Future<void> exit(BattleReport report) async {
    final resp = await _request(
      ManhuangMode.battleExitRoute,
      report.toJson(),
    );
    final code = _int(resp['code']);
    if (code != null && code != 200) {
      throw BattleException(
        ManhuangMode.battleExitRoute,
        '${resp['error'] ?? resp['msg'] ?? 'code $code'}',
      );
    }
  }

  /// 按键监听：v1 **不发**（参考实现验证过不需要）。留作以后接抓包回放。
  void sendKey(KeyOperation op) {
    _conn.notify(ManhuangMode.battleKeyRoute, op.toBody());
  }

  /// 按抓包回放：`source == null` → 什么都不发（v1 的默认）。
  Future<void> replay(BattleReplaySource? source) async {
    if (source == null) return;
    final packets = await source.load();
    packets.sort((a, b) => a.at.compareTo(b.at));
    final sw = Stopwatch()..start();
    for (final p in packets) {
      final delay = p.at - sw.elapsed;
      if (delay > Duration.zero) await Future<void>.delayed(delay);
      if (p.notify) {
        _conn.notify(p.route, p.body);
      } else {
        await _request(p.route, p.body);
      }
    }
  }

  Future<void> close() async {
    await _sub.cancel();
    await _conn.close();
  }

  Future<Map<String, Object?>> _request(String route, Object? body) async {
    final resp = await _conn.request(
      route,
      body,
      timeout: const Duration(seconds: 20),
    );
    if (resp is Map) return Map<String, Object?>.from(resp);
    return <String, Object?>{};
  }
}

int? _int(Object? v) {
  if (v is num) return v.toInt();
  if (v is String) return int.tryParse(v);
  return null;
}
