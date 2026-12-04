import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/core/logger.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/domain/rune.dart';
import 'package:zm5/domain/wash.dart';
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/tasks/rune_wash.dart';
import 'package:zm5/tasks/service/rules/rune_wash.dart';
import 'package:zm5/tasks/task.dart';

/// 符魂洗练：只洗已镶嵌的灵符，只走免费档。
///
/// 机制（已核对）：
/// * 免费档 `scene.magicWeaponHandler.tryResetRuneAttr`，body `{entityId, type: 2}`；
/// * 回包 `newAttr` 是候选整条灵符；单条条件不达标**不发确认**，服务端保留原属性；
/// * 条件命中才发 `confirmResetRuneAttr`（body `{}`），用 `rune` 或候选作为新值；
/// * 条件是**单条**「词条 > N」（用户 2026-10-22）：严格大于，旧 `keep`
///   区间配置迁成 `runeAttr` / `runeMin`（见 `runeWashConfigOf`）。
void main() {
  final Map<String, Object?> runeTable = <String, Object?>{
    '2001': <String, Object?>{
      'id': 2001,
      'name': '火符',
      'quality': 2,
      'attributeNum': 2,
      'attributes': 'atk;hit',
      'atk': '10;65',
      'hit': '5;40',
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
    'hit': <String, Object?>{
      'v1': 9,
      'v2': 20,
      'v3': 40,
      'v4': 70,
      'v5': 100,
      'v6': 150,
    },
  };
  final Map<String, Object?> vip = <String, Object?>{
    '0': <String, Object?>{'id': 0, 'runeResetNum': 0},
    '8': <String, Object?>{'id': 8, 'runeResetNum': 3},
  };
  Object? Function(String) tables() =>
      (t) => switch (t) {
        'Rune' => runeTable,
        'QualityColor' => quality,
        'VIP' => vip,
        _ => null,
      };

  Map<String, Object?> info({Map<String, int>? attrs}) => <String, Object?>{
    'p1': <String, Object?>{
      'equipments': <String, Object?>{
        'amulet': <String, Object?>{
          'entityId': 'm1',
          'id': '1001',
          'name': '乾坤袋',
          'inlay': <Object?, Object?>{
            0: <String, Object?>{
              'type': 'rune',
              'entityId': 'r1',
              'id': '2001',
              'name': '火符',
              'part': 0,
              ...?attrs,
            },
          },
        },
      },
    },
  };

  DailyContext daily({
    int vipLevel = 8,
    int used = 0,
    Map<String, Object?>? raw,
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
    everyDay: <String, Object?>{'runeResetNum': used},
    rawInfo: raw ?? info(),
    stepParamsByType: byType,
    taskCatalog: taskCatalog,
    tables: tables(),
  );

  WashConfig config({
    String attr = 'atk',
    int min = 60,
  }) => WashConfig(
    priority: <String>['r1'],
    rules: <String, WashRule>{
      'r1': WashRule(id: '2001', name: '火符', runeAttr: attr, runeMin: min),
    },
  );

  Future<TaskResult> run(
    _FakeRuneServer server, {
    required WashConfig cfg,
    required DailyContext ctx,
  }) async {
    final c = TaskContext(
      onRequest: server.call,
      log: Logger()..minLevel = LogLevel.error,
      daily: ctx,
      tables: tables(),
      params: <String, Object?>{'config': cfg.toJson()},
    );
    return const RuneWashTask().run(c);
  }

  group('执行', () {
    test('候选不达标不发确认；达标才确认并停', () async {
      final server = _FakeRuneServer(
        results: <Map<String, int>>[
          <String, int>{'atk': 30, 'hit': 5},
          <String, int>{'atk': 62, 'hit': 5},
        ],
      );
      final r = await run(server, cfg: config(), ctx: daily());
      expect(r.ok, isTrue);
      expect(server.tryCount, 2);
      expect(server.confirmCount, 1);
      expect(server.confirmBodies.single, isEmpty);
      expect(r.message, contains('洗练 2 次'));
      expect(r.message, contains('替换 1 次'));
      expect(r.message, contains('达标 1/1'));
    });

    test('不达标就继续洗，免费次数用完停（VIP8 只有 3 次）', () async {
      final server = _FakeRuneServer(
        results: <Map<String, int>>[
          <String, int>{'atk': 30, 'hit': 5},
          <String, int>{'atk': 31, 'hit': 5},
          <String, int>{'atk': 32, 'hit': 5},
        ],
      );
      final r = await run(
        server,
        cfg: config(),
        ctx: daily(vipLevel: 8, used: 0),
      );
      expect(r.ok, isTrue);
      expect(server.tryCount, 3);
      expect(server.confirmCount, 0);
      expect(r.message, contains('今日次数已用尽'));
      expect(r.message, contains('未达标'));
    });

    test('已达标：不发请求', () async {
      final server = _FakeRuneServer(results: const <Map<String, int>>[]);
      final r = await run(
        server,
        cfg: config(),
        ctx: daily(raw: info(attrs: <String, int>{'atk': 62, 'hit': 5})),
      );
      expect(r.ok, isTrue);
      expect(server.tryCount, 0);
      expect(r.message, contains('全部达标'));
    });

    test('免费次数已用完：不发请求，直接报次数用尽', () async {
      final server = _FakeRuneServer(results: const <Map<String, int>>[]);
      final r = await run(
        server,
        cfg: config(),
        ctx: daily(vipLevel: 8, used: 3),
      );
      expect(r.ok, isTrue);
      expect(server.tryCount, 0);
      expect(r.message, contains('今日免费次数已用尽'));
    });

    test('回包带 everyDaySetting.runeResetNum 时以它为准', () async {
      final server = _FakeRuneServer(
        results: <Map<String, int>>[
          <String, int>{'atk': 30, 'hit': 5},
        ],
        // 服务端说今天已经用了 3 次 → 本地剩 0，不再洗。
        used: 3,
      );
      final r = await run(
        server,
        cfg: config(),
        ctx: daily(vipLevel: 8, used: 0),
      );
      expect(server.tryCount, 1);
      expect(server.confirmCount, 0);
      expect(r.message, contains('今日次数已用尽'));
    });

    test('只走免费洗练 + 确认两条路由，不买东西', () async {
      final server = _FakeRuneServer(
        results: <Map<String, int>>[
          <String, int>{'atk': 62, 'hit': 5},
        ],
      );
      await run(server, cfg: config(), ctx: daily());
      expect(server.routes.toSet(), <String>{
        kRuneWashRoute,
        kRuneWashSureRoute,
      });
      for (final route in server.routes) {
        expect(route.toLowerCase(), isNot(contains('buy')));
        expect(route, isNot(contains('ticket')));
      }
      expect(server.tryBodies.single, <String, Object?>{
        'entityId': 'r1',
        'type': 2,
      });
    });

    test('没配置 / 读不到存档：直接失败，不发请求', () async {
      final server = _FakeRuneServer(results: const <Map<String, int>>[]);
      final r1 = await run(server, cfg: WashConfig.empty, ctx: daily());
      expect(r1.ok, isFalse);
      final r2 = await run(
        server,
        cfg: config(),
        ctx: DailyContext(
          slot: SlotInfo(index: 0),
          serverTime: DateTime(2026, 10, 21, 12),
          catalog: FunctionOpenCatalog(),
          questMap: const <int, dynamic>{},
          passedLevels: null,
          monthCardData: null,
          liveness: 0,
          rawInfo: null,
          tables: tables(),
        ),
      );
      expect(r2.ok, isFalse);
      expect(server.routes, isEmpty);
    });
  });

  group('校验', () {
    test('空顺序 / 没条件 / 范围不可能', () {
      final ctx = daily();
      expect(
        validateRuneWashConfig(WashConfig.empty.toJson(), ctx),
        '请把要洗的灵符加入洗练顺序',
      );
      expect(
        validateRuneWashConfig(
          WashConfig(
            priority: <String>['r1'],
            rules: <String, WashRule>{
              'r1': const WashRule(id: '2001', name: '火符'),
            },
          ).toJson(),
          ctx,
        ),
        '请给「火符」设置达标条件',
      );
      expect(
        validateRuneWashConfig(
          config(min: 100).toJson(),
          ctx,
        ),
        contains('范围永远达不到'),
      );
    });

    test('门槛等于范围上限也永远达不到（严格大于）', () {
      // atk 范围 10~65：门槛 65 → 要 > 65，洗不出来。
      expect(
        validateRuneWashConfig(config(min: 65).toJson(), daily()),
        contains('范围永远达不到'),
      );
      // 门槛 64 → > 64 就是 65，可以。
      expect(validateRuneWashConfig(config(min: 64).toJson(), daily()), isNull);
    });

    test('旧 keep 区间配置迁成单条条件（取第一条的下限）', () {
      final legacy = WashConfig(
        priority: <String>['r1'],
        rules: <String, WashRule>{
          'r1': const WashRule(
            id: '2001',
            name: '火符',
            keep: <WashKeep>[WashKeep(attr: 'atk', min: 60, max: 65)],
          ),
        },
      );
      // 迁移后 atk=62 达标（62 > 60）；keep 清空。
      expect(
        runeKeepMeets(<String, int>{'atk': 62, 'hit': 5}, legacy.ruleOf('r1')!),
        isFalse,
        reason: '迁移前 keep 语义不参与单条判断',
      );
      final migrated = runeWashConfigOf(legacy.toJson()).ruleOf('r1')!;
      expect(migrated.runeAttr, 'atk');
      expect(migrated.runeMin, 60);
      expect(migrated.keep, isEmpty);
      expect(
        runeKeepMeets(<String, int>{'atk': 62, 'hit': 5}, migrated),
        isTrue,
      );
      // 严格大于：恰好等于门槛不算达标。
      expect(
        runeKeepMeets(<String, int>{'atk': 60, 'hit': 5}, migrated),
        isFalse,
      );
      // 新格式配置原样返回（不重复迁）。
      final modern = config().toJson();
      expect(runeWashConfigOf(modern).ruleOf('r1')!.runeMin, 60);
    });

    test('读不到存档不拦；找不到的灵符保留配置', () {
      final noInfo = DailyContext(
        slot: SlotInfo(index: 0),
        serverTime: DateTime(2026, 10, 21, 12),
        catalog: FunctionOpenCatalog(),
        questMap: const <int, dynamic>{},
        passedLevels: null,
        monthCardData: null,
        liveness: 0,
        rawInfo: null,
        tables: tables(),
      );
      expect(validateRuneWashConfig(config().toJson(), noInfo), isNull);
      expect(
        validateRuneWashConfig(
          WashConfig(
            priority: <String>['gone'],
            rules: <String, WashRule>{
              'gone': const WashRule(id: '2001', name: '火符'),
            },
          ).toJson(),
          daily(),
        ),
        isNull,
      );
    });
  });

  group('状态规则', () {
    final rule = RuneWashRule();
    const task = DailyTaskInfo(
      type: 'rune_wash',
      title: '符魂洗练',
      description: '',
      group: '每日',
      sub: '洗练',
      routes: runeWashRoutes,
      params: <TaskParam>[],
      executabilityRules: <String>['runeWash'],
    );

    test('任务库：VIP 表缺 → 配置未加载', () {
      final ctx = DailyContext(
        slot: SlotInfo(index: 0),
        serverTime: DateTime(2026, 10, 21, 12),
        catalog: FunctionOpenCatalog(),
        questMap: const <int, dynamic>{},
        passedLevels: null,
        monthCardData: null,
        liveness: 0,
        taskCatalog: true,
        tables: (t) => t == 'VIP' ? null : tables()(t),
      );
      expect(rule.check(ctx, task), '配置未加载');
    });

    test('任务库：当前 VIP 没有免费次数 → VIP N 才有免费次数', () {
      final ctx = daily(vipLevel: 0, taskCatalog: true);
      expect(rule.check(ctx, task), 'VIP8 才有免费次数');
      expect(rule.inlineDetail(ctx, task), isNull);
    });

    test('任务库：还有免费次数 → 可执行 · 剩 N 次；用完 → 不可执行', () {
      final ok = daily(vipLevel: 8, used: 1, taskCatalog: true);
      expect(rule.check(ok, task), isNull);
      expect(rule.inlineDetail(ok, task), '剩 2 次免费');

      final none = daily(vipLevel: 8, used: 3, taskCatalog: true);
      expect(rule.check(none, task), '今日免费次数已用尽');
    });

    test('方案步骤：未配置 → 与任务库同口径（四态不读配置）/ 没有灵符 / …', () {
      // 没配置（四态上下文不带参数）→ 只看免费次数，不再报「未配置洗练目标」。
      final bare = rule.check(daily(), task);
      expect(bare, rule.check(daily(taskCatalog: true), task));
      expect(bare, isNot('未配置洗练目标'));
      expect(
        rule.check(
          daily(
            raw: <String, Object?>{
              'p1': <String, Object?>{
                'equipments': <String, Object?>{},
              },
            },
            byType: <String, Map<String, Object?>>{
              'rune_wash': <String, Object?>{'config': config().toJson()},
            },
          ),
          task,
        ),
        '没有镶嵌灵符',
      );
      expect(
        rule.check(
          daily(
            byType: <String, Map<String, Object?>>{
              'rune_wash': <String, Object?>{
                'config': WashConfig(
                  priority: <String>['gone'],
                  rules: <String, WashRule>{
                    'gone': const WashRule(id: '2001', name: '火符'),
                  },
                ).toJson(),
              },
            },
          ),
          task,
        ),
        '找不到灵符',
      );

      final allMet = daily(
        raw: info(attrs: <String, int>{'atk': 62, 'hit': 5}),
        byType: <String, Map<String, Object?>>{
          'rune_wash': <String, Object?>{'config': config().toJson()},
        },
      );
      expect(rule.isCompleted(allMet, task), isTrue);
      expect(rule.inlineDetail(allMet, task), '全部达标');

      final usedUp = daily(
        vipLevel: 8,
        used: 3,
        byType: <String, Map<String, Object?>>{
          'rune_wash': <String, Object?>{'config': config().toJson()},
        },
      );
      expect(rule.isCompleted(usedUp, task), isTrue);
      expect(rule.inlineDetail(usedUp, task), '今日次数已用尽');

      final ready = daily(
        byType: <String, Map<String, Object?>>{
          'rune_wash': <String, Object?>{'config': config().toJson()},
        },
      );
      expect(rule.check(ready, task), isNull);
      expect(rule.inlineDetail(ready, task), '剩 3 次免费');
    });

    test('没配保留条件 / 条件不可能 → 不可执行（不再显示剩 N 次）', () {
      final noKeep = daily(
        byType: <String, Map<String, Object?>>{
          'rune_wash': <String, Object?>{
            'config': WashConfig(
              priority: <String>['r1'],
              rules: <String, WashRule>{
                'r1': const WashRule(id: '2001', name: '火符'),
              },
            ).toJson(),
          },
        },
      );
      expect(rule.check(noKeep, task), '未配置洗练目标');
      expect(rule.inlineDetail(noKeep, task), isNull);

      // 配置表里 atk 只到 65：门槛落在范围外 → 永远洗不出来。
      final impossible = daily(
        byType: <String, Map<String, Object?>>{
          'rune_wash': <String, Object?>{
            'config': config(min: 70).toJson(),
          },
        },
      );
      expect(rule.check(impossible, task), '保留条件无法达成');
      expect(rule.inlineDetail(impossible, task), isNull);

      // 存档里的灵符 id 在 Rune 表里查不到 → 没有范围可对照，也算不可达成。
      final noRow = daily(
        raw: <String, Object?>{
          'p1': <String, Object?>{
            'equipments': <String, Object?>{
              'amulet': <String, Object?>{
                'entityId': 'm1',
                'inlay': <Object?, Object?>{
                  0: <String, Object?>{
                    'type': 'rune',
                    'entityId': 'r1',
                    'id': '9999',
                    'part': 0,
                    'atk': 10,
                  },
                },
              },
            },
          },
        },
        byType: <String, Map<String, Object?>>{
          'rune_wash': <String, Object?>{'config': config().toJson()},
        },
      );
      expect(rule.check(noRow, task), '保留条件无法达成');
    });
  });
}

class _FakeRuneServer {
  _FakeRuneServer({required this.results, this.used});

  final List<Map<String, int>> results;

  /// 回包 `everyDaySetting.runeResetNum` 的值；null = 不回这个字段。
  final int? used;

  final List<String> routes = <String>[];
  final List<Object?> tryBodies = <Object?>[];
  final List<Object?> confirmBodies = <Object?>[];
  int tryCount = 0;
  int confirmCount = 0;

  Future<Object?> call(String route, Object? body) async {
    routes.add(route);
    if (route == kRuneWashRoute) {
      tryBodies.add(body);
      final i = tryCount < results.length ? tryCount : results.length - 1;
      final attrs = results.isEmpty
          ? <String, int>{'atk': 10, 'hit': 5}
          : results[i];
      tryCount++;
      return <String, Object?>{
        'code': 200,
        'newAttr': <String, Object?>{
          'type': 'rune',
          'entityId': 'r1',
          'id': '2001',
          'name': '火符',
          'part': 0,
          ...attrs,
        },
        if (used != null)
          'everyDaySetting': <String, Object?>{'runeResetNum': used},
      };
    }
    if (route == kRuneWashSureRoute) {
      confirmBodies.add(body);
      confirmCount++;
      return <String, Object?>{
        'code': 200,
        'rune': <String, Object?>{
          'type': 'rune',
          'entityId': 'r1',
          'id': '2001',
          'name': '火符',
          'part': 0,
          if (results.isNotEmpty) ...results.last,
        },
      };
    }
    return <String, Object?>{'code': 404};
  }
}
