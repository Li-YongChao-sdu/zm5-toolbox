import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/tasks/reward_text.dart';

/// 奖励内容解析（`Reward` / `LivenessReward` 行 → 「道具名×N、币+N」）。
/// 三处详情（龙宫寻宝 / 周末在线 / 活跃度）共用这一份。
void main() {
  final propTable = <String, Object?>{
    '101026001': <String, Object?>{'name': '宝石结晶'},
    '101051001': <String, Object?>{'name': '普通聚灵珠'},
    '101037001': <String, Object?>{'name': '速通水晶'},
    '101022042': <String, Object?>{'name': '龙珠'},
  };
  final buffTable = <String, Object?>{
    '101021': <String, Object?>{'name': '在线奖励掉宝率'},
  };
  final objectType = <String, Object?>{
    '54': <String, Object?>{
      'type': 'coin',
      'subType': 'holidayMoney',
      'describe': '秋枫积分',
    },
  };
  Object? pick(String t) => switch (t) {
        'Prop' => propTable,
        'BuffScene' => buffTable,
        'ObjectType' => objectType,
        _ => null,
      };

  test('分号分组 + 逗号并列 → 逐项展开（币用 +N、道具用 ×N）', () {
    final text = rewardText(
      const <String, Object?>{
        'type': 'item;coin',
        'subType': '101026001,101051001,101037001;holidayMoney',
        'count': '10,1,1;5',
      },
      tables: pick,
    );
    expect(text, '宝石结晶×10、普通聚灵珠×1、速通水晶×1、秋枫积分+5');
  });

  test('itemName（PropsCatalog）优先于配置表', () {
    final text = rewardText(
      const <String, Object?>{'type': 'item', 'subType': '101022042', 'count': '2'},
      itemName: (id) => id == '101022042' ? '龙珠（改名后）' : null,
      tables: pick,
    );
    expect(text, '龙珠（改名后）×2');
  });

  test('buff 型 subType 走 BuffScene 表取名字', () {
    final text = rewardText(
      const <String, Object?>{
        'type': 'buff',
        'subType': '101021',
        'count': '1',
      },
      tables: pick,
    );
    expect(text, '在线奖励掉宝率×1');
  });

  test('名字认不出 → 退回 id 原样（不编）；币认不出 → 退回 subType', () {
    final text = rewardText(
      const <String, Object?>{
        'type': 'item;coin',
        'subType': '999999999;unknownMoney',
        'count': '3;7',
      },
      tables: pick,
    );
    expect(text, '999999999×3、unknownMoney+7');
  });

  test('缺表 → 仍能展开（名字退回 id）', () {
    final text = rewardText(
      const <String, Object?>{'type': 'item', 'subType': '101022042', 'count': '2'},
    );
    expect(text, '101022042×2');
  });

  test('rewardTextById：读取 Reward[rewardId]；缺表 / 缺行 → null（不编）', () {
    final rewardTable = <String, Object?>{
      '10862': <String, Object?>{'type': 'item', 'subType': '101022042', 'count': '2'},
    };
    expect(rewardTextById(rewardTable, 10862, tables: pick), '龙珠×2');
    expect(rewardTextById(rewardTable, 99999, tables: pick), isNull, reason: '缺行');
    expect(rewardTextById(null, 10862, tables: pick), isNull, reason: '缺表');
    expect(rewardTextById(rewardTable, null, tables: pick), isNull, reason: '无 rewardId');
  });

  test('形状不对 / 无 subType / 空 → null（不编）', () {
    expect(rewardText(null), isNull);
    expect(rewardText('x'), isNull);
    expect(rewardText(const <String, Object?>{'type': 'item'}), isNull);
    expect(
      rewardText(const <String, Object?>{'type': 'item', 'subType': '', 'count': '1'}),
      isNull,
    );
  });

  test('rewardItemName：Prop 名优先，其次 BuffScene 名；都认不出 → null（不编）', () {
    expect(
      rewardItemName('101022042', tables: pick),
      '龙珠',
      reason: 'Prop 表名',
    );
    expect(
      rewardItemName('101021', tables: pick),
      '在线奖励掉宝率',
      reason: 'buff id 走 BuffScene 表名（用户第 6 项：日志不许打裸 id）',
    );
    expect(
      rewardItemName('101022042',
          tables: pick, propName: (id) => id == '101022042' ? '改名后' : null),
      '改名后',
      reason: 'propName 回调优先',
    );
    expect(rewardItemName('999999', tables: pick), isNull,
        reason: '查不到 → null（调用方退回 id，不编）');
  });
}
