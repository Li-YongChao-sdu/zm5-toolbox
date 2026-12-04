/// 日志里的**一行进度**（D 风格，唯一实现）。
///
/// 形状（数字在前、条在最后 —— 复制 / `grep` 时数字最好认）：
///
/// ```
/// 凌霄宝殿 3/10 · 打图中 0:12/0:30 ▰▰▰▰▱▱
/// 凌霄宝殿 · 第 2/5 关 · 3/10 · 打图中 0:12/0:30 ▰▰▰▰▱▱
/// 登高采菊 3/5 ▰▰▰▱▱
/// ```
///
/// 规矩：
/// * **不编造比例** —— 给不出 `total` / 总时长就不画那一段（宁可少显示，
///   也不要画一条假的进度）；
/// * **条按时间等分** —— 第 k 格在进度走到 `k/width` 时才亮（见 [barText]），
///   所以"亮了几格"就等于"时间走到了第几个 `1/width`"（时间对齐）；
/// * 条用 `▰▱`（比 `█░` 纤细，配 12px 等宽字更好看），默认 6 格；
/// * 时间一律 `m:ss`（超过 1 小时才是 `h:mm:ss`）。
library;

/// 细进度条：`▰▰▰▰▱▱`（[fraction] 会被夹到 0..1）。
///
/// **按时间等分**：`filled = floor(fraction * width)` —— 第 k 格在
/// `fraction` 达到 `k/width` 时才亮。
/// * **起步（f≈0）= 0 格**：不再"有一点点就至少给一格"（那样第 1 格会在
///   时间没到时先亮，破坏时间对齐）；
/// * 默认 `width=6` → 第 1 格约在 **17%（=1/6）** 亮、第 2 格约 33%、…；
/// * **`fraction == 1` 时整条全亮**（最后一格在倒计时结束时才亮起）。
String barText(double fraction, {int width = 6}) {
  final w = width > 0 ? width : 6;
  final f = fraction.isNaN ? 0.0 : fraction.clamp(0.0, 1.0);
  final filled = (f * w).floor();
  return '▰' * filled + '▱' * (w - filled);
}

/// `m:ss`（≥1 小时才带小时位）。
String clockText(Duration d) {
  final s = d.inSeconds < 0 ? 0 : d.inSeconds;
  final h = s ~/ 3600, m = (s % 3600) ~/ 60, sec = s % 60;
  String two(int v) => v < 10 ? '0$v' : '$v';
  return h > 0 ? '$h:${two(m)}:${two(sec)}' : '$m:${two(sec)}';
}

/// 一行进度（**只进日志**）。
///
/// * [label]：当前在跑什么（刷图任务用**地图名**）；
/// * [scope]：更大一圈的进度（多图/多组任务才有），如 `第 2/5 关`、`第 1/3 组`；
/// * [done]/[total]：次数型（第几轮 / 共几轮）—— 两个都给才显示；
/// * [elapsed]/[totalTime]：时间型（`0:12/0:30`）—— 给不出总时长就只写已用；
/// * [fraction]：条的比例（通常是**当前这一轮**的进度）；null = 不画条；
/// * [phase]：阶段词（`打图中` / `领取掉落 40/200`）。
String progressLine({
  String label = '',
  String? scope,
  int? done,
  int? total,
  Duration? elapsed,
  Duration? totalTime,
  String? phase,
  double? fraction,
  int width = 6,
}) {
  final time = elapsed == null
      ? ''
      : (totalTime != null
          ? '${clockText(elapsed)}/${clockText(totalTime)}'
          : '已用 ${clockText(elapsed)}');
  // 头部：`凌霄宝殿 · 第 2/5 关 · 3/10`（空着的那段不写）。
  final head = <String>[
    if (label.isNotEmpty) label,
    if (scope != null && scope.isNotEmpty) scope,
    if (done != null && total != null) '$done/$total',
  ].join(' · ');
  // 阶段与时间合成一段（`打图中 0:12/0:30`）—— 读起来是一句话，也短。
  final step = <String>[
    if (phase != null && phase.isNotEmpty) phase,
    if (time.isNotEmpty) time,
  ].join(' ');

  final parts = <String>[
    if (head.isNotEmpty) head,
    if (step.isNotEmpty) step,
  ];
  final bar = fraction == null ? '' : ' ${barText(fraction, width: width)}';
  return '${parts.join(' · ')}$bar'.trim();
}
