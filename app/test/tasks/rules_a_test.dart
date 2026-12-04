import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/tasks/service/executability_engine.dart';
import 'package:zm5/tasks/service/online_progress.dart';
import 'package:zm5/tasks/service/rules/activity.dart';
import 'package:zm5/tasks/task.dart';

/// 周末在线 / 福禄寿任务的可执行性六面（`rules/activity.dart`）。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final engine = ExecutabilityEngine(FunctionOpenCatalog());

  final onlineTable = <String, Object?>{
    '960001': <String, Object?>{'id': 960001, 'taskClass': 96, 'targetId': 0, 'targetNum': 1, 'describe': '在线0分钟'},
    '960002': <String, Object?>{'id': 960002, 'taskClass': 96, 'targetId': 0, 'targetNum': 120, 'describe': '在线2分钟'},
    '960003': <String, Object?>{'id': 960003, 'taskClass': 96, 'targetId': 0, 'targetNum': 300, 'describe': '在线5分钟'},
    '960004': <String, Object?>{'id': 960004, 'taskClass': 96, 'targetId': 0, 'targetNum': 600, 'describe': '在线10分钟'},
    '960005': <String, Object?>{'id': 960005, 'taskClass': 96, 'targetId': 0, 'targetNum': 1200, 'describe': '在线20分钟'},
    '960006': <String, Object?>{'id': 960006, 'taskClass': 96, 'targetId': 0, 'targetNum': 0, 'describe': '累计领取5档'},
  };

  final common = <String, Object?>{
    '1': <String, Object?>{'fulushou': '200101;200201;200301'},
  };
  final dungeon = <String, Object?>{
    '200101': <String, Object?>{
      'id': 200101, 'dailyCountMax': 1, 'vipCountMax': '0;0;0;1;1;1;1;1;1',
    },
    '200201': <String, Object?>{
      'id': 200201, 'dailyCountMax': 1, 'vipCountMax': '0;0;0;1;1;1;1;1;1',
    },
    '200301': <String, Object?>{
      'id': 200301, 'dailyCountMax': 1, 'vipCountMax': '0;0;0;1;1;1;1;1;1',
    },
  };

  DailyContext ctx({
    Object? Function(String)? tables,
    Map<int, dynamic> questMap = const <int, dynamic>{},
    Map<int, int>? dungeonDaily = const <int, int>{},
    int vipLevel = 0,
    DateTime? serverTime,
    Map<int, QuestProgressSnapshot> progressSnaps =
        const <int, QuestProgressSnapshot>{},
  }) =>
      DailyContext(
        slot: SlotInfo(index: 0),
        serverTime: serverTime ?? DateTime(2026, 10, 13),
        progressSnaps: progressSnaps,
        catalog: FunctionOpenCatalog(),
        questMap: questMap,
        passedLevels: const <int, int>{},
        monthCardData: null,
        liveness: 0,
        vipLevel: vipLevel,
        dungeonDaily: dungeonDaily,
        tables: tables,
      );

  group('周末在线奖励 weekendOnline（六面 + 详情）', () {
    Object? onlineTables(String t) => t == 'OnlineReward' ? onlineTable : null;

    test('🟢 有可领档 → 可执行，后缀「可领 N 档」', () {
      final r = engine.evaluate(
        getDailyTaskInfo('weekend_online')!,
        ctx(tables: onlineTables, questMap: <int, dynamic>{
          960001: <String, Object?>{'id': 960001, 'status': 3},
          960002: <String, Object?>{'id': 960002, 'status': 2},
        }),
      );
      expect(r.executable, isTrue, reason: r.reasons.join('；'));
      expect(r.completed, isFalse);
      expect(r.suffix, '可领 1 档');
    });

    test('🔵 整档里有的档全领了 → 已完成（后缀「今日已领」）', () {
      final r = engine.evaluate(
        getDailyTaskInfo('weekend_online')!,
        ctx(tables: onlineTables, questMap: <int, dynamic>{
          for (final id in <int>[960001, 960002, 960003, 960004, 960005])
            id: <String, Object?>{'id': id, 'status': 3},
          960006: <String, Object?>{'id': 960006, 'status': 3},
        }),
      );
      expect(r.completed, isTrue);
      expect(r.reasons, isEmpty);
      expect(r.suffix, '今日已领');
    });

    test('🟡 领了一部分、剩下的还在进行中 → 待完成（**不得**误判已完成）', () {
      // 回归（2026-10-17 用户实测截图）：已领 4 档、「在线20分钟」还差 10 分钟，
      // 旧写法（"领过一档就算完成"）显示成「已完成 · 今日已领」。
      final r = engine.evaluate(
        getDailyTaskInfo('weekend_online')!,
        ctx(tables: onlineTables, questMap: <int, dynamic>{
          960001: <String, Object?>{'id': 960001, 'status': 3},
          960002: <String, Object?>{'id': 960002, 'status': 3},
          960003: <String, Object?>{'id': 960003, 'status': 3},
          960004: <String, Object?>{'id': 960004, 'status': 3},
          960005: <String, Object?>{
            'id': 960005, 'status': 1, 'progress': <String, Object?>{'0': 600},
          },
        }),
      );
      expect(r.completed, isFalse, reason: '还有没领完的档');
      expect(r.pending, isTrue);
      expect(r.stateWord, '待完成');
      expect(r.suffix, '还差 10 分钟', reason: '1200 − 600 = 600s');
    });

    test('� 一档都没到 → 待完成（黄）「在线时长不足，还差 N 分钟」', () {
      final r = engine.evaluate(
        getDailyTaskInfo('weekend_online')!,
        ctx(tables: onlineTables, questMap: <int, dynamic>{
          960002: <String, Object?>{
            'id': 960002, 'status': 1,
            'progress': <String, Object?>{'0': 60},
          },
        }),
      );
      expect(r.pending, isTrue, reason: '第 4 态：挂满时长就能领，不是「做不了」');
      expect(r.stateWord, '待完成');
      expect(r.executable, isFalse);
      expect(r.completed, isFalse);
      expect(r.reasons, isEmpty);
      expect(r.suffix, contains('还差 1 分钟'));
    });

    test('锚点 + 流逝：本地推导够了 → status==1 的档变可领（可执行）', () {
      final r = engine.evaluate(
        getDailyTaskInfo('weekend_online')!,
        ctx(
          tables: onlineTables,
          questMap: <int, dynamic>{
            960002: <String, Object?>{
              'id': 960002, 'status': 1, 'progress': <String, Object?>{'0': 60},
            },
          },
          progressSnaps: <int, QuestProgressSnapshot>{
            960002: QuestProgressSnapshot(
                <String, Object?>{'0': 60}, DateTime(2026, 10, 13, 12)),
          },
          // 流逝 70s：60 + 70 = 130 ≥ 120 + 5（领取余量 kClaimMargin）→ 才抬成可领。
          serverTime: DateTime(2026, 10, 13, 12, 1, 10),
        ),
      );
      // 刚好 120 的那几秒还不算（本地推导比服务端早几秒会抢空包），要过 5 秒余量。
      expect(r.executable, isTrue, reason: r.reasons.join('；'));
      expect(r.suffix, '可领 1 档');
    });

    test('锚点 + 流逝不足 → 仍待完成「还差 N 分钟」', () {
      final r = engine.evaluate(
        getDailyTaskInfo('weekend_online')!,
        ctx(
          tables: onlineTables,
          questMap: <int, dynamic>{
            960002: <String, Object?>{
              'id': 960002, 'status': 1, 'progress': <String, Object?>{'0': 60},
            },
          },
          progressSnaps: <int, QuestProgressSnapshot>{
            960002: QuestProgressSnapshot(
                <String, Object?>{'0': 60}, DateTime(2026, 10, 13, 12)),
          },
          serverTime: DateTime(2026, 10, 13, 12, 0, 30), // 流逝 30s → 90 < 120
        ),
      );
      expect(r.stateWord, '待完成');
      expect(r.suffix, contains('还差 1 分钟'));
    });

    test('详情：6 档逐行（已领 / 可领 / 还差 N 分钟）', () {
      final c = ctx(tables: onlineTables, questMap: <int, dynamic>{
        960001: <String, Object?>{'id': 960001, 'status': 3},
        960002: <String, Object?>{'id': 960002, 'status': 2},
        960003: <String, Object?>{
          'id': 960003, 'status': 1,
          'progress': <String, Object?>{'0': 120},
        },
      });
      final task = getDailyTaskInfo('weekend_online')!;
      final rule = WeekendOnlineRule();
      expect(rule.hasDetail(c, task), rule.fullDetail(c, task) != null,
          reason: '有档位 → 声明详情');
      final r = engine.evaluate(task, c);
      final detail = r.fullDetail;
      expect(detail, isNotNull);
      expect(detail!.summary, '已领 1/6 档');
      final rows = detail.groups.single.rows;
      expect(rows, hasLength(6));
      expect(rows[0].value, '已领');
      expect(rows[0].tone, DetailTone.done);
      expect(rows[1].value, '可领');
      expect(rows[1].tone, DetailTone.claimable);
      expect(rows[2].label, '在线5分钟');
      expect(rows[2].value, '还差 3 分钟');
      expect(rows[2].tone, DetailTone.gap);
    });

    test('详情：每档补该档奖励内容（OnlineReward[id].rewardId → Reward）', () {
      Object? withReward(String t) => switch (t) {
            'OnlineReward' => <String, Object?>{
                '960002': <String, Object?>{
                  'id': 960002,
                  'taskClass': 96,
                  'targetId': 0,
                  'targetNum': 120,
                  'describe': '在线2分钟',
                  'rewardId': 12002,
                },
              },
            'Reward' => <String, Object?>{
                '12002': <String, Object?>{
                  'type': 'item',
                  'subType': '101009007',
                  'count': '1',
                },
              },
            'Prop' => <String, Object?>{
                '101009007': <String, Object?>{'name': '极品回血膏'},
              },
            _ => null,
          };
      final r = engine.evaluate(
        getDailyTaskInfo('weekend_online')!,
        ctx(tables: withReward, questMap: <int, dynamic>{
          960002: <String, Object?>{'id': 960002, 'status': 2},
        }),
      );
      final row = r.fullDetail!.groups.single.rows.single;
      expect(row.label, '在线2分钟 · 极品回血膏×1');
      expect(row.value, '可领');
      expect(row.tone, DetailTone.claimable);
    });

    test('buff 任务没有进度详情（登录即领）', () {
      final c = ctx(tables: onlineTables, questMap: <int, dynamic>{
        960001: <String, Object?>{'id': 960001, 'status': 2},
      });
      final task = getDailyTaskInfo('weekend_online_buff')!;
      expect(WeekendOnlineRule().hasDetail(c, task), isFalse,
          reason: 'buff 档不做详情');
      final r = engine.evaluate(task, c);
      expect(r.fullDetail, isNull);
    });

    test('配置表缺 → 不拦、不编（规则返回 null）', () {
      final c = ctx(tables: (t) => null);
      final task = getDailyTaskInfo('weekend_online')!;
      expect(WeekendOnlineRule().hasDetail(c, task), isFalse,
          reason: '缺 OnlineReward → 两边都判「没有详情」');
      final r = engine.evaluate(task, c);
      expect(r.executable, isTrue);
      expect(r.completed, isFalse);
    });
  });

  group('福禄寿（分关）fuLuShouFree（六面）', () {
    Object? flsTables(String t) => switch (t) {
          'Common' => common,
          'Dungeon' => dungeon,
          'VIP' => <String, Object?>{
              '0': <String, Object?>{'flsSweep': 0},
              '3': <String, Object?>{'flsSweep': 1},
            },
          _ => null,
        };

    test('🟢 还有剩余 → 可执行，后缀「剩余免费 N/M 次」（福星 VIP0 共 1 次）', () {
      final r = engine.evaluate(
        getDailyTaskInfo('fu_lu_shou_fu')!,
        ctx(tables: flsTables),
      );
      expect(r.executable, isTrue, reason: r.reasons.join('；'));
      expect(r.completed, isFalse);
      expect(r.suffix, '剩余 1/1 次');
    });

    test('VIP3 → 单关上限 2 次', () {
      final r = engine.evaluate(
        getDailyTaskInfo('fu_lu_shou_fu')!,
        ctx(tables: flsTables, vipLevel: 3),
      );
      expect(r.suffix, '剩余 2/2 次');
    });

    test('🔵 免费次数用完 → 已完成（后缀「今日次数已用尽」）', () {
      final r = engine.evaluate(
        getDailyTaskInfo('fu_lu_shou_fu')!,
        ctx(tables: flsTables, dungeonDaily: <int, int>{
          200101: 1,
        }),
      );
      expect(r.completed, isTrue);
      expect(r.reasons, isEmpty);
      expect(r.suffix, '今日次数已用尽');
    });

    test('🔴 一次没跑却已无次数（上限=0）→ 不可执行「今日次数已用尽」', () {
      final zero = <String, Object?>{
        '200101': <String, Object?>{'id': 200101, 'dailyCountMax': 0, 'vipCountMax': '0;0;0'},
      };
      final r = engine.evaluate(
        getDailyTaskInfo('fu_lu_shou_fu')!,
        ctx(
          tables: (t) => switch (t) {
            'Common' => <String, Object?>{
                '1': <String, Object?>{'fulushou': '200101'},
              },
            'Dungeon' => zero,
            _ => null,
          },
        ),
      );
      expect(r.executable, isFalse);
      expect(r.completed, isFalse);
      expect(r.reasons.single, contains('今日次数已用尽'));
    });

    test('配置表缺 → 不拦、不编', () {
      final r = engine.evaluate(
        getDailyTaskInfo('fu_lu_shou_fu')!,
        ctx(tables: (t) => null),
      );
      expect(r.executable, isTrue);
      expect(r.completed, isFalse);
    });
  });
}
