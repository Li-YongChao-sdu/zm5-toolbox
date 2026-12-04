import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/core/logger.dart';
import 'package:zm5/tasks/dungeon_run.dart';
import 'package:zm5/tasks/dungeon_run_sweep.dart';
import 'package:zm5/tasks/service/rate_limit.dart';
import 'package:zm5/tasks/task.dart';

/// 停止（刷图两种粒度）—— 规则见 `docs/DEV.md §0.1`「停止」：
/// * **普通关**（`Dungeon.difficult == 0`）→ 立刻收手：不再等剩余时长、不结算，
///   发一次 `win:0` 的 `finishSingleCopy`（= 官方「退出地图」）；
/// * **精英 / 其他有惩罚的关** → 这一轮跑完（正常 `win:1` 结算），下一轮不再开。
void main() {
  // 扫荡节奏器是**进程级**状态：每条用例从「本进程还没扫荡过」开始。
  setUp(sweepPacer.resetForTest);

  Object? tables(String t) => switch (t) {
        'Dungeon' => <String, Object?>{
            // 普通关：difficult 0，无 closeType（不翻牌）
            '1': <String, Object?>{
              'id': 1,
              'name': '碧玉阁',
              'difficult': 0,
              'needLevel': 1,
              'prevId': '-1',
              'closeType': 2,
            },
            // 精英关：difficult 1 + 每日 2 次 + 翻牌（closeType 1）
            '30060': <String, Object?>{
              'id': 30060,
              'name': '天墉城',
              'isShowList': 1,
              'difficult': 1,
              'needLevel': 20,
              'sceneId': 5,
              'closeType': 1,
              'dailyCountMax': 2,
              'canTakeItem': 1,
            },
          },
        _ => null,
      };

  /// 刷图一轮会发的包：create → (syncDropInfo) → finishSingleCopy → (getCard/turnCard)。
  Future<({List<(String, Object?)> calls, TaskContext ctx, TaskResult res})> runDungeon(
    int mid, {
    required int times,
    required bool Function() shouldStop,
    void Function(String route, Object? body)? onCall,
  }) async {
    final calls = <(String, Object?)>[];
    final ctx = TaskContext(
      shouldStop: shouldStop,
      onRequest: (route, body) async {
        calls.add((route, body));
        onCall?.call(route, body);
        if (route.endsWith('createSinglePlayerCopy')) {
          return <String, Object?>{
            'code': 200,
            'rnd': 1,
            'drops': <Object?>[
              <String, Object?>{
                'type': 'item',
                'subType': '101005001',
                'count': 1,
              },
            ],
          };
        }
        if (route.endsWith('getCard')) {
          return <String, Object?>{
            'code': 200,
            'items': <Object?>['101005002'],
          };
        }
        return <String, Object?>{'code': 200};
      },
      // 等待接缝：不真等；进度/中断的切片逻辑照跑。
      sleep: (d) async {},
      log: Logger()..minLevel = LogLevel.error,
      params: <String, Object?>{
        'mid': mid,
        'times': times,
        'intervalSec': 0,
        'clearSec': 30,
        'jitterSec': 0,
      },
      tables: tables,
    );
    final res = await DungeonRunTask().run(ctx);
    return (calls: calls, ctx: ctx, res: res);
  }

  test('普通关：点停止 → 立刻退出地图（win:0），不等剩余时长、不结算、不翻牌', () async {
    var stop = false;
    final r = await runDungeon(
      1,
      times: 2,
      shouldStop: () => stop,
      // 用户在第 1 轮**进本之后**点了停止（真实场景：进度行已经在走）。
      onCall: (route, _) {
        if (route.endsWith('createSinglePlayerCopy')) stop = true;
      },
    );
    final finishes =
        r.calls.where((c) => c.$1.endsWith('finishSingleCopy')).toList();
    expect(finishes, hasLength(1), reason: '只发一次退出包');
    expect((finishes.single.$2! as Map)['win'], 0, reason: '退出地图 = win:0');
    expect((finishes.single.$2! as Map)['star'], 0);
    expect((finishes.single.$2! as Map)['killMonsterCnt'], 0);
    expect(r.calls.where((c) => c.$1.endsWith('createSinglePlayerCopy')),
        hasLength(1), reason: '第 2 轮不该再进本');
    expect(r.calls.where((c) => c.$1.endsWith('getCard')), isEmpty);
    expect(r.calls.where((c) => c.$1.endsWith('turnCard')), isEmpty);
    expect(r.ctx.stopped, isTrue);
    expect(r.res.ok, isTrue, reason: '停止不是失败');
    expect(r.res.message, contains('退出地图'));
  });

  test('精英关：点停止 → 这一轮照常结算（win:1），第 2 轮不再开', () async {
    var stop = false;
    final r = await runDungeon(
      30060,
      times: 2,
      shouldStop: () => stop,
      onCall: (route, _) {
        if (route.endsWith('finishSingleCopy')) stop = true;
      },
    );
    final finishes =
        r.calls.where((c) => c.$1.endsWith('finishSingleCopy')).toList();
    expect(finishes, hasLength(1));
    expect((finishes.single.$2! as Map)['win'], 1, reason: '这一轮要正常结算');
    expect(r.calls.where((c) => c.$1.endsWith('createSinglePlayerCopy')),
        hasLength(1), reason: '第 2 轮不该再进本');
    expect(r.ctx.stopped, isTrue);
    expect(r.res.message, contains('1/2 轮'));
  });

  test('判不了难度（缺 Dungeon 行）→ 按有惩罚处理：跑完本轮再停', () async {
    var stop = false;
    final calls = <(String, Object?)>[];
    final ctx = TaskContext(
      shouldStop: () => stop,
      onRequest: (route, body) async {
        calls.add((route, body));
        if (route.endsWith('createSinglePlayerCopy')) {
          return <String, Object?>{'code': 200, 'rnd': 1, 'drops': <Object?>[]};
        }
        if (route.endsWith('finishSingleCopy')) stop = true;
        return <String, Object?>{'code': 200};
      },
      sleep: (d) async {},
      log: Logger()..minLevel = LogLevel.error,
      params: <String, Object?>{
        'mid': 424242, // 表里没有 → difficult 未知
        'times': 2,
        'intervalSec': 0,
        'clearSec': 5,
        'jitterSec': 0,
      },
      tables: tables,
    );
    final res = await DungeonRunTask().run(ctx);
    final finishes =
        calls.where((c) => c.$1.endsWith('finishSingleCopy')).toList();
    expect(finishes, hasLength(1));
    expect((finishes.single.$2! as Map)['win'], 1, reason: '不猜、不退地图');
    expect(ctx.stopped, isTrue);
    expect(res.ok, isTrue);
  });

  test('扫荡：点停止 → 这一发扫完就停，下一发不再发', () async {
    var stop = false;
    final calls = <(String, Object?)>[];
    final ctx = TaskContext(
      shouldStop: () => stop,
      onRequest: (route, body) async {
        calls.add((route, body));
        // 扫荡是单包原子操作：这一发回来之后点停止。
        if (route.endsWith('sweep')) stop = true;
        return <String, Object?>{'code': 200};
      },
      sleep: (d) async {},
      log: Logger()..minLevel = LogLevel.error,
      params: const <String, Object?>{},
      tables: tables,
    );
    final res = await dungeonRunSweep(ctx, 30060, 2, intervalSec: 0);
    expect(calls.where((c) => c.$1.endsWith('sweep')), hasLength(1));
    expect(ctx.stopped, isTrue);
    expect(res.ok, isTrue);
    expect(res.message, contains('1/2 轮'));
  });
}
