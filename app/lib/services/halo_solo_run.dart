import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../core/logger.dart';
import '../domain/bag.dart';
import '../domain/gain_entries.dart';
import '../domain/multiplayer.dart';
import '../protocol/codec.dart';
import '../protocol/connection.dart';

int? _int(Object? value) => int.tryParse('$value');
Map _map(Object? value) => value is Map ? value : const {};

const haloSoloScores = [3000, 1000];

/// 与电脑端 halo_solo.score_parts 的两种报文保持一致。
Map<String, Object?> haloSoloReport(int uid, int score) {
  if (!haloSoloScores.contains(score)) throw ArgumentError('仅支持单人3000分或1000分');
  return {
    'battleResult': 5,
    'playerInfo': [
      {
        'playerId': '$uid',
        'hp': 1,
        'isme': true,
        'campId': 1,
        'dead': false,
        'exit': false,
        'from': '',
      },
    ],
    'data': [
      for (var i = 0; i < score ~/ 1000; i++)
        {
          'win': true,
          'uid': '$uid',
          'hp': 1000,
          'hpMax': 1000,
          'frame': 0,
          'remainTime': 600,
          'time': 600,
          'remainHpPercent': 1000,
          'score': 1000,
        },
    ],
    'frameNum': 0,
  };
}

abstract interface class HaloBattle {
  Future<Object?> request(String route, Map<String, Object?> body);
  Future<void> close();
}

class HaloBattleSocket implements HaloBattle {
  HaloBattleSocket(this.connection);
  final PomeloConnection connection;
  static Future<HaloBattle> connect(OnlineCopyInfo info, Logger log) async =>
      HaloBattleSocket(
        await PomeloConnection.open(
          host: info.ip,
          port: info.port,
          sni: '',
          log: log,
          tag: 'halo',
          timeout: const Duration(seconds: 10),
          handshakeUser: const {},
        ),
      );
  @override
  Future<Object?> request(String route, Map<String, Object?> body) =>
      connection.request(route, body);
  @override
  Future<void> close() => connection.close();
}

/// 每账号、存档独立文件。未知结果必须保留，应用重启后也不能自动重发。
class HaloJournal {
  HaloJournal(this.path);
  final String path;
  Future<Map?> read() async {
    final file = File(path);
    if (!await file.exists()) return null;
    final value = jsonDecode(await file.readAsString());
    if (value is! Map) throw StateError('十绝阵核对记录损坏，停止操作');
    return value.isEmpty ? null : value;
  }

  Future<void> write(Map? value) async {
    final file = File(path);
    await file.parent.create(recursive: true);
    final temp = File('$path.tmp');
    await temp.writeAsString(jsonEncode(value ?? {}), flush: true);
    await temp.rename(path);
  }
}

typedef HaloStatus = ({
  int dungeon,
  String name,
  int remaining,
  num power,
  num requiredPower,
  Map<String, int> items,
  (int, int) wallet,
  bool pending,
});

class HaloSoloRun {
  HaloSoloRun({
    required this.uid,
    required this.pushes,
    required this.send,
    required this.notify,
    required this.readInfo,
    required this.table,
    required this.checkActor,
    required this.shouldStop,
    required this.connectBattle,
    required this.readPending,
    required this.writePending,
    required this.log,
    this.itemName,
    this.timeout = const Duration(seconds: 15),
  });

  final int uid;
  final Stream<Msg> pushes;
  final Future<Object?> Function(String, Object?) send;
  final void Function(String, Map<String, Object?>) notify;
  final Future<Map> Function() readInfo;
  final Object? Function(String) table;
  final void Function() checkActor;
  final bool Function() shouldStop;
  final Future<HaloBattle> Function(OnlineCopyInfo) connectBattle;
  final Future<Map?> Function() readPending;
  final Future<void> Function(Map?) writePending;
  final void Function(String) log;
  final String? Function(String)? itemName;
  final Duration timeout;

  Map _checked(Object? response) {
    if (response is! Map ||
        _int(response['code']) != 200 ||
        (response['error'] != null && response['error'] != '')) {
      throw StateError('十绝阵操作结果未确认，停止且不自动重发');
    }
    final consume = response['consume'];
    if (consume != null && (consume is! List || consume.isNotEmpty)) {
      throw StateError('出现非预期消耗，停止十绝阵');
    }
    return response;
  }

  Future<Map> _request(String route, [Map body = const {}]) async {
    checkActor();
    final response = await send(route, body);
    checkActor();
    return _checked(response);
  }

