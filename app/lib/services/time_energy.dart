/// 时光能量兑换服务 —— **P0 同构 + P4 单点收口**。
///
/// 官方模块 = `modules/timeBoat`（**时光之舟**），界面上那串字叫「时光能量」。
/// 货币 = 存档 `energy`（金币子类型 `coin.energy`，`UserModelManager.as:436`），
/// 上限 = `Common` 表 `timeEnergyMax`（`TimeEnergyView.as:54,93`）。
///
/// 兑换按配置 `TimeEnergy` 表的 `type` 分流（**只有这四条**，
/// `ServerConst.as:444-452` + `TimeBoatProxy.as:34-65`）：
/// * `type=0` → `scene.activityHandler.copyBuyCountByEnergy`，body `{energyId, dungeonId}`
///   （`dungeonId` = 该行 `dungeonId` 串里「**今天已有已用次数**」的那个 mid）；
/// * `type=1` → `scene.activityHandler.buyLandformChallengeCnt`，body `{energyId}`；
/// * `type=2` → `scene.activityHandler.buyDemonTowerCnt`，body `{energyId}`；
/// * `type=4` → `scene.activityHandler.buyDungeonTreasureCnt`，body `{energyId}`。
///
/// 兑换前守卫（`TimeEnergyView.Item.updateNum` + `TimeBoatProxy.buy`，**不发包**）：
/// * 能量 < 本行 `consume_count`；
/// * 周已用（`info.everyWeekSetting.timeEnergy[energyId]`）≥ 本行 `weekChangeNum`；
/// * 目标「当前无需兑换」（各 type 判据见 [_targetOf]）。
///
/// 回包核验（硬保护，**先看回包再应用响应**）：`consume` 里**每一项**都必须是
/// `type=="coin" && subType=="energy"`；出现任何别的消耗 → **立即停止后续兑换**并写日志。
///
/// 镜像增量（P4）：兑换成功**不重读整档**，靠回包走 `SaveState.applyResponse`
/// 单点收口（`consume` 扣能量 / `everyWeekSetting` 周已用 / 各 type 的次数桶）。
///
/// 本文件属 `services/` 层，**不 import Flutter**（表查询走注入的 [tables]）。
library;

import '../core/clock.dart';
import '../core/logger.dart';
import '../core/util.dart';
import '../data/repos.dart';
import '../domain/account.dart';
import '../domain/server_code.dart';
import '../game/archive.dart';
import 'session_registry.dart';

/// 兑换路由（官方 `ServerConst.as:444-452`）。
const String kCopyBuyCountByEnergyRoute =
    'scene.activityHandler.copyBuyCountByEnergy';
const String kBuyLandformChallengeCntRoute =
    'scene.activityHandler.buyLandformChallengeCnt';
const String kBuyDemonTowerCntRoute = 'scene.activityHandler.buyDemonTowerCnt';
const String kBuyDungeonTreasureCntRoute =
    'scene.activityHandler.buyDungeonTreasureCnt';

/// 配置表名。
const String kTimeEnergyTable = 'TimeEnergy';
const String kCommonTable = 'Common';
const String kDungeonTreasureShareTable = 'DungeonTreasureShare';

/// `type` → 兑换路由（官方 `TimeBoatProxy.buy` 的四个分支）。
const Map<int, String> kTimeEnergyRoutes = <int, String>{
  0: kCopyBuyCountByEnergyRoute,
  1: kBuyLandformChallengeCntRoute,
  2: kBuyDemonTowerCntRoute,
  4: kBuyDungeonTreasureCntRoute,
};

/// 一个兑换项的展示态（UI 只读）。
class TimeEnergyItem {
  const TimeEnergyItem({
    required this.energyId,
    required this.name,
    required this.type,
    required this.cost,
    required this.weeklyMax,
    required this.weeklyUsed,
    required this.needed,
    required this.targetLabel,
    required this.mid,
    required this.blockReason,
  });

  final int energyId;
  final String name;

  /// 配置 `type`（0 / 1 / 2 / 4）。
  final int type;

  /// 每次消耗的时光能量（`consume_count`）。
  final int cost;

  /// 周额度上限（`weekChangeNum`）。
  final int weeklyMax;

