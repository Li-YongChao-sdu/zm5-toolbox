/// 多人玩法（蛮荒 / 十绝…）的**纯数据模型**：模式、槽位、房间、战斗实例、战报。
///
/// 这里不碰 IO、不发包；所有解析都容错（服务端字段可能缺失 / 用字符串下发）。
library;

import 'dart:math';

/// 多人功能总开关。
///
/// **v1 = false**（2026-11-01 用户拍板）：代码与界面先全部落地，执行入口不开放；
/// 等抓包回放验证跑通后，把这里改成 `true` 即整体开放（UI / 批量 / 后台共用这一处）。
const bool kMultiplayerEnabled = false;

/// 单人“领取多人奖励”的风险提示（产品文案：不写操作步骤、不出现内部说法）。
const String kSoloMultiRewardWarning =
    '单人领取多人奖励不属于正常玩法流程，系统能够识别此类行为，存在账号风险，请谨慎开启。';

/// 已实现的多人模式。
enum MultiplayerMode {
  /// 上古蛮荒：官方模块 `teamThree`，房间参数 `type = "dungeon3"`。
  ///
  /// 关卡 id `1400101~1400113`；单人版 = `id + 10000`（`1410101~1410113`）。
  manhuang(
    label: '上古蛮荒',
    roomType: 'dungeon3',
    firstDungeonId: 1400101,
    lastDungeonId: 1400113,
    soloOffset: 10000,
  );

  const MultiplayerMode({
    required this.label,
    required this.roomType,
    required this.firstDungeonId,
    required this.lastDungeonId,
    required this.soloOffset,
  });

  /// 面向用户的玩法名（官方名）。
  final String label;

  /// 等待房间的 `type` 参数（建房 / 列房都带它）。
  final String roomType;

  final int firstDungeonId;
  final int lastDungeonId;

  /// 单人版关卡 id 偏移（官方 `start` 里 `mid + 10000`）。
  final int soloOffset;

  /// 13 关（含首尾）。
  List<int> get dungeonIds => <int>[
        for (var id = firstDungeonId; id <= lastDungeonId; id++) id,
      ];
}

/// 一个槽位：选哪个账号、用哪个存档档。
///
/// 「槽位」= 队伍里的一个座位（官方 `teamMaxNum = 3`）；`slot` 是账号下的存档档号
/// （官方 p1/p2 的 p 序号，0 起），**不是**队伍座位号。
class MultiplayerSlot {
  MultiplayerSlot({required this.accountId, this.slot = 0});

  String accountId;
  int slot;

  Map<String, Object?> toJson() => <String, Object?>{
        'accountId': accountId,
        'slot': slot,
      };

  factory MultiplayerSlot.fromJson(Map<String, Object?> j) => MultiplayerSlot(
        accountId: j['accountId'] as String? ?? '',
        slot: (j['slot'] as num?)?.toInt() ?? 0,
      );

  MultiplayerSlot clone() => MultiplayerSlot(accountId: accountId, slot: slot);
}

/// 一份多人任务的配置（挂在 `Job` 上，随方案一起落盘）。
class MultiplayerConfig {
  MultiplayerConfig({
    this.mode = MultiplayerMode.manhuang,
    this.dungeonId = 1400101,
    List<MultiplayerSlot>? slots,
    this.claimReward = true,
    this.soloMultiReward = false,
    this.runs = 1,
    this.secondsPerRun = 8,
  }) : slots = slots ?? <MultiplayerSlot>[];

  MultiplayerMode mode;

  /// 官方**多人版**关卡 id（单人执行时按 [MultiplayerMode.soloOffset] 换算）。
  int dungeonId;

  /// 队伍槽位（按水平顺序；1~3 个）。
  List<MultiplayerSlot> slots;

  /// 是否领奖（结算 + 领取奖励）。关闭 = 只打不结算，不消耗奖励次数。
  bool claimReward;

  /// 仅 1 个账号时可见：单人是否按“多人奖励”结算（照搬参考实现的多人版 id）。
  bool soloMultiReward;

  /// 一次任务跑几局（任务级设置）。
  int runs;

  /// 每局模拟战斗时长（秒，任务级设置）。
  int secondsPerRun;

