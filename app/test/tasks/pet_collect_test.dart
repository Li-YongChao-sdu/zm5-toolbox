import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/core/logger.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/tasks/pet_collect.dart';
import 'package:zm5/tasks/task.dart';

/// 灵宠采集任务：**先领后开**。
///
/// 依据（反编译源码，2026-10-23）：
/// * `scene.petHandler.getCollectReward {pos, double:0, must:0}` 免费领；
/// * `scene.petHandler.collect {collectId 表键, entityId, gear, pos}`；
/// * `collectData[pos].reward == 0` = 正在采集，非 0 = 已领（位空出来）。
const int _nowMs = 1792723655219;

final Map<String, Object?> _collect = <String, Object?>{
  '101002001': <String, Object?>{
    'id': 50501001,
    'name': '金木',
    'propType': 1002,
    'propTypeName': '木',
    'dungeonId': 1,
    'order': 1,
    'basisCollect': '3;6;12',
    'levelBonus': '1_48,0;49_54,1;55_999,2',
    'levelBonusName': '弱;中;强',
  },
  '101003999': <String, Object?>{
    'id': 50501599,
    'name': '未开图矿',
    'propType': 1003,
    'propTypeName': '矿',
    'dungeonId': 99,
    'order': 2,
    'basisCollect': '3;6;12',
    'levelBonus': '1_48,0',
    'levelBonusName': '弱',
  },
};
final Map<String, Object?> _dungeons = <String, Object?>{
  '1': <String, Object?>{'name': '汤谷'},
  '99': <String, Object?>{'name': '未开图'},
};
final Map<String, Object?> _pets = <String, Object?>{
  '170121101': <String, Object?>{'id': 170121101, 'name': '天马', 'collectGood': 1002},
};

final Map<String, Object?> _vip = <String, Object?>{
  '0': <String, Object?>{'collectGear': 0},
  '3': <String, Object?>{'collectGear': 2},
};

Object? Function(String) _tables() => (t) => switch (t) {
      'Collect' => _collect,
      'Dungeon' => _dungeons,
      'Pet' => _pets,
      'VIP' => _vip,
      _ => null,
    };

Map<String, Object?> _bagPet(String eid) => <String, Object?>{
      'id': '170121101',
      'name': '天马',
      'level': 37,
    };

Map<String, Object?> _slot({
  required String pet,
  required int finishTime,
  int reward = 0,
  int collectId = 101002001,
}) =>
    <String, Object?>{
      'collectId': collectId,
      'petEntityId': pet,
      'gear': 0,
      'finishTime': finishTime,
      'reward': reward,
      'outputCount': 6,
    };

DailyContext _daily({
  required Map<String, Object?> info,
  int vipLevel = 0,
  Map<int, int>? passedLevels = const <int, int>{1: 1},
}) =>
    DailyContext(
      slot: SlotInfo(index: 0),
      serverTime: DateTime.fromMillisecondsSinceEpoch(_nowMs),
      catalog: FunctionOpenCatalog(),
      questMap: const <int, dynamic>{},
      passedLevels: passedLevels,
      monthCardData: null,
      liveness: 0,
      vipLevel: vipLevel,
      rawInfo: info,
      tables: _tables(),
    );

class _Server {
  _Server();

  final List<String> routes = <String>[];
  final List<Object?> bodies = <Object?>[];

  Future<Object?> call(String route, Object? body) async {
    routes.add(route);
    bodies.add(body);
    if (route == 'scene.petHandler.getCollectReward') {
      return <String, Object?>{
        'code': 200,
        'collectData': const <String, Object?>{},
        'give': <Object?>[
          <String, Object?>{'type': 'item', 'subType': '310001', 'count': 6},
        ],
      };
    }
    if (route == 'scene.petHandler.collect') {
      final b = body as Map;
      return <String, Object?>{
        'code': 200,
        'collectData': <String, Object?>{
          '${b['pos']}': _slot(
            pet: '${b['entityId']}',
            finishTime: _nowMs + 3 * 3600 * 1000,
            collectId: int.parse('${b['collectId']}'),
          ),
        },
      };
    }
    return <String, Object?>{'code': 200};
  }
}

Future<(TaskResult, _Server)> _run({
  required Map<String, Object?> info,
  Object? config = const <String, Object?>{},
  _Server? server,
  int vipLevel = 0,
  Map<int, int>? passedLevels = const <int, int>{1: 1},
}) async {
  final s = server ?? _Server();
  final ctx = TaskContext(
    onRequest: s.call,
    log: Logger()..minLevel = LogLevel.error,
    params: <String, Object?>{'petCollect': config},
    daily: _daily(info: info, vipLevel: vipLevel, passedLevels: passedLevels),
    tables: _tables(),
  );
  final res = await const PetCollectTask().run(ctx);
  return (res, s);
}

