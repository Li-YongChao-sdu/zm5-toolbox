import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show ValueNotifier;

import '../core/asset_reader.dart';
import '../core/logger.dart';
import '../domain/function_open.dart';

/// 纯类型（`ActivityEntry` / `UnlockResult` / `FunctionOpenCatalogBase`）已迁到
/// `domain/function_open.dart`（tasks 只认 domain，不再反向依赖 services，见该文件注释）。
/// **re-export** 保持原有 `import '.../services/function_open_catalog.dart'` 的调用方不变。
export '../domain/function_open.dart';

class FunctionOpenEntry {
  final int id;
  final String name;
  final String content;
  final int level;

  /// 解锁需要的通关副本 id 列表（`dungeonId` 字段，支持 `"a;b"` 多副本全部通关）。
  /// 空 = 无副本要求。官方 `Unify.checkOpen` 的 `dungeonId` 分支同源。
  final List<int> dungeonIds;

  final int taskId;
  final int activityId;
  final int hideAfterDungeonId;
  final int roleConditions;

  FunctionOpenEntry({
    required this.id,
    required this.name,
    required this.content,
    required this.level,
    required this.dungeonIds,
    required this.taskId,
    required this.activityId,
    required this.hideAfterDungeonId,
    required this.roleConditions,
  });

  factory FunctionOpenEntry.fromJson(Map<String, dynamic> json) {
    return FunctionOpenEntry(
      id: json['id'] as int,
      name: json['name'] as String,
      content: json['content'] as String,
      level: json['level'] as int,
      dungeonIds: _parseDungeons(json['dungeonId']),
      taskId: json['taskId'] is int
          ? json['taskId'] as int
          : int.tryParse(json['taskId'].toString()) ?? 0,
      activityId: json['activityId'] is int
          ? json['activityId'] as int
          : int.tryParse(json['activityId'].toString()) ?? 268435455,
      hideAfterDungeonId: json['hideAfterDungeonId'] is int
          ? json['hideAfterDungeonId'] as int
          : int.tryParse(json['hideAfterDungeonId'].toString()) ?? 0,
      roleConditions: json['roleConditions'] is int
          ? json['roleConditions'] as int
          : int.tryParse(json['roleConditions'].toString()) ?? 0,
    );
  }

  /// `"12"` / `"100204;67"` → `[12]` / `[100204, 67]`；`0`/`-1`/空 → `[]`。
  static List<int> _parseDungeons(Object? raw) {
    if (raw == null) return const <int>[];
    final out = <int>[];
    for (final part in '$raw'.split(';')) {
      final id = int.tryParse(part.trim());
      if (id != null && id > 0) out.add(id);
    }
    return out;
  }
}

class MonthCardConfig {
  final int id;
  final String name;
  final int dailyYuanBao;
  final int usefulLife;

  MonthCardConfig({
    required this.id,
    required this.name,
    required this.dailyYuanBao,
    required this.usefulLife,
  });

  factory MonthCardConfig.fromJson(Map<String, dynamic> json) {
    return MonthCardConfig(
      id: json['id'] as int,
      name: json['name'] as String,
      dailyYuanBao: json['dailyYuanBao'] as int,
      usefulLife: json['usefulLife'] as int,
    );
  }
}

