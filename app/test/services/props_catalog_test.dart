import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/services/props_catalog.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('PropsCatalog', () {
    test('fromJsonString：已知 id 返回名称，未知与 null 返回 null', () {
      final c = PropsCatalog.fromJsonString(
          '{"101000001":"金元宝","150040001_4":"四阶旗之翼"}');
      expect(c.nameOf('101000001'), '金元宝');
      expect(c.nameOf(101000001), '金元宝');
      expect(c.nameOf('150040001_4'), '四阶旗之翼');
      expect(c.nameOf('999999999'), isNull);
      expect(c.nameOf(null), isNull);
      expect(c.length, 2);
    });

    test('fromJsonString：坏输入不抛异常', () {
      expect(PropsCatalog.fromJsonString('not json').length, 0);
      expect(PropsCatalog.fromJsonString('[1,2,3]').length, 0);
      expect(PropsCatalog.fromJsonString('{"1":"x"}').length, 0);
    });

    test('nameOf：本体 id 回退 `_<阶>` 后缀表，step 指定取对应阶', () {
      final c = PropsCatalog.fromJsonString(
          '{"190010001_1":"守护魔童","190010001_3":"噬魂魔童",'
          '"150040001_4":"四阶旗之翼"}');
      expect(c.nameOf('190010001'), '守护魔童', reason: '幻兽表键带 _step，本体 id 回退最低阶');
      expect(c.nameOf('190010001', step: 3), '噬魂魔童');
      expect(c.nameOf(190010001, step: 1), '守护魔童', reason: 'int id 同样可查');
      expect(c.nameOf('190010001', step: 9), '守护魔童', reason: '超界阶回退默认阶');
      expect(c.nameOf('150040001'), '四阶旗之翼', reason: '翅膀表同构（唯一后缀也能回退）');
      expect(c.nameOf('150040001', step: 4), '四阶旗之翼');
      expect(c.nameOf('190010001_3'), '噬魂魔童', reason: '原样后缀键仍直接命中');
      expect(c.nameOf('190010002'), isNull, reason: '无表本体 id 返回 null');
    });

    testWidgets('load()：从真实 asset 读到道具名', (tester) async {
      PropsCatalog.resetForTest();
      final c = await tester.runAsync(PropsCatalog.load);
      expect(c, isNotNull);
      final name = c!.nameOf('101000001');
      expect(name, isNotNull);
      expect(name, isNotEmpty);
      expect(c.nameOf('999999999'), isNull);
    });

    testWidgets('load()：幻兽/妖王帖/器灵/宝符 前缀都能查名', (tester) async {
      PropsCatalog.resetForTest();
      final c = await tester.runAsync(PropsCatalog.load);
      expect(c!.nameOf('190010001'), isNotNull,
          reason: '幻兽（Fairy 表键带 _step，本体 id 回退）');
      expect(c.nameOf('190010001', step: 3), '噬魂魔童');
      expect(c.nameOf('200010001'), isNotNull, reason: '妖王帖（MonsterCard）');
      expect(c.nameOf('280003001'), '派对团子Lv1', reason: '器灵（WeaponSpirit 表）');
      expect(c.nameOf('260000001'), '火系精通', reason: '宝符（PetBattleFuLu 表）');
      expect(c.nameOf('270000001'), isNotNull, reason: '天赋（PetBattleFuLu 表 27 前缀）');
    });
  });
}
