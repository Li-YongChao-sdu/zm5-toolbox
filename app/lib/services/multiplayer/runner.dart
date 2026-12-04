/// 多人任务的执行器：单人（照搬参考实现）/ 多人（官方等待房间 + 战斗服）。
///
/// 与 `RunService` 的关系：
/// * 共用同一条主服请求管线（`RequestGate`）与同一个 `SessionRegistry`；
/// * 执行入口独立（多人不是日常任务），但都挂在「一键方案(Job)」上，
///   所以批量页 / 后台页用同一份调度数据。
///
/// **v1 总开关 `kMultiplayerEnabled = false`**：所有入口都直接返回“暂未开放”，
/// 单人/多人代码已就绪，等抓包回放验证后把开关打开即可。
library;

import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../../core/logger.dart';
import '../../data/repos.dart';
import '../../domain/account.dart';
import '../../domain/job.dart';
import '../../domain/multiplayer.dart';
import '../../domain/run.dart';
import '../../engine/gate.dart';
import '../../game/archive.dart';
import '../../game/session.dart';
import '../../gameinfo/service.dart';
import '../../tasks/dungeon_modes.dart';
import '../../tasks/gain_log.dart';
import '../account_service.dart';
import '../run_service.dart';
import '../save_state.dart';
import '../session_registry.dart';
import 'battle_link.dart';
import 'modes/manhuang.dart';
import 'room_link.dart';

/// 一个参与者的运行态（账号 · 档 · 连接 · 闸门）。
class _Participant {
  _Participant({
    required this.account,
    required this.slot,
    required this.session,
    required this.save,
    required this.gate,
  });

  final Account account;
  final int slot;
  final GameSession session;
  final SaveState save;
  final RequestGate gate;

  RoomLink? room;
  BattleLink? battle;

  /// 共享宝箱还剩几次：进档时从存档镜像读一次，领一次本地减一次。
  /// null = 表里查不到宝箱 / 存档还没进（不判次数，也不本地递减）。
  int? treasureRemain;

  int get uid => session.uid;
}

class MultiplayerService extends ChangeNotifier {
  bool Function()? busyElsewhere;

  MultiplayerService({
    required this.repos,
    required this.registry,
    required this.accounts,
    required this.runs,
    required this.log,
    required this.gameInfo,
    Random? rng,
    this.sleep,
  }) : _rng = rng ?? Random();

  final JsonRepos repos;
  final SessionRegistry registry;
  final AccountService accounts;
  final RunService runs;
  final Logger log;
  final GameInfoService? gameInfo;

  /// 测试注入（生产 null = 真实延时）。
  final Future<void> Function(Duration)? sleep;

  final Random _rng;

  bool _running = false;
  bool _stopRequested = false;
  RunOrigin? _origin;

  /// 当前阶段（给 UI 显示；无订阅，页面在执行期间刷新即可）。
  String phase = '';

  /// 给批量页的行按钮用（与日常执行同一套四态）。
  RunControl get control => RunControl(
        running: _running,
        stopping: _stopRequested,
        origin: _origin,
      );

  bool get running => _running;

  /// 这个玩法的全部关卡 id（给 UI 的关卡选择用）。
  List<int> get levelIds => MultiplayerMode.manhuang.dungeonIds;

  /// 关卡名（配置表 `Dungeon.name`；取不到就退回“第 N 关”）。
  String levelName(int id) {
    final row = _dungeonRow(id);
    final name = row?['name'];
    if (name != null && '$name'.isNotEmpty && '$name' != 'null') return '$name';
    return '第 $id 关';
  }

  /// 关卡最低战力（`powerMin2`，官方 `getHasPoswer` 用的就是它）。
  int? levelMinPower(int id) => _int(_dungeonRow(id)?['powerMin2']);

  Map<String, Object?>? _dungeonRow(int id) {
    final table = gameInfo?.table('Dungeon');
    if (table is! Map) return null;
    final row = table[id] ?? table['$id'];
    return row is Map ? Map<String, Object?>.from(row) : null;
  }

  /// 用户点停止：**当前这一局跑完**就停（轮边界，P1 的停止语义）。
  Future<void> stop() async {
    if (!_running) return;
    _stopRequested = true;
    notifyListeners();
  }

