import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/services/task_catalog.dart';

/// `services/task_catalog.dart` 门面：奖励文本（纯函数，已下移 domain）经服务可用。
void main() {
  Object? tbl(String s) => switch (s) {
        'Prop' => <String, Object?>{'310001': <String, Object?>{'name': '血荆棘'}},
        'BuffScene' => <String, Object?>{
            '101021': <String, Object?>{'name': '通天buff'},
          },
        _ => null,
      };

  test('rewardItemName：Prop 优先，其次 BuffScene', () {
    expect(rewardItemName('310001', tables: tbl), '血荆棘');
    expect(rewardItemName('101021', tables: tbl), '通天buff');
  });

  test('rewardItemName：propName 注入优先；都查不到 → null（不编）', () {
    expect(rewardItemName('310001', tables: tbl, propName: (id) => '改名'), '改名');
    expect(rewardItemName('999999', tables: tbl), isNull);
    expect(rewardItemName('310001', tables: null), isNull);
  });

  test('rewardText：解析一行奖励配置（缺表 / 形状不对 → null）', () {
    expect(
      rewardText(<String, Object?>{'type': 'item', 'subType': '310001', 'count': '3'},
          tables: tbl),
      '血荆棘×3',
    );
    expect(rewardText(null, tables: tbl), isNull);
    expect(rewardText(<String, Object?>{'subType': ''}, tables: tbl), isNull);
  });
}
