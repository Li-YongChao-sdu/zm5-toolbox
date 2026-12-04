import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/services/forum_signin_record.dart';
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/services/panel_facts.dart';
import 'package:zm5/tasks/daily_task.dart';
import 'package:zm5/tasks/service/daily_registry.dart';
import 'package:zm5/tasks/service/executability_engine.dart';
import 'package:zm5/tasks/service/rules/growth.dart';

/// 状态标签门槛（`rules/` 目录下的门槛规则）：可执行 / 已完成 / 不可执行（原因）。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final engine = ExecutabilityEngine(FunctionOpenCatalog());

  DailyTaskInfo task(String type, List<String> rules) => DailyTaskInfo(
        type: type,
        title: type,
        description: '',
        group: '测试',
        routes: const [],
        params: const [],
        executabilityRules: rules,
      );

  DailyContext ctx({
    Object? Function(String)? tables,
    Map<String, dynamic> everyDay = const {},
    Map<String, dynamic> everyWeek = const {},
    Map<String, dynamic>? monthCardData,
    DateTime? now,
    int vipLevel = 0,
    int spirit = 0,
    bool spiritKnown = true,
    bool inUnion = false,
    Object? shopBuy,
    PanelFacts? panel,
  }) =>
      DailyContext(
        slot: SlotInfo(index: 0),
        serverTime: now ?? DateTime(2026, 10, 11, 12),
        catalog: FunctionOpenCatalog(),
        questMap: const {},
        passedLevels: const {},
        monthCardData: monthCardData,
        liveness: 0,
        vipLevel: vipLevel,
        spirit: spirit,
        spiritKnown: spiritKnown,
        inUnion: inUnion,
        everyDay: everyDay,
        everyWeek: everyWeek,
        shopBuy: shopBuy,
        tables: tables,
        panel: panel,
      );

  group('活跃度 livenessReward', () {
    Object? livenessTable(String t) => t == 'LivenessReward'
        ? <String, Object?>{
            '1': <String, Object?>{
              'id': 1,
              'activePoint': 30,
              'livenessType': 0,
              'count': '5',
            },
          }
        : null;

    test('无档达标 → 待完成（黄）「活跃度还差 N 点」，详情给出各档进度', () {
      final c = ctx(tables: livenessTable, everyDay: const {'activePoint': 10});
      final t = task('liveness_reward', const ['livenessReward']);
      final rule = LivenessRewardRule();
      expect(rule.hasDetail(c, t), rule.fullDetail(c, t) != null,
          reason: '有有效档位 → 声明详情');
      final r = engine.evaluate(t, c);
      expect(r.pending, isTrue, reason: '第 4 态：还没做完，不是「做不了」');
      expect(r.stateWord, '待完成');
      expect(r.executable, isFalse);
      expect(r.completed, isFalse);
      expect(r.reasons, isEmpty, reason: '待完成不是「不可执行」，没有原因');
      expect(r.suffix, contains('活跃度还差 20 点'));
      // 结构化详情：summary = 当前活跃度；日档位一行「30 点 / 还差 20」（gap 色）。
      final detail = r.fullDetail;
      expect(detail, isNotNull);
      // summary 现在还会带「日/周各已领几档」（2026-10-25：一条任务同时管天礼包和周礼包）。
      expect(detail!.summary, startsWith('日 10 点 / 周 0 点'));
      expect(detail.summary, contains('日 0/1'));
      final day = detail.groups.single;
      expect(day.title, '日档位');
      expect(day.rows.single.label, '30 点');
      expect(day.rows.single.value, '还差 20');
      expect(day.rows.single.tone, DetailTone.gap);
    });

    test('详情：每档补该档奖励内容（门槛 + 奖励一起给）', () {
      Object? withReward(String t) => switch (t) {
            'LivenessReward' => <String, Object?>{
                '1': <String, Object?>{
                  'id': 1,
                  'activePoint': 30,
                  'livenessType': 0,
                  'count': '5;5',
                  'type': 'item;coin',
                  'subType': '101026001;holidayMoney',
                },
              },
            'Prop' => <String, Object?>{
                '101026001': <String, Object?>{'name': '宝石结晶'},
              },
            'ObjectType' => <String, Object?>{
                '54': <String, Object?>{
                  'type': 'coin',
                  'subType': 'holidayMoney',
                  'describe': '秋枫积分',
                },
              },
            _ => null,
          };
      final r = engine.evaluate(
        task('liveness_reward', const ['livenessReward']),
        ctx(tables: withReward, everyDay: const {'activePoint': 10}),
      );
      final row = r.fullDetail!.groups.single.rows.single;
      expect(row.label, '30 点 · 宝石结晶×5、秋枫积分+5');
      expect(row.value, '还差 20');
      expect(row.tone, DetailTone.gap);
    });

    test('达标可领 → 可执行，后缀「可领 N 档」，详情「可领」（claimable 色）', () {
      final r = engine.evaluate(
        task('liveness_reward', const ['livenessReward']),
        ctx(tables: livenessTable, everyDay: const {'activePoint': 90}),
      );
      expect(r.executable, isTrue, reason: r.reasons.join(';'));
      expect(r.completed, isFalse);
      expect(r.suffix, '可领 1 档');
      final row = r.fullDetail!.groups.single.rows.single;
      expect(row.value, '可领');
      expect(row.tone, DetailTone.claimable);
    });

    test('今日领过 → 已完成（无后缀），详情该档「已领」（done 色）', () {
      final r = engine.evaluate(
        task('liveness_reward', const ['livenessReward']),
        ctx(tables: livenessTable, everyDay: const {
          'activePoint': 90,
          'livenessReward': <String, Object?>{'1': true},
        }),
      );
      expect(r.completed, isTrue);
      expect(r.reasons, isEmpty);
      expect(r.suffix, isEmpty, reason: '已完成态不给后缀 → 只显示「已完成」');
      final row = r.fullDetail!.groups.single.rows.single;
      expect(row.value, '已领');
      expect(row.tone, DetailTone.done);
    });
  });

  group('抽卡免费 lotteryFree', () {
    Object? mclTable(String t) => t == 'MonsterCardLottery'
        ? <String, Object?>{
            '1': <String, Object?>{'id': '1', 'vipFreeNum': '0;1;1'},
          }
        : null;

    test('VIP0 额度 0 → 不可执行「VIP1 才有免费次数」', () {
      final r = engine.evaluate(
        task('monster_card_lottery', const ['lotteryFree']),
        ctx(tables: mclTable, vipLevel: 0),
      );
      expect(r.executable, isFalse);
      expect(r.completed, isFalse);
      expect(r.reasons.single, 'VIP1 才有免费次数');
    });

    test('表里没有任何正数额度 → 兜底「无免费次数」', () {
      final r = engine.evaluate(
        task('monster_card_lottery', const ['lotteryFree']),
        ctx(
          tables: (t) => t == 'MonsterCardLottery'
              ? <String, Object?>{
                  '1': <String, Object?>{'id': '1', 'vipFreeNum': '0;0;0'},
                }
              : null,
          vipLevel: 1,
        ),
      );
      expect(r.executable, isFalse);
      expect(r.completed, isFalse);
      expect(r.reasons.single, '无免费次数');
    });

    test('VIP1 额度 1、未用 → 可执行', () {
      final r = engine.evaluate(
        task('monster_card_lottery', const ['lotteryFree']),
        ctx(tables: mclTable, vipLevel: 1),
      );
      expect(r.executable, isTrue, reason: r.reasons.join(';'));
      expect(r.completed, isFalse);
    });

    test('额度 1、已用 1 → 已完成', () {
      final r = engine.evaluate(
        task('monster_card_lottery', const ['lotteryFree']),
        ctx(tables: mclTable, vipLevel: 1, everyDay: const {
          'monsterCardLottery': <String, Object?>{'freeNum_1': 1},
        }),
      );
      expect(r.completed, isTrue);
      expect(r.reasons, isEmpty);
    });

    test('聚灵：VIP6 额度 1、未用 → 可执行', () {
      final r = engine.evaluate(
        task('pet_elf_lottery', const ['lotteryFree']),
        ctx(
          vipLevel: 6,
          tables: (t) => t == 'PetElfLottery'
              ? <String, Object?>{
                  '1': <String, Object?>{'id': '1', 'vipFreeNum': '0;0;0;0;0;0;1;1;1'},
                }
              : null,
        ),
      );
      expect(r.executable, isTrue, reason: r.reasons.join(';'));
    });
  });

  group('月卡 monthCard', () {
    final now = DateTime(2026, 10, 11, 12);
    // `expiredTime` 是**毫秒**时间戳（官方 `Game.as` / `DateModelManager.getRemainDay`）。
    final ms = now.millisecondsSinceEpoch;

    test('没卡 → 不可执行「未购买月卡」', () {
      final r = engine.evaluate(
        task('month_card', const ['monthCard']),
        ctx(now: now, monthCardData: const {}),
      );
      expect(r.executable, isFalse);
      expect(r.reasons.single, '未购买月卡');
    });

    test('卡都过期 → 不可执行「月卡已过期」', () {
      final r = engine.evaluate(
        task('month_card', const ['monthCard']),
        ctx(now: now, monthCardData: {
          '1': <String, Object?>{'expiredTime': ms - 1},
        }),
      );
      expect(r.executable, isFalse);
      expect(r.reasons.single, '月卡已过期');
    });

    test('有卡今日未领 → 可执行；后缀「距到期 N 天」（毫秒换算）', () {
      final r = engine.evaluate(
        task('month_card', const ['monthCard', 'monthCardDetail']),
        ctx(now: now, monthCardData: {
          '1': <String, Object?>{'expiredTime': ms + 2 * 86400000},
        }),
      );
      expect(r.executable, isTrue, reason: r.reasons.join(';'));
      expect(r.completed, isFalse);
      expect(r.suffix, '距到期 2 天',
          reason: '原来把毫秒当秒 → 会算出「距到期 2000 多万天」的天量');
    });

    test('今日已领（history 含官方不补零日期）→ 已完成', () {
      final r = engine.evaluate(
        task('month_card', const ['monthCard']),
        ctx(now: now, monthCardData: {
          '1': <String, Object?>{
            'expiredTime': ms + 86400000,
            'history': <String, Object?>{'2026/10/11': true},
          },
        }),
      );
      expect(r.completed, isTrue);
      expect(r.reasons, isEmpty);
    });
  });

  group('邮件 mailEmpty', () {
    test('无邮件 → 不可执行「无邮件可领」', () {
      final p = PanelFacts()..mail = {'mails': <Object?>[]};
      final r = engine.evaluate(
        task('mail', const ['mailEmpty']),
        ctx(panel: p),
      );
      expect(r.executable, isFalse);
      expect(r.reasons.single, '无邮件可领');
    });

    test('有带附件的邮件 → 可执行', () {
      final p = PanelFacts()
        ..mail = {
          'mails': [
            {'id': 1, 'subType': 'item'},
          ],
        };
      final r = engine.evaluate(
        task('mail', const ['mailEmpty']),
        ctx(panel: p),
      );
      expect(r.executable, isTrue, reason: r.reasons.join(';'));
    });

    test('只有无附件邮件 → 不可执行（跑也领不到）', () {
      final p = PanelFacts()
        ..mail = {
          'mails': [
            {'id': 1, 'subType': ''},
          ],
        };
      final r = engine.evaluate(
        task('mail', const ['mailEmpty']),
        ctx(panel: p),
      );
      expect(r.executable, isFalse);
      expect(r.reasons.single, '无邮件可领');
    });

    test('没进档（无 panel）→ 不拦', () {
      final r = engine.evaluate(task('mail', const ['mailEmpty']), ctx());
      expect(r.executable, isTrue);
    });
  });

  group('黑市 blackMarket（启动查询到的摊位）', () {
    Object? bmTables(String t) => switch (t) {
          // `Common` 真实形状是单行表 `{"1": {...}}`（W-01：以前 stub 成扁平表，
          // 把「少读一层」的 bug 掩盖了，`blackMarketActivityId` 恒 -1）。
          'Common' => <String, Object?>{
              '1': <String, Object?>{'blackMarketActivityId': '-1'},
            },
          'VIP' => <String, Object?>{
              '0': <String, Object?>{'freeblackMarketNum': 1},
            },
          'BlackMarket' => <String, Object?>{
              '201001': <String, Object?>{
                'consume_subType': 'spirit',
                'consume_count': '20000',
              },
            },
          _ => null,
        };
    PanelFacts panel(Map<String, Object?> data) =>
        PanelFacts()..blackMarket = <String, Object?>{
          'code': 200,
          'blackMarket': <String, Object?>{'data': data},
        };

    test('买得起 → 可执行（提示可买档数）', () {
      final r = engine.evaluate(
        task('black_market', const ['blackMarket']),
        ctx(tables: bmTables, spirit: 100000,
            panel: panel(<String, Object?>{'201001': 0})),
      );
      expect(r.executable, isTrue, reason: r.reasons.join(';'));
      expect(r.suffix, contains('项可买'));
    });

    test('灵魂不够 → 待完成（黄）「灵魂不足（需 N）」，不是红色不可执行', () {
      final r = engine.evaluate(
        task('black_market', const ['blackMarket']),
        ctx(tables: bmTables, spirit: 0,
            panel: panel(<String, Object?>{'201001': 0})),
      );
      expect(r.executable, isFalse);
      expect(r.completed, isFalse);
      expect(r.pending, isTrue);
      expect(r.stateWord, '待完成');
      expect(r.reasons, isEmpty, reason: '待完成不是「不可执行」，没有原因');
      expect(r.suffix, '灵魂不足（需 20000）');
    });

    test('无货但有免费刷新 → 可执行（提示还有几次）', () {
      final r = engine.evaluate(
        task('black_market', const ['blackMarket']),
        ctx(tables: bmTables, spirit: 100000,
            panel: panel(const <String, Object?>{})),
      );
      expect(r.executable, isTrue, reason: r.reasons.join(';'));
      expect(r.suffix, '1次免费刷新', reason: '0 项可买不值得占字，只报免费次数');
    });

    test('无货且无免费刷新 → 不可执行', () {
      final r = engine.evaluate(
        task('black_market', const ['blackMarket']),
        ctx(
          tables: (t) => switch (t) {
            'Common' => <String, Object?>{
                '1': <String, Object?>{'blackMarketActivityId': '-1'},
              },
            'VIP' => <String, Object?>{
                '0': <String, Object?>{'freeblackMarketNum': 0},
              },
            'BlackMarket' => <String, Object?>{},
            _ => null,
          },
          // 官方键名是**小写 b** 的 `freeblackMarketNum`（`VipModelManager.setVipCount`）。
          everyDay: const {'freeblackMarketNum': 0},
          panel: panel(const <String, Object?>{}),
        ),
      );
      expect(r.executable, isFalse);
      expect(r.reasons.single, contains('无货且无免费刷新'));
    });

    test('免费刷新已用完（小写键 everyDaySetting）→ 不可执行、后缀不谎报「还有 N 次」', () {
      final r = engine.evaluate(
        task('black_market', const ['blackMarket']),
        ctx(
          tables: (t) => switch (t) {
            'Common' => <String, Object?>{
                '1': <String, Object?>{'blackMarketActivityId': '-1'},
              },
            'VIP' => <String, Object?>{
                '0': <String, Object?>{'freeblackMarketNum': 2},
              },
            'BlackMarket' => <String, Object?>{},
            _ => null,
          },
          // 用**小写键**记「已用 2 次」= 免费额度已耗尽。原来读大写 B 恒当 0 次已用
          // → 芯片谎报「暂无可买，还有 2 次免费刷新」，真去刷新时服务端说你没次数了。
          everyDay: const {'freeblackMarketNum': 2},
          panel: panel(const <String, Object?>{}),
        ),
      );
      expect(r.executable, isFalse);
      expect(r.suffix, '无货且无免费刷新',
          reason: '免费次数用完，后缀应给「不可执行」的原因，不该有「还有 N 次」');
    });

    test('还有免费刷新：后缀是真实剩余（小写键 everyDaySetting）', () {
      final r = engine.evaluate(
        task('black_market', const ['blackMarket']),
        ctx(
          tables: (t) => switch (t) {
            'Common' => <String, Object?>{
                '1': <String, Object?>{'blackMarketActivityId': '-1'},
              },
            'VIP' => <String, Object?>{
                '0': <String, Object?>{'freeblackMarketNum': 2},
              },
            'BlackMarket' => <String, Object?>{},
            _ => null,
          },
          everyDay: const {'freeblackMarketNum': 1}, // 额度 2、已用 1 → 剩 1
          panel: panel(const <String, Object?>{}),
        ),
      );
      expect(r.executable, isTrue, reason: r.reasons.join(';'));
      expect(r.suffix, '1次免费刷新',
          reason: '读不到已用次数（大写键 bug）会说「还有 2 次」，与真实剩余不符');
    });

    // 用户 2026-10-22 拍板的口径：两段各自只在有内容时出现。
    test('可买 > 0、免费刷新为 0 → 后缀恰好「1项可买」，不提刷新', () {
      final r = engine.evaluate(
        task('black_market', const ['blackMarket']),
        ctx(
          tables: bmTables, // VIP0 额度 1
          everyDay: const {'freeblackMarketNum': 1}, // 已用 1 → 剩 0
          spirit: 100000,
          panel: panel(<String, Object?>{'201001': 0}),
        ),
      );
      expect(r.executable, isTrue, reason: r.reasons.join(';'));
      expect(r.suffix, '1项可买');
      expect(r.suffix, isNot(contains('刷新')),
          reason: '没有免费刷新就整段不提，别写「0次免费刷新」');
    });

    test('可买 > 0 且有免费刷新 → 后缀恰好「1项可买 · 1次免费刷新」', () {
      final r = engine.evaluate(
        task('black_market', const ['blackMarket']),
        ctx(
          tables: bmTables, // VIP0 额度 1
          everyDay: const {}, // 今天没刷过 → 剩 1
          spirit: 100000,
          panel: panel(<String, Object?>{'201001': 0}),
        ),
      );
      expect(r.executable, isTrue, reason: r.reasons.join(';'));
      expect(r.suffix, '1项可买 · 1次免费刷新',
          reason: '数字与量词之间不留空格，两段之间用「 · 」连');
    });
  });

  group('VIP 每日礼包 vipGift', () {
    Object? vipTable(String t) => t == 'VIP'
        ? <String, Object?>{
            '3': <String, Object?>{'id': 3, 'giftBagId': 3, 'vipGiftBagId': 10},
          }
        : null;

    test('未开通 VIP → 不可执行「未开通 VIP」', () {
      final r = engine.evaluate(
        task('vip_daily_gift', const ['vipGift']),
        ctx(tables: vipTable, vipLevel: 0),
      );
      expect(r.executable, isFalse);
      expect(r.reasons.single, '未开通 VIP');
    });

    test('VIP3 未领 → 可执行（提示 VIP3 每日礼包）', () {
      final r = engine.evaluate(
        task('vip_daily_gift', const ['vipGift']),
        ctx(tables: vipTable, vipLevel: 3),
      );
      expect(r.executable, isTrue, reason: r.reasons.join(';'));
      expect(r.completed, isFalse);
      expect(r.suffix, contains('VIP3'));
    });

    test('VIP3 今日已领 → 已完成', () {
      final r = engine.evaluate(
        task('vip_daily_gift', const ['vipGift']),
        ctx(tables: vipTable, vipLevel: 3, everyDay: const {
          'gift': <String, Object?>{'3': '3'},
        }),
      );
      expect(r.completed, isTrue);
      expect(r.reasons, isEmpty);
    });
  });

  group('联盟 inUnion', () {
    test('不在联盟 → 不可执行「未加入联盟」', () {
      final r = engine.evaluate(
        task('union_devote', const ['inUnion']),
        ctx(inUnion: false),
      );
      expect(r.executable, isFalse);
      expect(r.reasons.single, '未加入联盟');
    });

    test('在联盟 → 不拦', () {
      final r = engine.evaluate(
        task('union_devote', const ['inUnion']),
        ctx(inUnion: true),
      );
      expect(r.executable, isTrue, reason: r.reasons.join(';'));
    });
  });

  group('注册表：联盟贡献必须挂上 inUnion（回归 test2 误显「可执行」）', () {
    test('dailyTaskRegistry[union_devote] 含 inUnion → 未入盟判「不可执行」', () {
      final info = dailyTaskRegistry['union_devote']!();
      expect(info.executabilityRules, contains('inUnion'));
      final r = engine.evaluate(info, ctx(inUnion: false));
      expect(r.executable, isFalse);
      expect(r.stateWord, '不可执行');
      expect(r.reasons, contains('未加入联盟'));
    });

    test('在联盟 → 不因 inUnion 被拦（可执行）', () {
      final info = dailyTaskRegistry['union_devote']!();
      final r = engine.evaluate(info, ctx(inUnion: true));
      expect(r.executable, isTrue, reason: r.reasons.join(';'));
    });
  });

  group('限时商店 limitShop（GlobalBuy 买满 → 已完成）', () {
    // 上架窗口含 `ctx` 默认时间（2026-10-11 12:00）。
    // **表键（90000001）故意 ≠ 行 id（45000001）**：服务端的商品 id = **配置表的键**
    // （真服探针定案，见 `limit_shop.dart` 文件头），存档的已购次数也按表键记；
    // 代码若误用行 id 就查不到次数。
    Object? gbTables(String t) => t == 'GlobalBuy'
        ? <String, Object?>{
            '90000001': <String, Object?>{
              'id': 45000001,
              'type': 1,
              'consume_subType': 'spirit',
              'consume_count': 1000,
              'purchaseMaxNum': 1,
              'sell_subType': '50650505',
              'sell_count': '1',
              'previewTime': '2026/10/9-00:00:00',
              'underTime': '2026/10/16-23:59:59',
            },
          }
        : null;

    test('当前窗口灵魂档未买满 + 灵魂够 → 可执行，详情「已买 0/1 档」', () {
      final r = engine.evaluate(
        task('limit_shop', const ['limitShop']),
        ctx(tables: gbTables, spirit: 100000),
      );
      expect(r.executable, isTrue, reason: r.reasons.join(';'));
      expect(r.completed, isFalse);
      expect(r.suffix, contains('已买 0/1 档'));
    });

    test('全买不起 → 待完成（黄）「灵魂不足（需 N）」，不是红色不可执行', () {
      final r = engine.evaluate(
        task('limit_shop', const ['limitShop']),
        ctx(tables: gbTables, spirit: 0),
      );
      expect(r.executable, isFalse);
      expect(r.completed, isFalse);
      expect(r.pending, isTrue);
      expect(r.stateWord, '待完成');
      expect(r.reasons, isEmpty);
      expect(r.suffix, '灵魂不足（需 1000）');
    });

    test('部分买得起 → 可执行，后缀「已买 M/N 档 · 可买 K 档」', () {
      Object? two(String t) => t == 'GlobalBuy'
          ? <String, Object?>{
              '90000001': <String, Object?>{
                'id': 45000001,
                'type': 1,
                'consume_subType': 'spirit',
                'consume_count': 100,
                'purchaseMaxNum': 1,
                'previewTime': '2026/10/9-00:00:00',
                'shelfTime': '2026/10/9-00:00:00',
                'underTime': '2026/10/16-23:59:59',
              },
              '90000002': <String, Object?>{
                'id': 45000002,
                'type': 1,
                'consume_subType': 'spirit',
                'consume_count': 1000,
                'purchaseMaxNum': 1,
                'previewTime': '2026/10/9-00:00:00',
                'shelfTime': '2026/10/9-00:00:00',
                'underTime': '2026/10/16-23:59:59',
              },
            }
          : null;
      final r = engine.evaluate(
        task('limit_shop', const ['limitShop']),
        ctx(tables: two, spirit: 500),
      );
      expect(r.executable, isTrue, reason: r.reasons.join(';'));
      expect(r.pending, isFalse);
      expect(r.suffix, '已买 0/2 档 · 可买 1 档');
    });

    test('灵魂未知（存档没有 spirit）→ 不报「灵魂不足」', () {
      final r = engine.evaluate(
        task('limit_shop', const ['limitShop']),
        ctx(tables: gbTables, spirit: 0, spiritKnown: false),
      );
      expect(r.pending, isFalse, reason: '不能拿未知余额当「确实 0 灵魂」');
      expect(r.executable, isTrue);
      expect(r.suffix, contains('已买 0/1 档'));
    });

    test('预告期（还没开卖）灵魂不够也不报「灵魂不足」', () {
      final r = engine.evaluate(
        task('limit_shop', const ['limitShop']),
        ctx(
          tables: (t) => t == 'GlobalBuy'
              ? <String, Object?>{
                  '90000001': <String, Object?>{
                    'id': 45000001,
                    'type': 1,
                    'consume_subType': 'spirit',
                    'consume_count': 1000,
                    'purchaseMaxNum': 1,
                    'previewTime': '2026/10/9-00:00:00',
                    'shelfTime': '2026/10/20-00:00:00',
                    'underTime': '2026/10/31-23:59:59',
                  },
                }
              : null,
          spirit: 0,
        ),
      );
      expect(r.pending, isFalse, reason: '预告期不参与“买不起”判断');
      expect(r.executable, isTrue);
      expect(r.suffix, contains('已买 0/1 档'));
    });

    test('买满（everyWeek.shopBuyCount 按表键）→ 已完成', () {
      final r = engine.evaluate(
        task('limit_shop', const ['limitShop']),
        ctx(tables: gbTables, everyWeek: const {
          'shopBuyCount': <String, Object?>{
            '90000001': <String, Object?>{'buyCount': 1},
          },
        }),
      );
      expect(r.completed, isTrue);
      expect(r.reasons, isEmpty);
      expect(r.suffix, contains('已买 1/1 档'));
    });

    test('买满（everyDay.shopBuyCount 按表键）→ 已完成', () {
      final r = engine.evaluate(
        task('limit_shop', const ['limitShop']),
        ctx(tables: gbTables, everyDay: const {
          'shopBuyCount': <String, Object?>{
            '90000001': <String, Object?>{'buyCount': 1},
          },
        }),
      );
      expect(r.completed, isTrue);
      expect(r.reasons, isEmpty);
    });

    test('买满（已购次数只落在 info.shop 桶，week/day 皆空）→ 已完成', () {
      // 真服实测（2026-10-14，`probe_limit_shop.dart` dump 进档 info）：限时档的
      // 已购次数**只在** `info.shop[id].buyCount` 里（`90003972`/`91000659`
      // → `{buyCount:1}`）；`everyDaySetting.shopBuyCount` 是 `null`、
      // `everyWeekSetting.shopBuyCount` 是 `{}`。官方 `ShopMallManager.getShopLimitNumById`
      // 三级取 week→day→forever，**只读 week/day 会恒判「没买过」→ 状态永远「可执行」**。
      final r = engine.evaluate(
        task('limit_shop', const ['limitShop']),
        ctx(
          tables: gbTables,
          // week/day 两桶皆空（默认），次数只在 shopBuy 桶。
          shopBuy: const <String, Object?>{
            '90000001': <String, Object?>{'buyCount': 1},
          },
        ),
      );
      expect(r.completed, isTrue);
      expect(r.reasons, isEmpty);
      expect(r.suffix, contains('已买 1/1 档'));
    });

    test('三桶取最大：week/day 空、只有 info.shop 有次数也照样认买满', () {
      final r = engine.evaluate(
        task('limit_shop', const ['limitShop']),
        ctx(
          tables: gbTables,
          everyWeek: const <String, Object?>{'shopBuyCount': <String, Object?>{}},
          everyDay: const <String, Object?>{
            'shopBuyCount': <String, Object?>{},
          },
          shopBuy: const <String, Object?>{
            '90000001': <String, Object?>{'buyCount': 1},
          },
        ),
      );
      expect(r.completed, isTrue);
      expect(r.suffix, contains('已买 1/1 档'));
    });

    test('配置表缺 → 不判（不谎报已完成）', () {
      final r = engine.evaluate(
        task('speed_grow_shop', const ['limitShop']),
        ctx(tables: (t) => null),
      );
      expect(r.completed, isFalse);
      expect(r.suffix, isEmpty);
    });

    test('无上限的档 → 不判（不谎报已完成）', () {
      final r = engine.evaluate(
        task('speed_grow_shop', const ['limitShop']),
        ctx(
          tables: (t) => t == 'GlobalBuy'
              ? <String, Object?>{
                  '90000002': <String, Object?>{
                    'id': 90000002,
                    'type': 2,
                    'consume_subType': 'spirit',
                    'consume_count': 1000,
                    'purchaseMaxNum': 0,
                    'previewTime': '2026/10/9-00:00:00',
                    'underTime': '2026/10/16-23:59:59',
                  },
                }
              : null,
        ),
      );
      expect(r.completed, isFalse);
      expect(r.suffix, isEmpty);
    });

    test('窗口内没有上架的灵魂档 → 不可执行「今日无货」', () {
      final r = engine.evaluate(
        task('limit_shop', const ['limitShop']),
        // 有表，但窗口里没有 type=1 的灵魂档（这里给一条不在窗口内的行）。
        ctx(
          tables: (t) => t == 'GlobalBuy'
              ? <String, Object?>{
                  '90000003': <String, Object?>{
                    'id': 45000003,
                    'type': 1,
                    'consume_subType': 'spirit',
                    'consume_count': 1000,
                    'purchaseMaxNum': 1,
                    'previewTime': '2026/1/1-00:00:00',
                    'underTime': '2026/1/2-00:00:00',
                  },
                }
              : null,
        ),
      );
      expect(r.executable, isFalse);
      expect(r.reasons.single, '今日无货');
      expect(r.suffix, '今日无货');
    });
  });

  group('论坛群组签到 forumSignin（方案 B：读本机当日记录）', () {
    final now = DateTime(2026, 10, 14, 12);

    DailyContext ctxWith({
      required bool hasWebLogin,
      String? accountId,
      ForumSigninRecord? record,
    }) =>
        DailyContext(
          slot: SlotInfo(index: 0),
          serverTime: now,
          catalog: FunctionOpenCatalog(),
          questMap: const {},
          passedLevels: const {},
          monthCardData: null,
          liveness: 0,
          accountId: accountId,
          hasWebLogin: hasWebLogin,
          forumSigninRecord: record,
        );

    test('没有网页登录态 → 不可执行「网页未登录」', () {
      final r = engine.evaluate(
        task('forum_signin', const ['forumSignin']),
        ctxWith(hasWebLogin: false, accountId: 'acc1'),
      );
      expect(r.executable, isFalse);
      expect(r.reasons.single, '网页未登录');
    });

    test('有登录态、今天没记录 → 可执行（无后缀）', () {
      final r = engine.evaluate(
        task('forum_signin', const ['forumSignin']),
        ctxWith(hasWebLogin: true, accountId: 'acc1'),
      );
      expect(r.executable, isTrue, reason: r.reasons.join(';'));
      expect(r.completed, isFalse);
      expect(r.suffix, isEmpty);
    });

    test('当日记录里今天已签 → 已完成，后缀「连续 N 天」', () async {
      final rec = ForumSigninRecord();
      await rec.mark(
        accountId: 'acc1',
        date: now,
        continueDay: 6,
        totalDays: 9,
      );
      final r = engine.evaluate(
        task('forum_signin', const ['forumSignin']),
        ctxWith(hasWebLogin: true, accountId: 'acc1', record: rec),
      );
      expect(r.completed, isTrue);
      expect(r.reasons, isEmpty);
      expect(r.suffix, '连续 6 天');
    });

    test('记录是别的账号 / 别的日期 → 不算今天已签', () async {
      final rec = ForumSigninRecord();
      await rec.mark(
        accountId: 'acc2',
        date: now,
        continueDay: 6,
        totalDays: 9,
      );
      final r = engine.evaluate(
        task('forum_signin', const ['forumSignin']),
        ctxWith(hasWebLogin: true, accountId: 'acc1', record: rec),
      );
      expect(r.completed, isFalse);
    });
  });
}