  // ------------------------------------------------------------ 执行入口

  /// 执行一份多人方案。返回结果给日志 / 后台条目回写。
  ///
  /// [interactive] = false 表示后台自动跑的那一趟（按钮只置灰、不给停止）。
  Future<MultiplayerRunResult> runJob(
    Job job, {
    bool interactive = true,
  }) async {
    if (!kMultiplayerEnabled) {
      log.warn('multiplayer', '多人暂未开放（等待抓包回放验证）');
      return MultiplayerRunResult.disabled;
    }
    final cfg = job.multiplayer;
    if (cfg == null) {
      return const MultiplayerRunResult(ok: false, message: '这份方案没有多人配置');
    }
    final bad = cfg.validate();
    if (bad != null) {
      return MultiplayerRunResult(ok: false, message: bad);
    }
    if (_running || runs.running || (busyElsewhere?.call() ?? false)) {
      return const MultiplayerRunResult(ok: false, message: '已有执行在进行中');
    }

    _running = true;
    _stopRequested = false;
    _origin = RunOrigin(
      level: RunLevel.totalPlan,
      interactive: interactive,
      jobId: job.id,
    );
    notifyListeners();
    try {
      final participants = await _prepare(cfg);
      if (participants.isEmpty) {
        return const MultiplayerRunResult(ok: false, message: '没有可用账号');
      }
      final result = participants.length == 1
          ? await _runSolo(job, cfg, participants.single)
          : await _runMulti(job, cfg, participants);
      return result;
    } on Object catch (e) {
      log.error('multiplayer', '执行失败：$e');
      return MultiplayerRunResult(ok: false, message: '$e');
    } finally {
      _running = false;
      _origin = null;
      phase = '';
      _stopRequested = false;
      notifyListeners();
    }
  }

  // ------------------------------------------------------------ 准备

  /// 账号上线 + 进档 + 建闸门。任一失败 → 整局不开始（避免“3 人局变 2 人局”）。
  Future<List<_Participant>> _prepare(MultiplayerConfig cfg) async {
    final out = <_Participant>[];
    final all = repos.accounts();
    for (final s in cfg.slots) {
      Account? account;
      for (final a in all) {
        if (a.id == s.accountId) account = a;
      }
      if (account == null) {
        log.error('multiplayer', '槽位账号不存在（已跳过）：${s.accountId}');
        return const <_Participant>[];
      }
      phase = '登录 ${account.label}';
      final session = await _ensureOnline(account);
      final save = registry.saveState(account.id);
      phase = '进入存档 ${account.label} 档${s.slot}';
      // 多人**允许切档**（用户 2026-11-01 拍板）：组队要求每个账号都站在方案
      // 指定的那一个档里，后台自动跑时也照切（日常的“不主动切档”只管日常）。
      await accounts.enterSlot(
        account,
        s.slot,
        session: session,
        save: save,
        tables: gameInfo?.table,
      );
      final gate = runs.probeGate(
        account: account,
        session: session,
        save: save,
      );
      out.add(_Participant(
        account: account,
        slot: s.slot,
        session: session,
        save: save,
        gate: gate,
      )..treasureRemain = _treasureRemainOf(save, cfg.dungeonId));
    }
    return out;
  }

  /// 共享宝箱剩余次数（`info.dungeonTreasure[treasureShareId].remainCnt`）。
  ///
  /// 蛮荒的宝箱 id 在 `DungeonGrade` 里（`1400100`），`Dungeon.treasureShareId` 是空的 ——
  /// 统一走 `dungeonTreasureShareId` 的两表回退。查不到 → null（不判次数）。
  int? _treasureRemainOf(SaveState save, int dungeonId) {
    final row = _dungeonRow(dungeonId);
    if (row == null) return null;
    final shareId = dungeonTreasureShareId(gameInfo?.table, row);
    // **查不到按 0**（fail-closed）：免费次数用完后再领会按 purchaseTicket 扣点券。
    return treasureRemainOf(dungeonTreasureOf(save.info), shareId);
  }

