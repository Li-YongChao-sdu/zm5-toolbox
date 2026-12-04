/// 功能开放 / 活动时间窗 —— **纯类型与接口**（无 IO、无 Flutter，DEV.md §3.1）。
///
/// 为什么放 `domain/`（2026-10-15 架构审计）：这三样被 **tasks/**（`daily_task.dart` 的
/// [DailyContext]、可执行性规则）直接引用，而具体实现（读 assets 里的
/// `functionopen.json` / `activity.json`）必须留在 `services/`。按 DEV.md §3.1 的
/// 「依赖只能向下」，接口与纯数据类型进 domain、实现留 services ——
/// 于是 tasks 只认识 domain，不再反向依赖 services。
///
/// 具体实现见 `services/function_open_catalog.dart` 的 `FunctionOpenCatalog`
/// （它 `implements` 这里的 [FunctionOpenCatalogBase]，并 re-export 本文件，
/// 原有 `import '.../services/function_open_catalog.dart'` 的调用方无需改动）。
library;

import '../core/util.dart';

/// 一个活动（`Activity` 表）：开放时间窗 + 星期几。
///
/// 官方 `FunctionOpenManager.isOpenByVo` 的门控读的是 **`showShelfTime` /
/// `showUnderTime`**（`ToolProxy.getChangeTime` 算完展示时间后比的就是这两个字段），
/// 不是 `shelfTime` / `underTime`。两者在配置里通常相同，但缺省时必须回退旧字段，
/// 所以这里两个都保存、取用时优先 `show*`。
class ActivityEntry {
  final int id;
  final String name;
  final String shelfTime;
  final String underTime;
  final String showShelfTime;
  final String showUnderTime;
  final String weekDay;
  final String posName;

  ActivityEntry({
    required this.id,
    required this.name,
    required this.shelfTime,
    required this.underTime,
    this.showShelfTime = '',
    this.showUnderTime = '',
    required this.weekDay,
    required this.posName,
  });

  factory ActivityEntry.fromJson(Map<String, dynamic> json) {
    return ActivityEntry(
      id: json['id'] as int,
      name: json['name'] as String,
      shelfTime: json['shelfTime'] as String? ?? '',
      underTime: json['underTime'] as String? ?? '',
      showShelfTime: json['showShelfTime'] as String? ?? '',
      showUnderTime: json['showUnderTime'] as String? ?? '',
      weekDay: json['weekDay'] as String? ?? '0;1;2;3;4;5;6',
      posName: json['posName'] as String? ?? '',
    );
  }

  /// 实际生效的开始时间（`showShelfTime` 优先，空则退回 `shelfTime`）；解不出 → null。
  DateTime? get startAt {
    final show = _parseTime(showShelfTime);
    return show ?? _parseTime(shelfTime);
  }

  /// 实际生效的结束时间（`showUnderTime` 优先，空则退回 `underTime`）；解不出 → null。
  DateTime? get endAt {
    final show = _parseTime(showUnderTime);
    return show ?? _parseTime(underTime);
  }

  /// 活动是否已经结束（`now` 严格晚于结束时间）。
  ///
  /// 与 [inDateWindow] 分开，是为了让「已结束」和「还没开始」给出不同文案：
  /// 两者都是「不可执行」，但一个说 `活动已结束`、一个说 `活动未开放`。
  bool endedAt(DateTime now) {
    final end = endAt;
    return end != null && now.isAfter(end);
  }

  /// 是否落在日期窗口内（**含两端点**：结束那一秒仍算开放）。
  bool inDateWindow(DateTime now) {
    final start = startAt;
    final end = endAt;
    if (start == null || end == null) return false;
    return !now.isBefore(start) && !now.isAfter(end);
  }

  /// 今天是否是该活动配置的开放星期（`weekDay` 含今天）。
  ///
  /// 官方 `isOpenByVo`：`weekDay.indexOf(today) == -1` → 关；Dart 的
  /// `weekday` 是 1=周一…7=周日，配置里是 0=周日…6=周六，所以要 `% 7`。
  bool isOpenWeekday(DateTime now) {
    // 宽容解析（空串 / 尾随 `;` / 带空格都不再抛异常）。
    final weekDays = parseWeekDays(weekDay);
    return weekDays.contains(now.weekday % 7);
  }

  /// 兼容旧调用方：日期窗口内 **且** 今天是开放日才算开放。
  bool isActive(DateTime serverTime) =>
      inDateWindow(serverTime) && isOpenWeekday(serverTime);

