import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/core/logger.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/domain/dungeon_bag.dart';
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/tasks/dungeon_item_task.dart';
import 'package:zm5/tasks/dungeon_items.dart';
import 'package:zm5/tasks/task.dart';

class _SampleRandom implements Random {
  _SampleRandom(this.sample);
  final double sample;
  @override
  bool nextBool() => sample >= .5;
  @override
  double nextDouble() => sample;
  @override
  int nextInt(int max) => (sample * max).floor();
}

class _Fixture {
  _Fixture({this.settings = const {}, this.topLevel, this.randomSample = 0});

  final Map<int, bool> settings;
  final bool? topLevel;
  final double randomSample;
  int keys = 20;
  int mid = 0;
  int turn = 0;
  final turns = <int, int>{};
  final costs = <int>[];

  Object? table(String name) => switch (name) {
    'Dungeon' => {
      for (final id in [40010, 40020])
        '$id': {
          'id': id,
          'name': '噩梦$id',
          'isShowList': 1,
          'difficult': 2,
          'needLevel': 1,
          'prevId': '-1',
          'closeType': 1,
        },
    },
    'DungeonGrade' => {
      for (final id in [40010, 40020])
        '$id': {'id': id, 'treasureShareId': 1400200},
    },
    'DungeonRoute' => {'levels': <String, Object?>{}},
    'Prop' => {
      '101006501': {'id': 101006501, 'isConsume': 0},
      '101098002': {'id': 101098002, 'isConsume': 0},
    },
    _ => null,
  };

  Future<TaskResult> run(List<int> levels) async {
    final params = <String, Object?>{
      'cfg': {
        'levels': {
          for (final level in levels) '$level': {'times': 1},
        },
      },
      if (topLevel != null) 'nightmareDynamicCards': topLevel,
    };
    final ctx = TaskContext(
      params: params,
      rng: _SampleRandom(randomSample),
      log: Logger()..minLevel = LogLevel.error,
      tables: table,
      sleep: (_) async {},
      bagCount: (id) => id == '101006501' ? keys : 0,
      bagFree: () => const BagCells(material: 100, consume: 100, equip: 100),
      daily: DailyContext(
        slot: SlotInfo(index: 0, roleLevel: 167),
        serverTime: DateTime(2026, 12, 4),
        catalog: FunctionOpenCatalog(),
        questMap: const {},
        passedLevels: const {40010: 1, 40020: 1},
        dungeonDaily: const {},
        dungeonTreasure: const {1400200: 20},
        monthCardData: null,
        liveness: 0,
        tables: table,
      ),
      dungeonDefaults: (category, level) => {
        'clearSec': 1,
        'jitterSec': 0,
        'intervalSec': 0,
        if (settings.containsKey(int.parse(level)))
          'nightmareDynamicCards': settings[int.parse(level)],
      },
      onRequest: (route, body) async {
        if (route.endsWith('createSinglePlayerCopy')) {
          mid = (body as Map)['mid'] as int;
          turn = 0;
          return {'code': 200, 'rnd': 7};
        }
        if (route.endsWith('getDungeonTreasureDrop')) {
          return {
            'code': 200,
            'drop': [
              {
                'type': 'item',
                'subType': '101098002',
                'count': 1,
                'dropIndex': 0,
              },
            ],
          };
        }
        if (route.endsWith('getCard')) {
          return {'code': 200, 'items': List.filled(4, 101098002)};
        }
        if (route.endsWith('turnCard')) {
          final cost = turn++;
          turns[mid] = turn;
          costs.add(cost);
          keys -= cost;
          return {
            'code': 200,
            'consume': [
              if (cost > 0)
                {'type': 'item', 'subType': '101006501', 'count': cost},
            ],
            'give': [
              {'type': 'item', 'subType': '101098002', 'count': 1},
            ],
          };
        }
        return {'code': 200};
      },
    );
    return DungeonItemTask(dungeonItemOf('dungeon_nightmare')!).run(ctx);
  }
}

void main() {
  test('高阈值样本在第四张机会成本不足时停止，不强行翻完', () async {
    final f = _Fixture(settings: {40010: true}, randomSample: .9);
    final result = await f.run([40010]);
    expect(result.ok, isTrue, reason: result.message);
    expect(f.turns[40010], 3);
    expect(f.costs, [0, 1, 2]);
    expect(f.keys, 17);
  });
  test('噩梦逐关模板开启动态翻牌真正传到生产战斗和钥匙消费', () async {
    final f = _Fixture(settings: {40010: true});
    final result = await f.run([40010]);
    expect(result.ok, isTrue, reason: result.message);
    expect(f.turns[40010], 4);
    expect(f.costs, [0, 1, 2, 3]);
    expect(f.keys, 14);
  });

  test('模板关闭或没有开关时只翻免费牌', () async {
    for (final settings in [
      <int, bool>{},
      {40010: false},
    ]) {
      final f = _Fixture(settings: settings);
      final result = await f.run([40010]);
      expect(result.ok, isTrue, reason: result.message);
      expect(f.turns[40010], 1);
      expect(f.keys, 20);
    }
  });

  test('同次任务不同关卡分别读取开关，不把上一关设置带到下一关', () async {
    final f = _Fixture(settings: {40010: true, 40020: false});
    final result = await f.run([40010, 40020]);
    expect(result.ok, isTrue, reason: result.message);
    expect(f.turns, {40010: 4, 40020: 1});
    expect(f.keys, 14);
  });

  test('没有逐关开关时兼容旧顶层开启参数', () async {
    final f = _Fixture(topLevel: true);
    final result = await f.run([40010]);
    expect(result.ok, isTrue, reason: result.message);
    expect(f.turns[40010], 4);
    expect(f.keys, 14);
  });

  test('逐关明确关闭优先于旧顶层开启参数', () async {
    final f = _Fixture(settings: {40010: false}, topLevel: true);
    final result = await f.run([40010]);
    expect(result.ok, isTrue, reason: result.message);
    expect(f.turns[40010], 1);
    expect(f.keys, 20);
  });
}
