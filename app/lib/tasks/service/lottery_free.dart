import '../../core/util.dart';

/// 抽卡/聚灵类「按 VIP 等级的免费次数」共用解析。
///
/// 官方：`int(vo.vipFreeNum.split(";")[VipModelManager.getIns().vipLevel])`
/// （`MCLPropView.as:120`、`PELLotteryView.as:112`）。`vipFreeNum` 是
/// `"a;b;c;..."`，下标 = VIP 等级（0..8）。
int vipFreeAt(Object? vipFreeNum, int vipLevel) {
  if (vipFreeNum is! String || vipLevel < 0) return 0;
  final parts = vipFreeNum.split(';');
  if (vipLevel >= parts.length) return 0;
  return asInt(parts[vipLevel]);
}

/// `vipFreeNum` 里第一次 > 0 的下标（= 几级 VIP 起才有免费额度）；没有 → null。
///
/// 用途与洗练的「VIP N 才有免费次数」同一口径（用户 2026-10-22 统一）：
/// 当前等级所有池都没额度时，告诉用户几级起有。
int? vipFreeMinLevel(Object? vipFreeNum) {
  if (vipFreeNum is! String) return null;
  final parts = vipFreeNum.split(';');
  for (var i = 0; i < parts.length; i++) {
    if (asInt(parts[i]) > 0) return i;
  }
  return null;
}
