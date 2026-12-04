/// 验证码识别结果规范化（纯函数，无 IO、无 UI）。
///
/// 为什么放在 `core/`：`platform/` 的隐身登录与 `ui/` 的可见登录页都要用，
/// 若留在 `auth/captcha.dart`，两个上层目录都会反向依赖 `auth/`。
library;

/// 清理识别结果：去掉空白；只接受 4~6 位字母数字。
///
/// 4399 登录页自己的 `check_login` 就要求 4~6 位（`validation.js` 的
/// `lengthCheck(captcha, 4, 6)`）。模型只吐出 3 位时多半是漏了最淡的一个字，
/// 这种结果提交也会被判「验证码错误」，不如按失败处理、换一张。
String? normalizeCaptchaCode(String raw) {
  final text = raw.replaceAll(RegExp(r'\s+'), '');
  if (text.length < 4 || text.length > 6) return null;
  if (!RegExp(r'^[A-Za-z0-9]+$').hasMatch(text)) return null;
  return text;
}