  /// 解析官方时间串 `YYYY/M/D-HH:MM:SS`（**月/日不补零**、日期与时间之间是 `-`）。
  ///
  /// Dart 的 `DateTime.parse` **不吃这个格式**（`2026-10-9-23:59:59` 直接抛
  /// FormatException，`2026-11-1-…` 同理）→ 老代码在 catch 里把它吞掉、判成
  /// 「活动未开放」，于是**带活动窗口的任务全被判没开**（2026-10-14 用户报
  /// 「重阳节提示活动过期」的根因）。这里手切：`-` 前 `Y/M/D`、`-` 后 `H:M:S`；
  /// 解析不出 → null（**不猜**）。
  static DateTime? _parseTime(String s) {
    if (s.isEmpty || s == 'null' || s == '-1') return null;
    try {
      final parts = s.split(s.contains(' ') ? ' ' : '-');
      if (parts.length != 2) return null;
      final d = parts[0].split('/').map(int.parse).toList();
      final t = parts[1].split(':').map(int.parse).toList();
      if (d.length != 3 || t.length < 2) return null;
      return DateTime(d[0], d[1], d[2], t[0], t[1], t.length > 2 ? t[2] : 0);
    } on Object {
      return null;
    }
  }
}

/// 角色等级读不到时的**统一文案**（用户 2026-11-09 拍板）。
///
/// 判不了就说判不了：绝不谎报「需 N 级」（读到一个假 1 级时，90 多级的号会
/// 被判「等级不足」，用户看到的原因完全是假的）。凡「等级门槛」类判定都引这里。
const String kRoleLevelUnreadyReason = '数据未就绪：读不到角色等级';

/// 功能是否解锁的结果（`unlocked` + 未解锁原因）。
class UnlockResult {
  final bool unlocked;
  final String reason;

  const UnlockResult._({required this.unlocked, required this.reason});
  const UnlockResult.unlocked() : this._(unlocked: true, reason: '');
  const UnlockResult.locked(String reason) : this._(unlocked: false, reason: reason);

  static UnlockResult success() => const UnlockResult.unlocked();
  static UnlockResult fail(String reason) => UnlockResult.locked(reason);
}

/// 功能开放表的**接口**（测试可 Mock；生产 = `services/` 的 `FunctionOpenCatalog`）。
abstract class FunctionOpenCatalogBase {
  Future<void> load();

  UnlockResult checkUnlocked({
    required String? functionOpenName,
    required int? activityId,
    required int roleLevel,
    required Map<String, dynamic>? monthCardData,
    required DateTime serverTime,
    required Map<int, dynamic>? questMap,
    required Map<int, int>? passedLevels,
    required bool inUnion,
  });

  /// 获取活动配置（用于可执行性判断：周末限定、时间窗等）。
  ActivityEntry? getActivity(int activityId);
}

/// **可选能力**：能报告「配置表整表加载失败」。
///
/// 为什么单独一个接口：`FunctionOpenCatalogBase` 在测试里有十几个最小 Mock，
/// 往基类加 getter 会让它们全部编译失败（Dart 的 `implements` 要求实现所有成员）。
/// 生产实现 `FunctionOpenCatalog` 实现本接口；Mock 不实现 = 不会 fail-closed。
abstract class ConfigLoadStateProvider {
  /// 整表加载失败（读不到 / JSON 解不开）。单行坏数据不算（那张表仍可用）。
  bool get loadFailed;

  /// 加载失败的简述（表名 + 异常）；未失败 → null。
  String? get loadError;
}

/// 该 catalog 是否整表加载失败（Mock 不实现 [ConfigLoadStateProvider] → false）。
bool configLoadFailed(FunctionOpenCatalogBase catalog) {
  // 两者是**无继承关系的接口**，Dart 不会自动把 catalog 提升成
  // ConfigLoadStateProvider（不是声明类型的子类型），所以显式判 + 取。
  if (catalog is! ConfigLoadStateProvider) return false;
  return (catalog as ConfigLoadStateProvider).loadFailed;
}

/// **可选能力**：把 `FunctionOpen` 行名解析成“**当前这一期**”的活动 id。
///
/// 为什么需要：活动返场时游戏会新开一条 `Activity`（新 id / 新名字），并把
/// `FunctionOpen` 行的 `activityId` 指过去；任务文件里若写死了上一期的 id，
/// 光更新配置表仍会被旧 id 挡住。规则通过本接口按 `functionOpenName`
/// 现取当期 id，才能跟着配置走。
///
/// 单独接口而不是往 [FunctionOpenCatalogBase] 加抽象方法：测试里有十几个
/// 最小 Mock，加成员会让它们全部编译失败；生产实现实现本接口即可。
abstract class FunctionOpenActivityLookup {
  /// `FunctionOpen[name].activityId`；没有 / 哨兵 `-1` → null。
  int? activityIdForFunctionOpen(String functionOpenName);
}
