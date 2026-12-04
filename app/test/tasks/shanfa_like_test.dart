import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/core/logger.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/tasks/service/executability_engine.dart';
import 'package:zm5/tasks/shanfa_like.dart';
import 'package:zm5/tasks/task.dart';

/// 善法堂点赞：进场景 → 读榜单 → 随机送爱心 → 回原场景。
///
/// 依据：`ManRank.as:194-250`（配额文案 + 送爱心请求体）、
/// `ManRankDisplayEntity.as:55-105`（点 NPC → 赞）、
/// 参考实现 `ref/zm5-assistant/shanfa_api.py`（`type` 传**序号字符串**）与
/// 真服配置（`Scene` 表 13~17 都是善法堂、`Common.loveGiftFreeNum=1`）。
Object? Function(String) _tables() => (t) => switch (t) {
      'Scene' => <String, Object?>{
          '12': <String, Object?>{'id': 12, 'name': '长安城', 'level': 1},
          '13': <String, Object?>{'id': 13, 'name': '善法堂', 'level': 42},
          '14': <String, Object?>{'id': 14, 'name': '善法堂', 'level': 42},
        },
      'Common' => <String, Object?>{
          '1': <String, Object?>{'loveGiftFreeNum': 1, 'loveGiftDropId': 15003},
        },
      _ => null,
    };

DailyContext _daily({
  int sceneId = 12,
  int used = 0,
  int roleLevel = 100,
  Object? info,
}) =>
    DailyContext(
      slot: SlotInfo(index: 0, roleLevel: roleLevel),
      serverTime: DateTime(2026, 10, 30, 12),
      catalog: FunctionOpenCatalog(),
      questMap: const <int, dynamic>{},
      passedLevels: null,
      monthCardData: null,
      liveness: 0,
      roleLevel: roleLevel,
      everyDay: <String, dynamic>{'criticiseTop1': used},
      // 规则 / 任务都从这里读 Common / Scene（引擎侧就是 `ctx.tables`）。
      tables: _tables(),
      rawInfo: info ??
          <String, Object?>{
            'sceneId': sceneId,
            'everyDaySetting': <String, Object?>{'criticiseTop1': used},
          },
    );

/// 假服务端：按路由回包，记录每一次请求（route, body）。
class _Server {
  _Server({this.top1, this.failTop1 = false});

  final Map<String, Object?>? top1;
  final bool failTop1;
  final List<(String, Map<String, Object?>)> calls =
      <(String, Map<String, Object?>)>[];

  Future<Object?> call(String route, Object? body) async {
    final b = <String, Object?>{
      for (final e in (body is Map ? body.entries : const <MapEntry<Object?, Object?>>[]))
        '${e.key}': e.value,
    };
    calls.add((route, b));
    switch (route) {
      case 'scene.userHandler.enterScene':
        return <String, Object?>{'code': 200, 'sceneId': b['sceneId']};
      case 'scene.rankHandler.getAllTop1':
        if (failTop1) {
          return <String, Object?>{'code': 500, 'error': '由于网络原因你已离线'};
        }
        return <String, Object?>{
          'code': 200,
          'data': top1 ??
              <String, Object?>{
                // 宠物榜是数组 → 没有可点对象，必须跳过。
                'type_0': <Object?>[
                  <String, Object?>{'uid': 1, 'name': '宠物'},
                ],
                'type_1': <String, Object?>{'uid': 1001, 'name': '甲', 'score': 9},
                'type_2': <String, Object?>{'uid': 1002, 'name': '乙', 'score': 8},
                'type_3': <String, Object?>{
                  'uid': 1003,
                  'name': '丙',
                  'score': 7,
                },
              },
        };
      case 'scene.userHandler.criticiseTop1Like':
        return <String, Object?>{
          'code': 200,
          'everyDaySetting': <String, Object?>{'criticiseTop1': 1},
          'give': <Object?>[
            <String, Object?>{
              'type': 'item',
              'subType': '10100001',
              'count': 2,
              'isConsume': 0,
            },
          ],
        };
    }
    return <String, Object?>{'code': 200};
  }

  List<String> get routes => <String>[for (final c in calls) c.$1];
}

Future<(TaskResult, _Server)> _run({
  _Server? server,
  DailyContext? daily,
  int seed = 0,
}) async {
  final s = server ?? _Server();
  final c = TaskContext(
    onRequest: s.call,
    log: Logger()..minLevel = LogLevel.error,
    daily: daily ?? _daily(),
    tables: _tables(),
    rng: Random(seed),
  );
  final res = await const ShanfaLikeTask().run(c);
  return (res, s);
}

