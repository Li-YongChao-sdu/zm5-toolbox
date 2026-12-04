/// 「双十一神汪卡」的手动操作（抽卡 / 激活 / 赠送 / 兑换激活码）——
/// **只由操作面板里的按钮触发**，不落任何配置。
///
/// 与 `tasks/double11_dog.dart` 的分工：
/// * 任务自动执行：先激活 → 每天送一次 → 抽完今天的次数（无人值守）；
/// * 这里的按钮 = 用户当场点一下、立刻发包、界面立刻刷新（抽 1 次 / 激活 / 赠送）。
///
/// 卡状态与赠送码都来自服务端 `codeLog`（`DoubleDogVo.codeLog = param1.codeLog`），
/// 重登后由 `getDouble11Data` 整包重建 —— 所以本地**不存**任何兑换码 / 勾选项。
///
/// 每个操作 = 一条官方路由 + 回包一处消费（与 `services/pet_collect_ops.dart` 同构）：
/// 1. `send(route, body)`；
/// 2. 成功（`code == 200`）→ `onResponse`（生产 = `SaveState.applyResponse`，
///    卡状态与 `everyDaySetting` 次数一起写进镜像）；
/// 3. 失败**不伪造成功、不动镜像**，把 `serverFailureText` 交回界面。
///
/// 路由依据（`swf/decompiled/scripts/modules/double11Dog/`）：
/// * 抽卡 `scene.activityHandler.double11Lottery {}` —— `D11DProxy.as:159-168`
/// * 激活 `scene.activityHandler.activeDouble11Dog {id, type:0}` —— `D11DProxy.as:113-124`
/// * 赠送 `scene.activityHandler.double11Dog2Code {id, type:1}` —— `D11DProxy.as:147-157`
/// * 兑换 `scene.activityHandler.double11Code2Dog {cdkey}` —— `D11DProxy.as:136-145`
///
/// 本文件属 `services/` 层，**不 import Flutter**。
library;

import '../core/util.dart';
import '../domain/double11_dog.dart';
import '../domain/mirror.dart' show successBodyOf;
import '../domain/panel_facts.dart';
import '../domain/server_code.dart';
import 'session_registry.dart';

/// 一次神汪卡操作的结果。
class Double11DogOpResult {
  const Double11DogOpResult({
    required this.ok,
    this.message = '',
    this.response,
  });

  /// 是否成功（服务端 `code == 200`）。
  final bool ok;

  /// 给用户看的一句话（成功 / 失败原因）。
  final String message;

  /// 原始回包（界面正常不展示，留给需要时排查）。
  final Object? response;
}

/// 神汪卡的手动操作。
///
/// 依赖按「发包 / 回包消费 / 读镜像」三个原始能力注入，便于单测与 widget 测试
/// 用假会话构造；生产走 [Double11DogOps.online]。
class Double11DogOps {
  Double11DogOps({
    required this.send,
    this.onResponse,
    this.snapshotData,
    this.snapshotEveryDay,
  });

  /// 生产构造：账号的在线会话 + 会话存档镜像。
  factory Double11DogOps.online(SessionRegistry registry, String accountId) {
    return Double11DogOps(
      send: (route, body) {
        final session = registry.online(accountId);
        if (session == null) throw StateError('请先登录该账号');
        return session.request(route, body);
      },
      onResponse: (route, resp, {Object? request}) => registry
          .saveState(accountId)
          .applyResponse(route, resp, request: request),
      snapshotData: () => registry.saveState(accountId).panel.double11,
      snapshotEveryDay: () {
        final raw = registry.saveState(accountId).info?['everyDaySetting'];
        return raw is Map
            ? raw.cast<String, Object?>()
            : const <String, Object?>{};
      },
    );
  }

  /// 发包原语（生产 = `GameSession.request`）。
  final Future<Object?> Function(String route, Object? body) send;

  /// 成功回包的消费点（生产 = `SaveState.applyResponse`；null = 只读测试）。
  final void Function(String route, Object? resp, {Object? request})? onResponse;

