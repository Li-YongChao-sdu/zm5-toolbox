import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/core/logger.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/services/save_state.dart';
import 'package:zm5/tasks/growth_blessing.dart';
import 'package:zm5/tasks/service/executability_engine.dart';
import 'package:zm5/tasks/task.dart';

/// 成长祝福（`scene.questHandler.commitQuest {qId}`，qId = `GrowthHelper["1"].buffTaskId`）
/// —— 已领判定 = `info.quest[qId].status == 3`（服务端说了算，不再看 `info.gift` 时间戳）。

const Map<String, Object?> _helper = <String, Object?>{
  '1': <String, Object?>{'buffTaskId': 839001, 'growthBuffContinueTime': 180},
};

/// buff 奖励名（`Reward[12601]` 的 subType 里那一项）→ `BuffScene` 名字。
const Map<String, Object?> _buffScene = <String, Object?>{
  '102051': <String, Object?>{'id': 102051, 'name': '成长祝福灵魂加成'},
};

Object? _tables(String t) => switch (t) {
  'GrowthHelper' => _helper,
  'BuffScene' => _buffScene,
  _ => null,
};

DailyContext _ctx({
  Map<int, dynamic> questMap = const <int, dynamic>{},
  Object? Function(String)? tables,
}) => DailyContext(
  slot: SlotInfo(index: 0),
  serverTime: DateTime(2026, 10, 16, 13),
  catalog: FunctionOpenCatalog(),
  questMap: questMap,
  passedLevels: const <int, int>{},
  monthCardData: null,
  liveness: 0,
  tables: tables ?? _tables,
);

Map<int, dynamic> _quest(int status) => <int, dynamic>{
  839001: <String, Object?>{'id': 839001, 'taskClass': 83, 'status': status},
};

