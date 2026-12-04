import 'package:flutter/material.dart';

import '../../../domain/stock.dart' show kBagWarehouseScope;
import '../../../domain/treasure_shop.dart';
import '../../../tasks/task.dart';
import '../../theme.dart';
import '../../tokens.dart';
import '../empty_state.dart';
import '../search_entry.dart';
import '../tag.dart';
import '../zm5_checkbox.dart';

/// 「藏宝洞商店」的兑换清单（`TaskParamKind.custom` + `editor: 'treasureShop'`）。
///
/// 只列**现在看得见**的商品（上架时间 / 等级 / 副本进度都过得去），一行给：
/// 勾选框、名称、消耗、剩余限购。默认全不勾；勾了就写回 `{entries: {shopId: true}}`。
/// 勾选的商品运行时会一直换到对应代币用完 / 限购满，不再单独填数量。
class TreasureShopEditor extends StatefulWidget {
  const TreasureShopEditor({
    super.key,
    required this.ctx,
    required this.config,
    required this.onChanged,
  });

  final DailyContext ctx;
  final Map<String, Object?> config;
  final ValueChanged<Map<String, Object?>> onChanged;

  @override
  State<TreasureShopEditor> createState() => _TreasureShopEditorState();
}

class _TreasureShopEditorState extends State<TreasureShopEditor> {
  final TextEditingController _search = TextEditingController();
  late Set<int> _picked;
  bool _searchOpen = false;
  String _keyword = '';

  @override
  void initState() {
    super.initState();
    _picked = treasureShopEntriesOf(<String, Object?>{
      'entries': widget.config,
    });
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  /// 当前可见的商品（读配置 + 存档事实，不改任何状态）。
  List<TreasureShopOffer> get _offers => treasureShopOffers(
    tables: (t) => widget.ctx.tables?.call(t),
    info: widget.ctx.rawInfo,
    now: widget.ctx.serverTime,
    passedLevels: widget.ctx.passedLevels,
    roleLevel: widget.ctx.effectiveRoleLevel,
    bagCount: (id) =>
        widget.ctx.stock.count(id, kBagWarehouseScope).known,
  );

  void _emit() => widget.onChanged(<String, Object?>{
    for (final id in _picked) '$id': true,
  });

  void _toggle(TreasureShopOffer offer) {
    setState(() {
      if (!_picked.remove(offer.id)) _picked.add(offer.id);
    });
    _emit();
  }

  @override
  Widget build(BuildContext context) {
    final zc = context.zc;
    final offers = _offers;
    if (offers.isEmpty) {
      final missing =
          widget.ctx.tables?.call(kTreasureShopTable) is! Map;
      return EmptyState(
        message: missing ? '缺 Shop 配置表' : '当前没有可兑换的商品',
        icon: Icons.storefront_outlined,
      );
    }
    final keyword = _keyword;
    final filtered = keyword.isEmpty
        ? offers
        : offers
              .where((o) => o.name.contains(keyword))
              .toList(growable: false);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Row(
          children: <Widget>[
            Expanded(
              child: Text(
                '已勾 ${_picked.length}/${offers.length} 项',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: Zm5Text.captionSm, color: zc.muted),
              ),
            ),
            SearchEntry(
              keyPrefix: 'treasure-shop',
              hint: '搜索商品名',
              controller: _search,
              open: _searchOpen,
              onOpenChanged: (v) => setState(() => _searchOpen = v),
              onChanged: (v) => setState(() => _keyword = v.trim()),
              width: 150,
            ),
          ],
        ),
        const SizedBox(height: Gaps.xs),
        _header(context),
        const Divider(height: 1),
        ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 330),
          child: ListView.builder(
            shrinkWrap: true,
            padding: EdgeInsets.zero,
            itemCount: filtered.length,
            itemBuilder: (context, i) => _row(context, filtered[i]),
          ),
        ),
      ],
    );
  }

  Widget _header(BuildContext context) {
    final zc = context.zc;
    final style = TextStyle(
      fontSize: Zm5Text.captionSm,
      color: zc.muted,
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Row(
        children: <Widget>[
          const SizedBox(width: 38),
          Expanded(child: Text('商品', style: style)),
          SizedBox(
            width: 92,
            child: Text('消耗', style: style),
          ),
          SizedBox(
            width: 52,
            child: Text('剩余', style: style, textAlign: TextAlign.center),
          ),
        ],
      ),
    );
  }

  Widget _row(BuildContext context, TreasureShopOffer offer) {
    final zc = context.zc;
    final checked = _picked.contains(offer.id);
    final canCheck = checked || !offer.exhausted;
    return InkWell(
      key: ValueKey<String>('treasure-shop-pick-${offer.id}'),
      onTap: canCheck ? () => _toggle(offer) : null,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          children: <Widget>[
            SizedBox(
              width: 38,
              child: Zm5Checkbox(
                value: checked,
                onChanged: canCheck ? (_) => _toggle(offer) : null,
              ),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(
                    offer.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: Zm5Text.bodySm,
                      color: canCheck ? null : zc.muted,
                    ),
                  ),
                  Text(
                    offer.sellLabel((t) => widget.ctx.tables?.call(t)),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: Zm5Text.captionSm,
                      color: zc.muted,
                    ),
                  ),
                ],
              ),
            ),
            SizedBox(
              width: 92,
              child: Text(
                offer.costLabel((t) => widget.ctx.tables?.call(t)),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: Zm5Text.captionSm,
                  color: canCheck ? null : zc.muted,
                ),
              ),
            ),
            SizedBox(
              width: 52,
              child: Align(
                alignment: Alignment.center,
                child: offer.exhausted
                    ? const Zm5Tag('已换完')
                    : Text(
                        '${offer.remaining}',
                        style: TextStyle(
                          fontSize: Zm5Text.captionSm,
                          color: zc.muted,
                        ),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
