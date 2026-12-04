import '../../../domain/turkey_bounty.dart';
import '../../daily_task.dart';
import '../gate.dart';

class TurkeyBountyRule extends ExecutabilityRule {
  @override
  bool get usesGate => true;
  @override
  GateOutcome gate(DailyContext ctx, DailyTaskInfo task) {
    final state = turkeyBountyState(
      tables: (n) => ctx.tables?.call(n),
      info: ctx.rawInfo,
      now: ctx.serverTime,
    );
    if (!state.known) return GateOutcome.unknown(state.reason ?? '活动资料未就绪');
    if (state.reason != null) return GateOutcome.block(state.reason!);
    if (state.remaining == 0) return GateOutcome.done(suffix: '今日次数已用尽');
    return GateOutcome.pass(suffix: '剩余 ${state.remaining}/${state.total} 次');
  }
}
