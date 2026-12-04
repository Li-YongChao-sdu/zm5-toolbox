part of 'editor.dart';

// ------------------------------------------------------------------ 关卡表

/// 关卡表格（表头 + 当前档位的关卡列表 / 搜索结果 + 档位任务行）。
extension _LevelTable on _DungeonRunEditorState {
  /// 「关卡」列 flex：给行内按钮腾位子（5 → 4）。
  int get _nameFlex => 4;

  /// 「状态」列 flex：与 [_nameFlex] 同理（7 → 6）。
  int get _statusFlex => 6;

  /// 「操作」列的**固定宽度**：两个 26 见方的图标按钮 + 一个 [Gaps.iconGroup] 间距
  /// （与 `task_row.dart::kTaskOpsWidth` 同一套算法，少一个 ⓘ）。
  /// 固定宽而不是 flex：窄栏下 flex 2 压不住两个按钮，行会被撑爆。
  /// **只配置形态**只有一枚按钮，宽度同步收窄。
  double get _opsWidth => _configOnly ? 26 : 26 * 2 + Gaps.iconGroup;

  /// 只配置形态（默认值模板页）：行内只有一枚「配置」按钮。
  bool get _configOnly => widget.submitKinds.contains(DungeonEditorSubmit.configure);

  /// 本次执行的四态（**唯一来源** = `RunService.control`，由宿主传入）。
  RunControl get _control => widget.control;

  /// 这一行的脸：本次执行正是它 → `stop/stopping`；否则按「本行能不能跑」定
  /// `run/disabled`（**不可执行的行即使没人在跑也不能点**，与改动前一致）。
  RunButtonFace _faceFor({
    int? mid,
    String taskType = '',
    required bool runnable,
  }) {
    final f = _control.faceOf(mid: mid, taskType: taskType);
    if (f == RunButtonFace.run) return runnable ? f : RunButtonFace.disabled;
    return f;
  }

  /// 行内「运行 / 停止」按钮：四处执行入口同一套脸（方案头 / 任务行 / 关卡行 / 档位任务行）。
  ///
  /// 停止统一走 `RunService.stop()`（全局一个口子）；停止语义由任务自己实现
  /// （这一轮跑完就停；普通关立刻退地图）。
  Widget _runButton(
    BuildContext context, {
    Key? key,
    required RunButtonFace face,
    required String runTooltip,
    required VoidCallback? onRun,
  }) {
    final control = _control;
    return zm5IconButton(
      key: key,
      // 置灰时 tooltip 写清原因：本行不能跑 → 本行原因；别处/后台在跑 → 那句。
      tooltip: switch (face) {
        RunButtonFace.run => runTooltip,
        RunButtonFace.stop => control.stopTooltip,
        RunButtonFace.stopping => '正在停止…',
        RunButtonFace.disabled =>
          onRun == null ? runTooltip : control.disabledTooltip,
      },
      icon: (face == RunButtonFace.stop || face == RunButtonFace.stopping)
          ? Icons.stop
          : Icons.play_arrow,
      color: face == RunButtonFace.stop ? context.zc.danger : null,
      onPressed: switch (face) {
        RunButtonFace.run => onRun,
        RunButtonFace.stop => widget.onStop,
        RunButtonFace.stopping || RunButtonFace.disabled => null,
      },
    );
  }

