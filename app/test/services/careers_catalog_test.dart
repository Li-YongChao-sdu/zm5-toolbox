import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/services/careers_catalog.dart';

/// 创建存档的职业表（官方 `CreateRole` 配置表，`isUse==1` 才可选，
/// 见 `CreateRoleModule.createItem`；roleId 2001 起）。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('CareersCatalog fromJsonString', () {
    test('解析职业列表，按 roleId 升序', () {
      final c = CareersCatalog.fromJsonString(
        '[{"roleId":2002,"name":"唐三藏","describe":"d2",'
        '"isUse":1,"isDefault":0},'
        '{"roleId":2001,"name":"孙悟空","describe":"d1",'
        '"isUse":1,"isDefault":1}]',
      );
      expect(c.careers.map((e) => e.roleId), [2001, 2002]);
      expect(c.careers.first.name, '孙悟空');
      expect(c.byRoleId(2002)?.name, '唐三藏');
      expect(c.byRoleId(9999), isNull);
      expect(c.defaultCareer?.roleId, 2001, reason: 'isDefault==1 优先');
    });

    test('坏输入不抛，降级为空表', () {
      expect(CareersCatalog.fromJsonString('not json').careers, isEmpty);
      expect(CareersCatalog.fromJsonString('{"a":1}').careers, isEmpty);
      expect(CareersCatalog.fromJsonString('[]').careers, isEmpty);
    });
  });

  group('CareersCatalog load()', () {
    testWidgets('从真实 asset 读到职业表', (tester) async {
      CareersCatalog.resetForTest();
      final c = await tester.runAsync(CareersCatalog.load);
      expect(c, isNotNull);
      expect(c!.careers, isNotEmpty, reason: 'assets/props/careers.json 要在');
      expect(c.byRoleId(2001), isNotNull, reason: '悟空roleId 2001');
      expect(c.careers.every((e) => e.name.isNotEmpty), isTrue);
      final again = await tester.runAsync(CareersCatalog.load);
      expect(identical(again, c), isTrue, reason: '加载结果缓存');
    });
  });
}
