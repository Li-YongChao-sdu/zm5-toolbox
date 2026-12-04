import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../core/logger.dart';
import '../core/util.dart';
import '../transport/tls_channel.dart';
import 'codec.dart';
import 'errors.dart';
import 'packet_buffer.dart';

/// 一条 pomelo 连接（TLS + 收包循环 + 心跳 + 并发请求 + 推送流）。
///
/// 与 `tools/refimpl/pomelo.py` 行为对齐，但改成：
///   * 收包走 Stream，**可以并发发多个请求**
///   * 服务端推送暴露成 [pushes]，不再丢弃
///   * 心跳独立处理（服务端驱动，收到即回）
///   * **不重试**（DEV.md P1）——连不上/断线一律抛给调用方写日志
class PomeloConnection {
  /// 不单独记「TLS 连接 / 握手 ok」（见 [open] 的 `quiet`）。
  bool _quiet = false;

  PomeloConnection._(this._socket, this._log, this._tag) {
    _sub = _socket.listen(
      _onBytes,
      onDone: _onDone,
      onError: (Object e) {
        _failAll(ConnectionClosedException('$e'));
        unawaited(_shutdown());
      },
      cancelOnError: false,
    );
  }

  /// 以 [host]:[port] 建连（SNI 分离见 `TlsChannel`），并完成一次 pomelo 握手。
  static Future<PomeloConnection> open({
    required String host,
    required int port,
    required String sni,
    required Logger log,
    String tag = 'proto',
    Duration timeout = const Duration(seconds: 10),
    Map<String, Object?>? handshakeUser,

    /// true = 不单独记「TLS 连接 / 握手 ok」（由调用方合并成一条汇总，
    /// 免得一次登录刷 4~6 行连接细节 —— 用户 2026-10-20）。
    bool quiet = false,
  }) async {
    if (!quiet) log.debug(tag, 'TLS 连接 $host:$port  sni=$sni');
    final socket = await TlsChannel.connect(
      host: host,
      port: port,
      sni: sni,
      timeout: timeout,
    );
    final conn = PomeloConnection._(socket, log, tag).._quiet = quiet;
    final Map<String, Object?> resp;
    try {
      resp = await conn.handshake(user: handshakeUser, timeout: timeout);
    } on Object {
      // 握手超时 / 解析失败：必须把已建好的连接关掉，否则泄漏 socket + 订阅 + 定时器。
      await conn.close();
      rethrow;
    }
    if (codeOf(resp) != 200) {
      await conn.close();
      throw HandshakeFailedException(
        codeOf(resp),
        Logger.dump(resp),
      );
    }
    return conn;
  }

  // ------------------------------------------------------------------ state

  final Socket _socket;
  final Logger _log;
  final String _tag;
  late final StreamSubscription<Uint8List> _sub;

  final PacketBuffer _buffer = PacketBuffer();
  final Map<int, Completer<Object?>> _pending = <int, Completer<Object?>>{};
  final StreamController<Msg> _pushes = StreamController<Msg>.broadcast();

  /// 连接关闭事件（原因字符串，仅首次断开发一次）。
  ///
  /// P4：断线状态由连接层**一处**发出（谁改状态谁通知），上层
  /// （SessionRegistry）只订阅这里，不另建轮询。
  final StreamController<String> _closedEvents =
      StreamController<String>.broadcast();

  Completer<Map<String, Object?>>? _handshake;
  int _nextId = 0;
  bool _closed = false;
  Timer? _beatWatchdog;

  /// 主动发心跳的定时器（收到服务端心跳后安排一次，见 [_scheduleBeatSend]）。
  ///
  /// **前后台切换不碰它**：它是「回心跳」的唯一通道，进程还被前台服务保活时必须
  /// 继续跑；冻住时它自己不走，解冻后补发一次心跳正好是我们要的。
  Timer? _beatSend;

  /// 最后一次收到服务端包的**本地时刻** —— 判定「连接还活着吗」的唯一依据。
  ///
  /// 为什么不用「切后台多久了」：安卓切后台有两种命运 —— 被系统冻住（计时器不走、
  /// 收不到包），或者被前台服务保活（一切照常、心跳继续）。冻 5 分钟和保活 5 小时
  /// 的「挂起时长」都很大，但前者死了、后者活得好好的；唯一能区分它们的就是
  /// **最近有没有收到服务端的包**。
  DateTime? _lastInboundAt;

  /// 「判死定时器」是否被前后台切换挂起（见 [suspendKeepAlive]）。
  bool _watchdogSuspended = false;