void main() {
  group('纯逻辑', () {
    test('善法堂场景 id：从 Scene 表按名字取（13、14… 按 id 升序）', () {
      expect(shanfaSceneIds(_tables()), <int>[13, 14]);
      expect(shanfaSceneLevel(_tables()), 42, reason: '进入等级读 Scene.level');
      expect(shanfaSceneIds(null), isEmpty, reason: '缺表 = 空，不猜');
    });

    test('爱心上限：Common.loveGiftFreeNum（读不到 → null，不猜）', () {
      expect(shanfaFreeNum(_tables()('Common')), 1);
      expect(shanfaFreeNum(null), isNull);
      expect(shanfaFreeNum(<String, Object?>{}), isNull);
    });

    test('榜单解析：只收 type_N 的对象；type_0（宠物榜数组）/ 无 uid 跳过', () {
      final targets = shanfaTargetsOf(<String, Object?>{
        'type_0': <Object?>[
          <String, Object?>{'uid': 9},
        ],
        'type_2': <String, Object?>{'uid': 22, 'name': '乙'},
        'type_1': <String, Object?>{'uid': 11, 'name': '甲'},
        'type_3': <String, Object?>{'name': '没有 uid'},
        'type_x': <String, Object?>{'uid': 33},
      });
      expect(targets.map((t) => t.type), <int>[1, 2], reason: '按序号升序、其余跳过');
      expect(targets.first.uid, 11);
      expect(targets.first.label, '甲');
      expect(
        shanfaTargetsOf(<String, Object?>{'type_1': <String, Object?>{'uid': 7}})
            .single
            .label,
        'type_1',
        reason: '没名字就用 type_N 称呼',
      );
      expect(shanfaTargetsOf(null), isEmpty);
    });
  });

  group('配额规则', () {
    final engine = ExecutabilityEngine(FunctionOpenCatalog());
    final task = getDailyTaskInfo('shanfa_like')!;

    test('今日还没送 → 可执行 + 「今日剩 1 次」', () {
      final r = engine.evaluate(task, _daily(used: 0));
      expect(r.state, ExecState.executable);
      expect(r.chipText, contains('今日剩 1 次'));
    });

    test('今日已送过 → 已完成（不误报「不可执行」）', () {
      final r = engine.evaluate(task, _daily(used: 1));
      expect(r.state, ExecState.completed);
      expect(r.chipText, contains('今日已赠送过爱心'));
    });

    test('等级不够 → 不可执行「需 42 级」（门槛来自 Scene.level）', () {
      final r = engine.evaluate(task, _daily(used: 0, roleLevel: 10));
      expect(r.state, ExecState.blocked);
      expect(r.reasons.join(), contains('需 42 级'));
    });
  });

  group('执行', () {
    test('不在善法堂：进场景 → 读榜单 → 送爱心 → 回原场景', () async {
      final (res, server) = await _run();
      expect(res.ok, isTrue, reason: res.message);
      expect(server.routes, <String>[
        'scene.userHandler.enterScene',
        'scene.rankHandler.getAllTop1',
        'scene.userHandler.criticiseTop1Like',
        'scene.userHandler.enterScene',
      ]);
      expect(server.calls[0].$2['sceneId'], 13, reason: '先进第一条善法堂线');
      // 送爱心：uid 是榜单里那位的，type 是**序号字符串**（不是 type_N）。
      final like = server.calls[2].$2;
      expect(like['type'], isIn(<String>['1', '2', '3']));
      expect(like['uid'], isIn(<Object?>['1001', '1002', '1003']));
      // 回原场景（12 = 长安城）。
      expect(server.calls[3].$2['sceneId'], 12, reason: '点完回进善法堂之前的场景');
      expect(res.message, contains('赠送爱心'));
    });

    test('固定种子 → 随机目标确定（同一颗种子每次都挑同一位）', () async {
      final (_, a) = await _run(seed: 7);
      final (_, b) = await _run(seed: 7);
      expect(a.calls[2].$2['uid'], b.calls[2].$2['uid']);
    });

    test('今日次数已用完：一条包都不发', () async {
      final (res, server) = await _run(daily: _daily(used: 1));
      expect(res.ok, isTrue);
      expect(server.calls, isEmpty, reason: '已送过就别再进场景（会白占线）');
      expect(res.message, contains('今日已赠送过爱心'));
    });

    test('已在善法堂：不重复进场景，点完也不回（本来就在里面）', () async {
      final (res, server) = await _run(daily: _daily(sceneId: 13));
      expect(res.ok, isTrue, reason: res.message);
      expect(server.routes, <String>[
        'scene.rankHandler.getAllTop1',
        'scene.userHandler.criticiseTop1Like',
      ]);
    });

    test('榜单读失败：回了原场景，且如实报失败原因', () async {
      final (res, server) = await _run(server: _Server(failTop1: true));
      expect(res.ok, isFalse);
      expect(res.message, contains('榜单读取失败'));
      expect(server.routes.last, 'scene.userHandler.enterScene');
      expect(server.calls.last.$2['sceneId'], 12);
    });

    test('榜单为空：不点赞，回原场景后报失败', () async {
      final (res, server) = await _run(server: _Server(top1: <String, Object?>{}));
      expect(res.ok, isFalse);
      expect(res.message, contains('没有可点赞的对象'));
      expect(server.routes, isNot(contains('scene.userHandler.criticiseTop1Like')));
      expect(server.calls.last.$2['sceneId'], 12);
    });

    test('原场景读不到（没有 sceneId）：进善法堂但**不猜**回哪里', () async {
      final (res, server) = await _run(daily: _daily(info: <String, Object?>{}));
      expect(res.ok, isTrue, reason: res.message);
      expect(
        server.routes.where((r) => r == 'scene.userHandler.enterScene').length,
        1,
        reason: '只进场景、不回（原场景未知不猜）',
      );
      expect(res.message, contains('原场景未知'));
    });
  });
}
