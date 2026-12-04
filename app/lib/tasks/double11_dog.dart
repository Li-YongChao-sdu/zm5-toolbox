import '../domain/double11_dog.dart';
import '../domain/mirror.dart' show successBodyOf;
import '../domain/panel_facts.dart';
import 'task.dart';

/// 双十一「神汪卡」（官方模块 `modules/double11Dog/`，`D11DProxy`）。
///
/// **官方怎么跑**：
/// * 抽卡 `scene.activityHandler.double11Lottery {}`（`D11DProxy.as:159-168`）；
///   今天的可抽次数 = `Double11Common.dailyDrawNum + everyDaySetting.addDouble11LotteryCnt
///   − everyDaySetting.double11LotteryCnt`（`D11DProxy.as:58`，`D11DPoolsView.as:137`）。
///   抽完即按钮置灰，**没有上限**（次数由服务端按活动发）。
/// * **激活** `scene.activityHandler.activeDouble11Dog {id, type:0}`（`D11DProxy.as:113-124`；
///   `D11DPoolsMediator.as:59-69` 里 `type:0` = 激活、`type:1` = 赠送）。每激活一张
///   消耗 **1 张同类卡**（`Double11Dog.consume_count`），给奖池加 `pool_yuanbao`。
///   未激活的卡既不能赠送，也拿不到奖池份额。
/// * 赠送 `scene.activityHandler.double11Dog2Code {id, type:1}`（`D11DProxy.as:147-157`）：
///   只有**已激活**（`dogPos[id]` 非空）且还有存量的卡才走 `type:1`
///   （`D11DPoolsView.as` 的 Item：`mcBtn.currentPage = 1`）。
///   回包带 `cdkey`（发给好友兑换用），并让 `addDouble11LotteryCnt + 1`。
/// * **使用激活码** `scene.activityHandler.double11Code2Dog {cdkey}`（`D11DProxy.as:136-145`；
///   `D11DCodeView.as:67-68` 面板上「使用」按钮发的就是 `{cdkey: 输入框内容}`），
///   回包同形整包，官方直接 `updateData` 刷新卡状态。
///
/// **我们的做法**（用户 2026-11-11 拍板）：
/// * **一个任务**把抽卡 / 激活 / 赠送收到一起，任务类型保持不变（`double11_dog`）。
/// * 任务弹窗里是一块**纯运行态的操作面板**（`editor: 'double11Dog'`，
///   见 `ui/widgets/double11_dog/editor.dart`）：点「抽 1 次 / 激活 / 赠送」
///   立刻发包并刷新卡状态，**不落任何配置**（`TaskParam.transient`）。
///   赠送码来自服务端 `codeLog`（重登后 `getDouble11Data` 会整包重建），
///   本地不存；兑换码输入框也只活在这个对话框里。
/// * **自动执行**（「运行」/ 方案步骤）：先把有存量的卡逐张激活 → 每天送**一次**
///   多余卡（挑存量最多的已激活卡）→ 用换来的次数当天再抽一次 → 把今天剩余
///   次数全部抽完。用户 2026-11-10 确认：**只要生成赠送码就加次数，不要求对方领取**。
/// * 「次数已用完」（别的档先抽过 / 已送过）按**正常收尾**处理，不当失败；
///   赠送被拒也不拖垮抽卡（记一句原因，抽卡照跑）。
///
/// 卡数据读进档补拉的 `getDouble11Data`（`PanelFacts.double11`，官方
/// `CMD_START_REQUEST_DATA` 本来就会发），不额外多读服务端。