DailyContext _savedContext({
  DateTime? createdAt,
  required DateTime now,
  int status = 2,
  Object? Function(String)? tables,
}) => dailyContextOf(
  info: <String, Object?>{'quest': _quest(status).values.toList()},
  panel: null,
  serverTime: now,
  slotInfo: SlotInfo(index: 0, createdAt: createdAt),
  catalog: FunctionOpenCatalog(),
  hasStudent: false,
  tables: tables ?? _tables,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final engine = ExecutabilityEngine(FunctionOpenCatalog());
  final info = getDailyTaskInfo('growth_blessing')!;

  group('成长祝福 · qId 读取', () {
    test('读 GrowthHelper["1"].buffTaskId', () {
      expect(growthBlessingBuffTaskId(_helper), 839001);
    });
    test('读不到 / 非正数 → null（不猜）', () {
      expect(growthBlessingBuffTaskId(null), isNull);
      expect(growthBlessingBuffTaskId(const <String, Object?>{}), isNull);
      expect(
        growthBlessingBuffTaskId(const <String, Object?>{
          '1': <String, Object?>{'buffTaskId': -1},
        }),
        isNull,
      );
    });
  });

  group('成长祝福 · 六面', () {
    test('🟢 quest status==2 → 可执行 ·「今日可领」', () {
      final r = engine.evaluate(info, _ctx(questMap: _quest(2)));
      expect(r.executable, isTrue);
      expect(r.stateWord, '可执行');
      expect(r.suffix, '今日可领');
    });

    test('🔵 quest status==3 → 已完成 ·「今日已领」', () {
      final r = engine.evaluate(info, _ctx(questMap: _quest(3)));
      expect(r.completed, isTrue);
      expect(r.stateWord, '已完成');
      expect(r.suffix, '今日已领');
    });

    test('不猜：拿不到 GrowthHelper 行 → 不拦（可执行）', () {
      final r = engine.evaluate(
        info,
        _ctx(questMap: _quest(3), tables: (t) => null),
      );
      expect(r.executable, isTrue);
      expect(r.completed, isFalse);
    });
  });

  group('成长祝福 · 已领判定（quest 状态）', () {
    test('status==3 → 已领；status==2 → 未领；缺表 → false', () {
      expect(growthBlessingClaimed(_ctx(questMap: _quest(3)), _tables), isTrue);
      expect(
        growthBlessingClaimed(_ctx(questMap: _quest(2)), _tables),
        isFalse,
      );
      expect(
        growthBlessingClaimed(
          _ctx(questMap: _quest(3), tables: (t) => null),
          (t) => null,
        ),
        isFalse,
      );
    });
  });

  group('成长祝福 · 建档后的领取窗口', () {
    final createdAt = DateTime(2026, 4, 19, 12, 34, 56, 123);

    test('未下发槽位建档日期时使用当前整档的createTime', () {
      final ctx = dailyContextOf(
        info: {'createTime': createdAt.millisecondsSinceEpoch},
        panel: null,
        serverTime: DateTime(2026, 12, 2),
        slotInfo: SlotInfo(index: 0),
        catalog: FunctionOpenCatalog(),
        hasStudent: false,
        tables: _tables,
      );
      expect(ctx.recordCreatedAt, createdAt);
      expect(engine.evaluate(info, ctx).suffix, '活动已结束');
    });

    test('真实存档元数据流入规则，180天后的当日仍可领取', () {
      final ctx = _savedContext(
        createdAt: createdAt,
        now: DateTime(2026, 10, 16, 22),
      );
      final result = engine.evaluate(info, ctx);
      expect(result.executable, isTrue);
      expect(result.suffix, '今日可领');
    });

    test('超过180天后的日末，即使任务仍是可领也显示活动已结束', () {
      final result = engine.evaluate(
        info,
        _savedContext(createdAt: createdAt, now: DateTime(2026, 10, 17)),
      );
      expect(result.executable, isFalse);
      expect(result.stateWord, '不可执行');
      expect(result.suffix, '活动已结束');
    });

    test('过期优先于今日已领，避免过期入口仍显示蓝色', () {
      final result = engine.evaluate(
        info,
        _savedContext(
          createdAt: createdAt,
          now: DateTime(2026, 10, 17),
          status: 3,
        ),
      );
      expect(result.stateWord, '不可执行');
      expect(result.suffix, '活动已结束');
    });

    test('截止时刻本身仍可领，下一毫秒才过期（保留建档毫秒）', () {
      final at = engine.evaluate(
        info,
        _savedContext(
          createdAt: createdAt,
          now: DateTime(2026, 10, 16, 23, 59, 59, 123),
        ),
      );
      final after = engine.evaluate(
        info,
        _savedContext(
          createdAt: createdAt,
          now: DateTime(2026, 10, 16, 23, 59, 59, 124),
        ),
      );
      expect(at.executable, isTrue);
      expect(after.suffix, '活动已结束');
    });

    test('旧存档没有建档时间时不推测已过期', () {
      final result = engine.evaluate(
        info,
        _savedContext(now: DateTime(2026, 12, 2)),
      );
      expect(result.executable, isTrue);
      expect(result.suffix, '今日可领');
    });

    test('缺少或无效的持续天数不能当成零天窗口', () {
      for (final value in [null, 0, -1, 'not-a-day']) {
        final result = engine.evaluate(
          info,
          _savedContext(
            createdAt: createdAt,
            now: DateTime(2026, 12, 2),
            tables: (name) => name == 'GrowthHelper'
                ? {
                    '1': {
                      'buffTaskId': 839001,
                      'growthBuffContinueTime': value,
                    },
                  }
                : _tables(name),
          ),
        );
        expect(result.executable, isTrue, reason: '$value');
      }
    });

    test('到期运行不发领取包，防止绕过状态入口直接提交', () async {
      final calls = <String>[];
      final ctx = TaskContext(
        onRequest: (route, body) async {
          calls.add(route);
          return {'code': 200};
        },
        log: Logger()..minLevel = LogLevel.error,
        daily: _savedContext(createdAt: createdAt, now: DateTime(2026, 10, 17)),
        tables: _tables,
      );
      final result = await GrowthBlessingTask().run(ctx);
      expect(result.ok, isFalse);
      expect(result.message, contains('活动已结束'));
      expect(calls, isEmpty);
    });
  });

  group('成长祝福 · 执行', () {
    test('发一次 commitQuest {qId:839001}', () async {
      final calls = <(String, Map)>[];
      final ctx = TaskContext(
        onRequest: (route, body) async {
          calls.add((route, (body as Map).cast<String, Object?>()));
          return <String, Object?>{'code': 200};
        },
        log: Logger()..minLevel = LogLevel.error,
        tables: _tables,
        daily: _ctx(),
      );
      final res = await GrowthBlessingTask().run(ctx);
      expect(calls, hasLength(1));
      expect(calls.single.$1, kGrowthBlessingRoute);
      expect(calls.single.$2['qId'], 839001);
      expect(res.ok, isTrue, reason: res.message);
      expect(res.message, contains('已领取成长祝福'));
    });

    test('回包 give 是 buff → 日志说清 buff 名（BuffScene 解析）', () async {
      final ctx = TaskContext(
        onRequest: (route, body) async => <String, Object?>{
          'code': 200,
          'give': <Object?>[
            <String, Object?>{'type': 'buff', 'subType': '102051', 'count': 1},
          ],
        },
        log: Logger()..minLevel = LogLevel.error,
        tables: _tables,
        daily: _ctx(),
      );
      final res = await GrowthBlessingTask().run(ctx);
      expect(res.ok, isTrue, reason: res.message);
      expect(res.message, contains('成长祝福灵魂加成'));
    });

    test('拿不到 GrowthHelper → 不发包、失败（不猜）', () async {
      final calls = <(String, Map)>[];
      final ctx = TaskContext(
        onRequest: (route, body) async {
          calls.add((route, (body as Map).cast<String, Object?>()));
          return <String, Object?>{'code': 200};
        },
        log: Logger()..minLevel = LogLevel.error,
        tables: (t) => null,
        daily: _ctx(tables: (t) => null),
      );
      final res = await GrowthBlessingTask().run(ctx);
      expect(calls, isEmpty);
      expect(res.ok, isFalse);
      expect(res.message, contains('GrowthHelper'));
    });
  });
}