  Future<GameSession> _ensureOnline(Account a) async {
    final online = registry.online(a.id);
    if (online != null) return online;
    return registry.login(a);
  }

  // ------------------------------------------------------------ 单人

  /// 单人：官方“玩家只有 1 个时”不建房，直接单人副本。
  ///
  /// * 领多人奖励 → 多人版 id（参考实现 `MANHUANG_MODE = "multi"`）；
  /// * 不领 → 单人版 id（`+10000`）；
  /// * 领奖开关关 → 只打不结算（`win: 0`），不消耗次数。
  Future<MultiplayerRunResult> _runSolo(
    Job job,
    MultiplayerConfig cfg,
    _Participant p,
  ) async {
    final mid = cfg.midFor(solo: true);
    final gained = <String, int>{};
    var done = 0;
    for (var round = 1; round <= cfg.runs; round++) {
      if (_stopRequested) break;
      phase = '第 $round/${cfg.runs} 局：进入副本';
      final myRnd = _rng.nextInt(10000);
      final created = await p.gate.request(
        ManhuangMode.createSingleCopyRoute,
        ManhuangMode.createSingleBody(mid, myRnd),
      );
      _requireOk(ManhuangMode.createSingleCopyRoute, created);
      final resp = created is Map ? Map<String, Object?>.from(created) : null;
      if (_hasConsume(resp)) {
        throw const RoomException(
          'scene.copyHandler.createSinglePlayerCopy',
          '出现点券消耗，已停止',
        );
      }
      final serverRnd = _int(resp?['rnd']);
      if (serverRnd == null) {
        throw const RoomException(
          'scene.copyHandler.createSinglePlayerCopy',
          '回包没有 rnd',
        );
      }

      phase = '第 $round/${cfg.runs} 局：战斗中';
      await _delay(Duration(seconds: cfg.secondsPerRun));

      if (cfg.claimReward) {
        gained.addAll(await _claimTreasure(p));
        final finished = await p.gate.request(
          ManhuangMode.finishCopyRoute,
          ManhuangMode.finishWinBody(serverRnd, myRnd),
        );
        _requireOk(ManhuangMode.finishCopyRoute, finished);
        _addGains(gained, finished);
      } else {
        // 官方“退出地图”：win:0，不结算次数（用户 2026-11-01 拍板）。
        final exited = await p.gate.request(
          ManhuangMode.finishCopyRoute,
          ManhuangMode.finishExitBody(serverRnd, myRnd),
        );
        _requireOk(ManhuangMode.finishCopyRoute, exited);
      }
      done++;
    }
    return MultiplayerRunResult(
      ok: done > 0,
      message: _resultMessage(cfg, done, gained),
      runs: done,
      gained: gained,
    );
  }

  /// 共享宝箱：BOSS 死后 `getDungeonTreasureDrop` → 逐件 `getDungeonTreasureReward {i}`。
  ///
  /// 完全照搬参考实现（`daily_auto.py::run_manhuang:1244-1267`），并加上
  /// **次数保护**：参考实现先查 `remainCnt<=0` 就整轮跳过（`daily_auto.py:1229-1235`），
  /// 否则超出免费次数会按 `purchaseTicket:300` 扣点券（本项目禁止）。
  /// 宝箱是**账号级共享池**，3 个账号各领一次就要占 3 次额度 —— 所以这里
  /// 按 `treasureRemain` 本地递减，领完就停。
  Future<Map<String, int>> _claimTreasure(_Participant p) async {
    final gained = <String, int>{};
    final remain = p.treasureRemain;
    if (remain != null && remain <= 0) {
      log.info('multiplayer', '共享宝箱今天已领完，跳过（不扣点券）');
      return gained;
    }
    try {
      final resp = await p.gate.request(
        ManhuangMode.treasureDropRoute,
        const <String, Object?>{},
      );
      _requireOk(ManhuangMode.treasureDropRoute, resp);
      if (_hasConsume(resp)) {
        throw const RoomException(ManhuangMode.treasureDropRoute, '出现点券消耗，已停止');
      }
      final map = resp is Map
          ? Map<String, Object?>.from(resp)
          : const <String, Object?>{};
      final drops = (map['drop'] as List?) ?? const <Object?>[];
      for (var i = 0; i < drops.length; i++) {
        if (p.treasureRemain != null && p.treasureRemain! <= 0) break;
        final e = drops[i];
        final index =
            e is Map && e['dropIndex'] != null ? _int(e['dropIndex']) : i;
        final r = await p.gate.request(
          ManhuangMode.treasureRewardRoute,
          <String, Object?>{'i': index},
        );
        if (_codeOf(r) == 200) {
          if (_hasConsume(r)) {
            log.warn('multiplayer', '宝箱第 $index 件出现点券消耗，停止领取');
            break;
          }
          _addGains(gained, r);
          if (p.treasureRemain != null) {
            p.treasureRemain = max(0, p.treasureRemain! - 1);
          }
        } else {
          log.warn('multiplayer', '宝箱第 $index 件领取失败：${_msgOf(r)}');
        }
      }
    } on Object catch (e) {
      // 参考实现：宝箱异常不挡结算（照常 finish，奖励少了就少了）。
      log.warn('multiplayer', '共享宝箱异常（继续结算）：$e');
    }
    return gained;
  }

