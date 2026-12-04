import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../domain/double11_dog.dart';
import '../../../services/double11_dog_ops.dart';
import '../../../tasks/task.dart';
import '../../theme.dart';
import '../../tokens.dart';
import '../empty_state.dart';
import '../toast.dart';
import '../zm5_button.dart';
import '../zm5_icon_button.dart';

/// 「双十一神汪卡」的操作面板（`TaskParamKind.custom` + `editor: 'double11Dog'`）。
///
/// **纯运行态**（用户 2026-11-11 拍板）：和灵宠采集一样，按钮点下去**立刻发包**、
/// 用回包刷新卡状态；所有值都不写进方案、不落盘。赠送码来自服务端 `codeLog`
/// （重登后 `getDouble11Data` 会整包重建），兑换码输入框也只活在这个对话框里。
///
/// 面板内容：
/// * 抽卡 —— 按钮上直接写「免费：剩几次/每天几次 · 赠送：还能送几次/1」，
///   一眼看出白送的和赠送换来的次数是不是都用完了；点一次抽 1 次
///   （批量抽完交给「运行」）；
/// * 一键激活 —— 把所有「有存量但未激活」的卡逐张激活；
/// * 11 张卡 —— 已激活 / 未激活 / 未获得 + 存量，按情况给「赠送」或「激活」按钮；
/// * 赠送码 —— 服务端记着的兑换码，点右侧复制转给好友；
/// * 使用激活码 —— 填好友给的兑换码，点「兑换」当场走 `double11Code2Dog`。
class Double11DogEditor extends StatefulWidget {
  const Double11DogEditor({
    super.key,
    required this.ctx,
    this.ops,
    this.refresh,
  });

  final DailyContext ctx;

  /// 运行态操作（由对话框宿主注入）；null = 只读预览，按钮全部置灰。
  final Double11DogOps? ops;

  /// 全局刷新（日常页/批量页已经在跑的 `runs.trace`）；null = 不刷新。
  final Listenable? refresh;

  @override
  State<Double11DogEditor> createState() => _Double11DogEditorState();
}

class _Double11DogEditorState extends State<Double11DogEditor> {
  /// 正在发包的操作（防止连点；按钮显示「处理中」）。
  final Set<String> _busy = <String>{};
  final TextEditingController _code = TextEditingController();

  @override
  void initState() {
    super.initState();
    widget.refresh?.addListener(_onRefresh);
  }