  Widget _table(BuildContext context) {
    final searching = _search.text.trim().isNotEmpty;
    final rows = searching ? _searchResults : <DungeonLevelRow>[];
    // 搜索形态下任务行也参与（标题含关键词才出现，跟在关卡结果后面）。
    final q = _search.text.trim().toLowerCase();
    final taskHits = <Widget>[
      if (searching)
        for (final t in widget.tierTasks)
          if (t.title.toLowerCase().contains(q)) _taskRow(context, t),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 表头（右侧：**共用**搜索入口 `SearchEntry`，只搜当前档位）。
        //
        // **整行高度钉死 `Rows.tabRow`**：搜索框自己压进这一行里（`SearchEntry` 的
        // `kSearchEntryHeight` = 26），展开不把表头与下面的关卡列表顶开
        // （用户 2026-10-14）；与日常页 tab 行、背包分类行是**同一份控件**。
        SizedBox(
          key: const ValueKey<String>('dungeon-table-head'),
          height: _tabRowH,
          child: Padding(
            padding: const EdgeInsets.only(left: 10, right: Gaps.xs),
            child: Row(
              children: [
                _h('关卡', flex: _nameFlex),
                if (_c.tierHasStar) _h('星级', flex: 2),
                // 「今日」列已删除：省下的宽度全给「状态」，原因提示不再被截断。
                if (widget.showStatusColumn) _h('状态', flex: _statusFlex),
                // 「操作」列表头（宽度与行内按钮格一致，列才对齐）。
                SizedBox(
                    width: _opsWidth,
                    child: Text('操作',
                        style: TextStyle(
                            fontSize: _cellFont,
                            color: context.zc.muted,
                            fontWeight: FontWeight.w500)),
                  ),
                SearchEntry(
                  keyPrefix: 'dungeon',
                  hint: '搜索关卡/大地图',
                  // 收起态的 tooltip 说清**只搜当前档位**（换档会清词）。
                  tooltip: '搜索关卡（本档位）',
                  controller: _search,
                  open: _searching,
                  onOpenChanged: _setSearching,
                  onChanged: (_) => _refreshSearch(),
                ),
              ],
            ),
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: searching
              ? (rows.isEmpty && taskHits.isEmpty
                  ? _empty('没有匹配「${_search.text.trim()}」的关卡',
                      icon: Icons.search_off)
                  : ListView(
                      // 安卓 edge-to-edge 下不写 padding 会自动补状态栏 / 手势条高度，
                      // 表头下面就会出现一块大空白（用户 2026-10-19 的截图）。
                      padding: EdgeInsets.zero,
                      children: <Widget>[
                        for (final r in rows) _rowTile(context, r, searching: true),
                        ...taskHits,
                      ],
                    ))
              : _tierTable(context),
        ),
      ],
    );
  }

  /// 变体二：**一张表滚完整个档位** —— 大地图做一个小标题（12px 灰字 + 已通进度），
  /// 不再画关区线，只在自己的两组之间留 2px 间距。
  ///
  /// 档位下挂了独立任务（如「天树王」档的噩梦天树王）→ 关卡表**末尾**追加
  /// 「任务」小节 + 任务特殊行（`_taskRow`）—— 不再像旧版在编辑器下面拼一张
  /// 独立任务表（用户 2026-10-22 拆掉）。
  Widget _tierTable(BuildContext context) {
    final tier = _c.tier;
    if (tier == null || tier.areas.isEmpty) {
      if (widget.tierTasks.isEmpty) return _empty('这里没有关卡');
      return ListView(padding: EdgeInsets.zero, children: <Widget>[
        _taskSectionHeader(),
        for (final t in widget.tierTasks) _taskRow(context, t),
      ]);
    }
    final children = <Widget>[];
    for (final area in tier.areas) {
      final done = area.bands.fold<int>(0, (n, b) => n + b.levels.where((r) => r.passed).length);
      children.add(_areaHeader(context, area, done));
      var first = true;
      for (final band in area.bands) {
        if (!first) children.add(const SizedBox(height: 2));
        first = false;
        for (final r in band.levels) {
          children.add(_rowTile(context, r));
        }
      }
    }
    if (widget.tierTasks.isNotEmpty) {
      children.add(_taskSectionHeader());
      for (final t in widget.tierTasks) {
        children.add(_taskRow(context, t));
      }
    }
    // 同上：ListView 不写 padding 会自动补系统栏高度；关卡表必须显式清零。
    return ListView(padding: EdgeInsets.zero, children: children);
  }

  /// 任务小节标题（与关区标题 [_areaHeader] 同款几何）。
  Widget _taskSectionHeader() => Padding(
        padding: widget.compact
            ? const EdgeInsets.fromLTRB(10, 2, 10, 1)
            : const EdgeInsets.fromLTRB(10, 7, 10, 3),
        child: const SectionHeader('任务'),
      );

  Widget _areaHeader(BuildContext context, DungeonAreaGroup area, int done) => Padding(
        padding: widget.compact
            ? const EdgeInsets.fromLTRB(10, 2, 10, 1)
            : const EdgeInsets.fromLTRB(10, 7, 10, 3),
        child: SectionHeader(
          area.name,
          trailing: Text(
            '已通 $done/${area.levelCount}',
            style: TextStyle(fontSize: Zm5Text.micro, color: context.zc.muted),
          ),
        ),
      );

  /// 表格列头：与 `dataTableTheme.headingTextStyle`（12 / w600 / 灰）同一口径。
  Widget _h(String text, {int flex = 1}) => Expanded(
        flex: flex,
        child: Text(text,
            style: TextStyle(
                fontSize: _cellFont,
                color: context.zc.muted,
                fontWeight: FontWeight.w500)),
      );