class FunctionOpenCatalog
    implements
        FunctionOpenCatalogBase,
        ConfigLoadStateProvider,
        FunctionOpenActivityLookup {
  static final FunctionOpenCatalog _instance = FunctionOpenCatalog._internal();
  factory FunctionOpenCatalog() => _instance;
  FunctionOpenCatalog._internal();

  /// `FunctionOpen.activityId` / `Activity.functionOpen` 里表示「没有关联活动」的哨兵。
  static const int _noActivityId = 268435455;

  Map<String, FunctionOpenEntry> _functionOpen = {};
  Map<int, ActivityEntry> _activities = {};
  List<MonthCardConfig> _monthCards = [];
  bool _loaded = false;

  /// 哪几张表**整表**坏了（读不到 / JSON 解不开）。空 = 没有整表失败。
  /// 单行坏数据只跳过该行、不进这里（见 [_parseRows]）。
  final Set<String> _failedTables = <String>{};
  String? _loadError;
  final Logger _log = Logger();

  @override
  bool get loadFailed => _failedTables.isNotEmpty;

  @override
  String? get loadError => _loadError;

  /// 解锁原因文案要**说人话**（用户 2026-10-18 拍板：面向用户的文案里**不许出现裸 id**，
  /// 如 `300101` / `1305`）—— 把 `functionopen.json` 引用到的 `dungeonId` / `taskId`
  /// 分别对到 `Dungeon`（关卡名）/ `TaskType`（任务名）两张表上。
  /// 读不到 → 空表，文案退回 `副本 id` / `任务 id`（**不编**）。
  Map<int, String> _dungeonNames = <int, String>{};
  Map<int, String> _taskNames = <int, String>{};

  /// 配置数据变过一次就 +1：在线配置更新完成 → 重载 → 日常页据此重算。
  final ValueNotifier<int> revision = ValueNotifier<int>(0);

  /// 读三张表。**每张表各自兜底**：一张整表坏 → 记 [_failedTables]，其余照用；
  /// 单行类型不对 → 跳过该行并记日志（见 [_parseRows]），不拖垮整表。
  ///
  /// [liveTables] = 运行时热表读取器（生产 = `GameInfoService.table`）。有热表时
  /// **优先用热表**（活动返场靠它自动跟上），缺失 / 为空再回退安装包内置表。
  /// [force] = 在线配置更新完成后重载（清掉旧解析结果）。
  ///
  /// 失败后**不置 `_loaded`**，下次调用会整体重试（不会把失败永久缓存）。
  @override
  Future<void> load({
    Object? Function(String table)? liveTables,
    bool force = false,
  }) async {
    if (_loaded && !force) return;
    _reset();

    Object? foRaw = _liveTable(liveTables, 'FunctionOpen');
    if (foRaw == null) {
      try {
        foRaw = await readAsset('assets/props/functionopen.json');
      } on Object catch (e) {
        _failTable('functionopen', e);
      }
    }
    Object? actRaw = _liveTable(liveTables, 'Activity');
    if (actRaw == null) {
      try {
        actRaw = await readAsset('assets/props/activity.json');
      } on Object catch (e) {
        _failTable('activity', e);
      }
    }
    Object? mcJson = _liveTable(liveTables, 'MonthCard');
    if (mcJson == null) {
      try {
        mcJson = await readAsset('assets/props/monthcard.json');
      } on Object catch (e) {
        _failTable('monthcard', e);
      }
    }

    await _applyRaw(
      functionOpenRaw: foRaw,
      activityRaw: actRaw,
      monthCardRaw: mcJson,
    );

    if (!loadFailed) {
      _dungeonNames = await _loadNames('Dungeon', <int>{
        for (final e in _functionOpen.values) ...e.dungeonIds,
      }, liveTables: liveTables);
      _taskNames = await _loadNames('TaskType', <int>{
        for (final e in _functionOpen.values) e.taskId,
      }, liveTables: liveTables);
    }
    revision.value++;
  }

  /// 热表读取器 → 非空 Map；没有 / 空表 → null（回退内置表）。
  Map? _liveTable(Object? Function(String table)? liveTables, String name) {
    if (liveTables == null) return null;
    final raw = liveTables(name);
    return raw is Map && raw.isNotEmpty ? raw : null;
  }

  /// 测试接缝：直接喂三张表的 JSON 文本（`null` / 非 JSON → 模拟该表整表失败）。
  ///
  /// 生产路径不走这里（[load] 从 assets / 热表读）；单测据此覆盖「单行坏」
  /// 「整表坏」「show 字段优先」等分支，不必依赖 assets 的真实配置。
  Future<void> loadFromJson({
    String? functionOpenJson = '{}',
    String? activityJson = '{}',
    String? monthCardJson = '{}',
  }) async {
    _reset();
    await _applyRaw(
      functionOpenRaw: functionOpenJson,
      activityRaw: activityJson,
      monthCardRaw: monthCardJson,
    );
    revision.value++;
  }

  /// 清空单例状态（测试用；生产不会调用）。
  static void resetForTest() => _instance._reset();

  void _reset() {
    _functionOpen = <String, FunctionOpenEntry>{};
    _activities = <int, ActivityEntry>{};
    _monthCards = <MonthCardConfig>[];
    _dungeonNames = <int, String>{};
    _taskNames = <int, String>{};
    _failedTables.clear();
    _loadError = null;
    _loaded = false;
  }

  Future<void> _applyRaw({
    required Object? functionOpenRaw,
    required Object? activityRaw,
    required Object? monthCardRaw,
  }) async {
    // null = 这张表已经读不到（生产）或测试直接模拟失败。已在 `_failedTables`
    // 里的不重复记（生产读取失败时已经记过一次）。
    if (functionOpenRaw == null) _markTableFailed('functionopen');
    if (activityRaw == null) _markTableFailed('activity');
    if (monthCardRaw == null) _markTableFailed('monthcard');

    _functionOpen = functionOpenRaw == null
        ? <String, FunctionOpenEntry>{}
        : _parseRows('functionopen', functionOpenRaw, (key, row) {
            final entry = FunctionOpenEntry.fromJson(row);
            return MapEntry(entry.name, entry);
          });
    _activities = activityRaw == null
        ? <int, ActivityEntry>{}
        : _parseRows(
            'activity',
            activityRaw,
            (key, row) => MapEntry(int.parse(key), ActivityEntry.fromJson(row)),
          );
    _monthCards = monthCardRaw == null
        ? <MonthCardConfig>[]
        : _parseRows(
            'monthcard',
            monthCardRaw,
            (key, row) => MapEntry(key, MonthCardConfig.fromJson(row)),
          ).values.toList();

    _loaded = !loadFailed;
  }

  /// 逐行解析一张 `{key: row}` 表：整表解不开 → 记整表失败；单行坏 → 跳过 + 记日志。
  ///
  /// [raw] 两种来源：安装包资产是 JSON 文本；运行时热表已经 decode 成 Map。
  Map<K, V> _parseRows<K, V>(
    String table,
    Object? raw,
    MapEntry<K, V> Function(String key, Map<String, dynamic> row) parse,
  ) {
    final out = <K, V>{};
    Object? decoded;
    if (raw is String) {
      try {
        decoded = json.decode(raw);
      } on Object catch (e) {
        _failTable(table, e);
        return out;
      }
    } else {
      decoded = raw;
    }
    if (decoded is! Map) {
      _failTable(
        table,
        FormatException('根节点不是 JSON 对象：${decoded.runtimeType}'),
      );
      return out;
    }
    for (final entry in decoded.entries) {
      final row = entry.value;
      if (row is! Map) {
        _log.warn(
          'config',
          '表 $table 行 ${entry.key} 不是对象（${row.runtimeType}），已跳过',
        );
        continue;
      }
      try {
        final m = row is Map<String, dynamic>
            ? row
            : Map<String, dynamic>.from(row);
        final kv = parse('${entry.key}', m);
        out[kv.key] = kv.value;
      } on Object catch (e) {
        _log.warn('config', '表 $table 行 ${entry.key} 解析失败，已跳过：$e');
      }
    }
    return out;
  }

  void _failTable(String table, Object error) {
    _failedTables.add(table);
    _loadError = '$table: $error';
    _log.error('config', '表 $table 整表加载失败：$error');
  }

  /// 只记「这张表不可用」，不重复刷日志（生产读取失败已由 [_failTable] 记过）。
  void _markTableFailed(String table) {
    if (_failedTables.add(table)) {
      _loadError = '$table: 读取失败';
      _log.error('config', '表 $table 整表加载失败（读取失败）');
    }
  }

  /// 读一张配置表的 `name`（热表优先，回退 `assets/gameinfo/<表>.json`）。
  /// 读不到 / 解不出 / 该 id 没名字 → 空（**不编**）。
  Future<Map<int, String>> _loadNames(
    String table,
    Set<int> want, {
    Object? Function(String)? liveTables,
  }) async {
    final out = <int, String>{};
    want.removeWhere((id) => id <= 0);
    if (want.isEmpty) return out;
    Object? map = _liveTable(liveTables, table);
    if (map == null) {
      try {
        map = json.decode(await readAsset('assets/gameinfo/$table.json'));
      } on Object {
        return <int, String>{};
      }
    }
    if (map is! Map) return <int, String>{};
    for (final id in want) {
      final row = map['$id'];
      if (row is Map &&
          row['name'] is String &&
          (row['name'] as String).isNotEmpty) {
        out[id] = row['name'] as String;
      }
    }
    return out;
  }

  /// 面向用户的 fail-closed 文案（配置表整表加载失败）。
  static const String _loadFailedReason = '活动配置加载失败';

  /// 这次要检查哪个活动：**`FunctionOpen.activityId` 优先**，其次调用方显式声明。
  ///
  /// 为什么 FunctionOpen 优先（2026-10-20 返场需求）：活动返场时游戏会把
  /// `FunctionOpen` 行的 `activityId` 指到新一期；任务文件里那份 `activityId`
  /// 可能是上一期写死的旧 id（如龙宫 2044），不能让它盖住当期配置。
  ///
  /// 哨兵 `268435455` = 没有关联活动（官方 `getConfigVoById` 查不到 → 不拦）。
  int? _effectiveActivityId(FunctionOpenEntry? fo, int? explicit) {
    final fromFo = fo?.activityId ?? 0;
    if (fromFo > 0 && fromFo != _noActivityId) return fromFo;
    if (explicit != null && explicit > 0 && explicit != _noActivityId) {
      return explicit;
    }
    return null;
  }

  @override
  int? activityIdForFunctionOpen(String functionOpenName) =>
      _effectiveActivityId(_functionOpen[functionOpenName], null);

  FunctionOpenEntry? getFunctionOpen(String name) => _functionOpen[name];

  @override
  ActivityEntry? getActivity(int id) => _activities[id];

  List<MonthCardConfig> get monthCards => _monthCards;

  List<ActivityEntry> activeActivities(DateTime serverTime) {
    return _activities.values.where((a) => a.isActive(serverTime)).toList();
  }

  @override
  UnlockResult checkUnlocked({
    required String? functionOpenName,
    required int? activityId,
    required int roleLevel,
    required Map<String, dynamic>? monthCardData,
    required DateTime serverTime,
    required Map<int, dynamic>? questMap,
    required Map<int, int>? passedLevels,
    required bool inUnion,
  }) {
    if (functionOpenName == null && activityId == null) {
      return UnlockResult.unlocked();
    }

    // **fail-closed**：要查的表整表坏了 → 明确报「活动配置加载失败」并禁止执行。
    // 单行坏数据不算（那张表仍然可用），只有整表读不到 / JSON 解不开才走到这里。
    if (functionOpenName != null && _failedTables.contains('functionopen')) {
      return UnlockResult.fail(_loadFailedReason);
    }

    final fo = functionOpenName != null
        ? _functionOpen[functionOpenName]
        : null;
    // 官方 `FunctionOpenManager.isOpenByVo`：先看 FunctionOpen 自己的 `activityId`；
    // 调用方显式传的 activityId 优先（任务直接声明活动时用它）。
    final effectiveActivityId = _effectiveActivityId(fo, activityId);
    final act = effectiveActivityId != null
        ? _activities[effectiveActivityId]
        : null;
    if (_failedTables.contains('activity') && effectiveActivityId != null) {
      return UnlockResult.fail(_loadFailedReason);
    }

    if (fo != null) {
      // 官方 `FunctionOpenManager.isOpenByVo`：在联盟里 → `union` 无视副本/等级直接开。
      if (fo.name == 'union' && inUnion) {
        return UnlockResult.unlocked();
      }
      if (fo.level > 0 && roleLevel <= 0) {
        // 等级读不到 → 判不了就说判不了（用户 2026-11-09 拍板）。
        // 以前这里拿 0 直接比 `roleLevel < fo.level` → 90 多级的号被判「需 55 级」。
        return UnlockResult.fail(kRoleLevelUnreadyReason);
      }
      if (roleLevel < fo.level) {
        return UnlockResult.fail('需 ${fo.level} 级');
      }
      final needDungeon = fo.dungeonIds.isNotEmpty;
      final needTask = fo.taskId > 0 && fo.taskId != 268435455;
      // 有副本/任务要求但拿不到 entry 数据（没点「登录」）→ 明确提示，
      // 不要谎报「需通关副本」（旧版误用 chapter.levelType 就会这样）。
      if ((needDungeon || needTask) && passedLevels == null) {
        return UnlockResult.fail('需先登录读存档');
      }
      for (final id in fo.dungeonIds) {
        if ((passedLevels?[id] ?? 0) <= 0) {
          return UnlockResult.fail('需通关${_levelTextOf(id)}');
        }
      }
      if (needTask) {
        // 官方 `TaskManager.taskIsCompleteById` → `completeDic`（status==3 才算完成）。
        final completed = questMap?[fo.taskId]?['status'] == 3;
        if (!completed) {
          return UnlockResult.fail('需完成任务${_taskTextOf(fo.taskId)}');
        }
      }
    }

    // 三种「不能执行」的说法**互斥**，同一件事只报一次：
    // 已过结束时间 → 活动已结束；还没开始 → 活动未开放；日期窗口内但今天不是开放日 → 仅周末开放。
    // 官方 `_loc5_` 为 null（表里没有这一行）时**不改判定**，所以 act == null → 不拦。
    if (act != null) {
      if (act.endedAt(serverTime)) return UnlockResult.fail('活动已结束');
      if (!act.inDateWindow(serverTime)) return UnlockResult.fail('活动未开放');
      if (!act.isOpenWeekday(serverTime)) return UnlockResult.fail('仅周末开放');
    }

    if (fo?.name == 'monthCard') {
      if (_failedTables.contains('monthcard')) {
        return UnlockResult.fail(_loadFailedReason);
      }
      if (monthCardData == null || monthCardData.isEmpty) {
        return UnlockResult.fail('未购买月卡');
      }
      // 官方 `DateModelManager.getFullDate()`：`年/月/日`，**均不补零**
      // （`DateModelManager.as:152-156`）；`history` 的键就是这个格式。
      final today = '${serverTime.year}/${serverTime.month}/${serverTime.day}';
      bool canClaim = false;
      for (final card in _monthCards) {
        final data = monthCardData[card.id.toString()];
        if (data == null) continue;
        // `expiredTime` 是**毫秒**时间戳（官方 `Game.as`：`expiredTime:1736928135334`；
        // `DateModelManager.getRemainDay` 与 `GameData.serverTime` 都是毫秒）——
        // 原来当秒比较会让有效卡被误判过期 / 换算成天量天数。
        final expired = data['expiredTime'] as int? ?? 0;
        if (expired <= serverTime.millisecondsSinceEpoch) continue;
        final history = data['history'] as Map?;
        // 官方 `JudgmentManager`：`history.hasOwnProperty(getFullDate())`（存在即已领）。
        if (history != null && history.containsKey(today)) continue;
        canClaim = true;
        break;
      }
      if (!canClaim) {
        return UnlockResult.fail('月卡已过期或今日已领取');
      }
    }

    return UnlockResult.success();
  }

  /// 关卡 id → 文案片段：`「火舌峡谷」`（表里查不到 → `副本 300101`，**不编**）。
  String _levelTextOf(int id) {
    final name = _dungeonNames[id];
    return name == null ? '副本 $id' : '「$name」';
  }

  /// 任务 id → 文案片段：`「开启藏宝洞」`（表里查不到 → `任务 1305`，**不编**）。
  String _taskTextOf(int id) {
    final name = _taskNames[id];
    return name == null ? '任务 $id' : '「$name」';
  }
}
