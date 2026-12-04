/// 二级密码**会话内存态**的类型契约（纯接口，无 IO、无 Flutter）。
///
/// **为什么放 domain**：UI 只按接口读写（[hasPassword] / [unlocked] /
/// [unlock] / [lock]），不该 import `game/` 的具体实现（A7 硬约束）。
///
/// 实现仍在 `game/session.dart`（官方 `SecondPasswordManager` 等价物，随会话生灭、
/// **绝不落盘**，见那里的类注释）；`services/second_password.dart` 把实现经
/// [SecondPasswordGate] 暴露给 UI，作为 UI 取会话态的**唯一入口**。
///
/// 只收 UI 用得到的那一小撮：发包注入 `password` 字段、未解锁拦截、`502` 清空
/// 等细节是实现内务，不进本接口。
library;

abstract interface class SecondPassword {
  /// 服务端说这个账号设了二级密码吗（登录回包 `user.secondPassword.havePwd`，
  /// **不是**存档字段）。
  bool get hasPassword;

  /// 已解锁（会话内存里有密码）。
  bool get unlocked;

  /// 解锁：把密码放进会话内存（**不落盘**）。空串不算解锁。
  void unlock(String password);

  /// 上锁 = 清空会话内存（官方没有「上锁」路由，`RequestProxy.as:104` 同义）。
  void lock();
}

/// 会话态**门面**：只给「值 + 动作」，**不把实例交出去**。
///
/// **为什么必须这层**（2026-10-17 事故的根因）：会话态实例会随
/// **登出 / 断线 / 重登**被整份替换（`forgetSecondPassword` 删掉旧的 +
/// `secondPasswordOf` 新建一条）。一旦调用方缓存了这个**实例**
/// （如按 uid 缓存的 `Provider.family`），它就会继续对"已被淘汰的旧实例"读写：
/// 解锁写进旧实例、发包判定用新实例 → 表现为「点了解锁不生效、上不了锁」。
///
/// 故 UI 只许拿到 [hasPassword] / [unlocked] 的**当前值**与 [unlock] / [lock] 的
/// **动作**；每次调用都**现查表** —— 结构上**没有实例可缓存**。
abstract interface class SecondPasswordGate {
  /// 该 uid 是否设了二级密码（现查；uid 无会话态 → false）。
  bool hasPassword(int uid);

  /// 该 uid 当前是否已解锁（现查）。
  bool unlocked(int uid);

  /// 解锁（现查到"当前那一条"再写）。
  void unlock(int uid, String password);

  /// 上锁（清空"当前那一条"的内存）。
  void lock(int uid);
}
