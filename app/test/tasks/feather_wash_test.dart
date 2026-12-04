import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/core/logger.dart';
import 'package:zm5/core/util.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/domain/feather.dart';
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/tasks/feather_wash.dart';
import 'package:zm5/tasks/service/executability_engine.dart';
import 'package:zm5/tasks/task.dart';

/// 羽毛洗练：只用免费次数、VIP8 起可保留、按顺序洗到达标。
void main() {
  final Map<String, Object?> featherTable = <String, Object?>{
    '160000002': <String, Object?>{
      'id': 80000002,
      'name': '蓝凫之羽',
      'quality': 2,
      'attributeNum': 2,
      'atk': '10;65',
      'critical': '20;129',
      'lucky': '20;129',
      'dodge': '20;129',
      'reHP': '1;1',
      'reMP': '1;1',
      'hpMax': '100;647',
    },
    '160000003': <String, Object?>{
      'id': 80000003,
      'name': '紫燕之羽',
      'quality': 3,
      'attributeNum': 3,
      'atk': '26;120',
      'critical': '53;240',
      'hpMax': '263;1200',
    },
  };
  final Map<String, Object?> quality = <String, Object?>{
    'atk': <String, Object?>{
      'v1': 24,
      'v2': 60,
      'v3': 111,
      'v4': 180,
      'v5': 265,
      'v6': 403,
    },
    'critical': <String, Object?>{
      'v1': 49,
      'v2': 119,
      'v3': 222,
      'v4': 359,
      'v5': 531,
      'v6': 807,
    },
    'lucky': <String, Object?>{
      'v1': 49,
      'v2': 119,
      'v3': 222,
      'v4': 359,
      'v5': 531,
      'v6': 807,
    },
    'dodge': <String, Object?>{
      'v1': 49,
      'v2': 119,
      'v3': 222,
      'v4': 359,
      'v5': 531,
      'v6': 807,
    },
    'reHP': <String, Object?>{
      'v1': 1,
      'v2': 2,
      'v3': 3,
      'v4': 4,
      'v5': 5,
      'v6': 6,
    },
    'reMP': <String, Object?>{
      'v1': 1,
      'v2': 2,
      'v3': 3,
      'v4': 4,
      'v5': 5,
      'v6': 6,
    },
    'hpMax': <String, Object?>{
      'v1': 242,
      'v2': 593,
      'v3': 1107,
      'v4': 1795,
      'v5': 2652,
      'v6': 4029,
    },
  };
  final Map<String, Object?> powerAttribute = <String, Object?>{
    '1': <String, Object?>{
      'hpMax': 1,
      'mpMax': 2,
      'atk': 12,
      'phyDef': 40,
      'hit': 4,
      'dodge': 6,
      'critical': 6,
      'toughness': 4,
      'lucky': 6,
      'guardian': 4,
      'reHP': 180,
      'reMP': 360,
    },
  };
  final Map<String, Object?> vip = <String, Object?>{
    '1': <String, Object?>{
      'id': 1,
      'featherResetNum': 0,
      'isFeatherResetKeep': 0,
    },
    '5': <String, Object?>{
      'id': 5,
      'featherResetNum': 1,
      'isFeatherResetKeep': 0,
    },
    '8': <String, Object?>{
      'id': 8,
      'featherResetNum': 3,
      'isFeatherResetKeep': 1,
    },
  };
  Object? Function(String) tables() =>
      (t) => switch (t) {
        'Feather' => featherTable,
        'QualityColor' => quality,
        'VIP' => vip,
        'PowerAttribute' => powerAttribute,
        _ => null,
      };

  OwnedFeather autoFeather({
    String entityId = 'e1',
    String id = '160000002',
    int quality = 2,
    int attributeNum = 2,
    String role = 'p1',
    String wingKey = 'p1:w1',
    Map<String, int>? attrs,
  }) => OwnedFeather(
    entityId: entityId,
    id: id,
    name: entityId == 'e1' ? '蓝凫之羽' : '紫燕之羽',
    quality: quality,
    attributeNum: attributeNum,
    attrs: attrs ?? <String, int>{'atk': 10, 'critical': 20},
    role: role,
    pos: 0,
    wingKey: wingKey,
  );

  OwnedFeather lanfu({Map<String, int>? attrs}) => OwnedFeather(
    entityId: 'e1',
    id: '160000002',
    name: '蓝凫之羽',
    quality: 2,
    attributeNum: 2,
    attrs: attrs ?? <String, int>{'atk': 10, 'critical': 20},
    role: 'p1',
    pos: 0,
  );

  OwnedFeather ziyan({Map<String, int>? attrs}) => OwnedFeather(
    entityId: 'e2',
    id: '160000003',
    name: '紫燕之羽',
    quality: 3,
    attributeNum: 3,
    attrs: attrs ?? <String, int>{'atk': 26, 'critical': 53, 'hpMax': 263},
    role: 'p1',
    pos: 1,
  );

  DailyContext daily({
    int vipLevel = 8,
    int used = 0,
    List<OwnedFeather>? feathers,
    Map<String, Map<String, Object?>> byType =
        const <String, Map<String, Object?>>{},
    bool taskCatalog = false,
  }) => DailyContext(
    slot: SlotInfo(index: 0),
    serverTime: DateTime(2026, 10, 21, 12),
    catalog: FunctionOpenCatalog(),
    questMap: const <int, dynamic>{},
    passedLevels: null,
    monthCardData: null,
    liveness: 0,
    vipLevel: vipLevel,
    everyDay: <String, Object?>{'featherResetNum': used},
    feathers: feathers ?? <OwnedFeather>[lanfu()],
    feathersKnown: true,
    stepParamsByType: byType,
    taskCatalog: taskCatalog,
    tables: tables(),
  );

  FeatherWashConfig config({
    String eid = 'e1',
    List<String> lock = const <String>[],
    List<FeatherKeep> keep = const <FeatherKeep>[
      FeatherKeep(attr: 'atk', min: 60, max: 65),
    ],
  }) => FeatherWashConfig(
    priority: <String>[eid],
    rules: <String, FeatherRule>{
      eid: FeatherRule(
        id: eid == 'e1' ? '160000002' : '160000003',
        name: eid == 'e1' ? '蓝凫之羽' : '紫燕之羽',
        lock: lock,
        keep: keep,
      ),
    },
  );

  Future<TaskResult> run(
    _FakeFeatherServer server, {
    required FeatherWashConfig cfg,
    required DailyContext ctx,
    Future<void> Function(Map<String, Object?> params)? onParamsChanged,
  }) async {
    final c = TaskContext(
      onRequest: server.call,
      log: Logger()..minLevel = LogLevel.error,
      daily: ctx,
      tables: tables(),
      params: <String, Object?>{'config': cfg.toJson()},
      onParamsChanged: onParamsChanged,
    );
    return const FeatherWashTask().run(c);
  }

  group('执行', () {
    test('VIP8：不达标就保留旧属性，达标才替换，然后下一根', () async {
      final server = _FakeFeatherServer(
        needReplace: true,
        results: <Map<String, int>>[
          <String, int>{'atk': 30, 'critical': 20},
          <String, int>{'atk': 62, 'critical': 20},
        ],
      );
      final cfg = FeatherWashConfig(
        priority: <String>['e1', 'e2'],
        rules: <String, FeatherRule>{
          'e1': config().rules['e1']!,
          'e2': const FeatherRule(
            id: '160000003',
            name: '紫燕之羽',
            keep: <FeatherKeep>[FeatherKeep(attr: 'atk', min: 60, max: 120)],
          ),
        },
      );
      final r = await run(
        server,
        cfg: cfg,
        ctx: daily(feathers: <OwnedFeather>[lanfu(), ziyan()]),
      );
      expect(r.ok, isTrue);
      expect(server.washCount, 3);
      expect(server.sureCalls, <bool>[false, true, true]);
      expect(r.message, contains('达标 2/2 根'));
    });

    test('服务端直接替换（needReplace=false）：不发确认，洗到达标就停', () async {
      final server = _FakeFeatherServer(
        needReplace: false,
        results: <Map<String, int>>[
          <String, int>{'atk': 30, 'critical': 20},
          <String, int>{'atk': 62, 'critical': 20},
        ],
      );
      final r = await run(
        server,
        cfg: config(),
        ctx: daily(vipLevel: 8, used: 0),
      );
      expect(r.ok, isTrue);
      expect(server.washCount, 2);
      expect(server.sureCalls, isEmpty);
      expect(r.message, contains('达标 1/1 根'));
    });

    test('免费次数用完就停：VIP5 只有 1 次', () async {
      final server = _FakeFeatherServer(
        needReplace: false,
        results: <Map<String, int>>[
          <String, int>{'atk': 30, 'critical': 20},
        ],
      );
      final r = await run(
        server,
        cfg: config(),
        ctx: daily(vipLevel: 5, used: 0),
      );
      expect(r.ok, isTrue);
      expect(server.washCount, 1);
      expect(r.message, contains('今日次数已用尽'));
      expect(r.message, contains('未达标'));
    });

    test('锁定词条原样进请求；全部满足才停', () async {
      final server = _FakeFeatherServer(
        needReplace: true,
        results: <Map<String, int>>[
          <String, int>{'atk': 62, 'critical': 88},
        ],
      );
      final cfg = config(
        lock: const <String>['critical'],
        keep: const <FeatherKeep>[
          FeatherKeep(attr: 'atk', min: 60, max: 65),
          FeatherKeep(attr: 'critical', min: 88, max: 88),
        ],
      );
      final r = await run(
        server,
        cfg: cfg,
        ctx: daily(
          feathers: <OwnedFeather>[
            lanfu(attrs: <String, int>{'atk': 10, 'critical': 88}),
          ],
        ),
      );
      expect(r.ok, isTrue);
      final body = server.washBodies.single as Map;
      expect(body['entityId'], 'e1');
      expect(body['index'], 0);
      expect(body['lock'], <String>['critical']);
      expect(server.sureCalls, <bool>[true]);
    });

    test('多目标：出现一条自动锁住，再洗其余词条', () async {
      final server = _FakeFeatherServer(
        needReplace: true,
        results: <Map<String, int>>[
          <String, int>{'atk': 62, 'critical': 53, 'hpMax': 263},
          <String, int>{'atk': 62, 'critical': 120, 'hpMax': 263},
        ],
      );
      final cfg = FeatherWashConfig(
        priority: <String>['e2'],
        rules: <String, FeatherRule>{
          'e2': const FeatherRule(
            id: '160000003',
            name: '紫燕之羽',
            keep: <FeatherKeep>[
              FeatherKeep(attr: 'atk', min: 60, max: 120),
              FeatherKeep(attr: 'critical', min: 119, max: 240),
            ],
          ),
        },
      );
      Map<String, Object?>? saved;
      final r = await run(
        server,
        cfg: cfg,
        ctx: daily(feathers: <OwnedFeather>[ziyan()]),
        onParamsChanged: (p) async => saved = p,
      );
      expect(r.ok, isTrue);
      expect(server.washCount, 2);
      expect((server.washBodies.first as Map)['lock'], isEmpty);
      expect((server.washBodies.last as Map)['lock'], contains('atk'));
      expect(server.sureCalls, <bool>[true, true]);
      expect(r.message, contains('达标 1/1 根'));
      final savedCfg = FeatherWashConfig.fromJson(saved?['config']);
      expect(savedCfg.rules['e2']!.keep, isEmpty);
      expect(
        savedCfg.rules['e2']!.lock,
        containsAll(<String>['atk', 'critical']),
      );
    });

    test('已全部达标：不发请求', () async {
      final server = _FakeFeatherServer(needReplace: true, results: const []);
      final r = await run(
        server,
        cfg: config(),
        ctx: daily(
          feathers: <OwnedFeather>[
            lanfu(attrs: <String, int>{'atk': 62, 'critical': 88}),
          ],
        ),
      );
      expect(r.ok, isTrue);
      expect(server.washCount, 0);
      expect(r.message, contains('全部达标'));
    });

    test('没配置 / 没羽毛：直接失败，不发请求', () async {
      final server = _FakeFeatherServer(needReplace: true, results: const []);
      final r1 = await run(server, cfg: FeatherWashConfig.empty, ctx: daily());
      expect(r1.ok, isFalse);
      final r2 = await run(
        server,
        cfg: config(),
        ctx: daily(feathers: const <OwnedFeather>[]),
      );
      expect(r2.ok, isFalse);
      expect(server.routes, isEmpty);
    });

    test('只走免费洗练 + 确认两条路由，不买东西', () async {
      final server = _FakeFeatherServer(
        needReplace: true,
        results: <Map<String, int>>[
          <String, int>{'atk': 62, 'critical': 20},
        ],
      );
      await run(server, cfg: config(), ctx: daily());
      expect(server.routes.toSet(), <String>{
        kFeatherWashRoute,
        kFeatherWashSureRoute,
      });
      for (final r in server.routes) {
        expect(r.toLowerCase(), isNot(contains('buy')));
        expect(r, isNot(contains('ticket')));
      }
    });
  });

  group('全自动模式', () {
    const autoConfig = FeatherWashConfig(mode: FeatherWashMode.auto);

    test('只洗角色1当前翅膀；达到最高档就锁，槽位全锁即停，不写回配置', () async {
      final server = _FakeFeatherServer(
        needReplace: true,
        results: <Map<String, int>>[
          <String, int>{'atk': 65, 'critical': 20},
          <String, int>{'atk': 65, 'critical': 129},
        ],
      );
      Map<String, Object?>? saved;
      final r = await run(
        server,
        cfg: autoConfig,
        ctx: daily(feathers: <OwnedFeather>[autoFeather()]),
        onParamsChanged: (p) async => saved = p,
      );
      expect(r.ok, isTrue);
      expect(server.washCount, 2);
      // 第一次没锁；洗出满攻击后自动锁住，再洗暴击。
      expect((server.washBodies.first as Map)['lock'], isEmpty);
      expect((server.washBodies.last as Map)['lock'], <String>['atk']);
      expect(server.sureCalls, <bool>[true, true]);
      expect(saved, isNull, reason: '全自动不往 config 写 rules/priority');
      expect(r.message, contains('达标 1/1 根'));
    });

    test('免费次数用完即停（VIP5 只有 1 次）', () async {
      final server = _FakeFeatherServer(
        needReplace: false,
        results: <Map<String, int>>[
          <String, int>{'atk': 30, 'critical': 20},
        ],
      );
      final r = await run(
        server,
        cfg: autoConfig,
        ctx: daily(vipLevel: 5, feathers: <OwnedFeather>[autoFeather()]),
      );
      expect(r.ok, isTrue);
      expect(server.washCount, 1);
      expect(r.message, contains('今日次数已用尽'));
      expect(r.message, contains('未达标'));
    });

    test('同品质先洗战力低的（品质优先不变）', () async {
      final server = _FakeFeatherServer(
        needReplace: true,
        idOf: (eid) => '160000002',
        results: <Map<String, int>>[
          <String, int>{'atk': 65, 'critical': 129},
          <String, int>{'atk': 65, 'critical': 129},
        ],
      );
      final r = await run(
        server,
        cfg: autoConfig,
        ctx: daily(
          feathers: <OwnedFeather>[
            // 同品质，e2 战力更高 → 应排在 e1 后面。
            autoFeather(
              entityId: 'e2',
              id: '160000002',
              attrs: <String, int>{'atk': 30, 'critical': 20},
            ),
            autoFeather(attrs: <String, int>{'atk': 10, 'critical': 20}),
          ],
        ),
      );
      expect(r.ok, isTrue, reason: r.message);
      expect(server.washBodies, hasLength(2));
      expect((server.washBodies.first as Map)['entityId'], 'e1');
      expect((server.washBodies.last as Map)['entityId'], 'e2');
    });

    test('只认 p1 当前穿戴翅膀上的羽毛：p2 的羽毛一根都不洗', () async {
      final server = _FakeFeatherServer(
        needReplace: false,
        results: <Map<String, int>>[
          <String, int>{'atk': 65, 'critical': 129},
        ],
      );
      final r = await run(
        server,
        cfg: autoConfig,
        ctx: daily(
          feathers: <OwnedFeather>[
            // p1 的已经全满 → 不发请求。
            autoFeather(
              attrs: <String, int>{'atk': 65, 'critical': 129},
            ),
            // 品质更高、若误把 p2 算进来就会被洗。
            autoFeather(
              entityId: 'e2',
              quality: 3,
              role: 'p2',
              wingKey: 'p2:w2',
            ),
          ],
        ),
      );
      expect(r.ok, isTrue);
      expect(server.washCount, 0);
      expect(r.message, contains('全部词条已锁定'));
    });

    test('第一阶段满了才进入第二阶段（回血/回魔锁在剩余槽位）', () async {
      final server = _FakeFeatherServer(
        needReplace: true,
        results: <Map<String, int>>[
          <String, int>{
            'atk': 65,
            'critical': 129,
            'lucky': 129,
            'dodge': 129,
            'reMP': 1,
          },
        ],
      );
      final r = await run(
        server,
        cfg: autoConfig,
        // 4 个攻/暴/幸/闪已经在最高档，第 5 个槽位留给回魔。
        ctx: daily(
          feathers: <OwnedFeather>[
            autoFeather(
              attributeNum: 5,
              attrs: <String, int>{
                'atk': 65,
                'critical': 129,
                'lucky': 129,
                'dodge': 129,
                'hpMax': 100,
              },
            ),
          ],
        ),
      );
      expect(r.ok, isTrue);
      expect(server.washCount, 1);
      final lock = ((server.washBodies.single as Map)['lock'] as List).cast<String>();
      expect(
        lock,
        containsAll(<String>['atk', 'critical', 'lucky', 'dodge']),
      );
      expect(lock, isNot(contains('hpMax')));
      expect(r.message, contains('达标 1/1 根'));
    });
  });

  group('校验', () {
    test('空顺序 / 没条件 / 范围不可能；全锁住是完成态', () {
      final ctx = daily();
      expect(
        validateFeatherWashConfig(FeatherWashConfig.empty.toJson(), ctx),
        '请把要洗的羽毛加入洗练顺序',
      );
      expect(
        validateFeatherWashConfig(
          FeatherWashConfig(
            priority: <String>['e1'],
            rules: <String, FeatherRule>{
              'e1': const FeatherRule(id: '160000002', name: '蓝凫之羽'),
            },
          ).toJson(),
          ctx,
        ),
        '请给「蓝凫之羽」添加至少一条保留条件',
      );
      expect(
        validateFeatherWashConfig(
          config(
            keep: const <FeatherKeep>[
              FeatherKeep(attr: 'atk', min: 100, max: 120),
            ],
          ).toJson(),
          ctx,
        ),
        contains('范围永远达不到'),
      );
      // 全部词条都锁住 = 完成态，不再报“锁太多”。
      expect(
        validateFeatherWashConfig(
          config(
            lock: const <String>['atk', 'critical'],
            keep: const <FeatherKeep>[
              FeatherKeep(attr: 'atk', min: 60, max: 65),
            ],
          ).toJson(),
          ctx,
        ),
        isNull,
      );
    });
  });

  group('状态', () {
    final engine = ExecutabilityEngine(FunctionOpenCatalog());
    final info = getDailyTaskInfo('feather_wash')!;

    test('有免费次数且未达标 → 可执行 · 剩 N 次免费', () {
      final r = engine.evaluate(
        info,
        daily(
          byType: <String, Map<String, Object?>>{
            'feather_wash': <String, Object?>{'config': config().toJson()},
          },
        ),
      );
      expect(r.stateWord, '可执行');
      expect(r.suffix, '剩 3 次免费');
    });

    test('全部达标 → 已完成 · 全部达标', () {
      final r = engine.evaluate(
        info,
        daily(
          feathers: <OwnedFeather>[
            lanfu(attrs: <String, int>{'atk': 62, 'critical': 88}),
          ],
          byType: <String, Map<String, Object?>>{
            'feather_wash': <String, Object?>{'config': config().toJson()},
          },
        ),
      );
      expect(r.stateWord, '已完成');
      expect(r.suffix, '全部达标');
    });

    test('免费次数用完但未达标 → 已完成 · 今日次数已用尽', () {
      final r = engine.evaluate(
        info,
        daily(
          vipLevel: 5,
          used: 1,
          byType: <String, Map<String, Object?>>{
            'feather_wash': <String, Object?>{'config': config().toJson()},
          },
        ),
      );
      expect(r.stateWord, '已完成');
      expect(r.suffix, '今日次数已用尽');
    });

    test('右侧任务库模板：不看配置、不看羽毛，只看免费次数', () {
      final r = engine.evaluate(
        info,
        daily(feathers: const <OwnedFeather>[], taskCatalog: true),
      );
      expect(r.stateWord, '可执行');
      expect(r.suffix, '剩 3 次免费');
    });

    test('右侧任务库模板：免费次数用完 → 不可执行', () {
      final r = engine.evaluate(
        info,
        daily(
          vipLevel: 5,
          used: 1,
          feathers: const <OwnedFeather>[],
          taskCatalog: true,
        ),
      );
      expect(r.stateWord, '不可执行');
      expect(r.suffix, '今日免费次数已用尽');
    });

    test('右侧任务库模板：VIP 等级没有免费额度 → VIP N 才有免费次数', () {
      final r = engine.evaluate(
        info,
        daily(
          vipLevel: 1,
          feathers: const <OwnedFeather>[],
          taskCatalog: true,
        ),
      );
      expect(r.stateWord, '不可执行');
      expect(r.suffix, 'VIP5 才有免费次数');
    });

    test('没镶嵌羽毛 / 没配置 → 不可执行', () {
      final noFeather = engine.evaluate(
        info,
        daily(
          feathers: const <OwnedFeather>[],
          byType: <String, Map<String, Object?>>{
            'feather_wash': <String, Object?>{'config': config().toJson()},
          },
        ),
      );
      expect(noFeather.stateWord, '不可执行');
      expect(noFeather.suffix, '没有镶嵌羽毛');

      // 没配置（四态上下文不带参数）→ 按任务库口径只看免费次数，
      // 不再报「未配置洗练目标」（用户 2026-11-07：四态不读配置）。
      final noConfig = engine.evaluate(info, daily());
      final catalog = engine.evaluate(info, daily(taskCatalog: true));
      expect(noConfig.stateWord, catalog.stateWord);
      expect(noConfig.suffix, catalog.suffix);
      expect(noConfig.suffix, isNot('未配置洗练目标'));
    });
  });
}

