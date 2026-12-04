import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/core/logger.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/domain/fairy.dart';
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/tasks/fairy_feed.dart';
import 'package:zm5/tasks/service/rules/fairy_feed.dart';
import 'package:zm5/tasks/task.dart';

/// 幻兽喂养：`feedId = 当前等级`、每日次数 = FairyFeed + VIP、到指定等级就停。
///
/// 依据：`FairyActivate.as:103-123`、`FairyFeedVo.as:34-41`、`FairyProxy.as:37-64`、
/// `FairyModule.as:107-126`。
Map<Object?, Object?> _feedRow(int level) => <Object?, Object?>{
      'id': level,
      'feedDayNum': 10,
      'feedDayNum_Activity': 20,
      'activityId': 1965,
      'consume_count': 500,
      'fairyExpAdd': 10,
      'critRate': 0.1,
    };

final Map<String, Object?> _feed = <String, Object?>{
  for (var i = 1; i <= 60; i++) '$i': _feedRow(i),
};
final Map<String, Object?> _exp = <String, Object?>{
  for (var i = 1; i <= 200; i++) '$i': <String, Object?>{'fairyExp': 20},
};
final Map<String, Object?> _vip = <String, Object?>{
  '0': <String, Object?>{'freeFairyFeedNum': 0},
  '2': <String, Object?>{'freeFairyFeedNum': 10},
};

Object? Function(String) _tables() => (t) => switch (t) {
      'FairyFeed' => _feed,
      'FairyExp' => _exp,
      'VIP' => _vip,
      _ => null,
    };

DailyContext _daily({
  int level = 1,
  int expValue = 0,
  int roleLevel = 50,
  int spirit = 1000000,
  int vipLevel = 0,
  int used = 0,
}) =>
    DailyContext(
      slot: SlotInfo(index: 0, roleLevel: roleLevel),
      serverTime: DateTime(2026, 10, 20, 12),
      catalog: FunctionOpenCatalog(),
      questMap: const <int, dynamic>{},
      passedLevels: null,
      monthCardData: null,
      liveness: 0,
      roleLevel: roleLevel,
      roleIndex: 0,
      spirit: spirit,
      vipLevel: vipLevel,
      everyDay: <String, Object?>{'feedDayNum_0': used},
      tables: _tables(),
      fairies: <OwnedFairy>[
        OwnedFairy(
          entityId: 'e1',
          id: '190010001',
          name: '金莲',
          level: level,
          exp: expValue,
          step: 1,
        ),
      ],
    );

class _FakeFeedServer {
  _FakeFeedServer();

  int level = 0;
  int used = 0;
  final List<String> routes = <String>[];
  final List<Object?> bodies = <Object?>[];

  Future<Object?> call(String route, Object? body) async {
    routes.add(route);
    bodies.add(body);
    final b = body as Map;
    level = int.parse('${b['feedId']}') + 1;
    used++;
    return <Object?, Object?>{
      'code': 200,
      'fairy': <String, Object?>{
        'entityId': 'e1',
        'id': '190010001',
        'level': level,
        'exp': 0,
        'step': 1,
      },
      'everyDaySetting': <String, Object?>{'feedDayNum_0': used},
      'addExp': 10,
      'critRate': 0,
      'consume': <Object?>[
        <String, Object?>{'type': 'coin', 'subType': 'spirit', 'count': 500},
      ],
    };
  }
}

Future<(TaskResult, _FakeFeedServer)> _run({
  _FakeFeedServer? server,
  DailyContext? ctx,
  int maxLevel = 50,
  String entityId = 'e1',
}) async {
  final s = server ?? _FakeFeedServer();
  final c = TaskContext(
    onRequest: s.call,
    log: Logger()..minLevel = LogLevel.error,
    daily: ctx ?? _daily(),
    tables: _tables(),
    params: <String, Object?>{'entityId': entityId, 'maxLevel': maxLevel},
  );
  final res = await const FairyFeedTask().run(c);
  return (res, s);
}

