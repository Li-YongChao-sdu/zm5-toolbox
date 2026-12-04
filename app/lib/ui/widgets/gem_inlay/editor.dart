import 'package:flutter/material.dart';

import '../../../services/gem_inlay_ui.dart';
import '../../../tasks/task.dart';
import '../../tokens.dart';
import '../zm5_checkbox.dart';
import '../zm5_dropdown.dart';

/// 「宝石镶嵌」的专用配置正文（`TaskParamKind.custom` + `editor: 'gemInlay'`）。
///
/// 模式只有两种：
/// * 高战力 —— 把所有宝石里战力最高的挑给角色 1；
/// * 自定义 —— 先按用户勾选的宝石类型过滤，再按战力挑（12 类两列排布，
///   顺序与炼丹炉「宝石合成」一致）。
class GemInlayEditor extends StatefulWidget {
  const GemInlayEditor({
    super.key,
    required this.ctx,
    required this.config,
    required this.onChanged,
  });

  final DailyContext ctx;
  final Map<String, Object?> config;
  final ValueChanged<Map<String, Object?>> onChanged;

  @override
  State<GemInlayEditor> createState() => _GemInlayEditorState();
}

class _GemInlayEditorState extends State<GemInlayEditor> {
  late String _mode;
  late Set<String> _types;
  Map<String, Object?>? _lastSent;

  @override
  void initState() {
    super.initState();
    _load(widget.config);
    if (!_configEquals(widget.config, _json())) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _emit();
      });
    }
  }

  @override
  void didUpdateWidget(covariant GemInlayEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    final sent = _lastSent;
    if (sent == null || !_configEquals(widget.config, sent)) {
      _load(widget.config);
    }
  }

  void _load(Map<String, Object?> config) {
    final mode = '${config[kGemInlayModeKey] ?? ''}'.trim();
    _mode = mode == kGemInlayModeCustom
        ? kGemInlayModeCustom
        : kGemInlayModeHighPower;
    final raw = config[kGemInlayTypesKey];
    if (raw is List) {
      _types = <String>{
        for (final v in raw)
          if (kGemTypes.any((t) => t.attr == '$v')) '$v',
      };
    } else {
      // 第一次打开：默认只勾攻爆幸闪生命魔法，其余按需再加。
      _types = <String>{...kGemInlayDefaultTypes};
    }
  }

  Map<String, Object?> _json() => <String, Object?>{
        ...widget.config,
        kGemInlayModeKey: _mode,
        kGemInlayTypesKey: <String>[
          for (final t in kGemTypes)
            if (_types.contains(t.attr)) t.attr,
        ],
      };

  void _emit() {
    final json = _json();
    _lastSent = json;
    widget.onChanged(json);
  }

  static bool _configEquals(Map<String, Object?> a, Map<String, Object?> b) {
    if (a.length != b.length) return false;
    for (final e in a.entries) {
      if (!b.containsKey(e.key)) return false;
      final x = e.value;
      final y = b[e.key];
      if (x is List && y is List) {
        if (x.length != y.length) return false;
        for (var i = 0; i < x.length; i++) {
          if ('${x[i]}' != '${y[i]}') return false;
        }
      } else if (x is Map && y is Map) {
        if (!_configEquals(
          x.cast<String, Object?>(),
          y.cast<String, Object?>(),
        )) {
          return false;
        }
      } else if ('$x' != '$y') {
        return false;
      }
    }
    return true;
  }

  void _toggleType(String attr) {
    setState(() {
      if (!_types.remove(attr)) _types.add(attr);
    });
    _emit();
  }

  @override
  Widget build(BuildContext context) {
    final zc = context.zc;
    return SingleChildScrollView(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Row(
            children: <Widget>[
              Text(
                kGemInlayModeLabel,
                style: TextStyle(fontSize: Zm5Text.bodySm, color: zc.muted),
              ),
              const SizedBox(width: Gaps.sm),
              Zm5Select<String>(
                key: const ValueKey<String>('gem-inlay-mode'),
                value: _mode,
                items: <Zm5Option<String>>[
                  for (final m in kGemInlayModes)
                    Zm5Option<String>(m.key, m.label),
                ],
                onChanged: (v) {
                  if (v == _mode) return;
                  setState(() => _mode = v);
                  _emit();
                },
                minWidth: 96,
                maxWidth: 160,
                fitContent: true,
              ),
            ],
          ),
          if (_mode == kGemInlayModeCustom) ...<Widget>[
            const SizedBox(height: Gaps.md),
            Text(
              '选择宝石类型',
              style: TextStyle(fontSize: Zm5Text.bodySm, color: zc.muted),
            ),
            const SizedBox(height: Gaps.xs),
            // 两列排布、顺序与炼丹炉「宝石合成」一致（用户 2026-11-12）。
            for (var i = 0; i < kGemDisplayOrder.length; i += 2)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 1),
                child: Row(
                  children: <Widget>[
                    Expanded(child: _typeRow(kGemDisplayOrder[i])),
                    const SizedBox(width: Gaps.md),
                    Expanded(child: _typeRow(kGemDisplayOrder[i + 1])),
                  ],
                ),
              ),
          ],
        ],
      ),
    );
  }

  Widget _typeRow(String attr) {
    final type = gemTypeOfAttr(attr);
    if (type == null) return const SizedBox.shrink();
    return Zm5CheckRow(
      checkboxKey: ValueKey<String>('gem-inlay-type-$attr'),
      value: _types.contains(attr),
      onChanged: (_) => _toggleType(attr),
      label: type.label,
    );
  }
}
