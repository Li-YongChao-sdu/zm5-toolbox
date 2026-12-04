import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/core/logger.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/domain/garden.dart';
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/tasks/garden.dart';
import 'package:zm5/tasks/task.dart';

/// 联盟药园任务（用户 2026-10-27 口径）：
/// * 顺序固定：**浇满琼浆（或等盟友）→ 收保底 → 铲除 → 重种**；
/// * 开关关（默认）= 等盟友，涨不满就什么都不发；
/// * 开关开 = 自己浇，**琼浆道具不够就停在原地不铲**，只提示；
/// * 成长中的地永不铲；不开垦、不催熟、不碰盟友药园。
const int _nowMs = 1793000000000;
const int _uid = 4242;
const int _plant = 180000001;

/// 真实种子道具 id（101033000 + order；表里的 505 段 id 是废弃的，见 domain 解析）。
const String _seed = '101033001';
const String _pulpProp = '101026003';

final Map<String, Object?> _gardenPlant = <String, Object?>{
  '180000001': <String, Object?>{
    'id': 90000001,
    'name': '经验瑶草',
    'seedPropId': 50516521,
    'fruiCount': 5,
    'fertilizePropId': 50512979,
    'fertilizePropNum': 2,
    'order': 1,
  },
  '180000002': <String, Object?>{
    'id': 90000002,
    'name': '去灵花',
    'seedPropId': 50516522,
    'fruiCount': 5,
    'fertilizePropId': 50512979,
    'fertilizePropNum': 2,
    'order': 2,
  },
};

final Map<String, Object?> _props = <String, Object?>{
  '101033001': <String, Object?>{'name': '经验瑶草种子'},
  '101033002': <String, Object?>{'name': '去灵花种子'},
  '101026003': <String, Object?>{'name': '琼浆'},
};

Object? Function(String) _tables() => (t) => switch (t) {
  'GardenPlant' => _gardenPlant,
  'Prop' => _props,
  _ => null,
};

Map<String, Object?> _soil({
  int plantId = _plant,
  int? finishTime,
  int pickNum = 0,
  int fertilizeNum = 0,
}) => <String, Object?>{
  'plantId': plantId,
  'createTime': _nowMs - 7200000,
  'finishTime': finishTime ?? _nowMs - 1000,
  'needTime': 7200000,
  'pickNum': pickNum,
  'fertilizeNum': fertilizeNum,
  'wateringNum': 0,
};

Map<String, Object?> _garden({
  int soilCnt = 1,
  required Map<String, Object?> soils,
}) => <String, Object?>{
  'uid': _uid,
  'soilCnt': soilCnt,
  'serverTime': _nowMs,
  'soil': soils,
};

/// 假的药园服务端：按收到的动作改自己的那份 `garden`，再把新的 `garden` 回给任务。
class _Server {
  _Server(Map<String, Object?> initial) : garden = initial;

  Map<String, Object?> garden;
  final List<String> routes = <String>[];
  final List<Object?> bodies = <Object?>[];

  Map<String, Object?> get _soilMap =>
      (garden['soil'] as Map? ?? const <String, Object?>{}).cast<String, Object?>();

  Future<Object?> call(String route, Object? body) async {
    routes.add(route);
    bodies.add(body);
    final b = body is Map ? body : const <String, Object?>{};
    final pos = '${b['soilIndex']}';
    final soils = Map<String, Object?>.of(_soilMap);
    switch (route) {
      case kGardenPickRoute:
        final cur = (soils[pos]! as Map).cast<String, Object?>();
        soils[pos] = <String, Object?>{...cur, 'pickNum': 1};
      case kGardenPulpRoute:
        final cur = (soils[pos]! as Map).cast<String, Object?>();
        soils[pos] = <String, Object?>{
          ...cur,
          'fertilizeNum': (cur['fertilizeNum'] as num).toInt() + 1,
        };
      case kGardenUprootRoute:
        soils.remove(pos);
      case kGardenSowRoute:
        soils[pos] = _soil(
          plantId: (b['plantId'] as num).toInt(),
          finishTime: _nowMs + 1200000,
        );
      case kGardenInfoRoute:
        break;
    }
    garden = <String, Object?>{...garden, 'soil': soils};
    return <String, Object?>{
      'code': 200,
      'garden': garden,
      if (route == kGardenPickRoute)
        'give': <Object?>[
          <String, Object?>{'type': 'item', 'subType': '50853497', 'count': 1},
        ],
    };
  }
}

