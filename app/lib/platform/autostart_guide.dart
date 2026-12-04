/// 厂商「后台启动 / 自启动」的引导文案（去哪儿开、怎么开）。
///
/// 这块**只能引导、不能自检**：厂商没有公开的读取接口，App 查不到用户到底开没开，
/// 所以任何地方都别显示「已开启 / 未开启」—— 只给菜单路径和直达按钮。
/// 品牌取自原生 `Build.MANUFACTURER`（`KeepAliveBridge.manufacturer`）。
library;

/// 影响后台存活的厂商分类；认不出的归 [other]（给通用路径）。
enum AutoStartVendor { honor, huawei, xiaomi, oppo, vivo, samsung, other }

/// `Build.MANUFACTURER` → 厂商分类（大小写不敏感，含别名）。
AutoStartVendor autoStartVendorOf(String manufacturer) {
  final m = manufacturer.toLowerCase();
  if (m.contains('honor')) return AutoStartVendor.honor;
  if (m.contains('huawei')) return AutoStartVendor.huawei;
  if (m.contains('xiaomi') || m.contains('redmi') || m.contains('poco')) {
    return AutoStartVendor.xiaomi;
  }
  if (m.contains('oppo') || m.contains('oneplus') || m.contains('realme')) {
    return AutoStartVendor.oppo;
  }
  if (m.contains('vivo') || m.contains('iqoo')) return AutoStartVendor.vivo;
  if (m.contains('samsung')) return AutoStartVendor.samsung;
  return AutoStartVendor.other;
}

/// 设置页 / 弹窗里给用户的**菜单路径**（直达页打不开时的后备路线）。
String autoStartMenuPath(AutoStartVendor vendor) => switch (vendor) {
      AutoStartVendor.honor || AutoStartVendor.huawei =>
        '设置 → 应用 → 应用启动管理 → 找到本应用 → 关掉「自动管理」，'
            '勾上「允许自启动」「允许后台活动」',
      AutoStartVendor.xiaomi =>
        '设置 → 应用设置 → 应用管理 → 权限 → 自启动；'
            '再把省电策略设为「无限制」',
      AutoStartVendor.oppo =>
        '设置 → 电池 → 应用耗电管理 → 允许后台运行；'
            '或手机管家 → 权限隐私 → 自启动管理',
      AutoStartVendor.vivo =>
        '设置 → 电池 → 后台耗电管理 → 允许后台高耗电；'
            '或 i管家 → 应用管理 → 权限管理 → 自启动',
      AutoStartVendor.samsung =>
        '设置 → 电池 → 后台使用限制 → 把本应用移出「休眠应用」',
      AutoStartVendor.other =>
        '设置 → 应用 → 本应用 → 电池 → 选「不受限制 / 允许后台活动」',
    };
