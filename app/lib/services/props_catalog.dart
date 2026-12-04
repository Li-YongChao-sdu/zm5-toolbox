import 'dart:convert';

import '../core/asset_reader.dart';

/// 道具 id → 名称（造梦西游5 cg 配置表 `cg1_*.swf` 的 18 张物品表合并，
/// 见 `tools`/`docs/DEV.md`；id 形态按官方 `ItemVoManager.getPropConfigName`：
/// 长度 9 或 11，含 `9位数字_2字符` 后缀形态）。
///
/// 注意 Fairy/Wing/PetBattleFuLu 表的**配置键**带 `_<阶>` 后缀
/// （官方 `Prop.as` 查 `id + "_" + step/level`），而背包条目只发本体 id ——
/// 查询按 [nameOf] 的 step 参数与本体回退处理。
class PropsCatalog {
  static Object? Function(String)? liveTables;
  static const _itemTables = {
    '10': 'Prop',
    '11': 'Equipment',
    '12': 'Fashion',
    '13': 'Magicweapon',
    '14': 'Title',
    '15': 'Wing',
    '16': 'Feather',
    '17': 'Pet',
    '18': 'Card',
    '19': 'Fairy',
    '20': 'MonsterCard',
    '21': 'Rune',
    '22': 'FormationFlag',
    '24': 'PetElf',
    '26': 'PetBattleFuLu',
    '28': 'WeaponSpirit',
    '29': 'Emoji',
    '30': 'MonthCard',
  };
  PropsCatalog._(this._names) : _byBase = _buildBaseAlias(_names);

  /// 从 JSON 文本解析；坏输入降级为空表（不抛）。
  /// 只收官方查询 id 形态：长度 9 或 11，且为 9 位数字（可带 `数字` 后缀）
  /// 或纯 11 位数字（对应 `ItemVoManager.getPropConfigName` 的入口条件）。
  factory PropsCatalog.fromJsonString(String raw) {
    final map = <String, String>{};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        decoded.forEach((k, v) {
          final id = k.toString();
          if (v is String && _isValidQueryId(id)) {
            map[id] = v;
          }
        });
      }
    } catch (_) {
      // 降级：空表
    }
    return PropsCatalog._(map);
  }

  static bool _isValidQueryId(String s) {
    if (s.length != 9 && s.length != 11) return false;
    if (s.contains('_')) {
      final parts = s.split('_');
      if (parts.length != 2) return false;
      return parts[0].length == 9 &&
          _allDigits(parts[0]) &&
          _allDigits(parts[1]);
    }
    return _allDigits(s);
  }

  static bool _allDigits(String s) =>
      s.isNotEmpty && s.codeUnits.every((c) => c >= 0x30 && c <= 0x39);

  final Map<String, String> _names;

  /// 本体 id → 最低阶名（配置键带 `_<阶>` 后缀的表：Fairy/Wing/PetBattleFuLu）。
  final Map<String, String> _byBase;

  /// 收集 `base_step` 键，base 取**最低阶**的名字（官方默认 step=1）。
  static Map<String, String> _buildBaseAlias(Map<String, String> names) {
    final bestStep = <String, int>{};
    final out = <String, String>{};
    for (final e in names.entries) {
      final us = e.key.indexOf('_');
      if (us <= 0) continue;
      final base = e.key.substring(0, us);
      if (!_allDigits(base)) continue;
      final step = int.tryParse(e.key.substring(us + 1));
      if (step == null) continue;
      final prev = bestStep[base];
      if (prev == null || step < prev) {
        bestStep[base] = step;
        out[base] = e.value;
      }
    }
    return out;
  }

  static PropsCatalog? _instance;

  /// 已加载的实例（未 load 时为空表，不抛）。
  static PropsCatalog get instance => _instance ?? PropsCatalog._(const {});

  int get length => _names.length;

  /// id 可来自 entry/bag（String 或 int）；查不到返回 null，由调用方降级 `#id`。
  ///
  /// [step] 为条目当前阶（官方 Fairy 查 `id_step`、Wing 查 `id_level`）：
  /// 依次尝试 `id_step` → `id` → 本体回退（最低阶）。
  String? nameOf(Object? id, {int? step}) {
    if (id == null) return null;
    final key = id.toString();
    final tableName = key.length >= 2 ? _itemTables[key.substring(0, 2)] : null;
    final table = tableName == null ? null : liveTables?.call(tableName);
    if (table is Map) {
      final row =
          (step == null ? null : table['${key}_$step']) ??
          table[key] ??
          table['${key}_1'];
      if (row is Map &&
          row['name'] is String &&
          (row['name'] as String).isNotEmpty) {
        return row['name'] as String;
      }
    }
    if (step != null) {
      final byStep = _names['${key}_$step'];
      if (byStep != null) return byStep;
    }
    return _names[key] ?? _byBase[key];
  }

  /// 一次性加载内置道具名表；失败（缺 asset 等）降级为空表。
  static Future<PropsCatalog> load() async {
    final cached = _instance;
    if (cached != null) return cached;
    PropsCatalog parsed;
    try {
      final raw = await readAsset('assets/props/props.json');
      parsed = PropsCatalog.fromJsonString(raw);
    } catch (_) {
      parsed = PropsCatalog._(const {});
    }
    _instance = parsed;
    return parsed;
  }

  static void resetForTest() {
    _instance = null;
    liveTables = null;
  }
}