  Future<HaloStatus> status() async {
    checkActor();
    final info = await readInfo();
    checkActor();
    final remaining = _int(_map(info['halo'])['haloRewardCnt']);
    final power = num.tryParse('${info['power']}');
    if (remaining == null ||
        remaining < 0 ||
        power == null ||
        !power.isFinite ||
        power < 0) {
      throw StateError('十绝阵次数或战力未就绪');
    }
    final dungeon = _int(
      (await _request('scene.haloHandler.getDungeonId'))['dungeonId'],
    );
    final row = _map(
      _map(table('Dungeon'))['$dungeon'] ?? _map(table('Dungeon'))[dungeon],
    );
    final need = num.tryParse('${row['powerMin2']}');
    if (dungeon == null ||
        dungeon < 1500101 ||
        dungeon > 1500160 ||
        need == null ||
        !need.isFinite ||
        need < 0) {
      throw StateError('十绝阵当期关卡或战力配置未就绪');
    }
    final rawItems = bagEntries(info);
    if (rawItems == null) throw StateError('背包资料未就绪');
    final items = <String, int>{};
    for (final entry in rawItems) {
      final count = _int(entry['count']);
      if (count == null || count < 0) throw StateError('背包数量未就绪');
      items['${entry['id']}'] = (items['${entry['id']}'] ?? 0) + count;
    }
    final wallet = _map(
      (await _request('connector.roleHandler.getUserInfo'))['user'],
    );
    final ticket = _int(wallet['ticket']);
    final yuanbao = _int(wallet['yuanbao']);
    if (ticket == null || ticket < 0 || yuanbao == null || yuanbao < 0) {
      throw StateError('点券或元宝余额未就绪');
    }
    var pending = await readPending();
    if (pending != null &&
        _int(pending['uid']) == uid &&
        remaining == (_int(pending['remaining']) ?? -2) - 1 &&
        ticket == _int(pending['ticket']) &&
        yuanbao == _int(pending['yuanbao']) &&
        items.entries.any(
          (e) => e.value > (_int(_map(pending!['items'])[e.key]) ?? 0),
        )) {
      await writePending(null);
      pending = null;
      log('十绝阵结果已核对，次数扣除1次且奖励到账');
    }
    return (
      dungeon: dungeon,
      name: '${row['name'] ?? '十绝阵'}',
      remaining: remaining,
      power: power,
      requiredPower: need,
      items: items,
      wallet: (ticket, yuanbao),
      pending: pending != null,
    );
  }

