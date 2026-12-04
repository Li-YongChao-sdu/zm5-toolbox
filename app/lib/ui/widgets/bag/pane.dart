import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../bootstrap.dart';
import '../../../core/util.dart';
import '../../../domain/account.dart';
import '../../../domain/bag.dart' as baglib;
import '../../../domain/fairy.dart' as fairylib;
import '../../../domain/feather.dart' show featherAttrName, kFeatherAttrs;
import '../../../domain/mechanics/power.dart' show PowerCalculator;
import '../../../domain/snapshot.dart';
import '../../../services/bag_ops.dart';
import '../../../services/props_catalog.dart';
import '../../state/bag_controller.dart';
import '../../theme.dart';
import '../compact_tab_bar.dart';
import '../dialogs.dart';
import '../empty_state.dart';
import '../search_entry.dart';
import '../time_energy_pane.dart';
import '../toast.dart';
import '../zm5_button.dart';
import '../zm5_checkbox.dart';
import '../zm5_icon_button.dart';

part 'items.dart';
part 'menu.dart';
part 'providers.dart';

/// 背包面板（账号层）：一级 tab「物品 / 资产」；「物品」里是**二级分类 tab**
/// （全部 / 装备 / 背包·材料 / 背包·消耗品 / 仓库·材料 / 仓库·消耗品 / 幻兽 /
/// 时装 / 卡牌 / 法宝 / 灵符 / 精魄 / 称号 / 翅膀 / 真灵 / 宠物 / 器灵 / 表情 /
/// 其他道具，顺序与命名只由 `domain/bag.dart` 的 `kBagGroups` 决定，仓库不再
/// 单列一级 tab；tab 行用通用箭头翻页条 `CompactTabBar`）+
/// 嵌在 tab 行里的搜索 + 物品表 + 官方口径的道具菜单 + 多选批量出售 + 一键入库/入包。
///
/// 数据**直读会话存档镜像**（`SaveState`，进入档时整档读取，官方 §0.3）——
/// 存档内容的唯一权威源；操作走 `BagOps`（回包一处消费进镜像，镜像变更自己发
/// 通知 → 页面重算，P4）。
///
/// **数据 + 行为**在控制器 [BagController]（`lib/ui/state/bag_controller.dart`）里，
/// widget 只 `ref.watch` 它自动重建 —— 所以各分片里**没有 `setState`**，
/// 也就不需要 `// ignore_for_file: invalid_use_of_protected_member`。
class BagPane extends ConsumerStatefulWidget {
  const BagPane({super.key, required this.account, this.slotIndex});

  final Account account;

  /// 要显示的存档槽（来自全局「当前存档」）；null = 未选，显示提示。
  /// **切换存档只在「账号」页做**，这里不提供选择控件。
  final int? slotIndex;

  @override
  ConsumerState<BagPane> createState() => _BagPaneState();
}

/// 背包条目的展示别名（单一事实源在控制器，见 [BagEntry]）。
typedef _Entry = BagEntry;

/// 资产显示列（对齐 accounts_page 的 _cols）。
const List<({String key, String title})> _assetCols =
    <({String key, String title})>[
  (key: 'ticket', title: '点券'),
  (key: 'yuanbao', title: '元宝'),
  (key: 'spirit', title: '灵魂'),
  (key: 'energy', title: '时光能量'),
  (key: 'sweepEnergy', title: '扫荡体力'),
  (key: 'power', title: '战力'),
  (key: 'roleLevel', title: '等级'),
  (key: 'vipLevel', title: 'VIP'),
];

/// 菜单项的紧凑行高（用户口径：约 34）。
const double _kMenuItemRowH = 34;

