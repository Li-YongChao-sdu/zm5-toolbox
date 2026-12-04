import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/core/progress_bar.dart';

/// 进度行（D 风格）：数字在前、条在最后；不编造比例；条按时间等分。
void main() {
  group('barText（按时间等分：第 k 格在进度到 k/width 时亮）', () {
    test('细条按比例填格（▰/▱，默认 6 格）', () {
      expect(barText(0), '▱▱▱▱▱▱');
      expect(barText(1), '▰▰▰▰▰▰');
      expect(barText(0.5), '▰▰▰▱▱▱');
      expect(barText(0.34), '▰▰▱▱▱▱');
      expect(barText(0.5, width: 10), '▰▰▰▰▰▱▱▱▱▱');
    });

    test('起步 0 格；第 1 格约在 17%（=1/6）亮；f==1 整条全亮', () {
      // 起步（f≈0）**不再给"安慰格"** —— 时间没到就不亮（用户 2026-10-15「时间对齐」）。
      expect(barText(0.01), '▱▱▱▱▱▱',
          reason: '1/6≈17% 之前 0 格，不再"走一步就亮一格"');
      // 第 1 格：1/6 前后差一点点，必须是 0 → 1。
      expect(barText(1 / 6 - 0.01), '▱▱▱▱▱▱');
      expect(barText(1 / 6 + 0.01), '▰▱▱▱▱▱', reason: '第 1 格约在 1/6≈17% 亮');
      // 第 2 格：2/6 前后差一点点，必须是 1 → 2。
      expect(barText(2 / 6 - 0.01), '▰▱▱▱▱▱');
      expect(barText(2 / 6 + 0.01), '▰▰▱▱▱▱');
      // 差一点点不满：最后一格留到 f==1 才亮。
      expect(barText(0.999), '▰▰▰▰▰▱', reason: '差一点点也还差最后一格');
      expect(barText(1), '▰▰▰▰▰▰', reason: '最后一格在倒计时结束时才亮');
    });

    test('越界 / NaN / width 非法不画怪东西', () {
      expect(barText(-3), '▱▱▱▱▱▱');
      expect(barText(9), '▰▰▰▰▰▰');
      expect(barText(double.nan), '▱▱▱▱▱▱');
      expect(barText(0.5, width: 0), '▰▰▰▱▱▱', reason: 'width 非法回退默认 6');
    });
  });

  group('clockText', () {
    test('m:ss；≥1 小时才带小时位', () {
      expect(clockText(Duration.zero), '0:00');
      expect(clockText(const Duration(seconds: 12)), '0:12');
      expect(clockText(const Duration(minutes: 1, seconds: 5)), '1:05');
      expect(clockText(const Duration(minutes: 30)), '30:00');
      expect(clockText(const Duration(hours: 1, minutes: 2, seconds: 3)), '1:02:03');
      expect(clockText(const Duration(seconds: -5)), '0:00');
    });
  });

  group('progressLine（D 风格一行）', () {
    test('刷图：轮次 + 本轮时间 + 阶段 + 条', () {
      expect(
        progressLine(
          label: '刷图',
          done: 3,
          total: 10,
          phase: '打图中',
          elapsed: const Duration(seconds: 12),
          totalTime: const Duration(seconds: 30),
          fraction: 0.4,
        ),
        '刷图 · 3/10 · 打图中 0:12/0:30 ▰▰▱▱▱▱',
      );
    });

    test('次数型任务：只有计数 + 条（登高采菊）', () {
      expect(
        progressLine(label: '登高采菊', done: 3, total: 5, fraction: 0.6),
        '登高采菊 · 3/5 ▰▰▰▱▱▱',
      );
    });

    test('纯时间型：没轮次也要能显示已用/总时长', () {
      expect(
        progressLine(
          phase: '下载配置包',
          elapsed: const Duration(seconds: 8),
          totalTime: const Duration(seconds: 20),
          fraction: 0.4,
        ),
        '下载配置包 0:08/0:20 ▰▰▱▱▱▱',
      );
    });

    test('给不出总时长：只写"已用"（不编造比例）', () {
      expect(
        progressLine(
          label: '刷图',
          done: 3,
          total: 10,
          phase: '领取掉落 40/200',
          elapsed: const Duration(seconds: 35),
          fraction: 0.93,
        ),
        '刷图 · 3/10 · 领取掉落 40/200 已用 0:35 ▰▰▰▰▰▱',
      );
    });

    test('什么都没给：空串（调用方别乱画）', () {
      expect(progressLine(), '');
      expect(progressLine(label: '刷图'), '刷图');
      expect(progressLine(done: 3, total: 10), '3/10');
    });

    test('倒计时只写「已用/总时长」（用户 2026-11-12：不再叠「剩余 0:18」）', () {
      expect(
        progressLine(
          label: '刷图',
          done: 3,
          total: 10,
          phase: '打图中',
          elapsed: const Duration(seconds: 12),
          totalTime: const Duration(seconds: 30),
          fraction: 0.4,
        ),
        '刷图 · 3/10 · 打图中 0:12/0:30 ▰▰▱▱▱▱',
      );
    });

    test('多图/多组任务：scope 插在名字与计数之间', () {
      expect(
        progressLine(
          label: '凌霄宝殿',
          scope: '第 2/5 关',
          done: 3,
          total: 10,
          phase: '打图中',
          fraction: 0.4,
        ),
        '凌霄宝殿 · 第 2/5 关 · 3/10 · 打图中 ▰▰▱▱▱▱',
      );
      expect(
        progressLine(label: '星斗幻境', scope: '第 1/3 组', done: 2, total: 4),
        '星斗幻境 · 第 1/3 组 · 2/4',
      );
    });
  });
}
