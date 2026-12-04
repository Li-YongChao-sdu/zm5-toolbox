/// 「灵宠采集」的手动操作（采集 / 领取 / 召回）—— **只由配置对话框里的按钮触发**。
///
/// 与 `tasks/pet_collect.dart` 的分工（用户 2026-10-23）：
/// * 任务自动执行：先领已到点的位，再按配置开新位；**永不召回**。
/// * 这里的「召回」只响应用户自己点按钮（`resetCollect`），任务不会调它。
///
/// 每个操作 = 一条官方路由 + 回包一处消费：
/// 1. 取在线会话（`registry.online`）—— 未登录 → 直接返回失败，不发包；
/// 2. `session.request(route, body)`；
/// 3. 成功（`code == 200`）→ `registry.saveState(id).applyResponse(...)`
///    更新会话存档镜像（P4）；失败**不伪造成功、不动镜像**。
///
/// 路由依据（`swf/decompiled/scripts/modules/collect/`）：
/// * 采集 `scene.petHandler.collect {collectId, entityId, gear, pos}` —— `CollectProxy.collectStart`
/// * 领取 `scene.petHandler.getCollectReward {pos, double:0, must:0}` —— `CollectProxy.collectReward`
/// * 召回 `scene.petHandler.resetCollect {pos}` —— `CollectProxy.removeData`
///   （`CollectMediator.as:67-69` 的 `btn_return`）
///
/// 本文件属 `services/` 层，**不 import Flutter**。
library;

import '../core/util.dart';
import '../domain/mirror.dart' show successBodyOf;
import '../domain/pet_collect.dart';
import '../domain/server_code.dart';
import 'session_registry.dart';

/// 一次采集位操作的结果。
class PetCollectOpResult {
  const PetCollectOpResult({
    required this.ok,
    this.message = '',
    this.response,
  });

  /// 是否成功（服务端 `code == 200`）。
  final bool ok;

  /// 给用户看的一句话（成功 / 失败原因）。
  final String message;

  /// 原始回包（UI 正常不展示，留给需要时排查）。
  final Object? response;
}

/// 灵宠采集的手动操作。
///
/// 依赖按「发包 / 回包消费 / 读镜像」三个原始能力注入，便于单测与 widget 测试
/// 用假会话构造；生产走 [PetCollectOps.online]。
class PetCollectOps {
  PetCollectOps({
    required this.send,
    this.onResponse,
    this.snapshot,
    this.clock,
  });

  /// 生产构造：账号的在线会话 + 会话存档镜像。
  factory PetCollectOps.online(SessionRegistry registry, String accountId) {
    return PetCollectOps(
      send: (route, body) {
        final session = registry.online(accountId);
        if (session == null) throw StateError('请先登录该账号');
        return session.request(route, body);
      },
      onResponse: (route, resp, {Object? request}) =>
          registry.saveState(accountId).applyResponse(
                route,
                resp,
                request: request,
              ),
      snapshot: () => registry.saveState(accountId).info,
      clock: () => registry.saveState(accountId).serverTime,
    );
  }

  /// 发包原语（生产 = `GameSession.request`）。
  final Future<Object?> Function(String route, Object? body) send;

  /// 成功回包的消费点（生产 = `SaveState.applyResponse`；null = 只读测试）。
  final void Function(String route, Object? resp, {Object? request})? onResponse;

  /// 读会话存档镜像（生产 = `registry.saveState(id).info`；null = 没有镜像）。
  final Object? Function()? snapshot;

  /// 会话镜像里推出来的**当前服务器时间**（`SaveState.serverTime`；
  /// null = 没接镜像，退回界面打开对话框时那份 `DailyContext.serverTime`）。
  final DateTime Function()? clock;

  /// 会话存档镜像里的 `info`（还没进档 / 只读测试 → null）。
  Object? get info => snapshot?.call();

  /// 当前服务器时间（没接会话镜像 → null，界面退回 `DailyContext.serverTime`）。
  DateTime? get serverTime => clock?.call();

  /// 开始采集（官方 `btn_add` / `btn_reGo` → `collectStart`）。
  Future<PetCollectOpResult> collect({
    required int pos,
    required int collectId,
    required String entityId,
    required int gear,
  }) =>
      _request(
        kPetCollectRoute,
        <String, Object?>{
          'collectId': collectId,
          'entityId': entityId,
          'gear': gear,
          'pos': pos,
        },
        okMessage: '已开始采集',
      );

  /// 领取（官方 `btn_get`；免费档 `double:0 / must:0`）。
  Future<PetCollectOpResult> claim(int pos) async {
    final r = await _request(
      kPetCollectClaimRoute,
      <String, Object?>{'pos': pos, 'double': 0, 'must': 0},
      okMessage: '已领取',
    );
    if (r.ok) _ensureSlotGone(kPetCollectClaimRoute, r.response, pos);
    return r;
  }

  /// 召回（官方 `btn_return`）—— **只由用户手动点击触发**。
  Future<PetCollectOpResult> recall(int pos) async {
    final r = await _request(
      kPetCollectRecallRoute,
      <String, Object?>{'pos': pos},
      okMessage: '已召回',
    );
    if (r.ok) _ensureSlotGone(kPetCollectRecallRoute, r.response, pos);
    return r;
  }

  Future<PetCollectOpResult> _request(
    String route,
    Map<String, Object?> body, {
    required String okMessage,
  }) async {
    Object? resp;
    try {
      resp = await send(route, body);
    } on Object catch (e) {
      // P1：不重试；如实把原因交给上层。
      return PetCollectOpResult(ok: false, message: '$e');
    }
    final code = resp is Map ? asInt(resp['code'], orElse: -1) : -1;
    if (code != 200) {
      return PetCollectOpResult(
        ok: false,
        message: serverFailureText(resp),
        response: resp,
      );
    }
    onResponse?.call(route, resp, request: body);
    return PetCollectOpResult(ok: true, message: okMessage, response: resp);
  }

  /// 领取 / 召回成功后，回包**没显式给这一位**时把本地该位清掉。
  ///
  /// 实测回包常见形态是 `collectData: {}`（整表空）；按位合并不会动旧值，
  /// 界面就会一直停在「可领取 / 采集中」。`resetCollect` 的官方语义也是
  /// 「这一位没了」，所以只在这一种情况下补一次按位清空，不编造别的字段。
  /// （任务执行里同一口径：`runPetCollect` 领取后按位清空。）
  void _ensureSlotGone(String route, Object? resp, int pos) {
    final body = successBodyOf(resp);
    final data = body?['collectData'];
    if (data is Map && data.containsKey('$pos')) return;
    onResponse?.call(
      route,
      <String, Object?>{
        'code': 200,
        'collectData': <String, Object?>{'$pos': null},
      },
    );
  }
}
