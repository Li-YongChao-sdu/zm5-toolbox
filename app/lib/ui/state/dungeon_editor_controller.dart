import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../services/dungeon_catalog.dart';

/// 刷图编辑器的**唯一状态**：看哪一档、选中哪一关。
///
/// 2026-10-25 重构：这里以前还管着「表单值 / 用户改过没 / 跨次默认值同步」
/// （`values` / `_edited` / `adoptInitial` / `_applyFightDefaults` / `_syncKeys`），
/// 那套东西是「用上一次的值当默认值」的产物，会把一次选择固化成以后所有刷图的默认。
/// 现在口径改成：
///
/// * **加入方案 / 立即执行**的配置框一律从**默认值**起（`dungeonLevelDefaults` + 次数）；
/// * **编辑既有步骤**（左栏参数配置）传**落盘值**，由调用方给 `current`；
/// * 所以编辑器不需要持有任何表单值 —— 只剩"选哪一关"。
class DungeonEditorState {
  const DungeonEditorState({required this.tierIndex, required this.levelId});

  /// 当前档位下标（tabs）。
  final int tierIndex;

  /// 当前选中的关卡 id（行内 +/▶ 按钮用它取默认值）。
  final int levelId;

  DungeonEditorState copyWith({int? tierIndex, int? levelId}) =>
      DungeonEditorState(
        tierIndex: tierIndex ?? this.tierIndex,
        levelId: levelId ?? this.levelId,
      );
}

/// 编辑器的**构造输入**：一个实例 = 一份目录 + 初始选中。
///
/// 只当 `StateNotifierProvider.autoDispose.family` 的 family key 用；
/// key 取**同一实例**（编辑器 `initState` 建一次）→ 父级重建不换 key → 状态不重置，
/// 编辑器 dispose → autoDispose 回收。
class DungeonEditorConfig {
  const DungeonEditorConfig({
    required this.catalog,
    required this.selectedLevelId,
    this.initialTierIndex,
  });

  final DungeonCatalog catalog;
  final int selectedLevelId;

  /// 外部指定的初始档位下标（日常页右侧把档位条外置成二级选择器时用）；
  /// null = 按所选关卡自适应（见 `_adoptInitial`）。
  final int? initialTierIndex;
}

/// 刷图编辑器的**数据 + 行为**（与界面解耦）：档位 / 关卡选择、选中行。
///
/// 只依赖 `lib/services/` —— **不碰任何参数值**（默认值在 `dungeon_defaults.dart`，
/// 弹窗初值由调用方传 `current`）。
class DungeonEditorController extends StateNotifier<DungeonEditorState> {
  DungeonEditorController(this._cfg)
    : super(
        DungeonEditorState(
          tierIndex: _cfg.initialTierIndex ?? 0,
          levelId: _cfg.selectedLevelId,
        ),
      ) {
    final (tierIndex, levelId) = _adoptInitial();
    state = DungeonEditorState(tierIndex: tierIndex, levelId: levelId);
  }

  DungeonEditorConfig _cfg;

  /// 目录换了（存档 / 配置表更新）→ 只换目录，**不动选中的关卡**。
  void updateCatalog(DungeonCatalog catalog) {
    _cfg = DungeonEditorConfig(
      catalog: catalog,
      selectedLevelId: _cfg.selectedLevelId,
      initialTierIndex: _cfg.initialTierIndex,
    );
  }

  // ------------------------------------------------------------------ 目录读取

  /// 当前档位（tabs 用）。
  DungeonTier? get tier =>
      _cfg.catalog.tiers.isEmpty ? null : _cfg.catalog.tiers[state.tierIndex];

  /// 当前选中的关卡行。
  DungeonLevelRow? get level => _cfg.catalog.byId(state.levelId);

  /// 全部档位（tabs 顺序）。
  List<DungeonTier> get tiers => _cfg.catalog.tiers;

  /// 当前档位下的全部关卡，按显示顺序。
  List<DungeonLevelRow> get tierLevels {
    final t = tier;
    if (t == null) return const <DungeonLevelRow>[];
    return <DungeonLevelRow>[
      for (final a in t.areas)
        for (final b in a.bands) ...b.levels,
    ];
  }

  /// 「星级」列只在**当前档位里有「有星级概念」的关**（`Dungeon.getStar==1` 且
  /// `DungeonGrade` 有行）时显示 —— 噩梦/神兽森林等无星级的关不显示、也不报错。
  bool get tierHasStar => tierLevels.any((r) => r.hasStar);

  // ------------------------------------------------------------------ 行为

  /// 换档位（tabs）。
  void selectTier(int index) {
    if (index == state.tierIndex) return;
    state = state.copyWith(tierIndex: index);
  }

  /// 选一关：记下 levelId + 跟着切档位。
  ///
  /// **不再做任何参数同步**：这一关的默认值由 `dungeonLevelDefaults` /
  /// `dungeonTimesDefault` 在打开配置框时现取。
  void selectLevel(DungeonLevelRow r) {
    final ti = _cfg.catalog.tiers.indexWhere((t) => t.name == r.tierName);
    state = DungeonEditorState(
      tierIndex: ti >= 0 ? ti : state.tierIndex,
      levelId: r.id,
    );
  }

  // ------------------------------------------------------------------ 内部

  /// 按"选中关卡"把档位定位过去（外部指定档位时以它为准）。
  (int, int) _adoptInitial() {
    final ext = _cfg.initialTierIndex;
    if (ext != null && ext >= 0 && ext < _cfg.catalog.tiers.length) {
      final row = _cfg.catalog.byId(state.levelId);
      if (row != null && _tierIndexOf(row.tierName) == ext) {
        return (ext, state.levelId);
      }
      for (final a in _cfg.catalog.tiers[ext].areas) {
        for (final b in a.bands) {
          for (final r in b.levels) {
            // 默认选中看**能不能配**（硬门槛），不看今天还剩几次 —— 今天打满了
            // 也得能选中改默认值（用户 2026-10-30）。
            if (r.addable) return (ext, r.id);
          }
        }
      }
      return (ext, state.levelId);
    }
    final row = _cfg.catalog.byId(state.levelId);
    if (row != null) {
      final ti = _tierIndexOf(row.tierName);
      return (ti >= 0 ? ti : state.tierIndex, state.levelId);
    }
    // 没指定且认不出 → 取第一个"可配置"的关卡（硬门槛，同上）。
    for (var t = 0; t < _cfg.catalog.tiers.length; t++) {
      for (final a in _cfg.catalog.tiers[t].areas) {
        for (final b in a.bands) {
          for (final r in b.levels) {
            if (r.addable) return (t, r.id);
          }
        }
      }
    }
    return (state.tierIndex, state.levelId);
  }

  /// 档位名 → 下标（认不出 → -1）。
  int _tierIndexOf(String name) =>
      _cfg.catalog.tiers.indexWhere((t) => t.name == name);
}

/// 刷图编辑器的控制器 provider。
///
/// **autoDispose 是硬要求**：编辑器 dispose → 没人监听 → 状态回收（关掉再打开重来）。
/// family key = [DungeonEditorConfig]（同一实例稳定，父级重建不会换 key 重置状态）。
final dungeonEditorControllerProvider = StateNotifierProvider.autoDispose.family<
  DungeonEditorController,
  DungeonEditorState,
  DungeonEditorConfig
>((ref, config) => DungeonEditorController(config));
