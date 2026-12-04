/// 上古蛮荒的模式适配（唯一差异层）：房间参数、单人版换算、结算与宝箱路由。
///
/// 依据（官方 AS3）：
/// * 房间参数 `type = "dungeon3"`、名字「上古蛮荒」——`TeamThreeProxy.setParam / buy`；
/// * 单人 `players.length == 1` → `mid + 10000` 并退出房间——`TeamThreeProxy.start:242-258`；
/// * 结算 `finishSingleCopy`——`ExitBattleServerCmd.as:72-83`；
/// * 共享宝箱 `getDungeonTreasureDrop` → 逐件 `getDungeonTreasureReward {i}`——
///   `E8998.as:151-186` + `PickUpDropItemCmd.as:151-178`；
/// * 参考实现的单人多人版：`MANHUANG_MODE = "multi"` 直接 `createSinglePlayerCopy(1400xxx)`。
library;

import '../../../domain/multiplayer.dart';

class ManhuangMode {
  const ManhuangMode._();

  static const MultiplayerMode mode = MultiplayerMode.manhuang;

  // ---- 等待房间（主服） ----
  static const String createRoomRoute =
      'room.waitingRoomHandler.createWaitingRoom';
  static const String joinRoomRoute = 'room.waitingRoomHandler.joinWaitingRoom';
  static const String setRoomRoute = 'room.waitingRoomHandler.setForWaitingRoom';
  static const String playerStatusRoute =
      'room.waitingRoomHandler.changePlayerStatus';
  static const String prepareRoute =
      'room.waitingRoomHandler.prepareCreateOnlineCopy';
  static const String loadingRoute = 'room.waitingRoomHandler.loadingProgress';
  static const String exitRoomRoute = 'room.waitingRoomHandler.exitWaitingRoom';
  static const String pingRoute = 'room.waitingRoomHandler.ping';
  static const String broadcastPingRoute =
      'room.waitingRoomHandler.broadcastMessagePingTime';

  // ---- 单人 / 结算（主服） ----
  static const String createSingleCopyRoute =
      'scene.copyHandler.createSinglePlayerCopy';
  static const String finishCopyRoute = 'scene.copyHandler.finishSingleCopy';
  static const String treasureDropRoute =
      'scene.copyHandler.getDungeonTreasureDrop';
  static const String treasureRewardRoute =
      'scene.copyHandler.getDungeonTreasureReward';

  // ---- 战斗服（第二条连接） ----
  static const String battleEnterRoute = 'copy.copyHandler.enter';
  static const String battleExitRoute = 'copy.copyHandler.battleExit';
  static const String battleKeyRoute = 'copy.copyHandler.keyOperation';

  /// 加载完成（官方 `BattleMapBase.sendToServerReady`，**request**）。
  static const String battleLoadCompleteRoute = 'copy.copyHandler.loadComplete';

  /// 建房 body：官方 `createWaitingRoom` 只认 `dungeonId` + `type`。
  static Map<String, Object?> createRoomBody(int dungeonId) =>
      <String, Object?>{
        'dungeonId': dungeonId,
        'type': mode.roomType,
      };

  /// 房主设置（密码 + 战力门槛）。密码只可 6 位数字（`RoomSetView.as:29-35`）。
  static Map<String, Object?> setRoomBody({
    required String roomId,
    required String password,
    required int fightPower,
  }) =>
      <String, Object?>{
        'roomId': roomId,
        'pwd': password,
        'fightPower': '$fightPower',
      };

  /// 加入房间：先用 `{roomId}`；回包 `seek == 1` 才带上密码再发一次。
  static Map<String, Object?> joinRoomBody(
    String roomId, {
    String? password,
  }) =>
      <String, Object?>{
        'roomId': roomId,
        'pwd': ?password,
        if (password != null) 'seek': 0,
      };

  /// 加载进度上报：参考实现只报一次 100%，服务端即推 `onCreateOnlineCopy`。
  static Map<String, Object?> loadingBody(String roomId) => <String, Object?>{
        'roomId': roomId,
        'percent': 100,
        'version': 1,
      };

  static Map<String, Object?> prepareBody(String roomId) =>
      <String, Object?>{'roomId': roomId};

  static Map<String, Object?> exitRoomBody(String roomId) =>
      <String, Object?>{'roomId': roomId};

  /// 房间心跳（官方 5 秒一次；`PingRoomCmd.as:40-57`）。
  static Map<String, Object?> pingBody(String roomId, int nowMs) =>
      <String, Object?>{
        'roomId': roomId,
        'code': 200,
        'time': nowMs,
      };

  static Map<String, Object?> broadcastPingBody({
    required String roomId,
    required int uid,
    required int elapsedMs,
  }) =>
      <String, Object?>{
        'roomId': roomId,
        'code': 200,
        'time': elapsedMs,
        'uid': uid,
      };

  /// 单人进本（照搬参考实现：只发 `mid` + `rnd`，不带 `costGem`）。
  static Map<String, Object?> createSingleBody(int mid, int myRnd) =>
      <String, Object?>{'mid': mid, 'rnd': myRnd};

  /// 胜利结算：`rnd = 服务端 rnd ^ 本地 rnd`，星级固定 3（参考实现同款）。
  static Map<String, Object?> finishWinBody(int serverRnd, int myRnd) =>
      <String, Object?>{
        'win': 1,
        'rnd': serverRnd ^ myRnd,
        'star': 3,
      };

  /// 不领奖 = 官方“退出地图”：`win: 0`，人离开副本，不结算次数。
  static Map<String, Object?> finishExitBody(int serverRnd, int myRnd) =>
      <String, Object?>{
        'win': 0,
        'rnd': serverRnd ^ myRnd,
        'star': 0,
      };

  /// 战斗服 `enter` body（`SocketTeamProxy.onConnet:97-104`）。
  static Map<String, Object?> battleEnterBody({
    required OnlineCopyInfo info,
    required int uid,
  }) =>
      <String, Object?>{
        'instId': info.instId,
        'playerId': uid,
        'password': info.password,
        'abnormalFrameNum': 0,
        'cg': info.cg,
      };

  /// 随机房间密码：官方只允许 6 位数字。
  static String randomPassword(int Function(int max) nextInt) =>
      List<String>.generate(6, (_) => '${nextInt(10)}').join();
}