class _FakeFeatherServer {
  _FakeFeatherServer({
    required this.needReplace,
    required this.results,
    this.idOf,
  });

  final bool needReplace;
  final List<Map<String, int>> results;

  /// 回包里的羽毛配置 id；不给 = 按 entityId 默认映射（e2 → 紫燕）。
  final String Function(String entityId)? idOf;
  final List<String> routes = <String>[];
  final List<Object?> bodies = <Object?>[];
  final List<bool> sureCalls = <bool>[];
  final List<Object?> washBodies = <Object?>[];
  int washCount = 0;

  Future<Object?> call(String route, Object? body) async {
    routes.add(route);
    bodies.add(body);
    if (route == kFeatherWashRoute) {
      washBodies.add(body);
      final i = washCount < results.length ? washCount : results.length - 1;
      final node = results.isEmpty
          ? <String, int>{'atk': 10, 'critical': 20}
          : results[i];
      final eid = '${(body as Map)['entityId'] ?? 'e1'}';
      washCount++;
      return <String, Object?>{
        'code': 200,
        'needReplace': needReplace,
        'feather': <String, Object?>{
          'entityId': eid,
          'id': idOf?.call(eid) ?? (eid == 'e2' ? '160000003' : '160000002'),
          ...node,
        },
        'everyDaySetting': <String, Object?>{'featherResetNum': washCount},
      };
    }
    if (route == kFeatherWashSureRoute) {
      sureCalls.add(asBool((body as Map)['replace']));
      return <String, Object?>{'code': 200};
    }
    return <String, Object?>{'code': 404};
  }
}
