import 'package:flutter/material.dart';

import '../../tokens.dart';

/// 养成/配方行里的**开关小片**（选中态蓝框、未选中灰框）。
///
/// 原来长在 `grow_panel.dart` 里；2026-11-07 二次拆分后养成面板退场，
/// 只剩「炼丹炉 · 合成」编辑器还用它，就搬出来单住。
class GrowChip extends StatelessWidget {
  const GrowChip({
    super.key,
    required this.label,
    required this.on,
    required this.onTap,
  });

  final String label;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final zc = context.zc;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(Radii.card),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
        decoration: BoxDecoration(
          color: on ? zc.info.withValues(alpha: 0.14) : Colors.transparent,
          borderRadius: BorderRadius.circular(Radii.card),
          border: Border.all(
            color: on
                ? zc.info.withValues(alpha: 0.55)
                : zc.muted.withValues(alpha: 0.30),
            width: 0.5,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: Zm5Text.bodySm,
            color: on ? zc.info : zc.muted,
          ),
        ),
      ),
    );
  }
}