/// ⓘ 详情：11 张卡的激活 / 存量 + 已生成的赠送码；读不到卡数据 → null。
TaskDetail? double11DogDetail(DailyContext ctx) {
  final table = ctx.tables?.call('Double11Dog');
  final data = ctx.panel?.double11;
  final cards = double11DogCards(table, data);
  if (cards == null) return null;
  final left = double11DrawLeft(
    ctx.tables?.call('Double11Common'),
    ctx.everyDay,
  );
  final gifted = double11GiftBonus(ctx.everyDay) > 0;
  final summary = <String>[
    if (left != null) '今日可抽 $left 次',
    gifted ? '今日已赠送' : '今日未赠送',
  ].join(' · ');
  final codes = double11Codes(table, data) ?? const <Double11CodeEntry>[];
  return TaskDetail(
    <DetailGroup>[
      DetailGroup(
        '神汪卡',
        const <DetailRow>[],
        table: DetailTable(
          columns: const <String>['神汪卡', '状态', '已有'],
          rows: <List<String>>[
            for (final c in cards)
              <String>[c.name, c.activated ? '已激活' : '未激活', '${c.count}'],
          ],
          tones: <List<DetailTone>>[
            for (final c in cards)
              <DetailTone>[
                DetailTone.plain,
                c.activated ? DetailTone.done : DetailTone.plain,
                c.count > 0 ? DetailTone.plain : DetailTone.gap,
              ],
          ],
        ),
      ),
      DetailGroup(
        '赠送码',
        <DetailRow>[
          if (codes.isEmpty) const DetailRow('兑换码', '还没有赠送码'),
          for (final c in codes)
            DetailRow(c.name, c.code, DetailTone.plain, c.code),
        ],
      ),
    ],
    summary: summary,
  );
}

/// 「双十一神汪卡」—— 激活 → 每天送一次 → 抽完今天的次数。
class Double11DogTask implements Task {
  const Double11DogTask();

  @override
  TaskInfo get info => TaskInfo(
        type: 'double11_dog',
        title: '双十一神汪卡',
        description: '先把有存量的卡激活，每天送一次多余卡换抽卡次数，再把今天的次数抽完。',
        group: '活动',
        sub: '活动玩法',
        routes: const <String>[
          kDouble11LotteryRoute,
          kDouble11ActivateRoute,
          kDouble11Dog2CodeRoute,
          kDouble11Code2DogRoute,
        ],
        // 抽到什么由服务端定（单包原子）。
        bagRewards: BagRewards.deferred(),
        isActivity: true,
        activityId: kDouble11DogActivityId,
        functionOpenName: 'double11Dog__0',
        statusCopy: const TaskStatusCopy(done: '今日已完成'),
        params: const <TaskParam>[
          TaskParam(
            key: 'panel',
            label: '操作面板',
            shortLabel: '操作面板',
            kind: TaskParamKind.custom,
            editor: 'double11Dog',
            wide: true,
            transient: true,
          ),
        ],
      );

  @override
  Future<TaskResult> run(TaskContext ctx) => _runDouble11Dog(ctx);
}