  /// 服务端下发的心跳间隔（秒）。
  int heartbeatSeconds = 0;

  /// 超过这么久没收到服务端包 = 判死（= 看门狗窗口 `2×heartbeat`）。
  Duration get staleAfter => Duration(seconds: heartbeatSeconds * 2);

  /// 最后一次收到服务端包的时刻（`null` = 还没收到过）。
  DateTime? get lastInboundAt => _lastInboundAt;

  /// 路由字典（服务端 `handshakeAck` 的 `sys.dict`，形状 = **路由名 → 数字码**）。
  ///
  /// 官方 `Pomelo.as:216` `Routedic.init(_loc2_.sys.dict)`，而 `Routedic.as:17-21`
  /// 是 `_names = sys.dict` 再反查 `_ids[code] = name` —— 所以 `dict` 是
  /// **路由名 → 码**，不是码 → 路由名（我们下面同样反查一次）。
  Map<String, Object> routeDict = const <String, Object>{};

  /// 路由字典反向表（数字码 → 路由名），供解码压缩路由用（= 官方 `Routedic.getName`）。
  Map<int, String> _routeByCode = const <int, String>{};

  /// 服务端推送流（心跳/踢人之外的服务器主动消息）。
  Stream<Msg> get pushes => _pushes.stream;

  /// 连接关闭事件流：断线原因（首次断开发一次，P5-Q2A 的状态回落数据源）。
  Stream<String> get closed => _closedEvents.stream;

  bool get isClosed => _closed;

  // ------------------------------------------------------------- handshake

  /// 发一次握手并等响应。返回原始响应（含 `code` / `sys`）。
  ///
  /// `code != 200` 时**不发 ack**，由调用方决定是否关闭（与 Python 实现一致）。
  Future<Map<String, Object?>> handshake({
    Map<String, Object?>? user,
    Duration timeout = const Duration(seconds: 10),
  }) async {
    final sys = <String, Object?>{
      'version': '0.1.6b',
      'type': 'pomelo-flash-tcp',
      'pomelo_version': '0.7.x',
      // 官方 `Pomelo.as:80-90` 只在**启用了 Protobuf 且存过版本**时补
      // `sys.protoVersion = md5(...)`；我们走纯 JSON，官方在同样情况下也不带，
      // 故不补（与官方等价）。
    };
    final info = <String, Object?>{
      'sys': sys,
      'user': user,
    };

    _handshake = Completer<Map<String, Object?>>();
    _socket.add(pack(typeHandshake, utf8.encode(jsonEncode(info))));

    final Map<String, Object?> resp;
    try {
      resp = await _handshake!.future.timeout(timeout);
    } on TimeoutException {
      throw const HandshakeFailedException(-1, '握手超时（服务端未回包）');
    } finally {
      _handshake = null;
    }

    final s = resp['sys'];
    if (s is Map) {
      heartbeatSeconds = int.tryParse('${s['heartbeat'] ?? 0}') ?? 0;
      routeDict = Map<String, Object>.from(s['dict'] is Map ? s['dict'] as Map : const {});
      _routeByCode = _invertDict(routeDict);
    }
    if (codeOf(resp) == 200) {
      _socket.add(pack(typeHandshakeAck, const <int>[]));
      if (!_quiet) {
        _log.debug(_tag,
            '握手 ok  heartbeat=${heartbeatSeconds}s  dict=${routeDict.length}');
      }
      _armBeatWatchdog();
    }
    return resp;
  }

  // ------------------------------------------------------------- 心跳看门狗

  /// `2×heartbeatSeconds` 未收到服务端 `type=3` → 判掉线（P5-Q3）。
  ///
  /// P4 豁免依据：服务端踢线/网络半开**不保证**发通知，心跳超时是唯一
  /// 可靠的掉线信号，故这里必须有定时器（不属于「另建轮询感知状态」）。
  void _armBeatWatchdog() {
    _beatWatchdog?.cancel();
    // 前后台挂起期间**不武装**：安卓冻进程时定时器不走，解冻后那条旧定时器会
    // 「欠账补爆」，把一条还活着的连接当成掉线（切后台 >2 分钟必掉的真凶）。
    if (_closed || heartbeatSeconds <= 0 || _watchdogSuspended) return;
    final limit = heartbeatSeconds * 2;
    _beatWatchdog = Timer(Duration(seconds: limit), () {
      // 掉线现场：在飞请求数 + 距上次收包毫秒数（弱网拥塞 / 静默断链靠它区分）。
      final since = _lastInboundAt == null
          ? '?'
          : DateTime.now().difference(_lastInboundAt!).inMilliseconds;
      _log.warn(
        _tag,
        '${limit}s 未收到服务器响应 → 判定掉线'
        '（在飞请求 ${_pending.length}，距上次收包 ${since}ms）',
      );
      _failAll(HeartbeatLostException(limit));
      unawaited(_shutdown());
    });
  }

