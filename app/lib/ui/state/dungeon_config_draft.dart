import '../../tasks/task.dart';

/// **打图配置对话框的草稿状态**（与界面无关）。
///
/// 只做两件事：
/// * 保存正在编辑的临时值（关闭/取消不落盘）；
/// * 选图键（刷图的 `mid` / 活动 boss 的 `nightmare`）变了 → 给没改过的
///   刷图时间/抖动、法宝/妖王卡次数换新关默认值。
///
/// **打开时不再用现算默认值覆盖初值**：初值（`values`）在进弹窗前就已经按
/// 「当前启用的默认值模板」填好了（`TaskInfo.params` 的 `def`），这里再算一遍
/// 会把模板里的值冲掉（用户 2026-10-29 报的 bug：模板设了 5 秒，弹窗还是 144）。
class DungeonConfigDraft {
  DungeonConfigDraft({
    required this.params,
    required this.values,
    this.spec,
  });

  final List<TaskParam> params;

  /// 表单工作副本（由对话框外壳持有，本类就地改）。
  final Map<String, Object?> values;

  final DungeonConfigSpec? spec;

  /// 用户手动改过的同步键（刷图时间 / 时间抖动 / 法宝与妖王卡次数）。
  final Set<String> _edited = <String>{};

  /// 写一个值。选图键变了 → 重新同步默认值。
  void setValue(String key, Object? value) {
    values[key] = value;
    final s = spec;
    if (s == null) return;
    if (s.syncKeys.contains(key)) _edited.add(key);
    if (key == s.selectionKey) _syncDefaults();
  }

  void _syncDefaults() => _applySynced(_edited);

  /// 给 [skip] 之外的同步键换默认值。
  ///
  /// 时间/抖动来自 `defaultsFor`，法宝/妖王卡次数来自 `combatDefaultsFor`；
  /// 对应回调为 null（该任务不按图分档）→ 这个键保持现状。
  void _applySynced(Set<String> skip) {
    final s = spec;
    if (s == null) return;
    final mid = s.midOf(values);
    if (mid <= 0) return;
    final fight = s.defaultsFor?.call(mid);
    final combat = s.combatDefaultsFor?.call(mid);
    for (final key in s.syncKeys) {
      if (skip.contains(key)) continue;
      final v = switch (key) {
        'clearSec' => fight?.sec,
        'jitterSec' => fight?.jitterSec,
        'useMagicWeaponCnt' => combat?.magicBase,
        'useMagicWeaponCntJitter' => combat?.magicJitter,
        'useBossCardCnt' => combat?.bossBase,
        'useBossCardCntJitter' => combat?.bossJitter,
        _ => null,
      };
      if (v != null) values[key] = v;
    }
  }

  bool visible(TaskParam p) => p.visibleWhen?.call(values) ?? true;

  /// 当前看得见的参数（保持声明顺序）。
  List<TaskParam> get visibleParams => <TaskParam>[
        for (final p in params)
          if (visible(p)) p,
      ];
}