DailyContext _daily(Map<String, Object?> info) => DailyContext(
  slot: SlotInfo(index: 0),
  serverTime: DateTime.fromMillisecondsSinceEpoch(_nowMs),
  catalog: FunctionOpenCatalog(),
  questMap: const <int, dynamic>{},
  passedLevels: const <int, int>{},
  monthCardData: null,
  liveness: 0,
  rawInfo: info,
  tables: _tables(),
);

Future<(TaskResult, _Server)> _run({
  required Map<String, Object?> initial,
  Object? config,
  int seedCount = 10,
  int pulpCount = 10,
  _Server? server,
}) async {
  final s = server ?? _Server(initial);
  final ctx = TaskContext(
    onRequest: s.call,
    log: Logger()..minLevel = LogLevel.error,
    params: <String, Object?>{'garden': config},
    daily: _daily(<String, Object?>{'garden': initial}),
    tables: _tables(),
    // 背包按**道具 id 字符串**查（`info.bag.item` 的键就是字符串）。
    bagCount: (id) => switch (id) {
      _seed => seedCount,
      '101033002' => seedCount,
      _pulpProp => pulpCount,
      _ => 0,
    },
  );
  final res = await const GardenTask().run(ctx);
  return (res, s);
}

Map<String, Object?> _config({
  int plantId = _plant,
  bool pulp = false,
  bool onlyHarvest = false,
}) =>
    <String, Object?>{
      'rows': <Object?>[
        <String, Object?>{'pos': 0, 'plantId': plantId},
      ],
      'pulp': pulp,
      'onlyHarvest': onlyHarvest,
    };

