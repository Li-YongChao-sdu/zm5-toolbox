import 'stock.dart';

/// **一次 run 内的取料账本**（2026-11-06；2026-11-07 接线；2026-11-08 修双计）。
///
/// 为什么需要它：`warehouseToBag` 是发包，镜像要等回包才更新。同一个 run 里
/// 连续两步都要用同一种材料时：
///
/// 1. 第一步搬了 10 个强化石进背包；
/// 2. 第二步再读镜像 —— **回包没到的那一段**背包还是旧数、仓库也还是旧数；
/// 3. 于是又排一次"搬 10 个"，服务端第二次可能直接拒（背包里的已经算过了）。
///
/// 账本只做一件事：**把回包尚未落地的搬运量记在内存里**，读的时候
/// 「背包 + 已搬入」「仓库 − 已搬出」，总量不变、不重复搬。run 结束以镜像为准。
///
/// ## 2026-11-08 修「账本双计」
///
/// 生产链路里 `TaskContext.request` 是 `await` 的，而 `RequestGate.onResponse`
/// **同步**调 `SaveState.applyResponse` → `applyWarehouseDelta` 已经把镜像的
/// 仓库减、背包加。也就是说 `takeFromWarehouse` 拿到成功回包时，镜像**已经是新的**了。
/// 老实现还在这里无条件 `recordMove`，于是 `Stock` 又给背包加了一遍：
/// 「背包 + 仓库」合计碰巧仍对（判"够"是绿的），但 `planSpend` 算搬几个用的
/// 「需要 − 背包已有」里的"背包已有"虚高 → 少取 → 兑换包数量大于服务端实有数，
/// 真服连回两次「道具数量不足」（装备进阶 1.85.0 实测）。
///
/// 现在账本分两本：
/// * [_moved]：全程净搬运，**只给白名单 / 日志 / 「这次取过没」用**；
/// * [_inFlight]：回包**尚未**落地的补偿量，`Stock`（[movedIn]）只读这一本。
///
/// 生产调用点（`bag_warehouse_helper.dart`）一律带 `mirrored: true` —— 回包已落地，
/// 只记 [_moved]，不进补偿；单测里的假 request 不改镜像，用默认 `mirrored: false`
/// 就能继续验证「回包没到」那段补偿。
///
/// **只管记账，不管读数**：读数是 [Stock] 的事（`Stock.of(..., ledger: ...)`）。
/// 以前这里还带一个 `Stock get stock` 视图，等于第二份"怎么数"的实现 —— 已删。
class RunLedger implements MoveLedger {
  /// `itemId → 本次 run 已从仓库搬进背包的量`（**净额**，可负，全程累计）。
  final Map<String, int> _moved = <String, int>{};

  /// `itemId → 回包还没落到镜像的补偿量`（`Stock` 只读这一本）。
  final Map<String, int> _inFlight = <String, int>{};

  @override
  int movedIn(String itemId) => _inFlight[itemId] ?? 0;

  /// 经手过的 id（正数 = 净搬进背包，负数 = 净存进仓库）。
  Iterable<String> get ids => _moved.keys;

  /// 记账：这次成功搬了多少（**只在服务端回包成功之后调**）。
  ///
  /// [mirrored] = 回包已经并进镜像（生产恒 true）→ 只留全程账，不再补偿 [Stock]；
  /// 传 false 表示"回包还没到"，这一段才需要临时补在背包上。
  void recordMove(String itemId, int count, {bool mirrored = false}) {
    if (count <= 0) return;
    _moved[itemId] = (_moved[itemId] ?? 0) + count;
    if (mirrored) return;
    final next = (_inFlight[itemId] ?? 0) + count;
    if (next == 0) {
      _inFlight.remove(itemId);
    } else {
      _inFlight[itemId] = next;
    }
  }

  /// **反向记账**：这次成功**存进仓库**多少（背包 −、仓库 +）。
  ///
  /// 为什么需要：`bagToWarehouse` 也是发包，镜像要等回包。同一个 run 里
  /// "先取料、后腾位"时，若账本只记取不记存，读出来会是
  /// 「背包虚高、仓库虚低」→ 后续少搬或误判"够了"（2026-11-08 补）。
  /// 回包已落地时同样必须带 `mirrored: true`，否则和取料方向一样会双计。
  ///
  /// 数值是**净额**（可正可负）：[movedIn] 返回正数 = 净搬进背包。
  void recordStore(String itemId, int count, {bool mirrored = false}) {
    if (count <= 0) return;
    final next = (_moved[itemId] ?? 0) - count;
    if (next == 0) {
      _moved.remove(itemId);
    } else {
      _moved[itemId] = next;
    }
    if (mirrored) return;
    final pending = (_inFlight[itemId] ?? 0) - count;
    if (pending == 0) {
      _inFlight.remove(itemId);
    } else {
      _inFlight[itemId] = pending;
    }
  }

  /// 回包落地后冲销全部在途补偿（给未来"回包异步"的调用方留的收口）。
  ///
  /// 生产链路用 `mirrored: true` 已经不会留下在途量；这一把是安全阀：
  /// 任何时候确认镜像已是最新，调它就不会再有第二份背包数。
  void settleMirror() => _inFlight.clear();

  /// 本次 run 已搬过的量（日志 / 自检 / 白名单用）。
  Map<String, int> get moved => Map<String, int>.unmodifiable(_moved);

  /// 清空（换账号 / 换步骤时用；正常一次 run 结束就丢掉整个对象）。
  void clear() {
    _moved.clear();
    _inFlight.clear();
  }
}
