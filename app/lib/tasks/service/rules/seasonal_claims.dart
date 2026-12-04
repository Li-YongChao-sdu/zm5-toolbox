import '../../daily_task.dart';
import '../../relic_task_reward.dart';
import '../../thanksgiving_login.dart';
import '../gate.dart';

class ThanksgivingLoginRule extends ExecutabilityRule {
  @override
  bool get usesGate => true;
  @override
  GateOutcome gate(DailyContext ctx, DailyTaskInfo task) =>
      thanksgivingClaimState(ctx).outcome;
}

class RelicTaskRewardRule extends ExecutabilityRule {
  @override
  bool get usesGate => true;
  @override
  GateOutcome gate(DailyContext ctx, DailyTaskInfo task) =>
      relicTaskClaimState(ctx);
}