  // ------------------------------------------------------------ 多人

  /// 多人（≥2 账号）：等待房间 → 加载上报 → 战斗服 enter → 结算。
  ///
  /// 官方顺序见 `TeamThreeProxy` / `TeamThreeModule` / `SocketTeamProxy`；
  /// **本路径尚未真服验证**（v1 开关关闭，代码先就位）。
  Future<MultiplayerRunResult> _runMulti(
    Job job,
    MultiplayerConfig cfg,
    List<_Participant> players,
  ) async {
    final gained = <String, int>{};
    var done = 0;
    String? failure;
    for (var round = 1; round <= cfg.runs; round++) {
      if (_stopRequested) break;
      final password = ManhuangMode.randomPassword(_rng.nextInt);
      final host = players.first;
      RoomState? room;
      try {
        phase = '第 $round/${cfg.runs} 局：建房';
        host.room = RoomLink(
          session: host.session,
          gate: host.gate,
          log: log,
          uid: host.uid,
        );
        room = await host.room!.create(cfg.dungeonId, password: password);
        await host.room!.setRoom(
          roomId: room.roomId,
          password: password,
          fightPower: _minPowerOf(cfg.dungeonId) ?? 0,
        );

        phase = '第 $round/${cfg.runs} 局：队友加入';
        for (final p in players.skip(1)) {
          p.room = RoomLink(
            session: p.session,
            gate: p.gate,
            log: log,
            uid: p.uid,
          );
          await p.room!.join(room.roomId, password: password);
          await p.room!.changeStatus(room.roomId, 1);
        }
        // 房主也要报「已准备」：官方房间里每个玩家各自 changePlayerStatus(1)
        // （师徒参考实现对 master / student 都发）；漏了房主，prepare 可能进不了全员准备态。
        await host.room!.changeStatus(room.roomId, 1);

        phase = '第 $round/${cfg.runs} 局：准备联机副本';
        // **先订阅再上报**：推送是广播流，晚订阅会错过 onCreateOnlineCopy。
        final waiters = <Future<OnlineCopyInfo?>>[
          for (final p in players) _waitOnlineCopy(p, cfg.dungeonId),
        ];
        final prepares = <Future<bool>>[
          for (final p in players) p.room!.waitPrepare(),
        ];
        await host.room!.prepare(room.roomId);
        await Future.wait(prepares);

        // 按官方流程：收到 onPrepareCreateOnlineCopy 之后才上报加载进度（notify）。
        for (final p in players) {
          await p.room!.loading(room.roomId);
        }
        for (final p in players) {
          p.room!.startPing(room.roomId);
        }

        // 等每个账号拿到自己的 onCreateOnlineCopy 实例信息。
        phase = '第 $round/${cfg.runs} 局：等待战斗服实例';
        final infos = <String, OnlineCopyInfo>{};
        final got = await Future.wait(waiters);
        for (var i = 0; i < players.length; i++) {
          final info = got[i];
          if (info == null) {
            throw const RoomException('onCreateOnlineCopy', '等待实例超时');
          }
          infos[players[i].account.id] = info;
        }

        // 每个账号连战斗服 → enter → loadComplete → 等 onAllLoadComplete → ready 键。
        // （官方 `SocketTeamProxy.onConnet` → `BattleMapBase.sendToServerReady`
        //   → `onAllLoadComplete` → `qcSendKey{keyCode:84}`）
        phase = '第 $round/${cfg.runs} 局：进入战斗服';
        final framesPerPush = <String, int>{};
        for (final p in players) {
          final info = infos[p.account.id]!;
          final battle = await BattleLink.connect(info: info, log: log);
          p.battle = battle;
          framesPerPush[p.account.id] =
              await battle.enter(info: info, uid: p.uid);
        }
        for (final p in players) {
          await p.battle!.loadComplete();
        }
        final loaded = await Future.wait(<Future<bool>>[
          for (final p in players) p.battle!.waitAllLoadComplete(),
        ]);
        if (loaded.any((ok) => !ok)) {
          log.warn('multiplayer', '没有等到全员加载完成（继续尝试开局）');
        }
        for (final p in players) {
          final seat = infos[p.account.id]!.seatIndexOf(p.uid) ?? 0;
          p.battle!.ready(seatIndex: seat);
        }

        phase = '第 $round/${cfg.runs} 局：战斗中';
        final half = cfg.secondsPerRun <= 2 ? 1 : cfg.secondsPerRun ~/ 2;
        // 先等第一帧（战斗真正开打），最多用掉设定时长的一半。
        final firstFrame = await Future.wait(<Future<bool>>[
          for (final p in players)
            p.battle!.waitFirstFrame(timeout: Duration(seconds: half)),
        ]);
        if (firstFrame.any((ok) => !ok)) {
          log.warn('multiplayer', '有账号没等到战斗帧（可能未开打，仍按 ≥1 帧结算）');
        }
        // 再打满剩下的一半（合计 ≈ secondsPerRun）。
        await _delay(Duration(seconds: half));

        // 结算：每个账号各发一份（主服 finish + 战斗服 battleExit）。
        phase = '第 $round/${cfg.runs} 局：结算';
        for (final p in players) {
          if (cfg.claimReward) {
            gained.addAll(await _claimTreasure(p));
          }
          // 官方 `ServerRand = dungeonInfo.rnd`、`MyRand = dungeonInfo.clientRnd`
          // （`CommandModelManager.as:572-573`）；两者都是服务端下发的，缺一个就结算不了。
          final info = infos[p.account.id]!;
          final serverRnd = info.rnd;
          final clientRnd = info.clientRnd;
          if (serverRnd == null || clientRnd == null) {
            throw const RoomException('onCreateOnlineCopy', '推送里没有 dungeonInfo 随机数');
          }
          final finished = await p.gate.request(
            ManhuangMode.finishCopyRoute,
            cfg.claimReward
                ? ManhuangMode.finishWinBody(serverRnd, clientRnd)
                : ManhuangMode.finishExitBody(serverRnd, clientRnd),
          );
          _requireOk(ManhuangMode.finishCopyRoute, finished);
          if (cfg.claimReward) _addGains(gained, finished);

          final report = BattleReport.fromInstance(
            battleResult: cfg.claimReward ? 5 : 1,
            info: info,
            selfUid: p.uid,
            frameNum: battleExitFrameNum(
              frames: p.battle!.frameCount,
              framesPerPush: framesPerPush[p.account.id] ?? 1,
            ),
          );
          await p.battle!.exit(report);
        }
        done++;
      } on Object catch (e) {
        failure = '$e';
        log.error('multiplayer', '第 $round 局失败：$e');
        break;
      } finally {
        for (final p in players) {
          p.room?.stopPing();
          final roomId = room?.roomId ?? '';
          if (roomId.isNotEmpty) {
            try {
              await p.room?.exit(roomId);
            } on Object {
              /* 收尾失败不挡流程 */
            }
          }
          try {
            await p.battle?.close();
          } on Object {
            /* 已断开 */
          }
          await p.room?.close();
          p.room = null;
          p.battle = null;
        }
      }
    }
    return MultiplayerRunResult(
      ok: players.length >= 2 && done > 0,
      message: done == 0 && failure != null
          ? '执行失败：$failure'
          : _resultMessage(cfg, done, gained, players: players.length),
      runs: done,
      gained: gained,
    );
  }

