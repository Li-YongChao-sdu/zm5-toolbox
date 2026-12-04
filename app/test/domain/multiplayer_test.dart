import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/domain/job.dart';
import 'package:zm5/domain/multiplayer.dart';
import 'package:zm5/services/multiplayer/modes/manhuang.dart';

void main() {
  group('MultiplayerConfig', () {
    test('单人：关“多人奖励”走单人版，开则走多人版', () {
      final cfg = MultiplayerConfig(
        dungeonId: 1400101,
        slots: <MultiplayerSlot>[MultiplayerSlot(accountId: 'a')],
      );
      expect(cfg.midFor(solo: true), 1410101);
      cfg.soloMultiReward = true;
      expect(cfg.midFor(solo: true), 1400101);
      expect(cfg.midFor(solo: false), 1400101);
    });

    test('校验：空槽 / 重复账号 / 关卡越界', () {
      expect(
        MultiplayerConfig(slots: <MultiplayerSlot>[]).validate(),
        contains('至少'),
      );
      expect(
        MultiplayerConfig(
          slots: <MultiplayerSlot>[
            MultiplayerSlot(accountId: 'a'),
            MultiplayerSlot(accountId: 'a'),
          ],
        ).validate(),
        contains('不能占两个'),
      );
      expect(
        MultiplayerConfig(
          dungeonId: 999,
          slots: <MultiplayerSlot>[MultiplayerSlot(accountId: 'a')],
        ).validate(),
        contains('关卡'),
      );
    });

    test('JSON 往返', () {
      final cfg = MultiplayerConfig(
        dungeonId: 1400105,
        slots: <MultiplayerSlot>[
          MultiplayerSlot(accountId: 'a', slot: 1),
          MultiplayerSlot(accountId: 'b'),
        ],
        claimReward: false,
        soloMultiReward: true,
        runs: 3,
        secondsPerRun: 12,
      );
      final back = MultiplayerConfig.fromJson(cfg.toJson());
      expect(back.mode, MultiplayerMode.manhuang);
      expect(back.dungeonId, 1400105);
      expect(back.slots.map((s) => s.accountId), <String>['a', 'b']);
      expect(back.slots.first.slot, 1);
      expect(back.claimReward, isFalse);
      expect(back.soloMultiReward, isTrue);
      expect(back.runs, 3);
      expect(back.secondsPerRun, 12);
    });
  });

  group('Job.kind', () {
    test('旧 JSON 没有 kind → 日常；多人 JSON 往返', () {
      final old = Job.fromJson(const <String, Object?>{
        'id': 'j1',
        'name': '旧方案',
        'targets': <Object?>[],
      });
      expect(old.kind, JobKind.daily);

      final job = Job(
        id: 'j2',
        name: '蛮荒',
        kind: JobKind.multiplayer,
        multiplayer: MultiplayerConfig(
          slots: <MultiplayerSlot>[MultiplayerSlot(accountId: 'a')],
        ),
      );
      final back = Job.fromJson(job.toJson());
      expect(back.kind, JobKind.multiplayer);
      expect(back.multiplayer!.slots.single.accountId, 'a');
      expect(back.runnableCount, 1);
    });
  });

  group('房间 / 实例 / 战报', () {
    test('房间回包：players 在 data 里也能认', () {
      final room = RoomState.from(const <String, Object?>{
        'room': <String, Object?>{
          'roomId': '123',
          'data': <String, Object?>{
            'dungeonId': 1400101,
            'players': <Object?>[
              <String, Object?>{'uid': 11, 'name': '甲'},
              <String, Object?>{'playerId': 22, 'name': '乙'},
            ],
          },
        },
      });
      expect(room, isNotNull);
      expect(room!.roomId, '123');
      expect(room.dungeonId, 1400101);
      expect(room.players.map((p) => p.uid), <int>[11, 22]);
    });

    test('onCreateOnlineCopy：必要字段齐全才认；随机数取自 dungeonInfo', () {
      final info = OnlineCopyInfo.from(const <String, Object?>{
        'ip': '1.2.3.4',
        'port': '9000',
        'instId': 'abc',
        'password': 'pw',
        'dungeonId': '1400101',
        'copyType': 1400101,
        // 官方 `CommandModelManager.as:572-573` 读 `message.dungeonInfo.*`。
        'dungeonInfo': <String, Object?>{'rnd': '123', 'clientRnd': '456'},
      });
      expect(info, isNotNull);
      expect(info!.port, 9000);
      expect(info.dungeonId, 1400101);
      expect(info.rnd, 123);
      expect(info.clientRnd, 456);
      expect(
        OnlineCopyInfo.from(const <String, Object?>{'ip': '1.2.3.4'}),
        isNull,
      );
    });

    test('战斗服战报：全员 playerInfo、isme 只标自己、帧号至少 1', () {
      final report = BattleReport.of(
        battleResult: 5,
        players: const <RoomPlayer>[
          RoomPlayer(uid: 11, playerId: 11, name: '甲'),
          RoomPlayer(uid: 22, playerId: 22, name: '乙'),
        ],
        selfUid: 22,
        frameNum: 0,
      );
      expect(report.battleResult, 5);
      // 官方 `ExitBattleServerCmd.as:152` 用 `cliCurrFrame`（≥1）；
      // 0 帧等于「一帧都没打」，这里强制抬到 1。
      expect(report.frameNum, 1);
      expect(report.playerInfo.every((p) => p['from'] == 'gate'), isTrue);
      expect(report.data, isEmpty);
      expect(report.playerInfo.map((p) => p['playerId']), <int>[11, 22]);
      expect(report.playerInfo.map((p) => p['isme']), <bool>[false, true]);
    });
  });

  group('Manhuang 报文', () {
    test('结算 rnd = 服务端 ^ 本地；不领奖是 win:0', () {
      final win = ManhuangMode.finishWinBody(1234, 567);
      expect(win['win'], 1);
      expect(win['star'], 3);
      expect(win['rnd'], 1234 ^ 567);

      final exit = ManhuangMode.finishExitBody(1234, 567);
      expect(exit['win'], 0);
      expect(exit['star'], 0);
    });

    test('加房带密码时补 seek=0；建房只带 dungeonId + type', () {
      expect(ManhuangMode.joinRoomBody('r1'), <String, Object?>{'roomId': 'r1'});
      expect(
        ManhuangMode.joinRoomBody('r1', password: '123456'),
        <String, Object?>{'roomId': 'r1', 'pwd': '123456', 'seek': 0},
      );
      expect(
        ManhuangMode.createRoomBody(1400101),
        <String, Object?>{'dungeonId': 1400101, 'type': 'dungeon3'},
      );
    });

    test('随机密码固定 6 位数字', () {
      final pwd = ManhuangMode.randomPassword((max) => 7);
      expect(pwd, '777777');
      expect(pwd.length, 6);
    });
  });

  group('多人结算修复（2026-11-01）', () {
    test('帧号 = 帧数 × sendKeyFrameNum，且至少 1', () {
      expect(battleExitFrameNum(frames: 30, framesPerPush: 1), 30);
      expect(battleExitFrameNum(frames: 15, framesPerPush: 2), 30);
      expect(battleExitFrameNum(frames: 0, framesPerPush: 2), 1);
      expect(battleExitFrameNum(frames: 5, framesPerPush: 0), 5);
    });

    test('共享宝箱：池子已知但没记录 → 0（fail-closed，不扣点券）', () {
      expect(treasureRemainOf(const <int, int>{}, 1400100), 0);
      expect(treasureRemainOf(const <int, int>{1400100: 3}, 1400100), 3);
      // 判不了是哪个池子 → null（不据此砍轮数）
      expect(treasureRemainOf(const <int, int>{}, 0), isNull);
      expect(treasureRemainOf(null, 1400100), 0);
    });

    test('战斗实例座位：seatIndexOf / cgOf 按 playerInfos 取', () {
      final info = OnlineCopyInfo.from(const <String, Object?>{
        'ip': '1.2.3.4',
        'port': 9000,
        'instId': 'abc',
        'password': 'pw',
        'dungeonId': 1400101,
        'cg': 'cg1',
        'playerInfos': <Object?>[
          <String, Object?>{'uid': 11, 'playerId': 11, 'hp': 900, 'campId': 1, 'cg': 'cg9'},
          <String, Object?>{'uid': 22, 'playerId': 22, 'hp': 700},
        ],
      });
      expect(info, isNotNull);
      expect(info!.players, hasLength(2));
      expect(info.seatIndexOf(22), 1);
      expect(info.seatIndexOf(99), isNull);
      expect(info.cgOf(11), 'cg9');
      expect(info.cgOf(22), 'cg1');
    });

    test('battleExit 用实例座位（全员/血量/阵营/from），不再用建房快照', () {
      final info = OnlineCopyInfo.from(const <String, Object?>{
        'ip': '1.2.3.4',
        'port': 9000,
        'instId': 'abc',
        'password': 'pw',
        'dungeonId': 1400101,
        'playerInfos': <Object?>[
          <String, Object?>{'uid': 11, 'playerId': 11, 'hp': 900, 'campId': 2},
          <String, Object?>{'uid': 22, 'playerId': 22, 'hp': 700, 'campId': 2},
          <String, Object?>{'uid': 33, 'playerId': 33, 'hp': 500, 'campId': 2},
        ],
      })!;
      final report = BattleReport.fromInstance(
        battleResult: 5,
        info: info,
        selfUid: 22,
        frameNum: battleExitFrameNum(frames: 12, framesPerPush: 2),
      );
      expect(report.playerInfo, hasLength(3));
      expect(report.playerInfo.map((p) => p['playerId']), <int>[11, 22, 33]);
      expect(report.playerInfo.map((p) => p['hp']), <int>[900, 700, 500]);
      expect(report.playerInfo.map((p) => p['isme']), <bool>[false, true, false]);
      expect(report.playerInfo.map((p) => p['campId']), <int>[2, 2, 2]);
      expect(report.playerInfo.every((p) => p['from'] == 'gate'), isTrue);
      expect(report.frameNum, 24);
    });
  });
}
