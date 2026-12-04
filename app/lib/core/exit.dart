/// 关闭窗口 / 退出程序时用户的选择（纯数据，UI 与平台层共用）。
///
/// 放在 `core/`：`platform/desktop_lifecycle.dart` 也要用这个枚举，
/// 留在 `domain/` 会让 `platform → domain` 成为唯一一条依赖边。
library;

enum AppCloseAction {
  /// 取消关闭，保持运行。
  cancel,

  /// 最小化到托盘，程序继续运行（仅桌面）。
  tray,

  /// 真正退出程序。
  exit,
}