void main() {
  test('先领后开：领取到点未领的位，再用空位开新一轮', () async {
    final info = <String, Object?>{
      'bag': <String, Object?>{
        'pet': <String, Object?>{'e1': _bagPet('e1')},
      },
      'collectData': <String, Object?>{
        '0': _slot(pet: 'e1', finishTime: _nowMs - 1000),
      },
    };
    final (res, server) = await _run(
      info: info,
      config: <String, Object?>{
        'rows': <Object?>[
          <String, Object?>{'pet': 'e1', 'gear': 0, 'collectId': 101002001},
        ],
      },
    );
    expect(server.routes, <String>[
      'scene.petHandler.getCollectReward',
      'scene.petHandler.collect',
    ]);
    // 用户 2026-10-23：召回只由对话框手动触发，任务自动执行**从不召回**。
    expect(server.routes, isNot(contains('scene.petHandler.resetCollect')));
    final claim = server.bodies.first as Map;
    expect(claim['pos'], 0);
    expect(claim['double'], 0);
    expect(claim['must'], 0);
    final start = server.bodies.last as Map;
    expect(start['collectId'], 101002001);
    expect(start['entityId'], 'e1');
    expect(start['gear'], 0);
    expect(start['pos'], 0);
    expect(res.ok, isTrue);
    expect(res.message, contains('领取 1 位'));
    expect(res.message, contains('开启 1 位'));
    expect(res.message, contains('1 个采集进行中'));
  });

  test('3 个位都在采集 → ok「N 个采集进行中」，不发任何请求', () async {
    final info = <String, Object?>{
      'bag': <String, Object?>{
        'pet': <String, Object?>{
          'e1': _bagPet('e1'),
          'e2': _bagPet('e2'),
          'e3': _bagPet('e3'),
        },
      },
      'collectData': <String, Object?>{
        '0': _slot(pet: 'e1', finishTime: _nowMs + 60000),
        '1': _slot(pet: 'e2', finishTime: _nowMs + 120000),
        '2': _slot(pet: 'e3', finishTime: _nowMs + 180000),
      },
    };
    final (res, server) = await _run(
      info: info,
      config: <String, Object?>{
        'rows': <Object?>[
          <String, Object?>{'pet': 'e1', 'gear': 0, 'collectId': 101002001},
        ],
      },
    );
    expect(server.routes, isEmpty);
    expect(res.ok, isTrue);
    expect(res.message, '3 个采集进行中');
  });

  test('没有配置 → 失败「未配置采集方案」，不发请求', () async {
    final info = <String, Object?>{
      'bag': <String, Object?>{
        'pet': <String, Object?>{'e1': _bagPet('e1')},
      },
      'collectData': const <String, Object?>{},
    };
    final (res, server) = await _run(info: info);
    expect(server.routes, isEmpty);
    expect(res.ok, isFalse);
    expect(res.message, '未配置采集方案');
  });

  test('没有宠物 → 失败「没有可采集的宠物」', () async {
    final info = <String, Object?>{
      'bag': <String, Object?>{'pet': const <String, Object?>{}},
      'collectData': const <String, Object?>{},
    };
    final (res, server) = await _run(
      info: info,
      config: <String, Object?>{
        'rows': <Object?>[
          <String, Object?>{'pet': 'e1', 'gear': 0, 'collectId': 101002001},
        ],
      },
    );
    expect(server.routes, isEmpty);
    expect(res.ok, isFalse);
    expect(res.message, '没有可采集的宠物');
  });

  test('宠物已在采集 → 跳过，不发 collect', () async {
    final info = <String, Object?>{
      'bag': <String, Object?>{
        'pet': <String, Object?>{'e1': _bagPet('e1')},
      },
      'collectData': <String, Object?>{
        '0': _slot(pet: 'e1', finishTime: _nowMs + 60000),
      },
    };
    final (res, server) = await _run(
      info: info,
      config: <String, Object?>{
        'rows': <Object?>[
          <String, Object?>{'pet': 'e1', 'gear': 0, 'collectId': 101002001},
        ],
      },
    );
    expect(server.routes, isEmpty);
    expect(res.ok, isTrue);
    expect(res.message, '1 个采集进行中');
  });

  test('配置按位开启：第 2/3 位的配置分别开在对应位', () async {
    final info = <String, Object?>{
      'bag': <String, Object?>{
        'pet': <String, Object?>{
          'e1': _bagPet('e1'),
          'e2': _bagPet('e2'),
          'e3': _bagPet('e3'),
        },
      },
      'collectData': <String, Object?>{
        '0': _slot(pet: 'e1', finishTime: _nowMs + 60000),
      },
    };
    final (res, server) = await _run(
      info: info,
      config: <String, Object?>{
        'rows': <Object?>[
          <String, Object?>{'pos': 1, 'pet': 'e2', 'gear': 0, 'collectId': 101002001},
          <String, Object?>{'pos': 2, 'pet': 'e3', 'gear': 0, 'collectId': 101002001},
        ],
      },
    );
    expect(server.routes, <String>[
      'scene.petHandler.collect',
      'scene.petHandler.collect',
    ]);
    expect((server.bodies.first as Map)['pos'], 1);
    expect((server.bodies.last as Map)['pos'], 2);
    expect(res.ok, isTrue);
    expect(res.message, contains('开启 2 位'));
  });

  test('材料还没解锁 → 跳过并失败（一项都没开成）', () async {
    final info = <String, Object?>{
      'bag': <String, Object?>{
        'pet': <String, Object?>{'e1': _bagPet('e1')},
      },
      'collectData': const <String, Object?>{},
    };
    final (res, server) = await _run(
      info: info,
      config: <String, Object?>{
        // 101003999 的地图 99 没通关。
        'rows': <Object?>[
          <String, Object?>{'pet': 'e1', 'gear': 0, 'collectId': 101003999},
        ],
      },
    );
    expect(server.routes, isEmpty);
    expect(res.ok, isFalse);
    expect(res.message, contains('被跳过'));
  });

  test('时长超出 VIP 上限 → 跳过，不发 collect', () async {
    final info = <String, Object?>{
      'bag': <String, Object?>{
        'pet': <String, Object?>{'e1': _bagPet('e1')},
      },
      'collectData': const <String, Object?>{},
    };
    final (res, server) = await _run(
      info: info,
      vipLevel: 0,
      config: <String, Object?>{
        'rows': <Object?>[
          <String, Object?>{'pet': 'e1', 'gear': 1, 'collectId': 101002001},
        ],
      },
    );
    expect(server.routes, isEmpty);
    expect(res.ok, isFalse);
  });
}
