import 'dart:convert';
import 'dart:io';

import '../domain/bag.dart';
import '../domain/gain_entries.dart';
import '../domain/seasonal_claims.dart';
import '../domain/server_code.dart';

int? _int(Object? raw) => int.tryParse('$raw');
Map _map(Object? raw) => raw is Map ? raw : const {};
List<int> _ids(Object? raw) =>
    '$raw'.split(';').map(_int).whereType<int>().where((n) => n > 0).toList();

class RelicNode {
  const RelicNode({
    required this.id,
    required this.name,
    required this.cost,
    required this.currency,
    required this.events,
    required this.unlocked,
    required this.limited,
    required this.rewardCount,
    required this.next,
    required this.rewards,
    required this.visited,
  });
  final int id, cost, currency, rewardCount;
  final String name;
  final List<int> events, next;
  final List<String> rewards;
  final bool unlocked, limited, visited;
  bool get ordinary => events.every((n) => n >= 5);
  String get status => limited
      ? '次数已用尽'
      : !unlocked
      ? '未解锁'
      : visited
      ? '已探索'
      : '已解锁';
}

List<RelicNode> relicNodes(Object? Function(String) table, Map progress) {
  final rows = _map(table('RelicTreasure'));
  if (rows.isEmpty) throw StateError('寻宝地图配置未就绪');
  final unlocked = <int>{};
  for (final entry in rows.entries) {
    final row = _map(entry.value), id = _int(row['id']);
    if (id == null) throw StateError('寻宝格子配置异常');
    if (_int(row['prevId']) == 0) unlocked.add(id);
    // RelicTreasureModule.as:146–157：已有进度的格子及其后继可选择。
    if (progress.containsKey('$id') || progress.containsKey(id)) {
      unlocked.add(id);
      unlocked.addAll(_ids(row['nextId']));
    }
  }
  final out = <RelicNode>[];
  for (final value in rows.values) {
    final row = _map(value),
        id = _int(row['id']),
        cost = _int(row['count']),
        currency = _int(row['subType']),
        maximum = _int(row['receiveNum']);
    final events = _ids(row['eventId']);
    if (id == null ||
        cost == null ||
        cost < 1 ||
        currency == null ||
        currency < 1 ||
        maximum == null ||
        events.isEmpty) {
      throw StateError('寻宝格子配置异常');
    }
    final record = _map(progress['$id'] ?? progress[id]);
    final count = _int(record['rewardCnt'] ?? 0);
    if (count == null || count < 0) throw StateError('寻宝次数未就绪');
    final rewards = <String>{};
    for (final event in events) {
      final cfg = _map(_map(table('RelicEvent'))['$event']);
      if (cfg.isEmpty) throw StateError('寻宝事件配置未就绪');
      for (final drop in _ids(cfg['successDropId'])) {
        for (final item in _ids(_map(_map(table('Drop'))['$drop'])['itemId'])) {
          final name = _map(_map(table('Prop'))['$item'])['name'];
          rewards.add(name == null ? '$item' : '$name');
        }
      }
    }
    out.add(
      RelicNode(
        id: id,
        name: '${row['name'] ?? '寻宝格'}',
        cost: cost,
        currency: currency,
        events: events,
        unlocked: unlocked.contains(id),
        limited: maximum >= 0 && count >= maximum,
        rewardCount: count,
        next: _ids(row['nextId']),
        rewards: rewards.toList(),
        visited: record.isNotEmpty,
      ),
    );
  }
  out.sort((a, b) => a.id.compareTo(b.id));
  return out;
}

class RelicSnapshot {
  const RelicSnapshot({
    required this.activityId,
    required this.current,
    required this.pages,
    required this.nodes,
    required this.wallet,
    required this.progress,
    required this.pending,
    required this.blockReason,
  });
  final int activityId, current, pages;
  final List<RelicNode> nodes;
  final (int, int) wallet;
  final Map progress;
  final bool pending;
  final String blockReason;
}

