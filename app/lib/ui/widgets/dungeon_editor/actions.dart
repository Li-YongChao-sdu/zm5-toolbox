part of 'editor.dart';

// -------------------------------------------------------------------- 配置弹窗

/// 行内「+/▶」→ 弹配置对话框 → 提交。
///
/// **默认值口径**（2026-10-25 重构，用户拍板）：
/// * 弹窗初值 = **这一关的默认值**（`TaskInfo.params` 的 `def`，由
///   `dungeonLevelDefaults` + `dungeonTimesDefault` 给出，`configFor(mid)` 现算）；
/// * 只把「这一行是哪一关」带进 `current`（`mid` 是隐藏键，保证返回时带上）；
/// * **不写回任何常驻表单** —— 以前这里把本次结果写回 `_c.values`，于是"这一次选的"
///   会变成"以后所有刷图的默认值"（用户 2026-10-25 报的 bug）。
extension _Actions on _DungeonRunEditorState {
  String _submitLabel(DungeonEditorSubmit kind) => switch (kind) {
    DungeonEditorSubmit.add => '加入方案',
    DungeonEditorSubmit.run => '本次运行',
    DungeonEditorSubmit.configure => '配置',
  };

  Future<void> _openConfigDialog(
    DungeonLevelRow lv,
    DungeonEditorSubmit kind,
  ) async {
    // 按**这一关**现取 schema + 上下文：默认值（时间/抖动/战绩/次数）都跟着关卡走。
    final cfg = widget.configFor(lv.id);
    final isConfigure = kind == DungeonEditorSubmit.configure;
    // 只配置形态：弹窗按「这一关已存的值」起（内置模板 = 任务原本默认值，传 null）。
    final stored = isConfigure
        ? (widget.currentFor?.call(lv.id) ?? const <String, Object?>{})
        : const <String, Object?>{};
    // 关卡由这一行决定 → 永远把 `mid` 带上（可见性 / 联动默认值都按它算）。
    final current = <String, Object?>{...stored, 'mid': lv.id};
    final r = await showDungeonSettingsDialog(
      context,
      info: cfg.info,
      mode: kind == DungeonEditorSubmit.run
          ? ParamDialogMode.run
          : ParamDialogMode.add,
      current: current,
      ctx: cfg.ctx,
      // 关卡由这一行决定，对话框里不重复显示（但返回时要原样带上）。
      hiddenKeys: const <String>{'mid'},
      title: '${lv.name} · ${lv.tierName} · ${_submitLabel(kind)}',
      okLabel: _submitLabel(kind),
      readOnly: widget.readOnly,
    );
    if (r == null) return;
    // add / run 模式弹窗返回的是**完整一份参数**（schema 里所有可见键 + 隐藏键），
    // 直接提交即可；`mid` 再兜一次，确保关卡不会丢。
    // configure：同样返回完整一份参数，宿主写回模板该关卡档（`mid` 由关卡决定）。
    widget.onSubmit(<String, Object?>{...r, 'mid': lv.id}, kind);
  }
}
