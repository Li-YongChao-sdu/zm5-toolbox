part of 'tongtian_river.dart';

typedef _RobSnapshot = ({
  int remaining,
  int day,
  int level,
  num power,
  int ticket,
  int yuanbao,
  Map<String, int> items,
});

class RiverRobJournal {
  RiverRobJournal(this.path);
  final String path;
  Future<Map?> read() async {
    final file = File(path);
    if (!await file.exists()) return null;
    final raw = jsonDecode(await file.readAsString());
    if (raw is! Map) throw StateError('抢船核对记录损坏，请先核查');
    return raw.isEmpty ? null : raw;
  }

  Future<void> write(Map? value) async {
    final file = File(path);
    await file.parent.create(recursive: true);
    final temporary = File('$path.tmp');
    await temporary.writeAsString(jsonEncode(value ?? {}), flush: true);
    await temporary.rename(path);
  }
}

class _RobRejected implements Exception {
  _RobRejected(this.message);
  final String message;
  bool get busy =>
      message.contains('战斗') ||
      message.contains('交战') ||
      message.toLowerCase().contains('busy');
  bool get closed =>
      message.contains('暂未开放') ||
      message.contains('未开启') ||
      message.contains('未开放');
  @override
  String toString() => message;
}

extension RiverAutomaticRob on TongtianRiver {
  Future<Map> _robRequest(String route, [Map body = const {}]) async {
    active.checkActor();
    final raw = await active.task.requestEssential(
      route.contains('.') ? route : '$_prefix$route',
      body,
    );
    active.checkActor();
    if (raw is! Map ||
        _integer(raw['code']) != 200 ||
        (raw['error'] != null && raw['error'] != '')) {
      throw StateError('抢船操作未确认，停止且不自动重发');
    }
    final consume = raw['consume'];
    if (consume != null && (consume is! List || consume.isNotEmpty)) {
      throw StateError('抢船出现非预期消耗，停止');
    }
    return raw;
  }

  Future<_RobSnapshot> _robSnapshot() async {
    if (refreshInfo == null) throw StateError('抢船进度核对未装配');
    active.checkActor();
    await refreshInfo!();
    active.checkActor();
    final level = _integer(_object(_save['p1'])?['level']);
    final power = num.tryParse('${_object(_save['p1'])?['fightPower']}');
    final day = _integer(_daily['resetTime']);
    final remaining = _remaining('tongtianRiverRobNum', 4);
    final entries = bagEntries(_save);
    if (level == null ||
        level < 40 ||
        power == null ||
        !power.isFinite ||
        power <= 0 ||
        day == null ||
        day <= 0 ||
        entries == null)
      throw StateError('抢船等级、战力、当天次数或背包未就绪');
    final user = _object(
      (await _robRequest('connector.roleHandler.getUserInfo'))['user'],
    );
    final ticket = _integer(user?['ticket']);
    final yuanbao = _integer(user?['yuanbao']);
    if (ticket == null || ticket < 0 || yuanbao == null || yuanbao < 0)
      throw StateError('点券或元宝余额未就绪');
    final items = <String, int>{};
    for (final entry in entries) {
      final count = _integer(entry['count']);
      if (count == null || count < 0) throw StateError('背包数量未就绪');
      final id = '${entry['id']}';
      items[id] = (items[id] ?? 0) + count;
    }
    return (
      remaining: remaining,
      day: day,
      level: level,
      power: power,
      ticket: ticket,
      yuanbao: yuanbao,
      items: items,
    );
  }

  void _compareRob(_RobSnapshot before, _RobSnapshot after, int remaining) {
    if (before.day != after.day ||
        before.level != after.level ||
        before.power != after.power ||
        before.ticket != after.ticket ||
        before.yuanbao != after.yuanbao ||
        after.remaining != remaining) {
      throw StateError('抢船次数、余额、角色或日期已变化，停止');
    }
  }

  Future<void> _checkRobPending(_RobSnapshot current) async {
    final pending = await readPending?.call();
    if (pending == null) return;
    if (pending['phase'] != 'unsafe' &&
        pending['uid'] == active.session.uid &&
        _integer(pending['day']) == current.day &&
        _integer(pending['remaining']) == current.remaining + 1 &&
        _integer(pending['ticket']) == current.ticket &&
        _integer(pending['yuanbao']) == current.yuanbao &&
        current.items.entries.any(
          (e) => e.value > (_integer(_object(pending['items'])?[e.key]) ?? 0),
        )) {
      await writePending?.call(null);
      active.task.log.info('toolbox', '上次抢船已核对：扣除1次且奖励到账');
      return;
    }
    throw StateError('存在未确认抢船结果，请先在游戏内核对后重新查询；不会重复提交');
  }

