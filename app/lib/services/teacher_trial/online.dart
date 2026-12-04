import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../core/logger.dart';
import '../../data/repos.dart';
import '../../domain/account.dart';
import '../../domain/multiplayer.dart';
import '../../domain/teacher_trial.dart';
import '../../engine/gate.dart';
import '../../game/session.dart';
import '../../gameinfo/service.dart';
import '../account_service.dart';
import '../run_service.dart';
import '../save_state.dart';
import '../session_registry.dart';
import 'protocol.dart';
import 'runner.dart';

class _TrialParticipant {
  const _TrialParticipant(
    this.target,
    this.account,
    this.session,
    this.save,
    this.gate,
  );
  final TeacherTrialTarget target;
  final Account account;
  final GameSession session;
  final SaveState save;
  final RequestGate gate;
}

class TeacherTrialService extends ChangeNotifier {
  TeacherTrialService({
    required this.repos,
    required this.registry,
    required this.accounts,
    required this.runs,
    required this.log,
    this.gameInfo,
    this.busyElsewhere,
    this.persist,
    this.sleep,
  });
  final JsonRepos repos;
  final SessionRegistry registry;
  final AccountService accounts;
  final RunService runs;
  final Logger log;
  final GameInfoService? gameInfo;
  final bool Function()? busyElsewhere;
  final Future<void> Function(Map<String, Object?>)? persist;
  final Future<void> Function(Duration)? sleep;
  bool _busy = false;
  bool _running = false;
  bool _stop = false;
  bool _disposed = false;
  bool get busy => _busy;
  bool get running => _running;
  bool get stopping => _stop;
  String phase = '';
  String message = '';
  TeacherTrialPreview? preview;
  TeacherTrialResult? lastResult;
  TeacherTrialConfig? _previewConfig;
  TeacherTrialStatus? _unconfirmedBefore;
  TeacherTrialConfig? _unconfirmedConfig;
  List<_TrialParticipant> _participants = [];

  /// 启动时恢复本地未确认标记；只用于阻止重发，不将记录当作服务器事实。
  void restoreRecord(Object? raw) {
    if (raw is! Map ||
        !const {
          'battle_pending',
          'reward_pending',
          'unconfirmed',
        }.contains(raw['stage']))
      return;
    final before = raw['before'];
    if (before is! Map) return;
    final uid = trialInt(before['uid']);
    final used = trialInt(before['used']);
    final money = trialInt(before['money']);
    final teacherSlot = trialInt(raw['teacherSlot']);
    final studentSlot = trialInt(raw['studentSlot']);
    if (uid == null ||
        used == null ||
        money == null ||
        teacherSlot == null ||
        studentSlot == null)
      return;
    final reward = raw['reward'] == 'student'
        ? TeacherTrialReward.student
        : TeacherTrialReward.teacher;
    _unconfirmedBefore = TeacherTrialStatus(
      uid: uid,
      name: '',
      used: used,
      money: money,
      reward: reward,
    );
    _unconfirmedConfig = TeacherTrialConfig(
      teacher: TeacherTrialTarget(
        '${raw['teacherAccount'] ?? ''}',
        teacherSlot,
      ),
      student: TeacherTrialTarget(
        '${raw['studentAccount'] ?? ''}',
        studentSlot,
      ),
      reward: reward,
    );
    message = '有上次未确认试炼，请选择原双方存档查询核对';
  }

  bool get _blocked => runs.running || (busyElsewhere?.call() ?? false);
  void _changed() {
    if (!_disposed) notifyListeners();
  }

  void _note(String value) {
    phase = value;
    log.info('teacher-trial', value);
    _changed();
  }

  void invalidate() {
    if (_busy) return;
    preview = null;
    _previewConfig = null;
    message = '';
    _changed();
  }

  bool canRun(TeacherTrialConfig cfg) =>
      !_busy &&
      !_blocked &&
      _unconfirmedBefore == null &&
      preview != null &&
      _matches(cfg) &&
      _identity() == preview!.identity &&
      preview!.owner.remaining > 0;

  bool _matches(TeacherTrialConfig cfg) {
    final prior = _previewConfig;
    return prior != null &&
        cfg.teacher == prior.teacher &&
        cfg.student == prior.student &&
        cfg.reward == prior.reward;
  }

  Object? _identity() {
    if (_participants.length != 2) return null;
    for (final p in _participants) {
      if (!identical(registry.online(p.account.id), p.session) ||
          registry.enteredSlot(p.account.id) != p.target.slot)
        return null;
    }
    return (
      _participants[0].session,
      _participants[0].target.slot,
      _participants[1].session,
      _participants[1].target.slot,
    );
  }