/// 执行本体：激活 → 赠送（含赠送次数再抽）→ 抽完剩余次数 → 兜底激活。
///
/// 顺序有讲究：
/// * 赠送前**必须先激活**（未激活的卡不能送），送出的额外次数当天就用掉；
/// * 抽卡放在赠送之后 —— 抽到的卡可能正好凑出下一张可送的；
/// * 最后再激活一次，把本次抽到的卡一起激活。
Future<TaskResult> _runDouble11Dog(TaskContext ctx) async {
  final everyDay = ctx.daily?.everyDay ?? const <String, dynamic>{};
  final common = ctx.tables?.call('Double11Common');
  final table = ctx.tables?.call('Double11Dog');
  Object? data = ctx.daily?.panel?.double11;
  final notes = <String>[];

  bool stop() =>
      ctx.aborted || ctx.stopped || (ctx.shouldStop?.call() ?? false);

  var activated = 0;
  var drawn = 0;
  var exhausted = false;
  String? drawError;
  var giftSent = false;

  // 卡数据读不到 → 只能抽卡（激活 / 赠送都判不了，不猜）。
  if (double11DogCards(table, data) == null) {
    notes.add('没读到卡数据，已跳过激活与赠送');
  } else {
    final act = await _activateOwned(ctx, data);
    activated += act.count;
    if (act.data is Map<String, Object?>) data = act.data;

    if (!stop()) {
      if (double11GiftBonus(everyDay) > 0) {
        notes.add('今日已赠送');
      } else {
        final pick = double11GiftCandidate(table, data);
        if (pick == null) {
          notes.add('没有可赠送的多余卡');
        } else {
          final resp = await safeRequest(
            ctx,
            kDouble11Dog2CodeRoute,
            <String, Object?>{'id': pick.id, 'type': 1},
          );
          if (resp == null) {
            return TaskResult.fail('赠送神汪卡「${pick.name}」失败：无回包');
          }
          if (stop()) return TaskResult.fail(ctx.summarize());
          final err = serverError(resp);
          if (err != null) {
            // 赠送被拒（多半是同账号别的档已送过）不拖垮抽卡，原因照样写进结果。
            _dropRouteFailure(ctx, kDouble11Dog2CodeRoute, err);
            ctx.log.warn('task', '赠送神汪卡「${pick.name}」失败：$err');
            notes.add('赠送未成功：$err');
          } else {
            giftSent = true;
            final body = _double11BodyOf(resp);
            if (body != null) data = body;
            final cdkey = body == null ? '' : '${body['cdkey'] ?? ''}'.trim();
            if (cdkey.isNotEmpty) {
              // 兑换码要用户自己转给好友，必须留在日志里（复制出去才能用）。
              ctx.log.info('task', '已赠送神汪卡「${pick.name}」，兑换码：$cdkey');
              notes.add('已赠送「${pick.name}」，兑换码 $cdkey');
            } else {
              notes.add('已赠送「${pick.name}」');
            }
            final bonus = await _drawGiftBonus(ctx);
            if (bonus.note.isNotEmpty) notes.add(bonus.note);
            if (bonus.drew) {
              drawn++;
              // 赠送次数抽到的卡也归我们管：别在面板里留着未激活。
              final again = await _activateOwned(ctx, data);
              activated += again.count;
              if (again.data is Map<String, Object?>) data = again.data;
            }
          }
        }
      }
    }
  }

  if (!stop()) {
    final left = double11DrawLeft(common, everyDay);
    if (left == null) {
      return const TaskResult.fail('神汪卡：缺 Double11Common 配置表');
    }
    final r = await _drawAll(ctx, left, data);
    drawn += r.drawn;
    exhausted = r.exhausted;
    drawError = r.error;
    if (r.data != null) data = r.data;
    if (r.drawn > 0) {
      final again = await _activateOwned(ctx, data);
      activated += again.count;
    }
  }

  if (ctx.aborted) return TaskResult.fail(ctx.summarize());
  if (drawError != null) {
    return TaskResult.fail('抽神汪卡失败：$drawError${_tailOf(notes)}');
  }
  final got = ctx.gainedSummary;
  if (got != null && got.isNotEmpty) notes.add(got);
  if (activated > 0) notes.add('已激活 $activated 张');

  if (drawn > 0) {
    return TaskResult.ok(_joinNotes(<String>['抽了 $drawn 次', ...notes]));
  }
  if (giftSent || notes.isNotEmpty) {
    return TaskResult.ok(_joinNotes(notes));
  }
  if (exhausted) return TaskResult.ok('今日可抽次数已用完');
  return TaskResult.ok('今日没有可执行的操作');
}

/// 逐张抽完 [left] 次；服务端说「次数用完」= 正常收尾（`exhausted`）。
Future<({int drawn, bool exhausted, String? error, Object? data})> _drawAll(
  TaskContext ctx,
  int left,
  Object? data,
) async {
  var drawn = 0;
  var exhausted = left <= 0;
  String? error;
  var latest = data;
  for (var i = 0; i < left; i++) {
    if (ctx.stopBeforeNextRound('抽神汪卡', done: drawn, total: left)) break;
    final resp = await safeRequest(
      ctx,
      kDouble11LotteryRoute,
      const <String, Object?>{},
    );
    if (resp == null) break;
    // 背包满中止 / 用户点了停止：`request` 回的是哨兵对象，别当成抽中一次。
    if (ctx.aborted || ctx.stopped) break;
    final err = serverError(resp);
    if (err != null) {
      // 「次数已用完」多半是别的档先抽过（每日计数按账号共享）→ 正常收尾。
      if (_noDrawLeftError(err)) {
        exhausted = true;
        _dropFailure(ctx, err);
      } else {
        error = err;
      }
      break;
    }
    drawn++;
    // 抽卡回包同形整包（官方 `lotteryOver → initData`），拿它做激活判据最新。
    final body = _double11BodyOf(resp);
    if (body != null) latest = body;
  }
  return (drawn: drawn, exhausted: exhausted, error: error, data: latest);
}

