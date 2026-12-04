import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/services/dungeon_catalog.dart';
import 'package:zm5/ui/state/dungeon_editor_controller.dart';

/// 刷图编辑器控制器**直接单测** —— 2026-10-25 重构后它只剩「看哪一档、选哪一关」。
///
/// 参数值 / 默认值 / "用户改过没" 全部搬走了：
/// * 默认值 = `dungeon_defaults.dart` 的 `DungeonLevelDefaults`（见
///   `test/tasks/dungeon_defaults_test.dart`）；
/// * 弹窗初值 = 调用方传 `current`（`{}` = 默认值，落盘 map = 编辑既有步骤）；
/// * 所以这里只测选择行为，**不再测任何 values**。
void main() {
  DungeonLevelRow row(
    int id,
    String name, {
    required String tier,
    required String area,
    required int band,
    String reason = '',
    bool hasStar = false,
  }) => DungeonLevelRow(
    id: id,
    name: name,
    tierName: tier,
    areaName: area,
    band: band,
    needLevel: 1,
    prevText: '—',
    dailyText: '—',
    disabledReason: reason,
    hasStar: hasStar,
  );

  /// 普通档（关 1 / 2 / 4，其中 2 置灰）+ 精英档（关 30010）。
  DungeonCatalog catalog() {
    final normal = DungeonTier(name: '普通', difficult: 0);
    final a1 = DungeonAreaGroup(name: '瑶池仙境', bandFrom: 1, bandTo: 1);
    a1.bands.add(
      DungeonBand(1)..levels.addAll(<DungeonLevelRow>[
        row(1, '碧玉径', tier: '普通', area: '瑶池仙境', band: 1, hasStar: true),
        row(2, '邀月廊', tier: '普通', area: '瑶池仙境', band: 1, reason: '需 5 级'),
        row(4, '护城弱水', tier: '普通', area: '瑶池仙境', band: 1),
      ]),
    );
    normal.areas.add(a1);

    final elite = DungeonTier(name: '精英', difficult: 1);
    final e1 = DungeonAreaGroup(name: '瑶池仙境', bandFrom: 1, bandTo: 1);
    e1.bands.add(
      DungeonBand(1)..levels.add(
        row(30010, '碧玉径', tier: '精英', area: '瑶池仙境', band: 1),
      ),
    );
    elite.areas.add(e1);
    return DungeonCatalog(<DungeonTier>[normal, elite]);
  }

  DungeonEditorController make({
    DungeonCatalog? cat,
    int selected = 1,
    int? tierIndex,
  }) => DungeonEditorController(
    DungeonEditorConfig(
      catalog: cat ?? catalog(),
      selectedLevelId: selected,
      initialTierIndex: tierIndex,
    ),
  );

  test('初始：按 selected 定位到对应档位与关卡', () {
    final c = make(selected: 1);
    expect(c.tier?.name, '普通');
    expect(c.level?.id, 1);
  });

  test('初始：selected 认不出（0）→ 取第一个「可刷」的关', () {
    final c = make(selected: 0);
    expect(c.level?.id, 1, reason: '第 1 关可刷，第 2 关置灰不选');
  });

  test('初始：外部指定档位（右栏二级选择器）→ 档位以它为准', () {
    final c = make(selected: 1, tierIndex: 1);
    expect(c.tier?.name, '精英');
    expect(c.level?.id, 30010, reason: '这一档里第一个可刷的关');
  });

  test('selectTier：换档只动档位下标，选中关卡不变', () {
    final c = make(selected: 1);
    c.selectTier(1);
    expect(c.state.tierIndex, 1);
    expect(c.state.levelId, 1, reason: '关卡由用户点行决定，换 tab 不替用户选');
  });

  test('selectLevel：记下关卡并同步档位', () {
    final c = make(selected: 1);
    final elite = c.tiers[1].areas.first.bands.first.levels.first;
    c.selectLevel(elite);
    expect(c.state.levelId, 30010);
    expect(c.state.tierIndex, 1);
    expect(c.level?.name, '碧玉径');
  });

  test('tierLevels / tierHasStar：按当前档位派生', () {
    final c = make(selected: 1);
    expect(c.tierLevels.map((r) => r.id), <int>[1, 2, 4]);
    expect(c.tierHasStar, isTrue);
    c.selectTier(1);
    expect(c.tierLevels.map((r) => r.id), <int>[30010]);
    expect(c.tierHasStar, isFalse, reason: '精英档没标星级概念');
  });

  test('updateCatalog：换目录不动选中的关卡', () {
    final c = make(selected: 1);
    c.updateCatalog(catalog());
    expect(c.state.levelId, 1);
    expect(c.level?.id, 1);
  });
}