  // ------------------------------------------------------- 前后台（保活/判活）

  /// 前台 → 后台：**只停「判死」的看门狗**，回心跳的定时器保持原样。
  ///
  /// 停看门狗的理由：安卓会冻结缓存进程，冻结期间计时器不走；解冻后那条超时的
  /// 定时器会立刻补触发 —— 哪怕这条连接其实还活着，也会被我们自己判死。
  /// 不动 [_beatSend] 的理由：进程被前台服务保活时，回心跳必须继续发（见字段注释）。
  void suspendKeepAlive() {
    if (_closed) return;
    _watchdogSuspended = true;
    _beatWatchdog?.cancel();
    _beatWatchdog = null;
  }

  /// 后台 → 前台：按「最近一次收包」判断连接是否还活着。
  ///
  /// 返回 `true` = 还活着（看门狗已重新武装，什么都不用做）；
  /// 返回 `false` = 已经死了/判不了 → 由上层（`SessionRegistry`）走一次恢复。
  ///
  /// **这里绝不自己判死**：杀掉连接是看门狗的活，而看门狗此刻刚被挂起过 ——
  /// 让上层带着「可能还活着」的疑虑去做一次重连，比在这里武断地断线安全。
  bool resumeKeepAlive() {
    _watchdogSuspended = false;
    if (_closed) return false;
    // 服务端没下发心跳间隔 → 没有判活依据，保守当作还活着（不制造重连）。
    if (heartbeatSeconds <= 0) return true;
    if (isConnectionStale(
      lastInboundAt: _lastInboundAt,
      now: DateTime.now(),
      staleAfter: staleAfter,
    )) {
      return false;
    }
    _armBeatWatchdog();
    return true;
  }

  /// 收到服务端心跳后，安排一次「过 `heartbeat` 秒主动发心跳」（官方 `beat()`）。
  void _scheduleBeatSend() {
    _beatSend?.cancel();
    _beatSend = null;
    if (_closed || heartbeatSeconds <= 0) return;
    _beatSend = Timer(Duration(seconds: heartbeatSeconds), () {
      if (_closed) return;
      try {
        _socket.add(pack(typeHeartbeat, const <int>[]));
      } on Object catch (e) {
        // 解冻后补发这一发时，socket 可能已经被内核/服务端收走了 —— 记一笔就好，
        // 判死交给「回前台判活 + 恢复」那条路（这里不自己断线）。
        _log.debug(_tag, '补发心跳失败（连接已断）：$e');
      }
    });
  }

  // ---------------------------------------------------------------- request

  /// 发一个请求并等响应。**并发安全**。
  Future<Object?> request(
    String route,
    Object? body, {
    Duration timeout = const Duration(seconds: 20),
  }) async {
    if (_closed) throw const ConnectionClosedException('连接已关闭');

    final id = ++_nextId;
    final box = Completer<Object?>();
    _pending[id] = box;
    try {
      _socket.add(pack(typeData, encodeMessage(id, msgRequest, route, body)));
      return await box.future.timeout(timeout);
    } on TimeoutException {
      throw RequestTimeoutException(route, timeout.inMilliseconds);
    } finally {
      _pending.remove(id);
    }
  }

  /// 发一个不等响应的通知。
  void notify(String route, Object? body) {
    if (_closed) return;
    _socket.add(pack(typeData, encodeMessage(0, msgNotify, route, body)));
  }

  // ----------------------------------------------------------------- 收包

  void _onBytes(Uint8List data) {
    if (_closed) return;
    // 收到任何字节（心跳 / 回包 / 推送）= 连接还活着的直接证据（判活只看这个）。
    _lastInboundAt = DateTime.now();
    final List<Packet> packets;
    try {
      packets = _buffer.feed(data);
    } on Object catch (e) {
      _log.debug(_tag, '组包失败：$e');
      return;
    }
    for (final p in packets) {
      try {
        _onPacket(p);
      } on Object catch (e) {
        _log.debug(_tag, '处理包失败 type=${p.type}：$e');
      }
    }
  }