  /// 周已用（`info.everyWeekSetting.timeEnergy[energyId]`）。
  final int weeklyUsed;

  /// 目标当前是否还需兑换。
  final bool needed;

  /// 目标状态文案（如「剩余 3/5 次」）。
  final String targetLabel;

  /// `type=0` 要发的 `dungeonId`（其余 type 为 null）。
  final int? mid;

  /// 不能兑换的原因（null = 可兑换）。
  final String? blockReason;

  bool get canExchange => blockReason == null;

  /// 周剩余（`max(0, 上限 − 已用)`）。
  int get weeklyRemain {
    final r = weeklyMax - weeklyUsed;
    return r > 0 ? r : 0;
  }
}

/// 时光能量面板数据（余额 + **可见**兑换项）。
class TimeEnergyBoard {
  const TimeEnergyBoard({
    required this.energy,
    required this.energyMax,
    required this.online,
    required this.items,
  });

  /// 当前时光能量（存档 `info.energy`）。
  final int energy;

  /// 上限（`Common.timeEnergyMax`；取不到为 0）。
  final int energyMax;

  /// 账号是否在线（离线也能看，只是不能兑换）。
  final bool online;

  final List<TimeEnergyItem> items;
}

/// 一次兑换的结果。
class TimeEnergyResult {
  const TimeEnergyResult({
    required this.ok,
    required this.message,
    this.done = 0,
  });

  final bool ok;

  /// 给用户看的一句话（成功小结 / 停止原因）。
  final String message;

  /// 成功兑换的次数。
  final int done;
}

/// 时光能量服务（注入 registry/repos/表查询，便于单测）。
class TimeEnergyService {
  TimeEnergyService({
    required this.registry,
    required this.repos,
    this.tables,
    this.log,
    this.clock = const SystemClock(),
  });

  final SessionRegistry registry;
  final JsonRepos repos;

  /// 配置表查询（生产 = `runtime.gameInfo.table`；测试注入固定表）。
  final Object? Function(String table)? tables;
  final Logger? log;
  final Clock clock;

  // ------------------------------------------------------------------ 读

  /// 面板数据（余额 + **可见**兑换项，按官方 `order` 排序）。拿不到存档 → null。
  ///
  /// 可见性对齐官方 `TimeEnergyView.initData`（`TimeEnergyView.as:80-86`）：
  /// 只列 `showDungeonId == -1 || 该关卡已通关` 且 `等级 >= showLevel` 的行。
  TimeEnergyBoard? board(String accountId, {required int slotIndex}) {
    final info = _infoOf(accountId, slotIndex);
    if (info == null) return null;
    final online = registry.isOnline(accountId);
    final energy = _energy(info);
    final energyMax = _commonInt('timeEnergyMax');
    // 过滤依据（**不新增服务端读取**）：存档已通关集合 + 角色等级
    // （`info.p1.level`，退回槽位探测等级）。
    final passedLevels = passedLevelsOf(info);
    final level =
        _roleLevelOf(info, repos.account(accountId)?.slotOrNull(slotIndex));

    final items = <TimeEnergyItem>[];
    for (final row in _configRows()) {
      if (!_visible(row, passedLevels, level)) continue;
      final energyId = asInt(row['id']);
      if (energyId <= 0) continue;
      final cost = asInt(row['consume_count']);
      final weeklyMax = asInt(row['weekChangeNum']);
      final weeklyUsed = _weeklyUsed(info, energyId);
      final target = _targetOf(row, info);
      items.add(TimeEnergyItem(
        energyId: energyId,
        name: '${row['name'] ?? '兑换 $energyId'}',
        type: asInt(row['type']),
        cost: cost,
        weeklyMax: weeklyMax,
        weeklyUsed: weeklyUsed,
        needed: target.needed,
        targetLabel: target.label,
        mid: target.mid,
        blockReason: _blockReason(
          online: online,
          energy: energy,
          cost: cost,
          weeklyUsed: weeklyUsed,
          weeklyMax: weeklyMax,
          needed: target.needed,
        ),
      ));
    }
    return TimeEnergyBoard(
      energy: energy,
      energyMax: energyMax,
      online: online,
      items: items,
    );
  }

  // ------------------------------------------------------------------ 兑换

