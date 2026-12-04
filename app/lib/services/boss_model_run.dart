import 'dart:async';

import '../domain/boss_panel.dart';
import '../domain/boss_skill_model.dart';
import 'toolbox_session.dart';

Map _m(Object? value) => value is Map ? value : const {};
double _n(Object? value) => double.tryParse('$value') ?? 0;

class BossModelRun {
  BossModelRun(this.ctx);
  final ToolboxSessionContext ctx;
  Map _table(String name) {
    final value = ctx.task.tables?.call(name);
    if (value is! Map || value.isEmpty) throw StateError('$name 配置未就绪');
    return value;
  }

  Future<Map> _request(String route, Map body) async {
    ctx.checkActor();
    final response = await ctx.task.request(route, body);
    if (response is! Map ||
        response['code'] != 200 ||
        response['error'] != null && response['error'] != '')
      throw StateError('$route 失败或结果未确认');
    ctx.checkActor();
    return response;
  }

  Map unionStatus() {
    ctx.checkActor();
    final info = _m(ctx.save.info), league = _m(_m(ctx.save.info)['league']);
    if (league['leagueId'] == null) throw StateError('未加入联盟');
    return {'league': league, 'everyDaySetting': info['everyDaySetting']};
  }

  Future<Map> worldRooms(int bossId) => _request(
    'scene.worldBossHandler.getWorldBossRoomList',
    {'bossId': bossId, 'type': 0},
  );
  Future<Map> runWorld({
    required int bossId,
    required String roomId,
    int maxSeconds = 1800,
  }) async {
    final info = _m(ctx.save.info);
    if (_n(_m(info['worldBoss'])['count']) <= 0)
      throw StateError('世界BOSS次数不足或未就绪');
    final list = await worldRooms(bossId);
    final rooms = list['rooms'];
    if (rooms is! List) throw StateError('房间资料未就绪');
    final found = rooms
        .whereType<Map>()
        .where((r) => '${r['roomId']}' == roomId && _n(_m(r['boss'])['hp']) > 0)
        .toList();
    if (found.length != 1) throw StateError('所选房间已变化');
    final model = _model(info, _m(_table('Monster')['$bossId']), 'worldBossCD');
    final joined = await _request('scene.worldBossHandler.joinWorldBossCopy', {
      'bossId': bossId,
      'roomId': roomId,
      'type': 0,
    });
    if ('${joined['roomId']}' != roomId) throw StateError('入房身份不匹配');
    return _battle(
      model,
      world: true,
      bossId: bossId,
      roomId: roomId,
      maxSeconds: maxSeconds,
      joined: joined,
    );
  }

  Future<Map> runUnion({int maxSeconds = 1800}) async {
    unionStatus();
    // 提前验证完整角色面板和关键配置，避免进房后才发现无法建模。
    final info = _m(ctx.save.info);
    buildBossPanel(info, _table);
    _table('Skill');
    _table('EXP');
    final joined = await _request('league.leagueHandler.challengeBoss', {
      'pNum': 0,
    });
    final level = _n(joined['dungeonId']).toInt() - 800100;
    if (level < 1 || level > 14) throw StateError('联盟BOSS关卡不匹配');
    final monsterId = 902001 + level * 100;
    final boss = {
      ..._m(_table('Monster')['$monsterId']),
      ..._m(joined['Boss'] ?? joined['boss']),
    };
    final model = _model(info, boss, 'cd');
    return _battle(model, world: false, maxSeconds: maxSeconds, joined: joined);
  }

  BossSkillModel _model(Map info, Map boss, String cd) {
    final panel = buildBossPanel(info, _table);
    final player = _m(info[panel['_pk']]);
    final keyboard = _m(
      _m(
        info['clientStore'],
      )['${info['_id']}-setKeyboard-${panel['_pk'] == 'p2' ? 1 : 0}'],
    );
    final bar = <int>[
      for (var i = 1; i <= 5; i++)
        if (_n(keyboard['skill$i']) > 0) _n(keyboard['skill$i']).toInt(),
    ];
    return BossSkillModel(
      panel: panel,
      player: player,
      boss: boss,
      skillTable: _table('Skill'),
      expTable: _table('EXP'),
      bar: bar,
      cdField: cd,
    );
  }