  Future<void> _robWait(int milliseconds, {bool finishCurrent = false}) async {
    final until = clock() + milliseconds;
    while (clock() < until) {
      active.checkActor();
      if (!finishCurrent && active.task.stopRequested) return;
      final left = until - clock();
      await this.sleep(Duration(milliseconds: left < 200 ? left : 200));
    }
  }

  /// 手动与自动的唯一本局结算实现。未知结果保留待核对记录。
  Future<String> _fightRob(
    RiverTarget target, {
    required int waitSeconds,
    required int before,
    _RobSnapshot? guard,
    RiverVoyage? voyage,
  }) async {
    active.checkActor();
    if (active.task.stopRequested) throw StateError('已停止');
    final record = guard == null
        ? null
        : <String, Object?>{
            'phase': 'begin_pending',
            'uid': active.session.uid,
            'day': guard.day,
            'remaining': guard.remaining,
            'ticket': guard.ticket,
            'yuanbao': guard.yuanbao,
            'items': guard.items,
            'target': target.id,
            'start': target.start,
          };
    if (guard != null) {
      if (writePending == null || readPending == null)
        throw StateError('抢船未确认记录未装配');
      await writePending!(record);
    }
    active.checkActor();
    if (active.task.stopRequested) {
      if (record != null) await writePending!(null);
      throw StateError('已停止');
    }
    final begun = await active.task.requestEssential('${_prefix}beginAttack', {
      'targetId': target.id,
    });
    active.checkActor();
    if (begun is Map &&
        (begun['consume'] == null ||
            begun['consume'] is List && (begun['consume'] as List).isEmpty) &&
        _integer(begun['code']) != 200 &&
        begun['error'] is String &&
        (begun['error'] as String).isNotEmpty &&
        begun['escortData'] == null) {
      if (record != null) await writePending!(null);
      throw _RobRejected(begun['error'] as String);
    }
    final escort = begun is Map ? _object(begun['escortData']) : null;
    if (begun is! Map ||
        _integer(begun['code']) != 200 ||
        (begun['error'] != null && begun['error'] != '') ||
        escort == null ||
        '${escort['uid']}' != target.id) {
      throw StateError('抢船入场未确认，请在游戏内核对，停止且不重发');
    }
    if (begun['consume'] != null &&
        (begun['consume'] is! List || (begun['consume'] as List).isNotEmpty)) {
      if (record != null) await writePending!({...record, 'phase': 'unsafe'});
      throw StateError('入场出现非预期消耗，停止');
    }
    if (guard != null) {
      final actual = RiverVoyage.from(escort);
      if (actual == null ||
          actual.start != target.start ||
          actual.level != target.level ||
          actual.tier != target.tier ||
          (voyage != null &&
              (actual.goodId != voyage.goodId ||
                  actual.end != voyage.end ||
                  actual.power != voyage.power))) {
        throw StateError('入场船只航次或资料已变化，未提交胜利结算');
      }
    }
    await _robWait(waitSeconds * 1000, finishCurrent: true);
    active.checkActor();
    if (record != null)
      await writePending!({...record, 'phase': 'settlement_pending'});
    final ended = await active.task.requestEssential('${_prefix}endAttack', {
      'targetId': target.id,
      'win': 1,
    });
    active.checkActor();
    if (ended is! Map ||
        _integer(ended['code']) != 200 ||
        (ended['error'] != null && ended['error'] != '') ||
        ended['give'] is! List ||
        (ended['consume'] != null &&
            (ended['consume'] is! List ||
                (ended['consume'] as List).isNotEmpty))) {
      if (record != null &&
          ended is Map &&
          ended['consume'] is List &&
          (ended['consume'] as List).isNotEmpty) {
        await writePending!({...record, 'phase': 'unsafe'});
      }
      throw StateError('抢船结算未确认，停止且不自动重发');
    }
    final after = guard == null ? null : await _robSnapshot();
    final remaining = after?.remaining ?? _remaining('tongtianRiverRobNum', 4);
    if (remaining != before - 1) throw StateError('抢船次数变化未通过核查，请重新进入存档核对');
    if (guard != null && after != null) {
      _compareRob(guard, after, guard.remaining - 1);
      if (!after.items.entries.any(
        (e) => e.value > (guard.items[e.key] ?? 0),
      )) {
        throw StateError('抢船奖励未到账，停止且不重复结算');
      }
      await writePending!(null);
    }
    final gain = gainsOfResponse(ended, itemName: active.task.itemName);
    return '抢船结算成功 · 剩余 $remaining 次${gain == null ? '' : ' · $gain'}';
  }

