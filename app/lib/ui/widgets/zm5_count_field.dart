import 'package:flutter/material.dart';

import '../theme.dart';

/// **紧凑次数输入框**（刷图表格的次数列 / 时光能量兑换 / 保留数量共用）。
///
/// 行为（用户 2026-11-03 七轮定的）：
/// * 没填 = 0，框里**真实显示 0**（不是灰色占位符）；
/// * 点进去（聚焦）时文本是 `0` → 清空，光标落空框；
/// * 失焦时为空 → 回显 `0`；
/// * 外部改值（切模式 / 换关卡）→ 未聚焦时同步显示，**聚焦中不覆盖**
///   用户正在敲的内容；
/// * 超过 [max] 就地夹回（不让框里留着一个会被悄悄截断的数）。
class Zm5CountField extends StatefulWidget {
  const Zm5CountField({
    super.key,
    required this.value,
    required this.max,
    required this.onChanged,
    this.onCommit,
  });

  /// 配置里的次数（0 = 不刷 / 不换）。
  final int value;

  /// 允许的上限（超过按上限记）。
  final int max;

  final ValueChanged<int> onChanged;

  /// 失焦时回调（参数弹窗用它「落定」草稿，表格里不需要）。
  final VoidCallback? onCommit;

  @override
  State<Zm5CountField> createState() => _Zm5CountFieldState();
}

class _Zm5CountFieldState extends State<Zm5CountField> {
  late final TextEditingController _c = TextEditingController(
    text: _textOf(widget.value),
  );
  late final FocusNode _f = FocusNode()..addListener(_onFocus);

  static String _textOf(int v) => '$v';

  bool get _focused => _f.hasFocus;

  void _onFocus() {
    if (_focused) {
      // 进来就把 0 清掉：光标和 0 不重叠。
      if (_c.text.trim() == '0') {
        _c.value = const TextEditingValue(
          text: '',
          selection: TextSelection.collapsed(offset: 0),
        );
      }
    } else if (_c.text.trim().isEmpty) {
      _c.text = '0';
    }
    setState(() {});
    if (!_focused) widget.onCommit?.call();
  }

  @override
  void didUpdateWidget(covariant Zm5CountField old) {
    super.didUpdateWidget(old);
    // 外部改值（扫荡填上限 / 换模式）：聚焦中不动用户正在敲的文本。
    if (!_focused) {
      final want = _textOf(widget.value);
      if (_c.text != want) _c.text = want;
    }
  }

  @override
  void dispose() {
    _f.dispose();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final zc = context.zc;
    return SizedBox(
      height: 28,
      child: TextField(
        controller: _c,
        focusNode: _f,
        textAlign: TextAlign.center,
        textAlignVertical: TextAlignVertical.center,
        keyboardType: TextInputType.number,
        style: const TextStyle(fontSize: Zm5Text.body),
        decoration: InputDecoration(
          isDense: true,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 6,
            vertical: 6,
          ),
          border: const OutlineInputBorder(),
          // 兜底：极端情况下框里既没字也没焦点，也让人知道这里是 0。
          hintText: _focused ? null : '0',
          hintStyle: TextStyle(fontSize: Zm5Text.body, color: zc.muted),
        ),
        onChanged: (v) {
          final n = int.tryParse(v.trim()) ?? 0;
          final clamped = n.clamp(0, widget.max);
          if (clamped != n) {
            final t = '$clamped';
            _c.value = TextEditingValue(
              text: t,
              selection: TextSelection.collapsed(offset: t.length),
            );
          }
          if (clamped != widget.value) widget.onChanged(clamped);
        },
      ),
    );
  }
}
