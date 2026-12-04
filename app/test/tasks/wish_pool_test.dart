import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/core/logger.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/tasks/service/rules/wish_pool.dart';
import 'package:zm5/tasks/task.dart';
import 'package:zm5/tasks/wish_pool.dart';

/// 许愿池：每日 3 池、单池上限按角色等级、只许优先级列表里的道具。
///
/// 依据：`Tips[538]`（每天 3 个池、单池上限 10）、`WPItem.as:82-106`、
/// `WishPoolProxy.as:73-143/266-302`。回包形状按 `getWishPoolInfo` 的
/// `{curKey,lastKey,cur,last}` + `everyWeekSetting.wish` 模拟。
Map<Object?, Object?> _row({
  required int id,
  required int pos,
  required int unionType,
  required String name,
  required String des,
  String costs = '1000,2000,3000,4000,5000,6000,7000,8000,9000,10000',
}) =>
    <Object?, Object?>{
      'id': id,
      'wishPos': pos,
      'unionType': unionType,
      'name': name,
      'des': des,
      'wishCount': 10,
      'consume_count': costs,
      'weight': 100,
    };

final Map<String, Object?> _wish = <String, Object?>{
  '10300001': _row(
    id: 10300001,
    pos: 3,
    unionType: 0,
    name: '彻悟池',
    des: '1级宝石盒',
  ),
  '10300002': _row(
    id: 10300002,
    pos: 3,
    unionType: 0,
    name: '彻悟池',
    des: '万能强化石',
  ),
  '10400001': _row(
    id: 10400001,
    pos: 4,
    unionType: 0,
    name: '无量池',
    des: '2级宝石盒',
  ),
  '10714001': _row(
    id: 10714001,
    pos: 43,
    unionType: 14,
    name: '轮回池',
    des: '1级宝石盒',
  ),
  '10814001': _row(
    id: 10814001,
    pos: 44,
    unionType: 14,
    name: '圆满池',
    des: '紫色羽毛',
  ),
};

Object? Function(String) _tables() => (t) => switch (t) {
      'Wish' => _wish,
      'WishCommon' => <String, Object?>{
          '1': <String, Object?>{'wishMax': 3, 'maxLevel': 10},
        },
      _ => null,
    };

DailyContext _daily({
  int roleLevel = 100,
  int camp = 0,
  int spirit = 100000000,
  Map<String, Object?> everyWeek = const <String, Object?>{},
  Map<String, Object?>? wishPool,
  Map<String, Object?> stepParams = const <String, Object?>{},
  Map<String, Map<String, Object?>> stepParamsByType =
      const <String, Map<String, Object?>>{},
}) =>
    DailyContext(
      slot: SlotInfo(index: 0, roleLevel: roleLevel),
      serverTime: DateTime(2026, 10, 20, 12),
      catalog: FunctionOpenCatalog(),
      questMap: const <int, dynamic>{},
      passedLevels: null,
      monthCardData: null,
      liveness: 0,
      roleLevel: roleLevel,
      leagueCamp: camp,
      spirit: spirit,
      everyWeek: everyWeek,
      wishPool: wishPool,
      stepParams: stepParams,
      stepParamsByType: stepParamsByType,
      tables: _tables(),
    );

/// 假服务端：记住每一期每个 pos 的次数，按回包形状返回。
class _FakeWishServer {
  _FakeWishServer({
    required this.cells,
    this.lastPos = const <int, int>{},
    this.lastHasReward = false,
  });

  final List<int> cells;
  final String lastKey = 'd0';
  final Map<int, int> lastPos;
  final bool lastHasReward;
  final Map<String, Map<int, int>> periods = <String, Map<int, int>>{
    'd1': <int, int>{},
  };
  final List<String> routes = <String>[];
  final List<Object?> bodies = <Object?>[];
  int rewardClaims = 0;

  Map<Object?, Object?> everyWeek() => <Object?, Object?>{
        'wish': <Object?, Object?>{
          'd1': <Object?, Object?>{
            'pos': <String, int>{
              for (final e in periods['d1']!.entries) '${e.key}': e.value,
            },
          },
          lastKey: <Object?, Object?>{
            'pos': <String, int>{
              for (final e in lastPos.entries) '${e.key}': e.value,
            },
            if (lastHasReward) 'reward': <String, int>{'1': 1},
          },
        },
      };

