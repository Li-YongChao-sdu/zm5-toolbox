/// 登录链对用户可见的错误（只带一句人话，不携带协议细节）。
///
/// 放在 `core/` 的原因：`platform/` 的登录驱动与 `ui/` 的登录页都要用，
/// 留在 `auth/` 会让上层目录反向依赖 `auth/`。`auth/login.dart` 仍转出它，
/// 服务层不必改引用。
library;

class LoginException implements Exception {
  const LoginException(this.message);
  final String message;

  @override
  String toString() => message;
}
