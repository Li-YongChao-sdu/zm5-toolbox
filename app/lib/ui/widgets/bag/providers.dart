part of 'pane.dart';

/// 「背包 / 仓库操作」服务（P4：UI 只经这个 provider 取，测试可 override 注入）。
final bagOpsProvider = Provider<BagOps>((ref) {
  final rt = ref.watch(runtimeProvider);
  return BagOps(registry: rt.registry, repos: rt.repos, clock: rt.clock);
});

/// 道具可见性判断所需的 `Prop` 热表（官方 `MenuManager.as:431-473`）。
/// 生产读 `rt.gameInfo.table('Prop')`；测试 override 注入固定表。
final bagPropTableProvider = Provider<Object?>(
  (ref) => ref.watch(runtimeProvider).gameInfo.table('Prop'),
);

/// `Common` 热表（取 `equLevelSell`：装备达此等级不可出售，官方 `MenuManager.as:449`）。
final bagCommonTableProvider = Provider<Object?>(
  (ref) => ref.watch(runtimeProvider).gameInfo.table('Common'),
);

/// 背包页控制器（P3：数据 + 行为从 `State` 抽出来，widget 只 watch 它）。
///
/// **autoDispose 是硬要求**：状态跟随页面生灭 —— 离开背包页再回来，
/// 搜索词 / 多选都不残留（与旧 `State.dispose()` 清空一致）。非 autoDispose 会让
/// 这些状态**跨页面残留** —— 那是行为改变。
///
/// 两个热表传**读取器**而不是值：热表可能被线上快照中途替换
/// （`GameInfoService.check()` → `_tables[name] = t`），保持旧代码「每次现读」。
final bagControllerProvider =
    StateNotifierProvider.autoDispose<BagController, BagState>((ref) {
  return BagController(
    ops: ref.read(bagOpsProvider),
    propTable: () => ref.read(bagPropTableProvider),
    commonTable: () => ref.read(bagCommonTableProvider),
    log: ref.read(runtimeProvider).log,
  );
});
