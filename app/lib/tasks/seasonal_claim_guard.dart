import '../core/util.dart';
import 'task.dart';

const seasonalClaimWalletRoute = 'connector.roleHandler.getUserInfo';
typedef SeasonalClaimWallet = ({int ticket, int yuanbao});

Future<Map> checkedSeasonalClaimRequest(
  TaskContext ctx,
  String route, [
  Object? body,
]) async {
  final raw = await ctx.request(route, body ?? const <String, Object?>{});
  if (raw is! Map ||
      codeOf(raw, orElse: 0) != 200 ||
      raw['error'] != null && raw['error'] != '') {
    throw StateError(serverError(raw) ?? '操作结果未确认');
  }
  return raw;
}

Future<SeasonalClaimWallet> seasonalClaimWallet(TaskContext ctx) async {
  final raw = await checkedSeasonalClaimRequest(ctx, seasonalClaimWalletRoute);
  final user = raw['user'];
  final ticket = int.tryParse('${user is Map ? user['ticket'] : null}');
  final yuanbao = int.tryParse('${user is Map ? user['yuanbao'] : null}');
  if (ticket == null || yuanbao == null || ticket < 0 || yuanbao < 0) {
    throw StateError('余额不完整，未继续领奖');
  }
  return (ticket: ticket, yuanbao: yuanbao);
}

void checkSeasonalClaimConsume(Map response) {
  final consume = response['consume'];
  if (consume != null && (consume is! List || consume.isNotEmpty)) {
    throw StateError('领奖出现消耗，已停止后续提交');
  }
}
