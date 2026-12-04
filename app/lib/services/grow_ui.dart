/// 养成族任务配置面板（`ui/widgets/grow/`）的**只读门面**。
///
/// 为什么要有这个文件：架构断言 A7 —— `ui/` 不得 import 具体任务实现
/// （`tasks/` 只放行 `task.dart` / `registry.dart`）。养成面板要读的
/// 「配方能不能合」都在 `tasks/grow/` 下，这里把它们**按名转出**给 UI；
/// UI 只认这份门面。
///
/// 2026-11-07 二次拆分后，养成任务一步一条、参数都是普通表单项，只剩
/// 「炼丹炉 · 合成」还需要专用面板（`stove_editor.dart`）。
///
/// 本文件**不加任何逻辑**（服务层只做门面，见 `services/dungeon_item_ui.dart` 同款规矩）。
library;

export '../domain/exchange_index.dart' show PropExchangeIndex;
export '../domain/mechanics/stove_catalog.dart'
    show ComposeKind, ComposeRecipe, StoveCatalog;
export '../tasks/grow/grow_config.dart'
    show
        GrowConfig,
        GrowLog,
        GrowScopeOption,
        GrowStep,
        kGrowGemKeepKey,
        kGrowListsKey,
        kGrowMaxOpsPerStep,
        kGrowOptionsKey,
        kGrowRecipesKey,
        kGrowScopeKey,
        kGrowStepsKey;
export '../tasks/grow/stove_compose.dart'
    show
        kStoveModeCount,
        kStoveModeGem,
        kStoveModeLabel,
        kStoveModePill,
        kStoveModeStove3,
        kStoveModes,
        kStoveTabs,
        recipeCanExchange,
        recipeExchangeCovers,
        recipeReadyNow,
        recipeTimesWithExchange;
