/// 「哪些字段属于身份、不能导出」的**唯一一份**名单。
///
/// 以前抓包侧（`redactor.dart`）和助手侧（`core/logger.dart`）各有一份，
/// 加了一条忘了另一边就会出现「导出里没有、日志里还有」的漏洞 ——
/// 昵称黑名单就是这么漏掉的，所以收进公共模块。
library;

/// 脱敏强度。
enum RedactionMode {
  /// 原样输出。只在**本机**排查时用 —— 落地文件里会是真实账号。
  off,

  /// 默认档：删掉身份类字段，保留游戏内容。
  standard,
}

/// 编号被抹掉后的占位。
const String idPlaceholder = '***';

/// 这些 key **整条不写**。
///
/// 精确匹配（`useTicket` 不会命中 `ticket`，`passNum` 不会命中 `pass`）。
const Set<String> droppedKeys = <String>{
  // --- 凭据：能直接拿去登录 ------------------------------------------------
  'token',
  'ticket',
  'password',
  'passwd',
  'pwd',
  'secondpassword',
  'secret',
  'session',
  'sessionkey',
  'cookie',
  'authorization',
  'authkey',
  'aeskey',
  'privatekey',
  'sign',
  // --- 兑换码：别人拿到能直接领东西 ----------------------------------------
  'cdkey',
  'giftcode',
  'codes',
  // --- 账号 / 角色编号：界面上看不见，只是内部编号 -------------------------
  'uid',
  'masteruid',
  'userid',
  'playerid',
  'accountid',
  'openid',
  'inviterid',
  'inviteeid',
  'charid',
  // --- 归属地：`loginIp` 发的其实是「省份 + 运营商」，不是 IP -------------
  'loginip',
  'lastloginip',
  'registerip',
  // --- 设备指纹：客户端上报的浏览器标识，能看出系统版本和内核 --------------
  'useragent',
  // --- 联系方式：这批抓包里还没出现，先列上 --------------------------------
  'phone',
  'mobile',
  'email',
  'idcard',
  'realname',
};

/// 这个 key 是不是「身份类」—— 落地时整条删掉。
///
/// 只看键名，判断不了 `name` 这种多义字段；需要看路径的场景用 [isDroppedAt]。
bool isDroppedKey(String key) => droppedKeys.contains(key.toLowerCase());

/// 账昵称 / 别人的昵称：只看路径，不看键名。
///
/// `name` 在协议里同时是**角色名**（`p1.name`，要留）、装备名、宠物名、联盟名，
/// 按键名删会误伤一片，所以只能把这三处挑出来：
///
/// * `…/user/name` —— 登录返回的账号文档，玩家自取昵称；
/// * `…/info/name` —— 入场包里同一份账号昵称（角色名在 `info/p1/name`，要留）；
/// * `…/league/users/<编号>/data/name` —— 联盟成员名单里**别人**的昵称。
bool isAccountNicknameAt(String parentPath, String key) {
  final lower = key.toLowerCase();
  if (lower != 'name') return false;
  final segments = parentPath.split('/');
  final parent = segments.last;
  if (parent == 'user' || parent == 'info') return true;
  // 联盟名单：`league/users/<编号>` 这一级，昵称可能直接挂着，也可能包在 `data` 里。
  final users = segments.indexOf('users');
  if (users <= 0 || segments[users - 1] != 'league') return false;
  final rest = segments.sublist(users + 1);
  if (rest.length == 1) return true;
  return rest.length == 2 && rest[1] == 'data';
}

/// 路径感知的删除判定：键名命中名单，或者命中了按路径挑的账号昵称。
bool isDroppedAt(String parentPath, String key) =>
    isDroppedKey(key) || isAccountNicknameAt(parentPath, key);
