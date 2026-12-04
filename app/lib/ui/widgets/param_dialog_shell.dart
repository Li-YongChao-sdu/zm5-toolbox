import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme.dart';
import '../tokens.dart';
import '../window_size.dart';
import 'zm5_button.dart';

/// **可复用的任务参数对话框**（标题 / 内容 / 按钮三段）。
///
/// 为什么抽出来：以前有两个几乎一样的壳 —— `_ParamDialogShell`（普通任务）和
/// `_DungeonConfigDialog`（刷图配置）。两处各改各的，样式就开始漂。现在**只此一份**：
/// 刷图配置弹窗与普通任务参数弹窗都走 [showTaskParamDialog]。
///
/// 尺寸**由调用方给**（不硬编码一套）：
/// * 普通任务：宽 300~460、**按内容自适应**（`IntrinsicWidth`，参数少就不撑一大片空白）；
/// * 刷图配置：宽 480~560、不自适应（两列表单 + 定宽 label，需要固定宽度）。
///
/// 宽度用 `LayoutBuilder` 按**真正分到的宽度**收窄（不是整个窗口），411dp 竖屏不溢出；
/// 高度上限 = 屏幕 70%（装不下只滚内容区，标题与按钮永远在原位）。
const double kTaskDialogPad = 16;

/// 弹一个任务参数对话框；返回 null = 取消，否则返回要写进 `PlanStep.params` 的 map。
///
/// [body] 由调用方给（拿到 `values` 与 `setD` 自己排版）：普通任务给两列表单，
/// 刷图给它的配置区。外壳（尺寸 / 标题 / 滚动 / 按钮）由这里统一。
Future<Map<String, Object?>?> showTaskParamDialog(
  BuildContext context, {
  required String title,
  String subtitle = '',
  required String okLabel,
  required Map<String, Object?> initial,
  required Widget Function(
    BuildContext,
    Map<String, Object?>,
    void Function(VoidCallback),
  )
  body,
  double minWidth = 300,
  double maxWidth = 460,
  bool useIntrinsicWidth = true,
  bool cancellable = true,

  /// true（默认）= 内容区由外壳滚动；false = 正文自己滚（复杂编辑器用）。
  bool bodyScrollable = true,

  /// 点「确定」时的必填校验：返回非空 = 不关闭弹窗并显示这句话。
  String? Function(Map<String, Object?> values)? validate,

  /// 按钮栏**左侧**的附加控件（现在只有「后台运行」这种一行开关）。
  ///
  /// 放在这里而不是正文底部：正文是给参数/编辑器的，开关只是这一次运行的
  /// 附加选项，跟「取消 / 确定」同属操作区。整行 `SwitchListTile` 会白占
  /// 40 多像素高（用户 2026-10-27：「后台按钮太大了」）。
  Widget? footerLeading,

  Listenable? refresh,
  bool Function(Map<String, Object?>)? canSubmit,

  /// **只读**（内置模板 / 查看态）：表单每格置灰不可改，按钮栏只剩「关闭」。
  bool readOnly = false,

  /// **紧凑形态**（打图类任务弹窗：藏宝洞 / 镇妖塔 / 竞技场等）：
  /// 标题栏与按钮栏的上下留白各收一档（用户 2026-11-09：界面过于空旷）。
  bool dense = false,
}) => showDialog<Map<String, Object?>>(
  context: context,
  builder: (c) => _TaskParamDialog(
    title: title,
    subtitle: subtitle,
    okLabel: okLabel,
    initial: initial,
    body: body,
    minWidth: minWidth,
    maxWidth: maxWidth,
    useIntrinsicWidth: useIntrinsicWidth,
    cancellable: cancellable,
    bodyScrollable: bodyScrollable,
    validate: validate,
    footerLeading: footerLeading,
    refresh: refresh,
    canSubmit: canSubmit,
    readOnly: readOnly,
    dense: dense,
  ),
);

class _TaskParamDialog extends StatefulWidget {
  const _TaskParamDialog({
    required this.title,
    required this.subtitle,
    required this.okLabel,
    required this.initial,
    required this.body,
    required this.minWidth,
    required this.maxWidth,
    required this.useIntrinsicWidth,
    required this.cancellable,
    this.bodyScrollable = true,
    this.validate,
    this.footerLeading,
    this.refresh,
    this.canSubmit,
    this.readOnly = false,
    this.dense = false,
  });