  /// 兑换 [energyId] 对应的次数（每次发一条官方路由）。
  ///
  /// 每轮**先跑守卫**：能量不足 / 周额度用尽 / 当前无需兑换 → **不发包**、停止。
  /// 回包 `consume` 出现非 `coin/energy` 消耗 → **先核验、再决定是否应用响应**
  /// （不对该回包做本地投影）、停止后续兑换并写日志。
  /// 核验通过的回包才走 [SaveState.applyResponse] 增量更新本地镜像（P4，不重读整档）。
  Future<TimeEnergyResult> exchange(
    String accountId, {
    required int slotIndex,
    required int energyId,
    int times = 1,
  }) async {
    final row = _configRowById(energyId);
    if (row == null) {
      return const TimeEnergyResult(ok: false, message: '没有这个兑换项目');
    }
    final type = asInt(row['type']);
    final route = kTimeEnergyRoutes[type];
    if (route == null) {
      return TimeEnergyResult(ok: false, message: '不支持的兑换类型（type=$type）');
    }
    final name = '${row['name'] ?? '兑换 $energyId'}';
    final cost = asInt(row['consume_count']);
    final weeklyMax = asInt(row['weekChangeNum']);

    final session = registry.online(accountId);
    if (session == null) {
      return const TimeEnergyResult(ok: false, message: '请先登录该账号');
    }

    final notes = <String>[];
    var done = 0;
    for (var i = 0; i < times; i++) {
      final info = _infoOf(accountId, slotIndex);
      final energy = _energy(info);
      final used = _weeklyUsed(info, energyId);
      final target = _targetOf(row, info);

      // 守卫：不发包（对齐官方 TimeEnergyView 的 btnBuy 置灰判据）。
      if (energy < cost) {
        notes.add('停止：能量不足（$energy/$cost）');
        break;
      }
      if (used >= weeklyMax) {
        notes.add('停止：周额度已用尽（$used/$weeklyMax）');
        break;
      }
      if (!target.needed) {
        notes.add('停止：${target.label}');
        break;
      }

      final body = <String, Object?>{'energyId': energyId};
      if (type == 0) {
        if (target.mid == null) {
          notes.add('停止：没有可补次数的关卡');
          break;
        }
        body['dungeonId'] = target.mid;
      }

      Object? resp;
      try {
        resp = await session.request(route, body);
      } on Object catch (e) {
        // P1：不重试；如实把原因交给上层。
        notes.add('失败：$e');
        break;
      }
      final code = resp is Map ? asInt(resp['code'], orElse: -1) : -1;
      if (code != 200) {
        final why = serverFailureText(resp);
        notes.add('失败：$why');
        log?.warn('timeenergy', '兑换「$name」失败：$why');
        break;
      }

      // 回包核验（**先看回包再决定是否应用/继续**，对齐参考实现
      // `ref/zm5-assistant/time_energy.py:90-93`）：只准花时光能量；
      // 一旦出现点券/元宝等其它消耗 → **立刻停手**，不应用该回包、不继续兑换。
      final bad = _nonEnergyConsume(resp);
      if (bad != null) {
        log?.warn('timeenergy', '兑换「$name」回包出现非时光能量消耗，停止后续兑换：$bad');
        notes.add('停止：回包出现非时光能量消耗 $bad');
        break;
      }
      // 回包增量写进**会话存档镜像**（唯一权威源）：镜像自己发通知，UI 重算 ——
      // 不再抄进 `SlotInfo` 再落盘凑通知（2026-10-17 收口）。
      registry.saveState(accountId).applyResponse(route, resp, request: body);

      done++;
      final after = _infoOf(accountId, slotIndex);
      final nowEnergy = _energy(after);
      final nowUsed = _weeklyUsed(after, energyId);
      log?.debug(
        'timeenergy',
        '兑换「$name」第 $done 次：花 $cost 时光能量'
        '（$energy→$nowEnergy），周已用 $used→$nowUsed，${_gainLabel(type)}',
      );
      notes.add('第 $done 次：能量 $energy→$nowEnergy，'
          '周已用 $used→$nowUsed，${_gainLabel(type)}');
    }

    if (done > 0) {
      return TimeEnergyResult(ok: true, done: done, message: notes.join('；'));
    }
    return TimeEnergyResult(
      ok: false,
      message: notes.isEmpty ? '没有可兑换的次数' : notes.first,
    );
  }

