/// Python nightmare_cards.py 的钥匙机会成本动态规划。
bool continueNightmareCards(
  int gems,
  List<bool> results,
  int balance,
  double fee,
) {
  if (gems < 0 || gems > 4 || balance < 0 || !fee.isFinite || fee < 0) {
    throw ArgumentError('翻牌数据无效');
  }
  final opened = results.length;
  if (opened == 0) return true;
  final remaining = 4 - opened;
  final left = gems - results.where((hit) => hit).length;
  if (remaining <= 0 || left <= 0 || left > remaining || balance < opened)
    return false;
  final cache = <(int, int, int, int), double>{};
  double value(int n, int g, int cost, int keys) {
    if (n <= 0 || g <= 0 || keys < cost) return 0;
    return cache.putIfAbsent((n, g, cost, keys), () {
      final p = g / n;
      final take =
          p * (1 + value(n - 1, g - 1, cost + 1, keys - cost)) +
          (1 - p) * value(n - 1, g, cost + 1, keys - cost) -
          fee * cost;
      return take > 0 ? take : 0;
    });
  }

  final p = left / remaining;
  return p *
              (1 +
                  value(
                    remaining - 1,
                    left - 1,
                    opened + 1,
                    balance - opened,
                  )) +
          (1 - p) * value(remaining - 1, left, opened + 1, balance - opened) -
          fee * opened >
      1e-10;
}
