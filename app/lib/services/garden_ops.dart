/// 「联盟药园」的手动操作（刷新 / 种植 / 收集 / 铲除 / 浇琼浆）——
/// **只由配置对话框里的按钮触发**。
///
/// 与 `tasks/garden.dart` 的分工（同灵宠采集的口径）：
/// * 任务自动执行：按策略读 → 浇满/等 → 收 → 铲 → 种；
/// * 这里每个按钮**只发用户点的那一条**，不替用户决定下一步。
///
/// 每个操作 = 一条官方路由 + 回包一处消费：
/// 1. 取在线会话（`registry.online`）—— 未登录 → 直接返回失败，不发包；
/// 2. `session.request(route, body)`；
/// 3. 成功（`code == 200`）→ `registry.saveState(id).applyResponse(...)`
///    更新会话存档镜像（P4）；失败**不伪造成功、不动镜像**。
///
/// 路由依据（`swf/decompiled/scripts/modules/garden/`）：
/// * 读 `scene.gardenHandler.getGardenInfo {}` —— `GardenProxy.getInfo:44-47`
/// * 种 `scene.gardenHandler.sow {plantId, soilIndex, type:0}` —— `GardenBagMediator:26-39`
/// * 收 `scene.gardenHandler.pick` / 铲 `scene.gardenHandler.uproot` /
///   浇琼浆 `scene.gardenHandler.fertilization` —— 同一个 body
///   `{plantId, soilIndex, ticket, targetId}`（`GardenSoilView.menuBackFunction:307-317`
///   + `Soil.removeCdParam:113-120`）
///
/// **不做**：开垦（`activeSoil`，要花个人贡献 / 点券）、点券催熟
/// （`matureWithTicket`，`guard.json` 里是点券路由）、盟友药园的任何读取。
///
/// 本文件属 `services/` 层，**不 import Flutter**。
library;

import '../core/util.dart';
import '../domain/garden.dart';
import '../domain/mirror.dart' show successBodyOf;
import '../domain/server_code.dart';
import 'session_registry.dart';

/// 一次药园操作的结果。
class GardenOpResult {
  const GardenOpResult({required this.ok, this.message = '', this.response});

  /// 是否成功（服务端 `code == 200`）。
  final bool ok;

  /// 给用户看的一句话（成功 / 失败原因）。
  final String message;

  /// 原始回包（UI 正常不展示，留给需要时排查）。
  final Object? response;
}

/// 联盟药园的手动操作。
///
/// 依赖按「发包 / 回包消费 / 读镜像」三个原始能力注入，便于单测与 widget 测试
/// 用假会话构造；生产走 [GardenOps.online]。
class GardenOps {
  GardenOps({required this.send, this.onResponse, this.snapshot, this.clock});

  /// 生产构造：账号的在线会话 + 会话存档镜像。
  factory GardenOps.online(SessionRegistry registry, String accountId) {
    return GardenOps(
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

  /// 会话镜像里推出来的**当前服务器时间**（null = 没接镜像）。
  final DateTime Function()? clock;

  /// 会话存档镜像里的 `info`。
  Object? get info => snapshot?.call();

  /// 当前服务器时间（没接会话镜像 → null）。
  DateTime? get serverTime => clock?.call();

  /// 镜像里的药园（没读到 → null）。
  GardenState? get state => gardenStateOf(info);

  /// 药园主人 uid（每个动作的 `targetId` 都带它）。
  int get targetId => state?.uid ?? 0;

  /// 读一次药园（官方打开面板时发的同一条路由）。
  Future<GardenOpResult> refresh() =>
      _request(kGardenInfoRoute, <String, Object?>{}, okMessage: '已刷新');

  /// 种下（官方 `btn_add`：`sow`）。
  Future<GardenOpResult> sow({
    required int pos,
    required int plantId,
  }) => _request(
    kGardenSowRoute,
    <String, Object?>{'plantId': plantId, 'soilIndex': pos, 'type': 0},
    okMessage: '已种下',
  );

  /// 收保底（官方 `btn_pick` / 一键收取：`pick`）。
  Future<GardenOpResult> pick({
    required int pos,
    required int plantId,
  }) => _request(kGardenPickRoute, _soilBody(pos, plantId), okMessage: '已收获');

  /// 铲除（官方 `btn_uproot` / 一键清地：`uproot`）。
  ///
  /// 成功后若回包没把这一位移掉，按官方客户端口径在本地把它清空
  /// （`GardenProxy.uprootBack` → `REMOVE_PLANT` → `Soil.removeData`）。
  Future<GardenOpResult> uproot({
    required int pos,
    required int plantId,
  }) async {
    final r = await _request(
      kGardenUprootRoute,
      _soilBody(pos, plantId),
      okMessage: '已铲除',
    );
    if (r.ok) _ensureSlotGone(r.response, pos);
    return r;
  }

  /// 浇琼浆（官方 `btn_fertilization`：`fertilization`）—— 一次换一个果实，
  /// 消耗 `fertilizePropNum` 个琼浆道具。**只由用户手动点 / 任务按开关调**。
  Future<GardenOpResult> pulp({
    required int pos,
    required int plantId,
  }) => _request(kGardenPulpRoute, _soilBody(pos, plantId), okMessage: '已浇琼浆');

  /// 三个地块动作共用的 body（官方 `removeCdParam` + `targetId`）。
  Map<String, Object?> _soilBody(int pos, int plantId) => <String, Object?>{
    'plantId': plantId,
    'soilIndex': pos,
    'ticket': 0,
    'targetId': targetId,
  };

  Future<GardenOpResult> _request(
    String route,
    Map<String, Object?> body, {
    required String okMessage,
  }) async {
    Object? resp;
    try {
      resp = await send(route, body);
    } on Object catch (e) {
      // P1：不重试；如实把原因交给上层。
      return GardenOpResult(ok: false, message: '$e');
    }
    final code = resp is Map ? asInt(resp['code'], orElse: -1) : -1;
    if (code != 200) {
      return GardenOpResult(
        ok: false,
        message: serverFailureText(resp),
        response: resp,
      );
    }
    onResponse?.call(route, resp, request: body);
    return GardenOpResult(ok: true, message: okMessage, response: resp);
  }

  /// 铲除成功后，回包**没把这一位移掉**时在本地清掉它（官方客户端同款）。
  ///
  /// 只在这一种情况下补一次「这一位没了」，不编造别的字段。
  void _ensureSlotGone(Object? resp, int pos) {
    final body = successBodyOf(resp);
    final garden = body?['garden'];
    final soil = garden is Map ? garden['soil'] : null;
    if (soil is Map && !soil.containsKey('$pos')) return; // 回包已经移掉
    final current = info;
    final cur = current is Map ? current['garden'] : null;
    final patched = gardenRemoveSoil(cur, pos);
    if (identical(patched, cur)) return;
    onResponse?.call(kGardenUprootRoute, <String, Object?>{
      'code': 200,
      'garden': patched,
    });
  }
}
