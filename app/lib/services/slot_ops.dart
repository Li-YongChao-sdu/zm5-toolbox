import '../core/clock.dart';
import '../core/logger.dart';
import '../core/util.dart';
import '../data/repos.dart';
import '../domain/account.dart';
import '../domain/server_code.dart' show kCodeSecondPassword;
import '../game/archive.dart';
import '../game/session.dart';
import '../tasks/newbie_welfare.dart';
import '../tasks/service/executability_engine.dart';
import '../tasks/task.dart' show getDailyTaskInfo;
import 'function_open_catalog.dart';
import 'login_flow.dart';
import 'panel_facts.dart';
import 'save_state.dart';
import 'snapshot_service.dart';

// 注：原先两个「把 entry 抄进 `SlotInfo`」的 helper（`fillBagFromEntry` /
// `fillInfoFromEntry`）已删（2026-10-17 收口，P4）—— 存档内容（整档 / 背包）的
// **唯一权威源是会话镜像 `SaveState`**（本文件进档时把整档写进它），不再是账号槽。

/// 探测槽位是否有徒弟：官方 `getApprenticeshipSimpleData` 的 `my.userdata` 非空
/// （`TSManager.hasStudent = myStudentVos.length > 0`）。
/// 未解锁 / 无关系 / 异常 → false（不抛）。
Future<bool> fetchHasStudent(GameSession session) async {
  try {
    final resp = await session.request(
      'scene.apprenticeshipHandler.getApprenticeshipSimpleData',
      <String, Object?>{},
    );
    final my = (resp is Map) ? resp['my'] : null;
    if (my is Map) {
      final ud = my['userdata'];
      if (ud is Map) return ud.isNotEmpty;
      if (ud is List) return ud.isNotEmpty;
    }
  } on Object catch (_) {
    // 未解锁 / 无师徒关系 / 网络失败 → 视为没有徒弟
  }
  return false;
}

/// 存档槽操作：进入 / 删除 / 创建存档档（动作序列对齐官方）。
///
/// 需要自建临时连接时（删 / 建档且未复用在线连接）经 [flow] 走凭据链——
/// 与「登录」共用同一套换 token / 连接语义，不自造第二条通道。
class SlotOps {
  SlotOps({
    required this.repos,
    required this.log,
    this.clock = const SystemClock(),
    this.snapshots,
    required this.flow,
    this.engine,
  });

  final JsonRepos repos;
  final Logger log;

  /// 时钟（默认系统时间；单测注入 `FakeClock`）。
  final Clock clock;

  /// 进入档记开局资产快照用（可空 = 不记）。
  final SnapshotService? snapshots;

  /// 连接来源（离线删 / 建档时自建临时连接）。
  final AccountLoginFlow flow;

  /// 可执行性引擎：进档后用它判断六类新手福利是否已结束（可空 = 不裁）。
  final ExecutabilityEngine? engine;

