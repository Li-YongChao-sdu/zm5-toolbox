import '../domain/nightmare_dynamic.dart';

typedef ExtraSend = Future<Object?> Function(String route, Object? body);
typedef ExtraSnapshot = Map Function();

Map _ok(Object? response) {
  if (response is! Map ||
      response['code'] != 200 ||
      response['error'] != null && response['error'] != '') {
    throw StateError('操作失败或结果未确认');
  }
  return response;
}

int _int(Object? value) => int.tryParse('$value') ?? 0;
Map _map(Object? value) => value is Map ? value : const {};
int _quantity(Map info, Object id) =>
    _int(_map(_map(_map(info['bag'])['item'])['$id'])['count']);

/// 所有操作走调用方的统一请求门，身份与锁由运行入口持有。
class ToolboxExtraOps {
  ToolboxExtraOps({
    required this.send,
    required this.snapshot,
    required this.checkActor,
    required this.applyResponse,
  });
  final ExtraSend send;
  final ExtraSnapshot snapshot;
  final void Function() checkActor;
  final void Function(String, Object?, Object?) applyResponse;

  Future<Map> _request(String route, Object? body) async {
    checkActor();
    final response = await send(route, body);
    final result = _ok(response);
    applyResponse(route, response, body);
    checkActor();
    return result;
  }

  Future<Map> warehouse() {
    final info = snapshot();
    final league = _map(info['league']);
    final id = league['leagueId'] ?? league['id'] ?? info['leagueId'];
    if (id == null) throw StateError('未加入联盟');
    return _request('league.leagueHandler.getLeagueWarehouse', {
      'leagueId': id,
    });
  }

  Future<Map> warehouseTransact({
    required Map row,
    required int count,
    required bool donate,
    bool contribution = false,
    String password = '',
  }) async {
    if (count < 1 || _int(row['id']) <= 0) throw ArgumentError('物品或数量无效');
    final status = await warehouse();
    final info = snapshot();
    final daily = _map(info['everyDaySetting']);
    final id = _int(row['id']);
    String route;
    if (donate) {
      if (_quantity(info, id) < count) throw StateError('背包材料不足');
      if (_int(daily['leagueSellItemCnt']) + count > _int(row['sellMaxDayNum']))
        throw StateError('今日捐献次数不足');
      route = 'scene.leagueHandler.sellItem';
    } else {
      if (_int(_map(status['warehouse'])['$id']) < count)
        throw StateError('联盟仓库库存不足');
      if (contribution) {
        if (_int(daily['unionMoneyBuyMaxDayNum']) + count >
            _int(row['unionMoneyBuyMaxDayNum']))
          throw StateError('贡献购买次数不足');
        final money = _map(info['league'])['unionMoney'] ?? info['unionMoney'];
        if (money == null || _int(money) < count * _int(row['unionMoney']))
          throw StateError('联盟贡献不足或未就绪');
        route = 'scene.leagueHandler.buyItemByUnionMoney';
      } else {
        final used = _int(daily['leagueBuyItemCnt']);
        if (used + count > _int(row['buyMaxDayNum']))
          throw StateError('今日购买次数不足');
        final parts = '${row['dayBuy']}'.split(';');
        if (parts.length != 2) throw StateError('价格配置未就绪');
        final discounted = (_int(parts[0]) - used).clamp(0, count);
        final factor = double.tryParse(parts[1]);
        if (factor == null || factor < 0 || !factor.isFinite)
          throw StateError('价格配置无效');
        final cost =
            _int(row['buy_count']) * (discounted * factor + count - discounted);
        if (_quantity(info, row['itemId']) < cost) throw StateError('购买材料不足');
        route = 'scene.leagueHandler.buyItem';
      }
    }
    return _request(route, {
      'itemId': id,
      'count': count,
      'type': donate ? 'whSell' : 'whBuy',
      'buyType': !donate && contribution ? 1 : 0,
      'password': password,
    });
  }

  Future<Map> worldCupConfig() =>
      _request('scene.petWorldCupHandler.getWorldCupConfig', {});
  Future<Map> worldCupMatches({required bool finalRound, required int area}) {
    if (!finalRound && (area < 1 || area > 16)) throw ArgumentError('分区须为1至16');
    return _request(
      finalRound
          ? 'scene.petWorldCupHandler.getPetWorldCupData'
          : 'scene.petWorldCupHandler.getPetWorldCupAreaData',
      finalRound ? {} : {'area': area},
    );
  }

  Future<Map> guess({
    required Object period,
    required int group,
    required int area,
    required bool finalRound,
    required String rid,
  }) async {
    if (rid.isEmpty || group < 0 || group > 3) throw ArgumentError('竞猜选择无效');
    final config = await worldCupConfig();
    final phase = finalRound ? 1 : 0;
    final key = '${phase}_$group';
    final data = _map(config['data']);
    if (data['id'] != period ||
        _int(data['area']) != phase ||
        _int(data['group']) != group)
      throw StateError('期数或轮次已变化');
    if (_map(_map(config['petWorldCupData'])['guess'])[key] != null)
      throw StateError('本轮已经竞猜');
    final current = await worldCupMatches(finalRound: finalRound, area: area);
    final rounds = current['data'];
    if (_int(current['group']) != group ||
        rounds is! List ||
        rounds.length <= group)
      throw StateError('对阵已变化');
    final users = _map(rounds[group])['users'];
    if (users is! List || !users.any((u) => _map(u)['rid'] == rid))
      throw StateError('选手不在当前名单');
    final response = await _request('scene.petWorldCupHandler.guessChampion', {
      'rid': rid,
      'select': finalRound ? 0 : area,
    });
    if (_map(response['guess'])[key] != rid) {
      final verified = await worldCupConfig();
      if (_map(_map(verified['petWorldCupData'])['guess'])[key] != rid)
        throw StateError('竞猜已提交但未确认，请勿重复提交');
    }
    return response;
  }

  Future<List<Object?>> dynamicNightmareCards({
    required double randomSample,
  }) async {
    if (randomSample < 0 || randomSample >= 1) throw ArgumentError('随机样本无效');
    const key = 101006501;
    const gem = 101098002;
    var balance = _quantity(snapshot(), key);
    final fee = balance >= 6 && randomSample < .55
        ? 1 / 3 - 1e-6
        : 1 / 3 + 1e-6;
    final cards = await _request('scene.copyHandler.getCard', {});
    final items = cards['items'];
    if (items is! List || items.length != 4) throw StateError('牌面数据无效');
    String itemId(Object? item) =>
        item is Map ? '${item['subType'] ?? item['id']}' : '$item';
    final gems = items.where((item) => itemId(item) == '$gem').length;
    final results = <bool>[];
    final rewards = <Object?>[];
    while (continueNightmareCards(gems, results, balance, fee)) {
      final required = results.length;
      final reply = await _request('scene.copyHandler.turnCard', {});
      var spent = 0;
      final consumes = reply['consume'] ?? const [];
      if (consumes is! List) throw StateError('消耗结果未知，停止');
      for (final raw in consumes) {
        final row = _map(raw);
        if (row['type'] == 'item' && itemId(row) == '$key') {
          spent += _int(row['count']);
        } else if (_int(row['count']) > 0) {
          throw StateError('出现非钥匙消耗，停止');
        }
      }
      if (spent != required || spent > balance)
        throw StateError('钥匙消耗与预计不符，停止');
      balance -= spent;
      final give = reply['give'];
      if (give is! List) throw StateError('奖励结果未知，停止');
      rewards.addAll(give);
      results.add(give.any((row) => itemId(row) == '$gem'));
    }
    return rewards;
  }
}
