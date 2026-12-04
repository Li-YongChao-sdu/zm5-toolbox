import 'dart:convert';

import '../core/asset_reader.dart';

/// 一个可创建的职业（官方 `CreateRole` 配置表一条，`CreateRoleVo` 子集）。
class Career {
  const Career({
    required this.roleId,
    required this.name,
    required this.describe,
    required this.isDefault,
  });

  /// 发包用职业 id（`createRecord.roleId1`，2001 起）。
  final int roleId;

  /// 职业名（表字段 `roleName`，如「孙悟空」）。
  final String name;

  /// 描述（选职业时给用户看）。
  final String describe;

  /// 官方默认自动选中（`isDefault==1`）。
  final bool isDefault;
}

/// 创建存档的职业表：`assets/props/careers.json`（`CreateRole` 表
/// `isUse==1` 的条目，见 `CreateRoleModule.createItem` 过滤与
/// `arraySortByParam(id)` 排序；提取脚本 `tmp/scratch/extract_careers.py`）。
class CareersCatalog {
  CareersCatalog._(this._careers);
  static Object? Function(String)? liveTables;

  /// 从 JSON 文本解析；只收 `roleId` 为数字的条目并按 roleId 升序；
  /// 坏输入降级为空表（不抛）。
  factory CareersCatalog.fromJsonString(String raw) {
    final out = <Career>[];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        for (final e in decoded) {
          if (e is! Map) continue;
          final roleId = (e['roleId'] as num?)?.toInt();
          final name = e['name'];
          if (roleId == null || name is! String || name.isEmpty) continue;
          out.add(
            Career(
              roleId: roleId,
              name: name,
              describe: e['describe'] is String ? e['describe'] as String : '',
              isDefault: (e['isDefault'] as num?)?.toInt() == 1,
            ),
          );
        }
      }
    } catch (_) {
      // 降级：空表
    }
    out.sort((x, y) => x.roleId.compareTo(y.roleId));
    return CareersCatalog._(out);
  }

  final List<Career> _careers;

  List<Career> get careers {
    final table = liveTables?.call('CreateRole');
    if (table is! Map) return _careers;
    final out = <Career>[];
    for (final raw in table.values) {
      if (raw is! Map || raw['isUse'] != 1) continue;
      final id = int.tryParse('${raw['roleId']}');
      final name = raw['roleName'];
      if (id == null || name is! String || name.isEmpty) continue;
      out.add(
        Career(
          roleId: id,
          name: name,
          describe: '${raw['describe'] ?? ''}',
          isDefault: raw['isDefault'] == 1,
        ),
      );
    }
    out.sort((a, b) => a.roleId.compareTo(b.roleId));
    return out;
  }

  static CareersCatalog? _instance;

  /// 已加载的实例（未 load 时为空表，不抛）。
  static CareersCatalog get instance => _instance ?? CareersCatalog._(const []);

  Career? byRoleId(int roleId) {
    for (final c in careers) {
      if (c.roleId == roleId) return c;
    }
    return null;
  }

  /// 官方 `isDefault==1` 的职业；没有则 null（UI 降级第一个）。
  Career? get defaultCareer {
    for (final c in careers) {
      if (c.isDefault) return c;
    }
    return null;
  }

  /// 一次性加载职业表；失败（缺 asset 等）降级为空表。
  static Future<CareersCatalog> load() async {
    final cached = _instance;
    if (cached != null) return cached;
    CareersCatalog parsed;
    try {
      final raw = await readAsset('assets/props/careers.json');
      parsed = CareersCatalog.fromJsonString(raw);
    } catch (_) {
      parsed = CareersCatalog._(const []);
    }
    _instance = parsed;
    return parsed;
  }

  static void resetForTest() {
    _instance = null;
    liveTables = null;
  }
}
