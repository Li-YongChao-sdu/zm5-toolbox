import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/tasks/gain_log.dart';

/// 「获得物」文案：任务日志规则（见 `docs/STYLE.md` §9）的落地工具。
void main() {
  String? name(String id) => switch (id) {
        '101002004' => '血荆棘',
        '101003004' => '雷源珠',
        _ => null,
      };

  test('formatGains：道具用名字×数量，币/经验类合并成 +N', () {
    expect(
      formatGains(<String, int>{
        'item|101002004': 3,
        'item|101003004': 2,
        'coin|spirit': 500,
        'coin|exp': 1844,
        'petAttr|petEXP': 1128,
      }, itemName: name),
      '血荆棘×3、雷源珠×2、灵魂+500、经验+1844、宠物经验+1128',
    );
    expect(formatGains(<String, int>{}), isNull);
    // 查不到名字就退回 id
    expect(formatGains(<String, int>{'item|999': 1}, itemName: name), '999×1');
  });

  test('formatGains：内置映射查不到的币种用 itemName（ObjectType）兜底，兜底也查不到退回裸 id', () {
    String? coin(String id) => id == 'arenaMoney' ? '擂台币' : name(id);
    expect(
      formatGains(<String, int>{'coin|arenaMoney': 100, 'coin|spirit': 5},
          itemName: coin),
      '擂台币+100、灵魂+5',
    );
    expect(
      formatGains(<String, int>{'coin|unknownCoin': 1}, itemName: name),
      'unknownCoin+1',
    );
  });

  test('formatIdCounts：id→数量（一键同步 moved），按数量降序、超 4 种折「等 N 种」', () {
    expect(
      formatIdCounts(<String, int>{'101002004': 20, '101003004': 5},
          itemName: name),
      '血荆棘×20、雷源珠×5',
    );
    expect(formatIdCounts(<String, int>{'999': 1}, itemName: name), '999×1');
    expect(formatIdCounts(<String, int>{}), isNull);
    expect(
      formatIdCounts(<String, int>{
        'a': 1,
        'b': 1,
        'c': 1,
        'd': 1,
        'e': 1,
      }, itemName: name),
      'a×1、b×1、c×1、d×1、等 5 种',
    );
  });

  test('gainsOfResponse：认 give/items/rewardItems，且不认 drops/drop', () {
    expect(
      gainsOfResponse(<String, Object?>{
        'give': <Object?>[
          <String, Object?>{'type': 'item', 'subType': '101002004', 'count': 2},
          <String, Object?>{'type': 'coin', 'subType': 'spirit', 'count': 30},
        ],
      }, itemName: name),
      '血荆棘×2、灵魂+30',
    );
    expect(
      gainsOfResponse(<String, Object?>{
        'items': <Object?>[
          <String, Object?>{'itemId': '101003004', 'count': 1},
        ],
      }, itemName: name),
      '雷源珠×1',
    );
    // 掉落清单（还没领）**不算**获得
    expect(
      gainsOfResponse(<String, Object?>{
        'drops': <Object?>[
          <String, Object?>{'type': 'item', 'subType': '101002004', 'count': 9},
        ],
        'drop': <Object?>[
          <String, Object?>{'type': 'item', 'subType': '101002004', 'count': 9},
        ],
      }, itemName: name),
      isNull,
    );
    // 空/形状不像/非 map → null（保守，不乱报）
    expect(gainsOfResponse(null), isNull);
    expect(gainsOfResponse(<String, Object?>{'give': <Object?>[]}), isNull);
    expect(gainsOfResponse(<String, Object?>{'give': <Object?>['x']}), isNull);
    expect(gainsOfResponse(<String, Object?>{'code': 200}), isNull);
  });

  // 「领取有没有生效」只能看回包（用户 2026-10-25：不要拿存档反推）：
  // 200 却一条奖励都没回 = 领取没生效 → 任务报失败 → 后台条目暂停标红。
  group('responseGaveReward / ClaimTally：按回包判「领取生效没」', () {
    test('有 give 就算回奖（buff 这种解析不出名字的也算）', () {
      expect(
        responseGaveReward(<String, Object?>{
          'code': 200,
          'give': <Object?>[
            <String, Object?>{'type': 'buff', 'subType': 'b1', 'count': 1},
          ],
        }),
        isTrue,
      );
      expect(
        responseGaveReward(<String, Object?>{
          'code': 200,
          'items': <Object?>[
            <String, Object?>{'type': 'item', 'subType': 1, 'count': 1},
          ],
        }),
        isTrue,
      );
    });

    test('200 但没 give / 非 200 → 没回奖', () {
      expect(responseGaveReward(<String, Object?>{'code': 200}), isFalse);
      expect(
        responseGaveReward(<String, Object?>{'code': 200, 'give': <Object?>[]}),
        isFalse,
      );
      expect(
        responseGaveReward(<String, Object?>{
          'code': 500,
          'give': <Object?>[
            <String, Object?>{'type': 'item', 'subType': 1, 'count': 1},
          ],
        }),
        isFalse,
        reason: '非 200 一律不算回奖（官方总闸：失败回包不动镜像）',
      );
    });

    test('一条都没回 = allSilent；部分回 = partlySilent', () {
      final silent = ClaimTally()
        ..add(<String, Object?>{'code': 200})
        ..add(<String, Object?>{'code': 200});
      expect(silent.sent, 2);
      expect(silent.gave, 0);
      expect(silent.allSilent, isTrue);
      expect(silent.partlySilent, isFalse);

      final partly = ClaimTally()
        ..add(<String, Object?>{'code': 200})
        ..add(<String, Object?>{
          'code': 200,
          'give': <Object?>[
            <String, Object?>{'type': 'coin', 'subType': 'spirit', 'count': 10},
          ],
        });
      expect(partly.allSilent, isFalse);
      expect(partly.partlySilent, isTrue);

      // 奖励记在别的字段（采集的 collectData）时由调用方显式说明。
      final inBody = ClaimTally()
        ..add(<String, Object?>{'code': 200, 'collectData': <String, Object?>{}},
            rewardInBody: true);
      expect(inBody.allSilent, isFalse);
    });

    test('没发过领取 → 两个都 false（别把「没领」当失败）', () {
      final t = ClaimTally();
      expect(t.allSilent, isFalse);
      expect(t.partlySilent, isFalse);
    });
  });

  // 云梯落点奖励只在 `operate[].give` 里（官方 CloudLadderProxy 逐条发
  // CMD_GIVE_ITEM），顶层 give 是空的 —— 不认就整步奖励都不显示。
  test('operate[].give 也算「获得了什么」', () {
    final resp = <String, Object?>{
      'code': 200,
      'operate': [
        {
          'start': 1,
          'endPos': 2,
          'give': [
            {'type': 'item', 'subType': '101002004', 'count': 3},
          ],
        },
      ],
    };
    expect(gainsOfResponseEntries(resp)['item|101002004'], 3);
    expect(responseGaveReward(resp), isTrue);
  });
}
