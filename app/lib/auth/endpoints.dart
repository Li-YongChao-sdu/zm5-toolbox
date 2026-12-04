/// 4399 登录相关端点（中立模块：**不 import 任何业务层**，供 auth 内部共用）。
///
/// `ptloginFrameUrl` 已下沉 `core/login_constants.dart`：`platform/silent_login`
/// 也要用它，若它 import 本文件，而 `auth/login` 又 import `platform/login_browser`
/// → auth 与 platform 两目录成环。两边统一向下依赖 `core/`。
///
/// 数值与 `tools/refimpl/config.py` 对齐。
library;

export '../core/login_constants.dart' show ptloginFrameUrl;

/// 查角色名（`get_role_info`）。
const String cuidUrl = 'https://cz.4399.com/get_role_info.php?ac=cuid&uname=';

/// ptlogin 账号密码登录。
const String ptloginLoginUrl =
    'https://ptlogin.4399.com/ptlogin/login.do?v=1';

/// 换游戏 token 的唯一入口。
const String userAuthUrl = 'https://save.api.4399.com/?ac=user_auth';