  // ------------------------------------------------------------------ 内部

  /// 兑换得到的次数（写进日志的「拿到什么」）。
  String _gainLabel(int type) => switch (type) {
        0 => '关卡次数 +1',
        1 => '藏宝洞挑战次数 +1',
        2 => '镇妖塔挑战次数 +1',
        4 => '宝箱次数 +1',
        _ => '次数 +1',
      };

  /// 兑换不可用的原因（null = 可兑换）。数据判据优先于登录态。
  String? _blockReason({
    required bool online,
    required int energy,
    required int cost,
    required int weeklyUsed,
    required int weeklyMax,
    required bool needed,
  }) {
    if (energy < cost) return '能量不足';
    if (weeklyUsed >= weeklyMax) return '周额度用尽';
    if (!needed) return '当前无需兑换';
    if (!online) return '未登录';
    return null;
  }

  /// 目标「还需不需要兑换」（官方 `TimeEnergyView.Item.updateNum` /
  /// `TimeBoatProxy.buy` 的判据）。
  ({bool needed, String label, int? mid}) _targetOf(
    Map<String, Object?> row,
    Map<String, Object?>? info,
  ) {
    switch (asInt(row['type'])) {
      case 0:
        // 该行 `dungeonId` 串里存在某个 mid，今日 `dailyCount > 0`。
        final dungeon = info == null ? null : _sub(info, 'dungeon');
        for (final part in '${row['dungeonId'] ?? ''}'.split(';')) {
          final mid = int.tryParse(part.trim());
          if (mid == null) continue;
          final rec = _bucketById(dungeon, mid);
          final used = rec is Map ? asInt(rec['dailyCount']) : 0;
          if (used > 0) {
            return (needed: true, label: '关卡 $mid 今日已用 $used 次', mid: mid);
          }
        }
        return (needed: false, label: '该组关卡今日尚无已用次数', mid: null);
      case 1:
        // 剩余 = max(0, Common.cardChallengeMaxNum − 今日已用)；有已用才有意义。
        final max = _commonInt('cardChallengeMaxNum');
        final used =
            asInt(_sub(info, 'everyDaySetting')?['landformChallengeCnt']);
        final remain = (max - used) > 0 ? (max - used) : 0;
        return (needed: remain < max, label: '剩余 $remain/$max 次', mid: null);
      case 2:
        // 镇妖塔剩余次数 < 上限才有意义（`info.demonTower.count` = 剩余次数）。
        final max = _commonInt('demonTowerChallengeNumMax');
        final count = asInt(_sub(info, 'demonTower')?['count']);
        return (needed: count < max, label: '剩余 $count/$max 次', mid: null);
      case 4:
        // 共享宝箱剩余 < 上限才有意义（`info.dungeonTreasure[shareId].remainCnt`）。
        final shareId = asInt(row['dungeonTreasureShareId']);
        final remain = asInt(
            _bucketById(info?['dungeonTreasure'], shareId) is Map
                ? (_bucketById(info?['dungeonTreasure'], shareId)! as Map)[
                    'remainCnt']
                : null);
        final maxRow = _bucketById(_table(kDungeonTreasureShareTable), shareId);
        final max = maxRow is Map ? asInt(maxRow['challengeNumMax']) : 0;
        if (max <= 0) {
          // 上限拿不到 → 不猜（不判「需要」，置灰并写清原因）。
          return (needed: false, label: '剩余 $remain 次（缺上限配置）', mid: null);
        }
        return (needed: remain < max, label: '剩余 $remain/$max 次', mid: null);
    }
    return (needed: false, label: '—', mid: null);
  }

  /// 角色等级：优先进档镜像 `info.p1.level`，退回槽位探测等级。
  /// 官方 `TimeEnergyView.initData` 用 `userVo.level`（`TimeEnergyView.as:82`）。
  int _roleLevelOf(Map<String, Object?>? info, SlotInfo? slot) {
    final p1 = info?['p1'];
    final lv = p1 is Map ? asInt(p1['level']) : 0;
    return lv > 0 ? lv : (slot?.roleLevel ?? 0);
  }