  final String title;
  final String subtitle;
  final String okLabel;
  final Map<String, Object?> initial;
  final Widget Function(
    BuildContext,
    Map<String, Object?>,
    void Function(VoidCallback),
  )
  body;
  final double minWidth;
  final double maxWidth;
  final bool useIntrinsicWidth;

  /// false = 正文自己滚动（复杂编辑器）；true = 外壳套一层滚动。
  final bool bodyScrollable;

  /// false = 不显示取消按钮（「没参数」那种只有一个确认键就够的空状态）。
  final bool cancellable;

  /// 点「确定」时校验；返回非空 = 弹窗不关闭并显示这句话。
  final String? Function(Map<String, Object?> values)? validate;

  /// 按钮栏左侧的附加控件（后台运行开关等）。
  final Widget? footerLeading;
  final Listenable? refresh;
  final bool Function(Map<String, Object?>)? canSubmit;

  /// 只读：正文不可操作并压暗，按钮栏只剩「关闭」。
  final bool readOnly;

  /// 紧凑形态：标题 / 正文 / 按钮栏的上下留白收一档。
  final bool dense;

  @override
  State<_TaskParamDialog> createState() => _TaskParamDialogState();
}

class _TaskParamDialogState extends State<_TaskParamDialog> {
  late final Map<String, Object?> _values = <String, Object?>{
    ...widget.initial,
  };

  /// 最近一次点「确定」被校验拦下的原因（用户改任意值后清掉）。
  String? _error;

  @override
  void initState() {
    super.initState();
    widget.refresh?.addListener(_refresh);
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    widget.refresh?.removeListener(_refresh);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final screenH = mq.size.height;
    // 手机（<600dp）：弹窗几乎占满屏（88%），左右只留 12dp；桌面维持原来的 70%/16dp。
    final compact = mq.size.width < kCompactMaxWidth;
    return LayoutBuilder(
      builder: (context, c) {
        // 手机直接按**屏幕宽**收窄（Dialog 自己还要吃 12×2 的 inset）；
        // 桌面沿用原来的「按父级实际宽度」。
        final avail = compact ? mq.size.width - 24 : c.maxWidth;
        final maxW = math.min(widget.maxWidth, avail);
        final minW = math.min(widget.minWidth, maxW);
        final content = Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _header(context),
            const Divider(height: 1),
            // Flexible + 内部滚动：参数再多也只滚内容区，标题和按钮留在原位。
            // 复杂编辑器（`bodyScrollable: false`）自己管滚动，外壳不再套一层。
            Flexible(
              child: Builder(
                builder: (context) {
                  final body = widget.body(
                    context,
                    _values,
                    // 用户改了任意值 → 上一次的校验提示就不该再挂着。
                    (fn) => setState(() {
                      _error = null;
                      fn();
                    }),
                  );
                  if (!widget.bodyScrollable) {
                    return Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: kTaskDialogPad,
                        vertical: widget.dense ? 2 : Gaps.xs,
                      ),
                      child: body,
                    );
                  }
                  return SingleChildScrollView(
                    padding: EdgeInsets.symmetric(
                      horizontal: kTaskDialogPad,
                      vertical: widget.dense ? 2 : Gaps.xs,
                    ),
                    child: body,
                  );
                },
              ),
            ),
            const Divider(height: 1),
            _footer(context),
          ],
        );
        return Dialog(
          // 默认 inset 左右各 40，手机上只剩 331 —— 换成 16（窄屏 12）才够摆下表单。
          insetPadding: EdgeInsets.symmetric(
            horizontal: compact ? 12 : 16,
            vertical: compact ? 12 : 24,
          ),
          clipBehavior: Clip.antiAlias,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minWidth: minW,
              maxWidth: maxW,
              maxHeight: math.min(
                c.maxHeight,
                screenH * (compact ? 0.88 : 0.7),
              ),
            ),
            // 窄屏不做 IntrinsicWidth：直接吃满可用宽度，单列表单才有地方展开。
            child: widget.useIntrinsicWidth && !compact
                ? IntrinsicWidth(child: content)
                : content,
          ),
        );
      },
    );
  }

  Widget _header(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(
      kTaskDialogPad,
      widget.dense ? 6 : Gaps.sm,
      kTaskDialogPad,
      widget.dense ? 2 : Gaps.xs,
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        // 标题旁**不挂问号**（用户 2026-10-14：模式说明那种问号没必要）——
        // 留着的问号只有参数行自己那个。
        Text(
          widget.title,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500),
        ),
        if (widget.subtitle.isNotEmpty) ...[
          const SizedBox(height: Gaps.xs),
          Text(
            widget.subtitle,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: Zm5Text.caption,
              height: 1.35,
              color: context.zc.muted,
            ),
          ),
        ],
      ],
    ),
  );

  Widget _footer(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(
      kTaskDialogPad,
      widget.dense ? 4 : 6,
      kTaskDialogPad,
      widget.dense ? 6 : Gaps.sm,
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (_error != null && _error!.isNotEmpty)
          Padding(
            key: const ValueKey<String>('param-validate-error'),
            padding: const EdgeInsets.only(bottom: 6),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Icon(Icons.error_outline, size: 15, color: context.zc.warn),
                const SizedBox(width: 5),
                Expanded(
                  child: Text(
                    _error!,
                    style: TextStyle(
                      fontSize: Zm5Text.caption,
                      color: context.zc.warn,
                    ),
                  ),
                ),
              ],
            ),
          ),
        Row(
          children: [
            if (widget.readOnly) ...[
              const Spacer(),
              // 只读：没有「保存」，只有「关闭」（返回 null = 什么都没改）。
              Zm5Button(
                key: const ValueKey<String>('param-dialog-close'),
                label: '关闭',
                kind: Zm5ButtonKind.ghost,
                onPressed: () => Navigator.pop(context),
              ),
            ] else ...[
              // 右侧收口（用户 2026-11-12）：`[后台] [取消] [主按钮]` 挨在一
              // 起、统一 8dp 间距；不再用 Spacer 把后台推到左边（那样后台
              // 和取消之间会空一大片，各弹窗观感不一致）。
              const Spacer(),
              if (widget.footerLeading != null) ...[
                widget.footerLeading!,
                const SizedBox(width: Gaps.sm),
              ],
              if (widget.cancellable) ...[
                Zm5Button(
                  key: const ValueKey<String>('param-dialog-cancel'),
                  label: '取消',
                  kind: Zm5ButtonKind.ghost,
                  onPressed: () => Navigator.pop(context),
                ),
                const SizedBox(width: Gaps.sm),
              ],
              Zm5Button(
                key: const ValueKey<String>('param-dialog-ok'),
                label: widget.okLabel,
                kind: Zm5ButtonKind.primary,
                onPressed: (widget.canSubmit?.call(_values) ?? true)
                    ? () {
                        final err = widget.validate?.call(_values);
                        if (err != null && err.isNotEmpty) {
                          setState(() => _error = err);
                          return;
                        }
                        Navigator.pop(context, _values);
                      }
                    : null,
              ),
            ],
          ],
        ),
      ],
    ),
  );
}

