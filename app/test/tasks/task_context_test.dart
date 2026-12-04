import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/core/logger.dart';
import 'package:zm5/tasks/task.dart';

/// `TaskContext.request` 是**所有任务发请求的唯一漏斗** —— 公共策略挂在这里，
/// 任务就不必各写一套。目前只有一条：**环境不满足就中止本次任务**。
///
/// 事故背景（真服 2026-10-13）：登高采菊 `begin` 扣次数成功、`end` 报
/// `道具背包空间不足`，任务却继续把当日 3 次免费全烧完 —— 因为"该不该停"
/// 是每个任务自己判的。现在改成漏斗判定：置 [TaskContext.aborted] 之后
/// **一个包都不再发**，任务既有的「这一包被拒 → 收尾」写法自然停手。
void main() {
  TaskContext ctxWith(
    Future<Object?> Function(String route, Object? body) onRequest,
  ) =>
      TaskContext(
        onRequest: onRequest,
        log: Logger()..minLevel = LogLevel.error,
      );

  test('背包满 → 中止，之后**不再发请求**（只返回哨兵）', () async {
    final sent = <String>[];
    final ctx = ctxWith((route, body) async {
      sent.add(route);
      if (route == 'a') return <String, Object?>{'code': 200};
      if (route == 'b') {
        return <String, Object?>{'code': 500, 'error': '道具背包空间不足'};
      }
      // 中止后不该再走到这里 —— 真到了就是漏发。
      return <String, Object?>{'code': 200, 'error': '不该发生'};
    });

    await ctx.request('a');
    expect(ctx.aborted, isFalse);

    await ctx.request('b');
    expect(ctx.aborted, isTrue);
    expect(ctx.abortReason, '道具背包空间不足');

    // 再来两条：不发网络、回哨兵（tasks 的 serverError 能认出来）。
    final r1 = await ctx.request('c');
    final r2 = await ctx.request('d');
    expect(sent, <String>['a', 'b'], reason: '中止后一个包都不许发');
    expect(serverError(r1), isNotNull);
    expect(serverError(r2), contains('已中止'));
    expect(ctx.summarize(), contains('已中止'));
  });

  test('普通失败（非背包）**不**中止 —— 该继续就继续', () async {
    final sent = <String>[];
    final ctx = ctxWith((route, body) async {
      sent.add(route);
      if (route == 'a') return <String, Object?>{'code': 500, 'error': '次数已用完'};
      return <String, Object?>{'code': 200};
    });

    await ctx.request('a');
    expect(ctx.aborted, isFalse, reason: '「次数用完」是任务自己收尾的事，不是环境不满足');
    await ctx.request('b');
    expect(sent, <String>['a', 'b'], reason: '普通失败照发');
    expect(ctx.summarize(), contains('次数已用完'));
  });

  test('progress 用 progressLine 拼文本（数字在前、条在最后）', () async {
    final log = Logger()..minLevel = LogLevel.debug;
    final seen = <LogRecord>[];
    final sub = log.stream.listen(seen.add);
    final ctx = TaskContext(
      onRequest: (r, b) async => <String, Object?>{'code': 200},
      log: log,
    );

    // 进行中行：同一次任务共用一行（可刷新）。
    ctx.progress(
      label: '登高采菊',
      done: 2,
      total: 3,
      phase: '打图中',
      elapsed: const Duration(seconds: 14),
      totalTime: const Duration(seconds: 40),
      fraction: 14 / 40,
    );
    await pumpEventQueue();
    expect(seen.last.message, '登高采菊 · 2/3 · 打图中 0:14/0:40 ▰▰▱▱▱▱');
    expect(seen.last.progressId, isNotNull);
    expect(seen.last.isInProgress, isTrue);

    // 收尾：发一条 ended 记录（UI 据它删掉进行中行），不再产出「结算」定稿行。
    ctx.finishProgress();
    await pumpEventQueue();
    expect(seen.last.ended, isTrue);
    expect(seen.last.progressId, isNotNull);
    expect(seen.last.isInProgress, isFalse);
    await sub.cancel();
    await log.close();
  });

  test('结算行：获得 / 消耗 / 失败实时刷新；收尾把进度+结算两条都删掉', () async {
    final log = Logger()..minLevel = LogLevel.debug;
    final seen = <LogRecord>[];
    final sub = log.stream.listen(seen.add);
    final ctx = TaskContext(
      onRequest: (route, body) async {
        if (route == 'bad') {
          return <String, Object?>{'code': 500, 'error': '次数已用完'};
        }
        return <String, Object?>{
          'code': 200,
          'give': <Object?>[
            <String, Object?>{'type': 'item', 'subType': '101', 'count': 2},
          ],
        };
      },
      log: log,
      itemName: (id) => switch (id) {
        '101' => '血荆棘',
        '201' => '回元露',
        _ => null,
      },
    );

    ctx.progress(label: '刷图', done: 1, total: 2);
    await ctx.request('ok');
    await pumpEventQueue();
    final first = seen.lastWhere((r) => r.isSettle);
    expect(first.message, '获得 血荆棘×2');

    ctx.noteUsed('201', 1);
    await pumpEventQueue();
    final second = seen.lastWhere((r) => r.isSettle);
    expect(second.message, '获得 血荆棘×2 · 消耗 回元露×1');
    expect(second.progressId, first.progressId, reason: '两行共用同一个 id');

    await ctx.request('bad');
    await pumpEventQueue();
    expect(seen.lastWhere((r) => r.isSettle).message, contains('失败 1 项'));

    ctx.finishProgress();
    await pumpEventQueue();
    expect(
      seen.where((r) => r.ended).map((r) => r.live).toSet(),
      <LiveKind>{LiveKind.progress, LiveKind.settle},
      reason: '进度行与结算行一起收尾（只留引擎那条结果行）',
    );
    await sub.cancel();
    await log.close();
  });

  test('刷图那种 `201 背包满`（syncDropInfo 领取被拒）也认', () async {
    final sent = <String>[];
    final ctx = ctxWith((route, body) async {
      sent.add(route);
      return <String, Object?>{'code': 201, 'error': '在线背包空间不足'};
    });

    await ctx.request('scene.copyHandler.syncDropInfo');
    expect(ctx.aborted, isTrue);
    await ctx.request('scene.copyHandler.syncDropInfo');
    expect(sent, hasLength(1), reason: '背包满之后不再逐件空发');
  });

  // ------------------------------------------------------------------
  // 日志分级口径（`docs/STYLE.md` §9）：info/warn 给用户看，内部细节走 debug。
  // ------------------------------------------------------------------

  test('用户可见日志（info/warn）里不出现裸路由名 / 裸币种 id；获得明细只在 debug', () async {
    final log = Logger(); // 默认 debug：debug 仍记录，正好用来分辨级别
    final ctx = TaskContext(
      onRequest: (r, b) async => <String, Object?>{
        'code': 200,
        'give': <Object?>[
          <String, Object?>{'type': 'coin', 'subType': 'arenaMoney', 'count': 100},
        ],
      },
      log: log,
      // 生产里 `itemName` 经 `rewardItemName` 带 `ObjectType` 表 → 解析成中文名。
      itemName: (id) => id == 'arenaMoney' ? '擂台币' : null,
    );

    await ctx.request('scene.arenaHandler.endArenaBattle');
    final visible = log
        .recent()
        .where((r) => r.level.severity >= LogLevel.info.severity)
        .map((r) => r.message)
        .toList();
    expect(visible.any((m) => m.contains('scene.')), isFalse,
        reason: '路由名只许进 debug');
    expect(visible.any((m) => m.contains('arenaMoney')), isFalse,
        reason: '裸币种 id 不该出现在用户眼前');
    // 获得明细仍在 debug（供排障），且已解析成中文名。
    expect(
      log.recent().any(
          (r) => r.level == LogLevel.debug && r.message.contains('擂台币+100')),
      isTrue,
    );
    expect(ctx.gainedSummary, contains('擂台币+100'));
  });

  test('summarize 去掉失败项里的路由名（用户看不懂 `scene.xxx`）', () async {
    final ctx = TaskContext(
      onRequest: (r, b) async => <String, Object?>{'code': 500, 'error': '战力不足'},
      log: Logger()..minLevel = LogLevel.error,
    );
    await ctx.request('scene.copyHandler.sweep');
    expect(ctx.summarize(), contains('战力不足'));
    expect(ctx.summarize(), isNot(contains('scene.')));
  });
}