import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/platform/autostart_guide.dart';

/// 「后台启动」引导只负责**路径**：厂商没有读取接口，查不到开没开。
/// 这里锁住两件事：品牌能正确归类、每个分类都给得出一句能照着做的菜单路径。
void main() {
  test('品牌归类：常见厂商与别名都能认出来', () {
    expect(autoStartVendorOf('HONOR'), AutoStartVendor.honor);
    expect(autoStartVendorOf('Huawei'), AutoStartVendor.huawei);
    expect(autoStartVendorOf('Xiaomi'), AutoStartVendor.xiaomi);
    expect(autoStartVendorOf('Redmi'), AutoStartVendor.xiaomi);
    expect(autoStartVendorOf('POCO'), AutoStartVendor.xiaomi);
    expect(autoStartVendorOf('OPPO'), AutoStartVendor.oppo);
    expect(autoStartVendorOf('OnePlus'), AutoStartVendor.oppo);
    expect(autoStartVendorOf('realme'), AutoStartVendor.oppo);
    expect(autoStartVendorOf('vivo'), AutoStartVendor.vivo);
    expect(autoStartVendorOf('iQOO'), AutoStartVendor.vivo);
    expect(autoStartVendorOf('samsung'), AutoStartVendor.samsung);
    expect(autoStartVendorOf(''), AutoStartVendor.other);
    expect(autoStartVendorOf('Google'), AutoStartVendor.other);
  });

  test('每个厂商都有菜单路径：从「设置」出发、不含内部说法', () {
    for (final v in AutoStartVendor.values) {
      final path = autoStartMenuPath(v);
      expect(path.trim(), isNotEmpty, reason: '$v 缺菜单路径');
      expect(path, startsWith('设置'), reason: '$v 的路径要从系统设置出发');
      expect(path.contains('厂商'), isFalse, reason: '$v 路径别写内部说法');
    }
  });

  test('荣耀 / 华为走「应用启动管理」，且要求关自动管理', () {
    for (final v in [AutoStartVendor.honor, AutoStartVendor.huawei]) {
      final path = autoStartMenuPath(v);
      expect(path.contains('应用启动管理'), isTrue);
      expect(path.contains('自动管理'), isTrue);
      expect(path.contains('后台活动'), isTrue);
    }
  });
}