  Future<String> autoRob(RiverRobOptions options) async {
    options.validate();
    if (readPending == null || writePending == null)
      throw StateError('自动抢船记录未装配');
    final origin = await _robSnapshot();
    await _checkRobPending(origin);
    if (origin.remaining == 0) return '今日抢船次数已用尽';
    final rates = options.fullRewardOnly
        ? riverRewardRates(active.task.tables?.call('TongtianRiver'))
        : <int, num>{};
    final cargo = riverCargoGoods(
      active.task.tables?.call('TongtianRiverEscortTarget'),
      options.cargo,
    );
    final pool = RiverCandidatePool();
    final deadline = clock() + options.maxWaitSeconds * 1000;
    var nextList = 0;
    var offset = 0;
    var anchored = false;
    var done = 0;
    while (clock() < deadline &&
        done < options.maxBattles &&
        done < origin.remaining) {
      active.checkActor();
      if (active.task.stopRequested) break;
      final local = clock();
      // 刚成功后的海舰优先核对、连抢，不先请求另一批名单。
      final releaseSoon = pool.voyages.values.any(
        (v) => v.readyAt > local + offset && v.readyAt - local - offset <= 1000,
      );
      if (!anchored ||
          local >= nextList &&
              !releaseSoon &&
              !pool.voyages.values.any((v) => v.chain)) {
        final list = await _robRequest('getEscortList');
        final server = _integer(list['serverTime']);
        if (server == null || server <= 0 || list['list'] is! List)
          throw StateError('船单或服务器时间未就绪');
        offset = server - clock();
        anchored = true;
        nextList = clock() + 10000;
        final incoming = <RiverVoyage>[];
        for (final raw in list['list'] as List) {
          final ship = RiverVoyage.from(raw);
          if (ship != null &&
              riverVoyageAllowed(
                ship,
                ownUid: active.session.uid,
                level: origin.level,
                power: origin.power,
                now: server,
                options: options,
                rates: rates,
                cargoGoods: cargo,
              ))
            incoming.add(ship);
        }
        pool.merge(incoming);
        active.task.log.info(
          'toolbox',
          '自动抢船候选${pool.voyages.length}艘，已完成$done次',
        );
      }
      final currentServer = clock() + offset;
      for (final ship in pool.voyages.values.toList()) {
        if (!riverVoyageAllowed(
          ship,
          ownUid: active.session.uid,
          level: origin.level,
          power: origin.power,
          now: currentServer,
          options: options,
          rates: rates,
          cargoGoods: cargo,
        ))
          pool.remove(ship);
      }
      final ship = pool.select(currentServer);
      if (ship == null) {
        await _robWait(200);
        continue;
      }
      final current = await _robSnapshot();
      _compareRob(origin, current, origin.remaining - done);
      if (current.remaining == 0 ||
          active.task.stopRequested ||
          clock() >= deadline)
        break;
      final events = riverEvents(
        (await _robRequest('getRobEvent', {'targetId': ship.id}))['event'],
      );
      if (events == null) throw StateError('目标被抢记录未确认，停止自动抢船');
      ship.robbed = events.length;
      if (ship.robbed >= 2) {
        pool.remove(ship);
        continue;
      }
      if (clock() >= deadline || active.task.stopRequested) break;
      if (!riverVoyageAllowed(
        ship,
        ownUid: active.session.uid,
        level: origin.level,
        power: origin.power,
        now: clock() + offset,
        options: options,
        rates: rates,
        cargoGoods: cargo,
      )) {
        pool.remove(ship);
        continue;
      }
      try {
        final result = await _fightRob(
          (
            name: ship.name,
            tier: ship.tier,
            level: ship.level,
            id: ship.id,
            start: ship.start,
          ),
          waitSeconds: options.battleWaitSeconds,
          before: current.remaining,
          guard: current,
          voyage: ship,
        );
        active.task.log.info('toolbox', result);
        done++;
        ship.successes++;
        ship.robbed++;
        if (options.chainTwice &&
            ship.tier == 4 &&
            ship.successes < 2 &&
            ship.robbed < 2) {
          ship.chain = true;
          ship.nextAttempt = 0;
        } else {
          pool.remove(ship);
          nextList = 0;
        }
      } on _RobRejected catch (rejection) {
        if (rejection.closed) throw StateError('通天河当前未开放，停止');
        if (rejection.busy && ship.robbed == 0 && !ship.chain) {
          // 仅明确“交战中、未入场”的拒绝允许稍后再次选择；未知结果绝不重发。
          ship.nextAttempt = clock() + offset + 1000;
        } else {
          pool.remove(ship);
          nextList = 0;
        }
      }
    }
    return '自动抢船${active.task.stopRequested ? '已停止' : '结束'} · 已确认成功$done次';
  }
}