  /// 实际要用的关卡 id：
  /// * 多人（≥2 槽位）→ 多人版 [dungeonId]；
  /// * 单人 + 领多人奖励 → 多人版 [dungeonId]（参考实现的 `MANHUANG_MODE = "multi"`）；
  /// * 单人 + 不领多人奖励 → 单人版 `dungeonId + 10000`。
  int midFor({required bool solo}) {
    if (!solo) return dungeonId;
    return soloMultiReward ? dungeonId : dungeonId + mode.soloOffset;
  }

  /// 这一份配置能不能跑：槽位去重、关卡在范围内。
  String? validate() {
    final ids = <String>{};
    for (final s in slots) {
      if (s.accountId.isEmpty) return '有槽位没有选择账号';
      if (!ids.add(s.accountId)) return '同一个账号不能占两个槽位';
    }
    if (slots.isEmpty) return '至少选择一个账号';
    if (slots.length > 3) return '最多三个槽位';
    if (!mode.dungeonIds.contains(dungeonId)) return '关卡不在当前玩法范围内';
    if (runs < 1) return '刷图次数至少 1';
    if (secondsPerRun < 1) return '每局时长至少 1 秒';
    return null;
  }

  MultiplayerConfig clone() => MultiplayerConfig(
        mode: mode,
        dungeonId: dungeonId,
        slots: <MultiplayerSlot>[for (final s in slots) s.clone()],
        claimReward: claimReward,
        soloMultiReward: soloMultiReward,
        runs: runs,
        secondsPerRun: secondsPerRun,
      );

  Map<String, Object?> toJson() => <String, Object?>{
        'mode': mode.name,
        'dungeonId': dungeonId,
        'slots': <Object?>[for (final s in slots) s.toJson()],
        'claimReward': claimReward,
        'soloMultiReward': soloMultiReward,
        'runs': runs,
        'secondsPerRun': secondsPerRun,
      };

  factory MultiplayerConfig.fromJson(Map<String, Object?> j) {
    final modeName = '${j['mode'] ?? ''}';
    final mode = MultiplayerMode.values.firstWhere(
      (m) => m.name == modeName,
      orElse: () => MultiplayerMode.manhuang,
    );
    return MultiplayerConfig(
      mode: mode,
      dungeonId: (j['dungeonId'] as num?)?.toInt() ?? mode.firstDungeonId,
      slots: <MultiplayerSlot>[
        for (final e in ((j['slots'] as List?) ?? const <Object?>[])
            .whereType<Map>())
          MultiplayerSlot.fromJson(Map<String, Object?>.from(e)),
      ],
      claimReward: j['claimReward'] as bool? ?? true,
      soloMultiReward: j['soloMultiReward'] as bool? ?? false,
      runs: max(1, (j['runs'] as num?)?.toInt() ?? 1),
      secondsPerRun: max(1, (j['secondsPerRun'] as num?)?.toInt() ?? 8),
    );
  }
}

/// 房间里的一个成员（等待房间回包 `players[]` 的安全投影）。
class RoomPlayer {
  const RoomPlayer({
    required this.uid,
    this.playerId = 0,
    this.name = '',
    this.fightPower = 0,
    this.status = 0,
  });

  /// 账号 uid（`battleExit.playerInfo[].playerId` 用它）。
  final int uid;

  /// 服务端房间里的玩家 id（可能是 uid，也可能是房间内序号）。
  final int playerId;
  final String name;
  final int fightPower;

  /// 0 = 未准备，1 = 已准备（官方 `changePlayerStatus`）。
  final int status;

  factory RoomPlayer.fromJson(Map<String, Object?> j) => RoomPlayer(
        uid: _int(j['uid']) ?? _int(j['playerId']) ?? 0,
        playerId: _int(j['playerId']) ?? 0,
        name: '${j['name'] ?? ''}',
        fightPower: _int(j['fightPower']) ?? 0,
        status: _int(j['status']) ?? 0,
      );
}

