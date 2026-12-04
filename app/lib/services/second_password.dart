import '../domain/second_password.dart';
import '../game/session.dart' as game;

/// 二级密码**会话内存态**的 UI 入口（services 层门面）。
///
/// 实现在 `game/session.dart`（官方 `SecondPasswordManager` 等价物，随会话生灭、
/// **绝不落盘**）。这里把实现经 [SecondPasswordGate]**绑到 domain 接口** ——
/// UI 只见接口、不 import `game/`（A7）；「UI 取二级密码会话态」由此收口为**唯一入口**。
///
/// **只给「值 + 动作」，不把实例交出去**（2026-10-17 事故根因）：
/// 会话态实例会随登出 / 断线 / 重登被整份替换；一旦调用方缓存实例
/// （如原先按 uid 缓存的 `Provider.family`），解锁就会写进"被淘汰的旧实例"、
/// 而发包判定用的是新实例 → 表现为「点了解锁不生效、上不了锁」。
/// 故这里**不做任何缓存**：每次调用都现查 `game/secondPasswordOf` 的当前那条。
///
/// [uid] 与官方一致按 uid 分份（官方是全局单例 `SecondPasswordManager.getIns()`，
/// 我们多账号并行）。
const SecondPasswordGate secondPasswordGate = game.secondPasswordGate;
