import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/core/clock.dart';
import 'package:zm5/core/logger.dart';
import 'package:zm5/data/repos.dart';
import 'package:zm5/data/store.dart';
import 'package:zm5/domain/ticket.dart';
import 'package:zm5/services/save_state.dart';
import 'package:zm5/services/spend_admission.dart';
import 'package:zm5/services/spend_catalog.dart';
import 'package:zm5/services/ticket_ledger.dart';

void main() {
  late Directory tmp;
  late JsonStore store;
  late SettingsRepo settings;

  final now = DateTime(2026, 10, 25, 10);

  Map<String, Object?> tables() => <String, Object?>{
        'Dungeon': <String, Object?>{
          '30060': <String, Object?>{
            'id': 30060,
            'dailyCountMax': 2,
            'consume_type': 'coin',
            'consume_subType': 'ticket',
            'consume_count': 100,
          },
          '1': <String, Object?>{
            'id': 1,
            'dailyCountMax': 268435455,
            'consume_type': '-1',
            'consume_subType': '-1',
            'consume_count': 268435455,
          },
        },
      };

  SaveState entered() {
    final s = SaveState(FakeClock(now));
    s.enter(
      0,
      <String, Object?>{
        'code': 200,
        'info': <String, Object?>{
          'serverTime': now.millisecondsSinceEpoch,
          'dungeon': <String, Object?>{
            '30060': <String, Object?>{'dailyCount': 2},
          },
        },
      },
      authBody: <String, Object?>{
        'code': 200,
        'user': <String, Object?>{'ticket': 100},
      },
    );
    s.clearFreeExhausted(30060);
    return s;
  }

  TicketSpendAdmission admission(
    SaveState save, {
    required Future<Object?> Function(String, Object?) read,
    bool allowPaid = false,
    Set<String> guarded = const <String>{},
  }) {
    return TicketSpendAdmission(
      save: save,
      settings: settings,
      ledger: TicketLedger(settings: settings, log: Logger()..minLevel = LogLevel.error),
      tables: (name) => tables()[name],
      read: read,
      log: Logger()..minLevel = LogLevel.error,
      guardedRoutes: guarded,
      allowPaid: allowPaid,
    );
  }

  Map<String, Object?> consume(int count) => <String, Object?>{
        'code': 200,
        'consume': <Object?>[
          <String, Object?>{'type': 'coin', 'subType': 'ticket', 'count': count},
        ],
      };

  setUp(() async {
    tmp = Directory.systemTemp.createTempSync('zm5_spend_admission');
    store = JsonStore('${tmp.path}${Platform.pathSeparator}store.json');
    await store.load();
    settings = SettingsRepo(store);
  });

  tearDown(() {
    try {
      tmp.deleteSync(recursive: true);
    } on Object {
      /* Windows 偶发占用，忽略 */
    }
  });

  group('freeOnly（产品当前唯一开放策略）', () {
    test('canEnterCopy 200 → 放行；500 → 拦截并标记免费次数用完', () async {
      final save = entered();
      final reads = <(String, Object?)>[];
      final a = admission(
        save,
        read: (route, body) async {
          reads.add((route, body));
          return <String, Object?>{'code': 200};
        },
      );

      final ok = await a.before(
        SpendRouteCatalog.createRoute,
        <String, Object?>{'mid': 30060},
      );
      expect(ok.allowed, isTrue);
      expect(reads.single.$1, SpendRouteCatalog.canEnterRoute);
      expect(reads.single.$2, <String, Object?>{'mid': 30060});

      // 第二次服务端说免费次数没了：必须拦，且状态要能刷到 UI。
      final blocked = admission(
        save,
        read: (route, body) async => <String, Object?>{
          'code': 500,
          'error': '次数已用完',
        },
      );
      final no = await blocked.before(
        SpendRouteCatalog.createRoute,
        <String, Object?>{'mid': 30060},
      );
      expect(no.allowed, isFalse);
      expect(no.reason, contains('免费次数已用完'));
      expect(save.freeExhaustedMids, contains(30060));
    });

    test('任务自己的 canEnterCopy 500 只是提示；create 仍现问服务端（换了次数就能进）', () async {
      final save = entered();
      var reads = 0;
      final a = admission(
        save,
        read: (route, body) async {
          reads++;
          return <String, Object?>{'code': 200};
        },
      );
      a.after(
        SpendRouteCatalog.canEnterRoute,
        <String, Object?>{'mid': 30060},
        null,
        <String, Object?>{'code': 500, 'error': '次数已用完'},
      );
      expect(save.freeExhaustedMids, contains(30060));

      // 兑换次数 / 扫荡都会改 dailyCount，所以每次 create 都现问，不拿旧结论拦。
      final d = await a.before(
        SpendRouteCatalog.createRoute,
        <String, Object?>{'mid': 30060},
      );
      expect(d.allowed, isTrue);
      expect(reads, 1);
      expect(save.freeExhaustedMids, isEmpty, reason: '服务端说能进 → 旧结论过期');
    });

    test('任务刚发过 canEnterCopy 200 → create 不重复读；create 后失效', () async {
      final save = entered();
      var reads = 0;
      final a = admission(
        save,
        read: (route, body) async {
          reads++;
          return <String, Object?>{'code': 500};
        },
      );
      a.after(
        SpendRouteCatalog.canEnterRoute,
        <String, Object?>{'mid': 30060},
        null,
        <String, Object?>{'code': 200},
      );
      final d = await a.before(
        SpendRouteCatalog.createRoute,
        <String, Object?>{'mid': 30060},
      );
      expect(d.allowed, isTrue);
      expect(reads, 0);

      a.after(
        SpendRouteCatalog.createRoute,
        <String, Object?>{'mid': 30060},
        null,
        <String, Object?>{'code': 200},
      );
      final d2 = await a.before(
        SpendRouteCatalog.createRoute,
        <String, Object?>{'mid': 30060},
      );
      expect(d2.allowed, isFalse);
      expect(reads, 1, reason: '下一轮要重新问服务端');
    });

    test('明确收费路由（含 copyBuyCount）在 freeOnly 一律拦截', () async {
      final save = entered();
      final a = admission(save, read: (r, b) async => <String, Object?>{'code': 200});
      final d = await a.before(
        'scene.copyHandler.copyBuyCount',
        <String, Object?>{'id': 30060, 'num': 1},
      );
      expect(d.allowed, isFalse);
      expect(d.reason, contains('禁止消耗点券'));
    });

    test('配置表里没有的关卡不额外发 canEnterCopy', () async {
      final save = entered();
      var reads = 0;
      final a = admission(
        save,
        read: (r, b) async {
          reads++;
          return <String, Object?>{'code': 200};
        },
      );
      final d = await a.before(
        SpendRouteCatalog.createRoute,
        <String, Object?>{'mid': 999999},
      );
      expect(d.allowed, isTrue);
      expect(reads, 0);
    });

    test('服务端 500 不是“次数用完”（如活动结束）→ 不误标免费次数耗尽', () async {
      final save = entered();
      final a = admission(
        save,
        read: (r, b) async => <String, Object?>{
          'code': 500,
          'error': '活动已经结束',
        },
      );
      final d = await a.before(
        SpendRouteCatalog.createRoute,
        <String, Object?>{'mid': 30060},
      );
      expect(d.allowed, isFalse);
      expect(save.freeExhaustedMids, isEmpty);
    });

    test('免费路由回包意外扣点券 → 记 gross 消耗并熔断后续收费入口', () async {
      final save = entered();
      final a = admission(save, read: (r, b) async => <String, Object?>{'code': 200});
      a.after(
        'scene.copyHandler.finishSingleCopy',
        <String, Object?>{'mid': 30060},
        null,
        consume(100),
      );
      expect(save.ticketSpentToday, 100);

      final d = await a.before(
        SpendRouteCatalog.createRoute,
        <String, Object?>{'mid': 30060},
      );
      expect(d.allowed, isFalse);
      expect(d.reason, contains('未预期的点券消耗'));
    });
  });

  group('预算模式（底层能力，当前入口不开放）', () {
    test('预扣 + 回包结算按 gross consume；额度够就放，超了拒绝', () async {
      final save = entered();
      settings.dailyTicketLimit = 250;
      settings.spendMode = SpendMode.dailyBudget;
      await settings.save();
      final a = admission(
        save,
        allowPaid: true,
        read: (r, b) async => <String, Object?>{
          'code': 500,
          'error': '次数已用完',
        },
      );

      final d1 = await a.before(
        SpendRouteCatalog.createRoute,
        <String, Object?>{'mid': 30060},
      );
      expect(d1.allowed, isTrue);
      expect(d1.reservation?.cost, 100);
      a.after(
        SpendRouteCatalog.createRoute,
        <String, Object?>{'mid': 30060},
        d1.reservation,
        consume(100),
      );
      expect(save.ticketSpentToday, 100);

      final d2 = await a.before(
        SpendRouteCatalog.createRoute,
        <String, Object?>{'mid': 30060},
      );
      expect(d2.allowed, isTrue);
      expect(d2.reservation?.cost, 100);

      // 第二笔还没回包：已花 100 + 预扣 100，第三笔 100 会超 250。
      final d3 = await a.before(
        SpendRouteCatalog.createRoute,
        <String, Object?>{'mid': 30060},
      );
      expect(d3.allowed, isFalse);
      expect(d3.reason, contains('预算不足'));
    });

    test('请求失败 → 释放预扣，不记消耗', () async {
      final save = entered();
      settings.dailyTicketLimit = 100;
      settings.spendMode = SpendMode.dailyBudget;
      await settings.save();
      final a = admission(
        save,
        allowPaid: true,
        read: (r, b) async => <String, Object?>{
          'code': 500,
          'error': '次数已用完',
        },
      );
      final d = await a.before(
        SpendRouteCatalog.createRoute,
        <String, Object?>{'mid': 30060},
      );
      expect(d.allowed, isTrue);
      a.after(
        SpendRouteCatalog.createRoute,
        <String, Object?>{'mid': 30060},
        d.reservation,
        null,
      );
      expect(save.ticketSpentToday, 0);
      expect(
        await a.before(
          SpendRouteCatalog.createRoute,
          <String, Object?>{'mid': 30060},
        ),
        isA<SpendDecision>().having((x) => x.allowed, 'allowed', isTrue),
        reason: '失败不能把额度永久占住',
      );
    });

    test('同账号两个存档槽共用一份预算（切槽不重置当天已花）', () async {
      final save1 = entered();
      final save2 = entered();
      settings.dailyTicketLimit = 150;
      settings.spendMode = SpendMode.dailyBudget;
      await settings.save();
      final ledger = TicketLedger(
        settings: settings,
        log: Logger()..minLevel = LogLevel.error,
      );

      final d1 = ledger.reserve(
        save: save1,
        route: SpendRouteCatalog.createRoute,
        cost: 100,
        mid: 30060,
      );
      expect(d1.allowed, isTrue);
      ledger.settle(save1, d1.reservation!, consume(100));

      final d2 = ledger.reserve(
        save: save2,
        route: SpendRouteCatalog.createRoute,
        cost: 100,
        mid: 30060,
      );
      expect(d2.allowed, isFalse, reason: '预算按账号，不按存档槽');
    });

    test('预算账本按账号落盘：应用重开后同一天不重置', () async {
      final save1 = entered();
      settings.dailyTicketLimit = 150;
      settings.spendMode = SpendMode.dailyBudget;
      await settings.save();
      final ledger1 = TicketLedger(
        settings: settings,
        accountId: 'A',
        log: Logger()..minLevel = LogLevel.error,
      );
      final d1 = ledger1.reserve(
        save: save1,
        route: SpendRouteCatalog.createRoute,
        cost: 100,
        mid: 30060,
      );
      ledger1.settle(save1, d1.reservation!, consume(100));
      expect(settings.ticketLedgerOf('A')['spent'], 100);

      final save2 = entered();
      final ledger2 = TicketLedger(
        settings: settings,
        accountId: 'A',
        log: Logger()..minLevel = LogLevel.error,
      );
      ledger2.rollDay(save2, now);
      expect(ledger2.spentToday, 100);
      final d2 = ledger2.reserve(
        save: save2,
        route: SpendRouteCatalog.createRoute,
        cost: 100,
        mid: 30060,
      );
      expect(d2.allowed, isFalse, reason: '重启不能让当天预算回零');
    });

    test('未知收费路由 / 未设置预算 → fail-closed', () async {
      final save = entered();
      settings.spendMode = SpendMode.dailyBudget;
      await settings.save();
      final noBudget = admission(
        save,
        allowPaid: true,
        read: (r, b) async => <String, Object?>{'code': 200},
      );
      final d0 = await noBudget.before(
        'scene.copyHandler.copyBuyCount',
        <String, Object?>{'id': 30060},
      );
      expect(d0.allowed, isFalse);
      expect(d0.reason, contains('未设置每日点券预算'));

      settings.dailyTicketLimit = 1000;
      await settings.save();
      final d1 = await noBudget.before(
        'scene.activityHandler.beginArenaBattleWithTicket',
        <String, Object?>{},
      );
      expect(d1.allowed, isFalse);
      expect(d1.reason, contains('无法确认'));
    });

    test('设置项仍是 dailyBudget 但入口未开放（allowPaid=false）→ 仍按免费策略拦截', () async {
      final save = entered();
      settings.dailyTicketLimit = 1000;
      settings.spendMode = SpendMode.dailyBudget;
      await settings.save();
      final a = admission(
        save,
        read: (r, b) async => <String, Object?>{'code': 500},
      );
      final d = await a.before(
        SpendRouteCatalog.createRoute,
        <String, Object?>{'mid': 30060},
      );
      expect(d.allowed, isFalse);
      expect(save.ticketSpentToday, 0);
    });
  });
}
