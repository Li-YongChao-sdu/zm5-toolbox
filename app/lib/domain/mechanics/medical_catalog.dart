/// 丹药服用基础设施（纯 Dart）。
///
/// 一句话：每一种丹药都有「最多能吃几颗」的上限，吃了几颗记在角色的 `medical`
/// 里。本模块读 `Medical` 配置并判断某角色某种丹药吃满没有，供合成丹药、
/// 十殿养心法等任务复用。
///
/// 关联：`Medical` 表的键是 9 位（101008001），**服务端 `useMedical` 只认它**，
/// 角色吃了几颗也记在 `p1.medical['101008001']`（探针实测 2026-11-11）；
/// 行内 8 位 `id`（50503937）只是 `Compose` 丹药配方的产物 `targetId`，别拿去发包。
///
/// 依据：`HeartMedicalProxy.as`（`useMedical` 只带 `medicalId`）+
/// `HeartMedicalManager.as`（`medical[id]++`）+ 线上回包/存档实测。
library;

import '../../core/util.dart';

/// 一种丹药的服用配置（Medical 表一行）。
class MedicalInfo {
  const MedicalInfo({
    required this.id,
    required this.key,
    required this.name,
    required this.grade,
    required this.numMax,
    required this.heartId,
    required this.heartLev,
    required this.attrName,
    required this.attrValue,
  });

  /// 8 位 id（= Compose 丹药配方的 `targetId`，**不是**背包/存档里的编号）。
  final String id;

  /// 9 位表键：服务端 `useMedical.medicalId` 与 `p1.medical` 的键都是它。
  final String key;

  final String name;

  /// 品（1..10）。
  final int grade;

  /// 最多服用颗数。
  final int numMax;

  /// 对应心法 id（10001..10006）。
  final int heartId;

  /// 服用所需初级心法等级。
  final int heartLev;

  /// 加成的属性名（hpMax/mpMax/atk/phyDef/reHP/reMP）。
  final String attrName;

  /// 每颗加多少。
  final int attrValue;
}

/// 丹药目录。
class MedicalCatalog {
  MedicalCatalog(this._byId, this._byKey);

  factory MedicalCatalog.fromTable(Object? table) {
    final byId = <String, MedicalInfo>{};
    final byKey = <String, MedicalInfo>{};
    if (table is Map) {
      for (final e in table.entries) {
        final raw = e.value;
        if (raw is! Map) continue;
        final info = MedicalInfo(
          id: '${raw['id'] ?? ''}',
          key: '${e.key}',
          name: '${raw['name'] ?? ''}',
          grade: asInt(raw['grade']),
          numMax: asInt(raw['numMax']),
          heartId: asInt(raw['heartId']),
          heartLev: asInt(raw['heartLev']),
          attrName: '${raw['attributeT1'] ?? ''}',
          attrValue: asInt(raw['attributeV1']),
        );
        if (info.id.isNotEmpty) byId[info.id] = info;
        byKey[info.key] = info;
      }
    }
    return MedicalCatalog(byId, byKey);
  }

  final Map<String, MedicalInfo> _byId;
  final Map<String, MedicalInfo> _byKey;

  List<MedicalInfo> get all {
    final list = _byId.values.toList()
      ..sort((a, b) => a.id.compareTo(b.id));
    return list;
  }

  /// 按 8 位 id（Compose targetId）查。
  MedicalInfo? byTargetId(String id) => _byId[id];

  /// 按 9 位表键查。
  MedicalInfo? byKey(String key) => _byKey[key];

  /// 角色某丹药已服用颗数（`p1.medical[9位表键]`）。
  int usedCount(Map<String, Object?> role, MedicalInfo info) {
    final medical = role['medical'];
    if (medical is! Map) return 0;
    return asInt(medical[info.key]);
  }

  /// 角色某丹药是否已服用满。
  bool isFull(Map<String, Object?> role, MedicalInfo info) =>
      usedCount(role, info) >= info.numMax;

  /// 角色是否所有丹药都服用满（表内全部满）。
  bool allFull(Map<String, Object?> role) {
    for (final info in _byId.values) {
      if (!isFull(role, info)) return false;
    }
    return true;
  }
}

/// 吃这颗丹药对心法的要求满足没有（官方 `HeartMedicalManager.hasFullHeartOne`）。
///
/// 官方口径（`MedicalView.as` 点击丹药 / `HeartMedicalManager.as`）：存档
/// `p1.heart` 里**有**这门心法，且它的重数达到 `Heart.maxLevel`；否则客户端
/// 只弹「XX初级心法必须达到 N 级才可服用丹药」，**一个包都不发**。
/// 我们不先查就发，服务端只会回一句「心法不存在」。
///
/// 返回 `null` = 读不出来（没给 Heart 表 / 存档没有 `heart` 字段），调用方别猜。
bool? heartReadyOf(
  Map<String, Object?> role,
  MedicalInfo info, {
  required Object? heartTable,
}) {
  if (info.heartId <= 0 || heartTable is! Map) return null;
  final heartId = '${info.heartId}';
  final row = heartTable[heartId] ?? heartTable[info.heartId];
  if (row is! Map) return null; // 表里没有这门心法 = 配置没读到
  final levels = role['heart'];
  if (levels is! Map) return null;
  final raw = levels[heartId] ?? levels[info.heartId];
  final level = raw is int ? raw : int.tryParse('${raw ?? ''}');
  if (level == null) return false; // 没这门心法（官方 hasOwnProperty 不过）
  final maxLevel = asInt(row['maxLevel'], orElse: info.heartLev);
  return level >= maxLevel;
}
