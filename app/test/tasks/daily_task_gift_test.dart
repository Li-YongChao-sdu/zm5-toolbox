import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/core/logger.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/tasks/daily_task_gift.dart';
import 'package:zm5/tasks/service/executability_engine.dart';
import 'package:zm5/tasks/service/online_progress.dart';
import 'package:zm5/tasks/task.dart';

/// 永久时装（`dailyTask`）—— 签到 `scene.dailyTaskHandler.dailyTaskSignIn`、
/// 在线 20 分钟 `scene.questHandler.commitQuest {qId:970002}`。

const Map<String, Object?> _common = <String, Object?>{
  '1': <String, Object?>{'dailyTaskSpecial': 10115110},
};

const Map<String, Object?> _helper = <String, Object?>{
  '10115110': <String, Object?>{
    'id': 10115110,
    'activityId': 496,
    'continueTime': 150,
  },
};

Object? _tables(String t) => switch (t) {
      'Common' => _common,
      'DailyTaskHelper' => _helper,
      // 在线任务行（`OnlineReward` 那套同源）：`targetNum` = 在线 1200 秒。
      'DailyTask' => const <String, Object?>{
          '970002': <String, Object?>{'id': 970002, 'targetNum': 1200, 'targetId': 0},
        },
      // 进度档位：每档 `rewardId = 道具;玉珠`（玉珠下标 = 1）。
      'DailyTaskReward' => const <String, Object?>{
          '10': <String, Object?>{'id': 10, 'rewardId': '10807;10801'},
          '70': <String, Object?>{'id': 70, 'rewardId': '10808;10802'},
          '150': <String, Object?>{'id': 150, 'rewardId': '10809;10803'},
          '300': <String, Object?>{'id': 300, 'rewardId': '10810;10804'},
          '450': <String, Object?>{'id': 450, 'rewardId': '10811;10805'},
          '600': <String, Object?>{'id': 600, 'rewardId': '10812;10806'},
        },
      'Reward' => const <String, Object?>{
          '10801': <String, Object?>{'type': 'coin', 'subType': 'dailyTaskMoney', 'count': 300},
          '10802': <String, Object?>{'type': 'coin', 'subType': 'dailyTaskMoney', 'count': 1200},
          '10803': <String, Object?>{'type': 'coin', 'subType': 'dailyTaskMoney', 'count': 1500},
          '10804': <String, Object?>{'type': 'coin', 'subType': 'dailyTaskMoney', 'count': 3000},
          '10805': <String, Object?>{'type': 'coin', 'subType': 'dailyTaskMoney', 'count': 3000},
          '10806': <String, Object?>{'type': 'coin', 'subType': 'dailyTaskMoney', 'count': 3000},
        },
      _ => null,
    };

/// 开始时间（毫秒）：2026-08-01 → overTime = 2026-12-29（serverTime 2026-10-15 → 未过期）。
final int _startMs = DateTime(2026, 8, 1).millisecondsSinceEpoch;
/// 开始时间（毫秒）：2026-01-01 → overTime = 2026-05-31（已过期）。
final int _oldStartMs = DateTime(2026, 1, 1).millisecondsSinceEpoch;

/// 上次签到的毫秒时间戳。
int _ts(DateTime d) => d.millisecondsSinceEpoch;
final int _signedToday = _ts(DateTime(2026, 10, 15, 8));
final int _signedLongAgo = _ts(DateTime(2026, 10, 13, 12));

DailyContext _ctx({
  Object? dailyTaskSpecial,
  Map<int, dynamic> questMap = const <int, dynamic>{},
  DateTime? serverTime,
  Map<int, QuestProgressSnapshot> progressSnaps =
      const <int, QuestProgressSnapshot>{},
}) =>
    DailyContext(
      slot: SlotInfo(index: 0),
      serverTime: serverTime ?? DateTime(2026, 10, 15, 13),
      progressSnaps: progressSnaps,
      catalog: FunctionOpenCatalog(),
      questMap: questMap,
      passedLevels: const <int, int>{},
      monthCardData: null,
      liveness: 0,
      dailyTaskSpecial: dailyTaskSpecial,
      tables: _tables,
    );

Object? _special({int? last, int? start, int exp = 0, Map? reward}) =>
    <String, Object?>{
      'lastSignInTime': last ?? 0,
      'startTime': start ?? _startMs,
      'day': 3,
      'dailyTaskExp': exp,
      'dailyTaskMoney': 0,
      'reward': reward ?? <String, Object?>{},
    };

Map<int, dynamic> _online(int status) => <int, dynamic>{
      970002: <String, Object?>{'id': 970002, 'taskClass': 97, 'status': status},
    };

