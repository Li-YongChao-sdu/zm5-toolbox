import '../battle/battle_sim.dart';
import '../domain/bag.dart';
import '../domain/dungeon_bag.dart';
import '../domain/elite_stone.dart';
import '../game/archive.dart' show dungeonDailyOf, passedLevelsOf;
import '../tasks/task.dart';

const _stone = '101005001';
Map _map(Object? value) => value is Map ? value : const {};
int? _int(Object? value) => int.tryParse('$value');

typedef EliteStoneStatus = ({
  int today,
  int reset,
  int count,
  int ticket,
  int yuanbao,
  Map info,
  Map<String, int> items,
  EliteStoneStage? stage,
});

class EliteStoneRun {
  EliteStoneRun({
    required this.task,
    required this.readInfo,
    required this.checkActor,
  });
  final TaskContext task;
  final Future<Map> Function() readInfo;
  final void Function() checkActor;
  Object? _table(String name) => task.tables?.call(name);

  Future<Map> _request(
    String route, [
    Object? body = const <String, Object?>{},
  ]) async {
    checkActor();
    final response = await task.requestEssential(route, body);
    checkActor();
    if (response is! Map ||
        _int(response['code']) != 200 ||
        (response['error'] != null && response['error'] != '')) {
      throw StateError('服务器未确认操作结果，已停止');
    }
    final consume = response['consume'];
    if (consume != null && (consume is! List || consume.isNotEmpty)) {
      throw StateError('出现非预期消耗，已停止');
    }
    return response;
  }

  Future<EliteStoneStatus> status() async {
    checkActor();
    final info = await readInfo();
    checkActor();
    final daily = _map(info['everyDaySetting']);
    final today = _int(daily['eliteSweep'] ?? 0);
    final reset = _int(daily['resetTime']);
    final count = bagItemCount(info, _stone);
    final entries = bagEntries(info);
    final wallet = _map(
      (await _request('connector.roleHandler.getUserInfo'))['user'],
    );
    final ticket = _int(wallet['ticket']);
    final yuanbao = _int(wallet['yuanbao']);
    if (today == null ||
        today < 0 ||
        reset == null ||
        count == null ||
        entries == null ||
        ticket == null ||
        ticket < 0 ||
        yuanbao == null ||
        yuanbao < 0) {
      throw StateError('当天次数、背包或余额未就绪');
    }
    final items = <String, int>{};
    for (final item in entries) {
      final quantity = _int(item['count'] ?? 1);
      if (quantity == null || quantity < 0) throw StateError('背包数量无效');
      items.update(
        '${item['id']}',
        (value) => value + quantity,
        ifAbsent: () => quantity,
      );
    }
    return (
      today: today,
      reset: reset,
      count: count,
      ticket: ticket,
      yuanbao: yuanbao,
      info: info,
      items: items,
      stage: selectEliteStoneStage(
        _table,
        passed: passedLevelsOf(info) ?? const {},
        daily: dungeonDailyOf(info) ?? const {},
      ),
    );
  }

  void _checkBalances(EliteStoneStatus before, EliteStoneStatus after) {
    if (before.reset != after.reset) throw StateError('已跨日，停止本次刷取');
    if (before.ticket != after.ticket || before.yuanbao != after.yuanbao) {
      throw StateError('点券或元宝发生变化，已停止');
    }
  }