/// 「这个任务没参数」的友好空状态（原来是一段裸文字 + 一大片空白）。
class EmptyParamsHint extends StatelessWidget {
  const EmptyParamsHint({super.key});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: Gaps.sm),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          Icons.check_circle_outline,
          size: 26,
          color: context.zc.ok.withValues(alpha: 0.85),
        ),
        const SizedBox(height: Gaps.sm + 2),
        const Text(
          '这个任务没有要填的参数',
          style: TextStyle(fontSize: Zm5Text.body, fontWeight: FontWeight.w500),
        ),
        const SizedBox(height: Gaps.xs),
        Text(
          '会按默认行为执行。',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: Zm5Text.caption, color: context.zc.muted),
        ),
      ],
    ),
  );
}

/// **参数 key → 单位**（秒 / 次 / %）—— 一处定义，刷图配置区与普通任务弹窗**共用**。
///
/// 2026-10-17 的教训：原来兜底一律给「秒」，把高级区那几项战绩（连击 / 法宝次数 /
/// Boss卡次数）全错标成了「秒」。认不出的 key **不给单位**（不猜）。
String paramUnitOf(String key) => switch (key) {
  // 次数类
  'times' ||
  'maxCombo' ||
  'maxComboJitter' ||
  'useMagicWeaponCnt' ||
  'useMagicWeaponCntJitter' ||
  'useBossCardCnt' ||
  'useBossCardCntJitter' => '次',
  // 秒
  'clearSec' || 'jitterSec' || 'intervalSec' => '秒',
  // 百分比
  'bossPct' || 'hpPct' || 'hpJitterPct' => '%',
  _ => '',
};
