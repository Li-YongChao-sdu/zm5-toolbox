import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/core/logger.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/tasks/reward_text.dart';
import 'package:zm5/tasks/service/online_progress.dart';
import 'package:zm5/tasks/task.dart';
import 'package:zm5/tasks/weekend_online.dart';

/// 周末在线奖励（`Activity 230`，档位 `OnlineReward` 960001..960006）。
///
/// 官方 `OnlineRewardMediator.onClick` → 拿 `status==2`（可领）那条
/// `scene.questHandler.commitQuest {qId}`；状态在存档 `info.quest`。
///
/// 我们**按奖励类型拆成两条任务**：`weekend_online_buff`（发 buff 的档，960001）
/// 与 `weekend_online`（其余档，960002..960006）。这里覆盖两条任务的筛选/判定/循环领。
void main() {
  // 仿真实表（V47.6 / cg1_20261012）：6 档，taskClass=96，各带 rewardId。
  final table = <String, Object?>{
    '960001': <String, Object?>{
      'id': 960001, 'taskClass': 96, 'targetId': 0, 'targetNum': 1,
      'rewardId': 12001, 'describe': '在线0分钟',
    },
    '960002': <String, Object?>{
      'id': 960002, 'taskClass': 96, 'targetId': 0, 'targetNum': 120,
      'rewardId': 12002, 'describe': '在线2分钟',
    },
    '960003': <String, Object?>{
      'id': 960003, 'taskClass': 96, 'targetId': 0, 'targetNum': 300,
      'rewardId': 12003, 'describe': '在线5分钟',
    },
    '960004': <String, Object?>{
      'id': 960004, 'taskClass': 96, 'targetId': 0, 'targetNum': 600,
      'rewardId': 12004, 'describe': '在线10分钟',
    },
    '960005': <String, Object?>{
      'id': 960005, 'taskClass': 96, 'targetId': 0, 'targetNum': 1200,
      'rewardId': 12005, 'describe': '在线20分钟',
    },
    '960006': <String, Object?>{
      'id': 960006, 'taskClass': 96, 'targetId': 0, 'targetNum': 0,
      'rewardId': 12006, 'describe': '累计领取5档',
    },
    // 干扰项：taskClass 不是 96，必须被筛掉（label 是 getter、存不住，别按它筛）。
    '888001': <String, Object?>{
      'id': 888001, 'taskClass': 2, 'targetId': 0, 'targetNum': 1, 'describe': '别的任务',
    },
  };

  // 仿 Reward 表：首档发 buff，其余发道具（用来判「哪几档是 buff 档」）。
  final rewardTable = <String, Object?>{
    '12001': <String, Object?>{
      'id': 12001, 'type': 'buff', 'subType': '101021,102021,103031',
    },
    '12002': <String, Object?>{'id': 12002, 'type': 'item', 'subType': '101009007'},
    '12003': <String, Object?>{'id': 12003, 'type': 'item', 'subType': '101009008'},
    '12004': <String, Object?>{'id': 12004, 'type': 'item', 'subType': '101009009'},
    '12005': <String, Object?>{'id': 12005, 'type': 'item', 'subType': '101009010'},
    '12006': <String, Object?>{'id': 12006, 'type': 'item', 'subType': '101001001'},
  };

  Object? Function(String) tablesOf({Object? Function(String)? base}) =>
      (t) => switch (t) {
            'OnlineReward' => table,
            'Reward' => rewardTable,
            _ => base?.call(t),
          };

  List<WeekendOnlineTier> tiers({bool buff = false}) =>
      weekendOnlineTiersOf(tablesOf(), table, buff: buff);

  Map<int, dynamic> q(Map<int, Object?> quests) => quests;

  DailyContext daily(Map<int, dynamic> questMap) => DailyContext(
        slot: SlotInfo(index: 0),
        serverTime: DateTime(2026, 10, 13), // 周一：周末规则不拦，纯测任务行为
        catalog: FunctionOpenCatalog(),
        questMap: questMap,
        passedLevels: null,
        monthCardData: null,
        liveness: 0,
      );

  Future<(TaskResult, List<Object?>)> run({
    bool buff = false,
    Map<int, dynamic> questMap = const <int, dynamic>{},
    Object? Function(String table)? tablesFn,
    bool withDaily = true,
    DailyContext? dailyCtx,
    String? Function(String id)? itemName,
    Future<Object?> Function(String route, Object? body)? onRequest,
    Logger? log,
  }) async {
    final qIds = <Object?>[];
    final ctx = TaskContext(
      onRequest: onRequest ??
          (route, body) async {
            if (route.endsWith('commitQuest')) qIds.add((body as Map)['qId']);
            // 领奖路由成功必须回奖（否则算「领取未生效」）。
            return <String, Object?>{
              'code': 200,
              'give': <Object?>[
                <String, Object?>{'type': 'item', 'subType': 1001, 'count': 1},
              ],
            };
          },
      log: log ?? (Logger()..minLevel = LogLevel.error),
      daily: withDaily ? (dailyCtx ?? daily(questMap)) : null,
      tables: tablesFn ?? tablesOf(),
      itemName: itemName,
    );
    final res = buff
        ? await const WeekendOnlineBuffTask().run(ctx)
        : await const WeekendOnlineTask().run(ctx);
    return (res, qIds);
  }

  group('拆分：buff 档 / 其余档', () {
    test('buff 档 = 发 buff 的档（reward 的 type==buff）；其余档 = 剩下的', () {
      expect(tiers(buff: true).map((t) => t.id).toList(), <int>[960001]);
      expect(tiers(buff: false).map((t) => t.id).toList(),
          <int>[960002, 960003, 960004, 960005, 960006]);
    });

    test('buff 任务只领 buff 档（960001）', () async {
      final (res, qIds) = await run(buff: true, questMap: q(<int, Object?>{
        960001: {'id': 960001, 'status': 2},
        960002: {'id': 960002, 'status': 2},
      }));
      expect(res.ok, isTrue, reason: res.message);
      expect(qIds, <int>[960001]);
    });

    test('其余档任务不领 buff 档', () async {
      final (res, qIds) = await run(questMap: q(<int, Object?>{
        960001: {'id': 960001, 'status': 2},
        960002: {'id': 960002, 'status': 2},
        960003: {'id': 960003, 'status': 2},
        960004: {'id': 960004, 'status': 1},
      }));
      expect(res.ok, isTrue, reason: res.message);
      expect(qIds, <int>[960002, 960003]);
    });
  });

  group('筛选：只对 taskClass==96 且 status==2 的档发包', () {
    test('status==3（已领）/==1（进行中）都不发', () async {
      final (_, qIds) = await run(questMap: q(<int, Object?>{
        960002: {'id': 960002, 'status': 1},
      }));
      expect(qIds, isEmpty);
    });

    test('**缺 status 字段 → 不当可领**（不猜）', () async {
      final (_, qIds) = await run(questMap: q(<int, Object?>{
        960002: {'id': 960002},
      }));
      expect(qIds, isEmpty);
    });

    test('taskClass!=96 的干扰行不进档位（按 taskClass 筛，不按 label）', () {
      expect(
        weekendOnlineTiers(table).map((t) => t.id).toList(),
        <int>[960001, 960002, 960003, 960004, 960005, 960006],
      );
    });
  });

  group('缺配置 / 缺存档 → 失败，不猜', () {
    test('缺 OnlineReward 配置表 → 失败，不发包', () async {
      final (res, qIds) = await run(tablesFn: (_) => null);
      expect(res.ok, isFalse);
      expect(qIds, isEmpty);
    });

    test('缺 OnlineReward 配置表（buff 任务）→ 失败，不发包', () async {
      final (res, qIds) = await run(buff: true, tablesFn: (_) => null);
      expect(res.ok, isFalse);
      expect(qIds, isEmpty);
    });

    test('缺存档任务列表（daily=null）→ 失败，不发包', () async {
      final (res, qIds) = await run(withDaily: false);
      expect(res.ok, isFalse);
      expect(qIds, isEmpty);
    });
  });

  group('可领判定 / 已完成 / 还差多少', () {
    const noSnaps = <int, QuestProgressSnapshot>{};
    final at = DateTime(2026, 10, 13);

    test('buff 0 分钟档：status=1 且无快照也直接可领', () {
      final buff = tiers(buff: true).single;
      expect(
        weekendOnlineTierStatus(
          buff,
          q(<int, Object?>{960001: {'id': 960001, 'status': 1}}),
          noSnaps,
          at,
        ),
        2,
      );
      expect(
        weekendOnlineNextCheckAt(
          <WeekendOnlineTier>[buff],
          q(<int, Object?>{960001: {'id': 960001, 'status': 1}}),
          noSnaps,
          at,
        ),
        at,
      );
    });

    test('可领 id = status==2（升序）', () {
      expect(
        weekendOnlineClaimableIds(tiers(), q(<int, Object?>{
          960003: {'id': 960003, 'status': 2},
          960002: {'id': 960002, 'status': 2},
          960001: {'id': 960001, 'status': 2},
        }), noSnaps, at),
        <int>[960002, 960003],
        reason: '其余档任务不含 buff 档 960001',
      );
    });

    test('一趟能拿全：4 时间档全可领 + buff 已领 + 累计未领 → true', () {
      final all = weekendOnlineTiers(table);
      final quest = q(<int, Object?>{
        960001: {'id': 960001, 'status': 3},
        960002: {'id': 960002, 'status': 2},
        960003: {'id': 960003, 'status': 2},
        960004: {'id': 960004, 'status': 2},
        960005: {'id': 960005, 'status': 2},
      });
      final ids = weekendOnlineClaimableIds(tiers(), quest, noSnaps, at,
          allTiers: all);
      expect(ids, <int>[960002, 960003, 960004, 960005]);
      expect(
          weekendOnlineAllClaimableNow(tiers(), ids, all, quest), isTrue);
    });

    test('buff 首档没领 → 不算一趟能拿全', () {
      final all = weekendOnlineTiers(table);
      final quest = q(<int, Object?>{
        960001: {'id': 960001, 'status': 2},
        960002: {'id': 960002, 'status': 2},
        960003: {'id': 960003, 'status': 2},
        960004: {'id': 960004, 'status': 2},
        960005: {'id': 960005, 'status': 2},
      });
      final ids = <int>[960002, 960003, 960004, 960005];
      expect(
          weekendOnlineAllClaimableNow(tiers(), ids, all, quest), isFalse);
    });

    test('只有部分时间档可领 → 不 +1', () {
      final all = weekendOnlineTiers(table);
      final quest = q(<int, Object?>{
        960001: {'id': 960001, 'status': 3},
        960002: {'id': 960002, 'status': 2},
        960003: {'id': 960003, 'status': 1},
      });
      expect(
        weekendOnlineAllClaimableNow(
            tiers(), <int>[960002], all, quest),
        isFalse,
      );
    });

    test('累计档已领 → 不 +1', () {
      final all = weekendOnlineTiers(table);
      final quest = q(<int, Object?>{
        960001: {'id': 960001, 'status': 3},
        960002: {'id': 960002, 'status': 2},
        960003: {'id': 960003, 'status': 2},
        960004: {'id': 960004, 'status': 2},
        960005: {'id': 960005, 'status': 2},
        960006: {'id': 960006, 'status': 3},
      });
      expect(
        weekendOnlineAllClaimableNow(
            tiers(), <int>[960002, 960003, 960004, 960005], all, quest),
        isFalse,
      );
    });

    test('已完成 = 整档里有的档都领了（旧写法「领过一档就算完成」是错的）', () {
      // 回归（2026-10-17 用户实测截图）：4 档已领 +「在线20分钟」还在进行中，
      // 旧写法误判为已完成。
      expect(weekendOnlineCompleted(tiers(), q(<int, Object?>{
        960002: {'id': 960002, 'status': 3},
        960005: {'id': 960005, 'status': 1},
      }), noSnaps, at), isFalse, reason: '还有没领完的档 → 不能算完成');
      // 领过但还有得领 → 也不算完成
      expect(weekendOnlineCompleted(tiers(), q(<int, Object?>{
        960002: {'id': 960002, 'status': 3},
        960003: {'id': 960003, 'status': 2},
      }), noSnaps, at), isFalse);
      // 整档里有的档全领了（含累计档）→ 已完成
      expect(weekendOnlineCompleted(tiers(), q(<int, Object?>{
        for (final id in <int>[960002, 960003, 960004, 960005])
          id: {'id': id, 'status': 3},
        960006: {'id': 960006, 'status': 3},
      }), noSnaps, at), isTrue);
      // 一档都没领 → 不算完成
      expect(weekendOnlineCompleted(tiers(), q(<int, Object?>{}), noSnaps, at),
          isFalse);
    });

    test('整档里没有累计档 960006 → 按可领导出，不能提前判完成', () {
      // 实测（2026-10-17 只读探针，账号 test，quest 共 700 条）：时间档全领完
      // **之前**，整档里**根本没有** 960006 这一行（全领完后再读 → 701 条，多出它）。
      final allBut6 = <int, Object?>{
        for (final id in <int>[960002, 960003, 960004, 960005])
          id: {'id': id, 'status': 3},
      };
      expect(weekendOnlineCompleted(tiers(), q(allBut6), noSnaps, at), isFalse,
          reason: '累计档缺记录时按可领导出，不能提前判完成');
      // 补上累计档 status=3 才算完成。
      expect(
        weekendOnlineCompleted(
            tiers(),
            q(<int, Object?>{...allBut6, 960006: {'id': 960006, 'status': 3}}),
            noSnaps,
            at),
        isTrue,
      );
      // 它一旦出现在整档里却没领 → 就不算完成
      expect(
        weekendOnlineCompleted(
            tiers(),
            q(<int, Object?>{...allBut6, 960006: {'id': 960006, 'status': 1}}),
            noSnaps,
            at),
        isFalse,
      );
    });

    test('还差几分钟：targetNum − progress（960003=300s，进度 120s → 差 3 分钟）', () {
      expect(
        weekendOnlineNearestGapMinutes(tiers(), q(<int, Object?>{
          960003: {
            'id': 960003, 'status': 1,
            'progress': <String, Object?>{'0': 120},
          },
        }), noSnaps, at),
        3,
      );
    });

    test('进度读不到 → 不表态（null，不猜）', () {
      expect(
        weekendOnlineNearestGapMinutes(tiers(), q(<int, Object?>{
          960002: {'id': 960002, 'status': 1},
        }), noSnaps, at),
        isNull,
      );
    });
  });

  // 官方 `OnlineTaskCmd.as:38-66`：本地倒计时推进在线进度、到点置 status=2。
  // 我们照做，但**不写回镜像** —— 数学唯一出处 = `service/online_progress.dart`。
  group('在线进度本地推导（唯一模型）', () {
    final at = DateTime(2026, 10, 13, 12);
    WeekendOnlineTier tier(int id) =>
        weekendOnlineTiers(table).firstWhere((t) => t.id == id);

    test('推导进度 = 快照 progress + 流逝秒数，封顶 targetNum', () {
      final t = tier(960004); // targetNum 600
      final snap = QuestProgressSnapshot(<String, Object?>{'0': 500}, at);
      expect(
          derivedSec(snap, t.targetId, t.targetNum,
              at.add(const Duration(seconds: 50))),
          550,
          reason: '500 + 50');
      expect(
          derivedSec(snap, t.targetId, t.targetNum,
              at.add(const Duration(minutes: 5))),
          600,
          reason: '到点封顶 targetNum，不越界');
      expect(
          derivedSec(null, t.targetId, t.targetNum,
              at.add(const Duration(minutes: 5))),
          isNull,
          reason: '没快照 → 推导不出（由调用方的原始值兜底，见下）');
    });

    test('推导状态：status==1 且本地够 → 2（可领）；2/3 原样', () {
      final t = tier(960002); // targetNum 120
      final snaps = <int, QuestProgressSnapshot>{
        960002: QuestProgressSnapshot(<String, Object?>{'0': 110}, at),
      };
      final qm = q(<int, Object?>{
        960002: {'id': 960002, 'status': 1},
      });
      expect(weekendOnlineTierStatus(t, qm, snaps, at.add(const Duration(seconds: 5))), 1);
      // 110 + 10 = 120 到门槛，但还要过 5 秒领取余量（kClaimMargin）才抬成可领。
      expect(weekendOnlineTierStatus(t, qm, snaps, at.add(const Duration(seconds: 10))), 1,
          reason: '到门槛但未过领取余量');
      expect(weekendOnlineTierStatus(t, qm, snaps, at.add(const Duration(seconds: 15))), 2,
          reason: '110 + 15 ≥ 120 + 5 → 当场可领');
      expect(
        weekendOnlineTierStatus(
            t, q(<int, Object?>{960002: {'id': 960002, 'status': 3}}), const {}, at),
        3,
        reason: '已领原样',
      );
    });

    test('推导「还差 N 分钟」：targetNum − 推导进度，向上取整', () {
      final t = tier(960005); // targetNum 1200
      final snaps = <int, QuestProgressSnapshot>{
        960005: QuestProgressSnapshot(<String, Object?>{'0': 600}, at),
      };
      final qm = q(<int, Object?>{
        960005: {'id': 960005, 'status': 1},
      });
      // 已流逝 300s → 推导 900 → 还差 300s → 5 分钟
      expect(
        weekendOnlineTierGapMinutes(t, qm, snaps, at.add(const Duration(seconds: 300))),
        5,
      );
      expect(
        weekendOnlineNearestGapMinutes(
            tiers(), qm, snaps, at.add(const Duration(seconds: 300))),
        5,
      );
    });

    test('累计档 960006（targetNum=0）没有时间差 → gap null（靠"还差 N 档"表态）', () {
      final t = tier(960006);
      expect(gapMinutes(null, t.targetId, t.targetNum, at), isNull);
      expect(
        weekendOnlineTierGapMinutes(
            t, q(<int, Object?>{960006: {'id': 960006, 'status': 1}}), const {}, at),
        isNull,
      );
    });

    test('累计档「还差 N 档」：时间档里没领完就报差几档', () {
      expect(
        weekendOnlineCumulativeRemaining(tiers(), q(<int, Object?>{
          960002: {'id': 960002, 'status': 3},
          960003: {'id': 960003, 'status': 1},
        })),
        3,
        reason: '4 个时间档里已领 1 → 还差 3 档',
      );
    });

    test('累计档「还差 N 档」：时间档全领完 → 只剩累计档算 1 档', () {
      expect(
        weekendOnlineCumulativeRemaining(tiers(), q(<int, Object?>{
          for (final id in <int>[960002, 960003, 960004, 960005])
            id: {'id': id, 'status': 3},
          960006: {'id': 960006, 'status': 1},
        })),
        1,
        reason: '时间档全领完、累计档没领 → 还差 1 档',
      );
    });
  });

  group('循环领（累计档 960006 在前几档领完后当场变可领）', () {
    test('一轮领不完 → 继续下一轮，直到没有新档（上限 = 档位数+1）', () async {
      // 模拟服务端镜像：commitQuest 后把该档置 3；4 个时间档领完 → 960006 变 2。
      final mirror = <int, dynamic>{
        960002: <String, Object?>{'id': 960002, 'status': 2},
        960003: <String, Object?>{'id': 960003, 'status': 2},
        960004: <String, Object?>{'id': 960004, 'status': 2},
        960005: <String, Object?>{'id': 960005, 'status': 2},
        960006: <String, Object?>{'id': 960006, 'status': 1},
      };
      final sent = <int>[];
      final ctx = TaskContext(
        onRequest: (route, body) async {
          final id = (body as Map)['qId'] as int;
          sent.add(id);
          (mirror[id] as Map)['status'] = 3;
          final claimed = <int>[960002, 960003, 960004, 960005]
              .where((e) => (mirror[e] as Map)['status'] == 3)
              .length;
          if (claimed >= 4) {
            (mirror[960006] as Map)['status'] = 2; // 服务端累计档当场可领
          }
          // 领奖路由成功必须回奖（否则任务判「领取未生效」而失败）。
          return <String, Object?>{
            'code': 200,
            'give': <Object?>[
              <String, Object?>{'type': 'item', 'subType': 1001, 'count': 1},
            ],
          };
        },
        log: Logger()..minLevel = LogLevel.error,
        daily: DailyContext(
          slot: SlotInfo(index: 0),
          serverTime: DateTime(2026, 10, 13),
          catalog: FunctionOpenCatalog(),
          questMap: mirror,
          // 实时镜像访问器：每轮据此取最新（第一次 + 后续 commitQuest 的镜像更新）。
          liveQuestMap: () => mirror,
          passedLevels: null,
          monthCardData: null,
          liveness: 0,
        ),
        tables: tablesOf(),
      );
      final res = await const WeekendOnlineTask().run(ctx);
      expect(res.ok, isTrue, reason: res.message);
      expect(sent, <int>[960002, 960003, 960004, 960005, 960006],
          reason: '累计档 960006 会在时间档领完后当场变可领，循环领要把它也领掉');
      expect(res.message, contains('领取 5 个'));
    });

    test('一档都没有可领 → ok，且不发包', () async {
      final (res, qIds) = await run(questMap: q(<int, Object?>{
        960002: {'id': 960002, 'status': 1},
      }));
      expect(res.ok, isTrue, reason: res.message);
      expect(qIds, isEmpty);
      expect(res.message, contains('没有可领'));
    });

    // 用户 2026-10-25：领取失败要按**回包**判，不要拿存档反推。
    // 200 却一条奖励都没回 = 领取没生效（本地倒计时抢跑几秒 / 服务端认为已领）→
    // 任务必须报失败，后台条目才会暂停标红，而不是静默地一遍遍重领。
    test('200 但回包没有奖励 → 判「领取未生效」并失败', () async {
      final sent = <Object?>[];
      final (res, _) = await run(
        questMap: q(<int, Object?>{
          960002: {'id': 960002, 'status': 2},
        }),
        onRequest: (route, body) async {
          sent.add((body as Map)['qId']);
          return <String, Object?>{'code': 200}; // 没有 give
        },
      );
      expect(sent, <Object?>[960002], reason: '照样发了领取');
      expect(res.ok, isFalse);
      expect(res.message, contains('未生效'));
    });

    test('部分回奖 → 算成功，但日志里标出「N 个回奖」', () async {
      final (res, _) = await run(
        questMap: q(<int, Object?>{
          960002: {'id': 960002, 'status': 2},
          960003: {'id': 960003, 'status': 2},
        }),
        onRequest: (route, body) async {
          final id = (body as Map)['qId'];
          if (id != 960002) return <String, Object?>{'code': 200};
          return <String, Object?>{
            'code': 200,
            'give': <Object?>[
              <String, Object?>{'type': 'item', 'subType': 1001, 'count': 1},
            ],
          };
        },
      );
      expect(res.ok, isTrue, reason: res.message);
      expect(res.message, contains('2 个在线奖励档位'));
      expect(res.message, contains('1 个回奖'));
    });
  });

  group('日志提示：其余档拿不到、buff 档还没领', () {
    test('buff 档（960001）没领 → 日志里提示先跑 buff 档', () async {
      final log = Logger()..minLevel = LogLevel.debug;
      final (res, qIds) = await run(
        log: log,
        questMap: q(<int, Object?>{
          960002: {'id': 960002, 'status': 1},
          960001: {'id': 960001, 'status': 1},
        }),
      );
      expect(res.ok, isTrue, reason: res.message);
      expect(qIds, isEmpty);
      final warned = log
          .recent()
          .where((r) => r.level == LogLevel.warn)
          .map((r) => r.message)
          .join('\n');
      expect(warned, contains('buff'),
          reason: '不做专门编排，只靠日志提示「先领 buff 档」');
    });

    test('buff 档已领 → 不再提示', () async {
      final log = Logger()..minLevel = LogLevel.debug;
      final (res, _) = await run(
        log: log,
        questMap: q(<int, Object?>{
          960002: {'id': 960002, 'status': 1},
          960001: {'id': 960001, 'status': 3},
        }),
      );
      expect(res.ok, isTrue, reason: res.message);
      expect(log.recent().where((r) => r.level == LogLevel.warn), isEmpty);
    });
  });

  group('日志：领到的道具名解析（buff 不许打裸 id）', () {
    test('give 末项 type==buff → 查 BuffScene 表 name 落进日志', () async {
      const buffs = <String, Object?>{
        '101021': <String, Object?>{'name': '时光能量buff'},
      };
      String? itemName(String id) =>
          rewardItemName(id, tables: (t) => t == 'BuffScene' ? buffs : null);
      final (res, _) = await run(
        buff: true,
        questMap: q(<int, Object?>{960001: {'id': 960001, 'status': 2}}),
        itemName: itemName,
        onRequest: (route, body) async => <String, Object?>{
          'code': 200,
          'give': <Object?>[
            <String, Object?>{'type': 'buff', 'subType': '101021', 'count': 1},
          ],
        },
      );
      expect(res.message, contains('时光能量buff×1'));
      expect(res.message.contains('101021'), isFalse,
          reason: '用户第 6 项：日志不许再打内部 id');
    });
  });
}