  Future<Object?> call(String route, Object? body) async {
    routes.add(route);
    bodies.add(body);
    if (route == 'scene.activityHandler.getWishPoolInfo') {
      return <Object?, Object?>{
        'code': 200,
        'curKey': 'd1',
        'lastKey': lastKey,
        'cur': <Object?>[
          for (final id in cells)
            <Object?, Object?>{'id': id, 'poscnt': 0, 'pos': 0},
        ],
        'last': <Object?>[],
        'everyWeekSetting': everyWeek(),
      };
    }
    if (route == 'scene.activityHandler.wish') {
      final id = '${(body as Map)['wishId']}';
      final r = _wish[id]! as Map;
      final pos = r['wishPos'] as int;
      final used = periods['d1']![pos] ?? 0;
      final costs = '${r['consume_count']}'.split(',').map(int.parse).toList();
      final cost = costs[used];
      periods['d1']![pos] = used + 1;
      return <Object?, Object?>{
        'code': 200,
        'wishData': <Object?>[],
        'everyWeekSetting': everyWeek(),
        'consume': <Object?>[
          <String, Object?>{'type': 'coin', 'subType': 'spirit', 'count': cost},
        ],
      };
    }
    if (route == 'scene.activityHandler.getWishReward') {
      rewardClaims++;
      return <Object?, Object?>{
        'code': 200,
        'give': <Object?>[
          <String, Object?>{'type': 'item', 'subType': '101098001', 'count': 1},
        ],
      };
    }
    return <String, Object?>{'code': 200};
  }
}

Future<(TaskResult, _FakeWishServer)> _run(
  _FakeWishServer server, {
  required List<String> priority,
  DailyContext? ctx,
}) async {
  final c = TaskContext(
    onRequest: (route, body) => server.call(route, body),
    log: Logger()..minLevel = LogLevel.error,
    daily: ctx ?? _daily(),
    tables: _tables(),
    params: <String, Object?>{'priority': priority},
  );
  final res = await const WishPoolTask().run(c);
  return (res, server);
}

