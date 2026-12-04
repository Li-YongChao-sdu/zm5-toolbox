import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/core/logger.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/domain/wash.dart';
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/tasks/magic_weapon_wash.dart';
import 'package:zm5/tasks/service/rules/magic_weapon_wash.dart';
import 'package:zm5/tasks/task.dart';

/// 法宝洗练：只用免费次数、回包立即替换、目标命中 / 免费用完 / 回包缺数据都要停。
///
/// 五行可选数量按品质有上限（`MagicweaponEments[quality].num`，2026-10-22）：
///  fixture 里品质 2 → 最多 2 个五行。
void main() {
  final Map<String, Object?> magicTable = <String, Object?>{
    '210000001': <String, Object?>{
      'id': 210000001,
      'name': '紫金葫芦',
      'growthRate': '32;65',
      'quality': 2,
    },
  };
  final Map<String, Object?> ements = <String, Object?>{
    '1': <String, Object?>{'id': 1, 'num': 2},
    '2': <String, Object?>{'id': 2, 'num': 2},
    '5': <String, Object?>{'id': 5, 'num': 3},
  };
  final Map<String, Object?> vip = <String, Object?>{
    '3': <String, Object?>{'id': 3, 'amuletResetNum': 0},
    '4': <String, Object?>{'id': 4, 'amuletResetNum': 5},
  };
  Object? Function(String) tables() =>
      (t) => switch (t) {
        'Magicweapon' => magicTable,
        'MagicweaponEments' => ements,
        'VIP' => vip,
        _ => null,
      };

  Map<String, Object?> maple({
    int growth = 40,
    Object? five = const <int>[2],
  }) => <String, Object?>{
    'entityId': 'a1',
    'id': '210000001',
    'name': '紫金葫芦',
    'level': 3,
    'growthRate': growth,
    'fiveElements': five,
    'quality': 2,
  };

  Map<String, Object?> rawInfo({
    Map<String, Object?>? p1,
    Map<String, Object?>? p2,
  }) => <String, Object?>{
    'p1': <String, Object?>{
      'equipments': <String, Object?>{'amulet': p1},
    },
    'p2': <String, Object?>{
      'equipments': <String, Object?>{'amulet': p2},
    },
    'bag': <String, Object?>{'magicWeapon': null},
  };

  DailyContext daily({
    int vipLevel = 4,
    int used = 0,
    Map<String, Object?>? info,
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
    everyDay: <String, Object?>{'amuletResetCnt': used},
    rawInfo: info ?? rawInfo(p1: maple()),
    stepParamsByType: byType,
    taskCatalog: taskCatalog,
    tables: tables(),
  );

  WashConfig config({
    required String eid,
    bool checkGrowth = true,
    int growthMin = 55,
    bool checkFive = false,
    List<int> fiveElements = const <int>[],
  }) => WashConfig(
    priority: <String>[eid],
    rules: <String, WashRule>{
      eid: WashRule(
        id: '210000001',
        name: '紫金葫芦',
        checkGrowth: checkGrowth,
        growthMin: growthMin,
        checkFive: checkFive,
        fiveElements: fiveElements,
      ),
    },
  );

  Future<TaskResult> run(
    _FakeMagicServer server, {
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
    return const MagicWeaponWashTask().run(c);
  }

  group('执行', () {
    test('回包 newMagicWeapon 立即替换；命中目标就停', () async {
      final server = _FakeMagicServer(
        results: <Map<String, Object?>>[
          <String, Object?>{
            'entityId': 'a1',
            'id': '210000001',
            'growthRate': 50,
            'fiveElements': <int>[2],
          },
          <String, Object?>{
            'entityId': 'a1',
            'id': '210000001',
            'growthRate': 60,
            'fiveElements': <int>[2],
          },
        ],
      );
      final r = await run(
        server,
        cfg: config(eid: 'a1'),
        ctx: daily(),
      );
      expect(r.ok, isTrue);
      expect(server.washCount, 2);
      expect(server.bodies.first, containsPair('attr', 3));
      expect(server.bodies.first, containsPair('entityId', 'a1'));
      expect(r.message, contains('洗练 2 次'));
      expect(r.message, contains('达标 1/1 件'));
    });

    test('已达标不发请求', () async {
      final server = _FakeMagicServer(results: const <Map<String, Object?>>[]);
      final cfg = config(eid: 'a1', growthMin: 30);
      final r = await run(
        server,
        cfg: cfg,
        ctx: daily(info: rawInfo(p1: maple(growth: 40))),
      );
      expect(r.ok, isTrue);
      expect(server.washCount, 0);
      expect(r.message, contains('全部达标'));
    });

    test('免费用完就停（VIP4 共 5 次，用 4 次剩 1 次）', () async {
      final server = _FakeMagicServer(
        used: 4,
        results: <Map<String, Object?>>[
          <String, Object?>{
            'entityId': 'a1',
            'id': '210000001',
            'growthRate': 33,
            'fiveElements': <int>[2],
          },
        ],
      );
      final r = await run(
        server,
        cfg: config(eid: 'a1', growthMin: 64),
        ctx: daily(used: 4),
      );
      expect(r.ok, isTrue);
      expect(server.washCount, 1);
      expect(r.message, contains('今日次数已用尽'));
      expect(r.message, contains('未达标'));
    });

    test('VIP 免费次数为 0 时不发请求', () async {
      final server = _FakeMagicServer(results: const <Map<String, Object?>>[]);
      final r = await run(
        server,
        cfg: config(eid: 'a1'),
        ctx: daily(vipLevel: 3),
      );
      expect(r.ok, isTrue);
      expect(server.washCount, 0);
      expect(r.message, contains('今日次数已用尽'));
    });

    test('回包缺 newMagicWeapon：失败且不空转', () async {
      final server = _FakeMagicServer(results: const [], omitWeapon: true);
      final r = await run(
        server,
        cfg: config(eid: 'a1'),
        ctx: daily(),
      );
      expect(r.ok, isFalse);
      expect(server.washCount, 1);
      expect(r.message, contains('缺少法宝数据'));
    });

    test('找不到法宝 / 没配置：直接失败，不发请求', () async {
      final server = _FakeMagicServer(results: const <Map<String, Object?>>[]);
      final r1 = await run(
        server,
        cfg: config(eid: 'a1'),
        ctx: daily(info: rawInfo()),
      );
      expect(r1.ok, isFalse);
      final r2 = await run(server, cfg: WashConfig.empty, ctx: daily());
      expect(r2.ok, isFalse);
      expect(server.washCount, 0);
    });

    test('目标无效（一项都没勾）→ 跳过，不空洗', () async {
      final server = _FakeMagicServer(results: const <Map<String, Object?>>[]);
      final r = await run(
        server,
        cfg: config(eid: 'a1', checkGrowth: false),
        ctx: daily(),
      );
      expect(server.washCount, 0, reason: '无效目标不能把免费次数白烧');
      expect(r.message, contains('跳过'));
    });
  });

  group('校验', () {
    test('顺序 / 目标 / 成长率范围', () {
      final ctx = daily();
      expect(
        validateMagicWeaponWashConfig(WashConfig.empty.toJson(), ctx),
        '请把要洗的法宝加入洗练顺序',
      );
      expect(
        validateMagicWeaponWashConfig(
          config(eid: 'a1', checkGrowth: false).toJson(),
          ctx,
        ),
        contains('至少勾选'),
      );
      // 成长率目标是**严格大于**：门槛等于上限那一点永远达不到。
      expect(
        validateMagicWeaponWashConfig(
          config(eid: 'a1', growthMin: 65).toJson(),
          ctx,
        ),
        contains('要小于 65'),
      );
      expect(
        validateMagicWeaponWashConfig(
          config(eid: 'a1', growthMin: 66).toJson(),
          ctx,
        ),
        contains('要小于 65'),
      );
      expect(
        validateMagicWeaponWashConfig(
          config(eid: 'a1', growthMin: 31).toJson(),
          ctx,
        ),
        contains('32~65'),
      );
      expect(
        validateMagicWeaponWashConfig(
          config(
            eid: 'a1',
            checkGrowth: false,
            checkFive: true,
            fiveElements: const <int>[],
          ).toJson(),
          ctx,
        ),
        contains('至少选择一个五行'),
      );
      // 品质 2 上限 2 个五行：选 3 个拦下来。
      expect(
        validateMagicWeaponWashConfig(
          config(
            eid: 'a1',
            checkGrowth: false,
            checkFive: true,
            fiveElements: const <int>[1, 2, 3],
          ).toJson(),
          ctx,
        ),
        contains('最多 2 个（品质上限）'),
      );
      // 2 个（等于上限）放行。
      expect(
        validateMagicWeaponWashConfig(
          config(
            eid: 'a1',
            checkGrowth: false,
            checkFive: true,
            fiveElements: const <int>[1, 2],
          ).toJson(),
          ctx,
        ),
        isNull,
      );
      expect(
        validateMagicWeaponWashConfig(config(eid: 'a1').toJson(), ctx),
        isNull,
      );
    });

    test('未知存档不拦；没有法宝提示', () {
      final unknown = DailyContext(
        slot: SlotInfo(index: 0),
        serverTime: DateTime(2026, 10, 21, 12),
        catalog: FunctionOpenCatalog(),
        questMap: const <int, dynamic>{},
        passedLevels: null,
        monthCardData: null,
        liveness: 0,
        vipLevel: 4,
        rawInfo: null,
        tables: tables(),
      );
      expect(
        validateMagicWeaponWashConfig(config(eid: 'a1').toJson(), unknown),
        isNull,
      );
      expect(
        validateMagicWeaponWashConfig(
          config(eid: 'a1').toJson(),
          daily(info: rawInfo()),
        ),
        contains('没有可洗法宝'),
      );
    });
  });

  group('状态', () {
    final rule = MagicWeaponWashRule();
    final info = DailyTaskInfo(
      type: 'magic_weapon_wash',
      title: '法宝洗练',
      description: '',
      group: '每日',
      sub: '洗练',
      routes: magicWeaponWashRoutes,
      params: const <TaskParam>[],
      bagRewards: const BagRewards.none(),
      executabilityRules: const <String>[],
    );

    test('任务库：VIP4 起才有免费次数 → 低于 VIP4 不可执行', () {
      final ctx = daily(vipLevel: 3, taskCatalog: true);
      expect(rule.check(ctx, info), 'VIP4 才有免费次数');
    });

    test('任务库：有次数 → 剩 N 次免费', () {
      final ctx = daily(vipLevel: 4, taskCatalog: true);
      expect(rule.check(ctx, info), isNull);
      expect(rule.inlineDetail(ctx, info), '剩 5 次免费');
    });

    test('任务库：次数用完 → 今日免费次数已用尽', () {
      final ctx = daily(vipLevel: 4, used: 5, taskCatalog: true);
      expect(rule.check(ctx, info), '今日免费次数已用尽');
    });

    test('方案步骤：全部达标 → 已完成 · 全部达标', () {
      final ctx = daily(
        info: rawInfo(p1: maple(growth: 60)),
        byType: <String, Map<String, Object?>>{
          'magic_weapon_wash': <String, Object?>{
            'config': config(eid: 'a1').toJson(),
          },
        },
      );
      expect(rule.isCompleted(ctx, info), isTrue);
      expect(rule.inlineDetail(ctx, info), '全部达标');
    });

    test('方案步骤：未达标且有次数 → 剩 N 次免费', () {
      final ctx = daily(
        info: rawInfo(p1: maple(growth: 40)),
        byType: <String, Map<String, Object?>>{
          'magic_weapon_wash': <String, Object?>{
            'config': config(eid: 'a1').toJson(),
          },
        },
      );
      expect(rule.isCompleted(ctx, info), isFalse);
      expect(rule.check(ctx, info), isNull);
      expect(rule.inlineDetail(ctx, info), '剩 5 次免费');
    });

    test('方案步骤：五行超出品质上限 → 不可执行', () {
      final ctx = daily(
        info: rawInfo(p1: maple()),
        byType: <String, Map<String, Object?>>{
          'magic_weapon_wash': <String, Object?>{
            'config': config(
              eid: 'a1',
              checkGrowth: false,
              checkFive: true,
              fiveElements: const <int>[1, 2, 3],
            ).toJson(),
          },
        },
      );
      expect(rule.check(ctx, info), '五行超出品质上限（最多 2 个）');
    });

    test('方案步骤：没配置 → 与任务库同口径（四态不读配置）/ 没有法宝 / 找不到法宝', () {
      // 没配置（四态上下文不带参数）→ 只看免费次数，不再报「未配置洗练目标」。
      final bare = rule.check(daily(), info);
      expect(bare, rule.check(daily(taskCatalog: true), info));
      expect(bare, isNot('未配置洗练目标'));
      expect(
        rule.check(
          daily(
            info: rawInfo(),
            byType: <String, Map<String, Object?>>{
              'magic_weapon_wash': <String, Object?>{
                'config': config(eid: 'a1').toJson(),
              },
            },
          ),
          info,
        ),
        '没有法宝',
      );
      expect(
        rule.check(
          daily(
            info: rawInfo(p1: maple()),
            byType: <String, Map<String, Object?>>{
              'magic_weapon_wash': <String, Object?>{
                'config': config(eid: '不存在').toJson(),
              },
            },
          ),
          info,
        ),
        '找不到法宝',
      );
    });

    test('方案步骤：免费次数用完且未全达 → 已完成 · 今日次数已用尽', () {
      final ctx = daily(
        used: 5,
        info: rawInfo(p1: maple(growth: 40)),
        byType: <String, Map<String, Object?>>{
          'magic_weapon_wash': <String, Object?>{
            'config': config(eid: 'a1').toJson(),
          },
        },
      );
      expect(rule.isCompleted(ctx, info), isTrue);
      expect(rule.inlineDetail(ctx, info), '今日次数已用尽');
    });
  });
}

class _FakeMagicServer {
  _FakeMagicServer({
    required this.results,
    this.omitWeapon = false,
    this.used = 0,
  });

  /// 每次洗练回包里的 `newMagicWeapon`（按顺序取，用完后重复最后一条）。
  final List<Map<String, Object?>> results;
  final bool omitWeapon;

  /// 洗练前今日已用次数（回包要返回累计值）。
  final int used;
  final List<Object?> bodies = <Object?>[];
  int washCount = 0;

  Future<Object?> call(String route, Object? body) async {
    bodies.add(body);
    washCount++;
    return <String, Object?>{
      'code': 200,
      if (!omitWeapon && results.isNotEmpty)
        'newMagicWeapon':
            results[washCount - 1 < results.length
                ? washCount - 1
                : results.length - 1],
      'everyDaySetting': <String, Object?>{'amuletResetCnt': used + washCount},
    };
  }
}
