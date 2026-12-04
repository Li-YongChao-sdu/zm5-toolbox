/// **轮边界**的背包检查（"这一轮吃了几格 → 下一轮还放得下吗"）。
///
/// ## 为什么按「上一轮实测」而不是「配置估算」
///
/// 掉落量有很多**配置算不出来**的部分：镇妖塔一层掉几件是随机的、装备关掉的
/// 部位是随机的、活动期还会额外掉活动材料（`Drop_activity` / `Drop_actWeek`
/// **客户端代码从不读**，见 `docs/mech/dungeon.md §6`）。事前估算只能给上界，
/// 一律按上界拦会天天误伤。
///
/// 但**第一轮跑完，真实消耗就出来了**——所以：
/// * 跑前：只用能算准的那部分（`bagLimit` / `Drop` 表上界）拦明显放不下的；
/// * 跑中：拿上一轮**实测**吃掉几格，判断下一轮够不够；不够就停下等人清理。
///
/// ## 停下来的形态
///
/// 任务层不自己发弹窗，只调 `TaskContext.pauseForBag` —— 由 `BagPauseCenter`
/// 落成「常驻浮层 + 继续/放弃」。没有界面（单测 / 探针）时按放弃处理，不空等。
library;

import '../domain/dungeon_bag.dart';

/// 一次运行内的背包观察器（**按桶**记基线，跨轮复用）。
class BagWatch {
  BagWatch(this.read);

  /// 读当前剩余空格；null 的返回值 = 这一轮读不到（不判）。
  final BagCells? Function()? read;

  BagCells? _base;

  /// 上一轮**实测**每个桶吃掉几格（只在两轮都读得到时更新）。
  int _usedMaterial = 0;
  int _usedConsume = 0;
  int _usedEquip = 0;
  int _usedRune = 0;
  int _usedFeather = 0;
  int _usedFlag = 0;

  /// 已经实测过几轮（0 = 还没有基线，只能靠跑前估算）。
  int roundsMeasured = 0;

  /// 记一轮基线（任务开跑前调一次）。
  void start() {
    _base = read?.call();
  }

  /// 一轮结束后调一次；返回 `null` = 可以开下一轮，非空 = **该停下等人清理**的原因。
  ///
  /// [rejectedClaims] = 本轮被服务端**拒掉**的领取件数（背包满 `201`）。
  /// 只要 > 0 就直接判停：那说明包真的满了，配置估算已经不可信。
  String? afterRound({int rejectedClaims = 0}) {
    final now = read?.call();
    final base = _base;
    if (now == null || base == null) {
      _base = now;
      return null; // 读不到 → 不判（不猜）
    }
    _base = now;

    // 本轮实际吃掉的格数（按桶）。负数 = 用户中途清了包 / 卖掉了东西 →
    // 按 0 处理（只更新基线，不用负数去"预支"下一轮的空间）。
    int delta(int? before, int? after) {
      if (before == null || after == null) return 0;
      final d = before - after;
      return d > 0 ? d : 0;
    }

    final usedMaterial = delta(base.material, now.material);
    final usedConsume = delta(base.consume, now.consume);
    final usedEquip = delta(base.equip, now.equip);
    final usedRune = delta(base.rune, now.rune);
    final usedFeather = delta(base.feather, now.feather);
    final usedFlag = delta(base.flag, now.flag);

    // 取与上一轮的较大者：掉落有抖动，按小的算会漏。
    if (usedMaterial > _usedMaterial) _usedMaterial = usedMaterial;
    if (usedConsume > _usedConsume) _usedConsume = usedConsume;
    if (usedEquip > _usedEquip) _usedEquip = usedEquip;
    if (usedRune > _usedRune) _usedRune = usedRune;
    if (usedFeather > _usedFeather) _usedFeather = usedFeather;
    if (usedFlag > _usedFlag) _usedFlag = usedFlag;
    roundsMeasured++;

    if (rejectedClaims > 0) {
      return '背包已满：本轮 $rejectedClaims 件奖励被拒';
    }

    // 下一轮按「实测最坏一次」预留；某个桶不够了就停。
    final short = <String>[];
    void check(String name, int need, int? free) {
      if (need <= 0 || free == null) return;
      // 名字本身已带「背包」二字（材料背包 / 符文背包 …），这里不再重复。
      if (free < need) short.add('$name剩 $free 格，需 $need 格');
    }

    check('材料背包', _usedMaterial, now.material);
    check('消耗品背包', _usedConsume, now.consume);
    check('装备背包', _usedEquip, now.equip);
    check('符文背包', _usedRune, now.rune);
    check('羽毛背包', _usedFeather, now.feather);
    check('阵旗背包', _usedFlag, now.flag);

    if (short.isEmpty) return null;
    // 只写事实，不带「清完点继续」这类指引 —— 横幅上有按钮，
    // 日志里那句指引只会变噪音（用户 2026-10-31：日志要精简）。
    return '背包已满：${short.join('，')}';
  }

}