  Future<bool> query(TeacherTrialConfig cfg) async {
    if (_busy || _blocked) {
      message = '已有任务正在运行';
      _changed();
      return false;
    }
    _busy = true;
    preview = null;
    _previewConfig = null;
    _changed();
    try {
      final error = cfg.validate();
      if (error != null) throw StateError(error);
      _participants = await _prepare(cfg);
      preview = await _read(cfg, refresh: true);
      _previewConfig = cfg;
      final pending = _unconfirmedBefore;
      if (pending != null) {
        final current = preview!.owner;
        final pendingConfig = _unconfirmedConfig;
        if (pendingConfig != null &&
            pendingConfig.teacher == cfg.teacher &&
            pendingConfig.student == cfg.student &&
            pendingConfig.reward == cfg.reward &&
            current.uid == pending.uid &&
            current.reward == pending.reward &&
            current.used == pending.used + 1 &&
            current.money > pending.money) {
          _unconfirmedBefore = null;
          _unconfirmedConfig = null;
          await _record(cfg, 'reconciled');
        } else {
          message = '上次试炼结果仍未确认，请核实次数与券余额后再查询';
          return true;
        }
      }
      message = preview!.owner.remaining == 0 ? '本周次数已用尽' : '查询成功，请确认双方资料后开始';
      return true;
    } on Object catch (e) {
      message = '查询失败：$e';
      log.warn('teacher-trial', message);
      return false;
    } finally {
      _busy = false;
      phase = '';
      _changed();
    }
  }

  Future<List<_TrialParticipant>> _prepare(TeacherTrialConfig cfg) async {
    final selected = <Account>[];
    for (final target in [cfg.teacher, cfg.student]) {
      final matches = repos
          .accounts()
          .where((a) => a.id == target.accountId)
          .toList();
      if (matches.length != 1) throw StateError('所选账号不存在');
      final account = matches.single;
      final slot = account.slotOrNull(target.slot);
      if (slot == null || slot.status != 1)
        throw StateError('${account.label} 所选存档状态不可用，请先探测存档');
      selected.add(account);
    }
    if (selected[0].uid != null && selected[0].uid == selected[1].uid) {
      throw StateError('师尊和徒弟须为两个不同登录账号');
    }
    final participants = <_TrialParticipant>[];
    final targets = [cfg.teacher, cfg.student];
    for (var index = 0; index < targets.length; index++) {
      final account = selected[index];
      _note('准备 ${account.label} 档${targets[index].slot}');
      final session =
          registry.online(account.id) ?? await registry.login(account);
      final save = registry.saveState(account.id);
      await accounts.enterSlot(
        account,
        targets[index].slot,
        session: session,
        save: save,
        tables: gameInfo?.table,
      );
      participants.add(
        _TrialParticipant(
          targets[index],
          account,
          session,
          save,
          runs.probeGate(account: account, session: session, save: save),
        ),
      );
    }
    if (participants[0].session.uid == participants[1].session.uid)
      throw StateError('实际登录账号相同');
    return participants;
  }

  Future<void> _refresh(_TrialParticipant p) async {
    if (_identity() == null) throw StateError('登录连接或存档已变化');
    // 明确刷新当前整档，不能调用 enterSlot 的同档快速返回分支。
    final reply = await p.session.entry(index: p.target.slot);
    p.save.enter(p.target.slot, reply, authBody: p.session.authBody);
    if (_identity() == null) throw StateError('读取期间登录连接或存档已变化');
  }

  Future<TeacherTrialPreview> _read(
    TeacherTrialConfig cfg, {
    bool refresh = true,
  }) async {
    final identity = _identity();
    if (identity == null) throw StateError('请重新查询双方存档');
    if (refresh) {
      for (final p in _participants) {
        await _refresh(p);
      }
    }
    final teacher = TeacherTrialStatus.from(
      _participants[0].save.info,
      TeacherTrialReward.teacher,
    );
    final student = TeacherTrialStatus.from(
      _participants[1].save.info,
      TeacherTrialReward.student,
    );
    final relation = checkedTrialReply(
      await _participants[1].gate.request(
        'scene.apprenticeshipHandler.getApprenticeshipData',
        const {},
      ),
      '查询师徒关系',
    );
    if (teacherUidOf(relation) != _participants[0].session.uid)
      throw StateError('所选存档没有对应师徒关系');
    if (_identity() != identity) throw StateError('查询期间登录连接或存档已变化');
    return TeacherTrialPreview(
      teacher: teacher,
      student: student,
      owner: cfg.reward == TeacherTrialReward.teacher ? teacher : student,
      identity: identity,
    );
  }

