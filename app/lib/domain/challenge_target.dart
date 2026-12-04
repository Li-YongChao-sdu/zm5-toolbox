/// 来自工具箱发布版的固定目标；只存公开角色标识，不存账号凭据。
class ChallengeOpponent {
  const ChallengeOpponent(this.label, this.rid);

  final String label;
  final String rid;
}

const Map<String, ChallengeOpponent> kChallengeOpponents = {
  'default': ChallengeOpponent('默认对手', '3922097053_r3'),
  'backup': ChallengeOpponent('备用对手', '1417112202_r11'),
  'backup2': ChallengeOpponent('备用对手2', '2459485755_r29'),
};

// 发布版 card_cave_target_ui.py 的默认挑战码。另两个角色的洞号没有依据，不能拼造。
const String kDefaultCaveCode = '3922097053_r3_1';

/// 缺键的旧方案继续用推荐；非法值不偷偷改打另一个人。
String challengeTargetMode(Object? value, {bool cave = false}) {
  if (value == null || value == 'recommend') return 'recommend';
  if (value is String &&
      (cave ? value == 'default' : kChallengeOpponents.containsKey(value))) {
    return value;
  }
  throw const FormatException('挑战目标无效，请重新选择预设');
}

/// 固定目标必须明确回成功、身份一致，才允许提交开战。
Map<Object?, Object?>? verifiedChallengeOpponent(
  Object? response,
  String rid, {
  required bool pet,
}) {
  if (!challengeSucceeded(response)) return null;
  final data = (response as Map)[pet ? 'data' : 'userData'];
  if (data is! Map || data['rid'] != rid) return null;
  if ('${data['name'] ?? ''}'.trim().isEmpty) return null;
  if (pet && (data['pets'] is! List || (data['pets'] as List).length != 3)) {
    return null;
  }
  return data.cast<Object?, Object?>();
}

Map<Object?, Object?>? verifiedChallengeCave(Object? response) {
  if (!challengeSucceeded(response)) return null;
  final data = (response as Map)['data'];
  if (data is! Map || data['entityId'] != kDefaultCaveCode) return null;
  final ud = data['userdata'];
  if (ud is! Map) return null;
  final star = int.tryParse('${ud['defensiveLevel']}');
  if (star == null || star < 1 || star > 9) return null;
  return data.cast<Object?, Object?>();
}

bool challengeSucceeded(Object? response) =>
    response is Map &&
    '${response['code']}' == '200' &&
    (response['error'] == null || response['error'] == '');

bool challengeHasConsumption(Object? response) {
  if (response is! Map) return false;
  final consume = response['consume'];
  return consume != null &&
      !(consume is List && consume.isEmpty) &&
      !(consume is Map && consume.isEmpty);
}

/// 不同处理器会把实际对手放在不同层；缺失时不编造一个返回值。
String? challengeResponseRid(Object? response) {
  if (response is! Map) return null;
  for (final key in ['userData', 'data']) {
    final data = response[key];
    if (data is Map && data['rid'] is String) return data['rid'] as String;
  }
  return response['rid'] is String ? response['rid'] as String : null;
}

/// JSON 对象键顺序不影响布局，数组里的布阵顺序仍须一致。
bool sameChallengeCaveLayout(Object? before, Object? after) {
  if (before is Map && after is Map) {
    return before.length == after.length &&
        before.keys.every(
          (key) =>
              after.containsKey(key) &&
              sameChallengeCaveLayout(before[key], after[key]),
        );
  }
  if (before is List && after is List) {
    if (before.length != after.length) return false;
    for (var i = 0; i < before.length; i++) {
      if (!sameChallengeCaveLayout(before[i], after[i])) return false;
    }
    return true;
  }
  return before == after;
}