  /// 结果文案（带“拿到了什么”，日志规则见 `docs/STYLE.md §9`）。
  String _resultMessage(
    MultiplayerConfig cfg,
    int done,
    Map<String, int> gained, {
    int? players,
  }) {
    if (done == 0) return '已停止';
    final gains = formatGains(gained, itemName: _itemName);
    final head = '${cfg.mode.label} · '
        '${players == null ? '单人' : '$players 人'} · '
        '${cfg.claimReward ? '已领奖' : '只打不领'} · $done/${cfg.runs} 局';
    return gains == null ? head : '$head · 获得 $gains';
  }

  /// 道具名（`Prop` 表；查不到返回 null，让 `formatGains` 退回原 id）。
  String? _itemName(String id) {
    final table = gameInfo?.table('Prop');
    if (table is! Map) return null;
    final row = table[id] ?? table[int.tryParse(id)];
    if (row is! Map) return null;
    final name = row['name'];
    return name == null || '$name'.isEmpty ? null : '$name';
  }

  /// 等某个账号的 `onCreateOnlineCopy`（按 `copyType == dungeonId` 过滤，同参考实现）。
  Future<OnlineCopyInfo?> _waitOnlineCopy(_Participant p, int dungeonId) async {
    final room = p.room;
    if (room == null) return null;
    final completer = Completer<OnlineCopyInfo?>();
    late StreamSubscription<RoomEvent> sub;
    sub = room.events.listen((e) {
      if (e.route != 'onCreateOnlineCopy' || completer.isCompleted) return;
      final info = OnlineCopyInfo.from(e.body, fallbackCg: 'cg1');
      if (info == null) return;
      if (info.copyType != 0 && info.copyType != dungeonId) return;
      completer.complete(info);
    });
    final timer = Timer(const Duration(seconds: 12), () {
      if (!completer.isCompleted) completer.complete(null);
    });
    try {
      return await completer.future;
    } finally {
      timer.cancel();
      await sub.cancel();
    }
  }