  Future<String> run({required int waitSeconds, required int maxRounds}) async {
    if (waitSeconds < 0 ||
        waitSeconds > 3600 ||
        maxRounds < 1 ||
        maxRounds > 160) {
      throw ArgumentError('等待须为0至3600秒，最大轮数须为1至160');
    }
    var done = 0;
    var gainedStones = 0;
    var reason = '达到最大轮数';
    EliteStoneStatus? origin;
    for (var round = 0; round < maxRounds; round++) {
      if (task.stopRequested) {
        reason = '已停止';
        break;
      }
      final before = await status();
      origin ??= before;
      _checkBalances(origin, before);
      if (before.today >= 4) {
        reason = '今日目标已完成';
        break;
      }
      final stage = before.stage;
      if (stage == null) {
        reason = '没有可用的免费精英关卡';
        break;
      }
      final props = _map(_table('Prop'));
      if (props.isEmpty) throw StateError('道具配置未就绪');
      final cells = bagCellsOf(
        before.info,
        classOf: (id) => bagClassOf(props, id),
      );
      if (cells?.material == null ||
          cells?.consume == null ||
          cells!.material! < 1 ||
          cells.consume! < 1) {
        throw StateError('材料和消耗品背包各需至少一个空格');
      }
      if (task.stopRequested) {
        reason = '已停止';
        break;
      }
      final gained = <String, int>{};
      Future<Object?> send(String route, Object? body) async {
        final reply = await _request(route, body);
        if (route.endsWith('createSinglePlayerCopy') &&
            _int(reply['rnd']) == null) {
          throw StateError('开局随机数未确认，请手动核对副本状态');
        }
        if (route.endsWith('getCard') &&
            (reply['items'] is! List || (reply['items'] as List).isEmpty)) {
          throw StateError('服务器未下发免费牌面，已停止');
        }
        // getCard.items 和 create.drops 均为展示数据，不能计作实领。
        if (route.endsWith('finishSingleCopy') || route == kTurnCardRoute) {
          final give = reply['give'];
          if (route == kTurnCardRoute && give is! List) {
            throw StateError('翻牌奖励明细未确认');
          }
          for (final raw in give is List ? give : const []) {
            final gift = _map(raw);
            if (gift['type'] == 'equipment') throw StateError('出现装备奖励，请手动核对背包');
            if (gift['type'] != 'item') continue;
            final id = gift['subType'];
            final count = _int(gift['count']);
            if (id == null || count == null || count < 0) {
              throw StateError('奖励明细无效');
            }
            gained.update(
              '$id',
              (value) => value + count,
              ifAbsent: () => count,
            );
          }
        }
        return reply;
      }

      task.log.info('elite-stone', '${stage.name} · 今日已获 ${before.today}/4');
      final sim = BattleSim(
        request: send,
        essentialRequest: send,
        sleep: task.sleep,
        clock: task.clock,
        rand: task.rng.nextDouble,
      );
      await sim.run(
        mid: stage.mid,
        clearTime: Duration(seconds: waitSeconds),
        starInfo: 7,
        claimable: (_) => false,
        claimRoute: 'scene.copyHandler.getCard',
        turnCardRoute: kTurnCardRoute,
      );
      if (sim.bagFullOnTurn) throw StateError('免费翻牌被背包容量阻止，请核对后继续');
      var after = await status();
      _checkBalances(before, after);
      final used = dungeonDailyOf(after.info)?[stage.mid];
      if (used != stage.used + 1 || after.today < before.today) {
        throw StateError('服务端次数变化未通过核对');
      }
      for (final gift in gained.entries) {
        if ((after.items[gift.key] ?? 0) - (before.items[gift.key] ?? 0) !=
            gift.value) {
          throw StateError('奖励入包数量未通过核对');
        }
      }
      if (after.count - before.count != (gained[_stone] ?? 0)) {
        throw StateError('万能强化石入包数量未通过核对');
      }
      for (final gift in gained.entries) {
        final cfg = _map(props[gift.key]);
        if (gift.key == _stone ||
            _int(cfg['propType']) == 1005 ||
            gift.value == 0) {
          continue;
        }
        final entries = bagEntries(after.info)!;
        final matches = entries
            .where((entry) => '${entry['id']}' == gift.key)
            .toList();
        if (cfg.isEmpty ||
            _int(cfg['isSell']) != 1 ||
            matches.length != 1 ||
            ['locked', 'lock', 'isLock'].any(
              (key) =>
                  matches.single[key] == true || _int(matches.single[key]) == 1,
            ) ||
            _int(_map(matches.single['extract'])['level'] ?? 0) != 0 ||
            _int(_map(matches.single['extract'])['exp'] ?? 0) != 0 ||
            !canSellBagItem(props, 'item', matches.single)) {
          throw StateError('奖励不满足自动出售条件，请手动核对');
        }
        await _request(
          'scene.itemHandler.sellObject',
          sellBody('item', matches.single, gift.value),
        );
        final sold = await status();
        _checkBalances(before, sold);
        if ((after.items[gift.key] ?? 0) - (sold.items[gift.key] ?? 0) !=
                gift.value ||
            sold.count != after.count ||
            sold.today != after.today) {
          throw StateError('本轮奖励出售结果未通过核对');
        }
        task.log.info(
          'elite-stone',
          '出售本轮新增 ${cfg['name'] ?? '道具'} × ${gift.value}',
        );
        after = sold;
      }
      gainedStones += gained[_stone] ?? 0;
      done++;
      task.log.info(
        'elite-stone',
        '完成 $done 轮 · 今日已获 ${after.today}/4 · 本次获得 $gainedStones 个万能强化石',
      );
      if (after.today >= 4) {
        reason = '今日目标已完成';
        break;
      }
    }
    return '$reason · 已确认 $done 轮，本次获得 $gainedStones 个万能强化石';
  }
}