/// `onCreateOnlineCopy.message.playerInfos[]` 的一行 —— **战斗实例里的真实座位**。
///
/// 为什么不用建房回包的 `room.players`：那是「等待房间」的快照（通常只有房主），
/// 而结算名单必须与战斗实例一致（官方 `levelParam.users`，师徒参考实现用的也是
/// `online.playerInfos`）。少了人或座位对不上，服务端会判结算无效。
class OnlineCopyPlayer {
  const OnlineCopyPlayer({
    required this.uid,
    required this.playerId,
    this.name = '',
    this.hp = 1,
    this.campId = 1,
    this.cg = '',
    this.dead = false,
    this.exit = false,
  });

  /// 账号 uid（有的服务端只在 `playerId` 里给 uid）。
  final int uid;
  final int playerId;
  final String name;

  /// 结算上报的剩余血量（官方 `users[i].hp`；参考实现用 `hp ?? hpMax ?? 1`）。
  final int hp;
  final int campId;

  /// 这个座位用的配置包版本（`enter.cg` 应优先取它）。
  final String cg;
  final bool dead;
  final bool exit;

  factory OnlineCopyPlayer.fromJson(Map<String, Object?> j) {
    final uid = _int(j['uid']) ?? _int(j['playerId']) ?? 0;
    return OnlineCopyPlayer(
      uid: uid,
      playerId: _int(j['playerId']) ?? uid,
      name: '${j['name'] ?? ''}',
      hp: _int(j['hp']) ?? _int(j['hpMax']) ?? 1,
      campId: _int(j['campId']) ?? 1,
      cg: '${j['cg'] ?? ''}',
      dead: j['dead'] == true,
      exit: j['exit'] == true,
    );
  }
}

/// 等待房间快照。
///
/// 官方回包形状是 `{room: {...}}` / `{info: {...}}`，`players` 可能在
/// `room.players` 或 `room.data.players`（`TeamThreeProxy.start` 读的是后者），
/// 这里两种都认。
class RoomState {
  const RoomState({
    required this.roomId,
    required this.dungeonId,
    required this.players,
    this.lock = 0,
    this.fightPower = 0,
    this.password = '',
  });

  final String roomId;
  final int dungeonId;
  final List<RoomPlayer> players;

  /// 1 = 有密码。
  final int lock;

  /// 房主设置的最低战力。
  final int fightPower;

  /// 我们建/加房时用的密码（官方不回传明文，这里由发起方自带）。
  final String password;

  RoomState copyWith({List<RoomPlayer>? players, int? lock, String? password}) =>
      RoomState(
        roomId: roomId,
        dungeonId: dungeonId,
        players: players ?? this.players,
        lock: lock ?? this.lock,
        fightPower: fightPower,
        password: password ?? this.password,
      );

  /// 从建房 / 加房回包（`{room: ...}` 或直接 room）解析。
  static RoomState? from(Object? raw, {String password = ''}) {
    final map = _map(raw);
    if (map == null) return null;
    final room = _map(map['room']) ?? map;
    final id = '${room['roomId'] ?? room['id'] ?? ''}';
    if (id.isEmpty) return null;
    final data = _map(room['data']) ?? const <String, Object?>{};
    final dungeonId =
        _int(room['dungeonId']) ?? _int(data['dungeonId']) ?? 0;
    final playersRaw = (room['players'] as List?) ??
        (data['players'] as List?) ??
        const <Object?>[];
    return RoomState(
      roomId: id,
      dungeonId: dungeonId,
      players: <RoomPlayer>[
        for (final p in playersRaw.whereType<Map>())
          RoomPlayer.fromJson(Map<String, Object?>.from(p)),
      ],
      lock: _int(room['lock']) ?? _int(data['lock']) ?? 0,
      fightPower: _int(room['fightPower']) ?? _int(data['fightPower']) ?? 0,
      password: password,
    );
  }
}

/// `onCreateOnlineCopy` 推送里的战斗服实例信息。
class OnlineCopyInfo {
  const OnlineCopyInfo({
    required this.ip,
    required this.port,
    required this.instId,
    required this.password,
    required this.dungeonId,
    this.copyType = 0,
    this.cg = 'cg1',
    this.rnd,
    this.clientRnd,
    this.raw = const <String, Object?>{},
    this.players = const <OnlineCopyPlayer>[],
  });

  final String ip;
  final int port;
  final String instId;
  final String password;
  final int dungeonId;

