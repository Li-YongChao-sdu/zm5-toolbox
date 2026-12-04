import 'package:flutter/material.dart';

import '../tokens.dart';
import '../window_size.dart';

/// 四套洗练编辑器共用的「左列表 + 右洗练顺序 / 窄屏双 tab」骨架。
///
/// * 宽屏：左列表 `flex: 4` + 竖分隔线 + 右洗练顺序 `flex: 6`；
/// * 窄屏：顶部两个 tab，只建当前这一栏（另一栏不构建）。
class WashEditorShell extends StatefulWidget {
  const WashEditorShell({
    super.key,
    required this.keyPrefix,
    required this.listLabel,
    required this.listBuilder,
    required this.priorityBuilder,
  });

  final String keyPrefix;
  final String listLabel;
  final Widget Function() listBuilder;
  final Widget Function() priorityBuilder;

  @override
  State<WashEditorShell> createState() => _WashEditorShellState();
}

class _WashEditorShellState extends State<WashEditorShell> {
  /// 窄屏当前显示哪一栏：0 = 列表，1 = 洗练顺序。
  int _mobileTab = 0;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final narrow = constraints.maxWidth < kCompactMaxWidth;
      return narrow ? _narrowBody(context) : _wideBody(context);
    },
  );

  Widget _wideBody(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: <Widget>[
      // 左栏按可用宽度自适应（不再写死 300）：词条两行/一行都能排开。
      Expanded(flex: 4, child: widget.listBuilder()),
      const VerticalDivider(width: 1),
      Expanded(flex: 6, child: widget.priorityBuilder()),
    ],
  );

  Widget _narrowBody(BuildContext context) => Column(
    children: <Widget>[
      Padding(
        padding: const EdgeInsets.fromLTRB(4, 0, 4, Gaps.sm),
        child: _mobileTabs(context),
      ),
      Expanded(
        child: _mobileTab == 0
            ? widget.listBuilder()
            : widget.priorityBuilder(),
      ),
    ],
  );

  Widget _mobileTabs(BuildContext context) => Row(
    key: ValueKey<String>('${widget.keyPrefix}-tabs'),
    children: <Widget>[
      Expanded(
        child: _tab(
          context,
          key: ValueKey<String>('${widget.keyPrefix}-tab-list'),
          label: widget.listLabel,
          selected: _mobileTab == 0,
          onTap: () => setState(() => _mobileTab = 0),
        ),
      ),
      const SizedBox(width: Gaps.sm),
      Expanded(
        child: _tab(
          context,
          key: ValueKey<String>('${widget.keyPrefix}-tab-priority'),
          label: '洗练顺序',
          selected: _mobileTab == 1,
          onTap: () => setState(() => _mobileTab = 1),
        ),
      ),
      const SizedBox(width: Gaps.xs),
    ],
  );

  Widget _tab(
    BuildContext context, {
    required Key key,
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) => InkWell(
    key: key,
    onTap: onTap,
    borderRadius: BorderRadius.circular(Radii.pill),
    child: Container(
      height: Rows.tab,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: selected
            ? Theme.of(context).colorScheme.secondaryContainer
            : Colors.transparent,
        borderRadius: BorderRadius.circular(Radii.pill),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: Zm5Text.bodySm,
          fontWeight: selected ? FontWeight.w500 : FontWeight.normal,
        ),
      ),
    ),
  );
}