void main() {
  test('琼浆已满：收保底 → 铲除 → 重种，body 带 targetId', () async {
    final (res, server) = await _run(
      initial: _garden(soils: <String, Object?>{'0': _soil(fertilizeNum: 4)}),
      config: _config(),
    );
    expect(server.routes, <String>[
      kGardenInfoRoute,
      kGardenPickRoute,
      kGardenUprootRoute,
      kGardenSowRoute,
    ]);
    final pick = server.bodies[1]! as Map;
    expect(pick['plantId'], _plant);
    expect(pick['soilIndex'], 0);
    expect(pick['ticket'], 0);
    expect(pick['targetId'], _uid);
    final sow = server.bodies[3]! as Map;
    expect(sow, <String, Object?>{'plantId': _plant, 'soilIndex': 0, 'type': 0});
    expect(res.ok, isTrue);
    expect(res.message, contains('收 1 块'));
    expect(res.message, contains('铲 1 块'));
    expect(res.message, contains('种 1 块'));
  });

  test('仅收菜：收保底 → 铲除就停，不重种（用户 2026-10-27）', () async {
    final (res, server) = await _run(
      initial: _garden(soils: <String, Object?>{'0': _soil(fertilizeNum: 4)}),
      config: _config(onlyHarvest: true),
    );
    expect(server.routes, <String>[
      kGardenInfoRoute,
      kGardenPickRoute,
      kGardenUprootRoute,
    ]);
    expect(res.ok, isTrue);
    expect(res.message, contains('收 1 块'));
    expect(res.message, contains('铲 1 块'));
    expect(res.message, isNot(contains('种')));
  });

  test('琼浆没满 + 开关关（默认）：一个变更包都不发，产出「等盟友」', () async {
    final (res, server) = await _run(
      initial: _garden(soils: <String, Object?>{'0': _soil(fertilizeNum: 1)}),
      config: _config(),
    );
    expect(server.routes, <String>[kGardenInfoRoute]);
    expect(res.ok, isTrue);
    expect(res.message, contains('等盟友浇琼浆 1 块'));
  });

  test('开关开 + 道具够：自己浇满（4 次）再收、铲、种', () async {
    final (res, server) = await _run(
      initial: _garden(soils: <String, Object?>{'0': _soil(fertilizeNum: 0)}),
      config: _config(pulp: true),
      pulpCount: 20,
    );
    expect(
      server.routes.where((r) => r == kGardenPulpRoute).length,
      4, // fruiCount 5 → 最多被浇 4 次
    );
    expect(server.routes.last, kGardenSowRoute);
    expect(res.ok, isTrue);
    expect(res.message, contains('浇琼浆 4 次'));
    expect(res.message, contains('收 1 块'));
  });

  test('开关开 + 道具不够：浇到用完就停，**不铲**', () async {
    final (res, server) = await _run(
      initial: _garden(soils: <String, Object?>{'0': _soil(fertilizeNum: 0)}),
      config: _config(pulp: true),
      pulpCount: 3, // 每次 2 个 → 只够 1 次
    );
    expect(server.routes, <String>[
      kGardenInfoRoute,
      kGardenPulpRoute,
    ]);
    expect(server.routes, isNot(contains(kGardenPickRoute)));
    expect(server.routes, isNot(contains(kGardenUprootRoute)));
    expect(res.ok, isTrue);
    expect(res.message, contains('琼浆不够'));
    expect(res.message, contains('没铲'));
  });

  test('成长中的地：不碰，产出「N 块地在长」', () async {
    final (res, server) = await _run(
      initial: _garden(
        soilCnt: 2,
        soils: <String, Object?>{
          '0': _soil(finishTime: _nowMs + 90 * 60000),
          '1': _soil(finishTime: _nowMs + 30 * 60000),
        },
      ),
      config: _config(),
    );
    expect(server.routes, <String>[kGardenInfoRoute]);
    expect(res.ok, isTrue);
    expect(res.message, '2 块地在长，最早 30 分钟');
  });

  test('空地：按坑位配置种下', () async {
    final (res, server) = await _run(
      initial: _garden(soils: const <String, Object?>{}),
      config: _config(),
    );
    expect(server.routes, <String>[kGardenInfoRoute, kGardenSowRoute]);
    expect(res.ok, isTrue);
    expect(res.message, contains('种 1 块'));
  });

  test('上趟铲除失败留下的「已收未铲」：这一趟直接铲掉重种', () async {
    final (res, server) = await _run(
      initial: _garden(
        soils: <String, Object?>{'0': _soil(pickNum: 1, fertilizeNum: 4)},
      ),
      config: _config(),
    );
    expect(server.routes, <String>[
      kGardenInfoRoute,
      kGardenUprootRoute,
      kGardenSowRoute,
    ]);
    expect(res.ok, isTrue);
  });

  test('没有配置、地也空着 → 失败（条目暂停标红，等人来配）', () async {
    final (res, server) = await _run(
      initial: _garden(soils: const <String, Object?>{}),
      config: null,
    );
    expect(server.routes, <String>[kGardenInfoRoute]);
    expect(res.ok, isFalse);
    expect(res.message, contains('没有可以种的地块'));
  });

  test('没开垦一块地 → 失败（只读一次，不发变更包）', () async {
    final (res, server) = await _run(
      initial: _garden(soilCnt: 0, soils: const <String, Object?>{}),
      config: _config(),
    );
    expect(server.routes, <String>[kGardenInfoRoute]);
    expect(res.ok, isFalse);
    expect(res.message, contains('没有已开垦'));
  });

  test('读不到药园 → 失败并带服务端原因', () async {
    final s = _Server(_garden(soils: const <String, Object?>{}));
    final ctx = TaskContext(
      onRequest: (route, body) async => <String, Object?>{'code': 500, 'error': '不在联盟'},
      log: Logger()..minLevel = LogLevel.error,
      params: <String, Object?>{'garden': _config()},
      daily: _daily(const <String, Object?>{}),
      tables: _tables(),
    );
    final res = await const GardenTask().run(ctx);
    expect(res.ok, isFalse);
    expect(res.message, contains('不在联盟'));
    expect(s.routes, isEmpty);
  });

  test('药园任务永远不进「今日已做完」（循环型）', () {
    expect(gardenFinished(_daily(const <String, Object?>{}), const {}), isFalse);
  });
}
