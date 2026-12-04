import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/domain/reward_items.dart';

/// 奖励行 → 背包道具 id：只认 `type == "item"` 的组，其余（币 / buff / 羽毛）不占
/// 材料 / 消耗品袋。引擎拿这份清单判「这一步放得下吗」。
void main() {
  test('分号分组：只取 item 那几组', () {
    final ids = rewardItemIdsOfRow(<String, Object?>{
      'type': 'item;coin',
      'subType': '101026001,101051001;holidayMoney',
      'count': '10,1;5',
    });
    expect(ids, <String>['101026001', '101051001']);
  });

  test('逗号并列 + 去重', () {
    final ids = rewardItemIdsOfRow(<String, Object?>{
      'type': 'item',
      'subType': '101001001,101001001,101018001',
      'count': '1,2,3',
    });
    expect(ids, <String>['101001001', '101018001']);
  });

  test('纯货币奖励 → 空（不占背包格）', () {
    final ids = rewardItemIdsOfRow(<String, Object?>{
      'type': 'coin',
      'subType': 'energy',
      'count': '20',
    });
    expect(ids, isEmpty);
  });

  test('item;feather 只算 item 那组', () {
    final ids = rewardItemIdsOfRow(<String, Object?>{
      'type': 'item;feather',
      'subType': '101030005,101301001,101012001;160000001',
      'count': '1,2,5;1',
    });
    expect(ids, <String>['101030005', '101301001', '101012001']);
  });

  test('type 组数少于 subType 组数时，末组沿用最后一个 type（同 reward_text）', () {
    final ids = rewardItemIdsOfRow(<String, Object?>{
      'type': 'item',
      'subType': '101001001;101001002',
      'count': '1;1',
    });
    expect(ids, <String>['101001001', '101001002']);
  });

  test('Reward 表 / 行缺 → null（判不了，不是「没有道具」）', () {
    expect(rewardItemIdsByRewardId(null, 1), isNull);
    expect(rewardItemIdsByRewardId(<String, Object?>{}, 11192), isNull);
    expect(
      rewardItemIdsByRewardId(<String, Object?>{
        '11192': <String, Object?>{'type': 'item', 'subType': '101001001'},
      }, 11192),
      <String>['101001001'],
    );
  });
}
