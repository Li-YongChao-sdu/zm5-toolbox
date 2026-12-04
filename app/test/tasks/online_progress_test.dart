import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/tasks/service/online_progress.dart';
import 'package:zm5/tasks/weekend_online.dart';

/// 「累计在线时长」**唯一进度模型**（`tasks/service/online_progress.dart`）。
///
/// 钉死语义：快照底数 + 本地流逝 → 秒数 / 状态 / 还差分钟；**永远给得出数字**
/// （不退化成"在线时长不足"这类定性兜底）。
void main() {
  final at = DateTime(2026, 10, 17, 12);

  group('isTimeAccumulating（taskType=27 且 targetNum>0）', () {
    test('累计在线型识别', () {
      expect(isTimeAccumulating(27, 120), isTrue);
      expect(isTimeAccumulating(27, 0), isFalse, reason: '累计档没有时间差');
      expect(isTimeAccumulating(8, 1), isFalse, reason: '别的类型不是"在线时长"');
    });
  });

  group('derivedSec：快照 + 流逝，封顶 targetNum', () {
    final snap = QuestProgressSnapshot(<String, Object?>{'0': 500}, at);

    test('正常推进 + 封顶 + 兼容数字/字符串键', () {
      expect(derivedSec(snap, 0, 600, at.add(const Duration(seconds: 50))), 550);
      expect(derivedSec(snap, 0, 600, at.add(const Duration(minutes: 5))), 600,
          reason: '到点封顶，不越界');
      // 键是数字 0 也读得到（兼容 int / 字符串两种键）。
      expect(
        derivedSec(QuestProgressSnapshot(<Object?, Object?>{0: 100}, at), 0, 600,
            at.add(const Duration(seconds: 50))),
        150,
      );
    });

    test('没快照 / targetNum<=0 → null（不猜）', () {
      expect(derivedSec(null, 0, 600, at), isNull);
      expect(derivedSec(snap, 0, 0, at.add(const Duration(seconds: 50))), isNull);
    });

    test('快照在但缺该 targetId → 按 0 起算（锚点在，倒计时能走）', () {
      expect(derivedSec(snap, 9, 600, at), 0);
    });

    test('流逝为负（时钟回拨）→ 退回快照值', () {
      expect(derivedSec(snap, 0, 600, at.subtract(const Duration(minutes: 5))), 500);
    });
  });

  group('derivedStatus：服务端 status 优先，够才抬 2', () {
    final snap = QuestProgressSnapshot(<String, Object?>{'0': 110}, at);

    test('==1 且本地够（还要过 5 秒领取余量）才抬 2', () {
      expect(derivedStatus(1, snap, 0, 120, at.add(const Duration(seconds: 5))), 1);
      // 110 + 10 = 120 刚好到门槛，但本地推导与服务端有秒级漂移，
      // 早这 5 秒去领会被服务端拒（kClaimMargin）。
      expect(derivedStatus(1, snap, 0, 120, at.add(const Duration(seconds: 10))), 1,
          reason: '到门槛但未过领取余量');
      expect(derivedStatus(1, snap, 0, 120, at.add(const Duration(seconds: 15))), 2,
          reason: '110 + 15 ≥ 120 + 5（kClaimMargin）');
    });

    test('2 / 3 原样；没快照 → 原样', () {
      expect(derivedStatus(2, snap, 0, 120, at.add(const Duration(hours: 1))), 2);
      expect(derivedStatus(3, snap, 0, 120, at), 3);
      expect(derivedStatus(1, null, 0, 120, at.add(const Duration(hours: 1))), 1);
    });
  });

  group('claimDueAt：到点 + 领取余量就是「下次时刻」', () {
    test('永远给未来的时刻；算不出 → null', () {
      final snap = QuestProgressSnapshot(<String, Object?>{'0': 110}, at);
      // 110 → 120 还差 10 秒，再 +5 秒余量。
      expect(claimDueAt(snap, 0, 120), at.add(const Duration(seconds: 15)));
      expect(claimDueAt(snap, 0, 0), isNull, reason: '累计档没有时间差');
      expect(claimDueAt(null, 0, 120), isNull, reason: '没快照不猜');
    });
  });

  group('gapMinutes：永远给得出数字', () {
    test('targetNum − 推导进度，向上取整', () {
      final snap = QuestProgressSnapshot(<String, Object?>{'0': 900}, at);
      expect(gapMinutes(snap, 0, 1200, at), 5, reason: '还差 300s → 5 分钟');
      expect(
        gapMinutes(snap, 0, 1200, at.add(const Duration(seconds: 60))),
        4,
        reason: '推移 60s → 还差 240s → 4 分钟',
      );
    });

    test('刚过门槛（等余量）→ 1；targetNum<=0（累计档）/ 没快照 → null', () {
      final snap = QuestProgressSnapshot(<String, Object?>{'0': 1200}, at);
      // 已到门槛但还在 5 秒领取余量内 → 按「1 分钟内」说，不显示「还差 0 分钟」。
      expect(gapMinutes(snap, 0, 1200, at), 1);
      expect(gapMinutes(snap, 0, 0, at), isNull);
      expect(gapMinutes(null, 0, 1200, at), isNull);
    });
  });

  // bug#10：周末在线第 5 档是「累计领取 5 档」（`OnlineReward 960006`，targetNum=0）。
  // 旧实现 targetNum<=0 一律算不出 → 只能等服务器下发；「可领 N 档」只数 status==2
  // → 能领 4 档时永远少这一档。现按官方规则本地推导：5 个时间档（含 buff 档）都领了、
  // 且累计档自己没领 → 累计档当场可领。
  group('周末在线累计档本地推导（bug#10）', () {
    final at = DateTime(2026, 10, 18, 12);
    final table = <String, Object?>{
      for (final r in <(int, int)>[
        (960001, 1),
        (960002, 120),
        (960003, 300),
        (960004, 600),
        (960005, 1200),
        (960006, 0),
      ])
        '${r.$1}': <String, Object?>{
          'id': r.$1,
          'taskClass': 96,
          'targetId': 0,
          'targetNum': r.$2,
        },
    };
    final all = weekendOnlineTiers(table);
    // 「其余档」子集（按奖励类型拆任务时，buff 档不在这个子集里，但判据要看它）。
    final rest = <WeekendOnlineTier>[
      for (final t in all)
        if (t.id != 960001) t,
    ];

    Map<int, dynamic> quests({required int buff}) => <int, dynamic>{
          960001: <String, Object?>{'id': 960001, 'status': buff},
          for (final id in <int>[960002, 960003, 960004, 960005])
            id: <String, Object?>{'id': id, 'status': 3},
          960006: <String, Object?>{'id': 960006, 'status': 1},
        };

    test('5 个时间档（含 buff）全领 + 累计档 status=1 → 累计档可领', () {
      final qm = quests(buff: 3);
      expect(weekendOnlineCumulativeClaimable(all, qm), isTrue);
      expect(
        weekendOnlineClaimableIds(all, qm, const <int, QuestProgressSnapshot>{}, at),
        <int>[960006],
      );
      expect(
        weekendOnlineClaimableIds(
          rest,
          qm,
          const <int, QuestProgressSnapshot>{},
          at,
          allTiers: all,
        ),
        <int>[960006],
        reason: '其余档任务也要把累计档算成可领（子集里看不见 buff 档，判据仍要含它）',
      );
    });

    test('buff 档（960001）没领 → 累计档不算可领', () {
      final qm = quests(buff: 1);
      expect(weekendOnlineCumulativeClaimable(all, qm), isFalse);
      expect(
        weekendOnlineClaimableIds(
          rest,
          qm,
          const <int, QuestProgressSnapshot>{},
          at,
          allTiers: all,
        ),
        isEmpty,
      );
    });

    test('累计档 960006 不在 quest 里（服务端没下发）→ 仍按时间档全领判可领', () {
      // 真实存档可能出现「960001..960005 都在、960006 不在」；不能因为缺记录
      // 就永远显示已完成、却从不出现第 5 档（bug#10）。
      final qm = <int, dynamic>{...quests(buff: 3)}..remove(960006);
      expect(weekendOnlineCumulativeClaimable(all, qm), isTrue);
      expect(
        weekendOnlineTierStatus(
          all.firstWhere((t) => t.id == 960006),
          qm,
          const <int, QuestProgressSnapshot>{},
          at,
          cumulativeClaimable: true,
        ),
        2,
      );
      expect(
        weekendOnlineClaimableIds(
          rest,
          qm,
          const <int, QuestProgressSnapshot>{},
          at,
          allTiers: all,
        ),
        <int>[960006],
      );
      expect(
        weekendOnlineCompleted(
          rest,
          qm,
          const <int, QuestProgressSnapshot>{},
          at,
          allTiers: all,
        ),
        isFalse,
        reason: '累计档还缺记录 → 不能提前判已完成',
      );
    });

    test('累计档已领 → 不再算可领；时间档没全领 → 也不算', () {
      final claimedCum = <int, dynamic>{
        ...quests(buff: 3),
        960006: <String, Object?>{'id': 960006, 'status': 3},
      };
      expect(weekendOnlineCumulativeClaimable(all, claimedCum), isFalse);
      expect(
        weekendOnlineClaimableIds(all, claimedCum, const <int, QuestProgressSnapshot>{}, at),
        isEmpty,
      );
      final missingOne = <int, dynamic>{
        ...quests(buff: 3),
        960005: <String, Object?>{'id': 960005, 'status': 2},
      };
      expect(weekendOnlineCumulativeClaimable(all, missingOne), isFalse);
    });
  });
}
