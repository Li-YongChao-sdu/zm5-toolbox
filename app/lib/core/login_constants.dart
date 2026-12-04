/// 4399 登录相关的共享常量（中立模块：只放字面量，不 import 任何业务层）。
///
/// `ptloginFrameUrl` 同时被 `auth/`（发登录请求时作 Referer）、`platform/`
/// （隐身 WebView 的起始页）和 `ui/`（可见登录页）使用。放在 `core/` 是为了
/// 避免 `platform ↔ auth` 互相 import 成环 —— 两目录都向下依赖 `core/`。
///
/// 数值与 `tools/refimpl/config.py` 对齐。
library;

/// 4399 通用登录弹窗帧页（`UniLogin.showPopupLogin` 落到的页面）。
const String ptloginFrameUrl =
    'https://ptlogin.4399.com/ptlogin/loginFrame.do?v=1';