  /// **进入存档档**（官方「选档进入游戏」`EnterRecordCmd.as:88-104`）：
  /// **幂等** —— 已在场直接复用（返回 `false`，不发包），首次 / 换档才读一次
  /// 整档。整档进会话镜像 [save]（含 `auth.user` 的点券/元宝/经书覆盖，
  /// 官方 `StartGameCmd.as:40-47`）—— **它是存档内容的唯一权威源**（§0.3）；
  /// 槽位只回填**元数据**（角色名 / 等级 / 师徒关系，官方
  /// `StartRequestDataCmd` 拉 teacherStudent），最后记一份**开局资产快照**。
  Future<bool> enterSlot(
    Account a,
    int index, {
    required GameSession session,
    required SaveState save,
    Object? Function(String table)? tables,
  }) async {
    if (save.isIn(index)) return false;
    final body = await session.entry(index: index);
    save.enter(index, body, authBody: session.authBody);

    // entry 的角色名/等级回填（auth 的 records 可能滞后）—— **元数据**，落
    // `SlotInfo`；存档内容本身只进镜像（不抄副本）。

    final data = SaveData(body);
    final slot = a.slotOrNull(index);
    if (slot != null && data.valid) {
      slot
        ..roleName = data.roleName
        ..roleLevel = data.roleLevel;
      if (data.roleName2.isNotEmpty) {
        slot
          ..roleName2 = data.roleName2
          ..roleLevel2 = data.roleLevel2;
      }
    }
    // 官方 `CMD_START_REQUEST_DATA`（`EnterRecordCmd.as:180`）：进档后补拉面板数据
    // （邮件 / 神秘商店 / 双十一 / 师徒简单数据 4 条；黑市按官方时机才拉、我们进档
    // 多拉 —— P0 偏差 §8.8），逐条容错。
    // 回包并进会话镜像复用 `SaveState.applyResponse` 的**单点收口**（不另开通道）。
    // 注：竞技场/斗宠的「本周已打」**不在这里补读** —— 进档整档 `everyWeekSetting`
    // 里就有（2026-10-15 真服实测定案，见 `docs/DEV.md §0` 行为差异 #10）。
    final facts = await fetchPanelFacts(
      (route) => session.request(route, <String, Object?>{}),
      log,
      tables: tables,
      serverTime: save.serverTime,
      clock: clock,
      onResponse: (route, resp) =>
          save.applyResponse(route, resp, request: const <String, Object?>{}),
    );
    save.setPanelFacts(facts);
    slot?.hasStudent = facts.hasStudent;
    if (slot != null) _pruneExpiredNewbieSteps(a, slot, save, tables);
    await repos.putAccount(a);

    await snapshots?.record('${a.id}:$index', save.snapshot());
    log.debug('login', '${a.label} 进入档$index');
    return true;
  }

  /// 进档后裁掉方案里**已经结束**的六类新手福利步骤（用户 2026-11-13）。
  ///
  /// 只在拿到整档后做（过期时间来自存档 / 服务器时间，离线判不了）；
  /// 判据复用可执行性引擎的「活动已结束」，**判不了的不删**。
  /// 结果随 [enterSlot] 的同一次 `putAccount` 落盘，不额外写盘。
  void _pruneExpiredNewbieSteps(
    Account a,
    SlotInfo slot,
    SaveState save,
    Object? Function(String table)? tables,
  ) {
    final engine = this.engine;
    if (engine == null || slot.plans.isEmpty) return;
    final types = <String>{
      for (final plan in slot.plans)
        for (final step in plan.steps)
          if (kNewbieWelfareTaskTypes.contains(step.taskType)) step.taskType,
    };
    if (types.isEmpty) return;

    final ended = <String>{};
    try {
      final ctx = save.buildContext(
        slotInfo: slot,
        catalog: FunctionOpenCatalog(),
        hasStudent: slot.hasStudent,
        tables: tables,
        accountId: a.id,
      );
      for (final type in types) {
        final info = getDailyTaskInfo(type);
        if (info == null) continue;
        final result = engine.evaluate(info, ctx);
        if (result.reasons.any(isActivityEndedReason)) ended.add(type);
      }
    } on Object catch (e) {
      // 判不了就不删，绝不因为一次异常把用户的方案步骤吃掉。
      log.warn('plan', '${a.label} 档${slot.index} 检查新手福利过期失败：$e');
      return;
    }

    final removed = pruneExpiredNewbieWelfare(slot, ended);
    if (removed > 0) {
      log.info(
        'plan',
        '${a.label} 档${slot.index} 自动移除 $removed 个已过期的新手福利步骤'
        '（${ended.join('、')}）',
      );
    }
  }

