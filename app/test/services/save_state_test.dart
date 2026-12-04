import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/core/clock.dart';
import 'package:zm5/core/logger.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/services/panel_facts.dart';
import 'package:zm5/services/save_state.dart';
import 'package:zm5/tasks/service/executability_engine.dart';
import 'package:zm5/tasks/task.dart';

/// 会话存档镜像 —— 官方客户端模型同构（DEV.md §0.3）。
///
/// 官方依据（反编译源码）：
/// * 整档只在「进入档」读一次：`EnterRecordCmd.as:88-104` +
///   `StartGameCmd.as:40-47`（`auth.user` 的 ticket/yuanbao/jingshu 覆盖）。
/// * 会话内靠回包 `coin{subType,count}` 增减（`UserModelManager.as:401-490`）、
///   任务（`TaskProxy`）、每日设置（`EveryDaySetting.initData`）。
/// * 推送：`ServerPushMessageCmd.as:211-296`。
class _EmptyCatalog implements FunctionOpenCatalogBase {
  @override
  Future<void> load() async {}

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
      UnlockResult.success();

  @override
  ActivityEntry? getActivity(int activityId) => null;
}

void main() {
  final clock = FakeClock(DateTime(2026, 10, 8, 10));

  Map<String, Object?> baseInfo() => <String, Object?>{
        'serverTime': DateTime(2026, 10, 8, 10).millisecondsSinceEpoch,
        'quest': [
          {'id': 970001, 'status': 1, 'progress': {'0': 0}},
          {'id': 970002, 'status': 1, 'progress': {'0': 3}},
        ],
        'everyDaySetting': <String, Object?>{'leagueDevote': 0, 'dailyQuestCnt': 2},
        'energy': 100,
        'spirit': 5,
        'p1': {'name': '悟空', 'level': 30},
        'vip': {'level': 3},
        'bag': <String, Object?>{
          'item': <String, Object?>{
            '310001': {'id': '310001', 'count': 5},
          },
        },
      };

  Object? entryBody([Map<String, Object?>? info]) =>
      {'code': 200, 'info': info ?? baseInfo()};

  const authBody = <String, Object?>{
    'code': 200,
    'user': {'ticket': 500, 'yuanbao': 88, 'jingshu': 7},
  };

  SaveState entered([Map<String, Object?>? info]) {
    final s = SaveState(clock)..enter(0, entryBody(info), authBody: authBody);
    return s;
  }

  /// 进档后的镜像 + **变更通知计数**。
  ///
  /// `dirty/markClean` 已删（2026-10-17 收口）——「镜像变了」的对外表现现在只有
  /// 一件事：**发通知**（`onChanged` → `registry.mirrorChanges` → UI 重算）。
  /// 原先断言 `dirty` 的地方改断言「通知了几次」。进档那一次不计入（归零）。
  ({SaveState save, int Function() n}) watched([Map<String, Object?>? info]) {
    var n = 0;
    final s = SaveState(clock, onChanged: () => n++);
    s.enter(0, entryBody(info), authBody: authBody);
    n = 0;
    return (save: s, n: () => n);
  }

  DailyContext ctxOf(SaveState s) => s.buildContext(
        slotInfo: SlotInfo(index: 0),
        catalog: _EmptyCatalog(),
        hasStudent: false,
      );

  group('面板事实回包', () {
    test('getMysteryShop / getDungeonWingId 回包写回 PanelFacts', () {
      final s = entered();
      s.applyResponse('scene.shopHandler.getMysteryShop', <String, Object?>{
        'code': 200,
        'mysteryShop': <String, Object?>{
          'count': 2,
          'stall': <String, Object?>{'1': 1001},
        },
      });
      expect(s.panel.mysteryBoughtCount, 2);
      expect(s.panel.mysteryStall['1'], 1001);

      s.applyResponse(kDungeonWingRoute, <String, Object?>{
        'code': 200,
        'cnt': 1,
        'dungeonId': 700601,
      });
      expect(s.panel.dungeonWingCnt, 1);
    });
  });

  group('进入档（官方 EnterRecordCmd / StartGameCmd）', () {
    test('enter 整档覆盖 + auth 的点券/元宝/经书覆盖', () {
      final s = entered();
      expect(s.slot, 0);
      expect(s.entered, isTrue);
      expect(s.isIn(0), isTrue);
      expect(s.info!['energy'], 100);
      expect(s.info!['ticket'], 500, reason: 'auth.user 覆盖（StartGameCmd）');
      expect(s.info!['yuanbao'], 88);
      expect(s.info!['jingshu'], 7);
    });

    test('isIn 幂等：换档 → false（调用方据此决定是否重读）', () {
      final s = entered();
      expect(s.isIn(1), isFalse);
      expect(s.isIn(0), isTrue);
    });

    test('leave 清空镜像（退出登录 / 断线）', () {
      final s = entered()..leave();
      expect(s.entered, isFalse);
      expect(s.info, isNull);
      expect(s.isIn(0), isFalse);
      expect(s.panel.petMaxLevel, isNull, reason: '跑前事实随镜像一起清掉');
    });

    test('进档派生「宠物最高等级」（`info.bag.pet`）→ 跑前事实能读（斗宠门槛判据）', () {
      // 真服存档形状：`info.bag.pet` 是 `{entityId: {level: N, ...}}`（Map）。
      final s = entered(<String, Object?>{
        ...baseInfo(),
        'bag': <String, Object?>{
          'item': <String, Object?>{},
          'pet': <String, Object?>{
            'pA': <String, Object?>{'entityId': 'pA', 'level': 1},
            'pB': <String, Object?>{'entityId': 'pB', 'level': 26},
          },
        },
      });
      expect(s.panel.petMaxLevel, 26);
    });

    test('补拉替换跑前事实对象时，宠物等级被带过去（不被冲掉）', () {
      final s = entered(<String, Object?>{
        ...baseInfo(),
        'bag': <String, Object?>{
          'pet': <String, Object?>{'pA': <String, Object?>{'level': 24}},
        },
      });
      // 补拉（官方 4 条 + 黑市）会 setPanelFacts 一个新对象 → 派生值要跟着走。
      final fresh = PanelFacts()..mail = <String, Object?>{'mails': <Object?>[]};
      s.setPanelFacts(fresh);
      expect(s.panel.petMaxLevel, 24);
      expect(s.panel.mailCount, 0);
    });

    test('宠物等级派生：没宠物背包 → null（判不了）；有背包没宠 → 0', () {
      final noBag = entered(<String, Object?>{...baseInfo()}..remove('bag'));
      expect(noBag.panel.petMaxLevel, isNull);

      final emptyBag = entered(<String, Object?>{
        ...baseInfo(),
        'bag': <String, Object?>{
          'item': <String, Object?>{},
          'pet': <String, Object?>{},
        },
      });
      expect(emptyBag.panel.petMaxLevel, 0);
    });

    test('进档派生「斗宠上阵阵容条数」（`info.petTeam`）', () {
      final s = entered(<String, Object?>{
        ...baseInfo(),
        'petTeam': <Object?>['pA', 'pB', 'pC'],
      });
      expect(s.panel.petLineupCount, 3);

      // 阵容空数组 = 没有上阵斗宠。
      final empty = entered(<String, Object?>{...baseInfo(), 'petTeam': <Object?>[]});
      expect(empty.panel.petLineupCount, 0);

      // 没有 petTeam 键 → 判不了（null，不算空）。
      final missing = entered(<String, Object?>{...baseInfo()});
      expect(missing.panel.petLineupCount, isNull);
    });

    test('补拉替换跑前事实对象时，斗宠阵容条数被带过去（不被冲掉）', () {
      final s = entered(<String, Object?>{
        ...baseInfo(),
        'petTeam': <Object?>['pA'],
      });
      final fresh = PanelFacts()..mail = <String, Object?>{'mails': <Object?>[]};
      s.setPanelFacts(fresh);
      expect(s.panel.petLineupCount, 1);
      expect(s.panel.mailCount, 0);
    });
  });

  group('回包增量（官方 updateSaveData / TaskProxy / EveryDaySetting）', () {
    test('coin give/consume 加减体力/灵魂/点券（官方 updateMoney）', () {
      final w = watched();
      final s = w.save;
      s.applyResponse('scene.foo.bar', <String, Object?>{
        'code': 200,
        'consume': [
          {'type': 'coin', 'subType': 'energy', 'count': 30},
          {'type': 'coin', 'subType': 'ticket', 'count': 10},
        ],
        'give': [
          {'type': 'coin', 'subType': 'spirit', 'count': 2},
        ],
      });
      expect(s.info!['energy'], 70);
      expect(s.info!['ticket'], 490);
      expect(s.info!['spirit'], 7);
      expect(w.n(), 1, reason: '镜像有变更 → 发通知，UI 据此重算');
    });

    test('镇妖塔 endChallenge 的 give 是掉落清单，不进背包/货币', () {
      final s = entered(<String, Object?>{
        ...baseInfo(),
        'bag': <String, Object?>{
          'item': <String, Object?>{'310001': {'id': '310001', 'count': 5}},
          'rune': <String, Object?>{},
        },
      });
      s.applyResponse('scene.demonTowerHandler.endChallenge', <String, Object?>{
        'code': 200,
        'give': [
          {'type': 'rune', 'subType': '210030015', 'count': 1, 'monsterId': 8998},
          {'type': 'coin', 'subType': 'spirit', 'count': 5},
        ],
      });
      final bag = s.info!['bag'] as Map;
      expect((bag['rune'] as Map), isEmpty,
          reason: '结算清单只是地上掉出了什么，不能造出无属性的假灵符');
      expect(s.info!['spirit'], 5, reason: '符魂也没到手，逐件 getReward 才算');
    });

    test('镇妖塔 getReward 的 give 才进背包（SyncRuneDropCmd → CMD_GIVE_ITEM）', () {
      final s = entered(<String, Object?>{
        ...baseInfo(),
        'bag': <String, Object?>{
          'item': <String, Object?>{'310001': {'id': '310001', 'count': 5}},
          'rune': <String, Object?>{},
        },
      });
      s.applyResponse('scene.demonTowerHandler.getReward', <String, Object?>{
        'code': 200,
        'give': [
          {
            'type': 'rune',
            'subType': '210030015',
            'data': {'id': '210030015', 'entityId': 'r-abc'},
          },
        ],
      });
      final rune = (s.info!['bag'] as Map)['rune'] as Map;
      expect((rune['r-abc'] as Map)['id'], '210030015');
    });

    test('背包 consume item：按 id 扣 count', () {
      final s = entered();
      s.applyResponse('scene.questHandler.commitQuest', <String, Object?>{
        'code': 200,
        'consume': [
          {'type': 'item', 'subType': '310001', 'count': 2},
        ],
      });
      final bag = s.info!['bag'] as Map;
      final item = (bag['item'] as Map)['310001'] as Map;
      expect(item['count'], 3);
    });

    test('出售回包（顶层 id/count/type）扣背包并通知（SellItemCmd.backFunction）', () {
      final w = watched();
      final s = w.save;
      s.applyResponse('scene.itemHandler.sellObject', <String, Object?>{
        'code': 200,
        'id': '310001',
        'count': 2,
        'type': 'item',
      });
      final bag = s.info!['bag'] as Map;
      final item = (bag['item'] as Map)['310001'] as Map;
      expect(item['count'], 3);
      expect(w.n(), 1, reason: '镜像有变更 → 发通知 → 背包列表刷新');
    });

    test('副本进度 dungeon 单条记录并入（finishSingleCopy，Map 形状存档）', () {
      final s = entered(<String, Object?>{
        ...baseInfo(),
        'dungeon': <String, Object?>{
          '30060': {'id': 30060, 'passNum': 2, 'star': 3, 'dailyCount': 0},
        },
      });
      s.applyResponse('scene.copyHandler.finishSingleCopy', <String, Object?>{
        'code': 200,
        'dungeon': {
          'id': 30060,
          'star': 3,
          'starInfo': 7,
          'dailyCount': 1,
          'passNum': 3,
        },
      });
      final rec = (s.info!['dungeon'] as Map)['30060'] as Map;
      expect(rec['passNum'], 3);
      expect(rec['dailyCount'], 1);
      expect(ctxOf(s).passedLevels?[30060], 3);
    });

    test('副本进度 dungeon List 形状存档也能并入', () {
      final s = entered(<String, Object?>{
        ...baseInfo(),
        'dungeon': <Object?>[
          {'id': 30060, 'passNum': 1, 'dailyCount': 0},
        ],
      });
      s.applyResponse('scene.copyHandler.finishSingleCopy', <String, Object?>{
        'code': 200,
        'dungeon': {'id': 30060, 'passNum': 2, 'dailyCount': 1, 'star': 3},
      });
      expect(ctxOf(s).passedLevels?[30060], 2);
    });

    test('quest 覆盖 + newQuest 追加 + qId 置 0 + commitQuest 置 3', () {
      final s = entered();
      s.applyResponse('scene.questHandler.acceptQuest', <String, Object?>{
        'code': 200,
        'quest': {'id': 970003, 'status': 1, 'progress': <String, Object?>{}},
      });
      s.applyResponse('scene.questHandler.commitQuest', <String, Object?>{
        'code': 200,
        'quest': {'id': 970001, 'status': 1, 'progress': {'0': 1}},
        'newQuest': [
          {'id': 970004, 'status': 1, 'progress': <String, Object?>{}},
        ],
      });
      s.applyResponse('scene.questHandler.giveUpQuest', <String, Object?>{
        'code': 200,
        'qId': 970002,
      });
      final q = ctxOf(s).questMap;
      expect(q[970003]?['status'], 1);
      expect(q[970001]?['status'], 3, reason: '官方 stateGetReward 硬编码 3');
      expect(q[970004]?['status'], 1);
      expect(q[970002]?['status'], 0);
    });

    test('activeAddQuestProgress：quest.data 多一层', () {
      final s = entered();
      s.applyResponse('scene.questHandler.activeAddQuestProgress',
          <String, Object?>{
            'code': 200,
            'quest': {
              'data': {'id': 970002, 'status': 2, 'progress': {'0': 9}},
            },
          });
      expect(ctxOf(s).questMap[970002]?['status'], 2);
    });

    test('everyDaySetting 整块合并 + serverTime 校准', () {
      final s = entered();
      s.applyResponse('scene.foo.bar', <String, Object?>{
        'code': 200,
        'everyDaySetting': {'leagueDevote': 1},
        'serverTime': DateTime(2026, 10, 8, 12).millisecondsSinceEpoch,
      });
      final ctx = ctxOf(s);
      expect(ctx.everyDay['leagueDevote'], 1);
      expect(ctx.everyDay['dailyQuestCnt'], 2, reason: '未带的键保留');
      expect(ctx.serverTime, DateTime(2026, 10, 8, 12));
    });

    test('everyWeekSetting 整块合并 + self.leagueDevote（联盟捐献周计数）', () {
      final s = entered();
      s.applyResponse('scene.leagueHandler.leagueDevote', <String, Object?>{
        'code': 200,
        'everyWeekSetting': {
          'devote': {'1': 1},
        },
        'self': {'leagueId': '42', 'leagueDevote': {'1': 1}},
      });
      final ctx = ctxOf(s);
      expect(ctx.everyWeek['devote'], {'1': 1});
      expect(ctx.leagueDevote, {'1': 1});
      expect(s.info?['league'], containsPair('leagueId', '42'));
    });

    test('code != 200 总闸：一律不动', () {
      final w = watched();
      final s = w.save;
      s.applyResponse('scene.foo.bar', <String, Object?>{
        'code': 500,
        'consume': [
          {'type': 'coin', 'subType': 'energy', 'count': 30},
        ],
      });
      expect(s.info!['energy'], 100);
      expect(w.n(), 0, reason: '失败回包不动镜像 → 不发通知');
    });

    test('entry/auth 回包不进增量（整档走 enter，防重复计数）', () {
      final w = watched();
      final s = w.save;
      s.applyResponse('connector.entryHandler.entry', <String, Object?>{
        'code': 200,
        'info': <String, Object?>{'energy': 1},
        'consume': [
          {'type': 'coin', 'subType': 'energy', 'count': 99},
        ],
      });
      s.applyResponse('connector.entryHandler.auth', <String, Object?>{
        'code': 200,
        'user': {'ticket': 1},
      });
      expect(s.info!['energy'], 100);
      expect(s.info!['ticket'], 500);
      expect(w.n(), 0, reason: '整档回包走 enter，不算增量 → 不发通知');
    });
  });

  group('推送（官方 ServerPushMessageCmd）', () {
    test('onQuestFinish 裸对象 / 信封双形态', () {
      final s = entered();
      s.applyPush('onQuestFinish', {'id': 970001, 'status': 3, 'progress': {'0': 1}});
      expect(ctxOf(s).questMap[970001]?['status'], 3);
      s.applyPush('onQuestFinish', <String, Object?>{
        'type': 'onQuestFinish',
        'message': {'id': 970002, 'status': 3},
      });
      expect(ctxOf(s).questMap[970002]?['status'], 3);
    });

    test('onQuestNew 数组：新任务并入', () {
      final s = entered();
      s.applyPush('onQuestNew', [
        {'id': 979999, 'status': 1, 'progress': <String, Object?>{}},
      ]);
      expect(ctxOf(s).questMap[979999]?['status'], 1);
    });

    test('onRecharge → ticket = remain；onVIPUpgrade → vip 覆盖', () {
      final s = entered();
      s.applyPush('onRecharge', {'remain': 999});
      expect(s.info!['ticket'], 999);
      s.applyPush('onVIPUpgrade', {
        'vip': {'level': 6},
      });
      expect((s.info!['vip'] as Map)['level'], 6);
      expect(s.snapshot().vipLevel, 6);
    });

    test('无关推送 / 坏载荷忽略', () {
      final s = entered();
      s.applyPush('onSomethingElse', {'id': 970001, 'status': 3});
      s.applyPush('onQuestFinish', '不是对象');
      expect(ctxOf(s).questMap[970001]?['status'], 1);
    });
  });

  group('视图由镜像现算', () {
    test('buildContext 反映增量（coin + quest）', () {
      final s = entered();
      s.applyResponse('scene.foo.bar', <String, Object?>{
        'code': 200,
        'give': [
          {'type': 'coin', 'subType': 'ticket', 'count': 5},
        ],
      });
      expect(ctxOf(s).questMap.length, 2);
      expect(s.snapshot().ticket, 505);
    });

    test('snapshot：auth 的 ticket/yuanbao + entry 的体力/等级/VIP', () {
      final snap = entered().snapshot();
      expect(snap.ticket, 500);
      expect(snap.yuanbao, 88);
      expect(snap.energy, 100);
      expect(snap.roleLevel, 30);
      expect(snap.vipLevel, 3);
    });

    test('onChanged：成功回包**一律**发通知（不再由写点判断"变了没"）', () {
      var n = 0;
      final s = SaveState(clock, onChanged: () => n++);
      s.enter(0, <String, Object?>{'code': 200, 'info': baseInfo()});
      expect(n, 1, reason: '进入档 = 镜像换了内容，要通知（权威源一处发，P4）');
      s.applyResponse('scene.foo.bar', <String, Object?>{'code': 200});
      expect(n, 2,
          reason: '回包什么都没改也通知 —— 判断权不给写点：漏报是**静默**的（界面停旧值），'
              '多报一次只是白跑一遍重算（2026-10-17 用户报「刷新不及时」的根治口径）');
      s.applyResponse('scene.foo.bar', <String, Object?>{
        'code': 200,
        'give': [
          {'type': 'coin', 'subType': 'energy', 'count': 1},
        ],
      });
      expect(n, 3);
      s.leave();
      expect(n, 4, reason: '离开档 = 镜像清空，要通知');
    });

    test('点券准入状态（免费次数用完 / 当日消耗）也走通知链并进 context', () {
      final w = watched();
      w.save.markFreeExhausted(30060);
      expect(w.n(), 1, reason: '免费次数用完要让日常页重算可执行性');
      w.save.addTicketSpent(100);
      expect(w.n(), 2);
      final c = ctxOf(w.save);
      expect(c.freeExhaustedMids, contains(30060));
      expect(w.save.ticketSpentToday, 100);
    });

    test('免费次数用完只活在本次会话：兑换/进本成功清空，重登按镜像现算', () {
      final s = SaveState(clock, accountId: 'acc')
        ..enter(0, entryBody(baseInfo()), authBody: authBody);
      s.markFreeExhausted(30060);
      expect(s.freeExhaustedMids, <int>{30060});

      s.clearAllFreeExhausted();
      expect(s.freeExhaustedMids, isEmpty,
          reason: '兑换次数 / 进本成功 → 旧的「用完了」结论过期，下一步按实时镜像重算');

      s.markFreeExhausted(30060);
      s.leave();
      s.enter(0, entryBody(baseInfo()), authBody: authBody);
      expect(s.freeExhaustedMids, isEmpty, reason: '不落盘：重登只信镜像里的 dailyCount');
    });

    test('onChanged：推送一律发通知（不认的推送也发 —— 此处不判断"变了没"）', () {
      var n = 0;
      final s = SaveState(clock, onChanged: () => n++);
      s.enter(0, <String, Object?>{'code': 200, 'info': baseInfo()});
      n = 0;
      s.applyPush('onUnknownPush', const <String, Object?>{});
      expect(n, 1, reason: '不认的推送什么都没写，但仍发通知（统一口径见 SaveState._bump）');
      s.applyPush('onRecharge', <String, Object?>{'remain': 777});
      expect(n, 2);
    });
  });

  group('服务器时间（官方 setTimeOnline：基准 + 本地流逝）', () {
    test('clock 推进 → serverTime 同步推进（无校时定时器）', () {
      final s = entered();
      clock.set(DateTime(2026, 10, 8, 11, 30));
      expect(ctxOf(s).serverTime, DateTime(2026, 10, 8, 11, 30));
      clock.set(DateTime(2026, 10, 8, 10)); // 还原
    });
  });

  // ------------------------------------------------------------------
  // 「累计在线时长」进度底数 + 实时任务表访问器（供唯一模型推导，用户第 1/3 项）
  // ------------------------------------------------------------------
  group('在线进度快照（progressSnaps）与实时任务表', () {
    test('进档种下快照（按 quest id）；leave 清掉', () {
      final s = entered();
      expect(s.progressSnaps.containsKey(970001), isTrue);
      expect(s.progressSnaps[970001]?.at, DateTime(2026, 10, 8, 10));
      s.leave();
      expect(s.progressSnaps, isEmpty);
    });

    test('buildContext 带上快照；liveQuestMap 每次从镜像现算最新（回包改了就变）', () {
      final s = entered();
      final ctx = ctxOf(s);
      expect(ctx.progressSnaps.containsKey(970001), isTrue);
      expect(ctx.liveQuestMap?.call()[970001]?['status'], 1);
      // commitQuest 把镜像里 970001 置 3（官方 stateGetReward 硬编码）。
      s.applyResponse('scene.questHandler.commitQuest', <String, Object?>{
        'code': 200,
        'quest': {'id': 970001, 'status': 1},
      });
      expect(ctx.liveQuestMap?.call()[970001]?['status'], 3,
          reason: '实时访问器从在场镜像现算 —— 任务在一轮 run 内据它取最新（累计档）');
    });

    test('回包把 quest 的 progress 冲空 → 快照保留（底数不被擦）；值变了才刷新', () {
      final s = entered();
      expect(s.progressSnaps[970001]?.progress['0'], 0);
      // 一条把 progress 冲空的回包 → 快照必须保留（否则"还差多久"会退化成定性）。
      s.applyResponse('scene.questHandler.commitQuest', <String, Object?>{
        'code': 200,
        'quest': {'id': 970001, 'status': 3, 'progress': <String, Object?>{}},
      });
      expect(s.progressSnaps[970001]?.progress['0'], 0,
          reason: 'progress 被冲空 → 保留旧底数');
      // 一条带来新进度值的回包 → 刷新快照。
      s.applyResponse('scene.questHandler.commitQuest', <String, Object?>{
        'code': 200,
        'quest': {'id': 970001, 'status': 1, 'progress': <String, Object?>{'0': 300}},
      });
      expect(s.progressSnaps[970001]?.progress['0'], 300, reason: '真的变了就刷新');
    });

    test('未知顶层结构化键 → 只记一条 debug（挡「静默漏记」）；标量 / 已知面板键不报', () {
      final logger = Logger()..minLevel = LogLevel.debug;
      final s = SaveState(clock, log: logger)
        ..enter(0, entryBody(), authBody: authBody);
      s.applyResponse('scene.foo.bar', <String, Object?>{
        'code': 200,
        'brandNewThing': <String, Object?>{'a': 1},
        'someScalar': 5,
        // 已知面板键（各有独立路由去拉，不算漏合并）—— 别在登录时误报。
        'mysteryShop': <String, Object?>{'count': 1},
        'master': <String, Object?>{'userdata': <String, Object?>{}},
        // 镜像合并块会处理的键（曾因白名单缺键被误报）。
        'growthChallenge': <String, Object?>{'lv': 1},
        'landingReward': <String, Object?>{'day': 1},
        'moved': <String, Object?>{'from': 1, 'to': 2},
        // 任务直接读回包、不进镜像的回显键。
        'drops': <Object?>[],
        'drop': <Object?>[],
        'items': <Object?>[],
        'attr': <String, Object?>{'x': 1},
        'wing': <String, Object?>{'level': 1},
        'pos': <String, Object?>{'x': 0, 'y': 0},
        'rewardList': <Object?>[],
        'userData': <String, Object?>{'name': 'x'},
        'league': <String, Object?>{'id': 1},
      });
      final hits = logger.recent().where((r) => r.tag == 'mirror').toList();
      expect(hits, hasLength(1));
      expect(hits.single.message, contains('brandNewThing'));
      expect(hits.single.message, contains('scene.foo.bar'),
          reason: '带上路由，便于判断是新字段还是某条回显漏登记');
      expect(hits.single.level, LogLevel.debug,
          reason: '降级到 debug：登录时不该再刷一排 WARN 吓人（用户 2026-10-16 反馈）');
      expect(hits.single.message.contains('someScalar'), isFalse,
          reason: '标量回显太吵，不报');
      expect(hits.single.message.contains('mysteryShop'), isFalse,
          reason: '已知面板键（独立路由拉的）不报');
      expect(hits.single.message.contains('master'), isFalse,
          reason: '已知面板键（师徒面板拉的）不报');
      // 同一键再出现 → 不重复记。
      s.applyResponse('scene.foo.bar', <String, Object?>{
        'code': 200,
        'brandNewThing': <String, Object?>{'b': 2},
      });
      expect(logger.recent().where((r) => r.tag == 'mirror').length, 1);
    });
  });

  // 月卡「领完还显示未领取」的回归：官方领取回包会把**整份**月卡数据替换本地缓存
  // （`MonthCardProxy.getRewardBack`：`monthCardData = param1.monthCard`），
  // 而可领判据读 `history[今天]`（`month_card.dart::monthCardHasClaimable`）——
  // 不回并 → 镜像停在进档快照（历史里没有今天）→ 芯片一直停在「可执行」。
  test('月卡领取回包整块替换镜像 monthCard → 跑完不再显示「未领取」', () {
    final serverMs = DateTime(2026, 10, 8, 10).millisecondsSinceEpoch;
    final expired = serverMs + 10 * 86400000; // 毫秒时间戳，还剩 10 天
    final s = entered(<String, Object?>{
      ...baseInfo(),
      'monthCard': <String, Object?>{
        '1': <String, Object?>{
          'expiredTime': expired,
          'history': <String, Object?>{},
        },
      },
    });
    final ctx = ctxOf(s);
    // `history` 的键 = 官方 `getFullDate()`：`yyyy/M/d`，**不补零**
    // （`DateModelManager.as:152`）；基准是**服务器时间**，不是 `DateTime.now()`。
    final today = '${ctx.serverTime.year}/${ctx.serverTime.month}/${ctx.serverTime.day}';
    final engine = ExecutabilityEngine(_EmptyCatalog());
    final task = allDailyTaskInfos().firstWhere((t) => t.type == 'month_card');

    // 领之前：有卡、今天没领 → 可执行。
    expect(engine.evaluate(task, ctxOf(s)).executable, isTrue);

    s.applyResponse('scene.activityHandler.getMonthCardReward', <String, Object?>{
      'code': 200,
      'monthCard': <String, Object?>{
        '1': <String, Object?>{
          'expiredTime': expired,
          'history': <String, Object?>{today: 1},
        },
      },
    });

    final card = (s.info!['monthCard']! as Map)['1']! as Map;
    expect((card['history']! as Map).containsKey(today), isTrue,
        reason: '整块替换回来了 → 镜像里那份 history 必须含今天（不能停在进档快照）');
    final after = engine.evaluate(task, ctxOf(s));
    expect(after.completed, isTrue);
    expect(after.stateWord, '已完成', reason: '「跑完不再显示未领取」的用户可见后果');
  });

  test('共享宝箱池 dungeonTreasure 按回包合并（刷完噩梦不再显示旧值）', () {
    final w = watched();
    final s = w.save;
    s.applyResponse('scene.copyHandler.getDungeonTreasureDrop', <String, Object?>{
      'code': 200,
      'dungeonTreasure': <String, Object?>{
        '1400200': <String, Object?>{'remainCnt': 1, 't': 1},
      },
    });
    final dt = (s.info!['dungeonTreasure']! as Map)['1400200']! as Map;
    expect(dt['remainCnt'], 1);
    // 再抽一次 → 覆盖为 0（整块合并不是只写一次）
    s.applyResponse('scene.copyHandler.getDungeonTreasureDrop', <String, Object?>{
      'code': 200,
      'dungeonTreasure': <String, Object?>{
        '1400200': <String, Object?>{'remainCnt': 0, 't': 2},
      },
    });
    final dt2 = (s.info!['dungeonTreasure']! as Map)['1400200']! as Map;
    expect(dt2['remainCnt'], 0);
    expect(w.n(), 2, reason: '两次回包都改了内容 → 每次各发一次通知');
  });

  test('商城永久限购 shop 按回包合并（买完限购旧值不再残留）', () {
    final w = watched();
    final s = w.save;
    // 首条回包：镜像本来没有 `shop` → 官方「本地空则整体替换」（ShopMallManager.as:51-53）
    s.applyResponse('scene.shopHandler.buyLimit', <String, Object?>{
      'code': 200,
      'shop': <String, Object?>{
        '301': <String, Object?>{'buyCount': 1},
      },
    });
    final shop = s.info!['shop']! as Map;
    expect((shop['301'] as Map)['buyCount'], 1);
    expect(w.n(), 1, reason: '改了就要发通知，UI 才重算');
    expect(ctxOf(s).shopBuy, isNotNull, reason: '限时抢购/快速养成的已购判据来源');
  });

  test('第二次回包带部分 shop → 按键合并，旧键保留（本地非空不整体替换）', () {
    final s = entered(<String, Object?>{
      ...baseInfo(),
      'shop': <String, Object?>{
        '301': <String, Object?>{'buyCount': 1},
        '302': <String, Object?>{'buyCount': 2},
      },
    });
    s.applyResponse('scene.shopHandler.buyLimit', <String, Object?>{
      'code': 200,
      'shop': <String, Object?>{
        '301': <String, Object?>{'buyCount': 3},
      },
    });
    final shop = s.info!['shop']! as Map;
    expect((shop['301'] as Map)['buyCount'], 3, reason: '命中键覆盖');
    expect((shop['302'] as Map)['buyCount'], 2, reason: '未带的键保留（按键合并）');
  });

  // 用户 2026-10-17 报的「UI 刷新不及时」根因回归 —— 面板事实（邮件 / 黑市）改了
  // 却一条通知都不发：旧写法里这类更新压根进不了 `changed` 账本，于是
  // 「邮件任务领完了还显示可执行」这类现象要等下一次别的变化才被"顺带"修正。
  test('面板事实（补充拉到的邮件 / 黑市）改动也发通知，版本号 +1', () {
    var n = 0;
    final s = SaveState(clock, onChanged: () => n++);
    s.enter(0, entryBody(), authBody: authBody);
    expect(n, 1);

    // 进档后补拉到的邮件面板事实（`slot_ops.enterSlot` 异步补，见 `setPanelFacts`）。
    s.setPanelFacts(PanelFacts()
      ..mail = <String, Object?>{
        'mails': <Object?>[
          {'id': 7, 'subType': 'item'},
        ],
      });
    expect(s.panel.mailWithAttachmentCount, 1);
    expect(n, 2, reason: '补拉到的面板事实进镜像也要通知');

    // 领邮件：官方 `MailManager.removeData(mailId)` —— 回包里**没有任何 info 增量**。
    s.applyResponse('scene.mailHandler.getAndRemoveMail', <String, Object?>{
      'code': 200,
      'mailId': 7,
    });
    expect(s.panel.mailWithAttachmentCount, 0, reason: '面板事实确实变了');
    expect(n, 3, reason: '只动面板事实也必须通知，否则邮件任务永远显示「可执行」');

    // 黑市快照同理（`_applyPanel` 的 shopHandler 分支）。
    s.applyResponse('scene.shopHandler.getBlackMarket', <String, Object?>{
      'code': 200,
      'blackMarket': <String, Object?>{
        'data': <String, Object?>{'301': 0},
      },
    });
    expect(s.panel.blackMarket, isNotNull);
    expect(n, 4, reason: '黑市快照同理');

    expect(s.revision, 4,
        reason: '版本号 = 进档 1 + 补拉 1 + 领邮件 1 + 黑市 1；读侧（mirrorRevisionProvider）据此判断要不要重算');
  });

  // 「回包 → 镜像 → 规则结果」的**贯通**：把 bug 的**后果**钉住（不只钉"通知发了"）。
  // 光通知发了还不够 —— 规则若读错镜像字段，芯片照样是错的。
  test('面板事实贯通规则：有附件邮件 = 「可执行 · 有 1 封待领」；领完 = 「不可执行 · 无邮件可领」', () {
    final s = SaveState(clock)..enter(0, entryBody(), authBody: authBody);
    s.setPanelFacts(PanelFacts()
      ..mail = <String, Object?>{
        'mails': <Object?>[
          {'id': 7, 'subType': 'item'},
        ],
      });
    final engine = ExecutabilityEngine(FunctionOpenCatalog());
    final mail = allDailyTaskInfos().firstWhere((t) => t.type == 'mail');

    final ready = engine.evaluate(mail, ctxOf(s));
    expect(ready.stateWord, '可执行');
    expect(ready.suffix, '有 1 封待领');

    // 领邮件：回包**只**动面板事实（没有任何 info 增量）。
    s.applyResponse('scene.mailHandler.getAndRemoveMail',
        <String, Object?>{'code': 200, 'mailId': 7});
    final blocked = engine.evaluate(mail, ctxOf(s));
    expect(blocked.stateWord, '不可执行');
    expect(blocked.reasons, contains('无邮件可领'),
        reason: '没带附件的邮件 = 领不到东西，芯片必须当场翻成「不可执行」');
  });

  // 边界：还没进档时收到成功回包 —— 通知照发（收口口径），但**不能把"未进档"
  // 变成"进档"**（否则界面会把空镜像当成"读到了存档"）。
  test('未进档：回包照常通知，但不误判进档（entered 仍 false）', () {
    var n = 0;
    final s = SaveState(clock, onChanged: () => n++);
    expect(s.entered, isFalse);

    s.applyResponse('scene.foo.bar', <String, Object?>{'code': 200});
    expect(s.entered, isFalse, reason: '回包不许把「未进档」变成「进档」');
    expect(n, 1, reason: '哪怕什么都没并上，也照走写入收口（不判断"变了没"）');
    expect(s.revision, 1);
    expect(s.info, isNull);
  });

  // ------------------------------------------------------------------
  // 唯一构造入口（`dailyContextOf`）：引擎侧与日常页侧**共用**，防「两处各拼一份、
  // 漏字段 → 规则判据恒取默认值」。回归点：竞技场/斗宠报名的「已报名」
  // 读 `applyForArenaTime`，日常页原先没传 → 永远显示不出「已完成」。
  // ------------------------------------------------------------------
  group('DailyContext 唯一构造入口（dailyContextOf）', () {
    test('整档里的周设置 / 能量 / 面板计数全部透传（不再漏字段）', () {
      final info = <String, Object?>{
        ...baseInfo(),
        'energy': 77,
        'demonTower': <String, Object?>{'count': 2},
        'halo': <String, Object?>{'haloRewardCnt': 3},
        'worldBoss': <String, Object?>{'count': 4},
        'dragonTreasure': <String, Object?>{
          '1400100': <String, Object?>{'remainCnt': 5},
        },
        'actOpen': <String, Object?>{'2044': 1},
        'petTeam': <Object?>['a', 'b', 'c'],
        'everyWeekSetting': <String, Object?>{
          'applyForArenaTime': 1,
          'applyForPetArenaTime': 2,
          'arenaSetting': <String, Object?>{
            'week': <String, Object?>{'1': 3},
          },
          'petArenaSetting': <String, Object?>{
            'week': <String, Object?>{'1': 1},
          },
        },
      };

      final ctx = dailyContextOf(
        info: info,
        panel: null,
        serverTime: DateTime(2026, 10, 12, 12), // 周一
        slotInfo: SlotInfo(index: 0),
        catalog: _EmptyCatalog(),
        hasStudent: true,
      );

      expect(ctx.applyForArenaTime, 1, reason: '竞技场报名「已报名」的来源');
      expect(ctx.applyForPetArenaTime, 2);
      // 断言透传的**内容**，而不是只 `isNotNull` —— 「漏字段」与「传错内容」都该被这条抓住。
      expect(ctx.arenaSetting,
          <String, Object?>{'week': <String, Object?>{'1': 3}});
      expect(ctx.petArenaSetting,
          <String, Object?>{'week': <String, Object?>{'1': 1}});
      expect(ctx.energy, 77);
      expect(ctx.demonTowerCount, 2);
      expect(ctx.haloRewardCnt, 3);
      expect(ctx.worldBossCount, 4);
      expect(ctx.dragonTreasure,
          <String, Object?>{'1400100': <String, Object?>{'remainCnt': 5}});
      expect(ctx.actOpen, <String, Object?>{'2044': 1});
      expect(ctx.hasStudent, isTrue);
      // 原始存档镜像透传：法宝 / 灵符 / 阵法旗这类还没有结构化字段的玩法
      // 直接从 `rawInfo` 读（只读，不改镜像）。
      expect(ctx.rawInfo, same(info), reason: 'rawInfo 必须是同一份 info 镜像');

      // 规则层可达性：`arenaApply` 只读 `applyForArenaTime`。
      final r = ExecutabilityEngine(_EmptyCatalog()).evaluate(
        DailyTaskInfo(
          type: 'arena_apply',
          title: '竞技场报名',
          description: '',
          group: '竞技',
          sub: '竞技场',
          routes: const <String>[],
          params: const <TaskParam>[],
          executabilityRules: const <String>['arenaApply'],
        ),
        ctx,
      );
      expect(r.completed, isTrue, reason: '已报名 → 必须能判成「已完成」');
      expect(r.stateWord, '已完成');
    });

    test('镜像侧 buildContext 也走同一入口（serverTime 用活时间）', () {
      final s = SaveState(clock);
      s.enter(0, <String, Object?>{'info': baseInfo()});
      final ctx = s.buildContext(
        slotInfo: SlotInfo(index: 0),
        catalog: _EmptyCatalog(),
        hasStudent: false,
      );
      expect(ctx.serverTime, clock.now());
      expect(ctx.spirit, 5);
    });
  });

  // ------------------------------------------------------------------
  // 整档解析缓存：日常页一次构建最多拼 3 份 `DailyContext`，原先每份都整档重解析
  // （`execContextOf` / `ownedFeathersOf`）。缓存只在 `_bump`（唯一写入收口）失效。
  // ------------------------------------------------------------------
  group('整档解析缓存（同一 revision 复用 / 变更后失效）', () {
    test('镜像没变：连续两次 buildContext 复用同一份 questMap / feathers', () {
      final s = entered();
      final a = ctxOf(s);
      final b = ctxOf(s);
      expect(identical(a.questMap, b.questMap), isTrue,
          reason: '同一份镜像、同一版本 → 不再整档重解析（P0 重复解析的性能点）');
      expect(identical(a.feathers, b.feathers), isTrue,
          reason: '羽毛解析同理（`ownedFeathersOf`）');
    });

    test('liveQuestMap 复用同一份缓存解析（不是每次调用重解析）', () {
      final s = entered();
      final ctx = ctxOf(s);
      expect(identical(ctx.liveQuestMap?.call(), ctx.questMap), isTrue,
          reason: '实时任务表与 questMap 出自同一份 `execContextOf` 结果');
    });

    test('回包改了镜像 → 缓存失效：新 context 是新值、questMap 不是旧实例', () {
      final s = entered();
      final before = ctxOf(s);
      expect(before.questMap[970001]?['status'], 1);

      s.applyResponse('scene.questHandler.commitQuest', <String, Object?>{
        'code': 200,
        'quest': {'id': 970001, 'status': 1},
      });

      final after = ctxOf(s);
      expect(after.questMap[970001]?['status'], 3,
          reason: 'commitQuest 硬编码置 3（TaskProxy.as:46）—— 新 context 必须反映新值');
      expect(identical(after.questMap, before.questMap), isFalse,
          reason: '`_bump` 已置空缓存 → 下一次读重新解析，不会把旧解析发给新 context');
      // 缓存失效是**整体**的：羽毛那份同样重建（不会残留旧解析）。
      expect(identical(after.feathers, before.feathers), isFalse);
    });
  });

  // 副本记录（dungeon）并入镜像的两种存档形状（Map / List）。
  // 通知口径已与"变了没"解耦：成功回包**一律**发通知（见 `SaveState._bump`）——
  // 旧写法在这里逐字段比对、拿比对结果决定发不发，曾把「重复刷同一关」误判成没变
  // （commit 6ae8e21 修过一次；2026-10-17 直接把这个判断从源头删掉）。
  group('回包增量：副本记录（dungeon）并入', () {
    test('已存在的副本记录被更新 → 写回镜像并发通知', () {
      final w = watched(<String, Object?>{
        ...baseInfo(),
        'dungeon': <String, Object?>{
          '16': <String, Object?>{'id': 16, 'passNum': 1, 'dailyCount': 0},
        },
      });
      final s = w.save;
      expect(w.n(), 0, reason: '刚进档、还没增量');
      s.applyResponse(
        'scene.copyHandler.finishSingleCopy',
        <String, Object?>{
          'code': 200,
          'dungeon': <String, Object?>{'id': 16, 'passNum': 2, 'dailyCount': 1},
        },
      );
      expect(w.n(), 1, reason: '重复刷同一关 → 记录更新必须算「变了」并通知');
      final rec = (s.info!['dungeon'] as Map)['16'] as Map;
      expect(rec['passNum'], 2);
      expect(rec['dailyCount'], 1);
    });

    test('首次出现的副本记录 → 并入镜像并发通知', () {
      final w = watched();
      w.save.applyResponse(
        'scene.copyHandler.finishSingleCopy',
        <String, Object?>{
          'code': 200,
          'dungeon': <String, Object?>{'id': 42, 'passNum': 1, 'dailyCount': 1},
        },
      );
      expect(w.n(), 1);
    });
  });

  // 灵宠采集（官方 `CollectManager.initData`）：服务端只回本次动到的位
  // （开一个位只回 `{"0": ...}`、取消回 `{"0": null}`）—— 必须按位合并，
  // 整块替换会把别的正在采集的位擦掉。
  group('回包增量：灵宠采集 collectData 按位合并', () {
    test('开一个位不擦掉其他位；null 清空该位', () {
      final s = entered(<String, Object?>{
        ...baseInfo(),
        'collectData': <String, Object?>{
          '0': <String, Object?>{'collectId': 1, 'petEntityId': 'e0', 'reward': 0},
          '1': <String, Object?>{'collectId': 2, 'petEntityId': 'e1', 'reward': 0},
        },
      });
      s.applyResponse('scene.petHandler.collect', <String, Object?>{
        'code': 200,
        'collectData': <String, Object?>{
          '2': <String, Object?>{'collectId': 3, 'petEntityId': 'e2', 'reward': 0},
        },
      });
      final data = s.info!['collectData'] as Map;
      expect(data.containsKey('0'), isTrue, reason: '别的采集位不能被擦掉');
      expect(data.containsKey('1'), isTrue, reason: '别的采集位不能被擦掉');
      expect((data['2'] as Map)['collectId'], 3);

      s.applyResponse('scene.petHandler.resetCollect', <String, Object?>{
        'code': 200,
        'collectData': <String, Object?>{'0': null},
      });
      final after = s.info!['collectData'] as Map;
      expect(after.containsKey('0'), isFalse, reason: 'null = 取消该位');
      expect(after.containsKey('1'), isTrue);
    });
  });

  // 幻兽派遣（官方 `FSendManager.initData`）：三个回包都可能只带动到的位，
  // 回包缺键时**不能**把棋盘擦成空（整块替换会把另外两个位弄丢）。
  group('回包增量：幻兽派遣 fairyCollectData 按位合并', () {
    test('派遣一个位不擦掉其他位；null 清空该位', () {
      final s = entered(<String, Object?>{
        ...baseInfo(),
        'fairyCollectData': <String, Object?>{
          '0': <String, Object?>{'id': 22, 'reward': <Object?>[], 'fairy': <Object?>[]},
          '1': <String, Object?>{'id': 14, 'reward': <Object?>[], 'fairy': <Object?>[]},
        },
      });
      s.applyResponse('scene.fairyHandler.collect', <String, Object?>{
        'code': 200,
        'fairyCollectData': <String, Object?>{
          '2': <String, Object?>{
            'id': 19,
            'reward': <Object?>[],
            'fairy': <Object?>['e1', 'e2'],
            'expiredTime': 1790512800000,
          },
        },
      });
      final data = s.info!['fairyCollectData'] as Map;
      expect(data.containsKey('0'), isTrue, reason: '别的槽不能被擦掉');
      expect(data.containsKey('1'), isTrue, reason: '别的槽不能被擦掉');
      expect((data['2'] as Map)['id'], 19);

      // 回包一条位都没带（例如只有 everyDaySetting）→ 原样保留
      s.applyResponse('scene.fairyHandler.refreshCollectTask', <String, Object?>{
        'code': 200,
        'everyDaySetting': <String, Object?>{'fairyRefreshDayNum': 1},
      });
      expect((s.info!['fairyCollectData'] as Map).containsKey('2'), isTrue);

      s.applyResponse('scene.fairyHandler.getCollectReward', <String, Object?>{
        'code': 200,
        'fairyCollectData': <String, Object?>{'2': null},
      });
      final after = s.info!['fairyCollectData'] as Map;
      expect(after.containsKey('2'), isFalse, reason: 'null = 清空该位');
      expect(after.containsKey('0'), isTrue);
    });
  });

  // 灵宠试炼（官方 `PetTowerManager.updatePetDungeonSetting`：回包只要带
  // `petDungeonSetting`，就把 `dungeonHistory` / `layerId` / `trialStone` **整块换掉**）。
  // 不合并 → 同会话再跑一次仍按旧层数/旧通关记录规划，日常页也停在旧进度。
  group('回包增量：灵宠试炼 petDungeonSetting 整块替换', () {
    test('toNextLayer 回包换掉 layerId 与 dungeonHistory', () {
      final s = entered(<String, Object?>{
        ...baseInfo(),
        'petDungeonSetting': <String, Object?>{
          'layerId': 1,
          'dungeonHistory': <String, Object?>{
            '101': <String, Object?>{'dailyCnt': 3},
          },
          'trialStone': 0,
        },
      });
      s.applyResponse('scene.petHandler.toNextLayer', <String, Object?>{
        'code': 200,
        'petDungeonSetting': <String, Object?>{
          'layerId': 2,
          'dungeonHistory': <String, Object?>{},
          'trialStone': 4,
        },
      });
      final setting = ctxOf(s).petDungeonSetting as Map;
      expect(setting['layerId'], 2, reason: '进下一周天要立刻生效');
      expect(setting['dungeonHistory'], isEmpty, reason: '整块替换，不并旧关卡');
      expect(setting['trialStone'], 4);
    });

    test('回包没带这个键时原样保留（官方只在 hasOwnProperty 时动）', () {
      final s = entered(<String, Object?>{
        ...baseInfo(),
        'petDungeonSetting': <String, Object?>{
          'layerId': 3,
          'dungeonHistory': <String, Object?>{
            '301': <String, Object?>{'dailyCnt': 1},
          },
        },
      });
      s.applyResponse('scene.petHandler.savePetDungeonTeam', <String, Object?>{
        'code': 200,
        'everyDaySetting': <String, Object?>{'petTrialCnt': 1},
      });
      final setting = ctxOf(s).petDungeonSetting as Map;
      expect(setting['layerId'], 3);
      expect((setting['dungeonHistory'] as Map).containsKey('301'), isTrue);
    });
  });

  // 用户 2026-10-25：活跃度任务奖励领了、日档位还提示「差 30」，重登才对。
  // 根因：`commitQuest` 回包**不带** `everyDaySetting`，点数只涨在服务端；
  // 官方客户端是**本地**把这条任务的 `activePoint` 加上去的（`GrowthProxy.as:35-41`
  // `commitBack` 里日、周各 `+= vo.activePoint`），我们照做（P0 对齐）。
  group('活跃度点数本地累加（官方 GrowthProxy.commitBack）', () {
    test('日、周各加一次，并通知一次（UI 要立刻看到新点数）', () {
      final w = watched(<String, Object?>{
        ...baseInfo(),
        'everyDaySetting': <String, Object?>{'activePoint': 20},
        'everyWeekSetting': <String, Object?>{'activePoint': 450},
      });
      final s = w.save;
      final before = w.n();
      s.addLivenessPoint(15);
      expect((s.info!['everyDaySetting'] as Map)['activePoint'], 35);
      expect((s.info!['everyWeekSetting'] as Map)['activePoint'], 465);
      expect(w.n(), before + 1, reason: '改了就通知（P4：谁改谁通知）');
    });

    test('缺 everyWeekSetting 也要建出来（新号只有日设置）', () {
      final s = entered(<String, Object?>{
        ...baseInfo(),
        'everyDaySetting': <String, Object?>{'activePoint': 0},
      });
      s.addLivenessPoint(10);
      expect((s.info!['everyWeekSetting'] as Map)['activePoint'], 10);
    });

    test('0 / 负数 / 没进档 → 不动，也不通知', () {
      final w = watched();
      final before = w.n();
      w.save.addLivenessPoint(0);
      w.save.addLivenessPoint(-5);
      expect((w.save.info!['everyDaySetting'] as Map)['activePoint'], isNull);
      expect(w.n(), before);

      final empty = SaveState(clock);
      empty.addLivenessPoint(10); // 不该抛
      expect(empty.entered, isFalse);
    });
  });
}