class RelicJournal {
  RelicJournal(this.path);
  final String path;
  Future<Map?> read() async {
    final file = File(path);
    if (!await file.exists()) return null;
    final raw = jsonDecode(await file.readAsString());
    if (raw is! Map) throw StateError('寻宝核对记录损坏');
    return raw.isEmpty ? null : raw;
  }

  Future<void> write(Map? row) async {
    final file = File(path);
    await file.parent.create(recursive: true);
    final tmp = File('$path.tmp');
    await tmp.writeAsString(jsonEncode(row ?? {}), flush: true);
    await tmp.rename(path);
  }
}

/// 每次只探索所确认的一格；未知结果的记录跨重启保留，查询只在严格核对后清除。
class RelicTreasureRun {
  RelicTreasureRun({
    required this.uid,
    required this.send,
    required this.readInfo,
    required this.table,
    required this.now,
    required this.checkActor,
    required this.shouldStop,
    required this.readPending,
    required this.writePending,
    this.itemName,
    Future<void> Function(Duration)? wait,
  }) : wait = wait ?? Future<void>.delayed;
  final int uid;
  final Future<Object?> Function(String, Object?) send;
  final Future<Map> Function() readInfo;
  final Object? Function(String) table;
  final DateTime Function() now;
  final void Function() checkActor;
  final bool Function() shouldStop;
  final Future<Map?> Function() readPending;
  final Future<void> Function(Map?) writePending;
  final Future<void> Function(Duration) wait;
  final String? Function(String)? itemName;

  Future<Map> _request(String route, Map body) async {
    checkActor();
    final value = await send(route, body);
    checkActor();
    if (value is! Map ||
        _int(value['code']) != 200 ||
        value['error'] != null && value['error'] != '') {
      throw StateError(
        value is Map ? serverError(value) ?? '操作结果未确认' : '操作结果未确认',
      );
    }
    final consume = value['consume'];
    if (consume != null && consume is! List) throw StateError('消耗资料未就绪');
    if (consume is List &&
        consume.whereType<Map>().any(
          (v) => ['ticket', 'yuanbao', 'gem'].contains('${v['subType']}'),
        )) {
      throw StateError('出现非预期付费消耗，已停止');
    }
    return value;
  }

  Future<RelicSnapshot> query() async {
    checkActor();
    final info = await readInfo();
    checkActor();
    final state = info['relicTreasure'];
    final activity = relicClaimActivity(table);
    if (state is! Map ||
        activity == null ||
        _int(state['id']) != activity.id ||
        state['progress'] is! Map) {
      throw StateError('存档与本期遗迹配置未就绪');
    }
    final nodes = relicNodes(table, state['progress'] as Map);
    final currencies = nodes.map((n) => n.currency).toSet();
    if (currencies.length != 1) throw StateError('残页配置不一致');
    final pages = bagItemCount(info, '${currencies.single}'),
        current = _int(state['curId']);
    if (pages == null || pages < 0 || current == null) {
      throw StateError('残页或地图进度未就绪');
    }
    final user = _map(
      (await _request('connector.roleHandler.getUserInfo', {}))['user'],
    );
    final ticket = _int(user['ticket']), yuanbao = _int(user['yuanbao']);
    if (ticket == null || ticket < 0 || yuanbao == null || yuanbao < 0) {
      throw StateError('点券或元宝余额未就绪');
    }
    final progress = Map.of(state['progress'] as Map);
    var pending = await readPending();
    if (pending != null) {
      final record = _map(progress['${pending['node']}']);
      final baseline = _int(pending['rewardCnt']);
      final actual = _int(record['rewardCnt']);
      final knownPhase = const {
        'begin_pending',
        'begun',
        'end_pending',
        'end_returned',
      }.contains(pending['phase']);
      final provenEnd =
          knownPhase &&
          baseline != null &&
          baseline >= 0 &&
          (pending['phase'] == 'end_returned' ||
              actual != null && actual >= 0 && actual > baseline);
      if (_int(pending['uid']) == uid &&
          _int(pending['activity']) == activity.id &&
          current == _int(pending['node']) &&
          (record['win'] == 1 || record['win'] == true) &&
          pages ==
              (_int(pending['pages']) ?? -100) -
                  (_int(pending['cost']) ?? -100) &&
          ticket == _int(pending['ticket']) &&
          yuanbao == _int(pending['yuanbao']) &&
          provenEnd) {
        await writePending(null);
        pending = null;
      }
    }
    return RelicSnapshot(
      activityId: activity.id,
      current: current,
      pages: pages,
      nodes: nodes,
      wallet: (ticket, yuanbao),
      progress: progress,
      pending: pending != null,
      blockReason:
          activity.blockReason(now()) ??
          seasonalClaimUnlockProblem(
            table,
            info,
            'relicTreasure',
            activity.id,
          ) ??
          '',
    );
  }