  /// 删除存档槽（动作序列对齐官方 `RecordMediator.as`）：
  /// 最后一个存档先拦（`createRemoveWarnBar` 的 `recordCount==1` 分支）→
  /// 连接 → `connector.roleHandler.deleteRecord {index}` → 200 本地清槽落盘
  /// （官方 `removeRecordByIndex` + 面板刷新；日常方案是本地配置，保留）。
  /// 非 200 原样抛给 UI 报错。四字「确认删除」输入门控在 UI 对话框。
  Future<void> deleteSlot(
    Account a,
    int index, {
    required SettingsRepo settings,
    GameSession? reuse,
  }) async {
    if (a.slots.where((s) => s.occupied).length <= 1) {
      throw const SessionException('最后一个存档不能删除');
    }
    final owned = reuse == null;
    final session = reuse ?? await flow.connect(a, settings: settings);
    try {
      final resp = await session.request(
        'connector.roleHandler.deleteRecord',
        <String, Object?>{'index': index},
      );
      final code = codeOf(resp);
      if (code != 200) {
        // 二级密码是**用户可处理**的两种明确结果，不要把原始 JSON 甩到界面上。
        if (code == kCodeSecondPassword) {
          throw const SessionException('二级密码错误，请到账号页重新解锁');
        }
        if (resp is Map && resp['secondPassword'] == true) {
          throw const SessionException('需要二级密码，请到账号页解锁');
        }
        throw SessionException('删除档$index 失败：${clip(Logger.dump(resp), 300)}');
      }
      final s = a.slotOrNull(index);
      if (s != null) {
        s
          ..status = 0
          ..roleName = ''
          ..roleLevel = 0
          ..roleName2 = ''
          ..roleLevel2 = 0
          ..probedAt = clock.now();
        await repos.putAccount(a);
      }
      log.info('login', '${a.label} 删除档$index 成功');
    } finally {
      if (owned) {
        try {
          await session.close();
        } on Object {
          /* 已断开 */
        }
      }
    }
  }

  /// 创建存档（动作序列对齐官方 `CreateRoleMediator.as`）：
  /// 连接 → `connector.roleHandler.createRecord
  /// {index, isNewPlayer, roleId1[, roleId2]}`（body 见
  /// `CreateRoleModule.data`）→ 200 用回包 `record` 本地建槽
  /// （官方 `buildFromObject(record)`；我们不进游戏，探测由用户再点）。
  /// [roleIds] 1 个=单角色、2 个=双角色；非 200 原样抛给 UI 报错。
  Future<void> createSlot(
    Account a,
    int index, {
    required List<int> roleIds,
    required SettingsRepo settings,
    GameSession? reuse,
  }) async {
    if (roleIds.isEmpty || roleIds.length > 2) {
      throw const SessionException('创建存档需要 1~2 个职业');
    }
    final owned = reuse == null;
    final session = reuse ?? await flow.connect(a, settings: settings);
    try {
      final resp = await session.request(
        'connector.roleHandler.createRecord',
        <String, Object?>{
          'index': index,
          'isNewPlayer': true,
          'roleId1': roleIds.first,
          if (roleIds.length > 1) 'roleId2': roleIds[1],
        },
      );
      final code = codeOf(resp);
      if (code != 200) {
        throw SessionException('创建档$index 失败：${clip(Logger.dump(resp), 300)}');
      }
      final s = a.slotOrNull(index);
      if (s != null) {
        final rec = (resp is Map && resp['record'] is Map)
            ? resp['record'] as Map
            : null;
        String nameOf(Object? p) =>
            (p is Map &&
                p['name'] is String &&
                (p['name'] as String).isNotEmpty)
            ? p['name'] as String
            : '';
        int levelOf(Object? p) =>
            (p is Map && p['level'] is num) ? (p['level'] as num).toInt() : 0;
        s
          ..status = 1
          ..roleName = nameOf(rec?['p1'])
          ..roleLevel = levelOf(rec?['p1'])
          ..roleName2 = nameOf(rec?['p2'])
          ..roleLevel2 = levelOf(rec?['p2'])
          ..probedAt = clock.now();
        await repos.putAccount(a);
      }
      log.info('login', '${a.label} 创建档$index 成功  职业=$roleIds');
    } finally {
      if (owned) {
        try {
          await session.close();
        } on Object {
          /* 已断开 */
        }
      }
    }
  }
}
