/// 服务端错误码 → 中文人话。**纯函数、零依赖**（`domain/` 不引 Flutter，arch A1）。
///
/// 为什么要有这个文件：4399 / pomelo 的失败回包只有一个数字 `code`，
/// 官方客户端靠**散落在各处的常量判断**把它翻译成不同动作
/// （`RequestServerCmd.as:74-99`、`RequestProxy.as:100-112`）；
/// 我们把这些语义**收口到一处**，任何一层（背包操作、任务日志）都复用同一句
/// 人话，用户看到的不再是「操作失败（code=502）」这种摸不着头脑的东西。
///
/// 每条文案都有官方源码依据：
/// | code | 含义 | 依据 |
/// |---|---|---|
/// | 501 | 服务端静默丢弃、客户端**不提示** | `RequestServerCmd.as:82-85` 直接 `return` |
/// | 502 | 二级密码不对 / 没带 | `RequestProxy.as:100-112`（清空密码 + 取消输入 + 失败回调）|
/// | 503 | 该功能维护中 | `RequestServerCmd.as:86-90`（`error` 或「此系统暂时关闭」）|
/// | 201 | 背包满，这件没领到 | 本仓 `docs/ARCHIVE.md` 已记录（刷图 `syncDropInfo` 实测）|
/// | 500 | 通用失败 | 任何路由的兜底失败码，文案取回包 `error` |
library;

import '../core/util.dart';

/// 二级密码专用码（官方 `RequestProxy.as:100-112`）。
const int kCodeSecondPassword = 502;

/// 已知错误码 → 一句话说明（含**人能懂的下一步**）。
const Map<int, String> kServerCodeTexts = <int, String>{
  500: '操作失败（服务端通用失败码）',
  201: '背包满了 —— 这件没领到，腾出格子再试',
  501: '服务端已忽略这次请求（未生效，且客户端不弹提示）',
  kCodeSecondPassword:
      '二级密码不对或尚未解锁 —— 去「账号」页点账号旁的「解锁」后再试',
  503: '该功能维护中（服务端临时关闭），稍后再试',
};

/// 这个码是不是「二级密码不对 / 没解锁」（`RequestProxy.as:100-112`）。
bool isSecondPasswordCode(int? code) => code == kCodeSecondPassword;

/// 中文兜底文案。**未知码也要带 code + 下一步**，不只丢一个光秃秃的数字。
String serverCodeText(int? code) {
  final known = code == null ? null : kServerCodeTexts[code];
  if (known != null) return known;
  if (code == null) {
    return '操作失败（服务端没有返回 code）—— 可稍后再试，反复出现请查看日志';
  }
  return '操作失败（服务端返回 code=$code）—— 可稍后再试，反复出现请查看日志';
}

/// 回包里的服务端文案：**官方只读 `error`**（`RequestServerCmd.as:92-98`
/// 的 `CreateComponent.createAutoWarnBar(param1.error)`）。
/// `message` / `msg` 只是历史兼容的兜底。
String? serverMessageOf(Object? resp) {
  if (resp is! Map) return null;
  for (final k in const ['error', 'message', 'msg']) {
    final v = resp[k];
    if (v == null) continue;
    final s = '$v'.trim();
    if (s.isNotEmpty && s != 'null') return s;
  }
  return null;
}

/// 失败回包 → 给用户看的一句话。
///
/// 优先级：**服务端 `error` 文案** > 中文码语义（[serverCodeText]）。
/// 服务端已经把话说清楚了就不重复翻译；没说的话才由我们补上下文。
String serverFailureText(Object? resp) {
  final msg = serverMessageOf(resp);
  if (msg != null) return msg;
  final code = resp is Map ? asInt(resp['code'], orElse: -1) : -1;
  return serverCodeText(code < 0 ? null : code);
}

/// 服务端返回的错误描述；正常时返回 null。
///
/// 组合 [codeOf] + [serverFailureText]：**没带 `code` 的回包不判失败**
/// （自定义 / 单测回包），`code == 200` 一律通过。
///
/// 2026-11-06 从 `tasks/task.dart` 移到这里：`domain/bag_room.dart`（腾位协议）
/// 要用它，而 `domain/` 不许 import `tasks/`。`task.dart` 现在只做转出，
/// 老的 `import 'tasks/task.dart'` 调用点一行都不用改。
String? serverError(Object? resp) {
  if (resp is! Map) return null;
  if (!resp.containsKey('code')) return null; // 没带 code → 不判失败
  // 宽容读（官方 AS3 的 `==` 也容忍字符串形态，见 [codeOf]）：解析不出按 200。
  if (codeOf(resp, orElse: 200) == 200) return null;
  return serverFailureText(resp);
}
