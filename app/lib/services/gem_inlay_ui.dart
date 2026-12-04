/// 宝石镶嵌配置面板的**只读门面**（A7：`ui/` 不得 import 具体任务实现）。
///
/// 编辑器只需要模式常量与 12 类宝石表；这里按名转出，UI 不直接依赖
/// `tasks/gem_inlay.dart`。
library;

export '../domain/gem.dart'
    show GemType, gemTypeOfAttr, kGemDisplayOrder, kGemTypes;
export '../tasks/gem_inlay.dart'
    show
        kGemInlayModeCustom,
        kGemInlayModeHighPower,
        kGemInlayModeKey,
        kGemInlayModeLabel,
        kGemInlayModes,
        kGemInlayTypesKey;

/// 自选类型首次打开的默认勾选：攻 / 爆 / 幸 / 闪 / 生命 / 魔法。
const Set<String> kGemInlayDefaultTypes = <String>{
  'atk',
  'critical',
  'lucky',
  'dodge',
  'hpMax',
  'mpMax',
};
