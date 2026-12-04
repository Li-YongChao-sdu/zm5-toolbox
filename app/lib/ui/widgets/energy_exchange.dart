import 'package:flutter/material.dart';

import '../theme.dart';
import 'hint_icon.dart';
import 'zm5_count_field.dart';
import 'zm5_switch.dart';

/// 时光能量兑换的两个参数键（任务侧 `TaskParam` 与 UI 共用）。
///
/// UI 只认字符串键（`ui/` 不许 import 任务实现，arch A7），任务侧的正式常量
/// 在 `tasks/time_energy_buy.dart::kExchangeTimesKey / kExchangeFullKey`，两边同值。
const String kExchangeTimesParamKey = 'exchangeTimes';
const String kExchangeFullParamKey = 'exchangeFull';

/// **时光能量兑换：`[次数框] [换满]` 两件套**（用户 2026-11-12 拍板的形态）。
///
/// 一个意思只摆一次：左边框填「免费次数跑完后再换几次」（0 = 不换），
/// 右边一枚简洁开关「换满」= 一路换到换不动为止；开「换满」时次数框置灰不可点。
/// 两件之间只隔 8dp —— 读起来是一件事，不是一个标签加两个散落的控件。
class EnergyExchangeFields extends StatelessWidget {
  const EnergyExchangeFields({
    super.key,
    required this.times,
    required this.onTimes,
    required this.full,
    required this.onFull,
    this.onTimesCommit,
    this.timesKey,
    this.fullKey,
    this.timesMax = 99,
  });

  /// 免费次数跑完后再换几次（0 = 不换）。
  final int times;
  final ValueChanged<int> onTimes;

  /// 换满（一路换到换不动，不看 [times]）。
  final bool full;
  final ValueChanged<bool> onFull;

  /// 次数框失焦时回调（参数弹窗用来落定草稿）。
  final VoidCallback? onTimesCommit;

  final Key? timesKey;
  final Key? fullKey;
  final int timesMax;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Opacity(
          opacity: full ? 0.4 : 1,
          child: IgnorePointer(
            ignoring: full,
            child: SizedBox(
              width: 64,
              child: Zm5CountField(
                key: timesKey,
                value: times,
                max: timesMax,
                onChanged: onTimes,
                onCommit: onTimesCommit,
              ),
            ),
          ),
        ),
        const SizedBox(width: Gaps.sm),
        Zm5SlimToggle(
          key: fullKey,
          value: full,
          label: '换满',
          tooltip: '用时光能量接着换次数，不看换几次；'
              '具体能换多少以游戏内兑换表为准',
          onChanged: () => onFull(!full),
          padHorizontal: 8,
        ),
      ],
    );
  }
}

/// 带标签的整行：`时光能量兑换次数 ? [次数框] [换满]`（刷图项设置弹窗用）。
///
/// 参数弹窗里标签列要跟其它行对齐，那边自己排版，只用 [EnergyExchangeFields]。
class EnergyExchangeRow extends StatelessWidget {
  const EnergyExchangeRow({
    super.key,
    required this.times,
    required this.onTimes,
    required this.full,
    required this.onFull,
    this.hint = '',
    this.timesKey,
    this.fullKey,
  });

  final int times;
  final ValueChanged<int> onTimes;
  final bool full;
  final ValueChanged<bool> onFull;
  final String hint;
  final Key? timesKey;
  final Key? fullKey;

  @override
  Widget build(BuildContext context) => Row(
    children: <Widget>[
      Text(
        kExchangeLabel,
        style: TextStyle(fontSize: Zm5Text.bodySm, color: context.zc.muted),
      ),
      if (hint.isNotEmpty) HintIcon(hint),
      const SizedBox(width: Gaps.sm),
      EnergyExchangeFields(
        times: times,
        onTimes: onTimes,
        full: full,
        onFull: onFull,
        timesKey: timesKey,
        fullKey: fullKey,
      ),
    ],
  );
}

/// 这一项的显示名（两处共用，改文案只改这里）。
const String kExchangeLabel = '时光能量兑换次数';