  Future<Map> _battle(
    BossSkillModel model, {
    required bool world,
    int bossId = 0,
    String roomId = '',
    required int maxSeconds,
    required Map joined,
  }) async {
    if (maxSeconds < 1 || maxSeconds > 7200)
      throw ArgumentError('运行时长须为1至7200秒');
    Map? finished;
    var serverHit = 0.0;
    double? hp;
    var kicked = false;
    final sub = ctx.session.pushes.listen((event) {
      var body = _m(event.body);
      final route = '${body['type'] ?? event.route ?? ''}';
      body = _m(body['message'] ?? body);
      if (route == (world ? 'onWorldBossSelfHit' : 'onBossCopySelfHit'))
        serverHit = _n(body['hit']);
      if (route == (world ? 'onWorldBossHpChange' : 'onLeagueBossHpChange'))
        hp = _n(body['hp']);
      if (route == (world ? 'onFinishWorldBossCopy' : 'onFinishLeagueBossCopy'))
        finished = body;
      if (route == 'kicked') kicked = true;
    });
    final clock = Stopwatch()..start();
    var pending = 0;
    var nextReport = 2.0;
    var aliveUntil = model.aliveSeconds;
    var reviveAt = 0.0;
    var localOrigin = 0.0;
    Future<void> report() async {
      if (pending <= 0) return;
      await _request(
        world
            ? 'scene.worldBossHandler.attack'
            : 'scene.leagueHandler.attackBossCopy',
        world
            ? {'roomId': roomId, 'hurt': pending, 'bossId': bossId}
            : {'hurt': pending},
      );
      pending = 0;
    }

    try {
      final startWait =
          (_n(joined['startTime']) - DateTime.now().millisecondsSinceEpoch) /
          1000;
      if (startWait > 0)
        await Future<void>.delayed(
          Duration(milliseconds: (startWait * 1000).round()),
        );
      while (clock.elapsed.inSeconds < maxSeconds &&
          finished == null &&
          !ctx.task.stopRequested) {
        ctx.checkActor();
        if (kicked) throw StateError('服务器断开连接');
        final now = clock.elapsedMicroseconds / 1e6;
        if (hp != null && hp! <= 0) {
          await Future<void>.delayed(const Duration(milliseconds: 200));
          continue;
        }
        if (now >= nextReport) {
          await report();
          nextReport = now + 2;
        }
        if (reviveAt > 0) {
          if (now < reviveAt) {
            await Future<void>.delayed(const Duration(milliseconds: 200));
            continue;
          }
          reviveAt = 0;
          localOrigin = now;
          model.reset();
          aliveUntil = now + model.aliveSeconds;
        }
        if (now >= aliveUntil) {
          await report();
          reviveAt = now + 30 + model.random.nextDouble() * 3;
          continue;
        }
        final skill = model.choose(now - localOrigin);
        if (skill != null) {
          final (damage, _) = model.cast(skill, now - localOrigin);
          pending += damage;
        }
        await Future<void>.delayed(const Duration(milliseconds: 150));
      }
      if (finished == null) throw StateError('本次已停止或等待结算超时；计伤$serverHit，结果未确认');
      return {
        'serverHit': serverHit,
        'finished': finished,
        'success': finished!['success'] == true,
      };
    } finally {
      await sub.cancel();
      if (ctx.bindingMatches())
        await _request(
          world
              ? 'scene.worldBossHandler.exitWorldBossCopy'
              : 'scene.leagueHandler.exitLeagueCopy',
          {},
        );
    }
  }
}