  @override
  void dispose() {
    widget.refresh?.removeListener(_onRefresh);
    _code.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant Double11DogEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.refresh, widget.refresh)) {
      oldWidget.refresh?.removeListener(_onRefresh);
      widget.refresh?.addListener(_onRefresh);
    }
  }

  void _onRefresh() {
    if (mounted) setState(() {});
  }

  /// 最新卡状态：优先会话镜像（点完按钮立刻变），没有镜像就用打开对话框时的快照。
  Object? get _data => widget.ops?.double11 ?? widget.ctx.panel?.double11;

  /// 最新每日计数（抽卡剩余 / 赠送次数）。
  Map<String, dynamic> get _everyDay =>
      widget.ops?.everyDay ?? widget.ctx.everyDay;

  Object? get _table => widget.ctx.tables?.call('Double11Dog');

  Object? get _common => widget.ctx.tables?.call('Double11Common');

  int? get _left => double11DrawLeft(_common, _everyDay);

  /// 点按钮 → 发一条官方路由 → 成功与失败都提示一句。
  Future<void> _run(
    String key,
    Future<Double11DogOpResult> Function() action,
  ) async {
    if (_busy.contains(key)) return;
    setState(() => _busy.add(key));
    Double11DogOpResult result;
    try {
      result = await action();
    } on Object catch (e) {
      result = Double11DogOpResult(ok: false, message: '$e');
    }
    if (!mounted) return;
    // 镜像已由 `Double11DogOps` 写回；这里 setState 让卡状态重新现算。
    setState(() => _busy.remove(key));
    showTopToast(
      context,
      result.message.isEmpty ? (result.ok ? '操作成功' : '操作失败') : result.message,
      danger: !result.ok,
    );
  }

  @override
  Widget build(BuildContext context) {
    final cards = double11DogCards(_table, _data);
    if (cards == null) {
      return const EmptyState(
        message: '没读到神汪卡数据，先进入存档再操作',
        icon: Icons.info_outline,
      );
    }
    final zc = context.zc;
    final left = _left;
    final freeLeft = double11FreeDrawLeft(_common, _everyDay);
    final freeTotal = double11DogConfig(_common)?.dailyDrawNum;
    final canGift = double11CanGift(_table, _data, _everyDay);
    final quota = freeLeft == null || freeTotal == null
        ? null
        : '免费：$freeLeft/$freeTotal · 赠送：${canGift ? 1 : 0}/1';
    final targets = double11ActivateTargets(_table, _data) ??
        const <Double11DogCard>[];
    final codes = double11Codes(_table, _data) ?? const <Double11CodeEntry>[];
    final ops = widget.ops;
    final anyBusy = _busy.isNotEmpty;
    final hint = TextStyle(fontSize: Zm5Text.captionSm, color: zc.muted);
    return SingleChildScrollView(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Zm5Button(
                  key: const ValueKey<String>('double11-draw'),
                  label: _busy.contains('draw')
                      ? '抽卡中'
                      : quota ?? '抽 1 次',
                  kind: Zm5ButtonKind.primary,
                  onPressed: ops == null || anyBusy || left == null || left <= 0
                      ? null
                      : () => _run('draw', ops.draw),
                ),
              ),
              const SizedBox(width: Gaps.sm),
              Expanded(
                child: Zm5Button(
                  key: const ValueKey<String>('double11-activate-all'),
                  label: _busy.contains('activateAll')
                      ? '激活中'
                      : targets.isEmpty
                          ? '一键激活'
                          : '一键激活（${targets.length} 张）',
                  onPressed: ops == null || anyBusy || targets.isEmpty
                      ? null
                      : () => _run('activateAll', () => ops.activateAll(_table)),
                ),
              ),
            ],
          ),
          const SizedBox(height: Gaps.sm),
          for (var i = 0; i < cards.length; i += 3) ...<Widget>[
            if (i > 0) const SizedBox(height: Gaps.xs),
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  for (var j = i; j < i + 3; j++) ...<Widget>[
                    if (j > i) const SizedBox(width: Gaps.sm),
                    if (j < cards.length)
                      Expanded(child: _cardTile(cards[j], ops, anyBusy))
                    else
                      const Expanded(child: SizedBox.shrink()),
                  ],
                ],
              ),
            ),
          ],
          const SizedBox(height: Gaps.sm),
          const Divider(height: 1),
          const SizedBox(height: Gaps.xs),
          Text('赠送码', style: hint),
          if (codes.isEmpty)
            Text('还没有赠送码', style: hint)
          else
            for (var i = 0; i < codes.length; i++) _codeRow(codes[i], i),
          const SizedBox(height: Gaps.xs),
          Row(
            children: <Widget>[
              Text('使用激活码', style: hint),
              const SizedBox(width: Gaps.sm),
              Expanded(
                child: SizedBox(
                  height: 30,
                  child: TextField(
                    key: const ValueKey<String>('double11-code'),
                    controller: _code,
                    style: const TextStyle(fontSize: Zm5Text.bodySm),
                    decoration: InputDecoration(
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 7,
                      ),
                      border: const OutlineInputBorder(),
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
              ),
              const SizedBox(width: Gaps.xs),
              Zm5Button(
                key: const ValueKey<String>('double11-redeem'),
                label: _busy.contains('redeem') ? '兑换中' : '兑换',
                onPressed: ops == null || anyBusy || _code.text.trim().isEmpty
                    ? null
                    : () async {
                        final code = _code.text.trim();
                        await _run('redeem', () => ops.redeem(code));
                        if (mounted && _code.text.trim() == code) {
                          _code.clear();
                        }
                      },
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// 一张卡的格子：`卡名×N` + 存量有剩余时一枚「赠送」。
  ///
  /// 激活统一走上面的「一键激活」，卡格里不再放单个激活按钮（用户 2026-11-11：
  /// 11 个按钮太乱）；颜色区分状态：绿 = 已激活，亮 = 有存量未激活，灰 = 未获得。
  /// **今天送过也还能继续送**：后来又抽到卡时，只要有存量就允许再生成兑换码。
  Widget _cardTile(Double11DogCard c, Double11DogOps? ops, bool anyBusy) {
    final zc = context.zc;
    final has = c.count > 0;
    Widget? action;
    if (c.activated && has) {
      action = Zm5Button(
        key: ValueKey<String>('double11-gift-${c.id}'),
        label: _busy.contains('gift-${c.id}') ? '…' : '赠送',
        kind: Zm5ButtonKind.ghost,
        height: 24,
        onPressed: ops == null || anyBusy
            ? null
            : () => _run('gift-${c.id}', () => ops.gift(c.id, c.name)),
      );
    }
    return Container(
      key: ValueKey<String>('double11-card-${c.id}'),
      padding: const EdgeInsets.fromLTRB(8, 4, 6, 4),
      decoration: BoxDecoration(
        border: Border.all(color: Theme.of(context).dividerColor),
        borderRadius: BorderRadius.circular(Radii.card),
      ),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Text(
              has ? '${c.name}×${c.count}' : c.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: Zm5Text.captionSm,
                fontWeight: FontWeight.w500,
                color: c.activated
                    ? zc.ok
                    : has
                        ? null
                        : zc.muted,
              ),
            ),
          ),
          if (action != null) ...<Widget>[
            const SizedBox(width: Gaps.xs),
            action,
          ],
        ],
      ),
    );
  }

  Widget _codeRow(Double11CodeEntry entry, int index) {
    final zc = context.zc;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1.5),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Text(
              entry.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: Zm5Text.caption, color: zc.muted),
            ),
          ),
          const SizedBox(width: Gaps.xs),
          Flexible(
            flex: 2,
            child: Text(
              entry.code,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: Zm5Text.caption,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          zm5IconButton(
            key: ValueKey<String>('double11-copy-$index'),
            tooltip: '复制兑换码',
            icon: Icons.copy,
            size: 14,
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: entry.code));
              if (!mounted) return;
              showTopToast(context, '已复制');
            },
          ),
        ],
      ),
    );
  }
}
