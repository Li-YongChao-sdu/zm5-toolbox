import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// 路由编号 ↔ 路由名。
///
/// 官方客户端用「压缩路由」：服务端在握手包里下发 `sys.dict`（名字 → 编号），
/// 之后客户端发请求只写 2 字节编号。想看懂抓到的包，必须先有这张表。
///
/// 两个必须遵守的点（都是踩过的坑）：
/// 1. **一条连接的两个方向要共用同一份**。字典只从「服务端 → 客户端」的握手包里
///    下发；如果客户端方向和服务器方向各存一份，客户端发的请求会永远显示成
///    `route:323`，回包又会按 requestId 继承这个编号，整局都读不出来。
/// 2. **要能跨连接兜底**。多人玩法会新开战斗服连接，那条连接的握手可能发生在我们
///    开始抓包之前；此时用 [fallback] 指向全局字典（从磁盘加载的历史字典）。
class RouteDictionary {
  RouteDictionary({this.fallback});

  /// 兜底字典：本连接没查到时去这里找（通常是跨连接共享的全局字典）。
  final RouteDictionary? fallback;

  final Map<int, String> _byCode = <int, String>{};

  /// 学到新条目时回调（参数：新增条数、含兜底的总条数）。给日志用。
  void Function(int added, int total)? onLearned;

  /// 本层自己的条数（不含兜底）。
  int get ownSize => _byCode.length;

  /// 去重后的可见条数。
  ///
  /// 不能写成 `ownSize + fallback.size`：本连接学到的条目会同时写进兜底字典，
  /// 简单相加会把同一条算两遍（界面上的数字会凭空虚高）。
  int get size => merged().length;

  bool get isEmpty => size == 0;

  bool get isNotEmpty => size > 0;

  /// 查名字；查不到返回 null。
  String? nameOf(int code) => _byCode[code] ?? fallback?.nameOf(code);

  /// 显示用：查不到就退回 `route:123`。
  String display(int code) => nameOf(code) ?? 'route:$code';

  /// 合并一批条目，返回**新增**的条数。
  ///
  /// 学到的东西同时写进兜底字典：同一个游戏所有服共用一套路由表，另一条连接
  /// 没必要再等一遍握手。
  int learn(Map<int, String> entries) {
    var added = 0;
    entries.forEach((code, name) {
      if (name.isEmpty) return;
      final known = _byCode[code] ?? fallback?.nameOf(code);
      if (known == name) return;
      _byCode[code] = name;
      added++;
    });
    if (added > 0) {
      final parent = fallback;
      if (parent != null) parent.learn(entries);
      onLearned?.call(added, size);
    }
    return added;
  }

  /// 从握手包体里学字典，返回新增条数。
  ///
  /// 握手包是 JSON，但同一份包里还带着 `sys.protos`（几百 KB 的字段定义）。
  /// 一旦那段里有让 `jsonDecode` 不满意的东西，整包都会解析失败、字典就丢了，
  /// 所以这里三层兜底：整体 JSON → 只抠 dict 子串 → 认不出来就当没收到。
  int learnFromHandshake(Uint8List body) {
    if (body.isEmpty) return 0;
    // 必须 allowMalformed：坏一个字节就整包丢弃太亏（官方包里有二进制味道的字段）。
    final text = utf8.decode(body, allowMalformed: true);

    Object? decoded;
    try {
      decoded = jsonDecode(text);
    } on FormatException {
      decoded = null;
    }

    var entries = _entriesFrom(decoded);
    entries ??= _entriesFromText(text);
    if (entries == null || entries.isEmpty) return 0;
    return learn(entries);
  }

  /// 把整体 JSON 里的 `sys.dict` 取成 `编号 → 名字`。
  Map<int, String>? _entriesFrom(Object? decoded) {
    if (decoded is! Map) return null;
    final sys = decoded['sys'];
    final dict = sys is Map ? sys['dict'] : decoded['dict'];
    return entriesFromDict(dict);
  }

  /// 兼容两种形态：`{名字: 编号}`（pomelo 标准）与 `[名字, 名字, ...]`（下标即编号）。
  static Map<int, String>? entriesFromDict(Object? dict) {
    if (dict is Map) {
      final result = <int, String>{};
      dict.forEach((name, code) {
        if (name is! String) return;
        final value = code is int ? code : int.tryParse('$code');
        if (value == null) return;
        result[value] = name;
      });
      return result;
    }
    if (dict is List) {
      final result = <int, String>{};
      for (var index = 0; index < dict.length; index++) {
        final name = dict[index];
        if (name is String && name.isNotEmpty) result[index] = name;
      }
      return result;
    }
    return null;
  }

  /// 整体 JSON 解析失败时，从原文里把 `"dict":{...}` 那段抠出来单独解析。
  ///
  /// 括号配对足够应付这里：dict 的键是路由名（字母、点、下划线），不会有花括号。
  Map<int, String>? _entriesFromText(String text) {
    final marker = RegExp(r'"dict"\s*:\s*');
    final match = marker.firstMatch(text);
    if (match == null) return null;
    final start = match.end;
    if (start >= text.length) return null;

    final open = text[start];
    if (open != '{' && open != '[') return null;
    final close = open == '{' ? '}' : ']';
    var depth = 0;
    var inString = false;
    var escaped = false;
    for (var index = start; index < text.length; index++) {
      final ch = text[index];
      if (inString) {
        if (escaped) {
          escaped = false;
        } else if (ch == r'\') {
          escaped = true;
        } else if (ch == '"') {
          inString = false;
        }
        continue;
      }
      if (ch == '"') {
        inString = true;
      } else if (ch == open) {
        depth++;
      } else if (ch == close) {
        depth--;
        if (depth == 0) {
          final slice = text.substring(start, index + 1);
          try {
            return entriesFromDict(jsonDecode(slice));
          } on FormatException {
            return null;
          }
        }
      }
    }
    return null;
  }

  /// 本层 + 兜底的完整表（落盘与导出用）。
  Map<int, String> merged() {
    final result = <int, String>{...?fallback?.merged()};
    result.addAll(_byCode);
    return result;
  }

  Map<String, Object?> toJson() => <String, Object?>{
    for (final entry in merged().entries) '${entry.key}': entry.value,
  };

  static RouteDictionary fromJson(Object? json) {
    final dictionary = RouteDictionary();
    if (json is! Map) return dictionary;
    final entries = <int, String>{};
    json.forEach((code, name) {
      if (name is! String) return;
      final value = code is int ? code : int.tryParse('$code');
      if (value == null) return;
      entries[value] = name;
    });
    dictionary.learn(entries);
    return dictionary;
  }

  /// 从磁盘读历史字典；文件不存在或坏掉都当空表（不能因此启动失败）。
  static Future<RouteDictionary> load(File file) async {
    try {
      if (!await file.exists()) return RouteDictionary();
      final text = await file.readAsString();
      return fromJson(jsonDecode(text));
    } on Object {
      return RouteDictionary();
    }
  }

  /// 落盘；失败只影响下次能不能复用，不影响本次抓包。
  Future<void> save(File file) async {
    if (isEmpty) return;
    await file.parent.create(recursive: true);
    await file.writeAsString(jsonEncode(toJson()), flush: true);
  }
}
