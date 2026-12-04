import 'challenge_target.dart';

/// 弹窗预览只读资料，不开战；每次选择用序号隔离迟到回包。
class ChallengePreview {
  ChallengePreview({
    required this.type,
    required this.send,
    required this.actor,
    required this.unavailable,
    required this.changed,
  });

  final String type;
  final Future<Object?> Function(String, Object?) send;
  final Object? Function() actor;
  final String? Function() unavailable;
  final void Function() changed;
  String mode = 'recommend';
  String message = '';
  bool _verified = false;
  bool _disposed = false;
  int _generation = 0;
  bool _invalidated = false;
  Object? _actor;

  bool readyFor(Object? value) =>
      !_disposed &&
      value == mode &&
      (mode == 'recommend' ||
          (_verified && _actor == actor() && unavailable() == null));

  void recheck() {
    if (!_disposed &&
        !_invalidated &&
        mode != 'recommend' &&
        (_actor != actor() || unavailable() != null)) {
      _invalidated = true;
      _generation++;
      _verified = false;
      message = '登录或存档已变化，请重新选择对手';
      changed();
    }
  }

  Future<void> select(Object? value) async {
    if (_disposed) return;
    final generation = ++_generation;
    _verified = false;
    _invalidated = false;
    _actor = actor();
    try {
      mode = challengeTargetMode(value, cave: type == 'card_house');
      if (mode == 'recommend') {
        message = '';
        changed();
        return;
      }
      final reason = unavailable();
      if (_actor == null || reason != null) {
        message = reason ?? '请先登录并进入当前存档';
        changed();
        return;
      }
      message = '正在查询对手资料…';
      changed();
      final cave = type == 'card_house';
      final pet = type == 'pet_arena';
      final rid = cave ? kDefaultCaveCode : kChallengeOpponents[mode]!.rid;
      final response = await send(
        cave
            ? 'scene.cardHandler.getPublishLandform'
            : pet
            ? 'scene.petArenaHandler.getArenaUserData'
            : 'scene.arenaHandler.getArenaTargetInfo',
        {cave ? 'id' : 'targetId': rid},
      ).timeout(const Duration(seconds: 15));
      if (_disposed || generation != _generation) return;
      if (_actor != actor() || unavailable() != null) {
        message = '登录、存档或运行状态已变化，请重新选择对手';
      } else {
        final data = cave
            ? verifiedChallengeCave(response)
            : verifiedChallengeOpponent(response, rid, pet: pet);
        if (data == null) {
          message = '查询失败或目标资料不匹配，请重新选择对手';
        } else {
          final name = cave ? (data['name'] ?? '') : data['name'];
          final detail = cave
              ? '星级：${(data['userdata'] as Map)['defensiveLevel']}'
              : pet
              ? '出战宠物：${(data['pets'] as List).length} 只'
              : '战力：${data['power'] ?? data['fightPower'] ?? '未返回'}';
          message =
              '${name == '' ? '藏宝洞' : name}\n${cave ? '挑战码' : 'RID'}：$rid\n$detail\n确认资料后继续。';
          _verified = true;
        }
      }
    } on Object {
      if (_disposed || generation != _generation) return;
      message = '查询失败，请重新选择对手后重试';
    }
    if (!_disposed) changed();
  }

  void dispose() {
    _disposed = true;
    _generation++;
  }
}
