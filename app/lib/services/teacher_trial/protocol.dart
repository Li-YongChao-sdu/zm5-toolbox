import 'dart:async';

import '../../core/logger.dart';
import '../../domain/multiplayer.dart';
import '../../domain/teacher_trial.dart';
import '../../protocol/codec.dart';
import '../../protocol/connection.dart';

const teacherTrialDungeon = 1200103;

Map<String, Object?> checkedTrialReply(Object? raw, String action) {
  if (raw is! Map ||
      trialInt(raw['code']) != 200 ||
      (raw['error'] != null && raw['error'] != '')) {
    throw StateError(
      '$action失败：${raw is Map ? raw['error'] ?? raw['msg'] ?? raw['code'] : '回包无效'}',
    );
  }
  return Map<String, Object?>.from(raw);
}

/// 注册后立即保存推送，避免请求返回前已收到通知造成漏等。
class TrialInbox {
  TrialInbox(Stream<Msg> pushes) {
    _subscription = pushes.listen(
      (message) {
        var route = '${message.route ?? ''}';
        var body = message.body;
        if (body is Map &&
            body['type'] is String &&
            body.containsKey('message')) {
          route = body['type'] as String;
          body = body['message'];
        }
        if (route == 'onSendFrame') frames++;
        if (const {
          'onPrepareCreateOnlineCopy',
          'onCreateOnlineCopy',
          'onCreateOnlineCopyError',
          'onAllLoadComplete',
          'onSendFrame',
        }.contains(route)) {
          final queue = _events.putIfAbsent(route, () => []);
          if (route != 'onSendFrame' || queue.isEmpty) queue.add(body);
          _wake();
        }
      },
      onError: (Object _) {
        _closed = true;
        _wake();
      },
      onDone: () {
        _closed = true;
        _wake();
      },
    );
  }
  late final StreamSubscription<Msg> _subscription;
  final Map<String, List<Object?>> _events = {};
  final List<Completer<void>> _waiting = [];
  bool _closed = false;
  int frames = 0;

  void _wake() {
    for (final waiter in List<Completer<void>>.of(_waiting)) {
      if (!waiter.isCompleted) waiter.complete();
    }
  }

  Future<Object?> take(
    String route, {
    Duration timeout = const Duration(seconds: 20),
  }) async {
    final clock = Stopwatch()..start();
    while (true) {
      final failure = _events['onCreateOnlineCopyError'];
      if (failure != null && failure.isNotEmpty) throw StateError('服务端拒绝创建试炼');
      final queue = _events[route];
      if (queue != null && queue.isNotEmpty) return queue.removeAt(0);
      if (_closed) throw StateError('试炼连接已关闭');
      final remaining = timeout - clock.elapsed;
      if (remaining <= Duration.zero) throw TimeoutException('等待试炼通知超时');
      final waiter = Completer<void>();
      _waiting.add(waiter);
      try {
        await waiter.future.timeout(remaining);
      } finally {
        _waiting.remove(waiter);
      }
    }
  }

  Future<void> close() async {
    _closed = true;
    _wake();
    await _subscription.cancel();
  }
}

void validateTrialInstances(
  OnlineCopyInfo teacher,
  OnlineCopyInfo student,
  int teacherUid,
  int studentUid,
) {
  if (teacherUid == studentUid ||
      teacher.ip != student.ip ||
      teacher.port != student.port ||
      teacher.instId != student.instId ||
      teacher.password.isEmpty ||
      teacher.password != student.password) {
    throw StateError('师徒战斗实例不一致');
  }
  for (final info in [teacher, student]) {
    final uids = info.players.map((p) => p.uid).toSet();
    if (info.players.length != 2 ||
        uids.length != 2 ||
        !uids.contains(teacherUid) ||
        !uids.contains(studentUid) ||
        info.seatIndexOf(teacherUid) == info.seatIndexOf(studentUid) ||
        (info.dungeonId != 0 && info.dungeonId != teacherTrialDungeon)) {
      throw StateError('战斗实例角色与所选师徒不符');
    }
  }
}

/// 师徒战斗服适配；保持主服账号常驻，仅本任务的战斗连接在局末关闭。
class TrialBattle {
  TrialBattle._(this.connection) : inbox = TrialInbox(connection.pushes);
  final PomeloConnection connection;
  final TrialInbox inbox;
  int framesPerPush = 1;

  static Future<TrialBattle> connect(OnlineCopyInfo info, Logger log) async =>
      TrialBattle._(
        await PomeloConnection.open(
          host: info.ip,
          port: info.port,
          sni: '',
          log: log,
          tag: 'teacher-trial',
          timeout: const Duration(seconds: 12),
          handshakeUser: const {},
        ),
      );

  Future<void> enter(OnlineCopyInfo info, int uid) async {
    final reply = checkedTrialReply(
      await connection.request('copy.copyHandler.enter', {
        'instId': info.instId,
        'playerId': '$uid',
        'password': info.password,
        'abnormalFrameNum': 0,
        'cg': info.cgOf(uid),
      }),
      '进入试炼战斗',
    );
    final nested = reply['info'];
    framesPerPush =
        trialInt(reply['sendKeyFrameNum']) ??
        (nested is Map ? trialInt(nested['sendKeyFrameNum']) : null) ??
        1;
    if (framesPerPush <= 0) throw StateError('战斗帧参数无效');
  }

  Future<void> loadComplete() async {
    checkedTrialReply(
      await connection.request('copy.copyHandler.loadComplete', const {}),
      '加载试炼',
    );
  }

  void ready(int seat) => connection.notify('copy.copyHandler.keyOperation', {
    'keys': [84],
    'objs': [
      {'ready': true, 'uid': seat, 'teamPs': seat},
    ],
  });

  Future<void> exit(OnlineCopyInfo info, int uid) async {
    if (inbox.frames <= 0) throw StateError('战斗未开始，未提交结算');
    final report = BattleReport.fromInstance(
      battleResult: 5,
      info: info,
      selfUid: uid,
      frameNum: battleExitFrameNum(
        frames: inbox.frames,
        framesPerPush: framesPerPush,
      ),
    );
    // Python 发布版此字段为字符串，师徒处理器与蛮荒保持各自报文口径。
    final body = report.toJson();
    body['playerInfo'] = [
      for (final row in report.playerInfo)
        {...row, 'playerId': '${row['playerId']}'},
    ];
    checkedTrialReply(
      await connection.request('copy.copyHandler.battleExit', body),
      '试炼结算',
    );
  }

  Future<void> close() async {
    await inbox.close();
    await connection.close();
  }
}
