import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/services/careers_catalog.dart';
import 'package:zm5/services/props_catalog.dart';

void main() {
  tearDown(() {
    PropsCatalog.resetForTest();
    CareersCatalog.resetForTest();
  });

  test('已持有的目录实例随配置读取器更新', () {
    var prop = '旧道具';
    var career = '旧职业';
    Object? tables(String table) => switch (table) {
      'Prop' => {
        '101000001': {'name': prop},
      },
      'CreateRole' => {
        '1': {'isUse': 1, 'roleId': 2001, 'roleName': career, 'isDefault': 1},
      },
      _ => null,
    };
    PropsCatalog.liveTables = tables;
    CareersCatalog.liveTables = tables;
    final props = PropsCatalog.fromJsonString('{}');
    final careers = CareersCatalog.fromJsonString('[]');
    expect(props.nameOf('101000001'), '旧道具');
    expect(careers.defaultCareer?.name, '旧职业');
    prop = '新道具';
    career = '新职业';
    expect(props.nameOf('101000001'), '新道具');
    expect(careers.defaultCareer?.name, '新职业');
  });
}