  Future<String> explore({
    required int nodeId,
    required int expectedActivity,
  }) async {
    final before = await query();
    if (before.blockReason.isNotEmpty) throw StateError(before.blockReason);
    if (before.activityId != expectedActivity) throw StateError('活动期次变化，请重新查询');
    if (before.pending) throw StateError('存在未确认寻宝结果，请先核对');
    final node = before.nodes.where((n) => n.id == nodeId).firstOrNull;
    if (node == null || !node.unlocked || node.limited) {
      throw StateError('格子未解锁或次数已用尽');
    }
    if (before.pages < node.cost) throw StateError('藏宝图残页不足');
    if (shouldStop()) return '已停止，未开始寻宝';
    final pending = <String, Object?>{
      'uid': uid,
      'activity': before.activityId,
      'node': node.id,
      'cost': node.cost,
      'pages': before.pages,
      'ticket': before.wallet.$1,
      'yuanbao': before.wallet.$2,
      'rewardCnt': node.rewardCount,
      'phase': 'begin_pending',
    };
    await writePending(pending);
    final begin = await _request('scene.activityHandler.beginRelicTreasure', {
      'id': nodeId,
    });
    if (!node.events.contains(_int(begin['eventId']))) {
      throw StateError('寻宝事件与所选格子不符，停止结算');
    }
    pending['phase'] = 'begun';
    await writePending(pending);
    if (!node.ordinary) await wait(const Duration(seconds: 10));
    checkActor();
    final activity = relicClaimActivity(table);
    if (activity == null ||
        activity.id != expectedActivity ||
        activity.blockReason(now()) != null) {
      throw StateError('活动窗口已变化，停止结算');
    }
    final user = _map(
      (await _request('connector.roleHandler.getUserInfo', {}))['user'],
    );
    if ((_int(user['ticket']), _int(user['yuanbao'])) != before.wallet) {
      throw StateError('余额变化，停止结算');
    }
    pending['phase'] = 'end_pending';
    await writePending(pending);
    final result = await _request('scene.activityHandler.endRelicTreasure', {
      'win': 1,
    });
    pending['phase'] = 'end_returned';
    await writePending(pending);
    final after = await query();
    if (after.pending ||
        after.activityId != before.activityId ||
        after.wallet != before.wallet ||
        after.current != nodeId ||
        before.pages - after.pages != node.cost) {
      throw StateError('寻宝进度、残页或余额未通过核对，不重复提交');
    }
    final gains = formatGains(
      gainsOfResponseEntries(result),
      itemName: (id) {
        final supplied = itemName?.call(id);
        if (supplied != null && supplied.isNotEmpty) return supplied;
        final name = _map(_map(table('Prop'))[id])['name'];
        return name is String && name.isNotEmpty ? name : null;
      },
    );
    return '${node.name}已完成 · 残页${before.pages}→${after.pages}${gains == null ? '' : ' · $gains'}';
  }
}