  void _onPacket(Packet p) {
    switch (p.type) {
      case typeHandshake:
        final c = _handshake;
        if (c != null && !c.isCompleted) {
          try {
            c.complete(
              Map<String, Object?>.from(jsonDecode(utf8.decode(p.body)) as Map),
            );
          } on Object catch (e) {
            c.completeError(ProtocolException('握手响应解析失败：$e'));
          }
        } else {
          _log.debug(_tag, '收到非预期握手包，忽略');
        }

      case typeHeartbeat:
        _armBeatWatchdog();
        // 官方**不立即回**：收到后过 `heartbeat` 秒才主动发一次
        // （`Pomelo.as:238-243` 收包 case 3 + `beat():134-143`）。我们照做。
        _scheduleBeatSend();

      case typeData:
        final m = decodeMessage(p.body, routeByCode: _routeByCode);
        if (m.id != 0) {
          final box = _pending.remove(m.id);
          if (box != null && !box.isCompleted) box.complete(m.body);
        } else if (!_pushes.isClosed) {
          _pushes.add(m);
        }

      case typeKick:
        _log.warn(_tag, '被服务器踢下线');
        _failAll(const KickedException());
        unawaited(_shutdown());

      default:
        _log.debug(_tag, '未知包类型 ${p.type}');
    }
  }

  // --------------------------------------------------------------- 关闭

  void _onDone() {
    _failAll(const ConnectionClosedException('服务端断开'));
    unawaited(_shutdown());
  }

  /// 让所有在飞请求失败。可重复调用（幂等）。
  void _failAll(Object error) {
    final wasClosed = _closed;
    final inflight = _pending.length;
    final hs = _handshake;
    if (hs != null && !hs.isCompleted) hs.completeError(error);
    if (_pending.isNotEmpty) {
      for (final box in _pending.values) {
        if (!box.isCompleted) box.completeError(error);
      }
      _pending.clear();
    }
    _closed = true;
    if (!wasClosed) {
      // info/warn 会把传输层异常净化成「网络连接中断」，errno 就没了；原始原因
      // （103 = 本机拆链 / 104 = 对端重置 / 超时）只进 debug，留给排查。
      final lastIn = _lastInboundAt;
      final silent = lastIn == null
          ? '?'
          : '${DateTime.now().difference(lastIn).inMilliseconds}ms';
      _log.debug(_tag, '断开：$error · 距上次收包 $silent · 在飞请求 $inflight');
    }
    // 关闭事件只发一次（首次断开）：上层据此回落登录状态（P5-Q2A）。
    if (!wasClosed && !_closedEvents.isClosed) _closedEvents.add('$error');
  }

  Future<void> close() async {
    if (!_closed) _failAll(const ConnectionClosedException('本地关闭'));
    await _shutdown();
  }

  Future<void> _shutdown() async {
    // 掉线 / 被踢：先把刚写的掉线日志刷盘，进程随后可能被系统回收。
    try {
      await _log.flushFile();
    } on Object {
      /* 刷盘失败不挡关闭 */
    }
    _beatWatchdog?.cancel();
    _beatWatchdog = null;
    _beatSend?.cancel();
    _beatSend = null;
    await _sub.cancel();
    try {
      await _socket.close();
    } on Object {
      /* 已经断了 */
    }
    if (!_pushes.isClosed) await _pushes.close();
    if (!_closedEvents.isClosed) await _closedEvents.close();
  }
}

/// **判活**：最近一次收包是不是已经"太久了"（= 这条连接大概率已经死了）。
///
/// 抽成顶层纯函数是为了能单测 —— 真连接要 `Socket` + 真服务器，测不了。
///
/// * `lastInboundAt == null`（一包都没收到过）→ 判死（握手都不成，没什么可保的）；
/// * 距今超过 [staleAfter]（`2×heartbeat`，与服务端踢人窗口同量级）→ 判死；
/// * 否则活着。
bool isConnectionStale({
  required DateTime? lastInboundAt,
  required DateTime now,
  required Duration staleAfter,
}) {
  if (lastInboundAt == null) return true;
  return now.difference(lastInboundAt) > staleAfter;
}

/// 路由字典反向：`{路由名: 数字码}` → `{数字码: 路由名}`（供解码压缩路由）。
Map<int, String> _invertDict(Map<String, Object> nameToCode) {
  final byCode = <int, String>{};
  nameToCode.forEach((name, code) {
    final c = asInt(code, orElse: -1);
    if (c >= 0 && name.isNotEmpty) byCode[c] = name;
  });
  return byCode;
}