  Future<void> _record(
    TeacherTrialConfig cfg,
    String stage, {
    TeacherTrialResult? result,
  }) async {
    await persist?.call({
      'stage': stage,
      'updatedAt': DateTime.now().toIso8601String(),
      'teacherAccount': cfg.teacher.accountId,
      'teacherSlot': cfg.teacher.slot,
      'studentAccount': cfg.student.accountId,
      'studentSlot': cfg.student.slot,
      'reward': cfg.reward.name,
      'requested': cfg.times,
      if (_unconfirmedBefore != null)
        'before': {
          'uid': _unconfirmedBefore!.uid,
          'used': _unconfirmedBefore!.used,
          'money': _unconfirmedBefore!.money,
          'reward': _unconfirmedBefore!.reward.name,
        },
      if (result != null)
        'result': {
          'ok': result.ok,
          'message': result.message,
          'attempted': result.attempted,
          'succeeded': result.succeeded,
          'unconfirmed': result.unconfirmed,
          'initialMoney': result.initialMoney,
          'finalMoney': result.finalMoney,
        },
    });
  }

  Future<TeacherTrialResult> run(TeacherTrialConfig cfg) async {
    if (!canRun(cfg))
      return const TeacherTrialResult(
        ok: false,
        message: '请先查询并确认双方资料，且确保没有其他任务运行',
      );
    final expected = preview!.identity;
    _busy = _running = true;
    _stop = false;
    _changed();
    try {
      final runner = TeacherTrialRunner(
        read: () => _read(cfg),
        fight: () async {
          final owner =
              _participants[cfg.reward == TeacherTrialReward.teacher ? 0 : 1];
          _unconfirmedBefore = TeacherTrialStatus.from(
            owner.save.info,
            cfg.reward,
          );
          _unconfirmedConfig = cfg;
          await _record(cfg, 'battle_pending');
          await _fight(cfg);
        },
        claim: () async {
          await _record(cfg, 'reward_pending');
          final owner =
              _participants[cfg.reward == TeacherTrialReward.teacher ? 0 : 1];
          final data = checkedTrialReply(
            await owner.gate.request(
              'scene.copyHandler.getMasterCopyRewardData',
              const {},
            ),
            '查询试炼奖励',
          );
          if (data['give'] is List) {
            checkedTrialReply(
              await owner.gate.request(
                'scene.copyHandler.getMasterCopyReward',
                const {},
              ),
              '领取试炼奖励',
            );
          }
        },
        sleep: _delay,
        shouldStop: () => _stop,
        note: _note,
      );
      final result = await runner.run(cfg, expectedIdentity: expected);
      lastResult = result;
      if (!result.unconfirmed) {
        _unconfirmedBefore = null;
        _unconfirmedConfig = null;
      }
      message = result.message;
      if (result.ok)
        log.info('teacher-trial', message);
      else
        log.warn('teacher-trial', message);
      await _record(
        cfg,
        result.unconfirmed ? 'unconfirmed' : 'finished',
        result: result,
      );
      return result;
    } on Object catch (e) {
      final result = TeacherTrialResult(
        ok: false,
        message: '试炼停止：$e',
        unconfirmed: true,
      );
      lastResult = result;
      message = result.message;
      log.warn('teacher-trial', message);
      return result;
    } finally {
      preview = null;
      _previewConfig = null;
      _busy = _running = false;
      phase = '';
      _changed();
    }
  }

  void stop() {
    if (!_running) return;
    _stop = true;
    _note('正在停止，当前局结束后停止');
  }

  Future<void> _delay(Duration duration) async {
    // 建房间隔按 1 秒切片，停止不必等待整个间隔；局内等待直接等待完成。
    var remaining = duration;
    while (remaining > Duration.zero && !_stop) {
      final slice = remaining > const Duration(seconds: 1)
          ? const Duration(seconds: 1)
          : remaining;
      await (sleep?.call(slice) ?? Future<void>.delayed(slice));
      remaining -= slice;
    }
  }

