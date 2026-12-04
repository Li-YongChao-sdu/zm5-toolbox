import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/core/logger.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/domain/double11_dog.dart';
import 'package:zm5/domain/panel_facts.dart';
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/tasks/double11_dog.dart';
import 'package:zm5/tasks/registry.dart';
import 'package:zm5/tasks/service/rules/double11_dog.dart';
import 'package:zm5/tasks/task.dart';

/// 双十一神汪卡（一个任务：激活 → 每天赠送一次 → 抽完今天的次数）。
///
/// 配置形状取自 2026-11-09 线上 `Double11Common` / `Double11Dog`；
/// 回包形状取自反编译 `D11DProxy`（`initData(param1.data)` + `cnt` / `yuanbao`）。
void main() {
  const common = <String, Object?>{
    '1': <String, Object?>{
      'dailyDrawNum': 1,
      'startActivityId': 2075,
      'rewardGetActivityId': 2077,
    },
  };

  const dogs = <String, Object?>{
    '1': <String, Object?>{
      'id': 1,
      'name': '博美汪',
      'consume_subType': 'dog_1',
    },
    '2': <String, Object?>{
      'id': 2,
      'name': '柴犬汪',
      'consume_subType': 'dog_2',
    },
    '3': <String, Object?>{
      'id': 3,
      'name': '未激活汪',
      'consume_subType': 'dog_3',
    },
  };

  Object? Function(String) tables() => (t) => switch (t) {
        'Double11Common' => common,
        'Double11Dog' => dogs,
        _ => null,
      };

  /// `getDouble11Data` 回包：狗 1 激活且 2 张、狗 2 激活且 5 张、狗 3 没激活。
  Map<String, Object?> dogData() => <String, Object?>{
        'data': <String, Object?>{
          'dog_1': 2,
          'dog_2': 5,
          'dog_3': 0,
          'dogPos': <String, Object?>{'1': 1, '2': 1},
        },
        'cnt': 0,
        'yuanbao': 0,
      };

  DailyContext ctx({
    Map<String, Object?> everyDay = const <String, Object?>{},
    Map<String, Object?>? double11,
    PanelFacts? panel,
  }) =>
      DailyContext(
        slot: SlotInfo(index: 0, roleLevel: 100),
        serverTime: DateTime(2026, 11, 10),
        catalog: FunctionOpenCatalog(),
        questMap: const {},
        passedLevels: const {},
        monthCardData: null,
        liveness: 0,
        tables: tables(),
        everyDay: everyDay,
        panel: panel ??
            (double11 == null ? null : (PanelFacts()..double11 = double11)),
      );

  DailyTaskInfo info() => DailyTaskInfo.fromTaskInfo(
        const Double11DogTask().info,
        rules: const <String>['double11Dog'],
      );

  group('配置 / 剩余次数', () {
    test('Double11Common 解析 + 剩余 = dailyDrawNum + add − used（不为负）', () {
      final cfg = double11DogConfig(common)!;
      expect(cfg.dailyDrawNum, 1);
      expect(cfg.startActivityId, 2075);

      expect(double11DrawLeft(common, const <String, dynamic>{}), 1);
      expect(
        double11DrawLeft(common, const <String, dynamic>{'addDouble11LotteryCnt': 2}),
        3,
        reason: '赠送换来的次数也算进去',
      );
      expect(
        double11DrawLeft(
          common,
          const <String, dynamic>{
            'addDouble11LotteryCnt': 2,
            'double11LotteryCnt': 3,
          },
        ),
        0,
      );
      expect(
        double11DrawLeft(
          common,
          const <String, dynamic>{
            'addDouble11LotteryCnt': 0,
            'double11LotteryCnt': 9,
          },
        ),
        0,
        reason: '不为负',
      );
      expect(double11DrawLeft(null, const <String, dynamic>{}), isNull);
    });

    test('白送剩余：赠送换来的先用；配置缺 → null', () {
      expect(double11FreeDrawLeft(common, const <String, dynamic>{}), 1,
          reason: '一次都还没抽');
      expect(
        double11FreeDrawLeft(common, const <String, dynamic>{'double11LotteryCnt': 1}),
        0,
      );
      expect(
        double11FreeDrawLeft(
          common,
          const <String, dynamic>{
            'addDouble11LotteryCnt': 1,
            'double11LotteryCnt': 1,
          },
        ),
        1,
        reason: '送过一次、只抽了换来的那一次，白送的还在',
      );
      expect(
        double11FreeDrawLeft(
          common,
          const <String, dynamic>{
            'addDouble11LotteryCnt': 1,
            'double11LotteryCnt': 2,
          },
        ),
        0,
      );
      expect(
        double11FreeDrawLeft(
          common,
          const <String, dynamic>{'double11LotteryCnt': 9},
        ),
        0,
        reason: '不为负',
      );
      expect(double11FreeDrawLeft(null, const <String, dynamic>{}), isNull);
    });

    test('今天还能不能赠送：送过 / 没有已激活的多余卡 → 不行', () {
      expect(double11CanGift(dogs, dogData(), const <String, dynamic>{}), isTrue);
      expect(
        double11CanGift(
          dogs,
          dogData(),
          const <String, dynamic>{'addDouble11LotteryCnt': 1},
        ),
        isFalse,
        reason: '今天已经送过',
      );
      expect(
        double11CanGift(
          dogs,
          <String, Object?>{
            'data': <String, Object?>{
              'dog_1': 0,
              'dog_2': 0,
              'dogPos': <String, Object?>{'1': 1, '2': 1},
            },
          },
          const <String, dynamic>{},
        ),
        isFalse,
        reason: '已激活的卡都没存量',
      );
      expect(double11CanGift(dogs, null, const <String, dynamic>{}), isFalse);
    });

    test('卡列表：按 id 升序，存量 / 激活状态照读；缺回包 → null（不猜）', () {
      final cards = double11DogCards(dogs, dogData())!;
      expect(cards.map((c) => c.id), <int>[1, 2, 3]);
      expect(cards[0].count, 2);
      expect(cards[0].activated, isTrue);
      expect(cards[2].activated, isFalse);
      expect(double11DogCards(dogs, null), isNull);
      expect(double11GiftCandidate(dogs, null), isNull);
    });

    test('送卡候选：只挑已激活 + 有存量，取存量最多', () {
      final pick = double11GiftCandidate(dogs, dogData())!;
      expect(pick.id, 2, reason: '狗 2 有 5 张，比狗 1 多；狗 3 没激活');
      expect(pick.name, '柴犬汪');
    });

    test('激活目标：只挑未激活且有存量的，存量多的优先', () {
      final data = <String, Object?>{
        'data': <String, Object?>{
          'dog_1': 1,
          'dog_2': 4,
          'dog_3': 2,
          'dogPos': <String, Object?>{'3': 1},
        },
      };
      final targets = double11ActivateTargets(dogs, data)!;
      expect(targets.map((c) => c.id), <int>[2, 1],
          reason: '狗 3 已激活、狗 2 存量比狗 1 多');
      expect(double11ActivateTargets(dogs, null), isNull);
    });

    test('激活后候选：未激活的先扣 1 张再算', () {
      final unactivated = <String, Object?>{
        'data': <String, Object?>{
          'dog_1': 1,
          'dog_2': 5,
          'dogPos': <String, Object?>{},
        },
      };
      expect(double11GiftCandidate(dogs, unactivated), isNull,
          reason: '没激活时一张都不能送');
      expect(double11GiftCandidateAfterActivation(dogs, unactivated)!.id, 2,
          reason: '先激活 1 张，还剩 4 张可送');
      expect(
        double11GiftCandidateAfterActivation(dogs, <String, Object?>{
          'data': <String, Object?>{
            'dog_1': 1,
            'dogPos': <String, Object?>{},
          },
        }),
        isNull,
        reason: '只有 1 张，激活后就没了',
      );
    });

    test('赠送码：codeLog 的 [1] 是卡 id、[2] 是兑换码', () {
      final data = <String, Object?>{
        'data': <String, Object?>{
          'dog_1': 2,
          'dog_2': 5,
          'dogPos': <String, Object?>{'1': 1},
          'codeLog': <Object?>[
            <Object?>[1, 2, 'CODE-2'],
            <Object?>[1, 1, 'CODE-1'],
            <Object?>['坏数据'],
          ],
        },
      };
      final codes = double11Codes(dogs, data)!;
      expect(codes.map((c) => c.code), <String>['CODE-2', 'CODE-1']);
      expect(codes.map((c) => c.name), <String>['柴犬汪', '博美汪']);
      expect(codes.map((c) => c.dogId), <int>[2, 1]);
      expect(double11Codes(dogs, null), isNull);
    });
  });

  group('六面（rules/double11_dog.dart）', () {
    final rule = Double11DogRule();

    test('缺 Double11Common → 不判红（只有活动过期才不可执行）', () {
      final c = DailyContext(
        slot: SlotInfo(index: 0, roleLevel: 100),
        serverTime: DateTime(2026, 11, 10),
        catalog: FunctionOpenCatalog(),
        questMap: const {},
        passedLevels: const {},
        monthCardData: null,
        liveness: 0,
      );
      expect(rule.check(c, info()), isNull);
    });

    test('还有次数 → 未完成 +「可抽 N 次」', () {
      final c = ctx(
        everyDay: const <String, Object?>{'addDouble11LotteryCnt': 2},
      );
      expect(rule.check(c, info()), isNull);
      expect(rule.isCompleted(c, info()), isFalse);
      expect(rule.inlineDetail(c, info()), '可抽 3 次');
    });

    test('次数抽完、有未激活的卡 → 未完成「可激活 N 张」', () {
      final c = ctx(
        everyDay: const <String, Object?>{'double11LotteryCnt': 1},
        double11: <String, Object?>{
          'data': <String, Object?>{
            'dog_1': 2,
            'dogPos': <String, Object?>{},
          },
        },
      );
      expect(rule.isCompleted(c, info()), isFalse,
          reason: '有未激活的卡就该能点，跑一次至少能激活');
      expect(rule.inlineDetail(c, info()), '可激活 1 张');
    });

    test('次数抽完 + 没激活目标 + 今天送过 → 已完成', () {
      final c = ctx(
        everyDay: const <String, Object>{
          'double11LotteryCnt': 2,
          'addDouble11LotteryCnt': 1,
        },
        double11: dogData(),
      );
      expect(rule.isCompleted(c, info()), isTrue);
      expect(rule.inlineDetail(c, info()), '今日已完成');
    });

    test('次数抽完、没送过、还有可送的 → 未完成「可送『柴犬汪』」', () {
      final c = ctx(
        everyDay: const <String, Object>{'double11LotteryCnt': 1},
        double11: dogData(),
      );
      expect(rule.isCompleted(c, info()), isFalse);
      expect(rule.inlineDetail(c, info()), '可送「柴犬汪」');
    });

    test('次数抽完、没送过、激活后也没得送 → 已完成', () {
      final c = ctx(
        everyDay: const <String, Object>{'double11LotteryCnt': 1},
        double11: <String, Object?>{
          'data': <String, Object?>{
            'dog_1': 0,
            'dogPos': <String, Object?>{'1': 1},
          },
        },
      );
      expect(rule.isCompleted(c, info()), isTrue);
      expect(rule.inlineDetail(c, info()), '今日已完成');
    });

    test('没读到卡数据 → 不判完成、不给详情（不猜）', () {
      final c = ctx(
        everyDay: const <String, Object>{'double11LotteryCnt': 1},
      );
      expect(rule.isCompleted(c, info()), isFalse);
      expect(rule.inlineDetail(c, info()), isNull);
      expect(rule.hasDetail(c, info()), isFalse);
    });
  });

  group('执行（run）', () {
    test('全流程：逐张激活 → 送存量最多的 → 赠送次数再抽 → 抽完剩余次数', () async {
      final routes = <String>[];
      final bodies = <Map<String, Object?>>[];
      final res = await const Double11DogTask().run(TaskContext(
        onRequest: (route, body) async {
          routes.add(route);
          bodies.add(Map<String, Object?>.from(body as Map));
          if (route == kDouble11ActivateRoute) {
            return <String, Object?>{
              'code': 200,
              'data': body['id'] == 2
                  ? <String, Object?>{
                      'dog_1': 2,
                      'dog_2': 4,
                      'dogPos': <String, Object?>{'2': 1},
                    }
                  : <String, Object?>{
                      'dog_1': 1,
                      'dog_2': 4,
                      'dogPos': <String, Object?>{'1': 1, '2': 1},
                    },
            };
          }
          if (route == kDouble11Dog2CodeRoute) {
            return <String, Object?>{
              'code': 200,
              'cdkey': 'ABC123',
              'data': <String, Object?>{
                'dog_1': 1,
                'dog_2': 3,
                'dogPos': <String, Object?>{'1': 1, '2': 1},
              },
            };
          }
          return <String, Object?>{'code': 200};
        },
        log: Logger()..minLevel = LogLevel.error,
        tables: tables(),
        params: const <String, Object?>{},
        daily: ctx(
          double11: <String, Object?>{
            'data': <String, Object?>{
              'dog_1': 2,
              'dog_2': 5,
              'dogPos': <String, Object?>{},
            },
          },
        ),
      ));
      expect(res.ok, isTrue, reason: res.message);
      expect(routes, <String>[
        kDouble11ActivateRoute,
        kDouble11ActivateRoute,
        kDouble11Dog2CodeRoute,
        kDouble11LotteryRoute,
        kDouble11LotteryRoute,
      ]);
      expect(bodies[0], <String, Object?>{'id': 2, 'type': 0},
          reason: '存量多的先激活');
      expect(bodies[1], <String, Object?>{'id': 1, 'type': 0});
      expect(bodies[2], <String, Object?>{'id': 2, 'type': 1});
      expect(bodies[3], <String, Object?>{}, reason: '赠送换来的次数');
      expect(bodies[4], <String, Object?>{}, reason: '当天白送的次数');
      expect(res.message, contains('抽了 2 次'));
      expect(res.message, contains('已赠送「柴犬汪」，兑换码 ABC123'));
      expect(res.message, contains('已激活 2 张'));
    });

    test('今天已赠送 → 跳过赠送，只抽剩余次数', () async {
      final routes = <String>[];
      final res = await const Double11DogTask().run(TaskContext(
        onRequest: (route, body) async {
          routes.add(route);
          return <String, Object?>{'code': 200};
        },
        log: Logger()..minLevel = LogLevel.error,
        tables: tables(),
        params: const <String, Object?>{},
        daily: ctx(
          everyDay: const <String, Object>{
            'double11LotteryCnt': 1,
            'addDouble11LotteryCnt': 1,
          },
          double11: dogData(),
        ),
      ));
      expect(res.ok, isTrue, reason: res.message);
      expect(routes, <String>[kDouble11LotteryRoute]);
      expect(res.message, '抽了 1 次，今日已赠送');
    });

    test('没读到卡数据 → 跳过激活与赠送，仍然抽卡', () async {
      final routes = <String>[];
      final res = await const Double11DogTask().run(TaskContext(
        onRequest: (route, body) async {
          routes.add(route);
          return <String, Object?>{'code': 200};
        },
        log: Logger()..minLevel = LogLevel.error,
        tables: tables(),
        params: const <String, Object?>{},
        daily: ctx(),
      ));
      expect(res.ok, isTrue, reason: res.message);
      expect(routes, <String>[kDouble11LotteryRoute]);
      expect(res.message, '抽了 1 次，没读到卡数据，已跳过激活与赠送');
    });

    test('只有 1 张未激活的卡 → 激活后没得送，照常抽卡', () async {
      final routes = <String>[];
      final res = await const Double11DogTask().run(TaskContext(
        onRequest: (route, body) async {
          routes.add(route);
          if (route == kDouble11ActivateRoute) {
            return <String, Object?>{
              'code': 200,
              'data': <String, Object?>{
                'dog_1': 0,
                'dogPos': <String, Object?>{'1': 1},
              },
            };
          }
          return <String, Object?>{'code': 200};
        },
        log: Logger()..minLevel = LogLevel.error,
        tables: tables(),
        params: const <String, Object?>{},
        daily: ctx(
          double11: <String, Object?>{
            'data': <String, Object?>{
              'dog_1': 1,
              'dogPos': <String, Object?>{},
            },
          },
        ),
      ));
      expect(res.ok, isTrue, reason: res.message);
      expect(routes, <String>[
        kDouble11ActivateRoute,
        kDouble11LotteryRoute,
      ]);
      expect(res.message, '抽了 1 次，没有可赠送的多余卡，已激活 1 张');
    });

    test('赠送被拒 → 不拖垮抽卡，原因写进结果、不算步骤失败', () async {
      final ctx0 = ctx(double11: dogData());
      final res = await const Double11DogTask().run(TaskContext(
        onRequest: (route, body) async => route == kDouble11Dog2CodeRoute
            ? <String, Object?>{'code': 500, 'error': '活动已经结束'}
            : <String, Object?>{'code': 200},
        log: Logger()..minLevel = LogLevel.error,
        tables: tables(),
        params: const <String, Object?>{},
        daily: ctx0,
      ));
      expect(res.ok, isTrue, reason: res.message);
      expect(res.message, contains('赠送未成功：活动已经结束'));
      expect(res.message, contains('抽了 1 次'));
    });

    test('服务端说次数用完 → 正常收尾，不算失败', () async {
      final ctx0 = ctx(
        everyDay: const <String, Object>{
          'double11LotteryCnt': 1,
          'addDouble11LotteryCnt': 1,
        },
        double11: dogData(),
      );
      final res = await const Double11DogTask().run(TaskContext(
        onRequest: (route, body) async =>
            <String, Object?>{'code': 500, 'error': '今日抽奖次数已用完'},
        log: Logger()..minLevel = LogLevel.error,
        tables: tables(),
        params: const <String, Object?>{},
        daily: ctx0,
      ));
      expect(res.ok, isTrue, reason: res.message);
      expect(res.message, '今日已赠送');
    });

    test('真拒绝（活动结束）→ 失败并带上原因', () async {
      final res = await const Double11DogTask().run(TaskContext(
        onRequest: (route, body) async =>
            <String, Object?>{'code': 500, 'error': '活动已经结束'},
        log: Logger()..minLevel = LogLevel.error,
        tables: tables(),
        params: const <String, Object?>{},
        daily: ctx(
          everyDay: const <String, Object>{
            'double11LotteryCnt': 1,
            'addDouble11LotteryCnt': 1,
          },
          double11: dogData(),
        ),
      ));
      expect(res.ok, isFalse);
      expect(res.message, contains('活动已经结束'));
    });

    test('缺 Double11Common → 失败（缺少抽奖配置）', () async {
      final c = DailyContext(
        slot: SlotInfo(index: 0, roleLevel: 100),
        serverTime: DateTime(2026, 11, 10),
        catalog: FunctionOpenCatalog(),
        questMap: const {},
        passedLevels: const {},
        monthCardData: null,
        liveness: 0,
      );
      final res = await const Double11DogTask().run(TaskContext(
        onRequest: (route, body) async => <String, Object?>{'code': 200},
        log: Logger()..minLevel = LogLevel.error,
        tables: (t) => null,
        params: const <String, Object?>{},
        daily: c,
      ));
      expect(res.ok, isFalse);
      expect(res.message, contains('缺 Double11Common'));
    });
  });

  group('详情（ⓘ）', () {
    test('有卡数据 → 有详情：11 张卡状态 + 赠送码可复制', () {
      final rule = Double11DogRule();
      final c = ctx(
        everyDay: const <String, Object>{'double11LotteryCnt': 1},
        double11: <String, Object?>{
          'data': <String, Object?>{
            'dog_1': 2,
            'dog_2': 5,
            'dog_3': 0,
            'dogPos': <String, Object?>{'1': 1, '2': 1},
            'codeLog': <Object?>[
              <Object?>[1, 2, 'CODE-2'],
            ],
          },
        },
      );
      expect(rule.hasDetail(c, info()), isTrue);
      final detail = rule.fullDetail(c, info())!;
      expect(detail.summary, '今日可抽 0 次 · 今日未赠送');

      final table = detail.groups.first.table!;
      expect(table.columns, <String>['神汪卡', '状态', '已有']);
      expect(table.rows.first, <String>['博美汪', '已激活', '2']);
      expect(table.rows.last, <String>['未激活汪', '未激活', '0']);

      final codes = detail.groups.last.rows;
      expect(codes.single.value, 'CODE-2');
      expect(codes.single.copy, 'CODE-2', reason: 'ⓘ 里要能一键复制兑换码');
    });

    test('没读到卡数据 → 没详情（不猜）', () {
      expect(Double11DogRule().hasDetail(ctx(), info()), isFalse);
    });
  });

  test('注册表：只剩一条任务（赠送已合并），且挂活动门控', () {
    expect(taskRegistry.containsKey('double11_dog_gift'), isFalse);
    final task = taskRegistry['double11_dog']!();
    final i = task.info;
    expect(i.title, '双十一神汪卡');
    expect(i.group, '活动');
    expect(i.isActivity, isTrue);
    expect(i.activityId, kDouble11DogActivityId);
    expect(i.functionOpenName, 'double11Dog__0');
    expect(i.params.single.key, 'panel');
    expect(i.params.single.transient, isTrue, reason: '操作面板纯运行态、不落盘');
  });
}