  /// 副本类型（参考实现按它过滤推送：`copyType == dungeonId`）。
  final int copyType;

  /// 配置包版本（`copy.copyHandler.enter` 的 `cg`）。
  final String cg;

  /// 服务端随机数（`message.dungeonInfo.rnd`）——官方 `ServerRand`
  /// （`CommandModelManager.as:572`）。推送里没有就 null。
  final int? rnd;

  /// 服务端下发的本地随机数（`message.dungeonInfo.clientRnd`）——官方 `MyRand`
  /// （`CommandModelManager.as:573`）。结算 `rnd = rnd ^ clientRnd`。
  final int? clientRnd;

  /// 原始字段（探针 / 排障用；不参与业务判断）。
  final Map<String, Object?> raw;

  /// 战斗实例里的座位（官方 `onCreateOnlineCopy.message.playerInfos`）。
  ///
  /// **结算名单 / ready 键 / 座位号**都以它为准；空 = 服务端没下发（老形状）。
  final List<OnlineCopyPlayer> players;

  /// 自己在这个实例里的座位号（0 起）；找不到 → null。
  int? seatIndexOf(int uid) {
    for (var i = 0; i < players.length; i++) {
      if (players[i].uid == uid || players[i].playerId == uid) return i;
    }
    return null;
  }

  /// 该座位用的配置包版本（座位上的 `cg` 优先，其次实例级，最后 `cg1`）。
  String cgOf(int uid) {
    final seat = seatIndexOf(uid);
    if (seat != null) {
      final cg = players[seat].cg;
      if (cg.isNotEmpty) return cg;
    }
    return cg.isEmpty ? 'cg1' : cg;
  }

  static OnlineCopyInfo? from(Object? raw, {String fallbackCg = 'cg1'}) {
    final map = _map(raw);
    if (map == null) return null;
    final ip = '${map['ip'] ?? ''}';
    final port = _int(map['port']) ?? 0;
    final instId = '${map['instId'] ?? ''}';
    if (ip.isEmpty || port <= 0 || instId.isEmpty) return null;
    // 官方把两个随机数放在 `message.dungeonInfo` 里（`CommandModelManager.as:572-573`），
    // 不放顶层；顶层作为老形状的兼容回退。
    final di = _map(map['dungeonInfo']) ?? const <String, Object?>{};
    final playersRaw =
        (map['playerInfos'] as List?) ?? (map['players'] as List?) ?? const <Object?>[];
    return OnlineCopyInfo(
      ip: ip,
      port: port,
      instId: instId,
      password: '${map['password'] ?? ''}',
      dungeonId: _int(map['dungeonId']) ?? _int(di['dungeonId']) ?? 0,
      copyType: _int(map['copyType']) ?? 0,
      cg: '${map['cg'] ?? fallbackCg}',
      rnd: _int(di['rnd']) ?? _int(map['rnd']),
      clientRnd: _int(di['clientRnd']) ?? _int(map['clientRnd']),
      raw: map,
      players: <OnlineCopyPlayer>[
        for (final e in playersRaw.whereType<Map>())
          OnlineCopyPlayer.fromJson(Map<String, Object?>.from(e)),
      ],
    );
  }
}

/// 战斗服 `copy.copyHandler.battleExit` 的报文（官方的“帧上报”出口）。
///
/// 官方每个客户端各发一份：`playerInfo` 列**全员**，`data` 蛮荒为空数组；
/// `frameNum` = 客户端本地帧号（`QCOnServerFrame.cliCurrFrame`，30fps 递增）。
/// **v1 不发按键**（参考实现验证过不需要）→ 本地帧号停在 0，所以这里固定 0；
/// 以后接入抓包回放再改成真实帧号。
class BattleReport {
  const BattleReport({
    required this.battleResult,
    required this.playerInfo,
    this.data = const <Object?>[],
    required this.frameNum,
  });

  /// 5 = 胜利，4 = 失败，1 = 退出（`LevelResultParam`）。
  final int battleResult;
  final List<Map<String, Object?>> playerInfo;
  final List<Object?> data;
  final int frameNum;