void main() {
  group('纯逻辑', () {
    test('单池上限 = ceil(角色等级 / wishCount) - 2，夹 1~maxLevel', () {
      expect(wishPerPoolLimit(100, 10, 10), 8);
      expect(wishPerPoolLimit(120, 10, 10), 10);
      expect(wishPerPoolLimit(10, 10, 10), 1);
      expect(wishPerPoolLimit(0, 10, 10), 1);
      expect(wishPerPoolLimit(100, 0, 10), 8, reason: 'wishCount=0 用 10 兜底');
    });

    test('清单按 des 去重、按池对分组', () {
      final cs = wishCandidates(_wish);
      expect(cs.map((e) => e.des).toSet(), <String>{
        '1级宝石盒',
        '万能强化石',
        '2级宝石盒',
        '紫色羽毛',
      });
      expect(cs.firstWhere((e) => e.des == '1级宝石盒').group, '彻悟 · 轮回');
    });

    test('配置参数：优先级清单来自 Wish 热表；空清单被 validator 拦下', () {
      final ps = wishPoolParams(_daily());
      expect(ps.map((p) => p.key), <String>['priority']);
      final priority = ps.single;
      expect(priority.kind, TaskParamKind.order);
      expect(priority.options.length, 4);
      expect(priority.options, contains('1级宝石盒'));
      expect(priority.validator!(<String, Object?>{}), isNotEmpty);
      expect(
        priority.validator!(<String, Object?>{
          'priority': <Object?>['1级宝石盒'],
        }),
        isNull,
      );
    });

    test('状态规则：按服务端快照算可许愿次数 / 可领昨日奖励 / 已完成', () {
      final info = DailyTaskInfo.fromTaskInfo(
        const WishPoolTask().info,
        rules: const <String>['wishPool'],
      );
      final rule = WishPoolRule();
      final fact = <String, Object?>{
        'curKey': 'd1',
        'lastKey': 'd0',
        'cur': <Object?>[
          <String, Object?>{'id': '10300001'},
        ],
      };
      final params = <String, Map<String, Object?>>{
        'wish_pool': <String, Object?>{
          'priority': <Object?>['1级宝石盒'],
        },
      };

      final open = _daily(
        wishPool: fact,
        everyWeek: <String, Object?>{
          'wish': <String, Object?>{
            'd1': <String, Object?>{'pos': <String, int>{}},
          },
        },
        stepParamsByType: params,
      );
      expect(rule.isCompleted(open, info), isFalse);
      expect(rule.inlineDetail(open, info), '可许愿 8 次');

      final done = _daily(
        wishPool: fact,
        everyWeek: <String, Object?>{
          'wish': <String, Object?>{
            'd1': <String, Object?>{
              'pos': <String, int>{'3': 8},
            },
          },
        },
        stepParamsByType: params,
      );
      expect(rule.isCompleted(done, info), isTrue);
      expect(rule.inlineDetail(done, info), '今日已许满');

      final claim = _daily(
        wishPool: fact,
        everyWeek: <String, Object?>{
          'wish': <String, Object?>{
            'd1': <String, Object?>{
              'pos': <String, int>{'3': 8},
            },
            'd0': <String, Object?>{
              'pos': <String, int>{'3': 2},
            },
          },
        },
        stepParamsByType: params,
      );
      expect(rule.isCompleted(claim, info), isFalse);
      expect(rule.inlineDetail(claim, info), '可领昨日奖励');

      // 任务列表里没配优先级（还没加入方案）也要能看到次数：按今日开放的全部池算。
      final noPriority = _daily(
        wishPool: fact,
        everyWeek: <String, Object?>{
          'wish': <String, Object?>{
            'd1': <String, Object?>{'pos': <String, int>{}},
          },
        },
      );
      expect(rule.isCompleted(noPriority, info), isFalse);
      expect(rule.inlineDetail(noPriority, info), '可许愿 8 次');
    });

    test('可见池 = 世界池 + 本阵营池；只取 Wish 行里的 pos', () {
      final cur = <Object?>[
        <String, Object?>{'id': '10300001'},
        <String, Object?>{'id': '10400001'},
        <String, Object?>{'id': '10714001'},
        <String, Object?>{'id': '10814001'},
      ];
      final world = wishVisibleCells(cur, _wish, 0);
      expect(world.map((e) => e.des).toList(), <String>['1级宝石盒', '2级宝石盒']);
      final camp = wishVisibleCells(cur, _wish, 4);
      expect(camp.map((e) => e.des).toList(), <String>[
        '1级宝石盒',
        '2级宝石盒',
        '1级宝石盒',
        '紫色羽毛',
      ]);
    });
  });

  group('执行', () {
    test('只许优先级里的池；没列出的池一次都不碰', () async {
      final (res, s) = await _run(
        _FakeWishServer(cells: <int>[10300001, 10400001, 10714001]),
        priority: <String>['1级宝石盒'],
        ctx: _daily(camp: 4),
      );
      expect(res.ok, isTrue, reason: res.message);
      // 1级宝石盒 在 10300001（世界）和 10714001（阵营）各一个池；
      // 角色 100 级 → 每池 8 次，共 16 次。
      expect(s.periods['d1']![3], 8);
      expect(s.periods['d1']![43], 8);
      expect(s.periods['d1']![4], isNull, reason: '2级宝石盒不在优先级里，不碰');
      expect(s.routes.where((r) => r.endsWith('.wish')).length, 16);
      expect(res.message, contains('1级宝石盒 16 次'));
    });

    test('每天最多 3 个不同池；第 4 个优先池跳过', () async {
      final (res, s) = await _run(
        _FakeWishServer(
          cells: <int>[10300001, 10300002, 10400001, 10714001, 10814001],
        ),
        priority: <String>['1级宝石盒', '万能强化石', '2级宝石盒', '紫色羽毛'],
        ctx: _daily(camp: 4),
      );
      expect(res.ok, isTrue, reason: res.message);
      // 前 3 个池各 8 次；第 4 个（紫色羽毛 / pos44）不许。
      expect(s.periods['d1']![3], 8);
      expect(s.periods['d1']![4], 8);
      expect(s.periods['d1']![43], 8);
      expect(s.periods['d1']![44], isNull);
      expect(res.message, contains('今日已选满 3 个池'));
    });

    test('灵魂不足 → 停在还能付得起的那一次', () async {
      final (res, s) = await _run(
        _FakeWishServer(cells: <int>[10300001]),
        priority: <String>['1级宝石盒'],
        ctx: _daily(spirit: 3500),
      );
      expect(res.ok, isTrue, reason: res.message);
      // 1000 + 2000 = 3000，下一次 3000 付不起 → 只许 2 次。
      expect(s.periods['d1']![3], 2);
      expect(res.message, contains('灵魂不足'));
    });

    test('领昨日奖励：lastKey 有 pos 且没 reward → 发 getWishReward', () async {
      final (res, s) = await _run(
        _FakeWishServer(cells: <int>[10300001], lastPos: <int, int>{3: 2}),
        priority: <String>['1级宝石盒'],
      );
      expect(res.ok, isTrue, reason: res.message);
      expect(s.rewardClaims, 1);
      expect(res.message, contains('已领昨日奖励'));
    });

    test('已经领过奖励 → 不再发 getWishReward', () async {
      final (res, s) = await _run(
        _FakeWishServer(
          cells: <int>[10300001],
          lastPos: <int, int>{3: 2},
          lastHasReward: true,
        ),
        priority: <String>['1级宝石盒'],
      );
      expect(res.ok, isTrue, reason: res.message);
      expect(s.rewardClaims, 0);
    });

    test('优先级为空 → 不发任何包，返回失败提示', () async {
      final (res, s) = await _run(
        _FakeWishServer(cells: <int>[10300001]),
        priority: const <String>[],
      );
      expect(res.ok, isFalse);
      expect(res.message, contains('未设置优先级清单'));
      expect(s.routes, isEmpty);
    });

    test('今日开放池没有优先道具 → 不许愿，但仍领昨日奖励', () async {
      final (res, s) = await _run(
        _FakeWishServer(cells: <int>[10400001], lastPos: <int, int>{3: 2}),
        priority: <String>['1级宝石盒'],
      );
      expect(res.ok, isTrue);
      expect(res.message, contains('没有优先道具'));
      expect(res.message, contains('已领昨日奖励'));
      expect(s.routes, <String>[
        'scene.activityHandler.getWishPoolInfo',
        'scene.activityHandler.getWishReward',
      ]);
    });
  });
}
