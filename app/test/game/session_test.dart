import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/core/logger.dart';
import 'package:zm5/core/util.dart';
import 'package:zm5/game/session.dart';
import 'package:zm5/transport/endpoints.dart';
import 'package:zm5/transport/gate_pacer.dart';

/// 会话内的二级密码（官方 `SecondPasswordManager` 的等价物）：
/// 注入点单点在 `GameSession.request`（官方 `RequestProxy.as:97`）。
void main() {
  group('服务端是否设了二级密码（auth 回包，官方 RecordUserManager.as:103）', () {
    /// 官方 `SecondPasswordManager.as:28-40` 把 `havePwd` 赋给 `Boolean` 型变量，
    /// AS3 会强制转换 —— `true` / `1` / `"1"` 都算「设了」。
    /// 线上事故：服务端真机下发的是**布尔 `true`**，早先 `asInt(...) == 1`
    /// 读成 false → 解锁按钮不出现（实测见 `app/tool/probe_2ndpwd.dart`）。
    test('havePwd 为 true / 1 / "1" 都判为「有二级密码」', () {
      for (final raw in const <Object>[true, 1, '1', 'true', 1.0]) {
        expect(
          hasSecondPasswordOf({
            'code': 200,
            'user': {
              'secondPassword': {'havePwd': raw},
            },
          }),
          isTrue,
          reason: 'havePwd=$raw（${raw.runtimeType}）是官方 Boolean 转换下的「真」',
        );
      }
    });

    test('havePwd == 1（数字）→ 有二级密码', () {
      expect(
        hasSecondPasswordOf(const {
          'code': 200,
          'user': {
            'secondPassword': {'havePwd': 1},
          },
        }),
        isTrue,
      );
    });

    test('没有 secondPassword 段 / havePwd 为 0 / 回包异常 → false', () {
      expect(hasSecondPasswordOf(const {'code': 200, 'user': <String, Object?>{}}),
          isFalse);
      expect(
        hasSecondPasswordOf(const {
          'code': 200,
          'user': {
            'secondPassword': {'havePwd': 0},
          },
        }),
        isFalse,
      );
      expect(hasSecondPasswordOf(null), isFalse);
      expect(hasSecondPasswordOf('x'), isFalse);
    });

    test('havePwd 为 false / "0" / 空 → 没设二级密码', () {
      for (final raw in const <Object>[false, '0', '', 0]) {
        expect(
          hasSecondPasswordOf({
            'code': 200,
            'user': {
              'secondPassword': {'havePwd': raw},
            },
          }),
          isFalse,
          reason: 'havePwd=$raw（${raw.runtimeType}）是假',
        );
      }
    });
  });

  group('受二级密码保护的路由（SecondPassword 配置表 md5(路由名)）', () {
    test('我们真会发的受保护路由都在 Set 里', () {
      for (final r in const <String>[
        'scene.itemHandler.sellObject',
        'scene.itemHandler.useItem',
        'scene.itemHandler.batchUseItem',
        // 2026-10-15 复核补漏：龙宫掷骰（缺它 → 服务端 502，「掷骰提示二级密码错误」）。
        'scene.dragonTreasureHandler.goNext',
        // 羽翼 VIP 休整（MD5 比对命中 SecondPassword 表）。
        'scene.wingHandler.featherVIPRest',
        // 2026-10-21 复核：以下 4 条 MD5 均命中 SecondPassword 表。
        'scene.magicWeaponHandler.tryResetRuneAttr', // 符魂洗练
        'scene.magicWeaponHandler.confirmResetRuneAttr', // 符魂洗练－确认保留 / 替换
        'scene.magicWeaponHandler.tryResetAttrFreeVIP', // 法宝 VIP 免费洗练
        'scene.formationHandler.formationFlagRest', // 阵法洗练
        // 2026-11-07 复核补漏：装备/法宝养成 + 一键开启，MD5 均命中 SecondPassword 表。
        // 漏收录的后果：发包不带 password → 服务端 502（「二级密码错误」）→
        // 回包处理清空解锁态 → 账号页「自动上锁」（进阶实测复现）。
        'scene.equipHandler.refine', // 装备强化
        'scene.equipHandler.advance', // 装备进阶
        'scene.equipHandler.reset', // 装备洗练
        'scene.magicWeaponHandler.upgrade', // 法宝升级
        'scene.magicWeaponHandler.advance', // 法宝进阶
        'scene.recordHandler.openPack', // 一键开启
      ]) {
        expect(kSecondPasswordRoutes, contains(r), reason: '$r 需要二级密码');
      }
    });

    test('洗练的「确认」路由只有符魂受保护，阵法确认不受保护', () {
      expect(
        kSecondPasswordRoutes,
        isNot(contains('scene.formationHandler.formationFlagSureRest')),
        reason: '阵法洗练确认（MD5 比对为 False）不需要密码',
      );
    });

    test('本轮新增任务用到、但 MD5 比对为 False 的路由**不许**进 Set', () {
      for (final r in const <String>[
        'scene.dragonTreasureHandler.guessChoose', // 答题
        'scene.questHandler.commitQuest', // 领奖
        'scene.copyHandler.sweepBuffCopy', // 速通扫荡
        'scene.equipHandler.confirmReset', // 装备洗练「确认」（2026-11-07 复核为 False）
        'scene.arenaHandler.getArenaInfo',
        'scene.arenaHandler.beginArenaBattle',
        'scene.arenaHandler.endArenaBattle',
        'scene.petArenaHandler.beginArenaBattle',
        'scene.petArenaHandler.endArenaBattle',
      ]) {
        expect(kSecondPasswordRoutes, isNot(contains(r)), reason: '$r 不需要密码');
      }
    });

    test('仓库全部路由与 lock 不需要密码（别给它们加）', () {
      expect(kSecondPasswordRoutes, isNot(contains('scene.recordHandler.bagToWarehouse')));
      expect(kSecondPasswordRoutes, isNot(contains('scene.recordHandler.warehouseToBag')));
      expect(
          kSecondPasswordRoutes, isNot(contains('scene.recordHandler.syncBagAndWarehouse')));
      expect(kSecondPasswordRoutes, isNot(contains('scene.equipHandler.lock')));
    });
  });

  group('方案 A：未解锁不发受保护包（SecondPassword.blockReason）', () {
    test('设了密码 + 未解锁 + 受保护路由 → 给出面向用户的原因', () {
      final sp = SecondPassword()..hasPassword = true;
      expect(sp.blockReason('scene.dragonTreasureHandler.goNext'), '需要二级密码，请到账号页解锁');
      expect(sp.blockReason('scene.itemHandler.useItem'), '需要二级密码，请到账号页解锁');
    });

    test('已解锁 → 不拦（照常带密码发）', () {
      final sp = SecondPassword()
        ..hasPassword = true
        ..unlock('1234');
      expect(sp.blockReason('scene.dragonTreasureHandler.goNext'), isNull);
    });

    test('账号没有二级密码 → 不拦', () {
      final sp = SecondPassword(); // hasPassword 默认 false
      expect(sp.blockReason('scene.dragonTreasureHandler.goNext'), isNull);
    });

    test('非受保护路由 → 不拦（哪怕设了密码且未解锁）', () {
      final sp = SecondPassword()..hasPassword = true;
      expect(sp.blockReason('scene.dragonTreasureHandler.guessChoose'), isNull);
      expect(sp.blockReason('scene.questHandler.commitQuest'), isNull);
    });

    test('未解锁 → 不发包 + 返回跳过原因（503 哨兵）', () async {
      final sp = SecondPassword()..hasPassword = true;
      var sent = 0;
      final resp = await sendWithSecondPasswordGuard(
        sp,
        'scene.dragonTreasureHandler.goNext',
        const {'type': 0},
        (r, b) async {
          sent++;
          return const <String, Object?>{'code': 200};
        },
        log: Logger()..minLevel = LogLevel.error,
      );
      expect(sent, 0, reason: '未解锁 → 这个包一个都不发');
      expect(resp, containsPair('code', 503));
      expect(resp, containsPair('error', '需要二级密码，请到账号页解锁'));
      expect(resp, containsPair('secondPassword', true));
    });

    test('藏宝洞购买受保护：未解锁 → 不发包', () async {
      final sp = SecondPassword()..hasPassword = true;
      var sent = 0;
      final resp = await sendWithSecondPasswordGuard(
        sp,
        'scene.shopHandler.buy',
        const {'shopId': 1, 'count': 1},
        (r, b) async {
          sent++;
          return const <String, Object?>{'code': 200};
        },
        log: Logger()..minLevel = LogLevel.error,
      );
      expect(sent, 0);
      expect(resp, containsPair('code', 503));
      expect(resp, containsPair('error', '需要二级密码，请到账号页解锁'));
    });

    test('已解锁 → 正常发且 body 带上 password', () async {
      final sp = SecondPassword()
        ..hasPassword = true
        ..unlock('1234');
      Map<Object?, Object?>? seen;
      final resp = await sendWithSecondPasswordGuard(
        sp,
        'scene.itemHandler.useItem',
        const {'id': '1'},
        (r, b) async {
          seen = (b as Map).cast<Object?, Object?>();
          return const <String, Object?>{'code': 200};
        },
        log: Logger()..minLevel = LogLevel.error,
      );
      expect(seen!['password'], '1234');
      expect(seen!['id'], '1', reason: '原字段不能丢');
      expect(resp, containsPair('code', 200));
    });

    test('账号没有二级密码 → 不拦（照常发、不注入 password）', () async {
      final sp = SecondPassword(); // hasPassword 默认 false
      Map<Object?, Object?>? seen;
      var sent = 0;
      await sendWithSecondPasswordGuard(
        sp,
        'scene.dragonTreasureHandler.goNext',
        const {'type': 0},
        (r, b) async {
          sent++;
          seen = (b as Map).cast<Object?, Object?>();
          return const <String, Object?>{'code': 200};
        },
        log: Logger()..minLevel = LogLevel.error,
      );
      expect(sent, 1);
      expect(seen!.containsKey('password'), isFalse);
    });
  });

  group('解锁 / 上锁（官方没有「上锁」路由，就是清内存里的 password）', () {
    test('初始：未解锁', () {
      final sp = SecondPassword();
      sp.hasPassword = true;
      expect(sp.unlocked, isFalse);
    });

    test('解锁 = 密码进会话内存；上锁 = 清空', () {
      final sp = SecondPassword()
        ..hasPassword = true
        ..unlock('1234');
      expect(sp.unlocked, isTrue);
      sp.lock();
      expect(sp.unlocked, isFalse);
    });

    test('解锁空密码不算解锁（官方 getIns().password == "" 时仍要弹输入框）', () {
      final sp = SecondPassword()..unlock('');
      expect(sp.unlocked, isFalse);
    });
  });

  group('发包前注入（官方 RequestProxy.as:97：rvo.param["password"] = …）', () {
    test('已解锁 → 受保护路由的 body 里多一个 password 字段', () {
      final sp = SecondPassword()..unlock('abc');
      final body = sp.before('scene.itemHandler.sellObject', const {'count': 1});
      expect((body! as Map)['password'], 'abc');
      expect((body as Map)['count'], 1, reason: '原字段不能丢');
    });

    test('未解锁 → body 原样（不加 password 字段）', () {
      final sp = SecondPassword();
      final src = <String, Object?>{'count': 1};
      expect(identical(sp.before('scene.itemHandler.sellObject', src), src),
          isTrue);
    });

    test('body 不是 Map（如 null）→ 不构造新对象，按官方原样发', () {
      final sp = SecondPassword()..unlock('abc');
      expect(sp.before('scene.itemHandler.useItem', null), isNull);
    });

    test('不碰非受保护路由（官方只在受保护时才索要密码）', () {
      final sp = SecondPassword()..unlock('abc');
      final src = <String, Object?>{'itemId': '1'};
      expect(
        identical(sp.before('scene.recordHandler.bagToWarehouse', src), src),
        isTrue,
      );
    });
  });

  group('回包 502 → 按官方清掉会话内的解锁（RequestProxy.as:100-112）', () {
    test('502 → 立刻上锁', () {
      final sp = SecondPassword()..unlock('abc');
      sp.after(const {'code': 502});
      expect(sp.unlocked, isFalse);
    });

    test('其它码不动解锁状态', () {
      final sp = SecondPassword()..unlock('abc');
      sp.after(const {'code': 200});
      expect(sp.unlocked, isTrue);
      sp.after(const {'code': 500, 'error': '背包已满'});
      expect(sp.unlocked, isTrue);
    });
  });

  test('会话用的持有者与官方管理器同名同职责（单点注入挂在会话上）', () {
    final s = SecondPassword();
    expect(s, isA<SecondPassword>());
    // 生产里就是 GameSession.second（GameSession.request 里 before/after 各调一次）。
    // 这里锁住「解锁只改内存、不落盘」的语义。
    s.unlock('x');
    expect(s.unlocked, isTrue);
    s.lock();
    expect(s.unlocked, isFalse);
    expect(Logger().minLevel, isNotNull);
  });

  group('按 uid 取会话内存态（官方 getIns() 的多账号版）', () {
    test('同 uid 拿到的同一个对象；不同 uid 互不串味', () {
      final a = secondPasswordOf(9001);
      final b = secondPasswordOf(9002);
      addTearDown(() {
        forgetSecondPassword(9001);
        forgetSecondPassword(9002);
      });
      expect(identical(secondPasswordOf(9001), a), isTrue);
      a.unlock('secret');
      expect(a.unlocked, isTrue);
      expect(b.unlocked, isFalse);
      expect(secondPasswordOf(9002).unlocked, isFalse);
    });

    test('forget = 会话结束，密码不留着（退出登录 / 断线）', () {
      final a = secondPasswordOf(9003);
      a.unlock('secret');
      expect(a.unlocked, isTrue);
      forgetSecondPassword(9003);
      expect(identical(secondPasswordOf(9003), a), isFalse,
          reason: '丢弃后重新拿到的是空的新对象');
      expect(secondPasswordOf(9003).unlocked, isFalse);
      forgetSecondPassword(9003);
    });
  });

  group('二级密码守卫：战斗道具不查密码（官方 UseItemCmd.isBattle 同构）', () {
    test('skip=true → 未解锁也**照常发包**，且不注入 password', () async {
      final sp = SecondPassword()..hasPassword = true; // 设了密码、当前未解锁
      final sent = <Map<String, Object?>>[];
      final resp = await sendWithSecondPasswordGuard(
        sp,
        'scene.itemHandler.useItem',
        <String, Object?>{'id': '101009001', 'count': 1, 'index': 0},
        (route, body) async {
          sent.add(Map<String, Object?>.from(body as Map));
          return <String, Object?>{'code': 200};
        },
        skipSecondPassword: true,
      );
      expect(sent, hasLength(1), reason: '战斗道具不该被拦');
      expect(sent.first.containsKey('password'), isFalse,
          reason: '官方 `UseItemCmd.as:115-118` 对 isBattle 道具根本不带 password');
      expect(codeOf(resp), 200);
    });

    test('skip=false（默认）→ 未解锁就**一个包都不发**并给原因', () async {
      final sp = SecondPassword()..hasPassword = true;
      var sentCount = 0;
      final resp = await sendWithSecondPasswordGuard(
        sp,
        'scene.itemHandler.useItem',
        <String, Object?>{'id': '101001001', 'count': 1, 'index': 0},
        (route, body) async {
          sentCount++;
          return <String, Object?>{'code': 200};
        },
      );
      expect(sentCount, 0);
      expect(codeOf(resp), 503);
      expect('${(resp as Map)['error']}', contains('二级密码'));
    });
  });

  group('登录入口（gate）换线', () {
    test('连续超时 → 最多换 3 台，抛 GateUnreachable，不无限重试', () async {
      GameSession.resetGateMemoryForTest();
      final oldPacer = GatePacer.instance;
      GatePacer.instance = GatePacer(
        minGap: Duration.zero,
        sleep: (d) async {},
      );
      addTearDown(() {
        GatePacer.instance = oldPacer;
        GameSession.resetGateMemoryForTest();
      });

      final hosts = <String>[];
      final timeouts = <Duration>[];
      await expectLater(
        GameSession.connect(
          uid: 1,
          token: 'token',
          log: Logger()..minLevel = LogLevel.error,
          openGate: (host, sni, timeout) async {
            hosts.add(host);
            timeouts.add(timeout);
            throw const SocketException('Connection timed out');
          },
        ),
        throwsA(isA<GateUnreachable>()
            .having((e) => e.tried.length, 'tried.length', gateFailoverTries)),
      );
      expect(hosts, hasLength(gateFailoverTries));
      expect(hosts.toSet().length, gateFailoverTries, reason: '同一台不重复试');
      expect(hosts.every(prodHosts.contains), isTrue);
      expect(
        timeouts.every((t) => t <= gateAttemptTimeout),
        isTrue,
        reason: '单台不超过 6 秒',
      );
    });
  });

  group('登录入口（gate）与区服节点失败要分开说', () {
    test('GateUnreachable：人话里明确是 4399 登录入口 / 网络波动', () {
      final e = GateUnreachable(
        tried: const <String>['82.157.236.253', '101.43.232.80', '101.42.229.203'],
        cause: 'SocketException: Connection timed out',
      );
      expect(e.message, contains('登录入口'));
      expect(e.message, contains('网络波动'));
      expect(e.message, contains('不是密码或区服'));
      expect(e.message, contains('3 台'));
      expect(e, isA<SessionException>());
      expect(e, isNot(isA<GameNodeUnreachable>()), reason: '不是区服节点的问题');
    });

    test('GameNodeUnreachable 仍然只说区服节点（不抢 gate 的话术）', () {
      const e = GameNodeUnreachable(
        host: 'g1-zm5.4399zmxy.com',
        port: 3210,
        cause: 'timeout',
      );
      expect(e.message, '区服服务器连不上');
      expect(e.message, isNot(contains('登录入口')));
    });
  });
}