void main() {
  group('配置读取', () {
    test('配额 = FairyFeed + VIP；活动期取 feedDayNum_Activity', () {
      expect(
        fairyFeedQuota(
          feedTable: _feed,
          vipTable: _vip,
          level: 1,
          vipLevel: 0,
          activityActive: false,
        ),
        10,
      );
      expect(
        fairyFeedQuota(
          feedTable: _feed,
          vipTable: _vip,
          level: 1,
          vipLevel: 0,
          activityActive: true,
        ),
        20,
      );
      expect(
        fairyFeedQuota(
          feedTable: _feed,
          vipTable: _vip,
          level: 1,
          vipLevel: 2,
          activityActive: false,
        ),
        20,
      );
    });

    test('配置参数：幻兽下拉来自已拥有列表；没选幻兽时 validator 拦下', () {
      final ps = fairyFeedParams(_daily());
      expect(ps.map((p) => p.key), <String>['entityId', 'maxLevel']);
      expect(ps.first.options.single, contains('金莲'));
      expect(ps.first.validator!(<String, Object?>{}), isNotEmpty);
      expect(ps.first.validator!(<String, Object?>{'entityId': 'e1'}), isNull);
    });

    test('状态规则：今日次数用尽 → 已完成', () {
      final info = DailyTaskInfo.fromTaskInfo(
        const FairyFeedTask().info,
        rules: const <String>['fairyFeed'],
      );
      final rule = FairyFeedRule();
      expect(rule.isCompleted(_daily(used: 3), info), isFalse);
      expect(rule.isCompleted(_daily(used: 10), info), isTrue);
    });

    test('回包没带 fairy.level 时按经验表推等级', () {
      expect(
        fairyLevelWithExp(level: 1, exp: 0, addExp: 25, expTable: _exp),
        2,
      );
      expect(
        fairyLevelWithExp(level: 1, exp: 0, addExp: 60, expTable: _exp),
        4,
      );
    });
  });

  group('执行', () {
    test('喂到指定等级就停；每次 feedId 都等于当前等级', () async {
      final (res, s) = await _run(
        server: _FakeFeedServer(),
        ctx: _daily(level: 1, roleLevel: 50),
        maxLevel: 5,
      );
      expect(res.ok, isTrue, reason: res.message);
      expect(s.bodies.map((b) => (b as Map)['feedId']).toList(), <int>[
        1,
        2,
        3,
        4,
      ]);
      expect(res.message, contains('喂 4 次'));
      expect(res.message, contains('Lv.1→Lv.5'));
      expect(res.message, contains('已到指定等级 Lv.5'));
    });

    test('今日次数用尽 → 喂满 10 次后停', () async {
      final (res, s) = await _run(
        server: _FakeFeedServer(),
        ctx: _daily(level: 1, roleLevel: 200),
        maxLevel: 200,
      );
      expect(res.ok, isTrue, reason: res.message);
      expect(s.routes.length, 10);
      expect(res.message, contains('今日次数已用尽'));
    });

    test('VIP 2 级 → 今日上限 20 次', () async {
      final (res, s) = await _run(
        server: _FakeFeedServer(),
        ctx: _daily(level: 1, roleLevel: 200, vipLevel: 2),
        maxLevel: 200,
      );
      expect(res.ok, isTrue, reason: res.message);
      expect(s.routes.length, 20);
    });

    test('灵魂不足 → 停在付得起的那一次', () async {
      final (res, s) = await _run(
        server: _FakeFeedServer(),
        ctx: _daily(level: 1, roleLevel: 200, spirit: 1200),
        maxLevel: 200,
      );
      expect(res.ok, isTrue, reason: res.message);
      expect(s.routes.length, 2);
      expect(res.message, contains('灵魂不足'));
    });

    test('已到目标等级 / 未选幻兽 → 不发包', () async {
      final (res, s) = await _run(
        server: _FakeFeedServer(),
        ctx: _daily(level: 10),
        maxLevel: 5,
      );
      expect(res.ok, isTrue);
      expect(s.routes, isEmpty);
      expect(res.message, contains('已到指定等级'));

      final (res2, s2) = await _run(server: _FakeFeedServer(), entityId: '');
      expect(res2.ok, isFalse);
      expect(s2.routes, isEmpty);
      expect(res2.message, contains('未选择幻兽'));
    });
  });
}
