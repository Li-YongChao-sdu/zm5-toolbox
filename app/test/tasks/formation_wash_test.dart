import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/core/logger.dart';
import 'package:zm5/core/util.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/domain/wash.dart';
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/tasks/formation_wash.dart';
import 'package:zm5/tasks/service/rules/formation_wash.dart';
import 'package:zm5/tasks/task.dart';

/// 阵法洗练：普通精魄 / 阵眼两池免费次数、自动锁、每次必发确认。
void main() {
  final Map<String, Object?> flagTable = <String, Object?>{
    '220030101': <String, Object?>{
      'id': 110015001,
      'name': '天气血魄',
      'part': '1',
      'pos': '101',
      'isWash': 1,
      'quality': 4,
      'attributeNum': 3,
      'atk': '10;120',
      'critical': '20;240',
    },
    '220030105': <String, Object?>{
      'id': 110015005,
      'name': '天气阵眼·阴',
      'part': '1',
      'pos': '501',
      'isWash': 2,
      'quality': 4,
      'attributeNum': 6,
      'atk': '20;200',
      'critical': '40;300',
    },
    '220010101': <String, Object?>{
      'id': 110005001,
      'name': '极土血魄',
      'part': '1',
      'pos': '101',
      'isWash': 0,
      'quality': 2,
      'attributeNum': 1,
      'atk': '10;75',
    },
  };
  final Map<String, Object?> vip = <String, Object?>{
    '0': <String, Object?>{
      'id': 0,
      'formationResetNum': 0,
      'formation2ResetNum': 0,
    },
    '7': <String, Object?>{
      'id': 7,
      'formationResetNum': 1,
      'formation2ResetNum': 1,
    },
    '8': <String, Object?>{
      'id': 8,
      'formationResetNum': 3,
      'formation2ResetNum': 2,
    },
  };
  Object? Function(String) tables() =>
      (t) => switch (t) {
        'FormationFlag' => flagTable,
        'VIP' => vip,
        _ => null,
      };

  Map<String, Object?> flagNode({
    required String entityId,
    required String id,
    required String part,
    required Map<String, Object?> attrs,
  }) => <String, Object?>{
    'entityId': entityId,
    'id': id,
    'part': part,
    ...attrs,
  };

  Map<String, Object?> formation({
    Map<String, Object?>? normal,
    Map<String, Object?>? yan,
    Map<String, Object?>? unwashable,
  }) => <String, Object?>{'101': ?normal, '501': ?yan, '102': ?unwashable};

  final defaultNormal = flagNode(
    entityId: 'e1',
    id: '220030101',
    part: '101',
    attrs: <String, Object?>{'atk': 10, 'critical': 20},
  );
  final defaultYan = flagNode(
    entityId: 'e2',
    id: '220030105',
    part: '501',
    attrs: <String, Object?>{'atk': 30, 'critical': 50},
  );

  DailyContext daily({
    int vipLevel = 7,
    int normalUsed = 0,
    int yanUsed = 0,
    Map<String, Object?>? formationMap,
    Map<String, Map<String, Object?>> byType =
        const <String, Map<String, Object?>>{},
    bool taskCatalog = false,
    bool withRawInfo = true,
  }) => DailyContext(
    slot: SlotInfo(index: 0),
    serverTime: DateTime(2026, 10, 21, 12),
    catalog: FunctionOpenCatalog(),
    questMap: const <int, dynamic>{},
    passedLevels: null,
    monthCardData: null,
    liveness: 0,
    vipLevel: vipLevel,
    everyDay: <String, Object?>{
      'formationResetNum': normalUsed,
      'formation2ResetNum': yanUsed,
    },
    rawInfo: withRawInfo
        ? <String, Object?>{
            'formation':
                formationMap ??
                formation(normal: defaultNormal, yan: defaultYan),
          }
        : null,
    stepParamsByType: byType,
    taskCatalog: taskCatalog,
    tables: tables(),
  );

  WashConfig config({
    List<String> priority = const <String>['e1'],
    List<String> lock = const <String>[],
    List<WashKeep> keep = const <WashKeep>[
      WashKeep(attr: 'atk', min: 60, max: 120),
    ],
    String id = '220030101',
    String name = '天气血魄',
  }) => WashConfig(
    priority: priority,
    rules: <String, WashRule>{
      for (final eid in priority)
        eid: WashRule(id: id, name: name, lock: lock, keep: keep),
    },
  );

  Future<TaskResult> run(
    _FakeFormationServer server, {
    required WashConfig cfg,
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
    return const FormationWashTask().run(c);
  }

  group('任务信息', () {
    test('type / 标题 / 文案 / 两池路由 / 不发背包道具', () {
      final info = const FormationWashTask().info;
      expect(info.type, 'formation_wash');
      expect(info.title, '阵法洗练');
      // 任务说明：任务行问号 / 配置弹窗副标题共用一句机制说明（不抄全文，只钉要点）。
      expect(info.description, isNotEmpty);
      expect(info.description, contains('免费次数'));
      expect(info.description, contains('保留原属性'));
      expect(info.group, '每日');
      expect(info.sub, '洗练');
      expect(info.routes, formationWashRoutes);
      expect(info.bagRewards?.kind, BagRewardsKind.none);
      expect(info.statusCopy!.ready, '按顺序洗练');
      expect(info.statusCopy!.done, '目标已达标');
      expect(info.statusCopy!.blocked, '没有可洗精魄');
      final params = info.paramsFor!(daily());
      expect(params.single.key, 'config');
      expect(params.single.editor, 'formationWash');
    });
  });

  group('执行', () {
    test('普通 / 阵眼各用各的池；不达标保留旧值，达标才替换', () async {
      final server = _FakeFormationServer(
        bases: <String, Map<String, Object?>>{
          'e1': <String, Object?>{'id': '220030101', 'part': '101'},
          'e2': <String, Object?>{'id': '220030105', 'part': '501'},
        },
        yanIds: const <String>{'e2'},
        results: <Map<String, Object?>>[
          <String, Object?>{'atk': 30, 'critical': 20},
          <String, Object?>{'atk': 180, 'critical': 50},
        ],
      );
      final cfg = WashConfig(
        priority: const <String>['e1', 'e2'],
        rules: <String, WashRule>{
          'e1': const WashRule(
            id: '220030101',
            name: '天气血魄',
            keep: <WashKeep>[WashKeep(attr: 'atk', min: 60, max: 120)],
          ),
          'e2': const WashRule(
            id: '220030105',
            name: '天气阵眼·阴',
            keep: <WashKeep>[WashKeep(attr: 'atk', min: 150, max: 200)],
          ),
        },
      );
      final r = await run(server, cfg: cfg, ctx: daily(vipLevel: 7));
      expect(r.ok, isTrue);
      expect(server.washCount, 2);
      expect(server.sureCalls, <bool>[false, true]);
      for (final body in server.washBodies.cast<Map>()) {
        expect(body['index'], 2, reason: '免费档固定 index 2');
      }
      expect((server.washBodies.first as Map)['entityId'], 'e1');
      expect((server.washBodies.last as Map)['entityId'], 'e2');
      expect(r.message, contains('普通洗练 1 次'));
      expect(r.message, contains('阵眼洗练 1 次'));
      expect(r.message, contains('达标 1/2 件'));
      expect(r.message, contains('未达标：天气血魄'));
      expect(r.message, contains('已达标：天气阵眼·阴'));
      expect(r.message, contains('今日次数已用尽'));
    });

    test('命中一条目标自动锁定，再洗其余词条', () async {
      final server = _FakeFormationServer(
        bases: <String, Map<String, Object?>>{
          'e1': <String, Object?>{'id': '220030101', 'part': '101'},
        },
        yanIds: const <String>{},
        results: <Map<String, Object?>>[
          <String, Object?>{'atk': 100, 'critical': 20},
          <String, Object?>{'atk': 100, 'critical': 150},
        ],
      );
      final cfg = config(
        keep: const <WashKeep>[
          WashKeep(attr: 'atk', min: 60, max: 120),
          WashKeep(attr: 'critical', min: 100, max: 240),
        ],
      );
      Map<String, Object?>? saved;
      final r = await run(
        server,
        cfg: cfg,
        ctx: daily(vipLevel: 8),
        onParamsChanged: (p) async => saved = p,
      );
      expect(r.ok, isTrue);
      expect(server.washCount, 2);
      expect((server.washBodies.first as Map)['lock'], isEmpty);
      expect((server.washBodies.last as Map)['lock'], <String>['atk']);
      expect(server.sureCalls, <bool>[true, true]);
      expect(r.message, contains('达标 1/1 件'));

      final savedCfg = WashConfig.fromJson(saved?['config']);
      expect(savedCfg.rules['e1']!.keep, isEmpty);
      expect(
        savedCfg.rules['e1']!.lock,
        containsAll(<String>['atk', 'critical']),
      );
    });

    test('replace=false 保留旧值：下一轮锁定仍按旧词条算', () async {
      final server = _FakeFormationServer(
        bases: <String, Map<String, Object?>>{
          'e1': <String, Object?>{'id': '220030101', 'part': '101'},
        },
        yanIds: const <String>{},
        results: <Map<String, Object?>>[
          <String, Object?>{'atk': 100, 'critical': 20},
          <String, Object?>{'atk': 30, 'critical': 20},
          <String, Object?>{'atk': 100, 'critical': 150},
        ],
      );
      final cfg = config(
        keep: const <WashKeep>[
          WashKeep(attr: 'atk', min: 60, max: 120),
          WashKeep(attr: 'critical', min: 100, max: 240),
        ],
      );
      final r = await run(server, cfg: cfg, ctx: daily(vipLevel: 8));
      expect(r.ok, isTrue);
      expect(server.washCount, 3);
      expect(server.sureCalls, <bool>[true, false, true]);
      // 第 2 次 replace=false → 当前值仍是 atk 100（自动锁住），不是 atk 30。
      expect((server.washBodies[2] as Map)['lock'], <String>['atk']);
      expect(r.message, contains('达标 1/1 件'));
    });

    test('普通池用完但阵眼还有 → 继续洗阵眼', () async {
      final server = _FakeFormationServer(
        bases: <String, Map<String, Object?>>{
          'e1': <String, Object?>{'id': '220030101', 'part': '101'},
          'e2': <String, Object?>{'id': '220030105', 'part': '501'},
        },
        yanIds: const <String>{'e2'},
        results: <Map<String, Object?>>[
          <String, Object?>{'atk': 180, 'critical': 50},
        ],
      );
      final cfg = WashConfig(
        priority: const <String>['e1', 'e2'],
        rules: <String, WashRule>{
          'e1': const WashRule(
            id: '220030101',
            name: '天气血魄',
            keep: <WashKeep>[WashKeep(attr: 'atk', min: 60, max: 120)],
          ),
          'e2': const WashRule(
            id: '220030105',
            name: '天气阵眼·阴',
            keep: <WashKeep>[WashKeep(attr: 'atk', min: 150, max: 200)],
          ),
        },
      );
      final r = await run(
        server,
        cfg: cfg,
        // 普通池 3 次已用完；阵眼还有 2 次。
        ctx: daily(vipLevel: 8, normalUsed: 3),
      );
      expect(r.ok, isTrue);
      expect(server.washCount, 1);
      expect((server.washBodies.single as Map)['entityId'], 'e2');
      expect(r.message, contains('普通洗练 0 次'));
      expect(r.message, contains('阵眼洗练 1 次'));
      expect(r.message, contains('未达标：天气血魄'));
      expect(r.message, contains('已达标：天气阵眼·阴'));
    });

    test('两池都用尽 → 不发请求，直接完成', () async {
      final server = _FakeFormationServer(
        bases: const <String, Map<String, Object?>>{},
        yanIds: const <String>{'e2'},
      );
      final r = await run(
        server,
        cfg: config(),
        ctx: daily(vipLevel: 7, normalUsed: 1, yanUsed: 1),
      );
      expect(r.ok, isTrue);
      expect(server.routes, isEmpty);
      expect(r.message, '今日免费次数已用尽，未洗练');

      final zero = await run(server, cfg: config(), ctx: daily(vipLevel: 0));
      expect(zero.ok, isTrue);
      expect(server.routes, isEmpty);
    });

    test('已达标 → 不发请求', () async {
      final server = _FakeFormationServer(
        bases: const <String, Map<String, Object?>>{},
        yanIds: const <String>{},
      );
      final r = await run(
        server,
        cfg: config(),
        ctx: daily(
          vipLevel: 8,
          formationMap: formation(
            normal: flagNode(
              entityId: 'e1',
              id: '220030101',
              part: '101',
              attrs: <String, Object?>{'atk': 100},
            ),
          ),
        ),
      );
      expect(r.ok, isTrue);
      expect(server.routes, isEmpty);
      expect(r.message, contains('全部达标'));
    });

    test('没有已装备阵旗 / 未配置 → 失败，不发请求', () async {
      final server = _FakeFormationServer(
        bases: const <String, Map<String, Object?>>{},
        yanIds: const <String>{},
      );
      final empty = await run(
        server,
        cfg: config(),
        ctx: daily(formationMap: const <String, Object?>{}),
      );
      expect(empty.ok, isFalse);
      final noConfig = await run(server, cfg: WashConfig.empty, ctx: daily());
      expect(noConfig.ok, isFalse);
      expect(server.routes, isEmpty);
    });
  });

  group('校验', () {
    test('空顺序 / 没条件 / 范围不可能 / isWash==0', () {
      final ctx = daily();
      expect(
        validateFormationWashConfig(WashConfig.empty.toJson(), ctx),
        '请把要洗的精魄加入洗练顺序',
      );
      expect(
        validateFormationWashConfig(
          WashConfig(
            priority: const <String>['e1'],
            rules: <String, WashRule>{
              'e1': const WashRule(id: '220030101', name: '天气血魄'),
            },
          ).toJson(),
          ctx,
        ),
        '请给「天气血魄」添加至少一条保留条件',
      );
      expect(
        validateFormationWashConfig(
          config(
            keep: const <WashKeep>[WashKeep(attr: 'atk', min: 200, max: 300)],
          ).toJson(),
          ctx,
        ),
        contains('范围永远达不到'),
      );

      // isWash == 0 的精魄不许加入洗练。
      final unwashableCtx = daily(
        formationMap: formation(
          unwashable: flagNode(
            entityId: 'e3',
            id: '220010101',
            part: '102',
            attrs: <String, Object?>{'atk': 10},
          ),
        ),
      );
      expect(
        validateFormationWashConfig(
          WashConfig(
            priority: const <String>['e3'],
            rules: <String, WashRule>{
              'e3': const WashRule(
                id: '220010101',
                name: '极土血魄',
                keep: <WashKeep>[WashKeep(attr: 'atk', min: 10, max: 75)],
              ),
            },
          ).toJson(),
          unwashableCtx,
        ),
        '「极土血魄」不能洗练',
      );
    });

    test('读不到存档不拦；没有可洗精魄要提示', () {
      expect(
        validateFormationWashConfig(
          config().toJson(),
          daily(withRawInfo: false),
        ),
        isNull,
      );
      expect(
        validateFormationWashConfig(
          config().toJson(),
          daily(formationMap: const <String, Object?>{}),
        ),
        '没有可洗的精魄（只列已装备的阵法旗）',
      );
    });
  });

  group('状态', () {
    final rule = FormationWashRule();
    final task = DailyTaskInfo.fromTaskInfo(const FormationWashTask().info);

    Map<String, Map<String, Object?>> byType(WashConfig cfg) =>
        <String, Map<String, Object?>>{
          'formation_wash': <String, Object?>{'config': cfg.toJson()},
        };

    test('任务库：两池次数都显示', () {
      final ctx = daily(vipLevel: 8, taskCatalog: true);
      expect(rule.isCompleted(ctx, task), isFalse);
      expect(rule.check(ctx, task), isNull);
      expect(rule.inlineDetail(ctx, task), '普通 3 次·阵眼 2 次');
    });

    test('任务库：VIP 不够 → VIP7 才有免费次数', () {
      final ctx = daily(vipLevel: 0, taskCatalog: true);
      expect(rule.check(ctx, task), 'VIP7 才有免费次数');
      expect(rule.inlineDetail(ctx, task), isNull);
    });

    test('任务库：两池都用尽 → 不可执行', () {
      final ctx = daily(
        vipLevel: 7,
        normalUsed: 1,
        yanUsed: 1,
        taskCatalog: true,
      );
      expect(rule.check(ctx, task), '今日免费次数已用尽');
    });

    test('方案步骤：没配置 → 与任务库同口径（四态不读配置）/ 没可洗精魄', () {
      // 没配置（四态上下文不带参数）→ 只看免费次数，不再报「未配置洗练目标」。
      final bare = rule.check(daily(), task);
      expect(bare, rule.check(daily(taskCatalog: true), task));
      expect(bare, isNot('未配置洗练目标'));
      expect(
        rule.check(
          daily(
            byType: byType(config()),
            formationMap: const <String, Object?>{},
          ),
          task,
        ),
        '没有可洗精魄',
      );
    });

    test('方案步骤：全部达标 → 已完成', () {
      final ctx = daily(
        vipLevel: 8,
        byType: byType(config()),
        formationMap: formation(
          normal: flagNode(
            entityId: 'e1',
            id: '220030101',
            part: '101',
            attrs: <String, Object?>{'atk': 100},
          ),
        ),
      );
      expect(rule.isCompleted(ctx, task), isTrue);
      expect(rule.inlineDetail(ctx, task), '全部达标');
    });

    test('方案步骤：对应池用完但没达标 → 已完成 · 今日次数已用尽', () {
      final ctx = daily(vipLevel: 7, normalUsed: 1, byType: byType(config()));
      expect(rule.isCompleted(ctx, task), isTrue);
      expect(rule.inlineDetail(ctx, task), '今日次数已用尽');
    });

    test('方案步骤：还有次数 → 可执行 · 剩余两池', () {
      final ctx = daily(vipLevel: 8, byType: byType(config()));
      expect(rule.isCompleted(ctx, task), isFalse);
      expect(rule.check(ctx, task), isNull);
      expect(rule.inlineDetail(ctx, task), '普通 3 次·阵眼 2 次');
    });
  });
}

class _FakeFormationServer {
  _FakeFormationServer({
    required this.bases,
    required this.yanIds,
    this.results = const <Map<String, Object?>>[],
  });

  /// `entityId` → 回包身份字段（`id` / `part`）。
  final Map<String, Map<String, Object?>> bases;

  /// 哪些实体是阵眼（决定 `everyDaySetting` 哪个计数 +1）。
  final Set<String> yanIds;

  /// 每次洗练回来的词条（按调用顺序；用完后重复最后一条）。
  final List<Map<String, Object?>> results;

  final List<String> routes = <String>[];
  final List<Object?> bodies = <Object?>[];
  final List<Object?> washBodies = <Object?>[];
  final List<bool> sureCalls = <bool>[];
  int washCount = 0;
  int normalUsed = 0;
  int yanUsed = 0;

  Future<Object?> call(String route, Object? body) async {
    routes.add(route);
    bodies.add(body);
    final req = body is Map ? body : const <Object?, Object?>{};
    final eid = '${req['entityId'] ?? ''}';
    if (route == kFormationWashRoute) {
      washBodies.add(body);
      final r = results.isEmpty
          ? const <String, Object?>{}
          : results[math.min(washCount, results.length - 1)];
      washCount++;
      final target = '${r['entityId'] ?? eid}';
      final base =
          bases[target] ??
          bases[eid] ??
          const <String, Object?>{'id': '', 'part': ''};
      if (yanIds.contains(target)) {
        yanUsed++;
      } else {
        normalUsed++;
      }
      return <String, Object?>{
        'code': 200,
        'formationFlag': <String, Object?>{'entityId': target, ...base, ...r},
        'everyDaySetting': <String, Object?>{
          'formationResetNum': normalUsed,
          'formation2ResetNum': yanUsed,
        },
      };
    }
    if (route == kFormationWashSureRoute) {
      sureCalls.add(asBool(req['replace']));
      return <String, Object?>{'code': 200};
    }
    return <String, Object?>{'code': 404};
  }
}