  /// 读会话存档里的卡状态整包（`PanelFacts.double11`）。
  final Object? Function()? snapshotData;

  /// 读会话存档里的 `everyDaySetting`（抽卡次数 / 赠送次数）。
  final Map<String, Object?> Function()? snapshotEveryDay;

  /// 卡状态整包（`{data: {...}, everyDaySetting: {...}}`；没进档 → null）。
  Object? get double11 => snapshotData?.call();

  /// 每日计数（`double11LotteryCnt` / `addDouble11LotteryCnt`；没进档 → 空表）。
  Map<String, Object?> get everyDay =>
      snapshotEveryDay?.call() ?? const <String, Object?>{};

  /// 抽 **1** 次（官方 `double11Lottery {}`）。
  Future<Double11DogOpResult> draw() => _request(
        kDouble11LotteryRoute,
        const <String, Object?>{},
        okMessage: '已抽 1 次',
      );

  /// 激活一张（官方 `activeDouble11Dog {id, type:0}`）。
  Future<Double11DogOpResult> activate(int id, String name) => _request(
        kDouble11ActivateRoute,
        <String, Object?>{'id': id, 'type': 0},
        okMessage: '已激活「$name」',
      );

  /// 把所有「有存量但未激活」的卡逐张激活。
  ///
  /// 每成功一张就按**回包里最新的卡状态**重算下一个目标（不原地重试同一张）；
  /// 回包没带整包 → 停手，别拿旧状态猜。
  Future<Double11DogOpResult> activateAll(Object? table) async {
    var count = 0;
    var latest = double11;
    for (var i = 0; i < 11; i++) {
      final targets = double11ActivateTargets(table, latest);
      if (targets == null || targets.isEmpty) break;
      final card = targets.first;
      final r = await _request(
        kDouble11ActivateRoute,
        <String, Object?>{'id': card.id, 'type': 0},
        okMessage: '已激活「${card.name}」',
      );
      if (!r.ok) {
        final tail = count == 0 ? '' : '已激活 $count 张，';
        return Double11DogOpResult(
          ok: false,
          message: '$tail${r.message}',
          response: r.response,
        );
      }
      count++;
      final body = successBodyOf(r.response);
      if (body == null || body['data'] is! Map) break;
      latest = body;
    }
    return Double11DogOpResult(ok: true, message: '已激活 $count 张');
  }

  /// 赠送一张（官方 `double11Dog2Code {id, type:1}`）；回包 `cdkey` 写进提示。
  Future<Double11DogOpResult> gift(int id, String name) async {
    final r = await _request(
      kDouble11Dog2CodeRoute,
      <String, Object?>{'id': id, 'type': 1},
      okMessage: '已赠送「$name」',
    );
    if (!r.ok) return r;
    final body = successBodyOf(r.response);
    final cdkey = body == null ? '' : '${body['cdkey'] ?? ''}'.trim();
    if (cdkey.isEmpty) return r;
    return Double11DogOpResult(
      ok: true,
      message: '已赠送「$name」，兑换码 $cdkey',
      response: r.response,
    );
  }

  /// 兑换好友给的激活码（官方 `double11Code2Dog {cdkey}`）。
  Future<Double11DogOpResult> redeem(String cdkey) => _request(
        kDouble11Code2DogRoute,
        <String, Object?>{'cdkey': cdkey},
        okMessage: '已兑换激活码',
      );

  Future<Double11DogOpResult> _request(
    String route,
    Map<String, Object?> body, {
    required String okMessage,
  }) async {
    Object? resp;
    try {
      resp = await send(route, body);
    } on Object catch (e) {
      // P1：不重试；如实把原因交给上层。
      return Double11DogOpResult(ok: false, message: '$e');
    }
    final code = resp is Map ? asInt(resp['code'], orElse: -1) : -1;
    if (code != 200) {
      return Double11DogOpResult(
        ok: false,
        message: serverFailureText(resp),
        response: resp,
      );
    }
    onResponse?.call(route, resp, request: body);
    return Double11DogOpResult(ok: true, message: okMessage, response: resp);
  }
}