/// 逐张激活「有存量但未激活」的卡；返回激活张数与最新整包数据。
Future<({int count, Object? data})> _activateOwned(
  TaskContext ctx,
  Object? data,
) async {
  final table = ctx.tables?.call('Double11Dog');
  var current = data;
  var count = 0;
  for (var i = 0; i < 11; i++) {
    if (ctx.aborted || ctx.stopped || (ctx.shouldStop?.call() ?? false)) {
      break;
    }
    final targets = double11ActivateTargets(table, current);
    if (targets == null || targets.isEmpty) break;
    final card = targets.first;
    final resp = await safeRequest(
      ctx,
      kDouble11ActivateRoute,
      <String, Object?>{'id': card.id, 'type': 0},
    );
    if (resp == null) break;
    if (ctx.aborted || ctx.stopped) break;
    final err = serverError(resp);
    if (err != null) {
      ctx.log.warn('task', '激活神汪卡「${card.name}」失败：$err');
      break;
    }
    count++;
    ctx.log.info('task', '激活神汪卡「${card.name}」');
    final body = _double11BodyOf(resp);
    // 回包没带整包 → 不知道还剩哪些，别原地重试同一张。
    if (body == null) break;
    current = body;
  }
  return (count: count, data: current);
}

/// 用赠送换来的次数再抽一次；返回结果说明与「这次是否真抽到了」。
Future<({bool drew, String note})> _drawGiftBonus(TaskContext ctx) async {
  if (ctx.aborted || ctx.stopped || (ctx.shouldStop?.call() ?? false)) {
    return (drew: false, note: '');
  }
  final resp = await safeRequest(
    ctx,
    kDouble11LotteryRoute,
    const <String, Object?>{},
  );
  if (resp == null || ctx.aborted || ctx.stopped) {
    return (drew: false, note: '');
  }
  final err = serverError(resp);
  if (err != null) {
    if (_noDrawLeftError(err)) {
      // 可能被同账号的其它存档用掉了 —— 不是失败。
      _dropFailure(ctx, err);
      return (drew: false, note: '赠送次数已被其它存档用掉');
    }
    ctx.log.warn('task', '赠送后用赠送次数抽卡失败：$err');
    return (drew: false, note: '再抽一次失败');
  }
  return (drew: true, note: '用赠送次数再抽 1 次');
}

/// 回包顶层带 `data` 才算「整包卡状态」（读 / 激活 / 抽 / 送同形）。
Map<String, Object?>? _double11BodyOf(Object? resp) {
  final body = successBodyOf(resp);
  if (body == null || body['data'] is! Map) return null;
  return body;
}

/// `：A，B` / 空串。
String _tailOf(List<String> parts) {
  final text = _joinNotes(parts);
  return text.isEmpty ? '' : '：$text';
}

/// 用「，」拼结果句；空串会被跳过（`：` 后面不会出现连续逗号）。
String _joinNotes(List<String> parts) => <String>[
      for (final p in parts)
        if (p.isNotEmpty) p,
    ].join('，');

/// 服务端「今天次数已经抽完」的报错（措辞未实测，只认「次数 + 用完/不足」）。
bool _noDrawLeftError(String err) =>
    err.contains('次数') &&
    (err.contains('用完') || err.contains('不足') || err.contains('没有'));

/// 把本次「次数用完」从失败清单里摘掉（`ctx.request` 已经记过一条）。
void _dropFailure(TaskContext ctx, String err) =>
    _dropRouteFailure(ctx, kDouble11LotteryRoute, err);

/// 把某条路由的一条失败记录摘掉（`ctx.request` 记的是 `路由 → 原因`）。
void _dropRouteFailure(TaskContext ctx, String route, String err) {
  final line = '$route → $err';
  final i = ctx.failures.lastIndexOf(line);
  if (i >= 0) ctx.failures.removeAt(i);
}
