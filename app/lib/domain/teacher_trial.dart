/// 师徒试炼配置与服务器状态。账号 ID 是本地索引，UID 由在线会话核实。
enum TeacherTrialReward {
  teacher('师尊', 'teacherChallengeWeekNum', 'teacherMoney', 18),
  student('徒弟', 'studentChallengeWeekNum', 'studentMoney', 2);

  const TeacherTrialReward(
    this.label,
    this.counter,
    this.currency,
    this.maximum,
  );
  final String label;
  final String counter;
  final String currency;
  final int maximum;
}

class TeacherTrialTarget {
  const TeacherTrialTarget(this.accountId, this.slot);
  final String accountId;
  final int slot;
  @override
  bool operator ==(Object other) =>
      other is TeacherTrialTarget &&
      accountId == other.accountId &&
      slot == other.slot;
  @override
  int get hashCode => Object.hash(accountId, slot);
}

class TeacherTrialConfig {
  const TeacherTrialConfig({
    required this.teacher,
    required this.student,
    this.reward = TeacherTrialReward.teacher,
    this.times = 1,
    this.intervalSeconds = 10,
  });
  final TeacherTrialTarget teacher;
  final TeacherTrialTarget student;
  final TeacherTrialReward reward;
  final int times;
  final int intervalSeconds;
  String? validate() {
    if (teacher.accountId.isEmpty || student.accountId.isEmpty)
      return '请选择师尊和徒弟账号';
    if (teacher.accountId == student.accountId) return '师尊和徒弟须为不同账号';
    if (teacher.slot < 0 ||
        teacher.slot > 7 ||
        student.slot < 0 ||
        student.slot > 7)
      return '存档须为0至7';
    if (times < 1 || times > reward.maximum) return '本次次数须为1至${reward.maximum}';
    if (intervalSeconds < 0 || intervalSeconds > 3600) return '建房间隔须为0至3600秒';
    return null;
  }
}

class TeacherTrialStatus {
  const TeacherTrialStatus({
    required this.uid,
    required this.name,
    required this.used,
    required this.money,
    required this.reward,
  });
  final int uid;
  final String name;
  final int used;
  final int money;
  final TeacherTrialReward reward;
  int get remaining => (reward.maximum - used).clamp(0, reward.maximum);

  factory TeacherTrialStatus.from(Object? raw, TeacherTrialReward reward) {
    if (raw is! Map || raw['everyWeekSetting'] is! Map) {
      throw const FormatException('试炼周次数资料未就绪');
    }
    final weekly = raw['everyWeekSetting'] as Map;
    // EveryWeekSetting 的缺省周计数为 0，与 Python 及客户端一致。
    final used = weekly.containsKey(reward.counter)
        ? trialInt(weekly[reward.counter])
        : 0;
    final money = trialInt(raw[reward.currency]);
    final uid = trialInt(raw['uid']);
    if (used == null ||
        used < 0 ||
        money == null ||
        money < 0 ||
        uid == null ||
        uid <= 0) {
      throw const FormatException('试炼次数、券余额或角色身份无法核实');
    }
    return TeacherTrialStatus(
      uid: uid,
      name: '${raw['name'] ?? raw['roleName'] ?? ''}',
      used: used,
      money: money,
      reward: reward,
    );
  }
}

int? trialInt(Object? raw) => raw is int
    ? raw
    : raw is num && raw.isFinite && raw == raw.truncateToDouble()
    ? raw.toInt()
    : raw is String
    ? int.tryParse(raw)
    : null;

/// 只接受明确的师尊标识；与 Python 发布版相同，不用昵称推断。
int? teacherUidOf(Object? raw, [int depth = 0]) {
  if (depth > 6) return null;
  if (raw is Map) {
    for (final key in ['masterUid', 'teacherUid', 'master_id', 'teacher_id']) {
      final uid = trialInt(raw[key]);
      if (uid != null && uid > 0) return uid;
    }
    final master = raw['master'];
    if (master is Map) {
      for (final key in ['uid', 'userId', 'playerId']) {
        final uid = trialInt(master[key]);
        if (uid != null && uid > 0) return uid;
      }
    }
    for (final value in raw.values) {
      final uid = teacherUidOf(value, depth + 1);
      if (uid != null) return uid;
    }
  } else if (raw is List) {
    for (final value in raw) {
      final uid = teacherUidOf(value, depth + 1);
      if (uid != null) return uid;
    }
  }
  return null;
}

class TeacherTrialPreview {
  const TeacherTrialPreview({
    required this.teacher,
    required this.student,
    required this.owner,
    required this.identity,
  });
  final TeacherTrialStatus teacher;
  final TeacherTrialStatus student;
  final TeacherTrialStatus owner;
  final Object identity;
}

class TeacherTrialResult {
  const TeacherTrialResult({
    required this.ok,
    required this.message,
    this.attempted = 0,
    this.succeeded = 0,
    this.initialMoney,
    this.finalMoney,
    this.stopped = false,
    this.unconfirmed = false,
  });
  final bool ok;
  final String message;
  final int attempted;
  final int succeeded;
  final int? initialMoney;
  final int? finalMoney;
  final bool stopped;
  final bool unconfirmed;
}
