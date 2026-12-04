/// 刷图目录 / 默认参数 / 双路判定 / 进图时长设置 —— UI 读取这些能力的**唯一入口**。
///
/// 实现仍留在各自原本的层（`tasks/` / `battle/`）；这里按 DEV.md §3.1 把 UI 需要的
/// 符号**转出**（薄门面），不重复实现任何逻辑（P4 单一事实源）。
///
/// UI 迁移后：（`ui/pages/daily_page.dart`、`ui/widgets/dungeon_editor.dart`）
/// 用本文件替换对 `tasks/dungeon_index.dart`、`tasks/dungeon_run.dart`、
/// `battle/dungeon_route.dart` 的直接 import。
library;

// 「这一轮的链里小怪 / boss 两边都有吗」——双路/随机房判定（dungeon_editor 用）。
export '../battle/dungeon_route.dart' show chainHasBothSides;

// 刷图编辑器分层目录（档位 ▸ 大地图 ▸ 关区 ▸ 关卡行 + `buildDungeonCatalog`）。
export '../tasks/dungeon_index.dart';

// 刷图四个参数的默认值（`dungeonFightDefaults`）+ 法宝/妖王卡次数的时长分档默认值
// （`dungeonCombatDefaults` / `dungeonCombatDefaultsFor`）+ 道具消耗清单（`kDungeonConsumables`
// / 回元露 `kRecoverConsumables` / 还魂丹 `kReviveItemId`）+ 道具栏可用性判据。
export '../tasks/dungeon_run.dart'
    show
        dungeonFightDefaults,
        dungeonCombatDefaults,
        dungeonCombatDefaultsFor,
        kDungeonConsumables,
        kRecoverConsumables,
        kReviveItemId,
        dungeonItemBarUsable,
        dungeonConsumableOptions,
        dungeonBossCardUsable,
        dungeonMagicWeaponUsable,
        dungeonTowerCountdown;
