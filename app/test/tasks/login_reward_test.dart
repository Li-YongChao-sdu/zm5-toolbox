import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/core/logger.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/domain/function_open.dart';
import 'package:zm5/tasks/login_reward.dart';
import 'package:zm5/tasks/service/rules/login_reward.dart';
import 'package:zm5/tasks/task.dart';

/// 「登录有礼」= **当期限时登录活动**（`landingReward15`）：配置/存档读取 + 六面 + 详情 + 执行。
///
/// 假配置取自**真服 `LandingReward15(Helper).json` 的形状**：Helper `{activityId, day}`；
/// 礼包行 `{id, day, levelType(1 免费/2 高级), subType(9 位道具 id), count}`。
void main() {
  Object? Function(String) tables({bool withTables = true}) => (t) {
        if (!withTables) return null;
        return switch (t) {
          'LandingReward15Helper' => <String, Object?>{
              '1': <String, Object?>{'activityId': 2042, 'day': 2, 'name': '15天签到奖励'},
            },
          'LandingReward15' => <String, Object?>{
              '1': <String, Object?>{
                'id': 1, 'day': 1, 'levelType': 1, 'subType': '101001001', 'count': 3,
              },
              '2': <String, Object?>{
                'id': 2, 'day': 2, 'levelType': 1, 'subType': '101018001', 'count': 5,
              },
              '3': <String, Object?>{
                'id': 3, 'day': 1, 'levelType': 2, 'subType': '101005001', 'count': 1,
              },
              '4': <String, Object?>{
                'id': 4, 'day': 2, 'levelType': 2, 'subType': '101005001', 'count': 2,
              },
            },
          _ => null,
        };
      };

  String? itemName(String id) => switch (id) {
        '101001001' => '还魂丹·小',
        '101018001' => '补天石',
        '101005001' => '回元露',
        _ => null,
      };

  ActivityEntry activity({bool open = true}) => ActivityEntry(
        id: 2042,
        name: '登录15天领好礼',
        shelfTime: open ? '2026/9/22-23:59:59' : '2026/9/1-23:59:59',
        underTime: open ? '2026/10/31-23:59:59' : '2026/9/30-23:59:59',
        weekDay: '0;1;2;3;4;5;6',
        posName: '0;0;landingReward15',
      );

  DailyContext ctx({
    Object? summerLogin,
    bool withTables = true,
    bool open = true,
    bool withActivity = true,
  }) =>
      DailyContext(
        slot: SlotInfo(index: 0, roleLevel: 100),
        serverTime: DateTime(2026, 10, 18, 9),
        catalog: _Catalog(activity: withActivity ? activity(open: open) : null),
        questMap: const {},
        passedLevels: const {},
        monthCardData: null,
        liveness: 0,
        summerLogin: summerLogin,
        tables: tables(withTables: withTables),
        itemName: itemName,
      );

  final info = DailyTaskInfo.fromTaskInfo(
    const LoginRewardTask().info,
    rules: const <String>['loginReward'],
  );

  group('配置 / 存档读取', () {
    test('活动 id / 天数从 LandingReward15Helper 读（不硬编码）', () {
      expect(loginRewardActivityId(tables()), 2042);
      expect(loginRewardDayMax(tables()), 2);
      expect(loginRewardActivityId(null), isNull);
      expect(loginRewardDayMax(null), isNull);
    });

    test('礼包行按 id 升序', () {
      expect(loginRewardRows(tables()('LandingReward15')).map((r) => r['id']),
          <Object?>[1, 2, 3, 4]);
      expect(loginRewardRows(null), isEmpty);
    });

    test('物品文案：查不到道具名 → null（不吐裸 id）', () {
      final rows = loginRewardRows(tables()('LandingReward15'));
      expect(loginRewardGiftText(rows[0], itemName), '还魂丹·小×3');
      expect(loginRewardGiftText(rows[1], itemName), '补天石×5');
      expect(loginRewardGiftText(rows[2], (id) => null), isNull);
    });

    test('存档 days / zhizun / claimed 解析（totalReward 键 = 已领天号）', () {
      final d = loginRewardData(<String, Object?>{
        '2042': <String, Object?>{
          'days': 2, 'zhizun': 1, 'totalReward': <String, Object?>{'1': 1, '2': 0},
        },
      }, 2042)!;
      expect(d.days, 2);
      expect(d.zhizun, isTrue);
      expect(d.claimed, <int>{1}, reason: '0 的值不算已领');
      expect(loginRewardData(null, 2042), isNull);
      expect(loginRewardData(<String, Object?>{}, 2042), isNull);
    });

    test('可领天号：levelType==1 且 day<=days 且未领', () {
      final rows = loginRewardRows(tables()('LandingReward15'));
      expect(loginRewardClaimableDays(rows, 1, const <int>{}), <int>[1]);
      expect(loginRewardClaimableDays(rows, 1, const <int>{1}), isEmpty);
      expect(loginRewardClaimableDays(rows, 2, const <int>{1}), <int>[2]);
      expect(loginRewardClaimableDays(rows, 0, const <int>{}), isEmpty);
    });
  });

  group('六面', () {
    test('活动关着 → 不可执行 ·「活动未开放」', () {
      final rule = LoginRewardRule();
      final r = ctx(open: false);
      expect(rule.check(r, info), '活动未开放');
    });

    test('活动开着 / 无活动配置 → 不拦', () {
      final rule = LoginRewardRule();
      expect(rule.check(ctx(), info), isNull);
      expect(rule.check(ctx(withActivity: false), info), isNull);
    });

    test('今天还有没领的 → 不是已完成 ·「可领 N 天」', () {
      final rule = LoginRewardRule();
      final r = ctx(summerLogin: <String, Object?>{
        '2042': <String, Object?>{'days': 2},
      });
      expect(rule.isCompleted(r, info), isFalse);
      expect(rule.inlineDetail(r, info), '可领 2 天');
    });

    test('今天已领完 → 已完成（无后缀）', () {
      final rule = LoginRewardRule();
      final r = ctx(summerLogin: <String, Object?>{
        '2042': <String, Object?>{'days': 2, 'totalReward': <String, Object?>{'1': 1, '2': 1}},
      });
      expect(rule.isCompleted(r, info), isTrue);
      expect(rule.inlineDetail(r, info), isNull);
    });

    test('一天都没登录（days=0）→ 不算已完成', () {
      final rule = LoginRewardRule();
      expect(rule.isCompleted(ctx(summerLogin: <String, Object?>{'2042': <String, Object?>{'days': 0}}), info),
          isFalse);
      expect(rule.isCompleted(ctx(), info), isFalse);
    });

    test('卡片标题 = 当期活动名', () {
      final rule = LoginRewardRule();
      expect(rule.displayTitle(ctx(), info), '登录15天领好礼');
      expect(rule.displayTitle(ctx(withActivity: false), info), isNull);
    });
  });

  group('详情（仿盛典：summary + 分组逐行 + 状态上色）', () {
    test('免费 + 高级两组，逐天状态：可领 / 未解锁；高级没激活标「需激活」', () {
      final rule = LoginRewardRule();
      final c = ctx(summerLogin: <String, Object?>{'2042': <String, Object?>{'days': 1}});
      expect(rule.hasDetail(c, info), rule.fullDetail(c, info) != null,
          reason: '有礼包行 → 声明详情');
      final d = rule.fullDetail(c, info)!;
      final groups = {for (final g in d.groups) g.title: g.rows};
      final daily = groups['每日奖励']!;
      expect(daily.length, 2);
      expect(daily[0].label, '第 1 天 · 还魂丹·小×3');
      expect(daily[0].value, '可领');
      expect(daily[0].tone, DetailTone.claimable);
      expect(daily[1].label, '第 2 天 · 补天石×5');
      expect(daily[1].value, '未解锁');
      expect(daily[1].tone, DetailTone.plain);

      final vip = groups['高级奖励']!;
      expect(vip[0].value, '需激活');
      expect(vip[0].tone, DetailTone.plain);

      expect(d.summary, contains('登录15天领好礼'));
      expect(d.summary, contains('已领 0/2 天'));
    });

    test('已领的天 →「已领」（done）', () {
      final rule = LoginRewardRule();
      final d = rule.fullDetail(
        ctx(summerLogin: <String, Object?>{
          '2042': <String, Object?>{
            'days': 1, 'totalReward': <String, Object?>{'1': 1},
          },
        }),
        info,
      )!;
      final daily = d.groups.firstWhere((g) => g.title == '每日奖励').rows;
      expect(daily[0].value, '已领');
      expect(daily[0].tone, DetailTone.done);
      expect(d.summary, contains('已领 1/2 天'));
    });

    test('配置读不到 → 不给详情（不猜）', () {
      final rule = LoginRewardRule();
      final c = ctx(withTables: false);
      expect(rule.fullDetail(c, info), isNull);
      expect(rule.hasDetail(c, info), rule.fullDetail(c, info) != null,
          reason: '缺配置 → 两边都判「没有详情」');
    });
  });

  group('执行（run）', () {
    test('发一次 getSummerLoginRewards（空 body）→ ok', () async {
      final calls = <(String, Object?)>[];
      final res = await const LoginRewardTask().run(TaskContext(
        onRequest: (route, body) async {
          calls.add((route, body));
          return <String, Object?>{
            'code': 200,
            'give': <Object?>[
              {'type': 'item', 'subType': '101001001', 'count': 3},
            ],
          };
        },
        log: Logger()..minLevel = LogLevel.error,
      ));
      expect(calls.single.$1, 'scene.activityHandler.getSummerLoginRewards');
      expect(calls.single.$2, isEmpty);
      expect(res.ok, isTrue);
    });

    test('被拒 → 失败并带上原因', () async {
      final res = await const LoginRewardTask().run(TaskContext(
        onRequest: (route, body) async =>
            <String, Object?>{'code': 500, 'error': '活动未开放'},
        log: Logger()..minLevel = LogLevel.error,
      ));
      expect(res.ok, isFalse);
      expect(res.message, contains('活动未开放'));
    });
  });
}

class _Catalog implements FunctionOpenCatalogBase {
  _Catalog({this.activity});
  final ActivityEntry? activity;

  @override
  Future<void> load() async {}

  @override
  ActivityEntry? getActivity(int id) => activity?.id == id ? activity : null;

  @override
  UnlockResult checkUnlocked({
    required String? functionOpenName,
    required int? activityId,
    required int roleLevel,
    required Map<String, dynamic>? monthCardData,
    required DateTime serverTime,
    required Map<int, dynamic>? questMap,
    required Map<int, int>? passedLevels,
    required bool inUnion,
  }) =>
      UnlockResult.unlocked();
}
