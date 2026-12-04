import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/core/logger.dart';
import 'package:zm5/services/panel_facts.dart';

/// 进档补拉（官方 `CMD_START_REQUEST_DATA` 4 条 + 黑市 1 条 + 许愿池 1 条）。
void main() {
  test('官方 4 条按序发出 + 黑市 / 许愿池各 1 条；单条失败不影响其它', () async {
    final called = <String>[];
    final facts = await fetchPanelFacts((route) async {
      called.add(route);
      switch (route) {
        case 'scene.mailHandler.getAllMail':
          return <String, Object?>{
            'code': 200,
            'mails': [
              {'id': 1},
              {'id': 2},
            ],
          };
        case 'scene.apprenticeshipHandler.getApprenticeshipSimpleData':
          return <String, Object?>{
            'code': 200,
            'my': {
              'userdata': {'1': 'x'},
            },
          };
        case 'scene.shopHandler.getMysteryShop':
          throw StateError('活动未开'); // 单条失败
        default:
          return <String, Object?>{'code': 200, 'count': 3};
      }
    }, Logger());

    expect(
        called.take(kStartRequestRoutes.length).toList(), kStartRequestRoutes);
    // 许愿池：官方打开面板才拉 → 我们进档多拉 1 条，日常页打开就能看到状态
    // （只读，偏差登记 DEVIATIONS #14；不落盘）。
    expect(called, contains('scene.activityHandler.getWishPoolInfo'));
    // 进档只查 1 条黑市（默认非活动 → getBlackMarket）
    expect(called, contains('scene.shopHandler.getBlackMarket'));
    expect(
        called, isNot(contains('scene.shopHandler.getBlackMarket_activity')));
    expect(facts.mailCount, 2);
    expect(facts.hasStudent, isTrue);
    expect(facts.mysteryShop, isNull); // 失败的那条不写入
    expect(facts.blackMarket, isNotNull);
    expect(facts.wishPool, isNotNull);
    // 天树王翼链（#15）：回包整包存下，cnt 取值交给 domain 的 getter。
    expect(called, contains('scene.copyHandler.getDungeonWingId'));
    // 联盟药园（#19）：进档补拉一次，日常页打开就能看到「可收 N 块 / 还剩 N 分钟」。
    expect(called, contains('scene.gardenHandler.getGardenInfo'));
    expect(facts.garden, isNotNull);
    expect(facts.dungeonWing, isNotNull);
    expect(facts.dungeonWingCnt, isNull, reason: '该占位回包没有 cnt → 判不了');
    expect(facts.fetchedAt, isNotNull);
  });

  test('竞技场/斗宠**不再补读**面板（「本周已打」在进档整档里，P0 红线②不凭空多读）', () async {
    final called = <String>[];
    await fetchPanelFacts((route) async {
      called.add(route);
      return <String, Object?>{'code': 200};
    }, Logger());

    // 真服实测（2026-10-15）：getArenaInfo 回包**不带** everyWeekSetting.arenaSetting，
    // 补读它拿不到任何需要的东西 —— 撤销（计数取进档整档，见 arenaSettingSource）。
    expect(called, isNot(contains('scene.arenaHandler.getArenaInfo')));
    expect(called, isNot(contains('scene.petArenaHandler.getArenaInfo')));
    // 补读条数 = 官方 4 条 + 黑市 1 条 + 许愿池 1 条（#14）+ 天树王翼链 1 条（#15）
    // + 联盟药园 1 条（#19）。
    expect(called.length, kStartRequestRoutes.length + 4);
  });

  test('onResponse 只对成功回包触发（失败条不触发）', () async {
    final seen = <String>[];
    await fetchPanelFacts((route) async {
      if (route == 'scene.mailHandler.getAllMail') {
        return <String, Object?>{'code': 200};
      }
      if (route == 'scene.shopHandler.getMysteryShop') {
        throw StateError('活动未开');
      }
      return <String, Object?>{'code': 500, 'error': 'x'}; // 非 200 也不算成功
    }, Logger(), onResponse: (route, _) => seen.add(route));
    expect(seen, contains('scene.mailHandler.getAllMail'));
    expect(seen, isNot(contains('scene.shopHandler.getMysteryShop')));
    expect(seen,
        isNot(contains('scene.activityHandler.getDouble11Data'))); // code 500
  });

  test('没有邮件 → 0（「无邮件可领」）', () async {
    final facts = await fetchPanelFacts(
      (route) async => <String, Object?>{'code': 200, 'mails': <Object?>[]},
      Logger(),
    );
    expect(facts.mailCount, 0);
  });

  test('hasStudent：userdata 缺失 / 空 / 有内容', () {
    final f = PanelFacts();
    expect(f.hasStudent, isFalse);
    expect(f.apprenticeCount, isNull);
    f.apprentice = {
      'my': {'userdata': <String, Object?>{}},
    };
    expect(f.hasStudent, isFalse);
    f.apprentice = {
      'my': {
        'userdata': {'1': 'x'},
      },
    };
    expect(f.hasStudent, isTrue);
    expect(f.apprenticeCount, 1);
  });

  test('hasStudent：进档那条简单数据只有 apprenticeCnt（没有 userdata）', () {
    // 真号抓包：`{code, my:{isGiveLesson, apprenticeCnt}, master:{...}}`
    final f = PanelFacts()
      ..apprentice = <String, Object?>{
        'code': 200,
        'my': <String, Object?>{'isGiveLesson': false, 'apprenticeCnt': 3},
        'master': <String, Object?>{'isGiveLesson': true, 'apprenticeCnt': 0},
      };
    expect(f.apprenticeCount, 3);
    expect(f.hasStudent, isTrue); // 旧实现读 userdata → 这里会是 false（2026-10-27 修的 bug）

    f.apprentice = <String, Object?>{
      'my': <String, Object?>{'isGiveLesson': false, 'apprenticeCnt': 0},
    };
    expect(f.hasStudent, isFalse);
  });
}