  Widget _rowTile(BuildContext context, DungeonLevelRow r, {bool searching = false}) {
    final on = r.id == _s.levelId;
    // 名字跟着**硬门槛**变灰：今天次数打完不影响配置，不该整行看着像"废了"。
    final color = r.addable ? null : context.zc.muted;
    // **状态列固定单行**：长原因（「需 36 级；阵容不足 3 只」这类）在手机上
    // 会把一行撑成三四行。超长只省略，全文进 Tooltip（用户 2026-10-19）。
    final statusText = r.selectable
        ? (r.dailyText == '—' ? '可刷' : '可刷 · ${r.dailyText}')
        : r.disabledReason;
    final statusStyle = TextStyle(
      fontSize: _cellFont,
      color: r.selectable ? context.zc.ok : context.zc.warn,
    );
    // 手机（<600dp）状态列固定单行；桌面保持原来的可换行形态（Windows 不受影响）。
    final compact = MediaQuery.sizeOf(context).width < kCompactMaxWidth;
    final statusCell = Text(
      statusText,
      maxLines: compact ? 1 : null,
      overflow: TextOverflow.ellipsis,
      style: statusStyle,
    );
    return InkWell(
      onTap: r.addable ? () => _pick(r) : null,
      child: Container(
        padding: EdgeInsets.fromLTRB(10, _rowPadY, 10, _rowPadY),
        decoration: BoxDecoration(
          color: on ? context.zc.info.withValues(alpha: 0.10) : null,
          border: Border(
            left: BorderSide(
              width: 3,
              color: on ? context.zc.info : Colors.transparent,
            ),
          ),
        ),
        child: Row(
          children: [
            Expanded(
              flex: _nameFlex,
              child: Row(
                children: [
                  if (searching)
                    Text('${r.tierName} · ${r.areaName} › ',
                        style: TextStyle(fontSize: Zm5Text.micro, color: context.zc.muted)),
                  Flexible(
                    child: Text(r.name,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: _nameFont,
                            color: color,
                            fontWeight: on ? FontWeight.w500 : null)),
                  ),
                  if (r.passed) ...[
                    const SizedBox(width: 6),
                    Icon(Icons.check, size: 13, color: context.zc.ok),
                  ],
                ],
              ),
            ),
            if (_c.tierHasStar)
              Expanded(
                  flex: 2,
                  child: Text(_starsText(r.star),
                      style: TextStyle(fontSize: _cellFont, color: color))),
            if (widget.showStatusColumn)
              Expanded(
                flex: _statusFlex,
                child: compact
                    ? Tooltip(message: statusText, child: statusCell)
                    : statusCell,
              ),
            // **行内加/跑按钮**：与任务表 `DailyTaskRow` 同款的 + / ▶。
            // 点先把这一关选上，再弹配置对话框（**从默认值起**，见 `actions.dart`）。
            // **两个按钮判据不同**（用户 2026-10-30）：
            //   +  = 配置行为 → 只看硬门槛（今天次数打完也能配，明天跑）；
            //   ▶  = 本次运行 → 还要今天真能打（次数 / 宝箱）。
            SizedBox(
                width: _opsWidth,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: _configOnly
                      ? <Widget>[
                          // **只配置形态**（默认值模板页）：一枚「配置」按钮
                          // （内置模板同样显示「配置」，只是点开后只读）。
                          zm5IconButton(
                            key: ValueKey<String>('dungeon-row-config-${r.id}'),
                            tooltip: '配置',
                            icon: Zm5Icons.settings,
                            onPressed: () {
                              _pick(r);
                              _openConfigDialog(r, DungeonEditorSubmit.configure);
                            },
                          ),
                        ]
                      : <Widget>[
                          zm5IconButton(
                            key: ValueKey<String>('dungeon-row-add-${r.id}'),
                            tooltip: r.addable
                                ? '加入方案'
                                : '现在不能配置 —— ${r.gateReason}',
                            icon: Icons.add,
                            onPressed: r.addable
                                ? () {
                                    _pick(r);
                                    _openConfigDialog(r, DungeonEditorSubmit.add);
                                  }
                                : null,
                          ),
                          const SizedBox(width: Gaps.iconGroup),
                          // 运行 / 停止（同一枚按钮换脸）：这一关在跑 → ⏹ 红；
                          // 别的关 / 别的任务在跑 → ▶ 灰（原因写进 tooltip）。
                          _runButton(
                            context,
                            key: ValueKey<String>('dungeon-row-run-${r.id}'),
                            face: _faceFor(mid: r.id, runnable: r.selectable),
                            runTooltip: r.selectable
                                ? '本次运行'
                                : '现在不能运行 —— ${r.disabledReason}',
                            onRun: r.selectable
                                ? () {
                                    _pick(r);
                                    _openConfigDialog(r, DungeonEditorSubmit.run);
                                  }
                                : null,
                          ),
                        ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// **任务特殊行**（档位下挂的独立任务，如「天树王」档的噩梦天树王）：
  /// 左 3px 竖条用任务主题色 + 名字（`titleOverride` 优先）+ 状态文案 + 同款 +/▶。
  ///
  /// 与关卡行的区别：**不参与关卡选中**（点击不调 `_pick`）、没有星级格、
  /// 按钮走宿主回调（`onTaskAdd` / `onTaskRun`，自带参数弹窗）。
  Widget _taskRow(BuildContext context, DailyTaskInfo info) {
    final zc = context.zc;
    // 宿主给了引擎 + 上下文 → 现算四态；没给就不表态（只渲染名字与按钮）。
    final eval = (widget.taskEngine != null && widget.taskCtx != null)
        ? widget.taskEngine!.evaluate(info, widget.taskCtx!)
        : ExecutabilityResult.success;
    final state = eval.state;
    // 竖条 / 状态文字同一来源（`task_row.dart` 的同款映射）：
    // 可执行=绿、已完成=蓝、待完成=黄、不可执行=红。
    final stateColor = switch (state) {
      ExecState.completed => zc.info,
      ExecState.pending => zc.warn,
      ExecState.executable => zc.ok,
      ExecState.blocked => zc.danger,
    };
    // 与任务表 `DailyTaskRow` 同口径：支持候领/循环的任务，待完成时也可运行。
    final backgroundCapable = info.background != TaskBackgroundMode.none;
    final pendingRunnable = state == ExecState.pending && backgroundCapable;
    final runnable =
        (state == ExecState.executable || pendingRunnable) &&
        widget.onTaskRun != null;
    final reason = eval.reasons.isNotEmpty
        ? eval.reasons.join('；')
        : (eval.pending ? eval.suffix : '');
    final compact = MediaQuery.sizeOf(context).width < kCompactMaxWidth;
    final statusText = eval.chipText;
    return Container(
      key: ValueKey<String>('dungeon-task-row-${info.type}'),
      decoration: BoxDecoration(
        border: Border(
          // 只配置形态没有「今天能不能跑」这回事 → 不画状态竖条。
          left: BorderSide(
            width: 3,
            color: _configOnly ? Colors.transparent : stateColor,
          ),
        ),
      ),
      padding: EdgeInsets.fromLTRB(9, _rowPadY, 10, _rowPadY),
      child: Row(
        children: [
          Expanded(
            flex: _nameFlex,
            child: Text(
              eval.titleOverride ?? info.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: _nameFont,
                fontWeight: FontWeight.w500,
                color: _configOnly || state == ExecState.executable
                    ? null
                    : zc.muted,
              ),
            ),
          ),
          if (widget.showStatusColumn)
            Expanded(
              flex: _statusFlex,
              child: Text(
                statusText,
                maxLines: compact ? 1 : null,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: _cellFont, color: stateColor),
              ),
            ),
          SizedBox(
              width: _opsWidth,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: _configOnly
                    ? <Widget>[
                        zm5IconButton(
                          key: ValueKey<String>('dungeon-task-config-${info.type}'),
                          tooltip: '配置',
                          icon: Zm5Icons.settings,
                          onPressed: widget.onTaskConfigure == null
                              ? null
                              : () => widget.onTaskConfigure!(info),
                        ),
                      ]
                    : <Widget>[
                        zm5IconButton(
                          key: ValueKey<String>('dungeon-task-add-${info.type}'),
                          tooltip: '加入方案',
                          icon: Icons.add,
                          onPressed: widget.onTaskAdd == null
                              ? null
                              : () => widget.onTaskAdd!(info),
                        ),
                        const SizedBox(width: Gaps.iconGroup),
                        _runButton(
                          context,
                          key: ValueKey<String>('dungeon-task-run-${info.type}'),
                          face: _faceFor(
                              taskType: info.type, runnable: runnable),
                          // 置灰时 tooltip 写清原因（UI-STYLE §图标按钮）。
                          runTooltip: runnable
                              ? '运行一次'
                              : '现在不能运行 —— ${reason.isEmpty ? '条件没满足' : reason}',
                          onRun: runnable ? () => widget.onTaskRun!(info) : null,
                        ),
                      ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _empty(String msg, {IconData icon = Icons.inbox_outlined}) =>
      EmptyState(message: msg, icon: icon);
}
