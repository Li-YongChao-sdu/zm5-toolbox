import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/core/logger.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/domain/challenge_target.dart';
import 'package:zm5/tasks/arena.dart';
import 'package:zm5/tasks/card_house.dart';
import 'package:zm5/tasks/pet_arena.dart';
import 'package:zm5/tasks/task.dart';

import '../support/preset_catalog.dart';

Object? _tables(String name) => switch (name) {
  'Challenge' => {
    '1': {'jjcChallengeNum': '10;5;5;5;5;10;10'},
    '2': {'jjcChallengeNum': '10;5;5;5;5;10;10'},
  },
  'Common' => {
    '1': {'cardChallengeMaxNum': 5},
  },
  _ => null,
};

DailyContext _daily() => DailyContext(
  slot: SlotInfo(index: 0, roleLevel: 100),
  serverTime: DateTime(2026, 11, 19),
  catalog: PresetTestCatalog(),
  questMap: const {},
  passedLevels: const {},
  monthCardData: null,
  liveness: 0,
  tables: _tables,
  everyWeek: const {'arenaSetting': {}, 'petArenaSetting': {}},
);

void main() {
  for (final pet in [false, true]) {
    for (final preset in kChallengeOpponents.entries) {
      test('${pet ? '斗宠' : '竞技场'} ${preset.value.label} 查询及结算同一目标', () async {
        final calls = <(String, Object?)>[];
        final rid = preset.value.rid;
        final Task task = pet ? PetArenaTask() : ArenaTask();
        final result = await task.run(
          TaskContext(
            onRequest: (route, body) async {
              calls.add((route, body));
              if (route.endsWith('getArenaInfo')) {
                return {
                  'code': 200,
                  'self': {'rid': '100_r0'},
                };
              }
              if (route.endsWith('getArenaUserData') ||
                  route.endsWith('getArenaTargetInfo')) {
                return {
                  'code': 200,
                  pet ? 'data' : 'userData': {
                    'rid': rid,
                    'name': '测试对手',
                    'pets': [{}, {}, {}],
                  },
                };
              }
              return {'code': 200};
            },
            log: Logger()..minLevel = LogLevel.error,
            daily: _daily(),
            tables: _tables,
            params: {
              'opponent': preset.key,
              'times': 1,
              'clearSec': 1,
              'jitterSec': 0,
            },
            sleep: (_) async {},
          ),
        );
        expect(result.ok, isTrue, reason: result.message);
        final begin = calls.singleWhere(
          (c) => c.$1.endsWith('beginArenaBattle'),
        );
        expect(begin.$2, pet ? {'targetId': rid} : <String, Object?>{});
        expect(calls.singleWhere((c) => c.$1.endsWith('endArenaBattle')).$2, {
          'targetId': rid,
          'win': 1,
        });
        expect(calls.any((c) => c.$1.contains('WithTicket')), isFalse);
      });
    }
    test('${pet ? '斗宠' : '竞技场'} 目标身份不符不扣次数', () async {
      final calls = <String>[];
      final Task task = pet ? PetArenaTask() : ArenaTask();
      final result = await task.run(
        TaskContext(
          onRequest: (route, _) async {
            calls.add(route);
            return {
              'code': 200,
              'self': {'rid': '100_r0'},
              pet ? 'data' : 'userData': {'rid': 'wrong', 'name': '错档'},
            };
          },
          log: Logger()..minLevel = LogLevel.error,
          daily: _daily(),
          tables: _tables,
          params: const {'opponent': 'backup2', 'times': 1},
          sleep: (_) async {},
        ),
      );
      expect(result.ok, isFalse);
      expect(calls.any((r) => r.contains('beginArenaBattle')), isFalse);
    });
  }

  test('指定藏宝洞通过原任务正式开局和结算，不拉推荐', () async {
    final calls = <(String, Object?)>[];
    final result = await const CardHouseTask().run(
      TaskContext(
        onRequest: (route, body) async {
          calls.add((route, body));
          if (route == CardHouseTask.routePublish) {
            return {
              'code': 200,
              'data': {
                'entityId': kDefaultCaveCode,
                'userdata': {'name': '测试洞', 'defensiveLevel': 8},
              },
            };
          }
          return {'code': 200};
        },
        log: Logger()..minLevel = LogLevel.error,
        daily: _daily(),
        tables: _tables,
        params: const {
          'opponent': 'default',
          'times': 1,
          'clearSec': 1,
          'jitterSec': 0,
        },
        sleep: (_) async {},
      ),
    );
    expect(result.ok, isTrue, reason: result.message);
    expect(calls.first.$1, CardHouseTask.routePublish);
    expect(calls.first.$2, {'id': kDefaultCaveCode});
    expect(calls.any((c) => c.$1 == CardHouseTask.routeRecommend), isFalse);
    expect(calls.singleWhere((c) => c.$1 == CardHouseTask.routeBegin).$2, {
      'entityId': kDefaultCaveCode,
    });
    expect(calls.singleWhere((c) => c.$1 == CardHouseTask.routeEnd).$2, {
      'entityId': kDefaultCaveCode,
      'win': 1,
    });
  });

  test('任意手输目标不被接受，不发送网络请求', () async {
    for (final task in <Task>[
      ArenaTask(),
      PetArenaTask(),
      const CardHouseTask(),
    ]) {
      var requests = 0;
      final result = await task.run(
        TaskContext(
          onRequest: (_, _) async {
            requests++;
            return {'code': 200};
          },
          log: Logger()..minLevel = LogLevel.error,
          daily: _daily(),
          tables: _tables,
          params: const {'opponent': '999_r0', 'times': 1},
        ),
      );
      expect(result.ok, isFalse);
      expect(requests, 0);
    }
  });

  for (final pet in [false, true]) {
    for (final failure in ['query', 'begin', 'end', 'consume', 'self']) {
      test('${pet ? '斗宠' : '竞技场'} $failure 失败停止且不重发', () async {
        final calls = <String>[];
        final rid = kChallengeOpponents['default']!.rid;
        final Task task = pet ? PetArenaTask() : ArenaTask();
        final result = await task.run(
          TaskContext(
            onRequest: (route, _) async {
              calls.add(route);
              if (route.endsWith('getArenaInfo')) {
                return {
                  'code': 200,
                  'self': {'rid': failure == 'self' ? rid : '100_r0'},
                };
              }
              if (route.endsWith('getArenaUserData') ||
                  route.endsWith('getArenaTargetInfo')) {
                if (failure == 'query') throw StateError('模拟断线');
                return {
                  'code': 200,
                  pet ? 'data' : 'userData': {
                    'rid': rid,
                    'name': '测试对手',
                    'pets': [{}, {}, {}],
                  },
                };
              }
              if (route.endsWith('beginArenaBattle')) {
                if (failure == 'begin') return {'code': 500, 'error': '请勿频繁请求'};
                if (failure == 'consume')
                  return {
                    'code': 200,
                    'consume': [
                      {'type': 'coin', 'subType': 'ticket', 'count': 20},
                    ],
                  };
              }
              if (route.endsWith('endArenaBattle') && failure == 'end') {
                throw StateError('模拟结算超时');
              }
              return {'code': 200};
            },
            log: Logger()..minLevel = LogLevel.error,
            daily: _daily(),
            tables: _tables,
            params: const {
              'opponent': 'default',
              'times': 5,
              'clearSec': 1,
              'jitterSec': 0,
            },
            sleep: (_) async {},
          ),
        );
        expect(result.ok, isFalse);
        expect(
          calls.where((r) => r.endsWith('beginArenaBattle')).length,
          failure == 'query' || failure == 'self' ? 0 : 1,
        );
        expect(
          calls.where((r) => r.endsWith('endArenaBattle')).length,
          failure == 'end' ? 1 : 0,
        );
        expect(calls.any((r) => r.contains('WithTicket')), isFalse);
      });
    }
  }

  test('预设与推荐共用当前镜像额度，已用尽时不提交开战', () async {
    for (final task in <Task>[
      ArenaTask(),
      PetArenaTask(),
      const CardHouseTask(),
    ]) {
      final calls = <String>[];
      final result = await task.run(
        TaskContext(
          onRequest: (route, _) async {
            calls.add(route);
            return {'code': 200};
          },
          log: Logger()..minLevel = LogLevel.error,
          daily: _daily(),
          tables: _tables,
          saveInfo: () => {
            'everyWeekSetting': {
              'arenaSetting': {
                'week': {'4': 5},
              },
              'petArenaSetting': {
                'week': {'4': 5},
              },
            },
            'everyDaySetting': {'landformChallengeCnt': 5},
          },
          params: const {'opponent': 'default', 'times': 5},
        ),
      );
      expect(
        calls.any((r) => r.contains('begin')),
        isFalse,
        reason: result.message,
      );
    }
  });

  test('洞码不存在时不改打推荐图', () async {
    final calls = <String>[];
    final result = await const CardHouseTask().run(
      TaskContext(
        onRequest: (route, _) async {
          calls.add(route);
          return {'code': 200, 'data': null};
        },
        log: Logger()..minLevel = LogLevel.error,
        daily: _daily(),
        tables: _tables,
        params: const {'opponent': 'default', 'times': 5},
      ),
    );
    expect(result.ok, isFalse);
    expect(calls, [CardHouseTask.routePublish]);
  });

  test('布局比较忽略对象键顺序，但识别卡片顺序及数量变化', () {
    expect(
      sameChallengeCaveLayout(
        {
          'a': 1,
          'b': [1, 2],
        },
        {
          'b': [1, 2],
          'a': 1,
        },
      ),
      isTrue,
    );
    expect(
      sameChallengeCaveLayout(
        {
          'b': [1, 2],
        },
        {
          'b': [2, 1],
        },
      ),
      isFalse,
    );
    expect(
      sameChallengeCaveLayout(
        {
          'b': [1, 2],
        },
        {
          'b': [1],
        },
      ),
      isFalse,
    );
  });

  test('未进入存档时不尝试指定藏宝洞', () async {
    var requests = 0;
    final result = await const CardHouseTask().run(
      TaskContext(
        onRequest: (_, _) async {
          requests++;
          return {'code': 200};
        },
        log: Logger()..minLevel = LogLevel.error,
        tables: _tables,
        params: const {'opponent': 'default'},
      ),
    );
    expect(result.ok, isFalse);
    expect(requests, 0);
  });

  test('藏宝洞布局变化后不再开第二局，也不自动兑换次数', () async {
    var queries = 0;
    final calls = <String>[];
    final result = await const CardHouseTask().run(
      TaskContext(
        onRequest: (route, _) async {
          calls.add(route);
          if (route == CardHouseTask.routePublish) {
            return {
              'code': 200,
              'data': {
                'entityId': kDefaultCaveCode,
                'userdata': {
                  'name': '测试洞',
                  'defensiveLevel': 8,
                  'defensive': ++queries,
                },
              },
            };
          }
          return {'code': 200};
        },
        log: Logger()..minLevel = LogLevel.error,
        daily: _daily(),
        tables: _tables,
        params: const {
          'opponent': 'default',
          'times': 5,
          'clearSec': 1,
          'jitterSec': 0,
          'exchangeFull': true,
          'exchangeTimes': 99,
        },
        sleep: (_) async {},
      ),
    );
    expect(result.ok, isFalse);
    expect(calls.where((r) => r == CardHouseTask.routeBegin), hasLength(1));
    expect(calls.where((r) => r == CardHouseTask.routeEnd), hasLength(1));
    expect(
      calls.any((r) => r.contains('buy') || r.contains('WithTicket')),
      isFalse,
    );
  });

  for (final pet in [false, true]) {
    test('${pet ? '斗宠' : '竞技场'} 出战身份变化停止后续局', () async {
      var infos = 0;
      var begins = 0;
      final rid = kChallengeOpponents['default']!.rid;
      final Task task = pet ? PetArenaTask() : ArenaTask();
      final result = await task.run(
        TaskContext(
          onRequest: (route, _) async {
            if (route.endsWith('getArenaInfo')) {
              return {
                'code': 200,
                'self': {'rid': '${++infos}_r0'},
              };
            }
            if (route.endsWith('getArenaUserData') ||
                route.endsWith('getArenaTargetInfo')) {
              return {
                'code': 200,
                pet ? 'data' : 'userData': {
                  'rid': rid,
                  'name': '测试对手',
                  'pets': [{}, {}, {}],
                },
              };
            }
            if (route.endsWith('beginArenaBattle')) begins++;
            return {'code': 200};
          },
          log: Logger()..minLevel = LogLevel.error,
          daily: _daily(),
          tables: _tables,
          params: const {
            'opponent': 'default',
            'times': 5,
            'clearSec': 1,
            'jitterSec': 0,
          },
          sleep: (_) async {},
        ),
      );
      expect(result.ok, isFalse);
      expect(begins, 1);
    });
  }
}
