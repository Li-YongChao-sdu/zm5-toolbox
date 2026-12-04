part of 'pane.dart';

/// 「物品」tab：二级分类 tab + 搜索 + 物品表 + 分类/条目工具。
///
/// 行为（搜索 / 多选 / 勾选 / 道具动作）都在 [BagController] 里 —— 这里只渲染，
/// 状态从 `ref.watch(bagControllerProvider)` 传进来，所以**没有 `setState`**。
extension _BagItems on _BagPaneState {
  Widget _buildItemsTab(Account a, SlotInfo slot, BagState st) {
    // 二级分类下标在 `TabController` 上（纯界面态，留在 widget）→ 用
    // `ListenableBuilder` 驱动重建，不再 `setState`。
    return ListenableBuilder(
      listenable: _groupTab,
      builder: (_, _) => _itemsBody(a, slot, st),
    );
  }

  Widget _itemsBody(Account a, SlotInfo slot, BagState st) {
    // 背包读**会话存档镜像**（存档内容的唯一权威源 §0.3）—— 不再读 `SlotInfo.bag`
    // 那份副本（已删，2026-10-17 收口）。未进档 → null → 页面给「该存档未读取」。
    final save = ref.read(runtimeProvider).registry.saveState(a.id);
    final bag = save.bag;
    final all = <_Entry>[
      if (bag != null)
        // 超级仓库桶**不再展示**（我们不提供这个功能）—— 见
        // `domain/bag.dart` 的 `kBucketSuperWarehouse`。
        for (final e in bag.entries)
          if (e.key != baglib.kBucketSuperWarehouse)
            ..._bucketItems(e.key, e.value),
    ];
    // 已装备的幻兽不在 `bag.fairy` 里（官方 `FairyManager.getAllActiveFairy` 会补上
    // p1/p2 身上的那只）——「幻兽」二级 tab 要把它们也列出来，并标「已装备」。
    final owned = fairylib.ownedFairiesOf(save.info);
    if (owned.isNotEmpty) {
      final equippedIds = <String>{
        for (final f in owned)
          if (f.equipped) f.entityId,
      };
      for (var i = 0; i < all.length; i++) {
        final x = all[i];
        if (x.bucket != 'fairy') continue;
        final id = '${x.entry['entityId'] ?? ''}';
        if (equippedIds.contains(id) && x.entry['equipped'] != true) {
          all[i] = (bucket: x.bucket, entry: {...x.entry, 'equipped': true});
        }
      }
      for (final f in owned) {
        if (!f.equipped) continue;
        final exists = all.any(
          (x) =>
              x.bucket == 'fairy' &&
              '${x.entry['entityId'] ?? ''}' == f.entityId,
        );
        if (!exists) all.add((bucket: 'fairy', entry: f.toEntry()));
      }
    }

    final q = st.search.trim().toLowerCase();
    final searching = st.searchOpen && q.isNotEmpty;
    // 搜索**跨二级分类**（用户原话：先选分类再搜 = 搜不到东西）；
    // 收起时回到当前分类。
    final shown = searching
        ? all.where((x) => BagController.matches(x, q)).toList(growable: false)
        : _ofGroup(all, _currentGroup);

    final counts = _groupCounts(all);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 二级分类 tab 行（通用箭头翻页条：放不下才出现左右箭头 —— 桌面上
        // 横向滚动不好操作，翻页靠箭头）+ 右侧嵌入式搜索入口
        // （共用控件 `SearchEntry`，与日常页 / 关卡表头同一份形态）。
        Row(
          children: [
            Expanded(
              child: CompactTabBar(
                keyPrefix: 'bag-group',
                // label 保持「名字 + 空格 + 计数」格式：测试靠它定位 tab
                // （如 `find.textContaining('材料 1')`）。
                items: [
                  for (final g in baglib.kBagGroups)
                    CompactTabItem(
                      key: g.name,
                      label: '${baglib.bagGroupLabel(g)}'
                          '${g == baglib.BagGroup.all ? '' : ' ${counts[g] ?? 0}'}',
                    ),
                ],
                selectedKey: baglib.kBagGroups[_groupTab.index].name,
                // `_groupTab` 仍是二级分类的唯一真源：`index` setter 会 notify，
                // `ListenableBuilder` 照常重建。
                onSelected: (k) => _groupTab.index =
                    baglib.kBagGroups.indexWhere((g) => g.name == k),
              ),
            ),
            _searchEntry(st),
          ],
        ),
        const Divider(height: 1),
        _toolbar(
          slot,
          st,
          online: ref.read(runtimeProvider).registry.isOnline(a.id),
        ),
        Expanded(
          child: Listener(
            // 记下指针按下的全局坐标，道具菜单据此跟随弹出（DataRow/ListTile
            // 的回调都不给坐标）。
            onPointerDown: (e) => _tapPosition = e.position,
            child: shown.isEmpty
                ? EmptyState(
                    message: bag == null
                        ? '该存档未读取 —— 去「账号」页重新选择该档'
                        : (searching
                            ? '没有匹配「${st.search.trim()}」的道具'
                            : (all.isEmpty ? '背包为空' : '该分类下没有道具')),
                    icon: Icons.backpack_outlined,
                  )
                : _tableOrCards(shown, slot, st),
          ),
        ),
      ],
    );
  }

  /// 搜索入口：**共用控件** `SearchEntry`（与日常页 / 关卡表头同一份形态）。
  ///
  /// 收起态一个小图标 → 点开就地展开输入框 → 叉号常驻（清除并收起）；
  /// 展开 / 收起不改变二级分类 tab 行的高度。
  Widget _searchEntry(BagState st) {
    final ctrl = ref.read(bagControllerProvider.notifier);
    return SearchEntry(
      keyPrefix: 'bag',
      hint: '搜索道具名 / ID',
      controller: _searchCtl,
      open: st.searchOpen,
      onOpenChanged: ctrl.setSearchOpen,
      onChanged: ctrl.setSearch,
    );
  }

  /// 操作工具条：多选批量出售在左；**一键入库 / 入包是右侧两个小图标按钮**
  /// （原来是两个带文字的 `FilledButton.tonal`，占地方 —— 用户要求收成小图标）。
  Widget _toolbar(SlotInfo slot, BagState st, {required bool online}) {
    final ctrl = ref.read(bagControllerProvider.notifier);
    return Padding(
      padding: const EdgeInsets.fromLTRB(Gaps.md, Gaps.xs + 2, Gaps.md, 0),
      child: Row(
        children: [
          Expanded(
            child: Wrap(
              spacing: Gaps.xs + 2,
              runSpacing: Gaps.xs,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (st.selectMode) ...[
                  Zm5Button(
                    label: '取消',
                    kind: Zm5ButtonKind.ghost,
                    onPressed: ctrl.exitSelectMode,
                  ),
                  Zm5Button(
                    label: '出售选中 ${st.selected.length}',
                    kind: Zm5ButtonKind.primary,
                    onPressed: st.selected.isEmpty
                        ? null
                        : () => _sellSelected(slot, st),
                  ),
                ] else
                  Zm5Button(
                    label: '多选',
                    icon: Icons.checklist,
                    kind: Zm5ButtonKind.ghost,
                    onPressed: ctrl.enterSelectMode,
                  ),
              ],
            ),
          ),
          // 一键入库（背包 → 仓库）/ 一键入包（仓库 → 背包）：小图标按钮，
          // 未登录置灰并把原因写进 tooltip（不再占一整行文字）。
          _syncButton(
            key: const ValueKey<String>('bag-sync-warehouse'),
            icon: Icons.move_to_inbox_outlined,
            label: '一键入库（背包 → 仓库）',
            online: online,
            onPressed: () => _sync(slot, 1),
          ),
          const SizedBox(width: Gaps.xs),
          _syncButton(
            key: const ValueKey<String>('bag-sync-bag'),
            icon: Icons.outbox_outlined,
            label: '一键入包（仓库 → 背包）',
            online: online,
            onPressed: () => _sync(slot, 2),
          ),
        ],
      ),
    );
  }

  /// 一键入库 / 入包共用的小图标按钮：未登录置灰，原因写在 tooltip 里。
  Widget _syncButton({
    required Key key,
    required IconData icon,
    required String label,
    required bool online,
    required VoidCallback onPressed,
  }) {
    return zm5IconButton(
      key: key,
      // 图标含义不直观，tooltip 里说清「往哪搬」；未登录时改成原因。
      tooltip: online ? label : '未登录 —— 先在「账号」页登录',
      icon: icon,
      onPressed: online ? onPressed : null,
    );
  }

  /// 宽屏用表格（三列并排看最快），窄屏（<600dp）改卡片流。
  ///
  /// 表格在 411dp 下必然横向溢出：外层只有**纵向**滚动，`DataTable` 又不缩，
  /// 列一多就顶出可视区（且横向也没法滚）。卡片流在手机上更好读 ——
  /// 名称一行、数量与 ID 合成副标题。
  Widget _tableOrCards(List<_Entry> items, SlotInfo slot, BagState st) {
    return LayoutBuilder(
      builder: (context, c) {
        if (c.maxWidth >= 600) return _table(items, slot, st);
        return _cards(items, slot, st);
      },
    );
  }

  /// 当前是不是「幻兽」二级 tab（幻兽列 ≠ 普通道具列）。
  bool get _isFairyGroup => _currentGroup == baglib.BagGroup.fairy;

  /// 当前是不是「灵符」二级 tab（灵符是实例，列词条与战力，不列数量）。
  bool get _isRuneGroup => _currentGroup == baglib.BagGroup.rune;

  /// 灵符战力计算器：系数取运行时 `PowerAttribute`，缺表时用官方默认系数。
  PowerCalculator get _powerCalc => PowerCalculator(
        powerAttrTable: ref.read(runtimeProvider).gameInfo.table(
              'PowerAttribute',
            ),
      );

  /// 灵符当前词条：`命中 +30；暴击 +12`；一个都没有 → `—`。
  String _runeAttrsText(Map<String, Object?> e) {
    final parts = <String>[
      for (final a in kFeatherAttrs)
        if (asInt(e[a]) > 0) '${featherAttrName(a)} +${asInt(e[a])}',
    ];
    return parts.isEmpty ? '—' : parts.join('；');
  }

  Widget _table(List<_Entry> items, SlotInfo slot, BagState st) {
    final ctrl = ref.read(bagControllerProvider.notifier);
    final fairy = _isFairyGroup;
    final rune = _isRuneGroup;
    final calc = rune ? _powerCalc : null;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(12, 2, 12, 12),
      child: DataTable(
        // 行点击自己处理（多选 / 弹菜单），不要 DataTable 自带的勾选列。
        showCheckboxColumn: false,
        columns: [
          if (st.selectMode) const DataColumn(label: Text('选')),
          const DataColumn(label: Text('名称')),
          if (fairy) ...const <DataColumn>[
            DataColumn(label: Text('等级')),
            DataColumn(label: Text('阶')),
            DataColumn(label: Text('经验')),
            DataColumn(label: Text('ID')),
          ] else if (rune) ...const <DataColumn>[
            DataColumn(label: Text('词条')),
            DataColumn(label: Text('战力')),
            DataColumn(label: Text('ID')),
          ] else ...const <DataColumn>[
            DataColumn(label: Text('数量')),
            DataColumn(label: Text('ID')),
          ],
        ],
        rows: [
          for (final x in items)
            DataRow(
              selected: st.selectMode && ctrl.isSelected(x),
              onSelectChanged: fairy ? null : (_) => _tapItem(slot, x),
              cells: [
                if (st.selectMode)
                  DataCell(
                    _selectable(x)
                        ? Zm5Checkbox(
                            value: ctrl.isSelected(x),
                            onChanged: (_) => ctrl.toggleSelect(x),
                          )
                        : const SizedBox.shrink(),
                  ),
                DataCell(
                  Text(
                    fairy ? _fairyName(x.entry) : BagController.nameOf(x.entry),
                  ),
                ),
                if (fairy) ...<DataCell>[
                  DataCell(Text('Lv.${asInt(x.entry['level'], orElse: 1)}')),
                  DataCell(Text('${asInt(x.entry['step'], orElse: 1)}阶')),
                  DataCell(Text(_fairyExp(x.entry))),
                  DataCell(
                    Text(
                      '${x.entry['entityId'] ?? x.entry['id'] ?? '—'}',
                      style: TextStyle(
                        fontSize: Zm5Text.caption,
                        color: context.zc.muted,
                      ),
                    ),
                  ),
                ] else if (rune) ...<DataCell>[
                  DataCell(Text(_runeAttrsText(x.entry))),
                  DataCell(Text('${calc!.powerOfItem(x.entry)}')),
                  DataCell(
                    Text(
                      '${x.entry['entityId'] ?? x.entry['id'] ?? '—'}',
                      style: TextStyle(
                        fontSize: Zm5Text.caption,
                        color: context.zc.muted,
                      ),
                    ),
                  ),
                ] else ...<DataCell>[
                  DataCell(Text('${x.entry['count'] ?? 1}')),
                  DataCell(
                    Text(
                      '${x.entry['id'] ?? '—'}',
                      style: TextStyle(
                        fontSize: Zm5Text.caption,
                        color: context.zc.muted,
                      ),
                    ),
                  ),
                ],
              ],
            ),
        ],
      ),
    );
  }

  Widget _cards(List<_Entry> items, SlotInfo slot, BagState st) {
    final ctrl = ref.read(bagControllerProvider.notifier);
    final fairy = _isFairyGroup;
    final rune = _isRuneGroup;
    final calc = rune ? _powerCalc : null;
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(12, 2, 12, 12),
      itemCount: items.length,
      separatorBuilder: (context, index) => const SizedBox(height: 6),
      itemBuilder: (context, i) {
        final x = items[i];
        final equipped = x.entry['equipped'] == true;
        final runePower = calc?.powerOfItem(x.entry);
        return Card(
          margin: EdgeInsets.zero,
          child: ListTile(
            key: ValueKey('bag-item-${BagController.itemKey(x)}'),
            leading: st.selectMode && _selectable(x)
                ? Zm5Checkbox(
                    value: ctrl.isSelected(x),
                    onChanged: (_) => ctrl.toggleSelect(x),
                  )
                : null,
            title: Text(
              fairy ? _fairyName(x.entry) : BagController.nameOf(x.entry),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: Zm5Text.body),
            ),
            subtitle: Text(
              fairy
                  ? 'Lv.${asInt(x.entry['level'], orElse: 1)}'
                      ' · ${asInt(x.entry['step'], orElse: 1)}阶'
                      ' · 经验 ${_fairyExp(x.entry)}'
                      '${equipped ? ' · 已装备' : ''}'
                  : (rune
                      ? '${_runeAttrsText(x.entry)} · 战力 $runePower'
                      : 'ID ${x.entry['id'] ?? '—'}'),
              style: TextStyle(
                fontSize: Zm5Text.captionSm,
                color: context.zc.muted,
              ),
            ),
            trailing: fairy
                ? (equipped
                    ? Text(
                        '已装备',
                        style: TextStyle(
                          fontSize: Zm5Text.captionSm,
                          color: context.zc.ok,
                        ),
                      )
                    : null)
                : (rune
                    ? Text(
                        '战力 $runePower',
                        style: const TextStyle(
                          fontSize: Zm5Text.body,
                          fontWeight: FontWeight.w500,
                        ),
                      )
                    : Text(
                        '×${x.entry['count'] ?? 1}',
                        style: const TextStyle(
                          fontSize: Zm5Text.body,
                          fontWeight: FontWeight.w500,
                        ),
                      )),
            onTap: fairy ? null : () => _tapItem(slot, x),
          ),
        );
      },
    );
  }

  /// 幻兽名：官方 `PropsCatalog` 按 `id_step` 查；查不到退回存档昵称 / id。
  String _fairyName(Map<String, Object?> entry) {
    final id = entry['id'];
    final step = asInt(entry['step'], orElse: 1);
    final byCfg =
        id == null ? null : PropsCatalog.instance.nameOf(id, step: step);
    if (byCfg != null && byCfg.isNotEmpty) return byCfg;
    final own = '${entry['name'] ?? ''}';
    if (own.isNotEmpty) return own;
    return id == null ? '—' : '#$id';
  }

  /// 幻兽经验：有 `FairyExp` 热表时显示 `当前/升级所需`，否则只显示当前经验。
  String _fairyExp(Map<String, Object?> entry) {
    final level = asInt(entry['level'], orElse: 1);
    final exp = asInt(entry['exp']);
    final table = ref.read(runtimeProvider).gameInfo.table('FairyExp');
    final need = _fairyExpNeed(table, level);
    return need == null ? '$exp' : '$exp/$need';
  }

  int? _fairyExpNeed(Object? table, int level) {
    if (table is! Map) return null;
    final row = table['$level'] ?? table[level];
    if (row is! Map) return null;
    final v = asInt(row['fairyExp']);
    return v > 0 ? v : null;
  }

  // ------------------------------------------------------------------ 分类

  /// 当前二级分类（`_groupTab` 的下标 → `BagGroup`）。
  baglib.BagGroup get _currentGroup {
    final i = _groupTab.index;
    return baglib.kBagGroups[i.clamp(0, baglib.kBagGroups.length - 1)];
  }

  /// 每个分类里有多少条（tab 上的计数）。
  Map<baglib.BagGroup, int> _groupCounts(List<_Entry> all) {
    final out = <baglib.BagGroup, int>{};
    for (final x in all) {
      final g = _groupOf(x);
      out[g] = (out[g] ?? 0) + 1;
    }
    return out;
  }

  List<_Entry> _ofGroup(List<_Entry> all, baglib.BagGroup g) {
    if (g == baglib.BagGroup.all) return all;
    final out = all.where((x) => _groupOf(x) == g).toList();
    if (g == baglib.BagGroup.fairy) {
      // 幻兽按等级从高到低（背包桶本身的顺序不稳定）。
      out.sort(
        (a, b) => asInt(b.entry['level']).compareTo(asInt(a.entry['level'])),
      );
    }
    return out;
  }

  /// 归类口径全在 `domain/bag.dart`（官方袋子的拆法）；这里只把 `Prop` 表接上。
  baglib.BagGroup _groupOf(_Entry x) => baglib.bagGroupOf(
        x.bucket,
        x.entry,
        classOf: (id) => baglib.bagClassOf(ref.read(bagPropTableProvider), id),
      );

  /// 仓库道具 / 幻兽**不能出售**（官方也没有这些菜单）→ 多选里不参与。
  bool _selectable(_Entry x) =>
      !baglib.isWarehouseBucket(x.bucket) && x.bucket != 'fairy';
}

/// 把一个存档桶（List / Map 两种形态）摊平成条目列表。
List<_Entry> _bucketItems(String bucket, Object? v) {
  final entries = baglib.bagEntriesOfBucket(v);
  if (entries == null) return const <_Entry>[];
  return <_Entry>[for (final e in entries) (bucket: bucket, entry: e)];
}
