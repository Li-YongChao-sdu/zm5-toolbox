import '../domain/challenge_preview.dart';
import 'session_registry.dart';

/// 只使用已在线、已进入的存档；不隐式登录或切档。
ChallengePreview onlineChallengePreview({
  required SessionRegistry registry,
  required String accountId,
  required int slot,
  required String type,
  required bool Function() busy,
  required void Function() changed,
}) => ChallengePreview(
  type: type,
  actor: () {
    final session = registry.online(accountId);
    if (session == null || registry.enteredSlot(accountId) != slot) return null;
    return (session, slot);
  },
  unavailable: () {
    if (busy()) return '任务正在运行，结束后请重新选择对手';
    if (!registry.isOnline(accountId) ||
        registry.enteredSlot(accountId) != slot) {
      return '请先登录并进入当前存档';
    }
    return null;
  },
  send: (route, body) {
    if (busy() || registry.enteredSlot(accountId) != slot) {
      throw StateError('运行状态或存档已变化');
    }
    final session = registry.online(accountId);
    if (session == null) throw StateError('账号已离线');
    return session.request(route, body);
  },
  changed: changed,
);
