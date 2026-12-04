import '../battle/battle_sim.dart';
import '../battle/drops.dart' show isMapTempDrop;
import '../core/util.dart';
import '../domain/spend_decl.dart';
import '../domain/turkey_bounty.dart';
import 'dungeon_run_sim.dart' show dungeonProgressLogger;
import 'task.dart';

const turkeyBountyRoutes = <String>[
  'connector.entryHandler.entry',
  'connector.roleHandler.getUserInfo',
  'scene.activityHandler.setActivityClose',
  'scene.copyHandler.createSinglePlayerCopy',
  'scene.copyHandler.syncDropInfo',
  'scene.copyHandler.finishSingleCopy',
];

class TurkeyBountyTask implements Task {
  const TurkeyBountyTask();
  @override
  TaskInfo get info => TaskInfo(
    type: 'turkey_bounty',
    title: '火鸡悬赏',
    description: '只打已通关的免费普通主线，领取火鸡掉落',
    group: '活动',
    sub: '活动玩法',
    functionOpenName: 'catch_chick',
    routes: turkeyBountyRoutes,
    bagRewards: const BagRewards.deferred(),
    spends: const SpendSpec.none(),
    statusCopy: const TaskStatusCopy(
      ready: '剩余免费次数',
      done: '今日次数已用尽',
      blocked: '活动未开放',
    ),
    paramsFor: (ctx) {
      final state = turkeyBountyState(
        tables: (n) => ctx.tables?.call(n),
        info: ctx.rawInfo,
        now: ctx.serverTime,
      );
      return [
        TaskParam(
          key: 'times',
          label: '挑战次数',
          kind: TaskParamKind.int,
          min: 1,
          max: state.total > 0 ? state.total : 1,
          def: 1,
        ),
        const TaskParam(
          key: 'clearSec',
          label: '战斗时长',
          min: 1,
          max: 3600,
          def: 25,
        ),
      ];
    },
  );

  @override
  Future<TaskResult> run(TaskContext ctx) async {
    var done = 0;
    final timer = Stopwatch()..start();
    try {
      final daily = ctx.daily;
      if (daily == null || ctx.tables == null) {
        return const TaskResult.fail('存档或配置未就绪');
      }
      var info = _map(ctx.saveInfo?.call() ?? daily.rawInfo);
      final actor = '${info['_id'] ?? ''}', uid = '${info['uid'] ?? ''}';
      if (actor.isEmpty || uid.isEmpty) return const TaskResult.fail('存档身份未就绪');
      DateTime now() => daily.serverTime.add(timer.elapsed);
      TurkeyBountyState state() =>
          turkeyBountyState(tables: ctx.tables!, info: info, now: now());
      final initial = state();
      if (!initial.known || initial.reason != null) {
        return TaskResult.fail(initial.reason ?? '活动资料未就绪');
      }
      if (initial.remaining == 0) return const TaskResult.ok('今日次数已用尽');
      final refreshSave = ctx.refreshSaveInfo;
      if (refreshSave == null) return const TaskResult.fail('存档刷新通道未就绪');
      Future<Map> refresh() async {
        final next = _map(await refreshSave());
        if ('${next['_id'] ?? ''}' != actor || '${next['uid'] ?? ''}' != uid) {
          throw StateError('账号或存档已变化，停止');
        }
        return next;
      }

      Future<(int, int)> wallet() async {
        final response = await ctx.request(
          'connector.roleHandler.getUserInfo',
          {},
        );
        _checked(response);
        final user = _map(_map(response)['user']);
        final ticket = int.tryParse('${user['ticket']}'),
            yuanbao = int.tryParse('${user['yuanbao']}');
        if (ticket == null || ticket < 0 || yuanbao == null || yuanbao < 0) {
          throw StateError('点券或元宝余额未就绪');
        }
        return (ticket, yuanbao);
      }

      final baseline = await wallet();
      final wanted = asInt(
        ctx.params['times'],
        orElse: 1,
      ).clamp(1, initial.total);
      final seconds = asInt(ctx.params['clearSec'], orElse: 25).clamp(1, 3600);
      final activity = initial.activityId;
      for (var round = 0; round < wanted; round++) {
        if (ctx.stopRequested) break;
        info = await refresh();
        final before = state();
        if (!before.known ||
            before.activityId != activity ||
            before.reason != null) {
          throw StateError(before.reason ?? '活动资料已变化');
        }
        if (before.remaining == 0) break;
        final target = before.stage;
        if (target == null) throw StateError('没有适用免费主线');
        if (await wallet() != baseline) throw StateError('余额变化，停止');
        final opened = await ctx.request(
          'scene.activityHandler.setActivityClose',
          {'id': activity, 'state': 0},
        );
        _checked(opened);
        var noTarget = false;
        bool claimable(Object? raw) =>
            turkeyDropClaimable(raw, target.monsterId) && !isMapTempDrop(raw);
        final sim = BattleSim(
          request: (route, body) async {
            final response = await ctx.request(route, body);
            if (route == 'scene.copyHandler.createSinglePlayerCopy') {
              _checked(response);
              final consume = _map(response)['consume'];
              if (consume != null && (consume is! List || consume.isNotEmpty)) {
                throw StateError('开局出现非预期消耗，停止');
              }
              if (await wallet() != baseline) throw StateError('开局后余额变化，停止');
              final drops = _map(response)['drops'];
              noTarget = drops is! List || !drops.any(claimable);
            }
            return response;
          },
          essentialRequest: ctx.requestEssential,
          rand: ctx.rng.nextDouble,
          sleep: ctx.sleep,
          clock: ctx.clock,
          shouldAbort: () => noTarget || ctx.stopRequested,
          claimConcurrency: ctx.dropClaimConcurrency,
        );
        final outcome = await sim.run(
          mid: target.mid,
          clearTime: Duration(seconds: seconds),
          claimable: claimable,
          onProgress: dungeonProgressLogger(
            ctx,
            round: round + 1,
            rounds: wanted,
            tag: target.name,
          ),
        );
        if (await wallet() != baseline) throw StateError('结算后余额变化，停止');
        info = await refresh();
        final after = state();
        if (!after.known || after.activityId != activity) {
          throw StateError('结算后活动资料未确认');
        }
        if (outcome.exited) {
          if (!outcome.exitOk) throw StateError('退出结果未确认，未重新提交');
          final gain = ctx.gainedSummary;
          return TaskResult.ok(
            '${noTarget ? '本次未遇到火鸡，已退出' : '已停止'}'
            '${gain == null ? '' : '；获得 $gain'}',
          );
        }
        if (sim.claimsRejected > 0 ||
            codeOf(outcome.finish, orElse: 0) != 200 ||
            before.remaining - after.remaining != 1) {
          throw StateError('活动次数或奖励未通过核对，未重新提交');
        }
        done++;
      }
      final gained = ctx.gainedSummary;
      return TaskResult.ok('完成 $done 场${gained == null ? '' : '；获得 $gained'}');
    } on Object catch (error) {
      final gain = ctx.gainedSummary;
      return TaskResult.fail(
        '已完成 $done 场；${error.toString().replaceFirst('Bad state: ', '')}'
        '${gain == null ? '' : '；获得 $gain'}',
      );
    } finally {
      ctx.finishProgress();
    }
  }
}

Map _map(Object? value) => value is Map ? value : const {};
void _checked(Object? value) {
  if (value is! Map ||
      codeOf(value, orElse: 0) != 200 ||
      value['error'] != null && value['error'] != '') {
    throw StateError(serverError(value) ?? '操作结果未确认');
  }
}
