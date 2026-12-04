import '../../domain/teacher_trial.dart';

/// 只负责批次与核对；具体网络由 online.dart 提供，测试注入同一接口。
class TeacherTrialRunner {
  TeacherTrialRunner({
    required this.read,
    required this.fight,
    required this.claim,
    required this.sleep,
    required this.shouldStop,
    required this.note,
  });
  final Future<TeacherTrialPreview> Function() read;
  final Future<void> Function() fight;
  final Future<void> Function() claim;
  final Future<void> Function(Duration) sleep;
  final bool Function() shouldStop;
  final void Function(String) note;

  Future<TeacherTrialResult> run(
    TeacherTrialConfig cfg, {
    Object? expectedIdentity,
  }) async {
    var attempted = 0;
    var succeeded = 0;
    int? initial;
    int? confirmed;
    var pending = false;
    try {
      final bad = cfg.validate();
      if (bad != null) throw StateError(bad);
      var current = await read();
      if (expectedIdentity != null && current.identity != expectedIdentity) {
        throw StateError('账号连接或存档已变化，请重新查询');
      }
      final identity = current.identity;
      initial = confirmed = current.owner.money;
      final rounds = cfg.times < current.owner.remaining
          ? cfg.times
          : current.owner.remaining;
      if (rounds == 0)
        return TeacherTrialResult(
          ok: true,
          message: '本周次数已用尽',
          initialMoney: initial,
          finalMoney: initial,
        );
      for (var index = 0; index < rounds; index++) {
        if (shouldStop()) break;
        if (index > 0) current = await read();
        if (current.identity != identity) throw StateError('账号连接或存档已变化，停止后续局');
        if (current.owner.remaining == 0) break;
        final before = current.owner;
        attempted++;
        pending = true;
        note('第 $attempted/$rounds 局：进入试炼');
        await fight();
        note('第 $attempted/$rounds 局：核对并领取奖励');
        await claim();
        current = await read();
        if (current.identity != identity ||
            current.owner.uid != before.uid ||
            current.owner.used != before.used + 1 ||
            current.owner.money <= before.money) {
          throw StateError('次数或券余额核对异常，结果未确认');
        }
        confirmed = current.owner.money;
        pending = false;
        succeeded++;
        note(
          '第 $attempted 局已确认：本周 ${current.owner.used}/${cfg.reward.maximum}，${cfg.reward.label}券 ${before.money}→$confirmed',
        );
        if (index + 1 < rounds && !shouldStop())
          await sleep(Duration(seconds: cfg.intervalSeconds));
      }
      return TeacherTrialResult(
        ok: true,
        attempted: attempted,
        succeeded: succeeded,
        initialMoney: initial,
        finalMoney: confirmed,
        stopped: shouldStop(),
        message:
            '${shouldStop() ? '已停止' : '执行完成'}：尝试 $attempted 局，确认 $succeeded 局，券增加 ${(confirmed ?? 0) - initial}',
      );
    } on Object catch (e) {
      return TeacherTrialResult(
        ok: false,
        attempted: attempted,
        succeeded: succeeded,
        initialMoney: initial,
        finalMoney: confirmed,
        unconfirmed: pending,
        message:
            '试炼停止：$e；尝试 $attempted 局，确认 $succeeded 局${pending ? '，本局结果未确认，未重发' : ''}',
      );
    }
  }
}