  Future<void> _fight(TeacherTrialConfig cfg) async {
    if (_identity() == null) throw StateError('账号或存档已变化');
    final teacher = _participants[0];
    final student = _participants[1];
    final inboxes = [
      for (final p in _participants) TrialInbox(p.session.pushes),
    ];
    final battles = <TrialBattle>[];
    String? roomId;
    var settlementSent = false;
    Timer? ping;
    try {
      final room = checkedTrialReply(
        await teacher.gate.request(
          'room.waitingRoomHandler.createWaitingRoom',
          {
            'dungeonId': teacherTrialDungeon,
            'type': 'master',
            'masterId': teacher.session.uid,
          },
        ),
        '创建师徒房间',
      );
      final nested = room['room'];
      final id = nested is Map ? nested['roomId'] : room['roomId'];
      if (id == null || '$id'.isEmpty) throw StateError('建房回包缺少房间号');
      roomId = '$id';
      final ownedRoom = roomId;
      var pinging = false;
      // 官方房间保活无独立推送调度源，沿用 RoomLink 的五秒心跳。
      ping = Timer.periodic(const Duration(seconds: 5), (_) async {
        if (pinging || _identity() == null) return;
        pinging = true;
        try {
          for (final p in _participants) {
            final sent = DateTime.now().millisecondsSinceEpoch;
            await p.gate.request('room.waitingRoomHandler.ping', {
              'roomId': ownedRoom,
              'code': 200,
              'time': sent,
            });
            await p.gate.request(
              'room.waitingRoomHandler.broadcastMessagePingTime',
              {
                'roomId': ownedRoom,
                'uid': p.session.uid,
                'code': 200,
                'time': DateTime.now().millisecondsSinceEpoch - sent,
              },
            );
          }
        } on Object {
          log.debug('teacher-trial', '师徒房间心跳未确认');
        } finally {
          pinging = false;
        }
      });
      checkedTrialReply(
        await student.gate.request('room.waitingRoomHandler.joinWaitingRoom', {
          'roomId': roomId,
          'masterId': teacher.session.uid,
        }),
        '徒弟加入房间',
      );
      for (final p in _participants) {
        checkedTrialReply(
          await p.gate.request('room.waitingRoomHandler.changePlayerStatus', {
            'roomId': roomId,
            'status': 1,
            'masterId': teacher.session.uid,
          }),
          '准备试炼',
        );
      }
      await (sleep?.call(const Duration(seconds: 2)) ??
          Future<void>.delayed(const Duration(seconds: 2)));
      checkedTrialReply(
        await teacher.gate.request(
          'room.waitingRoomHandler.prepareCreateOnlineCopy',
          {'roomId': roomId},
        ),
        '开启试炼',
      );
      for (final inbox in inboxes) {
        await inbox.take('onPrepareCreateOnlineCopy');
      }
      for (final percent in [5, 50, 100]) {
        for (final p in _participants) {
          p.session.conn.notify('room.waitingRoomHandler.loadingProgress', {
            'roomId': roomId,
            'percent': percent,
            'version': 1,
          });
        }
      }
      final infos = <OnlineCopyInfo>[];
      for (final inbox in inboxes) {
        final info = OnlineCopyInfo.from(
          await inbox.take('onCreateOnlineCopy'),
        );
        if (info == null) throw StateError('试炼实例资料不完整');
        infos.add(info);
      }
      validateTrialInstances(
        infos[0],
        infos[1],
        teacher.session.uid,
        student.session.uid,
      );
      for (var i = 0; i < infos.length; i++) {
        final battle = await TrialBattle.connect(infos[i], log);
        battles.add(battle);
        await battle.enter(infos[i], _participants[i].session.uid);
      }
      for (final battle in battles) {
        await battle.loadComplete();
      }
      for (final battle in battles) {
        await battle.inbox.take('onAllLoadComplete');
      }
      for (var i = 0; i < battles.length; i++) {
        battles[i].ready(infos[i].seatIndexOf(_participants[i].session.uid)!);
      }
      for (final battle in battles) {
        await battle.inbox.take('onSendFrame');
      }
      await (sleep?.call(const Duration(seconds: 2)) ??
          Future<void>.delayed(const Duration(seconds: 2)));
      if (_identity() == null) throw StateError('战斗期间账号或存档已变化');
      // 保持 Python 既有奖励分支；两端提交都各一次，任一不确定即终止整批。
      for (final index
          in cfg.reward == TeacherTrialReward.student ? [0, 1] : [0]) {
        settlementSent = true;
        await battles[index].exit(
          infos[index],
          _participants[index].session.uid,
        );
      }
      await (sleep?.call(const Duration(seconds: 1)) ??
          Future<void>.delayed(const Duration(seconds: 1)));
    } finally {
      ping?.cancel();
      for (final battle in battles) {
        await battle.close();
      }
      if (roomId != null && !settlementSent && _identity() != null) {
        try {
          await teacher.gate.request(
            'room.waitingRoomHandler.exitWaitingRoom',
            {'roomId': roomId},
          );
        } on Object {
          log.debug('teacher-trial', '师徒试炼退房未确认');
        }
      }
      for (final inbox in inboxes) {
        await inbox.close();
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _stop = true;
    super.dispose();
  }
}