  /// 官方可见性（`TimeEnergyView.as:80-86`）：`showDungeonId == -1` 或该关卡
  /// 已通关才进门；再要求 `等级 >= showLevel`。`showDungeonId` / `showLevel`
  /// 缺省（0）都视为「不拦」（内置 baseline 表不带这两个字段）。
  bool _visible(
    Map<String, Object?> row,
    Map<int, int>? passedLevels,
    int level,
  ) {
    final showDungeonId = asInt(row['showDungeonId'], orElse: 0);
    final gateOpen = showDungeonId <= 0 ||
        isNoLimit(showDungeonId) ||
        (passedLevels != null && (passedLevels[showDungeonId] ?? 0) > 0);
    if (!gateOpen) return false;
    return level >= asInt(row['showLevel'], orElse: 0);
  }

  /// 回包里第一个「非时光能量」的消耗项（null = 全是 coin/energy）。
  String? _nonEnergyConsume(Object? resp) {
    if (resp is! Map) return null;
    final consume = resp['consume'];
    if (consume is! List) return null;
    for (final e in consume) {
      if (e is! Map) continue;
      if ('${e['type']}' != 'coin' || '${e['subType']}' != 'energy') {
        return '$e';
      }
    }
    return null;
  }

  /// 在场档的整档镜像：会话镜像里**正处在**该档才返回，否则 null。
  ///
  /// 只认**唯一权威源**（`SaveState`）—— 原先「否则退回账号槽里上次投影的 `info`」
  /// 那份副本已删（2026-10-17 收口）；未进档 → null → 面板显示「该存档未读取」。
  Map<String, Object?>? _infoOf(String accountId, int slotIndex) {
    final save = registry.saveState(accountId);
    return save.isIn(slotIndex) ? save.info : null;
  }

  // ---- 配置表 ----

  Map<String, Object?> _table(String name) {
    final t = tables?.call(name);
    return t is Map ? t.cast<String, Object?>() : const <String, Object?>{};
  }

  /// `Common` 表第 1 行的整数字段。
  int _commonInt(String key) {
    final row = _table(kCommonTable)['1'];
    return row is Map ? asInt(row[key]) : 0;
  }

  /// `TimeEnergy` 全部行（按官方 `order`、次 `id` 排序）。
  List<Map<String, Object?>> _configRows() {
    final rows = <Map<String, Object?>>[];
    for (final e in _table(kTimeEnergyTable).entries) {
      final v = e.value;
      if (v is Map) {
        final m = Map<String, Object?>.from(v);
        m.putIfAbsent('id', () => asInt(e.key, orElse: asInt(m['id'])));
        rows.add(m);
      }
    }
    rows.sort((a, b) {
      final o = asInt(a['order']).compareTo(asInt(b['order']));
      return o != 0 ? o : asInt(a['id']).compareTo(asInt(b['id']));
    });
    return rows;
  }

  Map<String, Object?>? _configRowById(int energyId) {
    for (final row in _configRows()) {
      if (asInt(row['id']) == energyId) return row;
    }
    return null;
  }

  int _energy(Map<String, Object?>? info) => asInt(info?['energy']);

  /// 周已用（`info.everyWeekSetting.timeEnergy[energyId]`，key 可能是字符串）。
  int _weeklyUsed(Map<String, Object?>? info, int energyId) {
    final everyWeek = info == null ? null : _sub(info, 'everyWeekSetting');
    if (everyWeek == null) return 0;
    final te = everyWeek['timeEnergy'];
    if (te is! Map) return 0;
    return asInt(te['$energyId'] ?? te[energyId]);
  }
}

Map<String, Object?>? _sub(Map<String, Object?>? info, String key) {
  final v = info?[key];
  return v is Map ? v.cast<String, Object?>() : null;
}

/// 按 id 取子条目（Map 认数字/字符串键；List 认 `id` 字段）。
Object? _bucketById(Object? container, int id) {
  if (container is Map) {
    if (container.containsKey(id)) return container[id];
    return container['$id'];
  }
  if (container is List) {
    for (final e in container) {
      if (e is Map && asInt(e['id'], orElse: -1) == id) return e;
    }
  }
  return null;
}