  // ------------------------------------------------------------ 工具

  int? _minPowerOf(int dungeonId) => levelMinPower(dungeonId);

  Future<void> _delay(Duration d) async {
    if (sleep != null) return sleep!(d);
    await Future<void>.delayed(d);
  }

  void _requireOk(String route, Object? resp) {
    final map = resp is Map ? Map<String, Object?>.from(resp) : null;
    if (map == null) throw RoomException(route, '回包不是对象');
    final code = _int(map['code']);
    if (code != null && code != 200) {
      throw RoomException(route, '${map['error'] ?? map['msg'] ?? 'code $code'}');
    }
  }

  void _addGains(Map<String, int> into, Object? resp) {
    for (final kv in _gainsOf(resp).entries) {
      into[kv.key] = (into[kv.key] ?? 0) + kv.value;
    }
  }
}

int? _int(Object? v) {
  if (v is num) return v.toInt();
  if (v is String) return int.tryParse(v);
  return null;
}

int? _codeOf(Object? resp) {
  if (resp is! Map) return null;
  return _int(resp['code']);
}

String _msgOf(Object? resp) {
  if (resp is! Map) return '$resp';
  return '${resp['error'] ?? resp['msg'] ?? resp['code']}';
}

/// 回包 `give` 的聚合（复用任务层同一套解析）。
Map<String, int> _gainsOf(Object? resp) => gainsOfResponseEntries(resp);

/// 回包是否带**消费**（`consume`）—— 有真值就说明服务端要扣东西
/// （点券 / 道具），本项目禁止，调用方据此立刻停手。
bool _hasConsume(Object? resp) {
  if (resp is! Map) return false;
  final c = resp['consume'];
  if (c == null || c == false) return false;
  if (c is Map) return c.isNotEmpty;
  if (c is List) return c.isNotEmpty;
  if (c is String) return c.isNotEmpty && c != '0' && c != 'false';
  return true;
}
