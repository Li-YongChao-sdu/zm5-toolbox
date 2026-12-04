import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/core/logger.dart';

/// 「进行中」行的记录通道（用户 2026-10-15 / 2026-11-12）：
///
/// * **只进 UI 流** —— 同一 [LogRecord.progressId] 反复调用由 UI 原地替换那行，
///   **不进历史**（不追加历史行）；
/// * **不落盘** —— 每秒的刷新绝不写进 `zm5.log`（否则文件被刷爆）；
/// * 收尾用 [Logger.progressEnd] 发一条 `ended` 记录 —— UI 据此**删掉**那条进行中行
///   （任务结束后只留引擎那一条结果行），同样不进历史、不落盘。
void main() {
  test('debugOnce：同一个 key 只进历史一次', () async {
    final log = Logger()..minLevel = LogLevel.debug;
    log.debugOnce('webview:dir', 'login', 'WebView2 数据目录');
    log.debugOnce('webview:dir', 'login', 'WebView2 数据目录');
    log.debugOnce('other', 'login', '另一条');
    await pumpEventQueue();
    expect(
      log.recent().map((r) => r.message).toList(),
      <String>['WebView2 数据目录', '另一条'],
    );
    await log.close();
  });

  test('progress 只进流、不进历史（同 id 连发两条 → UI 原地替换，不追加）', () async {
    final log = Logger()..minLevel = LogLevel.debug;
    final seen = <LogRecord>[];
    final sub = log.stream.listen(seen.add);

    log.info('task', '普通行');
    log.progress('p1', '进行中 A');
    log.progress('p1', '进行中 B');
    await pumpEventQueue();

    expect(
      seen.where((r) => r.progressId == 'p1').map((r) => r.message).toList(),
      <String>['进行中 A', '进行中 B'],
      reason: 'UI 靠同一个 id 认出"同一行"，两次刷新都发到流上',
    );
    expect(seen.first.isInProgress, isFalse, reason: '普通行不是进行中');
    expect(seen.first.progressId, isNull);

    expect(
      log.recent().map((r) => r.message).toList(),
      <String>['普通行'],
      reason: '进行中行**不进历史**（不追加历史行）',
    );
    await sub.cancel();
    await log.close();
  });

  test('progressEnd 收尾：发 ended 记录让 UI 删行；不进历史', () async {
    final log = Logger()..minLevel = LogLevel.debug;
    final seen = <LogRecord>[];
    final sub = log.stream.listen(seen.add);

    log.progress('p1', '进行中');
    log.progressEnd('p1');
    await pumpEventQueue();

    expect(log.recent(), isEmpty, reason: '进行中 / 收尾行都不进历史');
    final end = seen.last;
    expect(end.progressId, 'p1', reason: '收尾记录仍带 id —— UI 据它认出要删哪一行');
    expect(end.ended, isTrue);
    expect(end.isInProgress, isFalse);
    await sub.cancel();
    await log.close();
  });

  test('settle：结算行与进度行同 id、角色不同；只进流、收尾删行（2026-11-12）',
      () async {
    final log = Logger()..minLevel = LogLevel.debug;
    final seen = <LogRecord>[];
    final sub = log.stream.listen(seen.add);

    log.progress('p1', '进度 1/2');
    log.settle('p1', '获得 血荆棘×2');
    log.settle('p1', '获得 血荆棘×2 · 消耗 回元露×1');
    log.progressEnd('p1');
    log.settleEnd('p1');
    await pumpEventQueue();

    final settles =
        seen.where((r) => r.live == LiveKind.settle && !r.ended).toList();
    expect(settles.map((r) => r.message).toList(), <String>[
      '获得 血荆棘×2',
      '获得 血荆棘×2 · 消耗 回元露×1',
    ]);
    expect(settles.every((r) => r.progressId == 'p1'), isTrue,
        reason: '与进度行共用一个 id（同一次任务）');
    expect(
        seen
            .where((r) => r.live == LiveKind.progress && !r.ended)
            .single
            .message,
        '进度 1/2');
    final ended = seen.where((r) => r.ended).toList();
    expect(ended.map((r) => r.live).toList(),
        <LiveKind>[LiveKind.progress, LiveKind.settle],
        reason: '两种角色各删各的那一行');
    expect(log.recent(), isEmpty, reason: '结算行也不进历史');
    await sub.cancel();
    await log.close();
  });

  test('落盘只写普通行：进行中刷新与收尾都不进文件', () async {
    final dir = Directory.systemTemp.createTempSync('zm5_logger');
    final path = '${dir.path}${Platform.pathSeparator}zm5.log';
    final log = Logger()..minLevel = LogLevel.debug;
    log.attachFile(path);
    try {
      log.info('task', '普通行');
      for (var t = 0; t < 5; t++) {
        log.progress('p1', '进行中 $t');
      }
      log.progressEnd('p1');
      await log.close();

      final text = File(path).readAsStringSync();
      expect(text.contains('进行中'), isFalse,
          reason: '进行中行（每秒刷新）**绝不写进文件**，否则日志被刷爆');
      expect(text.contains('普通行'), isTrue);
    } finally {
      try {
        dir.deleteSync(recursive: true);
      } on Object {
        /* Windows 上偶发占用，忽略 */
      }
    }
  });
}