/// 背包页里**纯界面**的那部分：`TabController`（要 `vsync`）、指针坐标、配置表加载。
/// 其余（搜索词 / 多选 / 道具动作）都在 [BagController]。
class _BagPaneState extends ConsumerState<BagPane>
    with TickerProviderStateMixin {
  Future<PropsCatalog>? _props;

  /// 搜索框文本（输入框本身也要它；**关键词**同步进控制器供过滤）。
  final TextEditingController _searchCtl = TextEditingController();

  /// 最近一次指针按下的全局坐标 —— 道具菜单用来「跟随点击位置」弹出。
  ///
  /// `DataRow.onSelectChanged` / `ListTile.onTap` 都不给坐标，所以在列表区包一层
  /// `Listener` 记下按下点；点道具时菜单就开在那个位置附近。
  Offset? _tapPosition;

  late final TabController _tab = TabController(length: 3, vsync: this);

  /// 二级分类（仓库也在这里面，见 `domain/bag.dart` 的 `BagGroup`）。
  /// 下标随 `ListenableBuilder` 驱动重建，不用 `setState`。
  late final TabController _groupTab = TabController(
    length: baglib.kBagGroups.length,
    vsync: this,
  );

  @override
  void initState() {
    super.initState();
    _props ??= PropsCatalog.load();
  }

  @override
  void dispose() {
    _tab.dispose();
    _groupTab.dispose();
    _searchCtl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<PropsCatalog>(
      future: _props,
      builder: (_, _) => _build(),
    );
  }

  Widget _build() {
    // 订阅控制器：任何状态变化（搜索 / 多选 / 勾选）都自动重建本页。
    final st = ref.watch(bagControllerProvider);

    final a = widget.account;
    final occupied = a.slots.where((s) => s.occupied).toList()
      ..sort((x, y) => x.index.compareTo(y.index));

    final idx = widget.slotIndex;
    if (idx == null) {
      return const EmptyState(
        message: '还没有选择存档',
        icon: Icons.backpack_outlined,
      );
    }
    SlotInfo? slot;
    for (final s in occupied) {
      if (s.index == idx) slot = s;
    }
    if (slot == null) {
      return const EmptyState(message: '该存档未就绪', icon: Icons.backpack_outlined);
    }

    final key = '${a.id}:${slot.index}';
    final rt = ref.read(runtimeProvider);
    final snap = rt.snapshots.latest(key);
    final delta = rt.snapshots.delta(key);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Material(
          color: Theme.of(context).colorScheme.surface,
          child: TabBar(
            controller: _tab,
            labelPadding: const EdgeInsets.symmetric(horizontal: 12),
            indicatorSize: TabBarIndicatorSize.label,
            tabs: const [
              Tab(height: Rows.tab, text: '物品'),
              Tab(height: Rows.tab, text: '资产'),
              Tab(height: Rows.tab, text: '时光能量'),
            ],
          ),
        ),
        Expanded(
          child: TabBarView(
            controller: _tab,
            children: [
              _buildItemsTab(a, slot, st),
              _buildAssetTab(a, slot, snap, delta),
              TimeEnergyPane(account: a, slotIndex: slot.index),
            ],
          ),
        ),
      ],
    );
  }
}

// ------------------------------------------------------------------ 资产

/// 「资产」tab：档位资产快照（当前 / 变化）。
extension _BagAssets on _BagPaneState {
  Widget _buildAssetTab(
    Account a,
    SlotInfo slot,
    Snapshot? snap,
    Map<String, int> delta,
  ) {
    final roles = slot.rolesLabel;

    if (slot.status == 0) {
      return const EmptyState(message: '空槽无资产', icon: Icons.inbox_outlined);
    }
    if (slot.status < 0) {
      return const EmptyState(
        message: '该存档未读取 —— 去「账号」页重新选择该档',
        icon: Icons.inbox_outlined,
      );
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '档${slot.index}${roles == '—' ? '' : ' · $roles'}',
            style: const TextStyle(
              fontSize: Zm5Text.body,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 10),
          if (snap == null)
            Text(
              '还没有资产数据 —— 进入该档或跑一次日常后自动记录。',
              style: TextStyle(
                fontSize: Zm5Text.bodySm,
                color: context.zc.muted,
              ),
            )
          else
            DataTable(
              columns: const [
                DataColumn(label: Text('项目')),
                DataColumn(label: Text('当前')),
                DataColumn(label: Text('变化')),
              ],
              rows: [
                for (final c in _assetCols)
                  DataRow(
                    cells: [
                      DataCell(Text(c.title)),
                      DataCell(Text(_fmt(snap, c.key))),
                      DataCell(Text(_fmtDelta(delta[c.key]))),
                    ],
                  ),
              ],
            ),
        ],
      ),
    );
  }

  String _fmt(Snapshot? s, String key) {
    if (s == null) return '—';
    final v = s[key];
    return v == 0 && s.amounts[key] == null ? '—' : '$v';
  }

  String _fmtDelta(int? d) =>
      d == null || d == 0 ? '—' : (d > 0 ? '+$d' : '$d');
}