Map<int, dynamic> _onlineProgress(int status, int progress) => <int, dynamic>{
      970002: <String, Object?>{
        'id': 970002,
        'taskClass': 97,
        'status': status,
        'progress': <String, Object?>{'0': progress},
      },
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final engine = ExecutabilityEngine(FunctionOpenCatalog());
  final info = getDailyTaskInfo('daily_task_gift')!;

  group('永久时装 · 六面', () {
    test('🟢 今天可签到 → 可执行 ·「今日可签到」', () {
      final r = engine.evaluate(
        info,
        _ctx(dailyTaskSpecial: _special(last: _signedLongAgo)),
      );
      expect(r.stateWord, '可执行');
      expect(r.suffix, '可签到');
    });

    test('🟢 今天已签到、在线任务 status==2 → 可执行 ·「可领在线奖励」', () {
      final r = engine.evaluate(
        info,
        _ctx(dailyTaskSpecial: _special(last: _signedToday), questMap: _online(2)),
      );
      expect(r.stateWord, '可执行');
      expect(r.suffix, '可领在线奖励');
    });

    test('🟡 今天已签到、在线任务 status==1（无进度）→ 待完成 ·「在线还差 20 分钟」', () {
      final r = engine.evaluate(
        info,
        _ctx(dailyTaskSpecial: _special(last: _signedToday), questMap: _online(1)),
      );
      expect(r.pending, isTrue);
      expect(r.stateWord, '待完成');
      // 没有快照 / 没进度 → 当作"还没攒"，给满时长（仍是确定数字，不退化成定性）。
      expect(r.suffix, '还差 20 分钟');
      expect(r.executable, isFalse);
    });

    test('🟡 能算出还差 → 待完成「在线还差 N 分钟」（1200s，进度 900 → 差 5 分）', () {
      final r = engine.evaluate(
        info,
        _ctx(
          dailyTaskSpecial: _special(last: _signedToday),
          questMap: _onlineProgress(1, 900),
          progressSnaps: <int, QuestProgressSnapshot>{
            970002: QuestProgressSnapshot(
                <String, Object?>{'0': 900}, DateTime(2026, 10, 15, 13)),
          },
          serverTime: DateTime(2026, 10, 15, 13), // 未流逝
        ),
      );
      expect(r.stateWord, '待完成');
      expect(r.suffix, '还差 5 分钟');
    });

    test('🟢 快照推进够（1000 + 240s ≥ 1200）→ status==1 变可领 ·「可领在线奖励」', () {
      final r = engine.evaluate(
        info,
        _ctx(
          dailyTaskSpecial: _special(last: _signedToday),
          questMap: _onlineProgress(1, 1000),
          progressSnaps: <int, QuestProgressSnapshot>{
            970002: QuestProgressSnapshot(
                <String, Object?>{'0': 1000}, DateTime(2026, 10, 15, 13)),
          },
          serverTime: DateTime(2026, 10, 15, 13, 4), // 流逝 240s
        ),
      );
      expect(r.stateWord, '可执行');
      expect(r.suffix, '可领在线奖励');
    });

    test('🔵 今天已签到 + 在线任务 status==3 → 已完成', () {
      final r = engine.evaluate(
        info,
        _ctx(dailyTaskSpecial: _special(last: _signedToday), questMap: _online(3)),
      );
      expect(r.completed, isTrue);
      expect(r.stateWord, '已完成');
    });

    test('🔴 没有 dailyTaskSpecial（面板未开）→ 不可执行 ·「未开启每日任务」', () {
      final r = engine.evaluate(info, _ctx());
      expect(r.stateWord, '不可执行');
      expect(r.suffix, '每日任务未开');
    });

    test('🔴 已过期（startTime + continueTime 天 < 今天）→「活动已结束」', () {
      final r = engine.evaluate(
        info,
        _ctx(dailyTaskSpecial: _special(last: _signedLongAgo, start: _oldStartMs)),
      );
      expect(r.stateWord, '不可执行');
      expect(r.suffix, '活动已结束');
    });
  });

  group('永久时装 · 执行', () {
    test('签到 + 在线领奖：先签到再 commitQuest（正确顺序）', () async {
      final calls = <(String, Map)>[];
      final ctx = TaskContext(
        onRequest: (route, body) async {
          calls.add((route, (body as Map).cast<String, Object?>()));
          // 在线奖励是发奖路由：成功必须回奖（否则算「领取未生效」）。
          if (route == kDailyTaskCommitRoute) {
            return <String, Object?>{
              'code': 200,
              'give': <Object?>[
                <String, Object?>{'type': 'item', 'subType': 50506017, 'count': 1},
              ],
            };
          }
          return <String, Object?>{'code': 200};
        },
        log: Logger()..minLevel = LogLevel.error,
        daily: _ctx(
          dailyTaskSpecial: _special(last: _signedLongAgo),
          questMap: _online(2),
        ),
      );
      final res = await DailyTaskGiftTask().run(ctx);
      expect(calls.map((c) => c.$1), <String>[
        kDailyTaskSignInRoute,
        kDailyTaskCommitRoute,
      ]);
      expect(calls.last.$2['qId'], 970002);
      expect(res.ok, isTrue, reason: res.message);
      expect(res.message, contains('签到'));
      expect(res.message, contains('领在线奖励'));
    });

    test('今天已签到 → 不签到，只领在线奖励', () async {
      final calls = <(String, Map)>[];
      final ctx = TaskContext(
        onRequest: (route, body) async {
          calls.add((route, (body as Map).cast<String, Object?>()));
          // 在线奖励是发奖路由：成功必须回奖（否则算「领取未生效」）。
          if (route == kDailyTaskCommitRoute) {
            return <String, Object?>{
              'code': 200,
              'give': <Object?>[
                <String, Object?>{'type': 'item', 'subType': 50506017, 'count': 1},
              ],
            };
          }
          return <String, Object?>{'code': 200};
        },
        log: Logger()..minLevel = LogLevel.error,
        daily: _ctx(dailyTaskSpecial: _special(last: _signedToday), questMap: _online(2)),
      );
      final res = await DailyTaskGiftTask().run(ctx);
      expect(calls.map((c) => c.$1), <String>[kDailyTaskCommitRoute]);
      expect(res.message, contains('领在线奖励'));
    });

    test('在线任务没到可领 → 只签到', () async {
      final calls = <(String, Map)>[];
      final ctx = TaskContext(
        onRequest: (route, body) async {
          calls.add((route, (body as Map).cast<String, Object?>()));
          // 在线奖励是发奖路由：成功必须回奖（否则算「领取未生效」）。
          if (route == kDailyTaskCommitRoute) {
            return <String, Object?>{
              'code': 200,
              'give': <Object?>[
                <String, Object?>{'type': 'item', 'subType': 50506017, 'count': 1},
              ],
            };
          }
          return <String, Object?>{'code': 200};
        },
        log: Logger()..minLevel = LogLevel.error,
        daily: _ctx(dailyTaskSpecial: _special(last: _signedLongAgo), questMap: _online(1)),
      );
      final res = await DailyTaskGiftTask().run(ctx);
      expect(calls.map((c) => c.$1), <String>[kDailyTaskSignInRoute]);
      expect(res.message, contains('签到'));
    });
  });

  group('永久时装 · 进度档位奖励', () {
    test('够几档领几档：选玉珠那一项（i=1），回包没 give 也算成功', () async {
      final calls = <(String, Map)>[];
      final ctx = TaskContext(
        onRequest: (route, body) async {
          calls.add((route, (body as Map).cast<String, Object?>()));
          return <String, Object?>{'code': 200};
        },
        log: Logger()..minLevel = LogLevel.error,
        tables: _tables,
        daily: _ctx(
          dailyTaskSpecial: _special(last: _signedToday, exp: 300),
          questMap: _online(3),
        ),
      );
      final res = await DailyTaskGiftTask().run(ctx);
      expect(calls.map((c) => c.$1), <String>[
        kDailyTaskRewardRoute,
        kDailyTaskRewardRoute,
        kDailyTaskRewardRoute,
        kDailyTaskRewardRoute,
      ]);
      expect(calls.map((c) => c.$2['dailyTaskExp']), <int>[10, 70, 150, 300]);
      expect(calls.map((c) => c.$2['i']), <int>[1, 1, 1, 1]);
      expect(res.ok, isTrue, reason: res.message);
      expect(res.message, contains('领取 4 档：玉珠 ×6000'));
    });

    test('已领的档位不重复领', () async {
      final calls = <(String, Map)>[];
      final ctx = TaskContext(
        onRequest: (route, body) async {
          calls.add((route, (body as Map).cast<String, Object?>()));
          return <String, Object?>{'code': 200};
        },
        log: Logger()..minLevel = LogLevel.error,
        tables: _tables,
        daily: _ctx(
          dailyTaskSpecial: _special(
            last: _signedToday,
            exp: 70,
            reward: <String, Object?>{'10': 1760000000000},
          ),
          questMap: _online(3),
        ),
      );
      final res = await DailyTaskGiftTask().run(ctx);
      expect(calls.map((c) => c.$1), <String>[kDailyTaskRewardRoute]);
      expect(calls.single.$2['dailyTaskExp'], 70);
      expect(res.message, contains('领取 1 档：玉珠 ×1200'));
    });

    test('详情：面板剩余 / 签到 / 在线 + 6 档各自状态', () {
      final r = engine.evaluate(
        info,
        _ctx(
          dailyTaskSpecial: _special(
            last: _signedToday,
            exp: 150,
            reward: <String, Object?>{'10': 1760000000000},
          ),
          questMap: _online(1),
        ),
      );
      expect(r.hasDetail, isTrue);
      final detail = r.fullDetail!;
      expect(detail.summary, contains('进度 150'));
      final panel = detail.groups.firstWhere((g) => g.title == '面板');
      expect(
        panel.rows.map((e) => e.label),
        containsAll(<String>['面板剩余', '今日签到', '在线奖励']),
      );
      final tiers = detail.groups.firstWhere((g) => g.title == '进度奖励');
      expect(tiers.rows, hasLength(6));
      expect(tiers.rows[0].value, '已领'); // 10
      expect(tiers.rows[1].value, '可领'); // 70
      expect(tiers.rows[2].value, '可领'); // 150
      expect(tiers.rows[3].value, '未达成'); // 300
      expect(tiers.rows[0].label, contains('玉珠×300'));
    });
  });
}