  Map<String, Object?> toJson() => <String, Object?>{
        'battleResult': battleResult,
        'playerInfo': playerInfo,
        'data': data,
        'frameNum': frameNum,
      };

  /// 按官方 `ExitBattleServerCmd.as:147-182` 的字段构造。
  ///
  /// `hp` 取座位上的血量（缺省 1：参考实现真服验证过，服务端只用它判断存活/展示，
  /// 不校验绝对值）；`frameNum` **必须 ≥ 1** —— 官方用 `QCOnServerFrame.cliCurrFrame`
  /// （30fps 递增），发 0 等于「一帧都没打」，服务端可能判结算无效。
  factory BattleReport.of({
    required int battleResult,
    required List<RoomPlayer> players,
    required int selfUid,
    List<Object?> data = const <Object?>[],
    int frameNum = 1,
    String from = 'gate',
  }) =>
      BattleReport(
        battleResult: battleResult,
        playerInfo: <Map<String, Object?>>[
          for (final p in players)
            <String, Object?>{
              'playerId': p.uid,
              'hp': 1,
              'isme': p.uid == selfUid,
              'campId': 1,
              'dead': false,
              'exit': false,
              'from': from,
            },
        ],
        data: data,
        frameNum: frameNum < 1 ? 1 : frameNum,
      );

  /// 用**战斗实例座位**（`onCreateOnlineCopy.playerInfos`）构造结算报文。
  ///
  /// 这是多人路径的正确数据源：建房回包的 `room.players` 只有房主，用它结算会被
  /// 服务端判「人数/座位不符」。
  factory BattleReport.fromInstance({
    required int battleResult,
    required OnlineCopyInfo info,
    required int selfUid,
    required int frameNum,
    List<Object?> data = const <Object?>[],
    String from = 'gate',
  }) {
    final rows = info.players;
    return BattleReport(
      battleResult: battleResult,
      playerInfo: <Map<String, Object?>>[
        for (final p in rows)
          <String, Object?>{
            'playerId': p.uid,
            'hp': p.hp <= 0 ? 1 : p.hp,
            'isme': p.uid == selfUid || p.playerId == selfUid,
            'campId': p.campId,
            'dead': p.dead,
            'exit': p.exit,
            'from': from,
          },
      ],
      data: data,
      frameNum: frameNum < 1 ? 1 : frameNum,
    );
  }
}

/// 结算帧号：`帧推送条数 × enter 回包的 sendKeyFrameNum`，**至少 1**。
///
/// 官方 `frameNum = QCOnServerFrame.cliCurrFrame`（客户端本地帧号，30fps 递增）；
/// 我们不发按键，只能用服务端推来的帧数折算（师徒参考实现同款）。
int battleExitFrameNum({required int frames, required int framesPerPush}) {
  final per = framesPerPush <= 0 ? 1 : framesPerPush;
  final total = frames * per;
  return total < 1 ? 1 : total;
}

/// 共享宝箱剩余次数（`info.dungeonTreasure[shareId].remainCnt`）。
///
/// **查不到按 0**（fail-closed）：`DungeonTreasureShare.purchaseTicket=300`，
/// 免费次数用完后每领一件都扣点券；参考实现也是「读不到 = 0，整轮不发」。
/// `shareId <= 0`（判不了是哪个池子）→ null（不据此砍轮数）。
int? treasureRemainOf(Map<int, int>? treasure, int shareId) {
  if (shareId <= 0) return null;
  return treasure?[shareId] ?? 0;
}

/// 一次多人任务的结果（给日志 / 后台条目回写）。
class MultiplayerRunResult {
  const MultiplayerRunResult({
    required this.ok,
    required this.message,
    this.runs = 0,
    this.gained = const <String, int>{},
  });

  final bool ok;
  final String message;
  final int runs;
  final Map<String, int> gained;

  static const MultiplayerRunResult disabled = MultiplayerRunResult(
    ok: false,
    message: '多人暂未开放',
  );
}

Map<String, Object?>? _map(Object? raw) =>
    raw is Map ? Map<String, Object?>.from(raw) : null;

int? _int(Object? raw) {
  if (raw is num) return raw.toInt();
  if (raw is String) return int.tryParse(raw);
  return null;
}