  Future<String> run({required int score, required int expectedDungeon}) async {
    haloSoloReport(uid, score); // 先校验档位，不能让外部调用传入任意分数。
    final before = await status();
    if (before.pending) throw StateError('存在未确认的十绝阵结果，请先在游戏内核对并重新查询');
    if (before.dungeon != expectedDungeon) throw StateError('十绝阵关卡已变化，请重新查询');
    if (before.remaining <= 0) return '十绝阵奖励次数已用尽';
    if (before.power < before.requiredPower) {
      return '战力不足，需${before.requiredPower.toInt()}，未建房';
    }
    if (shouldStop()) return '已停止，未建房';
    final inbox = _HaloInbox(pushes);
    HaloBattle? battle;
    String? room;
    try {
      final made = await _request('room.waitingRoomHandler.createWaitingRoom', {
        'dungeonId': before.dungeon,
        'type': 'halo',
      });
      final rawRoom = _map(made['room']);
      room = '${rawRoom['roomId'] ?? ''}';
      if (room.isEmpty) throw StateError('十绝阵房间号未确认');
      final players = rawRoom['players'] ?? _map(rawRoom['data'])['players'];
      if (players is List && players.length != 1) throw StateError('仅支持单人房间');
      checkActor();
      if (shouldStop()) return '已停止，未开始战斗';
      await _request('room.waitingRoomHandler.prepareCreateOnlineCopy', {
        'roomId': room,
      });
      // LoadTeamBattleAssetCmd.as:579,831：加载进度是单向通知，无成功回包。
      checkActor();
      notify('room.waitingRoomHandler.loadingProgress', {
        'roomId': room,
        'percent': 100,
        'version': 1,
      });
      final raw = await inbox.take('onCreateOnlineCopy', timeout);
      checkActor();
      final instance = OnlineCopyInfo.from(raw);
      // 公开单人房可下发空口令，沿用服务端值；身份仍由关卡和座位核对。
      // 对照电脑端 halo_solo.py 的 copy.copyHandler.enter 参数。
      if (instance == null ||
          instance.copyType != before.dungeon ||
          instance.players.length != 1 ||
          instance.seatIndexOf(uid) == null) {
        throw StateError('十绝阵战斗实例与当前单人存档不符');
      }
      battle = await connectBattle(instance);
      checkActor();
      _checked(
        await battle.request('copy.copyHandler.enter', {
          // 该服下发数字实例编号；入场必须与官方一样保留原始类型。
          'instId': instance.raw['instId'] ?? instance.instId,
          'playerId': '$uid',
          // Python / 官方入场参数保留服务端原值，null不能替换成空串。
          'password': instance.raw.containsKey('password')
              ? instance.raw['password']
              : instance.password,
          'abnormalFrameNum': 0,
          'cg': instance.cgOf(uid),
        }),
      );
      checkActor();
      await writePending({
        'uid': uid,
        'remaining': before.remaining,
        'ticket': before.wallet.$1,
        'yuanbao': before.wallet.$2,
        'items': before.items,
        'dungeon': before.dungeon,
        'score': score,
        'phase': 'battle_pending',
      });
      _checked(
        await battle.request(
          'copy.copyHandler.battleExit',
          haloSoloReport(uid, score),
        ),
      );
      final result = _checked(await inbox.take('onHaloResult', timeout));
      checkActor();
      if (_int(result['score']) != score) throw StateError('十绝阵服务端分数不符，停止领奖');
      // 只有服务端确认本局分数后才提交一次领奖；停止信号不丢弃已完成本局。
      final ready = await status();
      if (ready.remaining != before.remaining ||
          ready.wallet != before.wallet ||
          ready.dungeon != before.dungeon) {
        throw StateError('领奖前次数、关卡或余额已变化，停止且不重发');
      }
      final reward = await _request('scene.copyHandler.getHaloReward');
      final after = await status();
      if (after.remaining != before.remaining - 1 ||
          after.wallet != before.wallet ||
          !after.items.entries.any(
            (e) => e.value > (before.items[e.key] ?? 0),
          )) {
        throw StateError('十绝阵领奖已提交，但次数或到账未通过核查，停止且不重发');
      }
      await writePending(null);
      final gains = gainsOfResponse(reward, itemName: itemName);
      return '单人$score分领奖成功 · 剩余${after.remaining}次${gains == null ? '' : ' · $gains'}';
    } finally {
      await inbox.close();
      try {
        await battle?.close();
      } on Object {
        log('十绝阵战斗连接关闭异常');
      }
      if (room != null && room.isNotEmpty) {
        try {
          checkActor();
          await _request('room.waitingRoomHandler.exitWaitingRoom', {
            'roomId': room,
          });
        } on Object {
          log('十绝阵退房未确认，请在游戏内核对');
        }
      }
    }
  }
}

class _HaloInbox {
  _HaloInbox(Stream<Msg> stream) {
    sub = stream.listen(
      (msg) {
        var route = '${msg.route ?? ''}';
        var body = msg.body;
        if (body is Map &&
            body['type'] is String &&
            body.containsKey('message')) {
          route = body['type'] as String;
          body = body['message'];
        }
        if (route == 'onCreateOnlineCopyError' || route == 'kicked') {
          failed = true;
        }
        if (const {'onCreateOnlineCopy', 'onHaloResult'}.contains(route)) {
          events[route] = body;
        }
        wake?.complete();
        wake = null;
      },
      onError: (Object _) {
        failed = true;
        wake?.complete();
        wake = null;
      },
      onDone: () {
        failed = true;
        wake?.complete();
        wake = null;
      },
    );
  }
  late final StreamSubscription<Msg> sub;
  final events = <String, Object?>{};
  Completer<void>? wake;
  bool failed = false;
  Future<Object?> take(String route, Duration timeout) async {
    final elapsed = Stopwatch()..start();
    while (true) {
      if (failed) throw StateError('十绝阵连接关闭或创建被拒绝');
      if (events.containsKey(route)) return events.remove(route);
      final left = timeout - elapsed.elapsed;
      if (left <= Duration.zero) throw TimeoutException('十绝阵通知超时');
      wake = Completer<void>();
      try {
        await wake!.future.timeout(left);
      } finally {
        wake = null;
      }
    }
  }

  Future<void> close() => sub.cancel();
}
