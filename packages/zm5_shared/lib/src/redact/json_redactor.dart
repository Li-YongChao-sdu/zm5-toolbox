import 'keys.dart';

/// JSON 结构脱敏。
///
/// 目标不是「把文件改得看不懂」，而是**只留游戏内的东西**：
///
/// * **删掉字段**（整个键不写）：登录凭据、账号/角色编号、归属地、兑换码。
///   这些既不参与协议分析，泄露了还可能被人拿去登录或领奖 —— 打码成 `***`
///   只会让文件既难看又对不上号，所以干脆不写。
/// * **原样保留**：角色名、联盟名、装备、宠物、技能、任务、掉落、数值、
///   时间戳…… 抓包就是为了看这些，动了就没法分析。
/// * **值级清洗**：游戏把账号编号拼进了 `entityId`、`_id` 甚至 map 的 key
///   （`2803138983_r0_c0`）。删字段遮不住这些，所以在每个字符串里抹掉。
///
/// 历史教训（2026-11-02）：早先按 key 名子串打码，既漏掉了 `uid`，又把
/// `passNum`（通关次数）、`useTicket`（消耗门票）当成密码整值遮了；后来改成
/// 「全打码」，导出里全是星号反而没法读。现在的规则是**只删身份类，其余不动**。
Object? redactJson(
  Object? value, {
  RedactionMode mode = RedactionMode.standard,
}) {
  if (mode == RedactionMode.off) return value;
  final state = _State();
  // 先扫一遍原文，把要清洗的编号记下来 —— 字段马上就被删了，届时再找就晚了。
  _collectIds(value, state);
  return _walk(value, '', state);
}

/// 一轮脱敏的中间状态。
class _State {
  /// 本轮见到的编号（`uid` / `charId` …），用来做值级清洗。
  final Set<String> ids = <String>{};
  int _keySeq = 0;

  /// `league/users/<uid>/…` 这种把编号当 map key 的位置：删掉整块成员数据
  /// 太浪费，只能换个不会互相撞车的占位名。
  String nextKeyPlaceholder() {
    _keySeq += 1;
    return _keySeq == 1 ? idPlaceholder : '$idPlaceholder$_keySeq';
  }
}

/// 只有 6~16 位的纯数字才当编号清洗。
///
/// 收得太松会把密码、归属地文本也收进来，然后在别处把正常文本替换掉。
final RegExp _numericId = RegExp(r'^\d{6,16}$');

void _collectIds(Object? value, _State state) {
  if (value is Map) {
    for (final entry in value.entries) {
      if (droppedKeys.contains('${entry.key}'.toLowerCase())) {
        final text = '${entry.value}';
        if (_numericId.hasMatch(text)) state.ids.add(text);
      }
      _collectIds(entry.value, state);
    }
    return;
  }
  if (value is List) {
    for (final child in value) {
      _collectIds(child, state);
    }
  }
}

/// 把字符串里内嵌的编号抹掉：`2803138983_r0_c0` → `***_r0_c0`。
String _scrubIds(String text, Set<String> ids) {
  if (ids.isEmpty) return text;
  var result = text;
  for (final id in ids) {
    if (result.contains(id)) result = result.replaceAll(id, idPlaceholder);
  }
  return result;
}

/// 排行榜的 `league/users/<uid>/…`：这里 **key 本身**就是账号编号。
bool _isIdKeySlot(String parentPath, String key) {
  if (!parentPath.endsWith('users')) return false;
  return key.length >= 6 && int.tryParse(key) != null;
}

Object? _walk(Object? value, String path, _State state) {
  if (value is Map) {
    final result = <Object?, Object?>{};
    for (final entry in value.entries) {
      final key = '${entry.key}';
      final lower = key.toLowerCase();
      // 身份类字段：整个键丢掉，产物里连名字都不出现。
      if (isDroppedAt(path, lower)) continue;
      final childPath = path.isEmpty ? lower : '$path/$lower';
      if (_isIdKeySlot(path, key)) {
        result[state.nextKeyPlaceholder()] = _walk(entry.value, childPath, state);
        continue;
      }
      result[_scrubIds(key, state.ids)] = _walk(entry.value, childPath, state);
    }
    return result;
  }
  if (value is List) {
    return value.map((child) => _walk(child, path, state)).toList(growable: false);
  }
  if (value is String) return _scrubIds(value, state.ids);
  return value;
}
