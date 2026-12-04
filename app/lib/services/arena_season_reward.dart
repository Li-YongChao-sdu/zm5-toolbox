import '../domain/bag.dart';
import 'toolbox_session.dart';

enum ArenaRewardKind {
  arena(
    '竞技场',
    'arenaSetting',
    'arenaMoney',
    '竞技币',
    'scene.arenaHandler.getArenaInfo',
    'scene.arenaHandler.getReward',
  ),
  pet(
    '斗宠大会',
    'petArenaSetting',
    'petArenaMoney',
    '斗宠币',
    'scene.petArenaHandler.getArenaInfo',
    'scene.petArenaHandler.getReward',
  );

  const ArenaRewardKind(
    this.label,
    this.setting,
    this.currency,
    this.currencyLabel,
    this.infoRoute,
    this.rewardRoute,
  );

  final String label, setting, currency, currencyLabel, infoRoute, rewardRoute;
}

Map _map(Object? value) => value is Map ? value : const {};
int? _int(Object? value) => int.tryParse('$value');

/// 只确认服务端回包和本连接的存档镜像。领取结果不明时保留该届次的提交记录。
class ArenaSeasonRewards {
  final Set<(String, int, ArenaRewardKind, int)> _submitted = {};

  Future<String> claim(
    ToolboxSessionContext active,
    String account,
    int slot,
    ArenaRewardKind kind,
  ) async {
    Future<Map> read(String route) async {
      final reply = await active.task.request(route);
      if (reply is! Map ||
          _int(reply['code']) != 200 ||
          (reply['error'] != null && reply['error'] != '')) {
        final reason = reply is Map ? reply['error'] : null;
        throw StateError(
          reason is String && reason.isNotEmpty ? reason : '服务器未确认结果',
        );
      }
      return reply;
    }

    final home = await read(kind.infoRoute);
    final info = active.save.info;
    if (info == null) throw StateError('存档资料未就绪');
    final panelSetting = _map(home['everyWeekSetting'])[kind.setting];
    final setting = panelSetting is Map
        ? panelSetting
        : _map(info['everyWeekSetting'])[kind.setting];
    if (setting is! Map) throw StateError('上届奖状态未就绪');
    final claimed = setting['rewardTime'];
    if (claimed != null) {
      final time = num.tryParse('$claimed');
      if (time == null || !time.isFinite || time < 0) {
        throw StateError('上届奖状态未就绪');
      }
      if (time > 0) return '${kind.label}上届奖励已领取';
    }
    final season = _int(home['index']);
    if (season == null || season < 0) throw StateError('赛事届次未下发');
    final key = (account, slot, kind, season);
    if (_submitted.contains(key)) throw StateError('这届领奖已提交，请在游戏内核对');
    final before = _int(info[kind.currency]);
    const walletRoute = 'connector.roleHandler.getUserInfo';
    final beforeWallet = _map((await read(walletRoute))['user']);
    final beforeBag = bagEntries(active.save.info);
    final ticket = _int(beforeWallet['ticket']);
    final yuanbao = _int(beforeWallet['yuanbao']);
    if (before == null ||
        ticket == null ||
        yuanbao == null ||
        beforeBag == null) {
      throw StateError('货币余额或背包未就绪');
    }
    final beforeItems = <String, int>{};
    for (final item in beforeBag) {
      final id = '${item['id']}';
      beforeItems.update(
        id,
        (count) => count + (_int(item['count']) ?? 1),
        ifAbsent: () => _int(item['count']) ?? 1,
      );
    }

    _submitted.add(key);
    try {
      final reward = await read(kind.rewardRoute);
      final give = reward['give'];
      final consume = reward['consume'];
      if (give is! List ||
          (consume != null && (consume is! List || consume.isNotEmpty))) {
        throw StateError('奖励或消耗回包异常');
      }
      final afterWallet = _map((await read(walletRoute))['user']);
      if (_int(afterWallet['ticket']) != ticket ||
          _int(afterWallet['yuanbao']) != yuanbao) {
        throw StateError('点券或元宝余额未通过核对');
      }
      var credited = 0;
      final items = <String, int>{};
      for (final raw in give) {
        final entry = _map(raw);
        if (entry['type'] == 'coin' && entry['subType'] == kind.currency) {
          final count = _int(entry['count']);
          if (count == null || count < 0) throw StateError('奖励币数量无效');
          credited += count;
        } else if (entry['type'] == 'item') {
          final id = entry['subType'];
          final count = _int(entry['count']);
          if (id == null || count == null || count < 0) {
            throw StateError('道具奖励明细无效');
          }
          items.update(
            '$id',
            (current) => current + count,
            ifAbsent: () => count,
          );
        }
      }
      final afterInfo = active.save.info;
      final after = _int(afterInfo?[kind.currency]);
      if (after == null || after - before != credited) {
        throw StateError('${kind.currencyLabel}入账与回包不符');
      }
      for (final item in items.entries) {
        final count = bagItemCount(afterInfo, item.key);
        if (count == null ||
            count - (beforeItems[item.key] ?? 0) != item.value) {
          throw StateError('道具 ${item.key} 入包数量与回包不符');
        }
      }
      if (give.isEmpty) return '${kind.label}上届无奖励';
      final summary = active.task.gainedSummary;
      return '${kind.label}上届领奖成功 · ${kind.currencyLabel} $before → $after'
          '${summary == null ? '' : ' · $summary'}';
    } on Object catch (error) {
      throw StateError('领奖结果未确认，未重发。请在游戏内核对。$error');
    }
  }
}
